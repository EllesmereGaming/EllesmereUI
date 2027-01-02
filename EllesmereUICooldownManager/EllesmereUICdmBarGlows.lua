if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUICdmBarGlows.lua
--  Bar Glows: Overlays glow effects on action bar / CDM bar buttons when
--  configured buff/aura spells become active (or inactive in MISSING mode).
--  v4: CDM bar assignments keyed by cooldownID for stability across reanchors.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

-- Glow functions from EUI_CDM_Glows.lua (available after it loads)
local StartNativeGlow = function(...) if ns.StartNativeGlow then return ns.StartNativeGlow(...) end end
local StopNativeGlow  = function(...) if ns.StopNativeGlow then return ns.StopNativeGlow(...) end end

-- Slot offsets per bar index (matches EllesmereUIActionBars BAR_SLOT_OFFSETS)
local BAR_OFFSETS = { 0, 60, 48, 24, 36, 144, 156, 168 }

-------------------------------------------------------------------------------
--  Button Lookup
-------------------------------------------------------------------------------

-- Action bar button lookup (stable slot-based)
local function GetActionBarButton(barIdx, btnIdx)
    local offset = BAR_OFFSETS[barIdx] or 0
    local slot = offset + btnIdx
    local btn = _G["EABButton" .. slot]
    if btn then return btn end
    local BLIZZ_PREFIXES = {
        "ActionButton",
        "MultiBarBottomLeftButton",
        "MultiBarBottomRightButton",
        "MultiBarRightButton",
        "MultiBarLeftButton",
        "MultiBar5Button",
        "MultiBar6Button",
        "MultiBar7Button",
    }
    if barIdx >= 1 and barIdx <= #BLIZZ_PREFIXES then
        btn = _G[BLIZZ_PREFIXES[barIdx] .. btnIdx]
    end
    return btn
end

-- CDM bar icon lookup by cooldownID (stable across reanchors).
-- Walks all CDM bars (default + extras) since the 1-spell-per-bar invariant
-- guarantees a cooldownID can only live on one bar at a time.
local function FindCDMButtonByCooldownID(cooldownID)
    if not ns.cdmBarIcons then return nil end
    for _, icons in pairs(ns.cdmBarIcons) do
        for i = 1, #icons do
            local icon = icons[i]
            if icon and icon.cooldownID == cooldownID then
                return icon
            end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Data Access
-------------------------------------------------------------------------------

-- Live migration: colorMode replaced classColor + "glowColor set" nil check.
-- Also run by Compare Profiles on its throwaway copy of the other profile.
function ns.BarGlowMigrateColors(bg)
    if bg._colorModeMigrated then return end
    bg._colorModeMigrated = true
    for _, buffList in pairs(bg.assignments) do
        for _, entry in ipairs(buffList) do
            if not entry.colorMode then
                if entry.classColor then
                    entry.colorMode = "class"
                elseif entry.glowColor then
                    entry.colorMode = "custom"
                else
                    entry.colorMode = "default"
                end
            end
        end
    end
end

--- Get barGlows data from SavedVariables (with lazy init)
function ns.GetBarGlows()
    local specKey = ns.GetActiveSpecKey and ns.GetActiveSpecKey()
    if not specKey then return { enabled = true, selectedBar = "cooldowns", assignments = {} } end
    -- Bar glows are spec-specific and per-profile: specProfiles[specKey].barGlows
    -- under the active profile's bucket (ns.GetActiveSpecProfiles).
    local sp = ns.GetActiveSpecProfiles and ns.GetActiveSpecProfiles()
    if not sp then return { enabled = true, selectedBar = "cooldowns", assignments = {} } end
    if not sp[specKey] then sp[specKey] = EllesmereUI.StampSpecProfile({ barSpells = {} }) end
    local prof = sp[specKey]
    if not prof.barGlows or not next(prof.barGlows) then
        prof.barGlows = {
            enabled = true,
            selectedBar = "cooldowns",
            assignments = {},
        }
    end
    ns.BarGlowMigrateColors(prof.barGlows)
    return prof.barGlows
end

