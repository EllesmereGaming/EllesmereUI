if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local _, ns = ...
-- Born in this module's main chunk, so the aura containers it builds bill this
-- module (AuraKit's shared build scheduler).
local AKWorker = EllesmereUI.AuraKit.NewBuildWorker()

-- ===========================================================================
--  EllesmereUI CDM -- Custom Active State engine (isolated)
-- ===========================================================================
-- Draws OUR OWN icon (saturated, with its own duration swipe) on top of an
-- existing CDM icon while a custom "active window" is open, then hides it. It
-- NEVER modifies the underlying icon -- no desaturation, no swipe, no cooldown
-- changes; the underlying icon just sits beneath, covered while we are active.
--
-- Two rule sources:
--   1. Built-in rules (FAKE_ACTIVE_RULES) -- class/spec gated, can use an aura's
--      live remaining time (e.g. Aug Evoker Ebon Might).
--   2. User rules -- any cd/utility preset (trinket / potion / racial / custom
--      spell id) the player gives an "Active State" + timer to in the per-spell
--      menu. Stored at the PROFILE level keyed by spell (ns.GetCustomActiveStates),
--      so it travels with the spell across bars and specs. Triggered on use
--      (UNIT_SPELLCAST_SUCCEEDED); the entry's own Active Swipe / Active Glow /
--      Glow Effect Color fields style the overlay.
--
-- ISOLATION / ZERO-COST
--   * Built-in rules live in FAKE_ACTIVE_RULES below (one row each).
--   * Re-armed on every CDM full rebuild. If nothing is active for this spec /
--     profile, no events register and the engine is inert.
--
-- TAINT: trigger is a plain event; the overlay is entirely our own frames,
-- toggled by alpha (never Show/Hide). No Blizzard frame tables are written.
-- ===========================================================================

local GetTime                = GetTime
local UnitClass              = UnitClass
local GetSpecialization      = C_SpecializationInfo.GetSpecialization
local GetInventoryItemID     = GetInventoryItemID
local CreateFrame            = CreateFrame
local C_Timer                = C_Timer
local C_Item                 = C_Item
local C_SpellBook            = C_SpellBook
local wipe                   = wipe
local pcall                  = pcall
local type                   = type
local tonumber               = tonumber
local C_Container            = C_Container
local GetInventoryItemCooldown = GetInventoryItemCooldown
local GetPlayerAuraBySpellID = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID

-- 12.1 ONLY: engine-slot driver for aura-triggered built-in rules. Ebon Might
-- (395296) was removed from the never-secret list in build 68824, so
-- GetPlayerAuraBySpellID returns nothing for it in restricted content and the numeric
-- expirationTime window can never open mid-combat. The replacement rides a hidden
-- one-slot aura container (includeSpellIDs on the player -- helpful-on-assistable
-- passes the identity gate regardless of secrecy) whose slot subtree IS the active
-- display, engine-driven end to end: the button shows only while the aura is up,
-- SetIcon binds the aura's own texture, SetDurationCooldown renders the swipe from the
-- real duration object (extensions included), and SetDurationText drives the countdown
-- text -- all styled inside the creation window (the subtree is denied to addon code
-- afterward, reads and writes both). The legacy overlay frame stays permanently dark on
-- 12.1; it survives only for border raising and the shared settings plumbing in
-- ApplyToFrame. Declared here (above ApplyToFrame) so the consumer sites capture it as
-- an upvalue; defined after ApplyRule below.
local FA121

-- ---------------------------------------------------------------------------
--  BUILT-IN RULES
-- ---------------------------------------------------------------------------
-- spellID        the CDM icon to decorate (the ability icon's spellID)
-- class / spec   optional gates (spec = index 1..4)
-- trigger        "aura" | "cast" | function(api) -> expiry|true|nil
-- auraSpellID    (aura)  player buff whose expirationTime drives the window
-- triggerSpellID (cast)  spell whose cast opens the window (default = spellID)
-- duration       window seconds ("aura": fallback when the aura reports none)
local FAKE_ACTIVE_RULES = {
    -- Augmentation Evoker -- Ebon Might (real buff window, extend/drop aware).
    {
        spellID     = 395152,
        class       = "EVOKER",
        spec        = 3,
        trigger     = "aura",
        auraSpellID = 395296,
        duration    = 20,
    },
}

-- ---------------------------------------------------------------------------
--  State
-- ---------------------------------------------------------------------------
local _armed     = false
local _rules     = {}                                  -- all live rules this spec/profile
local _auraRules = {}                                  -- subset: aura trigger
local _customRules = {}                                -- subset: function trigger
local _castMap   = {}                                  -- castSpellID -> { rule, ... }
-- Cast rules with an item whose data had not loaded when they were mapped
-- (login, /reload): rule -> { itemID = true }. ITEM_DATA_LOAD_RESULT maps them
-- again as the data lands, registered only while a rule waits. Settled: the
-- items whose load answered since the last re-arm, never waited on again.
local _pendingCastRules = {}
local _settledCastItems = {}
local _needAura  = false
local _needCast  = false
local _windows   = setmetatable({}, { __mode = "k" })  -- rule -> { start, dur, expiry }
local _lastCast
local _events
local _ticker
local _api       = {}
local _overlays  = setmetatable({}, { __mode = "k" })  -- iconFrame -> overlay data

-- Cooldown-state effects (continuous, cooldown-driven; presets only).
local _cdStateRules = {}                                -- subset: a cd-state hide, glow or ready sound set
-- Same-frame coalescer for edge-driven cd-state evaluation. The engine owns
-- the edges (widget push = cooldown started, OnCooldownDone = cooldown ended),
-- so there is NO poll ticker: evaluation runs only when an edge fires.
local _cdEvalQueued = false
local _hasUserRules = false                             -- any profile (user) rule armed, or a slot with settings
-- Any cd-state rule on Hidden Until Usable: its proc edges change only
-- usability, so SPELL_UPDATE_USABLE joins the edges while one exists. Any on
-- Hidden Outside Form/Stance: UPDATE_SHAPESHIFT_FORM, likewise, and the
-- player's UNIT_AURA for a powershift, whose return fires no form event
-- (_formSeen: the form ID at the last form edge). The form rules whose
-- answers hang on a druid exception aura (_formAuraRules) re-evaluate alone
-- when the UNIT_AURA payload shows one coming or going (ns.CdmFormAuraEdge).
local _needUsable, _needForms, _needFormAuras, _formSeen = false, false, false, nil
-- Any cd-state rule with a Stance Bar hide (EllesmereUICdmStanceBar.lua): a
-- stance bar page change (UPDATE_BONUS_ACTIONBAR, UPDATE_STEALTH for Prowl),
-- and the player's UNIT_AURA for a WoW Forever druid's powershift.
local _needStance = false
local _formAuraRules = {}
local _formAuraQueued = false
-- The cd-state rules on Hidden Until Castable (CD_STATE_HIDE power; spells
-- only): the player's power joins the edges while one exists. Power moves on
-- every frame while a resource regenerates or decays, so its events only ask
-- these rules, once a frame (_power.Flush), and a rule is evaluated when its
-- "cannot cast" answer flipped (rule._castNo, the last one).
local _power = { rules = {} }

-- CD-ready sound "armed" state, keyed by ability so it survives the rule-object
-- churn of FakeActive_Rearm (rebuilds are frequent in M+ and would otherwise eat
-- the ready edge). Empty at login, so an already-ready preset never false-fires.
local _cdrArmedByKey = {}

-- Forward declarations
local GetOverlay, ResolveSwipeColor, IconTexture, ApplyToFrame, ApplyRule, RaiseOverlayBorders, RestoreOverlayBorders
local EnsureTicker, OpenWindow, CloseWindow, CloseAll, CastWindow
local OpenFromAura, EvalCustom, InitialStamp, OnEvent, UpdateListeners
local ResolveCastSpells, PresetAltItemIDs, RetryPendingCasts
local PresetOnCD, ApplyCdState, RestoreAllCdState, EvalCdStateNow, QueueCdStateEval, QueueFormAuraEval

-- ---------------------------------------------------------------------------
--  Icon identity: slot key <-> equipped item key
-- ---------------------------------------------------------------------------
-- The same icon can be named by two different tokens. An equipped trinket is
-- -itemID in the settings store (ResolveCustomActiveKey maps a slot frame to
-- the equipped item so each item tracks separately) and -13/-14 on the slot frame
-- itself. Which token a RULE ends up with depends on whether equipment data was
-- readable at re-arm -- and at login it is not: GetInventoryItemID returns nil, the
-- equipped-trinket skip in Rearm does not fire, and the rule is keyed -itemID while the
-- frame that renders moments later carries -13. Nothing reconciled them, so the rule
-- sat armed against an icon that did not exist for the rest of the session; any
-- settings touch re-armed with equipment present and it started working, which is the
-- "dead until I open the setting again" report.
--
-- Comparing through this map fixes every ordering variant at once, because it
-- resolves at MATCH time (frames render long after equipment is available)
-- rather than at arm time. Kept as a table so the hot loops below cost a
-- lookup rather than an API call per frame per rule.
local _slotItemKey = {}
-- Equipment slots whose worn item had settings of its own at the last re-arm.
local _slotOwnEntry = {}

-- EVERY equipment slot, not just the trinkets. ns.SlotIDFromKey accepts any
-- key in ns.INV_SLOT_NAMES (18 slots), ResolveCustomActiveKey resolves any of
-- them to the equipped item, and the per-spell menu chains per-item settings
-- over any of them -- so an on-use head piece or weapon has the identical
-- two-token problem a trinket does. Driving off the same table the rest of the
-- module uses keeps the two from drifting apart again.
local function RefreshSlotItemKeys()
    wipe(_slotItemKey)
    local slots = ns.INV_SLOT_NAMES
    if not slots then return end
    for slot in pairs(slots) do
        local id = GetInventoryItemID and GetInventoryItemID("player", slot)
        if id then _slotItemKey[-slot] = -id end
    end
end

-- Refreshed lazily while empty (covers the login window, where re-arm ran
-- before equipment was readable) and on every equipment change.
--
-- The throttle matters because an EMPTY map re-reads on EVERY call, and the callers are
-- hot: EvalCdStateNow runs on a 0.12s ticker and asks once per icon per rule.
-- Unthrottled that is a wipe plus a slot sweep hundreds of times a second for as long
-- as the map stays empty. It only ever engages while empty, so a character wearing
-- anything at all never reaches it -- which is also why widening the sweep above
-- shrinks this window to the brief login gap it was written for.
local _slotKeyNextTry = 0
local function KeyMatches(ruleKey, frameKey)
    -- An icon with no resolved identity matches NO rule. fc.spellID is nil for a
    -- window on every rebuild: BuildAllCDMBars clears it on each live icon, and
    -- FullCDMRebuild re-arms (which evaluates every rule) before the reanchor
    -- re-stamps it. Without this guard both lookups below fall through to
    -- nil == nil, so EVERY user rule claimed EVERY identity-less icon and any
    -- Hidden (CD Ready / On CD) rule alpha-0'd unrelated potions and trinkets.
    if ruleKey == nil or frameKey == nil then return false end
    if ruleKey == frameKey then return true end
    if not next(_slotItemKey) then
        local now = GetTime()
        if now >= _slotKeyNextTry then
            _slotKeyNextTry = now + 0.2
            RefreshSlotItemKeys()
        end
    end
    return _slotItemKey[frameKey] == ruleKey or _slotItemKey[ruleKey] == frameKey
end

-- ---------------------------------------------------------------------------
--  Overlay icon: one per underlying icon frame, pooled. Toggled by alpha only.
-- ---------------------------------------------------------------------------
GetOverlay = function(iconFrame)
    local o = _overlays[iconFrame]
    if o then return o end
    o = {}
    local lvl = (iconFrame:GetFrameLevel() or 0) + 20

    local f = CreateFrame("Frame", nil, iconFrame)
    f:SetAllPoints(iconFrame)
    f:SetFrameLevel(lvl)
    f:SetAlpha(0)
    o.frame = f

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(f)
    o.icon = icon
    -- Blizzard Style: the copy rounds off with the art it copies (the
    -- viewer's mask on pooled frames, ours on own frames).
    if ns.CdmBlizzIcons and ns.CdmBlizzIcons() and ns.CdmBlizzIconMask then
        local m = ns.CdmBlizzIconMask(iconFrame)
        if m then pcall(icon.AddMaskTexture, icon, m) end
    end

    local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    cd:SetAllPoints(f)
    cd:SetFrameLevel(lvl + 1)
    cd:SetDrawEdge(false)
    cd:SetDrawBling(false)
    cd:SetHideCountdownNumbers(false)
    cd:SetSwipeTexture("Interface\\AddOns\\EllesmereUI\\media\\white-square.png")
    o.cd = cd

    -- Own glow frame for ns.ApplyActiveOverlays (never collides with the real
    -- active-state path's fd.glowOverlay).
    local glow = CreateFrame("Frame", nil, f)
    glow:SetAllPoints(f)
    glow:SetFrameLevel(lvl + 4)
    glow:SetAlpha(0)
    o.glowOverlay = glow

    _overlays[iconFrame] = o
    return o
end

-- ---------------------------------------------------------------------------
--  While an overlay is open it sits ABOVE the underlying icon (so it covers the
--  real icon + its swipe). Temporarily lift the icon's border frame(s) above the
--  overlay so the active swipe never paints over the border; restore on close.
--  "Show Behind" borders (bd.borderBehind) are intentionally behind the icon, so
--  leave those alone.
-- ---------------------------------------------------------------------------
RaiseOverlayBorders = function(iconFrame, o, bd)
    if o._brdRaised then return end
    local lvl = o.frame:GetFrameLevel() + 2
    local fd  = ns._hookFrameData and ns._hookFrameData[iconFrame]
    local ifc = ns._ecmeFC and ns._ecmeFC[iconFrame]
    if fd and fd.borderFrame and not (bd and bd.borderBehind) then
        o._brdSavedLvl = fd.borderFrame:GetFrameLevel()
        pcall(fd.borderFrame.SetFrameLevel, fd.borderFrame, lvl)
    end
    if ifc and ifc.shapeBorderFrame then
        o._sbSavedLvl = ifc.shapeBorderFrame:GetFrameLevel()
        pcall(ifc.shapeBorderFrame.SetFrameLevel, ifc.shapeBorderFrame, lvl)
    end
    o._brdRaised = true
end

RestoreOverlayBorders = function(iconFrame, o)
    if not o._brdRaised then return end
    local fd  = ns._hookFrameData and ns._hookFrameData[iconFrame]
    local ifc = ns._ecmeFC and ns._ecmeFC[iconFrame]
    if fd and fd.borderFrame and o._brdSavedLvl then
        pcall(fd.borderFrame.SetFrameLevel, fd.borderFrame, o._brdSavedLvl)
    end
    if ifc and ifc.shapeBorderFrame and o._sbSavedLvl then
        pcall(ifc.shapeBorderFrame.SetFrameLevel, ifc.shapeBorderFrame, o._sbSavedLvl)
    end
    o._brdSavedLvl, o._sbSavedLvl, o._brdRaised = nil, nil, false
end

-- Active swipe color: class, custom, or default gold. Drives our own swipe.
ResolveSwipeColor = function(ss)
    local cr, cg, cb
    if ss and ss.activeSwipeClassColor then
        local _, ct = UnitClass("player")
        if ct then
            local cc = EllesmereUI.GetOwnClassColor(ct)
            if cc then cr, cg, cb = cc.r, cc.g, cc.b end
        end
    end
    cr = cr or (ss and ss.activeSwipeR) or 1
    cg = cg or (ss and ss.activeSwipeG) or 0.776
    cb = cb or (ss and ss.activeSwipeB) or 0.376
    local ca = (ss and ss.activeSwipeA) or 0.7
    return cr, cg, cb, ca
end

-- Copy the underlying icon's texture + crop so the overlay looks identical
-- (works for both Blizzard pool frames .Icon and our preset frames ._tex).
IconTexture = function(iconFrame, o, rule)
    local src = iconFrame.Icon or iconFrame._tex
    if src and src.GetTexture then
        local t = ns.CdmArtOf(src)
        if t then
            o.icon:SetTexture(t)
            o.icon:SetTexCoord(src:GetTexCoord())
            return
        end
    end
    if rule.spellID and rule.spellID > 0 and C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(rule.spellID)
        o.icon:SetTexture(info and info.iconID)
        o.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

-- Threshold Text block for one rule's overlay countdown. Per-spell Threshold Text covers
-- the ACTIVE STATE countdown as well as cooldown and recharge, but a USER rule's styling
-- block is its customActiveStates entry, which carries threshold keys only when they were
-- set from the preset/custom menu -- a threshold set on the SPELL lives in the family
-- entry and would never reach these overlays. Fall through to the shared resolver, which
-- reads family first then cas. Returns ss untouched when it already arms the feature, and
-- when nobody uses it (session gate), so non-users pay nothing.
local function ThresholdFor(frame, rule, ss)
    if (tonumber(ss and ss.thresholdSeconds) or 0) > 0 then return ss end
    if not (ns._cdmAnyThresholdText and ns.ResolveThresholdTextSettings) then return ss end
    local fcT = frame and ns._ecmeFC and ns._ecmeFC[frame]
    local bkT = fcT and fcT.barKey
    return ns.ResolveThresholdTextSettings(frame, rule.spellID,
        bkT and ns.GetBarSpellData and ns.GetBarSpellData(bkT), bkT)
end

-- The overlay's active glow (drawn on its own glow frame) holds the icon's
-- non-Blackout CD-state glow back, as the native active-state glow does:
-- ns.StartCdGlow reads fd._faActiveGlow from the icon's own frame data. `on`
-- is true only while that glow is lit AND the overlay renders (12.1 slot mode
-- keeps the overlay dark). Edge-gated: the rising edge takes down a CD-state
-- glow on the shared overlay and marks it owed, the falling edge relights it.
local function HoldCdGlow(iconFrame, on)
    local fd = ns._hookFrameData and ns._hookFrameData[iconFrame]
    if not fd or (fd._faActiveGlow or false) == on then return end
    fd._faActiveGlow = on or nil
    if on then
        -- A lit Blackout owns the memo (the active glow never holds it
        -- back): never clear the memo out from under it.
        local go = fd.glowOverlay
        local bo = fd.blackoutOverlay
        if go and go._glowActive and (fd._cdStateGlowOn or fd._presetCdGlowOn)
           and not (fd.procGlowActive or fd._activeGlowOn)
           and not (bo and bo._glowActive) then
            ns.StopNativeGlow(go)
            fd._cdStateGlowOn = false
            fd._presetCdGlowOn = false
            fd._cdGlowOwed = true
        end
    elseif fd._cdGlowOwed then
        ns.CdGlowKick(iconFrame)
    end
end

-- ---------------------------------------------------------------------------
--  Show / hide the overlay on a single icon frame.
-- ---------------------------------------------------------------------------
ApplyToFrame = function(iconFrame, rule, win)
    local o = GetOverlay(iconFrame)
    -- Bar data + per-spell settings. User rules carry their own styling entry
    -- (profile-level, travels with the spell); built-in rules (e.g. Ebon Might)
    -- read the bar's per-spell settings. barData is needed either way for the
    -- overlay's shape geometry, so resolve it unconditionally.
    local fc = ns._ecmeFC and ns._ecmeFC[iconFrame]
    local barKey = fc and fc.barKey
    local bd = barKey and ns.barDataByKey and ns.barDataByKey[barKey]
    local ss = rule.cas
    if not ss then
        local sd = barKey and ns.GetBarSpellData and ns.GetBarSpellData(barKey)
        if ns.ResolveSpellSettings then
            ss = ns.ResolveSpellSettings(iconFrame, rule.spellID, sd, barKey)
        end
    end

    -- "Hide Active State" dropdown -> never show the overlay.
    local hidden = ss and ss.activeSwipeMode == "none"

    if win and not hidden then
        o._rule = rule  -- remembered so a live restyle can re-sync this overlay
        IconTexture(iconFrame, o, rule)
        -- Mirror the underlying icon's custom shape onto our overlay so a shaped
        -- icon stays shaped (mask + swipe), then lift the border above us.
        if ns.ApplyShapeToOverlay then ns.ApplyShapeToOverlay(iconFrame, o.icon, o.cd, bd) end
        RaiseOverlayBorders(iconFrame, o, bd)
        o.icon:SetDesaturated(false)
        local cr, cg, cb, ca = ResolveSwipeColor(ss)
        o.cd:SetSwipeColor(cr, cg, cb, ca)
        -- Per-spell Reverse Swipe: flip our active swipe's fill direction, the
        -- same setting the underlying icon honors (ss covers both sources: the
        -- resolved per-spell block for built-in rules, the customActiveStates
        -- entry for user rules). Gated by the session flag so it stays zero
        -- cost for anyone who never enables it; the flag is monotonic, so a
        -- toggle-off still passes through here and resets the pooled overlay.
        if ns._cdmAnyReverseSwipe then
            o.cd:SetReverse((ss and ss.reverseSwipe) and true or false)
        end
        o.cd:SetCooldown(win.start, win.dur)
        o._ss = ss
        -- Match the icon's Duration Text settings on our own countdown number;
        -- otherwise it renders in Blizzard's default font.
        if ns.StyleOverlayCooldownText then
            ns.StyleOverlayCooldownText(o.cd, bd, ss, iconFrame:GetScale())
        end
        -- Per-spell Threshold Text: the overlay countdown renders through the
        -- engine formatter (decimals / color change below the spell's Threshold
        -- Seconds). ss is the same block the swipe styling reads -- the user
        -- rule's customActiveStates entry, or the resolved per-spell settings
        -- for built-in rules. Gated = zero cost when unused; the apply helper
        -- only touches widgets it manages, and StyleOverlayCooldownText (above)
        -- already set the countdown numbers per the Duration Text state.
        if ns._cdmAnyThresholdText and ns.ApplyThresholdFormatter then
            ns.ApplyThresholdFormatter(o.cd, ThresholdFor(iconFrame, rule, ss))
        end
        -- Feed the active glow + border the underlying icon's shape / border so
        -- Shape Glow masks to the shape (it reads the shape from its glow frame's
        -- parent FC) and Active Border can recolor the real (now-raised) border.
        local ufd  = ns._hookFrameData and ns._hookFrameData[iconFrame]
        local uifc = ns._ecmeFC and ns._ecmeFC[iconFrame]
        o.borderFrame = (ufd and ufd.borderFrame) or nil
        local gfc = ns.FC and ns.FC(o.frame)
        if gfc then
            gfc.shapeApplied = (uifc and uifc.shapeApplied) or nil
            gfc.shapeName    = (uifc and uifc.shapeName) or nil
            gfc.shapeMask    = (uifc and uifc.shapeMask) or nil
            gfc.shapeBorder  = (uifc and uifc.shapeBorder) or nil
        end
        if ns.ApplyActiveOverlays then ns.ApplyActiveOverlays(o.frame, o, ss, true, bd) end
        local slotMode = (win.fa121 and FA121) and true or false
        if slotMode then
            -- 12.1 slot mode: the slot subtree renders the active display;
            -- Attach positions it and parks this legacy overlay at alpha 0.
            FA121.Attach(iconFrame, o, rule, ss, bd)
        else
            o.frame:SetAlpha(1)
        end
        HoldCdGlow(iconFrame, o._activeGlowOn == true and not slotMode)
    else
        o._rule = nil
        o._ss = nil
        RestoreOverlayBorders(iconFrame, o)
        if ns.ApplyActiveOverlays then ns.ApplyActiveOverlays(o.frame, o, ss, false, bd) end
        HoldCdGlow(iconFrame, false)
        o.cd:Clear()
        o.frame:SetAlpha(0)
        if FA121 then FA121.Detach(o) end
    end
end

-- User active states belong only to frames we inject. Removing a custom spell
-- clears its customSpellIDs tag but preserves its profile-level settings for
-- moves between bars. Those settings must not decorate a native viewer icon
-- when the spell is later added through normal CDM tracking.
local function IsInjectedFrame(f)
    if f._isCustomSpellFrame or f._isRacialFrame or f._isPresetFrame
       or f._isItemPresetFrame or f._isTrinketFrame then
        return true
    end
    -- Blizzard's own potion / healthstone row claimed under an item preset key
    -- (EUI_CDM_HookReanchor.lua, Phase 1) renders as that preset: its settings
    -- are the preset menu's, like a racial Blizzard tracks natively.
    local fc = ns._ecmeFC and ns._ecmeFC[f]
    return ns.IsItemPresetKey(fc and fc.spellID)
end
ns.CdmIsInjectedFrame = IsInjectedFrame

-- BUILT-IN rules only ever target native viewer entries, so they only match
-- icons on the three native bars. Guards against a stale cached spellID on a
-- Blizzard-pool-reused icon frame matching a custom bar it never belonged to
-- (field: Ebon Might's built-in overlay painting a custom-bar potion slot
-- after icon-size/glow adjustments forced frame reuse). USER rules are
-- deliberately NOT scoped: they are barKey-less by design and follow the
-- injected spell to whichever bar hosts it (see the AddUserRule contract below).
-- Restrict their frame kind, not their bar, so native icons cannot inherit an
-- orphaned custom timer while custom-bar presets keep their active states.
local NATIVE_VIEWER_BARKEYS = { cooldowns = true, utility = true, buffs = true }

-- Apply (or clear) a rule on every matching live icon. A rule with .barKey
-- only matches icons on that bar; a user rule matches any bar; a built-in
-- rule matches native viewer bars only.
ApplyRule = function(rule, win)
    local icons = ns.cdmBarIcons
    local FCt = ns._ecmeFC
    if not icons or not FCt then return end
    local sid = rule.spellID
    for _, list in pairs(icons) do
        for i = 1, #list do
            local f = list[i]
            local fc = f and FCt[f]
            local barScopeOK
            if rule.barKey then
                barScopeOK = fc and fc.barKey == rule.barKey
            elseif rule.user then
                barScopeOK = fc ~= nil and IsInjectedFrame(f)
            else
                barScopeOK = fc and fc.barKey and NATIVE_VIEWER_BARKEYS[fc.barKey]
            end
            if barScopeOK and KeyMatches(sid, fc.spellID) then
                ApplyToFrame(f, rule, win)
                if ns._fakeActiveDebug then
                    print(("|cff0cd29fEUI FakeActive|r %s sid=%s"):format(
                        win and "ON " or "off", tostring(sid)))
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
--  FA121 (12.1 only; see the declaration comment near the top). One state
--  entry per aura rule: { proxy, container, btn, cd, built, queued, armed,
--  o, iconFrame }. The container is built ONCE per rule through the AuraKit
--  scheduler (container shells are OOC-only; a job queued in combat holds to
--  regen) and parked by hiding the proxy -- a hidden container fully
--  unregisters its events, so the parked state costs nothing.
-- ---------------------------------------------------------------------------
    FA121 = { byRule = {} }
    local FA121_WIN = { fa121 = true, start = 0, dur = 0, expiry = 0 }

    local function St(rule)
        local st = FA121.byRule[rule]
        if not st then st = {}; FA121.byRule[rule] = st end
        return st
    end

    -- NO Lua presence signal exists: the button AND every child created in its creation
    -- window are denied to addon code afterward (field-mapped 2026-07-22 -- reads and
    -- writes both). The design therefore keeps the entire active display INSIDE the
    -- slot subtree, engine-driven end to end: visibility (button shown only while the
    -- aura is up), icon (SetIcon) and swipe (SetDurationCooldown) all render without
    -- any addon code running. The legacy overlay (o.frame) stays alpha 0 on
    -- 12.1 -- it exists only so RaiseOverlayBorders and settings plumbing
    -- keep working through the shared ApplyToFrame path.

    function FA121.Attach(iconFrame, o, rule, ss, bd)
        local st = St(rule)
        st.o, st.iconFrame = o, iconFrame
        if not st.built then
            -- Slot not built yet (queued; held to regen when queued in
            -- combat): stay dark until the build tail re-arms.
            o.frame:SetAlpha(0)
            return
        end
        -- Repositioning is ALWAYS a proxy move: the slot button anchored
        -- SetAllPoints(proxy) once in its creation window, and the proxy is our frame
        -- -- legal any time, icon churn included. Parent to the ICON FRAME, never to
        -- o.frame: the legacy overlay is held at alpha 0 on 12.1 and children inherit
        -- EFFECTIVE alpha -- a proxy under o.frame renders the whole engine subtree
        -- invisible (field-hit 2026-07-22: everything worked, at alpha 0).
        st.proxy:SetParent(iconFrame)
        st.proxy:ClearAllPoints()
        st.proxy:SetAllPoints(iconFrame)
        st.proxy:Show()
        -- One container-level set lifts the whole engine subtree (buttons
        -- keep relative levels), seating the swipe in the overlay band.
        st.container:SetFrameLevel(o.frame:GetFrameLevel() + 1)
        -- Best-effort live restyle of the engine-bound cooldown. FIELD
        -- LESSON (68824): SetDurationCooldown takes ownership -- touching
        -- the region outside the creation window is forbidden-object
        -- access, so the cooldown was fully styled at build time and this
        -- block is optional polish: attempted once, abandoned on denial.
        if st.cd and not st.cdLocked then
            local ok = pcall(st.cd.SetSwipeColor, st.cd, ResolveSwipeColor(ss))
            if ok then
                if ns._cdmAnyReverseSwipe then
                    pcall(st.cd.SetReverse, st.cd, (ss and ss.reverseSwipe) and true or false)
                end
                if ns.ApplyShapeToOverlay then
                    pcall(ns.ApplyShapeToOverlay, iconFrame, o.icon, st.cd, bd)
                end
                if ns.StyleOverlayCooldownText then
                    pcall(ns.StyleOverlayCooldownText, st.cd, bd, ss, iconFrame:GetScale())
                end
                if ns._cdmAnyThresholdText and ns.ApplyThresholdFormatter then
                    pcall(ns.ApplyThresholdFormatter, st.cd, ThresholdFor(iconFrame, rule, ss))
                end
            else
                st.cdLocked = true
                if ns._fakeActiveDebug then
                    print("|cff0cd29fEUI FakeActive|r fa121 cd engine-locked (build-time styling only)")
                end
            end
        end
        -- The legacy overlay never renders on 12.1 (the slot subtree IS the
        -- active display); keep it dark regardless of what earlier paths
        -- set. Plain write -- always legal on our frame.
        o.frame:SetAlpha(0)
    end

    -- Close-branch handoff from ApplyToFrame: park the proxy so the engine
    -- subtree renders nothing (covers rule unarm AND "Hide Active State").
    function FA121.Detach(o)
        for _, st in pairs(FA121.byRule) do
            if st.o == o then
                st.o, st.iconFrame = nil, nil
                if st.proxy then st.proxy:Hide() end
            end
        end
    end

    local function Build(rule, st)
        local AK = EllesmereUI.AuraKit
        if st.built or not AK then return end
        AK.styles["cdm:fa121"] = AK.styles["cdm:fa121"]
            or { noRegions = true, width = 1, height = 1 }
        if not st.proxy then
            st.proxy = CreateFrame("Frame", nil, UIParent)
            st.proxy:Hide()
        end
        -- Resolve the rule's styling NOW (build runs at rearm time, when the
        -- icon usually exists) so the slot cooldown can be styled INSIDE the
        -- creation window. FIELD LESSON (68824): a region handed to an
        -- engine binding (SetDurationCooldown) is forbidden to addon code
        -- after initializeFrame returns -- even out of combat -- so
        -- creation-window styling is the only guaranteed styling.
        local ss, bd, scale = nil, nil, 1
        do
            local icons, FCt = ns.cdmBarIcons, ns._ecmeFC
            if icons and FCt then
                for _, list in pairs(icons) do
                    for i = 1, #list do
                        local f = list[i]
                        local fc = f and FCt[f]
                        -- Native-bars-only, same scope as ApplyRule's built-in
                        -- arm: this walk only ever runs for built-in engine-slot
                        -- rules, and a stale cached spellID on a reused custom-
                        -- bar frame must not donate srcFrame/crop/styling here.
                        if fc and fc.barKey and NATIVE_VIEWER_BARKEYS[fc.barKey]
                           and KeyMatches(rule.spellID, fc.spellID) then
                            local barKey = fc.barKey
                            bd = barKey and ns.barDataByKey and ns.barDataByKey[barKey]
                            ss = rule.cas
                            if not ss and ns.ResolveSpellSettings then
                                local sd = barKey and ns.GetBarSpellData and ns.GetBarSpellData(barKey)
                                ss = ns.ResolveSpellSettings(f, rule.spellID, sd, barKey)
                            end
                            scale = f:GetScale() or 1
                            -- Bake the underlying icon's crop for the engine
                            -- icon (and remember the frame for shape masks).
                            st.srcFrame = f
                            local src = f.Icon or f._tex
                            if src and src.GetTexCoord then
                                local ok, a1, a2, a3, a4, a5, a6, a7, a8 = pcall(src.GetTexCoord, src)
                                if ok and a1 then
                                    st.srcCoords = { a1, a2, a3, a4, a5, a6, a7, a8 }
                                end
                            end
                            break
                        end
                    end
                    if ss or bd then break end
                end
            end
        end
        -- No icon found = CDM bars not built yet (login race) OR the spell
        -- is not on any bar. Do NOT build: every baked decision (the text gate, fonts,
        -- swipe color, crop) resolved nil and would be wrong for the whole session
        -- (built latches). The rescan retries re-queue the build; once the icon exists,
        -- everything bakes from real settings. Field-hit as "swipe works, no text" in
        -- sessions where the build outran bar construction.
        if not st.srcFrame then return end
        local container = AK.CreateContainerShell(st.proxy, { point = { "CENTER" } })
        AK.AddSlotToContainer(container, {
            key = "fa",
            filter = { "HELPFUL" },
            -- Helpful spellID includes on the player pass the identity gate
            -- regardless of the spell's secrecy flag.
            candidateFilters = { includeSpellIDs = { [rule.auraSpellID] = true } },
            style = "cdm:fa121",
            extraInit = function(button)
                -- Creation window: the only legal moment for button-level wiring AND
                -- (per the field lessons above) the only reliable window for touching
                -- ANYTHING in this subtree -- post-window reads AND writes on the
                -- button and its children are denied. Therefore the subtree is entirely
                -- self-sufficient: the ENGINE drives visibility (button shown only
                -- while the aura is up), the icon (SetIcon binds the aura's own
                -- texture) and the swipe (SetDurationCooldown from the real duration
                -- object, extensions included). No Lua signal, no slave. Two-point
                -- anchoring sizes the button by anchors forever.
                button:SetAllPoints(st.proxy)
                if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
                -- Saturated icon: engine-bound, engine-shown. Zoom baked
                -- from the underlying CDM icon when it existed at build.
                local tex = button:CreateTexture(nil, "ARTWORK")
                tex:SetAllPoints(button)
                if st.srcCoords then
                    -- 8-value corner form, straight from the source icon.
                    tex:SetTexCoord(unpack(st.srcCoords))
                else
                    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                end
                local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
                cd:SetAllPoints(button)
                cd:SetDrawEdge(false)
                cd:SetDrawBling(false)
                cd:SetHideCountdownNumbers(false)
                cd:SetSwipeTexture("Interface\\AddOns\\EllesmereUI\\media\\white-square.png")
                cd:SetFrameLevel(button:GetFrameLevel() + 1)
                local cr, cg, cb, ca = ResolveSwipeColor(ss)
                cd:SetSwipeColor(cr, cg, cb, ca)
                if ss and ss.reverseSwipe then cd:SetReverse(true) end
                if ns.StyleOverlayCooldownText then
                    pcall(ns.StyleOverlayCooldownText, cd, bd, ss, scale)
                end
                if ns.ApplyThresholdFormatter then
                    -- Resolve INSIDE the protection: an argument expression evaluates before pcall
                    -- is entered, and a throw in this creation window takes the whole slot down
                    -- (its swipe with it), not just the countdown text.
                    local okT, ttB = pcall(ThresholdFor, st.srcFrame, rule, ss)
                    pcall(ns.ApplyThresholdFormatter, cd, okT and ttB or ss)
                end
                if ns.ApplyShapeToOverlay and st.srcFrame then
                    pcall(ns.ApplyShapeToOverlay, st.srcFrame, tex, cd, bd)
                end
                -- Duration text: engine-bound cooldowns render NO widget countdown
                -- (time display belongs to the SetDurationText binding -- the AuraKit
                -- rule), so register a dedicated FontString styled like the icon's
                -- cooldown text. Only when the resolved cooldown-text setting is on:
                -- the engine SetText()s every REGISTERED string, and a no-text config
                -- should carry no binding at all. Fonted BEFORE registration (an
                -- unfonted registered FS hard-errors inside the engine).
                local showCD = ns.CdmDurationTextOn(bd)
                if ss and ss.showCooldownText ~= nil then showCD = ss.showCooldownText end
                if showCD then
                    -- ARMORED: an uncaught error inside initializeFrame aborts the
                    -- engine's whole CreateFrameBatch and kills the slot declaration
                    -- (and every declaration after it). Text is optional polish -- it
                    -- must never take the swipe down with it. Failures land in
                    -- st.fsErr for the debug dump.
                    local okFS, errFS = pcall(function()
                        -- Text CARRIER above the cooldown: regions created
                        -- on a Cooldown render UNDER its swipe (the classic
                        -- gotcha -- field-hit here as "healthy dump, no
                        -- text"). Same pattern as AuraKit's stackCarrier.
                        local tc = CreateFrame("Frame", nil, button)
                        tc:SetAllPoints(button)
                        tc:SetFrameLevel(cd:GetFrameLevel() + 5)
                        local fs = tc:CreateFontString(nil, "OVERLAY")
                        local cdFont = (EllesmereUI.GetFontPath("cdm"))
                            or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
                        local fsScale = (scale and scale > 0.01) and scale or 1
                        local cdSize = ((ss and ss.cooldownFontSize) or (bd and bd.cooldownFontSize) or 12) / fsScale
                        if EllesmereUI.ApplyIconTextFont then
                            EllesmereUI.ApplyIconTextFont(fs, cdFont, cdSize, "cdm")
                        else
                            fs:SetFont(cdFont, cdSize, "OUTLINE")
                        end
                        fs:SetTextColor(
                            (ss and ss.cooldownTextR) or (bd and bd.cooldownTextR) or 1,
                            (ss and ss.cooldownTextG) or (bd and bd.cooldownTextG) or 1,
                            (ss and ss.cooldownTextB) or (bd and bd.cooldownTextB) or 1)
                        ns.AnchorCooldownText(fs, cd,
                            (ss and ss.cooldownTextPosition) or (bd and bd.cooldownTextPosition) or "center",
                            (ss and ss.cooldownTextX) or (bd and bd.cooldownTextX) or 0,
                            (ss and ss.cooldownTextY) or (bd and bd.cooldownTextY) or 0)
                        local AK2 = EllesmereUI.AuraKit
                        local fmt = AK2 and AK2.GetDurationFormatter and AK2.GetDurationFormatter()
                        -- 68914 schema key (textFormatter); BuildDurationTextOpts
                        -- when available, bare table fallback otherwise.
                        local opts
                        if AK2 and AK2.BuildDurationTextOpts then
                            opts = AK2.BuildDurationTextOpts(fmt)
                        else
                            opts = { textFormatter = fmt }
                        end
                        if AK2 and AK2.SetDurationTextSafe then
                            AK2.SetDurationTextSafe(button, fs, opts)
                        else
                            button:SetDurationText(fs, opts)
                        end
                    end)
                    if not okFS then st.fsErr = errFS end
                end
                button:SetIcon(tex)
                button:SetDurationCooldown(cd)
                st.btn, st.cd = button, cd
            end,
        })
        AK.FinishContainer(container, "player")
        st.container = container
        st.built = true
    end

    local function EnsureBuilt(rule)
        local st = St(rule)
        if st.built or st.queued then return end
        local AK = EllesmereUI.AuraKit
        if not (AK and AK.QueueBuildJob) then return end
        st.queued = true
        AKWorker:Queue(function()
            st.queued = nil
            Build(rule, st)
            -- Rescan ONLY after a build that actually completed (it attaches
            -- the fresh slot to the live icon). A BAILED build (icon not on
            -- any bar yet -- or ever) must NOT rescan from its own job tail:
            -- Rescan re-queues the build for unbuilt armed rules, so the tail
            -- call turned every permanent bail into a self-feeding job loop
            -- that burned the scheduler's full per-frame budget forever
            -- (field: Aug Evoker Ebon Might rule = 50% idle CPU + login and
            -- post-combat turbo-window FPS drops). Bailed builds retry on
            -- the EXTERNAL staggered rescans (PEW/rearm + 3s/8s), which are
            -- finite by design.
            if st.armed and st.built then FA121.Rescan() end
        end, "cdm:fa121-shell")
    end

    function FA121.Rescan()
        for rule, st in pairs(FA121.byRule) do
            if st.armed then
                -- A build that bailed (icon not yet created) retries here;
                -- EnsureBuilt's queued flag dedupes in-flight jobs.
                if not st.built then EnsureBuilt(rule) end
                ApplyRule(rule, FA121_WIN)
            end
        end
    end

    local function AnyArmed()
        for _, st in pairs(FA121.byRule) do
            if st.armed then return true end
        end
        return false
    end

    -- Rearm integration: BeginSweep marks every entry unwanted, Want re-marks
    -- (and builds) the rules the new spec keeps, EndSweep parks the rest and
    -- re-arms the wanted ones. The delayed rescan mirrors InitialStamp's 3s
    -- login retry, which never covers slot rules (they are not in _rules).
    function FA121.BeginSweep()
        for _, st in pairs(FA121.byRule) do st.armed = nil end
    end

    function FA121.Want(rule)
        local st = St(rule)
        st.armed = true
        EnsureBuilt(rule)
    end

    function FA121.EndSweep()
        for rule, st in pairs(FA121.byRule) do
            if not st.armed then
                ApplyRule(rule, nil)
                if st.proxy then st.proxy:Hide() end
                st.o, st.iconFrame = nil, nil
            end
        end
        if AnyArmed() then
            FA121.Rescan()
            if C_Timer then
                C_Timer.After(3, FA121.Rescan)
                C_Timer.After(8, FA121.Rescan)
            end
        end
    end

    -- Login/zone robustness: CDM icon frames can materialize AFTER the last
    -- rearm's rescans (deferred reanchor queues) -- a missed attach leaves
    -- the proxy parked and nothing renders all session (the field-observed
    -- working/dark flip-flop across identical reloads). World entry re-scans
    -- with staggered retries; Rescan is idempotent and armed-guarded, so
    -- quiet sessions cost three no-op walks of a one-entry table.
    local pew = ns.TakeShell()
    pew:RegisterEvent("PLAYER_ENTERING_WORLD")
    -- Cinematics fire UNIT_FACTION for the player and briefly drop
    -- assistability, which disables the slot's spell-ID candidate filter
    -- engine-side -- the fa121 slot then renders the FIRST helpful aura
    -- instead of the rule's, and no aura edge is guaranteed to follow the
    -- restore. Reparse armed built slots on that edge (typically one slot).
    pew:RegisterUnitEvent("UNIT_FACTION", "player")
    pew:SetScript("OnEvent", function(_, event)
        if event == "UNIT_FACTION" then
            for _, st in pairs(FA121.byRule) do
                if st.armed and st.built and st.container then
                    st.container:UpdateAllAuras()
                end
            end
            return
        end
        FA121.Rescan()
        if C_Timer then
            C_Timer.After(3, FA121.Rescan)
            C_Timer.After(8, FA121.Rescan)
        end
    end)

-- ---------------------------------------------------------------------------
--  Expiry ticker (self-hides when idle).
-- ---------------------------------------------------------------------------
EnsureTicker = function()
    if not _ticker then
        _ticker = CreateFrame("Frame")
        _ticker:Hide()
        _ticker._acc = 0
        _ticker:SetScript("OnUpdate", function(self, elapsed)
            self._acc = self._acc + elapsed
            if self._acc < 0.1 then return end
            self._acc = 0
            local now = GetTime()
            local anyOpen = false
            for i = 1, #_rules do
                local rule = _rules[i]
                local win = _windows[rule]
                if win then
                    if now >= win.expiry then CloseWindow(rule)
                    else anyOpen = true end
                end
            end
            if not anyOpen then self:Hide() end
        end)
    end
    _ticker:Show()
end

OpenWindow = function(rule, win)
    _windows[rule] = win
    ApplyRule(rule, win)
    EnsureTicker()
end

CloseWindow = function(rule)
    _windows[rule] = nil
    ApplyRule(rule, nil)
end

CloseAll = function()
    for i = 1, #_rules do
        local rule = _rules[i]
        if _windows[rule] ~= nil then
            _windows[rule] = nil
            ApplyRule(rule, nil)
        end
    end
    if _ticker then _ticker:Hide() end
end

CastWindow = function(rule)
    local now = GetTime()
    local dur = rule.duration or 0
    if dur <= 0 then return nil end
    return { start = now, dur = dur, expiry = now + dur }
end

-- ---------------------------------------------------------------------------
--  Trigger evaluators
-- ---------------------------------------------------------------------------
OpenFromAura = function(rule)
    local aura = GetPlayerAuraBySpellID and GetPlayerAuraBySpellID(rule.auraSpellID)
    if aura and aura.expirationTime and aura.expirationTime > 0 then
        local expiry = aura.expirationTime
        local dur = aura.duration
        if not dur or dur <= 0 then dur = rule.duration or (expiry - GetTime()) end
        OpenWindow(rule, { start = expiry - dur, dur = dur, expiry = expiry })
    elseif _windows[rule] ~= nil then
        CloseWindow(rule)
    end
end

EvalCustom = function(rule)
    _api.now           = GetTime()
    _api.lastCast      = _lastCast
    _api.GetPlayerAura = GetPlayerAuraBySpellID
    local ok, r = pcall(rule.trigger, _api)
    if not ok then return end
    local now = GetTime()
    local win
    if r == true then
        local dur = rule.duration or 0
        if dur > 0 then win = { start = now, dur = dur, expiry = now + dur } end
    elseif type(r) == "number" and r > now then
        local dur = rule.duration or (r - now)
        win = { start = r - dur, dur = dur, expiry = r }
    end
    if win then OpenWindow(rule, win)
    elseif _windows[rule] ~= nil then CloseWindow(rule) end
end

InitialStamp = function()
    for i = 1, #_auraRules do OpenFromAura(_auraRules[i]) end
    for i = 1, #_customRules do EvalCustom(_customRules[i]) end
end

-- updateInfo: UNIT_AURA's payload (UNIT_SPELLCAST_SUCCEEDED's cast GUID, unused);
-- ITEM_DATA_LOAD_RESULT brings the item ID in unit and the success flag in updateInfo
OnEvent = function(self, event, unit, updateInfo, spellID)
    if event == "UNIT_POWER_FREQUENT" or event == "RUNE_POWER_UPDATE" then
        -- Hidden Until Castable: its rules are asked on the next frame.
        _power.frame:Show()
    elseif event == "UNIT_AURA" then
        -- Registered for aura rules, or for form rules: a powershift's return,
        -- and the exception auras a form rule can hang on
        if _needAura then
            for i = 1, #_auraRules do OpenFromAura(_auraRules[i]) end
            for i = 1, #_customRules do EvalCustom(_customRules[i]) end
        end
        if _needForms or (_needStance and ns.CdmStanceBarFormAura) then
            local form = ns.CdmCurrentFormID()
            if form ~= _formSeen then
                _formSeen = form
                if _needForms then ns.CdmRetryUnreadForms() end
                QueueCdStateEval()
            elseif _needFormAuras and ns.CdmFormAuraEdge(updateInfo, "preset") then
                QueueFormAuraEval()
            end
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        RetryPendingCasts(unit, updateInfo)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        _lastCast = spellID
        local hits = spellID and _castMap[spellID]
        if hits then
            for i = 1, #hits do
                local win = CastWindow(hits[i])
                if win then OpenWindow(hits[i], win) end
            end
        end
        for i = 1, #_customRules do EvalCustom(_customRules[i]) end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        -- The key map covers every equipment slot, so ANY swap can stale it --
        -- refresh unconditionally. It is a wipe plus one lookup per slot on an
        -- event that fires only when gear actually changes.
        RefreshSlotItemKeys()
        -- Gear changed: one re-evaluation so a swapped-in mid-cooldown item
        -- paints its cd-state (trinket slots re-arm below, which also evals).
        QueueCdStateEval()
        -- The item taken off leaves no ready edge behind for the one put on.
        _cdrArmedByKey[-unit] = nil
        -- Re-arm only for the trinkets and where an item with settings of its own
        -- comes or goes, on purpose: such a swap re-points the slot's settings, so the
        -- slot must pick up the newly-equipped item's rule (or none). Any other gear
        -- change would tear down and rebuild the whole rule set (and every running
        -- Active State, in a fight too: weapons) for no benefit -- the slot's own rule
        -- reads whatever is worn, through the map refreshed above.
        if unit == 13 or unit == 14 or _slotOwnEntry[unit]
           or ns.GetCustomActiveState(_slotItemKey[-unit]) then
            ns.FakeActive_Rearm()
        end
    elseif event == "UPDATE_BONUS_ACTIONBAR" or event == "UPDATE_STEALTH" then
        -- A Stance Bar edge.
        QueueCdStateEval()
    elseif event == "PLAYER_REGEN_ENABLED" or event == "SPELL_UPDATE_USABLE"
        or event == "UPDATE_SHAPESHIFT_FORM" then
        -- Combat end: cooldown reads were secret-dropped during combat, so any
        -- fail-open cd-state paint corrects on this first plain re-read.
        -- SPELL_UPDATE_USABLE: a Hidden Until Usable proc edge.
        -- UPDATE_SHAPESHIFT_FORM: a Hidden Outside Form/Stance edge; it and
        -- combat end also retry form answers that could not be read.
        if _needForms and event ~= "SPELL_UPDATE_USABLE" then
            ns.CdmRetryUnreadForms()
            if event == "UPDATE_SHAPESHIFT_FORM" then _formSeen = ns.CdmCurrentFormID() end
        end
        QueueCdStateEval()
    end
end

UpdateListeners = function()
    if _needAura or _needCast or _hasUserRules then
        if not _events then
            _events = CreateFrame("Frame")
            _events:SetScript("OnEvent", OnEvent)
        end
        if _needAura or _needForms or (_needStance and ns.CdmStanceBarFormAura) then
            _events:RegisterUnitEvent("UNIT_AURA", "player")
        else _events:UnregisterEvent("UNIT_AURA") end
        if _needCast then _events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        else _events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED") end
        if next(_pendingCastRules) then _events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        else _events:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
        -- A form change: Hidden Outside Form/Stance, and the stance bar (a
        -- druid's Humanoid Form, and forms with no page, turn no page).
        if _needForms or _needStance then _events:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        else _events:UnregisterEvent("UPDATE_SHAPESHIFT_FORM") end
        if _needStance then
            _events:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
            _events:RegisterEvent("UPDATE_STEALTH")
        else
            _events:UnregisterEvent("UPDATE_BONUS_ACTIONBAR")
            _events:UnregisterEvent("UPDATE_STEALTH")
        end
        -- Combat end re-syncs cd-state once: cooldown reads secret-drop during
        -- combat, so the first plain read corrects anything painted fail-open.
        if #_cdStateRules > 0 then _events:RegisterEvent("PLAYER_REGEN_ENABLED")
        else _events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
        if _needUsable then _events:RegisterEvent("SPELL_UPDATE_USABLE")
        else _events:UnregisterEvent("SPELL_UPDATE_USABLE") end
        -- Every power type; a Death Knight's runes come back through
        -- RUNE_POWER_UPDATE.
        if #_power.rules > 0 then
            if not _power.frame then
                _power.frame = CreateFrame("Frame")
                _power.frame:Hide()
                _power.frame:SetScript("OnUpdate", _power.Flush)
            end
            _events:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
            _events:RegisterEvent("RUNE_POWER_UPDATE")
        else
            _events:UnregisterEvent("UNIT_POWER_FREQUENT")
            _events:UnregisterEvent("RUNE_POWER_UPDATE")
            if _power.frame then _power.frame:Hide() end
        end
        -- Gear swaps only matter when the player actually uses custom states.
        if _hasUserRules then _events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        else _events:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED") end
    elseif _events then
        _events:UnregisterAllEvents()
    end
end

-- Item ID -> the cast spell IDs the consumables catalogue knows ahead
-- (EllesmereUI.CONSUMABLES spellIDs, the IDs the Tracking Bars potion presets
-- trigger on too), so a potion or healthstone rule maps before its item data
-- has loaded.
local _knownItemCasts
local function KnownItemCasts(itemID)
    if not _knownItemCasts then
        local families = EllesmereUI.CONSUMABLES
        _knownItemCasts = {}
        -- A family's own item wins over another family's alternate: 224464 is
        -- the Demonic Healthstone, also listed as a Healthstone alternate.
        for _, family in pairs(families) do
            if family.spellIDs then _knownItemCasts[family.itemID] = family.spellIDs end
        end
        for _, family in pairs(families) do
            if family.spellIDs then
                for _, id in ipairs(family.altItemIDs or {}) do
                    if not _knownItemCasts[id] then _knownItemCasts[id] = family.spellIDs end
                end
            end
        end
    end
    return _knownItemCasts[itemID]
end

-- Spell ids whose successful cast should open a rule's window. For positive
-- keys: the spell (and its live override). For negative keys (item presets):
-- the item's on-use spell and the cast IDs known ahead for it. -13 / -14 are
-- the equipped trinket slots. An item key also returns the items whose on-use
-- spell cannot be read yet ({ itemID = true }: data not loaded).
ResolveCastSpells = function(key)
    local out, pending = {}, nil
    if key > 0 then
        out[#out + 1] = key
        if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
            local ov = C_SpellBook.FindSpellOverrideByID(key)
            if ov and ov > 0 and ov ~= key then out[#out + 1] = ov end
        end
    else
        pending = {}
        local seen = {}
        local function ItemSpell(itemID)
            local known = KnownItemCasts(itemID)
            if known then
                for _, spellID in ipairs(known) do
                    if not seen[spellID] then
                        seen[spellID] = true
                        out[#out + 1] = spellID
                    end
                end
            end
            local _, spellID = C_Item.GetItemSpell(itemID)
            if spellID then
                if not seen[spellID] then
                    seen[spellID] = true
                    out[#out + 1] = spellID
                end
            elseif not known and not _settledCastItems[itemID] and C_Item.IsItemDataCachedByID
                and not C_Item.IsItemDataCachedByID(itemID) then
                pending[itemID] = true
            end
        end
        local itemID
        local slot = ns.SlotIDFromKey and ns.SlotIDFromKey(key)
        if slot then
            itemID = GetInventoryItemID and GetInventoryItemID("player", slot)
        else
            itemID = -key
        end
        if itemID and C_Item and C_Item.GetItemSpell then
            -- Pot presets: map EVERY variant's on-use spell so drinking any
            -- rank / Fleeting / (swap toggle on) other-family pot opens the
            -- window, not just the primary item. Different variants can share
            -- an on-use spell, hence the dedupe.
            local chain = ns.GetPresetPotChain and ns.GetPresetPotChain(itemID)
            if chain then
                for i = 1, #chain do
                    ItemSpell(chain[i])
                end
            else
                ItemSpell(itemID)
                -- Other family presets (primary id only): map each alternate's
                -- on-use spell too (Demonic Healthstone, other mana pot ranks).
                local alts = PresetAltItemIDs(itemID)
                if alts then
                    for i = 1, #alts do
                        ItemSpell(alts[i])
                    end
                end
            end
        end
    end
    return out, pending
end

-- ---------------------------------------------------------------------------
--  Cooldown State effects (presets): hide or glow the icon based on whether the
--  ability is on cooldown. A cooldown ENDING has no reliable event, so this is a
--  throttled poll -- but only while at least one preset actually uses it.
-- ---------------------------------------------------------------------------
-- Read an item's real (non-GCD) cooldown, container query first then C_Item,
-- mirroring ProcessPresetCooldowns. Returns start,dur (dur nil / <=1.5 = ready).
-- Secret Values are dropped HERE, before any truth-test or comparison: both
-- this helper and the alt-walk in PresetOnCD compare dur ahead of PresetOnCD's
-- tail guard, and comparing a secret raises a Lua error inside the poll ticker.
local function ReadItemCD(itemID)
    local start, dur
    -- WoW Forever's bandages wait on a debuff (EUI_CDM_ForeverBandage.lua).
    if ns.CdmItemWait then
        start, dur = ns.CdmItemWait(itemID)
        if start then return start, dur end
    end
    if C_Container and C_Container.GetItemCooldown then start, dur = C_Container.GetItemCooldown(itemID) end
    if issecretvalue and (issecretvalue(start) or issecretvalue(dur)) then start, dur = nil, nil end
    if not (start and dur and dur > 1.5) and C_Item and C_Item.GetItemCooldown then
        start, dur = C_Item.GetItemCooldown(itemID)
        if issecretvalue and (issecretvalue(start) or issecretvalue(dur)) then start, dur = nil, nil end
    end
    return start, dur
end

-- itemID -> its preset's alternate item IDs. A preset (e.g. Light's Potential)
-- covers several ranks of the same consumable; the player owns one alternate and
-- the cooldown ticks on THAT id, not the primary. ProcessPresetCooldowns already
-- walks these, so PresetOnCD must too or the "CD Ready" glow never turns off;
-- ResolveCastSpells maps each alternate's on-use spell from it too.
local _presetAltMap
PresetAltItemIDs = function(itemID)
    if not _presetAltMap then
        _presetAltMap = {}
        for _, pr in ipairs(ns.CDM_ITEM_PRESETS or {}) do
            if pr.itemID and pr.altItemIDs then _presetAltMap[pr.itemID] = pr.altItemIDs end
        end
    end
    return _presetAltMap[itemID]
end

local _gcdOnly = {}        -- [key] = true while only its global cooldown was seen running
local _evalAtDone = false  -- a pass asked for by a widget's OnCooldownDone alone
-- Unified "is this preset on a real (non-GCD) cooldown right now?" read.
-- Trinkets/items read the ITEM cooldown (its on-use spell can have a shorter
-- cooldown that would fire the ready edge early). Bail on nil / Secret Values.
PresetOnCD = function(key)
    local now = GetTime()
    if key > 0 then
        -- A transform's real CD ticks on the override ID (e.g. Rushing Wind Kick over
        -- Rising Sun Kick); the base-ID query reads not-on-CD through that whole CD.
        local effKey = key
        if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
            local ov = C_SpellBook.FindSpellOverrideByID(key)
            if ov and ov > 0 and ov ~= key then effKey = ov end
        end
        local ci = C_Spell and C_Spell.GetSpellCooldown
            and (C_Spell.GetSpellCooldown(effKey) or C_Spell.GetSpellCooldown(key))
        -- As a global cooldown runs out it reads as a real one for a moment: a pass only
        -- the widget's end asked for goes by what was last seen running.
        if _evalAtDone and _gcdOnly[key] then return false end
        _gcdOnly[key] = (ci and ci.isActive and ci.isOnGCD) and true or nil
        return (ci and ci.isActive and not ci.isOnGCD) or false
    end

    local start, dur, enable
    local invSlot = ns.SlotIDFromKey and ns.SlotIDFromKey(key)
    if invSlot then
        if GetInventoryItemCooldown then start, dur, enable = GetInventoryItemCooldown("player", invSlot) end
    else
        local itemID = -key
        -- Pot presets walk the swap-aware variant chain (partner family included while
        -- the toggle is on) -- only the owned/used id reports the shared potion
        -- cooldown. Everything else keeps the legacy primary-then-alts walk.
        local chain = ns.GetPresetPotChain and ns.GetPresetPotChain(itemID)
        if chain then
            for i = 1, #chain do
                start, dur = ReadItemCD(chain[i])
                if start and dur and dur > 1.5 then break end
            end
        else
            start, dur = ReadItemCD(itemID)
            -- The primary id often reads ready because the player owns one of the
            -- preset's alternates and the cooldown ticks on THAT id -- walk them,
            -- matching ProcessPresetCooldowns, so the glow can turn off.
            if not (start and dur and dur > 1.5) then
                local alts = PresetAltItemIDs(itemID)
                if alts then
                    for i = 1, #alts do
                        start, dur = ReadItemCD(alts[i])
                        if start and dur and dur > 1.5 then break end
                    end
                end
            end
        end
    end
    if start == nil or dur == nil then return false end
    if issecretvalue and (issecretvalue(start) or issecretvalue(dur)
        or (enable ~= nil and issecretvalue(enable))) then return false end
    if enable ~= nil and enable ~= 1 then return false end
    return (dur > 1.5 and now < start + dur) or false
end

-- "Ready" for the Hidden (CD Ready) effects, which must not dismiss a charge spell that
-- is still recharging: a custom SPELL preset can have charges, so it defers to the
-- shared charge-aware read (ns.CdmCdStateReady). Items (key < 0) have no charges, so
-- onCD alone answers it. The override walk mirrors PresetOnCD above -- the charges live
-- on the override id (e.g. the transform), not the base one.
local function PresetCdReady(key, onCD)
    if key <= 0 then return not onCD end
    local effKey = key
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        local ov = C_SpellBook.FindSpellOverrideByID(key)
        if ov and ov > 0 and ov ~= key then effKey = ov end
    end
    return ns.CdmCdStateReady(effKey, onCD)
end

-- Hidden Until Usable (ns.CdmSpellNotUsable) and Hidden Outside Form/Stance
-- (ns.CdmSpellOutsideForm) on a preset: spells only, through the same override
-- walk. An item key never reads unusable or outside its form, so the first
-- acts as Hidden (On CD) on items and the second always shows them.
local function PresetSpellTest(key, test)
    if key <= 0 then return false end
    local effKey = key
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        local ov = C_SpellBook.FindSpellOverrideByID(key)
        if ov and ov > 0 and ov ~= key then effKey = ov end
    end
    return test(effKey)
end

-- Normal (shown) alpha for a frame, from its bar's opacity (out-of-combat fade folded
-- in via EffectiveBarAlpha so restores don't clobber the fade). Overflow-diverted
-- frames render inside the target bar, so their restore alpha follows that bar's
-- opacity (same source the visibility/layout passes use), not the identity bar's.
local function FrameBaseAlpha(fc)
    -- IconShownAlpha = EffectiveBarAlpha of the painted bar, forced to 0
    -- while that bar is visibility-hidden -- a restore here must never
    -- resurrect an icon the visibility engine has hidden.
    return ns.IconShownAlpha(fc)
end

-- cas is the rule's styling entry (passed in so a trinket, whose frame key is a
-- slot, still gets the per-item glow color). Marks the frame "touched" so the
-- restore pass below can find it even after the trinket has been swapped out.
-- hide and glow are the two halves of the effect (ns.CdStateOf), each applied
-- on its own: the hide runs on hideCD (the form alone, or unusable counting as
-- unavailable; ready for Hidden (CD Ready)), the glow on the plain onCD.
ApplyCdState = function(frame, fc, cas, hide, glow, hideCD, onCD, ready)
    local fd = ns._hookFrameData and ns._hookFrameData[frame]
    if fd then fd._presetCdTouched = true end
    if hide == "hiddenOnCD" or hide == "hiddenReady"
       or hide == "hiddenOnCDShift" or hide == "hiddenReadyShift" then
        local isShift = (hide == "hiddenOnCDShift" or hide == "hiddenReadyShift")
        local hidden
        if hide == "hiddenOnCD" or hide == "hiddenOnCDShift" then
            hidden = hideCD
        else
            -- ready, not "not onCD": a charge spell is only READY at max charges,
            -- so the icon keeps tracking a running recharge (PresetCdReady).
            hidden = ready
        end
        frame:SetAlpha(hidden and 0 or FrameBaseAlpha(fc))
        -- Set the SAME flag the layout / visibility / refresh code already honors,
        -- so a relayout (mount, dismount, settings change) keeps it hidden instead
        -- of flashing it visible until the next tick.
        fc._cdStateHidden = hidden or false
        -- Shift variants also maintain the bar-relayout flag (only relayouts
        -- on an actual transition; steady-state calls return immediately).
        if ns.SetCdStateShiftHidden then
            ns.SetCdStateShiftHidden(fc, isShift and hidden or false)
        end
    elseif hide == "lowerAlphaOnCD" then
        -- Identical to hiddenOnCD but with a customizable opacity instead of 0.
        -- Reuse the _cdStateHidden flag as "cd-state owns this alpha" so a relayout
        -- keeps the lowered value instead of flashing back to full opacity.
        -- A visibility-hidden bar (base 0) stays at 0 in both states.
        local faBase = FrameBaseAlpha(fc)
        frame:SetAlpha(faBase == 0 and 0
            or (hideCD and ((cas and cas.cdStateLowerAlpha) or 0.5) or faBase))
        fc._cdStateHidden = hideCD or false
        if ns.SetCdStateShiftHidden then ns.SetCdStateShiftHidden(fc, false) end
    else
        -- No hide effect. Restore the alpha as well as the flag, exactly as the
        -- appearance refresh does on this transition: once a bar has settled
        -- nothing else re-asserts a preset frame's alpha, so clearing the flag
        -- alone leaves a hide from an earlier state painted for good.
        if fc._cdStateHidden then frame:SetAlpha(FrameBaseAlpha(fc)) end
        fc._cdStateHidden = false
        if ns.SetCdStateShiftHidden then ns.SetCdStateShiftHidden(fc, false) end
    end
    if not fd then return end
    -- The glow: while the ability is READY (off cooldown), or while it is ON
    -- cooldown for Glow (On CD). A glow left from an earlier setting goes out.
    if not glow then
        if fd._presetCdGlowOn then
            ns.StopCdGlow(fd)
            fd._presetCdGlowOn = false
        end
        return
    end
    -- Glow (On CD) wants the OPPOSITE cooldown state from the Ready variants
    -- (as the glowOnCD branch of the SetDesaturated hook in EUI_CDM_HookDecorate.lua).
    local isOnCdGlow = (glow == "glowOnCD")
    local wantsGlow = isOnCdGlow and onCD or (not isOnCdGlow and not onCD)
    if wantsGlow then
        local style = ns.CdReadyGlowStyle(glow, cas)
        local styleEntry = ns.GLOW_STYLES[style]
        -- A branch, not `and/or`: the Blackout frame does not exist before
        -- its first start, and the shared overlay must not stand in for it.
        local ov
        if styleEntry and styleEntry.solidFill then ov = fd.blackoutOverlay else ov = fd.glowOverlay end
        -- Re-assert against the overlay's REAL state (overlay._glowActive), not
        -- our flag alone. The overlay is shared with the proc-glow and
        -- appearance passes, and twelve of the thirteen sites that stop it never
        -- tell this engine -- so the flag said "lit" while the overlay was dark
        -- and a ready preset stayed unglowed until the next re-arm. A live
        -- proc or active-state glow keeps the shared overlay (ns.StartCdGlow
        -- returns nil), and the memo stays off until a later pass lights it.
        if not fd._presetCdGlowOn or not (ov and ov._glowActive) then
            local cr, cg, cb = ns.CdReadyGlowColor(style, cas)
            fd._presetCdGlowOn = ns.StartCdGlow(fd, style, cr, cg, cb, ns.CdReadyGlowAlpha(cas)) ~= nil
        end
    elseif fd._presetCdGlowOn then
        ns.StopCdGlow(fd)
        fd._presetCdGlowOn = false
    end
end

-- Clear cd-state visuals on every icon we have touched (before a re-arm, so a
-- removed effect -- or a trinket swapped out of a slot -- un-hides / un-glows).
RestoreAllCdState = function()
    local icons = ns.cdmBarIcons
    local FCt = ns._ecmeFC
    if not icons or not FCt then return end
    for _, list in pairs(icons) do
        for i = 1, #list do
            local f = list[i]
            local fd = ns._hookFrameData and ns._hookFrameData[f]
            if fd and fd._presetCdTouched then
                local fc = FCt[f]
                f:SetAlpha(FrameBaseAlpha(fc))
                if fc then
                    fc._cdStateHidden = false
                    if ns.SetCdStateShiftHidden then ns.SetCdStateShiftHidden(fc, false) end
                end
                if fd._presetCdGlowOn and (fd.glowOverlay or fd.blackoutOverlay) then
                    ns.StopCdGlow(fd)
                    fd._presetCdGlowOn = false
                end
                -- CloseAll wipes every window right after, but it reaches an
                -- icon only through its identity, which a rebuild clears on
                -- custom bars: drop the overlay's hold here so the icon's own
                -- CD-state glow is not refused until its next window ends.
                fd._faActiveGlow = nil
                fd._presetCdTouched = nil
            end
        end
    end
end

-- Same-frame coalesced evaluation: every engine edge funnels here. Zero cost
-- while no cd-state rules exist.
-- atDone: a widget's cooldown ran out. Any other edge in the same frame makes it a
-- normal pass.
local _queuedAtDone = false
QueueCdStateEval = function(atDone)
    if #_cdStateRules == 0 then return end
    if atDone ~= true then _queuedAtDone = false end
    if _cdEvalQueued then return end
    _cdEvalQueued = true
    _queuedAtDone = atDone == true
    C_Timer.After(0, function()
        _cdEvalQueued = false
        _evalAtDone = _queuedAtDone
        EvalCdStateNow()
        _evalAtDone = false
    end)
end
-- The CD-state glow kick in EUI_CDM_HookTrinkets.lua (ns.CdGlowKick) relights an owed preset
-- glow through this pass.
ns.FakeActive_QueueCdStateEval = QueueCdStateEval

-- NOTE: pushes NEVER arm anything directly. The drain is push-through by
-- design (fresh duration objects land on frames constantly, including
-- zero-duration pushes onto READY frames when cooldown chatter waves arm it),
-- so a push proves nothing about cooldown state -- arming happens only in the
-- evaluation's read branch, on a cooldown actually observed running. A
-- push-side arm here fired ready sounds whenever ANY charge spell spent a
-- charge (the chatter pushed onto unrelated ready frames).

-- Install the engine-edge hooks on a rule-matched preset frame, once per frame
-- object (pool reuse keeps hooks valid: handlers resolve the frame's CURRENT
-- spell at fire time). OnCooldownDone fires under combat secrecy (the engine
-- animates durations Lua cannot read) and at alpha 0 (cd-state hides never
-- Hide()). The widget carries global cooldowns too, so its end is no ready edge
-- by itself (QueueCdStateEval's atDone, _gcdOnly).
local function WireCdStateFrame(f)
    -- The wired mark lives in the frame's decoration data, never on the frame:
    -- a natively tracked racial's icon is Blizzard's own pooled viewer frame.
    local wfd = ns._hookFrameData and ns._hookFrameData[f]
    if not wfd or wfd._cdsWired then return end
    local cd = f.cd or f.Cooldown
    if not cd then return end
    wfd._cdsWired = true
    cd:HookScript("OnCooldownDone", function()
        QueueCdStateEval(true)
    end)
    if cd.SetCooldownFromDurationObject then
        hooksecurefunc(cd, "SetCooldownFromDurationObject", function()
            QueueCdStateEval()
        end)
    end
    if cd.SetCooldown then
        hooksecurefunc(cd, "SetCooldown", function()
            QueueCdStateEval()
        end)
    end
    -- Early clears (encounter resets, drain falling edges) are ready edges.
    if cd.Clear then
        hooksecurefunc(cd, "Clear", function()
            QueueCdStateEval()
        end)
    end
end

-- One cd-state rule against every icon its key matches.
local function EvalCdStateRule(rule, icons, FCt)
    local cas = rule.cas
    -- The hide and the glow (ns.CdStateOf reads a blocking-false, a per-trinket
    -- "None" over a slot-level bar apply, as none); the sound may still be set.
    local hide, glow = ns.CdStateOf(cas)
    local soundKey = cas and cas.cdReadySoundKey
    if soundKey == "none" then soundKey = nil end
    local stance = ns.CdmStanceBarOf(cas)
    if hide or glow or soundKey or stance then
        -- WoW Forever: a typed spell's icon reads another rank of it
        -- (ns._cdmRankOf, kept by the injection); the cooldown, the usable
        -- test and the form test are that rank's, the rule stays the typed ID's.
        local cdKey = rule.spellID
        local rankOf = ns._cdmRankOf
        if rankOf then cdKey = rankOf[cdKey] or cdKey end
        local onCD = PresetOnCD(cdKey)
        -- Separate read for the Hidden (CD Ready) effects: a charge spell is
        -- ready only at max charges (items fall through to "not onCD").
        local ready = PresetCdReady(cdKey, onCD)
        -- Hidden Until Usable paints as Hidden (On CD) with "not usable"
        -- counting as unavailable, Hidden Outside Form/Stance with only the
        -- form deciding (ns.CD_STATE_HIDE); the glow and the sound below keep
        -- the plain onCD.
        local hideCD = onCD
        local m = hide and ns.CD_STATE_HIDE[hide]
        if m and (m.usable or m.form) then
            hide = m.shift and "hiddenOnCDShift" or "hiddenOnCD"
            if m.form then
                hideCD = PresetSpellTest(cdKey, ns.CdmSpellOutsideForm)
            elseif not onCD then
                hideCD = PresetSpellTest(cdKey, m.power and ns.CdmSpellNotCastable or ns.CdmSpellNotUsable)
            end
        end
        -- Stance Bar: hidden on (or off) a stance bar page whatever the
        -- cooldown, with its own Shift Icons choice; alone it never hides on
        -- the cooldown.
        if stance then
            local sHide, sShift = ns.CdmStanceBarHidden(stance)
            if sHide then
                hide, hideCD = sShift and "hiddenOnCDShift" or "hiddenOnCD", true
            elseif not hide then
                hide, hideCD = "hiddenOnCD", false
            end
        end
        local sid = rule.spellID
        -- Sound only fires while the ability's icon is present on a bar.
        local hasIcon = false
        for _, list in pairs(icons) do
            for i = 1, #list do
                local f = list[i]
                local fc = f and FCt[f]
                -- rule.user rules come from the profile store; built-in rules
                -- (FAKE_ACTIVE_RULES) deliberately decorate Blizzard icons and
                -- keep their reach. Racials are also let through natively-tracked
                -- (non-injected) frames: the Presets cog is their only cd-state
                -- config surface, unlike custom spells which legitimately defer
                -- to normal per-spell settings once Blizzard tracks them for real.
                if fc and KeyMatches(sid, fc.spellID)
                   and (not rule.user or IsInjectedFrame(f)
                        or (ns._myRacialsSet and ns._myRacialsSet[sid])) then
                    hasIcon = true
                    WireCdStateFrame(f)
                    if hide or glow then ApplyCdState(f, fc, cas, hide, glow, hideCD, onCD, ready) end
                end
            end
        end
        -- Audio Effect on CD Ready: arm while on cooldown, fire once on the ready
        -- edge. A missing icon leaves the armed state untouched so a rebuild at
        -- cooldown-end can't swallow the edge (armed state persists by key).
        if soundKey then
            local akey = rule.srcKey or sid
            if onCD then
                if hasIcon then _cdrArmedByKey[akey] = true end
            elseif hasIcon and _cdrArmedByKey[akey] then
                _cdrArmedByKey[akey] = nil
                if not (ns._cdmSoundSuppressed and ns._cdmSoundSuppressed()) then
                    local path = ns.FOCUSKICK_SOUND_PATHS and ns.FOCUSKICK_SOUND_PATHS[soundKey]
                    if path then PlaySoundFile(path, "Master") end
                end
            end
        end
    end
end

-- One full evaluation pass. Edge-driven (widget push / OnCooldownDone / Clear /
-- regen / gear, all through QueueCdStateEval) AND called synchronously at the
-- end of a re-arm, so a settings change does not leave the icon shown for a
-- frame before the next edge re-hides it.
EvalCdStateNow = function()
    local icons = ns.cdmBarIcons
    local FCt = ns._ecmeFC
    if not icons or not FCt then return end
    for r = 1, #_cdStateRules do
        EvalCdStateRule(_cdStateRules[r], icons, FCt)
    end
end

-- Hidden Until Castable on a preset or a spell added by ID: one probe a
-- frame, however many power events came (energy and combo points, runic power
-- and each rune), and only a rule whose answer flipped is evaluated. The test
-- is the evaluator's own (the drawn rank's on WoW Forever).
_power.Flush = function(self)
    self:Hide()
    local icons = ns.cdmBarIcons
    local FCt = ns._ecmeFC
    if not icons or not FCt then return end
    local rankOf = ns._cdmRankOf
    local rules = _power.rules
    for i = 1, #rules do
        local rule = rules[i]
        local key = rule.spellID
        if rankOf then key = rankOf[key] or key end
        local no = PresetSpellTest(key, ns.CdmSpellNotCastable)
        if no ~= rule._castNo then
            rule._castNo = no
            EvalCdStateRule(rule, icons, FCt)
        end
    end
end

-- After an exception aura came or went (ns.CdmFormAuraEdge): only the form
-- rules that hang on one, unless a full pass is queued for the same frame.
local function RunFormAuraEval()
    _formAuraQueued = false
    if _cdEvalQueued then return end
    local icons = ns.cdmBarIcons
    local FCt = ns._ecmeFC
    if not icons or not FCt then return end
    for r = 1, #_formAuraRules do
        EvalCdStateRule(_formAuraRules[r], icons, FCt)
    end
end

QueueFormAuraEval = function()
    if _formAuraQueued or _cdEvalQueued then return end
    _formAuraQueued = true
    C_Timer.After(0, RunFormAuraEval)
end

local function MapCast(rule)
    local spells, pending = ResolveCastSpells(rule.triggerSpellID or rule.spellID)
    _pendingCastRules[rule] = pending and next(pending) and pending or nil
    -- WoW Forever: a cast reports the rank cast, which for a typed spell is
    -- the rank its icon reads (ns._cdmRankOf).
    local rankOf = ns._cdmRankOf
    local rk = rankOf and not rule.triggerSpellID and rankOf[rule.spellID]
    if rk then spells[#spells + 1] = rk end
    for i = 1, #spells do
        local sp = spells[i]
        local list = _castMap[sp]
        if not list then list = {}; _castMap[sp] = list end
        -- A rule maps again when one of its items loads (RetryPendingCasts):
        -- a spell it already had keeps one entry.
        local found = false
        for j = 1, #list do
            if list[j] == rule then found = true; break end
        end
        if not found then list[#list + 1] = rule end
    end
    _needCast = true
end

-- ITEM_DATA_LOAD_RESULT: each rule waiting on the item maps again once it has
-- loaded (its other items may still wait), or stops waiting on it after a
-- failed load. Either way the item is settled until the next re-arm, and the
-- listener goes once no rule waits.
RetryPendingCasts = function(itemID, success)
    local changed = false
    for rule, pending in pairs(_pendingCastRules) do
        if pending[itemID] then
            _settledCastItems[itemID] = true
            if success then
                MapCast(rule)
            else
                pending[itemID] = nil
                if not next(pending) then _pendingCastRules[rule] = nil end
            end
            changed = true
        end
    end
    if changed and not next(_pendingCastRules) then UpdateListeners() end
end

-- The rank a typed spell's icon reads changed (the injection, WoW Forever):
-- its cast rules map the new rank and the state rules read it at once.
function ns.FakeActive_RankChanged(sid)
    for i = 1, #_rules do
        local rule = _rules[i]
        if rule.spellID == sid and rule.trigger == "cast" then MapCast(rule) end
    end
    QueueCdStateEval()
end

-- A talent change can replace a spell: its cast rules map the live override
-- too. Entries are only added and open windows stay untouched, since a hero
-- talent proc reaches this in combat as well.
function ns.FakeActive_MapOverrides()
    for i = 1, #_rules do
        local rule = _rules[i]
        if rule.trigger == "cast" and rule.spellID > 0 then MapCast(rule) end
    end
end

local function AddRule(rule)
    _rules[#_rules + 1] = rule
    local tr = rule.trigger
    if tr == "aura" then
        _auraRules[#_auraRules + 1] = rule; _needAura = true
    elseif type(tr) == "function" then
        _customRules[#_customRules + 1] = rule; _needCast = true
    else  -- "cast"
        MapCast(rule)
    end
end

-- ---------------------------------------------------------------------------
--  Re-sync a single overlay after its underlying icon was restyled.
-- ---------------------------------------------------------------------------
-- Called from RefreshCDMIconAppearance (via ApplyShapeToCDMIcon) whenever an icon
-- is re-shaped / re-bordered / re-zoomed -- including a settings change made WHILE
-- a fake-active window is open. That restyle re-textures the shared shapeMask and
-- resets the icon's border frame back to its normal level (below our overlay), so
-- without this the overlay would show the old/stale shape and the border would sit
-- hidden beneath us until the window next reopened. Re-applies our shape (new
-- mask + geometry + swipe) and forces a fresh border raise. No-op unless an
-- overlay is currently shown on this icon.
function ns.FakeActive_OnIconRestyled(iconFrame)
    local o = _overlays[iconFrame]
    if not o or not o._rule then return end           -- no overlay / no open window
    local st121 = FA121 and FA121.byRule[o._rule]
    if st121 then
        -- 12.1 slot mode: the legacy overlay is permanently dark (alpha 0 --
        -- the slot subtree renders the active state), so the alpha gate
        -- below would always skip; resync whenever the rule is armed
        -- instead (covers the pcall'd best-effort cd mirror at the tail).
        if not st121.armed then return end
    elseif o.frame:GetAlpha() == 0 then return end     -- overlay not currently shown
    local fc = ns._ecmeFC and ns._ecmeFC[iconFrame]
    local barKey = fc and fc.barKey
    local bd = barKey and ns.barDataByKey and ns.barDataByKey[barKey]
    IconTexture(iconFrame, o, o._rule)
    if ns.ApplyShapeToOverlay then ns.ApplyShapeToOverlay(iconFrame, o.icon, o.cd, bd) end
    -- Re-apply Duration Text styling too (the font/size/color may have changed).
    if ns.StyleOverlayCooldownText then
        ns.StyleOverlayCooldownText(o.cd, bd, o._ss, iconFrame:GetScale())
    end
    -- Re-assert Reverse Swipe as well: o._ss is the live chained settings
    -- block, so a toggle made while the window is open takes effect on this
    -- restyle pass instead of waiting for the next window.
    if ns._cdmAnyReverseSwipe then
        o.cd:SetReverse((o._ss and o._ss.reverseSwipe) and true or false)
    end
    -- The restyle reset the border to its normal level; clear the stale flag so
    -- RaiseOverlayBorders re-captures that level and lifts it above us again.
    o._brdRaised = false
    RaiseOverlayBorders(iconFrame, o, bd)
    -- Re-feed the active glow / border the underlying shape + border refs, then
    -- re-apply so a glow-color / active-border edit takes effect live (the glow
    -- only restarts if its style/color actually changed). ApplyShapeToCDMIcon
    -- just reset the shape border to its configured color, so drop the stale
    -- saved color first to re-capture it for restore-on-falloff.
    local ufd  = ns._hookFrameData and ns._hookFrameData[iconFrame]
    local uifc = ns._ecmeFC and ns._ecmeFC[iconFrame]
    o.borderFrame = (ufd and ufd.borderFrame) or nil
    local gfc = ns.FC and ns.FC(o.frame)
    if gfc then
        gfc.shapeApplied = (uifc and uifc.shapeApplied) or nil
        gfc.shapeName    = (uifc and uifc.shapeName) or nil
        gfc.shapeMask    = (uifc and uifc.shapeMask) or nil
        gfc.shapeBorder  = (uifc and uifc.shapeBorder) or nil
    end
    if o._ss and ns.ApplyActiveOverlays then
        o._sbColorSaved = false
        ns.ApplyActiveOverlays(o.frame, o, o._ss, true, bd)
        -- A live glow edit can switch the overlay's active glow on or off.
        HoldCdGlow(iconFrame, o._activeGlowOn == true and not st121)
    end
    -- 12.1 slot mode: the live swipe is the slot-child cooldown, not o.cd.
    -- Best-effort mirror only: the engine binding owns that region (field
    -- lesson, 68824), so these are pcall'd and skipped once known-denied.
    if st121 and st121.cd and not st121.cdLocked then
        if ns.StyleOverlayCooldownText then
            pcall(ns.StyleOverlayCooldownText, st121.cd, bd, o._ss, iconFrame:GetScale())
        end
        if ns._cdmAnyReverseSwipe then
            pcall(st121.cd.SetReverse, st121.cd, (o._ss and o._ss.reverseSwipe) and true or false)
        end
        if ns.ApplyShapeToOverlay then
            pcall(ns.ApplyShapeToOverlay, iconFrame, o.icon, st121.cd, bd)
        end
    end
end

-- The form rules whose answers hang on an exception aura (ns.CdmFormNeedsAura):
-- decided at every re-arm, and again when a talent change wipes the form
-- answers (ns.CdmWipeFormCache), since a talent can teach or drop one.
local function SyncFormAuraRules()
    wipe(_formAuraRules)
    for r = 1, #_cdStateRules do
        local rule = _cdStateRules[r]
        local hide = rule.cas and ns.CdStateHideOf(rule.cas)
        local m = hide and ns.CD_STATE_HIDE[hide]
        if m and m.form and ns.CdmFormNeedsAura(rule.spellID) then
            _formAuraRules[#_formAuraRules + 1] = rule
        end
    end
    _needFormAuras = #_formAuraRules > 0
end
ns.FakeActive_SyncFormAuraRules = SyncFormAuraRules

-- ---------------------------------------------------------------------------
--  Re-arm for the current class + spec + profile. Called after every rebuild.
-- ---------------------------------------------------------------------------
function ns.FakeActive_Rearm()
    RestoreAllCdState()  -- un-hide / un-glow icons from the outgoing rule set
    CloseAll()
    wipe(_rules); wipe(_auraRules); wipe(_customRules); wipe(_castMap); wipe(_cdStateRules)
    wipe(_pendingCastRules)
    wipe(_settledCastItems)
    -- Re-read rather than wipe: a re-arm during the login window would leave
    -- the map empty and the lazy refresh in KeyMatches would just rebuild it.
    RefreshSlotItemKeys()
    _needAura, _needCast, _armed, _hasUserRules, _needUsable, _needForms, _needFormAuras = false, false, false, false, false, false, false
    _needStance = false
    wipe(_slotOwnEntry)
    wipe(_power.rules)
    if FA121 then FA121.BeginSweep() end

    -- 1. Built-in rules (class/spec gated).
    local _, classFile = UnitClass("player")
    local specIdx = GetSpecialization()
    for i = 1, #FAKE_ACTIVE_RULES do
        local rule = FAKE_ACTIVE_RULES[i]
        if (not rule.class or rule.class == classFile)
           and (not rule.spec or rule.spec == specIdx) then
            if FA121 and rule.trigger == "aura" then
                -- 12.1: aura rules ride the engine slot, never the numeric
                -- GetPlayerAuraBySpellID window (dead for secret-flagged
                -- spells like Ebon Might since build 68824).
                FA121.Want(rule)
            else
                AddRule(rule)
            end
        end
    end
    if FA121 then FA121.EndSweep() end

    -- 2. User rules: profile-level custom active states, keyed by spell. These
    --    travel with the spell across every bar and spec, so no barKey scope --
    --    the overlay shows on whichever bar currently hosts the icon.
    -- A spell may have a cast-triggered active overlay (duration), a continuous
    -- cooldown-state effect (a hide and / or a glow, ns.CdStateOf), or both.
    local store = ns.GetCustomActiveStates and ns.GetCustomActiveStates()
    if store then
        -- Shared rule constructor. matchKey is the icon-identity key live frames
        -- carry (fc.spellID): positive spell id, -itemID item preset, or an equipment
        -- slot (-13). srcKey keys the persistent CD-ready-sound armed state.
        -- cas is the styling entry the rule reads -- for equipment slots a chained
        -- item-over-slot view (see below).
        local function AddUserRule(matchKey, srcKey, cas)
            local hasDur = (cas.duration or 0) > 0
            -- Explicit false = a per-item "None" blocking the slot's bar-apply
            -- value from showing through; ns.CdStateOf reads it as none.
            local hide, glow = ns.CdStateOf(cas)
            local stance = ns.CdmStanceBarOf(cas)
            local hasCd = hide ~= nil or glow ~= nil or stance ~= nil
            local hasSound = cas.cdReadySoundKey and cas.cdReadySoundKey ~= "none"
            -- Keep Colored (On CD) and Ignore Resource Cost need no rule of their
            -- own -- preset frames read them directly (PresetKeepsColor,
            -- PresetIgnoresResourceTint). Gates flipped BEFORE the early return:
            -- they are valid on a spell with no overlay, cd-state effect or sound.
            if cas.noDesatOnCD then ns._cdmAnyNoDesatOnCD = true end
            if cas.noResourceTint then ns._cdmAnyNoResourceTint = true end
            if not (hasDur or hasCd or hasSound) then return end
            local rule = { spellID = matchKey, srcKey = srcKey, cas = cas, user = true }
            _rules[#_rules + 1] = rule
            _hasUserRules = true
            if hasDur then
                rule.trigger  = "cast"
                rule.duration = cas.duration
                MapCast(rule)
            end
            if hasCd or hasSound then
                -- Both effects ride the same cooldown poll (EvalCdStateNow).
                _cdStateRules[#_cdStateRules + 1] = rule
                local m = hide and ns.CD_STATE_HIDE[hide]
                if m and m.usable then _needUsable = true end
                -- An item key never reads unusable (PresetSpellTest).
                if m and m.power and matchKey > 0 then
                    _power.rules[#_power.rules + 1] = rule
                end
                if m and m.form then _needForms = true end
                if stance then _needStance = true end
            end
        end
        local worn = {}   -- item key -> true (the slot map was read above)
        for _, itemKey in pairs(_slotItemKey) do worn[itemKey] = true end
        for key, cas in pairs(store) do
            -- Skip SLOT keys (dedicated pass below) and the EQUIPPED items' keys
            -- (they ride their slot's rule as the own-value layer -- a second rule
            -- here would fight it on the same frame). An UNEQUIPPED item's entry
            -- still becomes a rule; its key matches no slot frame, which is
            -- correct (dormant until equipped).
            if type(cas) == "table" and not ns.SlotIDFromKey(key) and not worn[key] then
                AddUserRule(key, key, cas)
            end
        end
        -- Equipment slots: ONE rule per slot. The slot entry (-13) is the
        -- "Apply to Bar" stamp -- slot-keyed so a bar application covers
        -- whatever item is equipped, before and after swaps. The equipped
        -- item's own entry (per-spell menu settings) chains over it per key,
        -- so per-item choices win. Cast + cooldown already resolve the
        -- slot's CURRENT item via ResolveCastSpells / PresetOnCD.
        for slot in pairs(ns.INV_SLOT_NAMES) do
            local slotE = store[-slot]
            if type(slotE) ~= "table" then slotE = nil end
            local itemKey = _slotItemKey[-slot]
            local itemE = itemKey and store[itemKey] or nil
            if type(itemE) ~= "table" then itemE = nil end
            local eff = itemE or slotE
            if eff then
                if itemE and ns.ChainSettings then ns.ChainSettings(itemE, slotE) end
                -- Also where eff makes no rule (the worn item's None): the next item
                -- can have another answer, so the swap has to be heard.
                _slotOwnEntry[slot] = itemE ~= nil
                _hasUserRules = true
                AddUserRule(-slot, -slot, eff)
            end
        end
    end

    SyncFormAuraRules()
    _armed = #_rules > 0
    UpdateListeners()
    -- Ask once for each item a cast trigger waits on; the answers arrive through
    -- ITEM_DATA_LOAD_RESULT, registered just above.
    if next(_pendingCastRules) and C_Item and C_Item.RequestLoadItemDataByID then
        local requested = {}
        for _, pending in pairs(_pendingCastRules) do
            for itemID in pairs(pending) do
                if not requested[itemID] then
                    requested[itemID] = true
                    C_Item.RequestLoadItemDataByID(itemID)
                end
            end
        end
    end
    if #_cdStateRules > 0 then
        -- Apply + wire the engine-edge hooks now so the rebuild doesn't flash
        -- the icon visible; from here every transition is edge-driven.
        EvalCdStateNow()
    end

    if not _armed then return end
    InitialStamp()
    if C_Timer then
        C_Timer.After(3, function()
            if not _armed then return end
            InitialStamp()
            EvalCdStateNow()  -- frames may not have existed at re-arm (login)
        end)
    end
end

-- Re-arm on every CDM full rebuild, kept out of the (large) rebuild function.
local _origFullCDMRebuild = ns.FullCDMRebuild
ns.FullCDMRebuild = function(reason)
    -- Rebuilds read transient cooldown states while re-rendering; open the
    -- sound settle window first so re-primes can't false-arm ready sounds.
    if ns._cdmBumpSoundSettle then ns._cdmBumpSoundSettle() end
    -- Rebuilds are also the moments the tracked buff catalog can change
    -- (talents/spec/settings) -- let the next reanchor reconcile the buff
    -- display order.
    ns._cdmBuffOrderDirty = true
    if _origFullCDMRebuild then _origFullCDMRebuild(reason) end
    ns.FakeActive_Rearm()
end

-- Re-arm once after world entry.
--
-- A custom active state on an EQUIPPED TRINKET is stored under the item
-- (-itemID), while the live icon carries the SLOT key (-13 / -14). The two are
-- bridged in the slot pass of FakeActive_Rearm, which reads
-- GetInventoryItemID -- so a re-arm that runs before the client can answer that
-- builds no slot rule, and the icon it was meant to drive matches nothing.
--
-- The login re-arm rides FullCDMRebuild, which is early enough for that to happen, and
-- nothing re-arms afterwards: PLAYER_EQUIPMENT_CHANGED is only registered once user
-- rules exist and in any case needs a real gear swap. So the state stayed dormant for
-- the whole session, and the only thing that revived it was opening the options, which
-- re-arms as a side effect. That is exactly the reported shape: "works until you log
-- out, then you have to choose it again".
--
-- Once per session, deferred, and only for the FIRST world entry: re-arming is
-- a teardown and rebuild of every rule, so doing it on later zone-ins could cut
-- short an overlay that is currently running. Nothing is running this early.
-- Re-arm is idempotent, so this costs one rebuild of a small rule set.
do
    local rearmed = false
    local f = ns.TakeShell()
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(self)
        if rearmed then return end
        rearmed = true
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        if C_Timer then
            C_Timer.After(2, function()
                if ns.FakeActive_Rearm then ns.FakeActive_Rearm() end
            end)
        end
    end)
end

-- Debug toggle: /run EllesmereUI.FakeActiveDebug()
if EllesmereUI then
    function EllesmereUI.FakeActiveDebug()
        ns._fakeActiveDebug = not ns._fakeActiveDebug
        print(("|cff0cd29fEUI FakeActive|r debug %s | armed=%s rules=%d"):format(
            ns._fakeActiveDebug and "ON" or "off", tostring(_armed), #_rules))

        -- Per-rule dump. "armed with N rules" reads true in every broken report,
        -- so on its own it separates nothing. What matters per rule is whether
        -- its trigger resolved to a cast spell at all, and whether any live icon
        -- carries its key -- the two independent ways a rule goes inert.
        local FCt, icons = ns._ecmeFC, ns.cdmBarIcons
        for i = 1, #_rules do
            local rule = _rules[i]
            local triggers = {}
            for sp, list in pairs(_castMap) do
                for j = 1, #list do
                    if list[j] == rule then triggers[#triggers + 1] = sp end
                end
            end
            local matched = 0
            if FCt and icons then
                for _, list in pairs(icons) do
                    for j = 1, #list do
                        local f = list[j]
                        local fc = f and FCt[f]
                        if fc and KeyMatches(rule.spellID, fc.spellID) then matched = matched + 1 end
                    end
                end
            end
            print(("  rule%d key=%s src=%s dur=%s trigger=%s casts=[%s] frames=%d%s"):format(
                i, tostring(rule.spellID), tostring(rule.srcKey), tostring(rule.duration),
                tostring(rule.trigger),
                (#triggers > 0) and table.concat(triggers, ",") or "|cffff4444NONE|r",
                matched, (matched == 0) and " |cffff4444<- no icon|r" or ""))
        end
    end
end