--- Collect all tracked buff spells across all CDM buff bars
--- Returns tracked (displayed in CDM) and untracked (known but not displayed)
function ns.GetAllCDMBuffSpells()
    local ECME = ns.ECME
    if not ECME or not ECME.db then return {}, {} end
    local p = ECME.db.profile
    if not p or not p.cdmBars or not p.cdmBars.bars then return {}, {} end

    local trackedSet = {}
    local trackedOrder = {}

    for _, bar in ipairs(p.cdmBars.bars) do
        if ns.IsBarBuffFamily(bar) then
            local spells = ns.GetCDMSpellsForBar and ns.GetCDMSpellsForBar(bar.key)
            if spells then
                for _, sp in ipairs(spells) do
                    if sp.isKnown and sp.spellID and sp.spellID > 0 and not trackedSet[sp.spellID] then
                        local entry = {
                            spellID = sp.spellID,
                            cdID = sp.cdID,
                            name = sp.name,
                            icon = sp.icon,
                            barKey = bar.key,
                            barName = bar.name or bar.key,
                        }
                        trackedSet[sp.spellID] = entry
                        trackedOrder[#trackedOrder + 1] = entry
                    end
                end
            end
        end
    end

    local IsInViewer = ns.IsSpellInBuffBarViewer
    local tracked, untracked = {}, {}
    for _, entry in ipairs(trackedOrder) do
        local sid = entry.spellID
        if sid and IsInViewer and IsInViewer(sid) then
            tracked[#tracked + 1] = entry
        else
            untracked[#untracked + 1] = entry
        end
    end

    return tracked, untracked
end

-------------------------------------------------------------------------------
--  Overlay System
-------------------------------------------------------------------------------
-- 12.2 UNTAGGED [AuraData.applications]: a bar takes a secret only when it is a
-- tagged quantity (unit health and power), and an aura's stack count is not.
-- The one site below is tagged the same.
local IS_122 = EllesmereUI.IS_122 == true
local overlayFrames = {}  -- [key] = overlay frame
local lastStates = {}     -- [key] = bool (last glow state for change detection)
local _cachedBG = nil     -- cached barGlows reference (refreshed on SetupOverlays)

-------------------------------------------------------------------------------
--  Stack-threshold gate (secret-safe)
--  Applications counts read SECRET even in open-world content, so the
--  threshold compare can never happen in Lua (a hard error on a secret).
--  Same trick -- and same 5-operator support -- as the per-icon Glow at
--  Stacks feature (EllesmereUICdmHooks.lua's StackGlow_Configure/Feed):
--  one-unit StatusBar windows perform lower/upper bounds C-side via
--  SetValue; equality intersects one of each (two gates). A fixed-size
--  CLAMPTOBLACKADDITIVE mask rides each gate's fill edge and is handed to
--  StartNativeGlow so the glow texture itself is cropped by the fill(s) --
--  Lua never reads the count, just forwards it.
-------------------------------------------------------------------------------
local stackGates = {}  -- [key] = { gate,mask,fill, gate2,mask2,fill2, width, height, threshold, operator, closeValue, openValue, closeValue2 }
-- Health threshold (EllesmereUICdmBarGlowConditions.lua): the same gate with a
-- 0..1 window, fed the rule's step curve over the player's health, so secret
-- health decides C-side too.
local healthGates = {}   -- [key] = gate record, as stackGates
local healthBound = {}   -- [key] = overlay whose entry has a health rule (last BindOverlays)
local healthPassed = {}  -- [key] = the rule's last readable result
-- Where a count can hide, the game counts instead (EUI_CDM_BarGlowStackGate.lua):
-- the bound At Stacks entries go over at every bind, and a glow takes the mask of
-- its spell's gate (maskWith4). The mask can go on or come off textures only while
-- auras are not restricted, so it is bound ahead, glow lit or not (ns.ArmNativeGlow).
local stackWants = {}    -- the At Stacks entries of the last BindOverlays
local gameMasks = {}     -- [key] = the game gate's mask that overlay's textures may carry
local armedStyle = {}    -- [key] = the glow style whose textures all carry it

local function StackGateSize(overlay)
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w < 5 then w = 36 end
    if not h or h < 5 then h = w end
    return w, h
end

local function NewStackGate(overlay)
    local gate = CreateFrame("StatusBar", nil, overlay)
    gate:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    local fill = gate:GetStatusBarTexture()
    if fill then fill:SetAlpha(0) end
    gate:EnableMouse(false)
    local mask = gate:CreateMaskTexture()
    mask:SetTexture("Interface\\Buttons\\WHITE8x8",
        "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "NEAREST")
    return gate, mask, fill
end

local function SizeStackGate(overlay, gate, mask, width, height)
    local pad = math.ceil(math.max(width, height) * 0.4)
    if pad < 12 then pad = 12 end
    gate:SetPoint("TOPLEFT", overlay, "TOPLEFT", -pad, pad)
    gate:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", pad, -pad)
    mask:SetSize(width + pad * 2, height + pad * 2)
end

local function SizeStackGates(overlay, st, width, height)
    st.width, st.height = width, height
    SizeStackGate(overlay, st.gate, st.mask, width, height)
    if st.gate2 then SizeStackGate(overlay, st.gate2, st.mask2, width, height) end
end

-- Sizes a gate record again once its button's size differs. A size not known
-- now (hidden, not laid out yet) keeps the last one.
local function FitStackGates(overlay, st)
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w < 5 or not h or h < 5 then return end
    if w ~= st.width or h ~= st.height then SizeStackGates(overlay, st, w, h) end
end

local function StackGlowMatches(value, operator, threshold)
    if operator == "lt" then return value < threshold end
    if operator == "lte" then return value <= threshold end
    if operator == "eq" then return value == threshold end
    if operator == "gt" then return value > threshold end
    return value >= threshold
end

local function EnsureStackGate(overlay, key, store)
    store = store or stackGates
    local st = store[key]
    if not st then
        st = {}
        store[key] = st
        st.gate, st.mask, st.fill = NewStackGate(overlay)
        SizeStackGates(overlay, st, StackGateSize(overlay))
    end
    return st
end

-- (Re)configure the gate(s) for the current threshold/operator. Mirrors
-- StackGlow_Configure's edge math exactly: lower bounds park the mask left
-- and open at max; upper bounds open at min and park right; equality
-- intersects one lower + one upper gate (both masks applied to the glow).
local function ConfigureStackGate(overlay, key, threshold, operator, store)
    local st = EnsureStackGate(overlay, key, store)
    if st.threshold == threshold and st.operator == operator then return st end
    st.threshold, st.operator = threshold, operator

    local upper = operator == "lt" or operator == "lte"
    local edge = (operator == "gt" or operator == "lte") and threshold + 1 or threshold
    st.gate:SetMinMaxValues(edge - 1, edge)
    st.mask:ClearAllPoints()
    st.mask:SetPoint(upper and "LEFT" or "RIGHT", st.fill or st.gate, "RIGHT", 0, 0)
    st.closeValue = upper and edge or edge - 1
    st.openValue = upper and edge - 1 or edge

    if operator == "eq" and not st.gate2 then
        st.gate2, st.mask2, st.fill2 = NewStackGate(overlay)
        SizeStackGates(overlay, st, st.width, st.height)
    end
    if st.gate2 then
        local equality = operator == "eq"
        st.gate2:SetMinMaxValues(equality and threshold or 0, equality and threshold + 1 or 1)
        st.mask2:ClearAllPoints()
        st.mask2:SetPoint(equality and "LEFT" or "RIGHT", st.fill2 or st.gate2, "RIGHT", 0, 0)
        st.closeValue2 = equality and threshold + 1 or 0
    end
    return st
end

-- A gate of ours a glow carries, held open while the game's gate bounds it.
local function OpenStackGate(st)
    st.gate:SetValue(st.openValue or 0)
    if st.gate2 then
        if st.operator == "eq" then
            st.gate2:SetValue(st.threshold)
        else
            st.gate2:SetValue(1)
        end
    end
end

-- The game gate's mask off a glow's textures: a released gate's mask stays shut,
-- and the textures are pooled. Runs only when a glow's gate changes, while auras
-- are not restricted.
local function StripGameMask(overlay, mask)
    for _, r in ipairs({ overlay:GetRegions() }) do
        if r._euiTGMask4 == mask and pcall(r.RemoveMaskTexture, r, mask) then
            r._euiTGMask4 = nil
        end
    end
end

-- The style an entry's glow draws: its own, or the Custom Shape Glow on a
-- custom-shaped icon.
local function GlowStyleOf(overlay, entry)
    local glowParent = overlay:GetParent()
    local gpfc = glowParent and ns._ecmeFC and ns._ecmeFC[glowParent]
    local shapeName = gpfc and gpfc.shapeName
    if shapeName and shapeName ~= "square" and shapeName ~= "csquare" and shapeName ~= "none" then
        return 2
    end
    return entry.glowStyle or 1
end

-- Starts an overlay's glow in its entry's look, bounded by the gate masks
-- given; arm: only draws its textures and binds the masks (ns.ArmNativeGlow).
-- Returns as StartNativeGlow.
local function LightGlow(overlay, entry, style, gateSt, healthGate, gameMask, arm)
    local glowParent = overlay:GetParent()
    local gpfc = glowParent and ns._ecmeFC and ns._ecmeFC[glowParent]
    local cr, cg, cb
    if entry.colorMode == "class" then
        local cc = EllesmereUI.GetClassColor(EllesmereUI._playerClass)
        cr, cg, cb = cc.r, cc.g, cc.b
    elseif entry.colorMode == "custom" and entry.glowColor then
        cr = entry.glowColor.r or 1
        cg = entry.glowColor.g or 0.788
        cb = entry.glowColor.b or 0.137
    end
    -- Blackout on a CDM icon sits BELOW its cooldown swipe/countdown,
    -- at the per-icon Blackout's level (+12): under the border (+13)
    -- and the cooldown widget (+14). An action button's cooldown
    -- shares the button's own level, so no level lies between its
    -- icon and its swipe: there the fill takes the normal level like
    -- every other style and covers the whole button, swipe included.
    local styleEntry = ns.GLOW_STYLES and ns.GLOW_STYLES[style]
    local isFill = styleEntry and styleEntry.solidFill
    overlay._glowLevel = (isFill and gpfc) and 12 or 15
    overlay:SetFrameLevel(glowParent:GetFrameLevel() + overlay._glowLevel)
    -- What the art is drawn for, with the size DrawNativeGlow notes (GlowOutdated).
    overlay._glowBar, overlay._glowShape = gpfc and gpfc.barKey, gpfc and gpfc.shapeName
    overlay._glowR, overlay._glowG, overlay._glowB = cr, cg, cb
    local start = arm and ns.ArmNativeGlow or StartNativeGlow
    -- The fill opacity rides opts only for Blackout (fresh table per
    -- start: the combat-gate record keeps opts by reference).
    if gateSt or healthGate or gameMask then
        -- The gate masks travel as data (mask2 is nil unless the
        -- operator needs the upper gate): the Show Glows Only in
        -- Combat replay restarts from the recorded opts, so a mask
        -- bound out here would be missing on every texture that
        -- replay creates fresh. The health mask has a slot of its
        -- own: At Stacks set to Exactly fills the other two; the
        -- game's gate a fourth.
        return start(overlay, style, cr, cg, cb, {
            maskWith = gateSt and gateSt.mask, maskWith2 = gateSt and gateSt.mask2,
            maskWith3 = healthGate and healthGate.mask,
            maskWith4 = gameMask,
            alpha = isFill and entry.glowAlpha or nil })
    end
    return start(overlay, style, cr, cg, cb, isFill and { alpha = entry.glowAlpha } or nil)
end

-- Whether a lit glow was drawn for another look of its button: the art takes
-- the button's size and shape, its bar's Pixel Glow settings and the class
-- color only as it starts.
local function GlowOutdated(overlay, btn, entry)
    if btn:GetWidth() ~= overlay._glowW or btn:GetHeight() ~= overlay._glowH then return true end
    local fc = ns._ecmeFC and ns._ecmeFC[btn]
    if fc and (fc.barKey ~= overlay._glowBar or fc.shapeName ~= overlay._glowShape) then return true end
    if entry.colorMode ~= "class" then return false end
    local cc = EllesmereUI.GetClassColor(EllesmereUI._playerClass)
    return cc.r ~= overlay._glowR or cc.g ~= overlay._glowG or cc.b ~= overlay._glowB
end

-- Whether a Cooldown Manager entry names one of the glow spells (its spell,
-- override or a linked spell).
local function EntryHasSid(info, sids)
    if sids[info.spellID] or (info.overrideSpellID and sids[info.overrideSpellID]) then return true end
    local linked = info.linkedSpellIDs
    if linked then
        for i = 1, #linked do
            if sids[linked[i]] then return true end
        end
    end
    return false
end

-- Whether a Cooldown Manager entry tracks an aura on another unit.
-- selfAura == false covers spells whose own aura lands elsewhere (Polymorph,
-- Frost Nova, ...). A talent entry that tracks a debuff it applies still reads
-- selfAura == true (Frost Mage's Shatter tracks its linked Freezing debuff on
-- the target), so a harmful linked spell counts as well. A secret selfAura
-- or linked id counts as not elsewhere. Shared with the stack twins
-- (EllesmereUICdmTbbDecimals.lua), which build target slots from it.
local function EntryOnOtherUnit(info, harmful)
    local selfAura = info.selfAura
    if issecretvalue and issecretvalue(selfAura) then return false end
    if selfAura == false then return true end
    local linked = info.linkedSpellIDs
    if harmful and linked then
        for i = 1, #linked do
            local id = linked[i]
            if id and not (issecretvalue and issecretvalue(id)) and harmful(id) then return true end
        end
    end
    return false
end
ns.EntryOnOtherUnit = EntryOnOtherUnit

-- Whether any of the glow spells (sids: set of spellIDs) is tracked on another
-- unit (a target debuff such as Freezing). Only then does the buff ticker need
-- the target UNIT_AURA listener (EllesmereUICdmHooks): every target aura change
-- rebuilds the active-aura cache, so on a raid boss the whole raid's aura
-- churn would otherwise cost players whose glows only watch their own buffs.
-- Walks the Tracked Buff / Tracked Bar category sets; called from
-- SetupOverlays only (glow rebuilds, and a placement that changes the glow
-- spells or follows a spell change), never per tick.
local function AnyTargetAura(sids)
    if not next(sids) then return false end
    local CV = C_CooldownViewer
    local cats = Enum and Enum.CooldownViewerCategory
    if not (cats and CV and CV.GetCooldownViewerCategorySet and CV.GetCooldownViewerCooldownInfo) then
        return false
    end
    local harmful = C_Spell and C_Spell.IsSpellHarmful
    for _, cat in ipairs({ cats.TrackedBuff, cats.TrackedBar }) do
        local ok, cdIDs = pcall(CV.GetCooldownViewerCategorySet, cat, true)
        if ok and type(cdIDs) == "table" then
            for _, cdID in ipairs(cdIDs) do
                local info = CV.GetCooldownViewerCooldownInfo(cdID)
                if info and EntryHasSid(info, sids) and EntryOnOtherUnit(info, harmful) then
                    return true
                end
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
--  Glow When Usable (entry.mode == "USABLE"): the glow runs while the button's
--  own ability could be pressed, the same test as the Cooldown State Effect
--  Hidden Until Usable: off cooldown (the GCD does not count) and usable for any
--  reason but missing power, so reactive abilities (Overpower, Revenge, Execute)
--  light up on their proc. The buff ticker is dirty-gated and stops itself, so
--  these glows carry their own edges: SPELL_UPDATE_USABLE (procs),
--  SPELL_UPDATE_COOLDOWN / SPELL_UPDATE_CHARGES (cooldown start and end),
--  registered only while such an entry exists and folded into one pass on the
--  next frame. A changed button ability rebinds through the ability-key path.
--
--  Require Resource (entry.requirePower, per glow): the glow also waits for
--  the ability's rage / energy / mana. UNIT_POWER_FREQUENT (player) is
--  registered only while a bound entry has it, and re-checks those glows alone.
-------------------------------------------------------------------------------
-- The spell on a button: a CDM icon's own spell, or what the action slot holds
-- right now (a macro counts through its spell; items and empty slots are nil).
local function RawButtonSpell(btn)
    local fc = ns._ecmeFC and ns._ecmeFC[btn]
    local sid
    if fc then
        sid = fc.spellID
    else
        local slot = btn.GetAttribute and btn:GetAttribute("action") or btn.action
        if slot and ns.SlotSpellID then
            -- The assisted-combat button shows whatever is suggested, not an ability of its own.
            local _, _, subType = GetActionInfo(slot)
            if subType ~= "assistedcombat" then sid = ns.SlotSpellID(slot) end
        end
    end
    if type(sid) ~= "number" or issecretvalue(sid) or sid <= 0 then return nil end
    return sid
end

local function BaseSpell(sid)
    return C_Spell.GetBaseSpell(sid) or sid
end

local function LiveSpell(sid)
    return C_SpellBook.FindSpellOverrideByID(sid) or sid
end

-- Glows on an action bar button are saved per ability ("spell_<base spellID>"),
-- so a stance or form swap that repages the bar never moves a glow onto the
-- new ability. Items and empty slots have no ability: positional key instead.
function ns.BarGlowAbilityKey(btn)
    local sid = btn and RawButtonSpell(btn)
    return sid and ("spell_" .. BaseSpell(sid)) or nil
end

local function ButtonSpellID(btn)
    local sid = RawButtonSpell(btn)
    return sid and LiveSpell(sid)
end
-- Options: the ability a CDM icon's Glow When Usable tests ("cdm_" glows save none).
ns.BarGlowButtonSpell = ButtonSpellID

local UpdateOverlayVisuals  -- forward: defined below
local usableEventsOn = false
local usableFlush, usableEvents  -- built on the first Glow When Usable entry
local powerEventsOn = false
local powerFlush, powerEvents  -- built on the first Require Resource entry
local powerBound = {}   -- [key] = overlay of a Usable entry with Require Resource (last BindOverlays)
local powerUsable = {}  -- [key] = whether its ability was usable at the last power re-check
local combatBound = {}  -- [key] = overlay of an Only In Combat entry (last BindOverlays)
local entering = false  -- true during the pass ns.BarGlowCombatEdge runs as combat starts
local healthEventsOn = false
local healthFlush, healthEvents

-- Blizzard only guarantees GetSpellCooldown's isOnGCD inside the cooldown event itself:
-- a frame later, at the end of a GCD, it reads as a real cooldown for ~0.25s. So whether
-- each USABLE spell is on a real cooldown is worked out in the SPELL_UPDATE_COOLDOWN /
-- CHARGES handler and kept here; the next-frame flush and the buff ticker read the kept
-- answer. A spell not yet seen is read once, outside an event, and kept until the next one.
local usableOnCD = {}  -- [live spellID] = true when on a real cooldown
local function ReadRealCooldown(sid)
    local info = C_Spell.GetSpellCooldown(sid)
    return (info and info.isActive and not info.isOnGCD) or false
end

-- No event tells that a cooldown ran out: one expiry widget per such spell (as the CD
-- Ready sound's) asks for the pass then. The widget's own end is the answer: the game can
-- still read active on that frame, and a running GCD reads active too.
local usableExpiry = {}  -- [live spellID] = widget
local function ArmUsableExpiry(sid)
    local w = usableExpiry[sid]
    if not w then
        w = ns._hookInternals.NewCdExpiryWidget(function()
            if not usableEventsOn then return end
            usableOnCD[sid] = false
            ns.BarGlowUsableEdge()
        end)
        usableExpiry[sid] = w
    end
    local dur = C_Spell.GetSpellCooldownDuration(sid, true)
    if dur then w:SetCooldownFromDurationObject(dur, true) end
end

local function UsableSpellOf(overlay)
    return overlay._abilitySid and LiveSpell(overlay._abilitySid) or ButtonSpellID(overlay:GetParent())
end

-- Re-read every tracked USABLE spell; called from the cooldown event handler.
local function RefreshUsableCooldowns()
    wipe(usableOnCD)
    for _, overlay in pairs(overlayFrames) do
        if overlay:IsShown()
           and overlay._assignEntry and overlay._assignEntry.mode == "USABLE" then
            local sid = UsableSpellOf(overlay)
            if sid and usableOnCD[sid] == nil then
                usableOnCD[sid] = ReadRealCooldown(sid)
                if usableOnCD[sid] then ArmUsableExpiry(sid) end
            end
        end
    end
end

-- All ranks share the localized name of Execute (rank 1).
local isExecute = {}  -- [spellID] = whether it is a rank of Execute
local function IsForeverExecute(sid)
    if not sid or not EllesmereUI.IS_FOREVER or EllesmereUI._playerClass ~= "WARRIOR" then return false end
    local is = isExecute[sid]
    if is == nil then
        local name, own = C_Spell.GetSpellName(5308), C_Spell.GetSpellName(sid)
        if not (name and own) then return sid == 5308 end
        is = own == name
        isExecute[sid] = is
    end
    return is
end

-- Defensive Stance, by form ID (a slot number depends on the stances known).
local function InDefensive() return ns.CdmCurrentFormID() == 18 end

-- Whether the target is alive and attackable, then its health as the gate's
-- value: 1 up to 20%, 0 above. It is only ever handed to a StatusBar.
local executeCurve
local executeGates = {}
local function ExecuteWindow()
    if not UnitCanAttack("player", "target") or UnitIsDeadOrGhost("target") then return false end
    if not executeCurve then
        local curve = C_CurveUtil.CreateCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0, 1)
        -- Step just above 20% so exactly 20% is included.
        curve:AddPoint(0.2000001, 0)
        curve:AddPoint(1, 0)
        executeCurve = curve
    end
    local ok, value = pcall(UnitHealthPercent, "target", false, executeCurve)
    if ok then return true, true, value end
    return false
end

-- The icon Hidden Until Usable shows: off cooldown (the GCD does not count) and usable.
-- requirePower: missing power counts as not usable too. anyStance: a stance or
-- form that cannot cast it counts as usable.
local function UsablePressable(sid, requirePower, anyStance)
    -- In Defensive Stance the Execute glow signals a health window.
    -- The current stance's cooldown and usability cannot decide that window.
    if anyStance and IsForeverExecute(sid) and InDefensive() then
        return ExecuteWindow()
    end
    local onCD = usableOnCD[sid]
    if onCD == nil then
        onCD = ReadRealCooldown(sid); usableOnCD[sid] = onCD
        if onCD then ArmUsableExpiry(sid) end
    elseif onCD then
        -- isActive can be trusted outside the event (only isOnGCD cannot): a
        -- cooldown that has ended reads inactive, so the glow comes back without
        -- waiting for the next cooldown event.
        local info = C_Spell.GetSpellCooldown(sid)
        if not (info and info.isActive) then onCD = false; usableOnCD[sid] = false end
    end
    return not onCD and ((anyStance and ns.CdmSpellOutsideForm(sid))
        or not ns.CdmSpellNotUsable(sid, requirePower))
end

-- Execute's health window, watched only while such a glow is bound, and the
-- target only in Defensive Stance. As with the player health rule, a health
-- event feeds the lit glows' gates C-side; the pass runs only when the readable
-- part (a living, attackable target) flips, on a new target and on a stance change.
local executeBound = {}  -- [key] = overlay (last BindOverlays)
local executeEvents, executeOpen  -- executeOpen: that readable part, nil = not known
local function SyncExecuteTarget()
    executeOpen = nil
    if InDefensive() then
        executeEvents:RegisterUnitEvent("UNIT_HEALTH", "target")
        executeEvents:RegisterUnitEvent("UNIT_MAXHEALTH", "target")
        executeEvents:RegisterUnitEvent("UNIT_FACTION", "target")
        executeEvents:RegisterEvent("PLAYER_TARGET_CHANGED")
    else
        executeEvents:UnregisterEvent("UNIT_HEALTH")
        executeEvents:UnregisterEvent("UNIT_MAXHEALTH")
        executeEvents:UnregisterEvent("UNIT_FACTION")
        executeEvents:UnregisterEvent("PLAYER_TARGET_CHANGED")
    end
end
local function SyncExecuteEvents(on)
    if not on or not next(executeBound) then
        if executeEvents then executeEvents:UnregisterAllEvents() end
        return
    end
    if not executeEvents then
        executeEvents = ns.TakeShell()
        executeEvents:SetScript("OnEvent", function(_, event)
            if event == "UPDATE_SHAPESHIFT_FORM" then
                SyncExecuteTarget()
            else
                local open, native, value = ExecuteWindow()
                if native then
                    for key in pairs(executeBound) do
                        local st = executeGates[key]
                        if st and st.bound then st.gate:SetValue(value) end
                    end
                end
                local was = executeOpen
                executeOpen = open
                if open == was and event ~= "PLAYER_TARGET_CHANGED" then return end
            end
            ns.BarGlowUsableEdge()
        end)
    end
    executeEvents:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    SyncExecuteTarget()
end

local function SyncUsableEvents(on)
    SyncExecuteEvents(on)
    if on == usableEventsOn then return end
    usableEventsOn = on
    if on then
        if not usableEvents then
            usableFlush = ns.TakeShell()
            usableFlush:Hide()
            usableFlush:SetScript("OnUpdate", function(self)
                self:Hide()
                if UpdateOverlayVisuals then UpdateOverlayVisuals() end
            end)
            usableEvents = ns.TakeShell()
            usableEvents:SetScript("OnEvent", function(_, event)
                if event ~= "SPELL_UPDATE_USABLE" then RefreshUsableCooldowns() end
                usableFlush:Show()
            end)
        end
        usableEvents:RegisterEvent("SPELL_UPDATE_USABLE")
        usableEvents:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        usableEvents:RegisterEvent("SPELL_UPDATE_CHARGES")
    elseif usableEvents then
        usableEvents:UnregisterAllEvents()
        usableFlush:Hide()
        wipe(usableOnCD)
    end
end

-- A usability edge the game sends no event for (WoW Forever's Fire Nova as
-- its Fire totem comes or goes, EUI_CDM_ForeverFireNova.lua): the pass a
-- SPELL_UPDATE_USABLE queues, while a Glow When Usable entry is bound.
function ns.BarGlowUsableEdge()
    if usableEventsOn and usableFlush then usableFlush:Show() end
end

-- Power edge, registered only while a bound entry has Require Resource. Power
-- changes every frame while it regenerates or drains, so the edge never runs
-- the whole glow pass: on the next frame it asks only those glows whether
-- their ability is usable, and re-evaluates them alone when an answer changed.
local function SyncPowerEvents(on)
    if on == powerEventsOn then return end
    powerEventsOn = on
    if on then
        if not powerEvents then
            powerFlush = ns.TakeShell()
            powerFlush:Hide()
            powerFlush:SetScript("OnUpdate", function(self)
                self:Hide()
                local changed
                for key, overlay in pairs(powerBound) do
                    local sid = UsableSpellOf(overlay)
                    local usable = sid ~= nil and not ns.CdmSpellNotUsable(sid, true)
                    if usable ~= powerUsable[key] then
                        powerUsable[key] = usable
                        changed = true
                    end
                end
                if changed then UpdateOverlayVisuals(powerBound) end
            end)
            powerEvents = ns.TakeShell()
            powerEvents:SetScript("OnEvent", function() powerFlush:Show() end)
        end
        powerEvents:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    elseif powerEvents then
        powerEvents:UnregisterAllEvents()
        powerFlush:Hide()
    end
end

-- Health edges, registered only while a bound entry has a health rule. Player
-- health changes every frame in combat, so the event never runs the glow pass
-- itself: each running glow's gate takes the new value C-side, and the pass
-- re-runs only when a rule's readable result flips.
local function SyncHealthEvents(on)
    if on == healthEventsOn then return end
    healthEventsOn = on
    if on then
        if not healthEvents then
            healthFlush = ns.TakeShell()
            healthFlush:Hide()
            healthFlush:SetScript("OnUpdate", function(self)
                self:Hide()
                if UpdateOverlayVisuals then UpdateOverlayVisuals() end
            end)
            healthEvents = ns.TakeShell()
            healthEvents:SetScript("OnEvent", function()
                local flipped
                for key, overlay in pairs(healthBound) do
                    local entry = overlay._assignEntry
                    local st = lastStates[key] and healthGates[key]
                    if st then
                        local native, value = ns.BarGlowHealthNative(entry)
                        if native then st.gate:SetValue(value) end
                    end
                    local pass = ns.BarGlowHealthPass(entry)
                    if pass ~= healthPassed[key] then
                        healthPassed[key] = pass
                        flipped = true
                    end
                end
                if flipped then healthFlush:Show() end
            end)
        end
        healthEvents:RegisterUnitEvent("UNIT_HEALTH", "player")
        healthEvents:RegisterUnitEvent("UNIT_MAXHEALTH", "player")
    elseif healthEvents then
        healthEvents:UnregisterAllEvents()
        healthFlush:Hide()
    end
end

-- Existing position keys ("<bar>_<button>") become ability keys once per spec,
-- by the ability saved with each entry. An entry saved before actionSpellID
-- existed stays on its position key: the button's ability right now (a form or
-- stance may have repaged the bar) could be the wrong one, and the move deletes
-- the old key.
local function MigrateAbilityKeys(bg)
    if bg._abilityKeysMigrated or not IsLoggedIn() or not GetActionBarButton(1, 1) then return end
    bg._abilityKeysMigrated = true
    local moves  -- { { oldKey, newKey, entry }, ... }
    for key, list in pairs(bg.assignments) do
        local barIdx, btnIdx = key:match("^(%d+)_(%d+)$")
        barIdx, btnIdx = tonumber(barIdx), tonumber(btnIdx)
        if barIdx and btnIdx and barIdx <= #BAR_OFFSETS and type(list) == "table" then
            for _, e in ipairs(list) do
                local sid = tonumber(e.actionSpellID)
                if sid and sid > 0 then
                    moves = moves or {}
                    moves[#moves + 1] = { key, "spell_" .. BaseSpell(sid), e }
                end
            end
        end
    end
    if not moves then return end
    for _, m in ipairs(moves) do
        local old, new, e = m[1], m[2], m[3]
        local dst = bg.assignments[new]
        if not dst then dst = {}; bg.assignments[new] = dst end
        dst[#dst + 1] = e
        local src = bg.assignments[old]
        for i = #src, 1, -1 do
            if src[i] == e then table.remove(src, i); break end
        end
        if #src == 0 then bg.assignments[old] = nil end
    end
end
ns.BarGlowMigrateKeys = MigrateAbilityKeys   -- Compare Profiles: its copy of the other profile

-- The action buttons currently showing each ability: base spellID -> { {btn, tag}, ... }.
-- Every table is reused by the next scan (it runs on each form shift or bar change):
-- the target record and its tag are built once per button, the lists wiped and refilled.
local scanMap = {}
local scanTargets = {}  -- [btn] = { btn =, tag = }
local slotBase = {}     -- [action slot] = base spellID the last scan found there
local glowedAbilities = {}  -- base spellIDs a "spell_<id>" glow is saved for (last BindOverlays)

local function ScanActionButtons()
    for _, t in pairs(scanMap) do wipe(t) end
    wipe(slotBase)
    for barIdx = 1, #BAR_OFFSETS do
        for btnIdx = 1, 12 do
            local btn = GetActionBarButton(barIdx, btnIdx)
            local sid = btn and RawButtonSpell(btn)
            if sid then
                local base = BaseSpell(sid)
                local t = scanMap[base]
                if not t then t = {}; scanMap[base] = t end
                local target = scanTargets[btn]
                if not target then
                    target = { btn = btn, tag = "b" .. barIdx .. "x" .. btnIdx }
                    scanTargets[btn] = target
                end
                t[#t + 1] = target
                local slot = btn.GetAttribute and btn:GetAttribute("action") or btn.action
                if slot then slotBase[slot] = base end
            end
        end
    end
    return scanMap
end

-- Create / re-parent one overlay per glow entry on every button it applies to,
-- hide the rest. Returns what the full setup needs to know about the glows.
local function BindOverlays(bg)
    wipe(executeBound)
    local stackSids
    local glowSids = {}  -- every assigned glow's spellID, for AnyTargetAura
    local anyHero, anyUsable, anySpellKey, anyHealth
    local swingWindows  -- { [seconds] = true }, the swing windows bound entries use
    local abilityButtons  -- ScanActionButtons(), built on the first ability key
    wipe(glowedAbilities)
    wipe(healthBound)
    wipe(healthPassed)
    wipe(powerBound)
    wipe(powerUsable)
    wipe(combatBound)
    wipe(stackWants)

    local activeKeys = {}
    for assignKey, buffList in pairs(bg.assignments) do
        if buffList and #buffList > 0 then
            local targets  -- { { btn =, tag = }, ... }
            local abilitySid

            local cdID = assignKey:match("^cdm_(%d+)$")
            local spellKey = assignKey:match("^spell_(%d+)$")
            if cdID then
                -- CDM bar assignment: "cdm_<cooldownID>"
                local btn = FindCDMButtonByCooldownID(tonumber(cdID))
                targets = btn and { { btn = btn } }
            elseif spellKey then
                -- Action bar ability: "spell_<base spellID>"
                anySpellKey = true
                abilitySid = tonumber(spellKey)
                glowedAbilities[abilitySid] = true
                abilityButtons = abilityButtons or ScanActionButtons()
                targets = abilityButtons[abilitySid]
            else
                -- Action bar position (items, empty slots): "<barIdx>_<btnIdx>"
                local barIdx, btnIdx = assignKey:match("^(%d+)_(%d+)$")
                barIdx = tonumber(barIdx)
                btnIdx = tonumber(btnIdx)
                local btn = barIdx and btnIdx and GetActionBarButton(barIdx, btnIdx)
                targets = btn and { { btn = btn } }
            end

            if targets then
                for _, target in ipairs(targets) do
                    local btn = target.btn
                    for i, entry in ipairs(buffList) do
                        local key = assignKey .. "_" .. i .. (target.tag and ("_" .. target.tag) or "")
                        local overlay = overlayFrames[key]
                        if not overlay then
                            overlay = CreateFrame("Frame", "ECME_Glow_" .. key, btn)
                            overlayFrames[key] = overlay
                        end
                        if overlay:GetParent() ~= btn then
                            -- A running glow stays on its old button otherwise.
                            StopNativeGlow(overlay)
                            lastStates[key] = nil
                            overlay:SetParent(btn)
                        elseif lastStates[key] then
                            if GlowOutdated(overlay, btn, entry) then
                                lastStates[key] = nil
                            else
                                -- Its icon can take another form of its spell: the
                                -- Show Glows Only in Combat replay drops a record
                                -- that names an older one.
                                local rec = ns._cdmGlowRec and ns._cdmGlowRec[overlay]
                                local fc = rec and ns._ecmeFC[btn]
                                if fc then rec.sid = fc.spellID end
                            end
                        end
                        overlay:SetAllPoints(btn)
                        overlay:SetFrameLevel(btn:GetFrameLevel() + (overlay._glowLevel or 15))
                        overlay:SetAlpha(1)
                        overlay._assignEntry = entry
                        overlay._abilitySid = abilitySid
                        overlay:Show()
                        activeKeys[key] = true
                        if entry.spellID and entry.spellID > 0 then glowSids[entry.spellID] = true end
                        -- The And condition's second buff can be a target debuff too.
                        local cond = entry.andMode == "and" and type(entry.conditions) == "table" and entry.conditions[1]
                        local csid = type(cond) == "table" and tonumber(cond.spellID)
                        if csid and csid > 0 then glowSids[csid] = true end
                        if entry.heroTree and not EllesmereUI.IS_FOREVER then anyHero = true end
                        if ns.BarGlowHealthRule(entry) then
                            anyHealth = true
                            healthBound[key] = overlay
                            healthPassed[key] = ns.BarGlowHealthPass(entry)
                        elseif healthGates[key] then
                            -- The entry at this key has no rule any more (set to
                            -- Ignore, or a glow above it removed or duplicated).
                            -- Its mask stays on the pooled glow textures, so the
                            -- gate is left open.
                            healthGates[key].gate:SetValue(1)
                        end
                        local swingWindow = tonumber(entry.swingWindow)
                        if swingWindow and swingWindow > 0 then
                            swingWindows = swingWindows or {}
                            swingWindows[swingWindow] = true
                        end
                        if entry.mode == "USABLE" then
                            anyUsable = true
                            if entry.anyStance and IsForeverExecute(UsableSpellOf(overlay)) then
                                executeBound[key] = overlay
                            end
                            if entry.requirePower then powerBound[key] = overlay end
                        end
                        if entry.onlyInCombat == true then combatBound[key] = overlay end
                        local sid = entry.stackEnabled and entry.spellID
                        local counts = false
                        if sid and sid > 0 then
                            stackSids = stackSids or {}
                            stackSids[sid] = true
                            -- At Stacks counts in the glow-while-active mode alone.
                            local m = entry.mode
                            counts = m == nil or m == "ACTIVE"
                            if counts then stackWants[#stackWants + 1] = entry end
                        end
                        -- No At Stacks at this key now: left open, as the health gate above.
                        if not counts and stackGates[key] then OpenStackGate(stackGates[key]) end
                    end
                end
            end
        end
    end

    -- Hide overlays that are no longer assigned or whose ability left the bars
    for key, overlay in pairs(overlayFrames) do
        if not activeKeys[key] then
            StopNativeGlow(overlay)
            overlay:Hide()
            lastStates[key] = nil
        end
    end
    return stackSids, glowSids, anyHero, anyUsable, anySpellKey, swingWindows, anyHealth
end

-- Ability-keyed glows follow the bars: a stance or form change, a moved or
-- replaced ability and a spell change rebind them. The CDM event frame
-- (EUI_CDM_Events.lua) already receives those events and calls
-- ns.QueueBarGlowRebind while ns._barGlowRebindOn is set; bursts fold into one
-- pass on the next frame. No events of our own, no frame until first needed.
--
-- A page swap with Action Bars loaded rebinds from the bars' own page edge
-- instead (their "state-page" write, after _onstate-page has moved the
-- buttons): the page events fire before the state driver applies the page, so
-- a scan queued from them can still read the old one. The edge covers forms,
-- stances, stealth, vehicle, override and custom paging alike. The hooks go in
-- the first time an ability glow arms the rebind.
local rebindFlush
local REBIND_EDGE_BARS = {
    "EABBar_MainBar", "EABBar_Bar2", "EABBar_Bar3", "EABBar_Bar4",
    "EABBar_Bar5", "EABBar_Bar6", "EABBar_Bar7", "EABBar_Bar8",
}
local REBIND_PAGE_EVENTS = {
    ACTIONBAR_PAGE_CHANGED = true, UPDATE_BONUS_ACTIONBAR = true, UPDATE_SHAPESHIFT_FORM = true,
}
local rebindEdgeHooked = {}
local function OnRebindBarAttributeChanged(_, name)
    -- Runs inside the state driver's secure pass: only queue the rebind.
    if name == "state-page" and ns._barGlowRebindOn then rebindFlush:Show() end
end
local function HookRebindPageEdges()
    for i = 1, #REBIND_EDGE_BARS do
        local barName = REBIND_EDGE_BARS[i]
        if not rebindEdgeHooked[barName] then
            local f = _G[barName]
            if f then
                rebindEdgeHooked[barName] = true
                f:HookScript("OnAttributeChanged", OnRebindBarAttributeChanged)
            end
        end
    end
end
-- The spells the bound At Stacks glows count (ns._barGlowStackSids). One whose
-- buff is already up has no count until the buff tick's next full pass (no data
-- keeps an At Stacks glow off): ask for one, and wake the parked tick for a
-- spell not counted before.
local function CountStacksOf(sids)
    local known = ns._barGlowStackSids
    ns._barGlowStackSids = sids
    if not sids then return end
    ns._acGen = (ns._acGen or 0) + 1
    for sid in pairs(sids) do
        if not (known and known[sid]) then
            ns._btDirty = true
            if ns.ArmBuffTicker then ns.ArmBuffTicker() end
            break
        end
    end
    -- And one as the game stops hiding counts (EllesmereUICdmHooks.lua).
    ns.StackCountLift()
end
local function SyncRebindEvents(on)
    ns._barGlowRebindOn = on or nil
    if on and not rebindFlush then
        rebindFlush = ns.TakeShell()
        rebindFlush:Hide()
        rebindFlush:SetScript("OnUpdate", function(self)
            self:Hide()
            local bg = _cachedBG
            if not bg or not bg.enabled then return end
            local stackSids, _, anyHero, anyUsable, _, swingWindows, anyHealth = BindOverlays(bg)
            -- At Stacks and hero tree glows first bound here join the last setup's;
            -- one off the bars for now keeps its count and its game gate until the
            -- next setup (in combat a gate cannot be built again).
            if stackSids then
                local known = ns._barGlowStackSids
                if known then
                    for sid in pairs(known) do stackSids[sid] = true end
                end
                CountStacksOf(stackSids)
                if ns.BarGlowStackGate_Set then ns.BarGlowStackGate_Set(stackWants, true) end
            end
            if anyHero then ns._barGlowAnyHero = true end
            -- A glow can first land on a button here (or leave the last one): the
            -- edges that follow bound glows follow this bind too (each returns at
            -- once when its answer did not change).
            SyncUsableEvents(anyUsable == true)
            SyncPowerEvents(next(powerBound) ~= nil)
            if ns.BarGlowSwingSync then ns.BarGlowSwingSync(swingWindows) end
            SyncHealthEvents(anyHealth == true)
            if UpdateOverlayVisuals then UpdateOverlayVisuals() end
        end)
    elseif not on and rebindFlush then
        rebindFlush:Hide()
    end
    if on then HookRebindPageEdges() end
end

-- A slot change only matters when the slot holds, or held at the last scan, an ability
-- a glow is saved for (slot is ACTIONBAR_SLOT_CHANGED's payload; 0 or nil = any slot).
-- The slot's new ability is recorded either way so the next change compares against it.
function ns.QueueBarGlowRebind(event, slot)
    if not rebindFlush then return end
    if event == "ACTIONBAR_SLOT_CHANGED" and slot and slot ~= 0 and ns.SlotSpellID then
        local now = ns.SlotSpellID(slot)
        now = type(now) == "number" and not issecretvalue(now) and now > 0 and BaseSpell(now) or nil
        local was = slotBase[slot]
        slotBase[slot] = now
        if not ((now and glowedAbilities[now]) or (was and glowedAbilities[was])) then return end
    elseif REBIND_PAGE_EVENTS[event] then
        -- The page edge rebinds once the page is applied; the event only does
        -- it without Action Bars. A bar built since arming is hooked here.
        HookRebindPageEdges()
        if rebindEdgeHooked.EABBar_MainBar then return end
    end
    rebindFlush:Show()
end

-- The glow spells AnyTargetAura last answered for, and ns._cdmResGen then
-- (bumped by every spell change and rebuild; false = ask again).
local walkedSids, walkedGen = {}, false
local function SameSids(a, b)
    for sid in pairs(a) do if not b[sid] then return false end end
    for sid in pairs(b) do if not a[sid] then return false end end
    return true
end

-- Every glow is evaluated and drawn again at the next setup.
local function ForgetGlowStates()
    wipe(lastStates)
    walkedGen = false
end

--- Rebuild overlay frames from assignments
local function SetupOverlays()
    local bg = ns.GetBarGlows()
    -- Another spec's or profile's glows always start over.
    if bg ~= _cachedBG then ForgetGlowStates() end
    _cachedBG = bg
    if not bg or not bg.enabled then
        for key, overlay in pairs(overlayFrames) do
            StopNativeGlow(overlay)
            overlay:Hide()
        end
        ns._barGlowStackSids = nil
        ns._barGlowAnyHero = nil
        if ns.BarGlowStackGate_Set then ns.BarGlowStackGate_Set(nil) end
        SyncUsableEvents(false)
        SyncPowerEvents(false)
        if ns.BarGlowSwingSync then ns.BarGlowSwingSync(nil) end
        SyncHealthEvents(false)
        SyncRebindEvents(false)
        ns._bgWantTargetAuras = false
        if ns.SetBarGlowTargetAuras then ns.SetBarGlowTargetAuras(false) end
        return
    end

    MigrateAbilityKeys(bg)

    -- stackSids: whether the buff-tick's aura pool-walk should bother reading
    -- applications at all (EUI_CDM_HookViewers.lua): the set of spellIDs
    -- stack-gated entries name, nil when there are none. Only frames resolving
    -- to one of these ids pay the applications read; no gated entry = no reads.
    local stackSids, glowSids, anyHero, anyUsable, anySpellKey, swingWindows, anyHealth = BindOverlays(bg)
    CountStacksOf(stackSids)
    -- Where a count can hide, the game's gates for these entries (built, kept
    -- or released; UpdateOverlayVisuals below takes their masks).
    if ns.BarGlowStackGate_Set then ns.BarGlowStackGate_Set(stackWants) end
    -- A hero-talent-gated glow exists: talent changes re-run the glow pass.
    ns._barGlowAnyHero = anyHero
    -- A Glow When Usable entry exists: its own cooldown / usability edges listen.
    SyncUsableEvents(anyUsable == true)
    -- A Require Resource entry exists: power changes re-check it.
    SyncPowerEvents(next(powerBound) ~= nil)
    -- WoW Forever: a swing-window entry exists (EllesmereUICdmBarGlowSwing.lua).
    if ns.BarGlowSwingSync then ns.BarGlowSwingSync(swingWindows) end
    SyncHealthEvents(anyHealth == true)
    -- An ability-keyed glow exists: bar changes rebind it.
    SyncRebindEvents(anySpellKey == true)
    -- Listen to target auras only while some glow tracks a non-self aura (EllesmereUICdmHooks).
    if walkedGen ~= ns._cdmResGen or not SameSids(glowSids, walkedSids) then
        walkedSids, walkedGen = glowSids, ns._cdmResGen
        local wantTarget = AnyTargetAura(glowSids)
        ns._bgWantTargetAuras = wantTarget
        if ns.SetBarGlowTargetAuras then ns.SetBarGlowTargetAuras(wantTarget) end
    end
end

--- Update glow visuals based on current aura state.
--- Called by the buff ticker's full pass and by each condition's own edge. `only`
--- limits the pass to a { [key] = overlay } subset (the power edge's Require
--- Resource glows, the combat edge's Only In Combat glows).
UpdateOverlayVisuals = function(only)
    local bg = _cachedBG
    if not bg or not bg.enabled then return end
    -- Whether a game gate's mask may go on or come off textures now: asked once
    -- per pass, and only when a glow has a gate.
    local canBind

    for key, overlay in pairs(only or overlayFrames) do
        if overlay:IsShown() and overlay._assignEntry then
            local entry = overlay._assignEntry
            local spellID = entry.spellID
            local mode = entry.mode or "ACTIVE"
            local onlyInCombat = entry.onlyInCombat == true

            local auraActive = false
            if spellID and spellID > 0 and mode ~= "USABLE" then
                local cache = ns._tickBlizzActiveCache
                if cache and cache[spellID] then
                    auraActive = true
                end
            end

            local shouldGlow, useExecuteGate, executeValue
            if mode == "USABLE" then
                local btnSid = UsableSpellOf(overlay)
                shouldGlow = false
                if btnSid then
                    shouldGlow, useExecuteGate, executeValue = UsablePressable(btnSid, entry.requirePower, entry.anyStance)
                end
            elseif mode == "MISSING" then
                shouldGlow = not auraActive
            else
                shouldGlow = auraActive
            end
            -- Health, second-buff (And), and hero talent conditions
            -- (EllesmereUICdmBarGlowConditions.lua)
            if entry.andMode or entry.heroTree or entry.healthBelow or entry.healthAbove then
                shouldGlow = ns.BarGlowCombine(entry, shouldGlow, ns._tickBlizzActiveCache)
            end
            -- WoW Forever: late in the Main Hand swing (EllesmereUICdmBarGlowSwing.lua)
            if shouldGlow and entry.swingWindow and ns.BarGlowSwingPass then
                shouldGlow = ns.BarGlowSwingPass(entry, overlay, UsableSpellOf)
            end

            if shouldGlow and onlyInCombat then
                shouldGlow = entering or InCombatLockdown() or UnitAffectingCombat("player") or false
            end

            -- At Stacks (ACTIVE mode only): fed to the gate(s) every tick
            -- regardless of state-change dedupe below, so the mask tracks a
            -- live stack count while the glow keeps running. A KNOWN count
            -- that fails the comparison stops the glow outright (Lua-side,
            -- cheap). A secret count goes straight to the native gates. An
            -- unknown count keeps the gate open while the game hides the
            -- aura's data (combat restrictions: the glow shows while the buff
            -- is up, as before); with no aura data at all the glow stays off.
            -- Where a count can hide, the game's own gate for the spell and
            -- comparison bounds the glow instead (EUI_CDM_BarGlowStackGate.lua):
            -- asked whether or not the glow is on, so its mask stays put across
            -- the buff's ups and downs; no Lua compare, and a gate of ours the
            -- glow's textures carry is held open. Its mask goes on and comes off
            -- the textures only while auras are not restricted: until then a
            -- glow whose textures do not carry it takes the plain read, and one
            -- whose textures still carry a gone gate's mask stays dark.
            local gateSt, gameMask, style
            local atStacks = mode ~= "MISSING" and mode ~= "USABLE" and entry.stackEnabled and spellID and spellID > 0
            local want = atStacks and ns.BarGlowStackGateMask
                and ns.BarGlowStackGateMask(spellID, entry.stackOperator or "gte", tonumber(entry.stackThreshold) or 2)
                or nil
            local had = gameMasks[key]
            if want or had then
                if canBind == nil then canBind = ns.BarGlowStackGateCanBind() == true end
                style = GlowStyleOf(overlay, entry)
                if had and had ~= want and canBind then
                    -- The gate went or changed: off the textures, and a lit glow
                    -- restarts without it.
                    StripGameMask(overlay, had)
                    gameMasks[key], armedStyle[key], had = nil, nil, nil
                    lastStates[key] = nil
                end
                if want and (had == nil or had == want) then
                    local armed = had == want and armedStyle[key] == style
                    if armed or canBind then
                        gameMask = want
                        -- A lit glow restarts to take it.
                        if not armed then lastStates[key] = nil end
                    end
                end
                if gameMask and shouldGlow and stackGates[key] then OpenStackGate(stackGates[key]) end
            end
            if shouldGlow and atStacks and not gameMask then
                local threshold = tonumber(entry.stackThreshold) or 2
                local operator = entry.stackOperator or "gte"
                gateSt = ConfigureStackGate(overlay, key, threshold, operator)
                -- Same sid/baseSID/linked resolution as auraActive above, so
                -- this matches whatever spellID the entry was saved against
                -- (a raw GetPlayerAuraBySpellID(spellID) query missed on the
                -- override/linked-id drift these tracked buffs can have).
                local stacks = ns._tickBlizzAuraStacks and ns._tickBlizzAuraStacks[spellID]
                -- Secret probe FIRST: any truthy/nil/relational test on a
                -- secret value hard-errors, not just `<`/`>=`.
                local secret = issecretvalue and issecretvalue(stacks)
                local feedValue
                -- 12.2 UNTAGGED [AuraData.applications]: once tagged, drop this branch.
                if IS_122 and secret then
                    -- 12.2: the gates cannot take it; fails open, as a hidden count does.
                    feedValue = gateSt.openValue
                elseif secret then
                    feedValue = stacks
                elseif stacks == nil then
                    local hidden = ns._tickBlizzAuraStacksHidden
                    if hidden and hidden[spellID] then
                        feedValue = gateSt.openValue
                    else
                        shouldGlow = false
                    end
                elseif not StackGlowMatches(stacks, operator, threshold) then
                    shouldGlow = false
                else
                    feedValue = stacks
                end
                if shouldGlow then
                    gateSt.gate:SetValue(feedValue)
                    if gateSt.gate2 then
                        -- Explicit branch: an `and feedValue or 1` form would test
                        -- a secret feedValue's truthiness and hard-error.
                        if operator == "eq" then
                            gateSt.gate2:SetValue(feedValue)
                        else
                            gateSt.gate2:SetValue(1)
                        end
                    end
                end
            end

            -- USABLE never uses the ACTIVE stack mask. Keep the player
            -- health mask independent and release this one on stance changes.
            local oldGate = executeGates[key]
            if shouldGlow and useExecuteGate then
                gateSt = ConfigureStackGate(overlay, key, 1, "gte", executeGates)
                gateSt.gate:SetValue(executeValue)
                if not gateSt.bound then
                    gateSt.bound = true
                    lastStates[key] = nil
                end
            elseif oldGate and oldGate.bound then
                oldGate.bound = false
                OpenStackGate(oldGate)
                lastStates[key] = nil
            end

            -- Health threshold: BarGlowCombine passes secret health, so the
            -- native gate masks the glow instead. Fed here and, between
            -- passes, from the health events (SyncHealthEvents).
            local healthGate
            if shouldGlow and healthBound[key] then
                local native, value = ns.BarGlowHealthNative(entry)
                if native then
                    healthGate = ConfigureStackGate(overlay, key, 1, "gte", healthGates)
                    healthGate.gate:SetValue(value)
                end
            end

            -- Both gates, whether or not they bound the glow now: a mask once
            -- bound stays on its textures.
            if shouldGlow then
                if stackGates[key] then FitStackGates(overlay, stackGates[key]) end
                if healthGates[key] then FitStackGates(overlay, healthGates[key]) end
            end

            -- Only update start/stop on state change (avoids restarting animations)
            local lit
            if shouldGlow ~= lastStates[key] then
                lastStates[key] = shouldGlow
                if shouldGlow then
                    StopNativeGlow(overlay)
                    lit = LightGlow(overlay, entry, style or GlowStyleOf(overlay, entry), gateSt, healthGate, gameMask)
                    if gameMask and lit ~= nil then
                        -- false: a texture refused it (drawn while restricted);
                        -- bound again once that lifts.
                        gameMasks[key], armedStyle[key] = gameMask, lit and style or nil
                    end
                else
                    StopNativeGlow(overlay)
                end
            end
            -- The game's gate, bindable now, on textures that do not all carry it
            -- and that no start above drew (the glow is off, or held back by Show
            -- Glows Only in Combat): drawn unseen and bound now, so a start while
            -- auras are restricted finds it in place.
            if gameMask and lit == nil and armedStyle[key] ~= style then
                local armed = LightGlow(overlay, entry, style, nil, nil, gameMask, true)
                if armed ~= nil then
                    gameMasks[key], armedStyle[key] = gameMask, armed and style or nil
                end
            end
        end
    end
end
ns.UpdateOverlayVisuals = UpdateOverlayVisuals

-- A combat edge, or the state at world entry (EUI_CDM_Events.lua): the bound Only
-- In Combat glows are decided again. A start is handed in, as InCombatLockdown() can
-- still read false while PLAYER_REGEN_DISABLED is handled; every other pass asks the
-- game, since the end of combat can come without its event (a death in an encounter).
function ns.BarGlowCombatEdge(state)
    if not next(combatBound) then return end
    entering = state
    UpdateOverlayVisuals(combatBound)
    entering = false
end

--- Rebuild overlays and force a visual update. keepLit: icons were only placed
--- again, so a glow that is lit and still fits its button keeps running.
function ns.RequestBarGlowUpdate(keepLit)
    if not keepLit then ForgetGlowStates() end
    SetupOverlays()
    UpdateOverlayVisuals()
end
-- Alias for backward compatibility with options code
ns.RequestUpdate = ns.RequestBarGlowUpdate

-------------------------------------------------------------------------------
--  Integration: called from main file's UpdateAllCDMBars tick
-------------------------------------------------------------------------------

-- Called once during CDMFinishSetup
function ns.InitBarGlows()
    SetupOverlays()
end
