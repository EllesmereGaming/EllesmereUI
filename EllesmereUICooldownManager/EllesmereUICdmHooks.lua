if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUICdmHooks.lua  (v5 -- Mixin Hook Architecture)
--
--  CORE PRINCIPLE: Blizzard manages all cooldown/buff state.
--  We ONLY restyle (borders, shapes, fonts) and reposition (into our bars).
--
--  Hook strategy:
--    - OnCooldownIDSet on all 4 Blizzard CDM mixins -> QueueReanchor
--    - Pool Acquire on all viewers -> QueueReanchor
--    - Viewer Layout hooks -> QueueReanchor (catches frame removals)
--
--  Taint prevention:
--    - Never SetParent/SetScale/Hide/Show on Blizzard frames
--    - Never move Blizzard frames offscreen
--    - Never write custom keys to Blizzard frame tables
--    - All per-frame data in external weak-keyed tables
--    - Unclaimed frames: SetAlpha(0). Claimed: SetAlpha(1).
-------------------------------------------------------------------------------
local _, ns = ...

local cdmBarIcons         = ns.cdmBarIcons
local MAIN_BAR_KEYS       = ns.MAIN_BAR_KEYS

local floor   = math.floor
local GetTime = GetTime
-- 12.2 UNTAGGED [AuraData.applications]: a bar takes a secret only when it is a
-- tagged quantity (unit health and power), and an aura's applications are not.
-- Its site (StackGlow_Feed) is tagged the same.
local IS_122 = EllesmereUI.IS_122 == true
local _, _playerClass = UnitClass("player")
local _isDruid = (_playerClass == "DRUID")

ns._spellOrderDirty = true  -- start dirty so first reanchor builds caches

-- Per-frame decoration state (weak-keyed; FD(frame) makes a frame's record)
local hookFrameData, FD = EllesmereUI.NewFrameData()
ns._hookFrameData = hookFrameData

local FreshAura  -- below (Also Show Below): a read past what was stored in combat

-- Glow at Stacks (per-spell): REPLACES the Buff Glow for icons with a stack
-- comparison, using the spell's effective Buff Glow style (resolved in
-- RefreshCDMIconAppearance).
-- Stack counts read SECRET in restricted combat, so the comparison must never
-- happen in Lua there. One-unit StatusBar windows perform lower and upper
-- bounds C-side; equality intersects one of each. Fixed-size
-- CLAMPTOBLACKADDITIVE masks ride the gates' fill edges and bound every glow
-- texture. Masks keep rendering where SetClipsChildren goes dark on
-- secret-derived rects. Plain counts skip the render gate and start/stop the
-- glow directly. Zero cost unless a spell enables the toggle: no frames, no
-- reads.
do
    local function StackGlowSize(icon)
        local width, height = icon:GetWidth(), icon:GetHeight()
        if not width or width < 5 then width = 36 end
        if not height or height < 5 then height = width end
        return width, height
    end

    -- The gate oversizes the icon by pad on every side and the mask matches the
    -- gate exactly, so a FULL fill puts the open mask over the whole glow --
    -- flipbook/pixel textures overhang the icon edges.
    local function SizeStackGlowMask(st, width, height)
        local w, h = width + st.pad * 2, height + st.pad * 2
        st.mask:SetSize(w, h)
        if st.mask2 then st.mask2:SetSize(w, h) end
    end

    local function NewStackGlowGate(icon, pad)
        local gate = CreateFrame("StatusBar", nil, icon)
        gate:SetPoint("TOPLEFT", icon, "TOPLEFT", -pad, pad)
        gate:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", pad, -pad)
        gate:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
        local fill = gate:GetStatusBarTexture()
        if fill then fill:SetAlpha(0) end
        gate:EnableMouse(false)
        local mask = gate:CreateMaskTexture()
        mask:SetTexture("Interface\\Buttons\\WHITE8x8",
            "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "NEAREST")
        return gate, mask, fill
    end

    local function StackGlowMatches(value, operator, threshold)
        if operator == "lt" then return value < threshold end
        if operator == "lte" then return value <= threshold end
        if operator == "eq" then return value == threshold end
        if operator == "gt" then return value > threshold end
        return value >= threshold
    end

    -- LIVE-FIRST: the item's auraDataCached is (re)written on aura
    -- ASSIGNMENT, so an update-only stack change can leave it holding the
    -- gain-time count -- a threshold crossing would then wait for the next
    -- add/remove to rewrite the cache. The instance-id fetch is authoritative
    -- while its inputs read plain (dirty ticks only, a few icons: cheap).
    -- Under secrecy the iid reads secret and the id-keyed APIs hard-error,
    -- so the cached -- possibly secret -- applications value stays the
    -- gate's source there. Secret probes come FIRST everywhere: even a
    -- boolean or `~= nil` test on a secret is a hard error.
    -- What was stored in combat stays secret after it, until that aura
    -- changes: once auras can be read again, a fresh read answers for the
    -- player's own (FreshAura).
    -- Returns a plain number, a SECRET number, or nil (unknown). With nil, the
    -- second return says why: true while the game hides the aura's data (a
    -- secret instance id, unit or cached table), false when there is none.
    local function ReadBuffApplications(frame)
        local iid = frame.auraInstanceID
        local hidden = (issecretvalue and issecretvalue(iid)) and true or false
        if not hidden and iid then
            local unit = frame.auraDataUnit
            if issecretvalue and issecretvalue(unit) then
                hidden = true
            elseif unit then
                local ok, data = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, iid)
                if ok and data then
                    local a = data.applications
                    if (issecretvalue and issecretvalue(a)) or a ~= nil then
                        return a
                    end
                end
            end
        end
        local ad = frame.auraDataCached
        -- The whole cached aura can be a secret table (restricted unit
        -- auras): indexing it is a hard error, so it reads as unknown.
        if issecretvalue and issecretvalue(ad) then hidden, ad = true, nil end
        local apps = ad and ad.applications
        if (issecretvalue and issecretvalue(apps)) or apps ~= nil then
            return apps
        end
        if hidden then
            local unit = frame.auraDataUnit
            if (issecretvalue and issecretvalue(unit)) or unit ~= "target" then
                local fresh = FreshAura(frame)
                if fresh then return fresh.applications, true end
            end
        end
        return nil, hidden
    end
    -- Exported for the aura active-cache below (Bar Glows stack threshold):
    -- same secret-safe applications read, off whatever pool frame is active.
    ns._ReadBuffApplications = ReadBuffApplications

    local function StartStackGlow(st, width, height)
        -- Both gate masks go over as data: the combat replay of Show Glows Only
        -- in Combat restarts from the recorded opts, so a mask bound out here
        -- would be missing on every texture that replay creates fresh.
        ns.StartNativeGlow(st.glow, st.style, st.r, st.g, st.b, {
            owner = st.icon, width = width, height = height,
            N = st.lines, th = st.thickness, period = st.speed,
            bg = st.background and { r = st.bgR, g = st.bgG, b = st.bgB } or nil,
            maskWith = st.mask,
            maskWith2 = st.mask2,
        })
        st.width, st.height = width, height
        st.started = true
    end

    local function StopStackGlow(st)
        if st.started then
            ns.StopNativeGlow(st.glow)
            st.started = nil
        end
        -- Unconditional: the wrapper is created at alpha 1, so anything an
        -- engine left on it would show through a gate that never opened.
        if st.glow then st.glow:SetAlpha(0) end
        if st.gate then st.gate:SetValue(st.closeValue or 0) end
        if st.gate2 then st.gate2:SetValue(st.closeValue2 or 0) end
    end

    local function StackGlowOnHide(icon)
        local fd = hookFrameData[icon]
        local st = fd and fd.stackGlow
        if st then StopStackGlow(st) end
    end

    -- Icons whose Glow at Stacks watches a target aura: stack changes there
    -- fire no player UNIT_AURA, so the buff ticker adds the target unit
    -- while any exist.
    local targetStackIcons = {}
    local function SetTargetStackIcon(icon, want)
        want = want or nil
        if targetStackIcons[icon] == want then return end
        targetStackIcons[icon] = want
        ns._sgWantTargetAuras = next(targetStackIcons) ~= nil
        if ns.SetBarGlowTargetAuras then ns.SetBarGlowTargetAuras(ns._bgWantTargetAuras) end
    end

    -- The end of the game's restriction makes a count readable again and is no
    -- aura event: one more pass of the buff ticker then, while a glow counts
    -- stacks (an icon's here, or a Bar Glow's: SetupOverlays asks too).
    local gated = {}
    local liftHooked = false
    function ns.StackCountLift()
        if liftHooked then return end
        liftHooked = true
        EllesmereUI.AuraKit.OnRestrictionLift(function()
            if not (next(gated) or ns._barGlowStackSids) then return end
            ns._acGen = (ns._acGen or 0) + 1
            ns._btDirty = true
            if ns.ArmBuffTicker then ns.ArmBuffTicker() end
        end)
    end

    -- (Re)configure or retire an icon's threshold controller. Called from
    -- RefreshCDMIconAppearance with everything pre-resolved; called with only
    -- the icon to tear down (toggle off, frame pooled onto a non-buff spell).
    function ns.StackGlow_Configure(icon, threshold, operator, style, r, g, b, settings)
        local fd = icon and hookFrameData[icon]
        if not fd then return end
        local st = fd.stackGlow
        threshold, style = tonumber(threshold), tonumber(style)
        if operator ~= "lt" and operator ~= "lte" and operator ~= "eq"
           and operator ~= "gte" and operator ~= "gt" then
            operator = "gte"
        end
        if not (threshold and threshold >= 1 and style and style >= 1) then
            if ns.StackGlowTwin_Configure then ns.StackGlowTwin_Configure(icon, nil) end
            if st and st.threshold then
                st.threshold = nil
                gated[icon] = nil
                StopStackGlow(st)
                SetTargetStackIcon(icon, false)
                ns._btDirty = true
                if ns.ArmBuffTicker then ns.ArmBuffTicker() end
            end
            return
        end
        threshold = math.floor(threshold)
        local lines = (settings and settings.buffGlowLines) or 8
        local thickness = (settings and settings.buffGlowThickness) or 2
        local speed = (settings and settings.buffGlowSpeed) or 4
        local background = (settings and settings.buffGlowBackground) or false
        local bgR = background and (settings.buffGlowBackgroundR or 0) or nil
        local bgG = background and (settings.buffGlowBackgroundG or 0) or nil
        local bgB = background and (settings.buffGlowBackgroundB or 0) or nil

        if not st then
            st = { icon = icon }
            fd.stackGlow = st
            -- The gate oversizes the icon so a FULL fill (and therefore the
            -- open mask) covers the glow textures' overhang past the icon
            -- edges (flipbook/pixel padding); proportional so big icons keep
            -- their fringe too.
            local pad = math.ceil(math.max(StackGlowSize(icon)) * 0.4)
            if pad < 12 then pad = 12 end
            st.pad = pad
            st.gate, st.mask, st.fill = NewStackGlowGate(icon, pad)

            -- The mask rides the (alpha-0) fill's edge at a FIXED
            -- gate-sized rect instead of shadowing the fill rect: at value =
            -- min the fill is zero-wide, and a zero-area mask samples
            -- undefined -- a partly passing mask reads as a faint glow below
            -- the comparison. Lower bounds park it left and open at max;
            -- upper bounds open at min and park it right. Equality intersects
            -- one of each. NEAREST avoids a leaking edge texel.
            SizeStackGlowMask(st, StackGlowSize(icon))

            st.glow = CreateFrame("Frame", nil, icon)
            st.glow:SetAllPoints(icon)
            st.glow:EnableMouse(false)
            icon:HookScript("OnHide", StackGlowOnHide)
        end

        local changed = st.threshold ~= threshold or st.operator ~= operator or st.style ~= style
            or st.r ~= r or st.g ~= g or st.b ~= b or st.lines ~= lines
            or st.thickness ~= thickness or st.speed ~= speed
            or st.background ~= background or st.bgR ~= bgR
            or st.bgG ~= bgG or st.bgB ~= bgB
        st.threshold, st.operator, st.style = threshold, operator, style
        gated[icon] = true
        ns.StackCountLift()
        st.r, st.g, st.b = r, g, b
        st.lines, st.thickness, st.speed = lines, thickness, speed
        st.background, st.bgR, st.bgG, st.bgB = background, bgR, bgG, bgB
        if changed then
            StopStackGlow(st)
            local upper = operator == "lt" or operator == "lte"
            local edge = (operator == "gt" or operator == "lte")
                and threshold + 1 or threshold
            st.gate:SetMinMaxValues(edge - 1, edge)
            st.mask:ClearAllPoints()
            st.mask:SetPoint(upper and "LEFT" or "RIGHT",
                st.fill or st.gate, "RIGHT", 0, 0)
            st.closeValue = upper and edge or edge - 1
            st.openValue = upper and edge - 1 or edge

            if operator == "eq" and not st.gate2 then
                st.gate2, st.mask2, st.fill2 = NewStackGlowGate(icon, st.pad)
                SizeStackGlowMask(st, StackGlowSize(icon))
            end
            if st.gate2 then
                local equality = operator == "eq"
                st.gate2:SetMinMaxValues(equality and threshold or 0,
                    equality and threshold + 1 or 1)
                st.mask2:ClearAllPoints()
                st.mask2:SetPoint(equality and "LEFT" or "RIGHT",
                    st.fill2 or st.gate2, "RIGHT", 0, 0)
                st.closeValue2 = equality and threshold + 1 or 0
            end
            StopStackGlow(st)
        end
        -- Where a count can hide, a twin the game draws may take the glow over
        -- (EUI_CDM_StackGlowTwin.lua); it reads the settings from st.
        if ns.StackGlowTwin_Configure then ns.StackGlowTwin_Configure(icon, st, changed) end
        ns._btDirty = true
        if ns.ArmBuffTicker then ns.ArmBuffTicker() end
    end

    -- Buff-tick feed for thresholded icons (the normal buff glow is suppressed
    -- for them). Plain counts decide in Lua; secret counts go straight to the
    -- gate and the engine's clamp + the mask decide what renders.
    function ns.StackGlow_Feed(icon, active)
        local fd = icon and hookFrameData[icon]
        local st = fd and fd.stackGlow
        if not (st and st.threshold) then return end
        -- A twin the game draws has the glow (EUI_CDM_StackGlowTwin.lua).
        if fd.sgTwin then
            if st.started then StopStackGlow(st) end
            return
        end
        if not active then
            StopStackGlow(st)
            return
        end
        local unit = icon.auraDataUnit
        if not (issecretvalue and issecretvalue(unit)) and unit then
            SetTargetStackIcon(icon, unit == "target")
        end
        local applications = ReadBuffApplications(icon)
        local secret = issecretvalue and issecretvalue(applications)
        -- 12.2 UNTAGGED [AuraData.applications]: once tagged, drop this branch.
        if IS_122 and secret then
            -- 12.2: the gate cannot take it; a hidden count fails open, as an
            -- unknown one does below.
            applications = st.openValue
        elseif not secret then
            -- Unknown count on an active buff fails OPEN; known counts use the
            -- selected comparison without touching the secret-value path.
            if applications == nil then
                applications = st.openValue
            elseif not StackGlowMatches(applications, st.operator, st.threshold) then
                StopStackGlow(st)
                return
            end
        end
        st.gate:SetValue(applications)
        if st.gate2 then
            st.gate2:SetValue(st.operator == "eq" and applications or 1)
        end
        st.glow:SetFrameLevel(icon:GetFrameLevel() + 16)
        local width, height = StackGlowSize(icon)
        if not st.started or math.abs(width - (st.width or 0)) > 0.01
           or math.abs(height - (st.height or 0)) > 0.01 then
            -- Size changed (or first start): re-derive the gate's overhang
            -- pad from the LIVE size, so the open mask keeps covering the
            -- glow fringe -- the creation-time pad may have come from the
            -- pre-layout fallback size, and icons resize with settings.
            local pad = math.ceil(math.max(width, height) * 0.4)
            if pad < 12 then pad = 12 end
            if pad ~= st.pad then
                st.pad = pad
                st.gate:ClearAllPoints()
                st.gate:SetPoint("TOPLEFT", icon, "TOPLEFT", -pad, pad)
                st.gate:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", pad, -pad)
                if st.gate2 then
                    st.gate2:ClearAllPoints()
                    st.gate2:SetPoint("TOPLEFT", icon, "TOPLEFT", -pad, pad)
                    st.gate2:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", pad, -pad)
                end
            end
            SizeStackGlowMask(st, width, height)
            StartStackGlow(st, width, height)
        end
    end
end

-- Force active buff glows to re-apply on the next buff tick (<=0.1s), whatever
-- they look like. fd.buffGlowActive "stale": drawn, and to be drawn again (or
-- stopped) by the tick, which only starts a glow while the flag is not true.
function ns.RefreshBuffGlows()
    for _, icons in pairs(cdmBarIcons) do
        for fi = 1, #icons do
            local frame = icons[fi]
            local fd = frame and hookFrameData[frame]
            if fd and fd.buffGlowActive then
                fd.buffGlowActive = "stale"
                ns._btDirty = true
            end
        end
    end
    if ns._btDirty and ns.ArmBuffTicker then ns.ArmBuffTicker() end
end

-- What a bar's settings give its Buff Glows, as one string: the buff tick notes
-- it on each glow it draws (fd.buffGlowLook). A per-icon override is compared by
-- RefreshCDMIconAppearance.
function ns.BuffGlowLook(bd)
    local cc = EllesmereUI.GetClassColor(EllesmereUI._playerClass)
    return strjoin("|", tostringall(bd.buffGlowType, bd.buffGlowMode,
        bd.buffGlowR, bd.buffGlowG, bd.buffGlowB,
        bd.buffGlowLines, bd.buffGlowThickness, bd.buffGlowSpeed, bd.buffGlowBackground,
        bd.buffGlowBackgroundR, bd.buffGlowBackgroundG, bd.buffGlowBackgroundB,
        cc.r, cc.g, cc.b))
end

-- A bar rebuild (an option, a profile, an override): every Buff Glow drawn in
-- another look than its bar has now goes stale. The tick never visits a hidden
-- icon (its buff is down), so that one's glow comes down here, or it would come
-- back with the icon.
function ns.RestyleBuffGlows(bars)
    local looks
    for frame, fd in pairs(hookFrameData) do
        if fd.buffGlowActive then
            if not looks then
                looks = {}
                for _, bd in ipairs(bars) do looks[bd.key] = ns.BuffGlowLook(bd) end
            end
            local fc = ns._ecmeFC[frame]
            if fd.buffGlowLook ~= looks[fc and fc.barKey] then
                if frame:IsShown() then
                    fd.buffGlowActive = "stale"
                else
                    ns.StopNativeGlow(fd.buffGlowOverlay)
                    fd.buffGlowActive = false
                end
                ns._btDirty = true
            end
        end
    end
    if looks and ns._btDirty and ns.ArmBuffTicker then ns.ArmBuffTicker() end
end

-- Take a pandemic glow down when its icon hides. The buff tick only visits SHOWN
-- frames, so a glow lit at the moment the icon hides -- which is how every
-- pandemic ends, the aura runs out and Blizzard hides the buff icon -- can never
-- reach the tick's stop branch. The textures keep animating on the hidden overlay
-- and come back up WITH the icon on the buff's next application, flashing a
-- pandemic glow over a freshly cast aura until the next tick takes it down.
-- Blizzard's pandemic flag is dropped with it: ShowPandemicStateFrame is the only
-- thing that sets it and it stops being called once the item goes inactive, so a
-- stale true would just re-light the glow on the next tick. Hooked lazily from the
-- overlay build below, so a bar with no pandemic glow never pays for it.
--
-- Clearing the flag is not enough on its own when the aura ends EARLY (dispelled,
-- target lost, pool release) instead of running out. Blizzard computes the
-- pandemic window once, on the aura landing, and never clears it on the way out:
-- CheckSetPandemicAlertTriggerTime returns before touching pandemicStartTime /
-- pandemicEndTime once the aura is inactive. The item is still registered for the
-- viewer's OnUpdate and the viewer never stops running it (visibility of the ITEM
-- is not consulted), so a window whose aura is already gone keeps satisfying
-- IsInPandemicTime and re-sets the flag on the hidden icon a frame later. Re-apply
-- inside that leftover window and the tick lights a full pandemic glow over a
-- fresh aura, held until the DEAD aura's end time passes.
--
-- So the flag is also marked unusable from here until the item computes a new
-- window (ns._PandemicWindowSet). Only when the aura is really gone -- Blizzard
-- clears auraInstanceID before hiding the icon, while a bar merely being hidden
-- leaves it set -- so a visibility toggle mid-pandemic keeps its glow. The bias is
-- deliberate: a suppressed glow costs a tick, a wrong one is what was reported.
function ns._PandemicIconHide(self)
    local fd = hookFrameData[self]
    if fd then
        if fd.pandemicGlowActive then
            if fd.pandemicOverlay then ns.StopNativeGlow(fd.pandemicOverlay) end
            fd.pandemicGlowActive = false
        end
        -- auraInstanceID can be SECRET in instanced combat; comparing a
        -- secret against nil yields a secret boolean the `if` would error
        -- testing. A secret ID means the aura state is unknowable: take the
        -- conservative path (not stale), same bias as the visibility toggle.
        local aid = self.auraInstanceID
        if not (_G.issecretvalue and _G.issecretvalue(aid)) and aid == nil then
            fd._panStale = true
        end
    end
    if ns._pandemicState then ns._pandemicState[self] = nil end
end

-- Blizzard recomputed the pandemic window, so the flag describes the aura that is
-- on the icon NOW. Runs on every application that carries time over, well before
-- the window itself opens.
function ns._PandemicWindowSet(self)
    local fd = hookFrameData[self]
    if fd then fd._panStale = nil end
end

ns.FD = FD

-------------------------------------------------------------------------------
--  Show When Missing: "Also Show Below N Seconds" (per-icon, off by default).
--  The active buff comes back for its last N seconds. One timer per opted-in
--  active buff, armed from the reanchor pass: at its deadline it re-checks only
--  that icon and flips it in place (ns.MissingFlip, EUI_CDM_HookReanchor.lua);
--  anything else that changed goes back to the full reanchor. Nothing runs in
--  between. An aura whose times read secret stays hidden; in combat the bars
--  re-check once it ends.
-------------------------------------------------------------------------------
do
    -- A fresh read for an aura cached in combat (its times stay secret until
    -- Blizzard re-caches it), out of combat and only while auras are not
    -- restricted (a retail key keeps them restricted between pulls, where no
    -- read can answer). The exact instance while its id and unit read plain;
    -- else the spell's aura, only one the player or their pet cast (the
    -- viewer caches the player's own auras, and a by-spell read can answer
    -- with another caster's copy).
    FreshAura = function(frame)
        if InCombatLockdown() then return nil end
        local restricted = C_Secrets.ShouldAurasBeSecret()
        if issecretvalue(restricted) or restricted ~= false then return nil end
        local iid, unit = frame.auraInstanceID, frame.auraDataUnit
        if not issecretvalue(iid) and not issecretvalue(unit) and iid and unit then
            local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, iid)
            if ok and a and not issecretvalue(a) then return a end
        end
        local id = frame.auraSpellID
        if issecretvalue(id) or not id then
            local ci = frame.cooldownInfo
            if issecretvalue(ci) then return nil end
            id = ci and ci.spellID
            if issecretvalue(id) or not id then return nil end
        end
        local a = C_UnitAuras.GetPlayerAuraBySpellID(id)
        if issecretvalue(a) or not a then return nil end
        local mine = a.isFromPlayerOrPlayerPet
        if issecretvalue(mine) or not mine then return nil end
        return a
    end

    -- The buff's expiration time and time rate, read the way Blizzard's
    -- GetCooldownValues reads them (a totem item's data first). nil when
    -- unknown, with a second return: true while a later fresh read can still
    -- answer (the times read secret, or no aura is cached), false for an aura
    -- with no end (a form, a stance: it never shows below N seconds). The
    -- cached aura can itself be a SECRET TABLE: Blizzard fills it from aura
    -- queries that hide the whole aura while the unit's auras are restricted,
    -- and indexing one is a hard error. Secret probes come first: any other
    -- test on a secret is a hard error.
    local function ReadExpiration(frame)
        local td = frame.totemData
        local src = td or frame.auraDataCached
        local fresh = false
        if issecretvalue(src) or not src then
            if td then return nil, true end
            src, fresh = FreshAura(frame), true
            if not src then return nil, true end
        end
        local exp = src.expirationTime
        if issecretvalue(exp) then
            -- One fresh read per call: a fresh aura that still reads secret is the answer.
            if td or fresh then return nil, true end
            src = FreshAura(frame)
            exp = src and src.expirationTime
            if not src or issecretvalue(exp) then return nil, true end
        end
        if type(exp) ~= "number" or exp <= 0 then return nil, false end
        local rate
        if td then rate = src.modRate else rate = src.timeMod end
        if issecretvalue(rate) or type(rate) ~= "number" or rate <= 0 then rate = 1 end
        return exp, rate
    end

    local function Disarm(fc)
        if fc._missingTimer then fc._missingTimer:Cancel(); fc._missingTimer = nil end
        fc._missingExp = nil
    end

    local Deadline

    local function AfterCombat() ns.QueueReanchor() end

    -- One timer per icon, memoized on the aura's expiration (a new N disarms
    -- first, in ns.MissingShowBelow).
    local function Arm(frame, fc, exp, delay)
        if fc._missingTimer and fc._missingExp == exp then return end
        Disarm(fc)
        fc._missingExp = exp
        fc._missingTimer = C_Timer.NewTimer(delay, function()
            fc._missingTimer = nil
            Deadline(frame, fc, exp)
        end)
    end

    -- From the reanchor pass, a deadline or the buff ticker, for a Show When
    -- Missing buff; seconds nil = option off. Returns true while the buff
    -- should show, with the timer armed for its next change.
    function ns.MissingShowBelow(frame, fc, seconds)
        if not seconds or seconds <= 0 then
            if fc._missingTimer or fc._missingLow or fc._missingN then
                Disarm(fc)
                fc._missingLow, fc._missingN = nil, nil
            end
            return false
        end
        -- Runtime session gate: the per-pass checks for gone buffs start
        -- once any icon uses the option.
        ns._cdmAnyMissingBelow = true
        if fc._missingN ~= seconds then Disarm(fc); fc._missingN = seconds end
        local exp, rate = ReadExpiration(frame)
        if not exp then
            Disarm(fc); fc._missingLow = nil
            -- Times unreadable in combat (rate is then the retry answer): re-check
            -- the bars once it ends. An aura with no end has nothing to wait for.
            if rate and InCombatLockdown() then ns.CombatQueue.Defer("CDMMissingBelow", AfterCombat) end
            return false
        end
        local left = (exp - GetTime()) / rate
        if left <= seconds then
            -- Showing. Re-check once this aura would have ended: refreshed, it
            -- hides again; gone, Blizzard's hide edge has the last word (an
            -- expired one never re-arms).
            fc._missingLow = seconds
            if left > 0 then Arm(frame, fc, exp, left * rate + 0.2) else Disarm(fc) end
            return true
        end
        fc._missingLow = nil
        Arm(frame, fc, exp, (left - seconds) * rate)
        return false
    end

    -- Re-check one icon and flip it when its state changed.
    local function Recheck(frame, fc)
        local show = ns.MissingShowBelow(frame, fc, fc._missingN)
        if show == (fc._missingActiveHidden and true or false) then
            ns.MissingFlip(frame, fc, not show)
        end
    end

    -- A deadline: the same aura on a shown, routed frame flips in place; any
    -- other change goes back to the full reanchor pass.
    Deadline = function(frame, fc, exp)
        if fc._missingN and fc.barKey
           and frame:IsShown() and ReadExpiration(frame) == exp then
            Recheck(frame, fc)
        else
            fc._missingExp = nil
            ns.QueueReanchor()
        end
    end

    -- Buff ticker (armed by the aura change): a refresh, a shorter
    -- re-application or a time that now reads secret re-checks the icon at
    -- once instead of at its old deadline.
    function ns.MissingRecheck(frame, fc)
        local exp = ReadExpiration(frame)
        if exp and exp == fc._missingExp then return end
        Recheck(frame, fc)
    end
end
-------------------------------------------------------------------------------
--  Resource verification for the CD Ready Glow.
--
--  IsSpellUsable() can briefly report a resource-gated spell usable right after
--  login/reload, before power data settles. HasEnoughResources re-derives from
--  live UnitPower()/UnitPowerMax(). Callers AND it with IsSpellUsable so only
--  the resource portion gets a second opinion; CD/form/lockout gating is
--  unaffected. Declared early (Lua locals are visible only after declaration).
--  GetSpellPowerCost() allocates per call and cost changes only on talent/spec
--  swap: cache it, invalidate on PLAYER_SPECIALIZATION_CHANGED + PEW, so the
--  hot path (every UNIT_POWER_UPDATE) is a table lookup.
-------------------------------------------------------------------------------
local _spellPowerCostCache = {}

local function InvalidateSpellPowerCostCache()
    wipe(_spellPowerCostCache)
end
ns.InvalidateSpellPowerCostCache = InvalidateSpellPowerCostCache

do
    local _pccInvalidateFrame = ns.TakeShell()
    _pccInvalidateFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    _pccInvalidateFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    _pccInvalidateFrame:SetScript("OnEvent", InvalidateSpellPowerCostCache)
end

local function HasEnoughResources(spellID)
    if not (C_Spell and C_Spell.GetSpellPowerCost) then return true end
    -- nil = not yet checked, false = no cost (always enough), table = cost list.
    local cached = _spellPowerCostCache[spellID]
    if cached == nil then
        local costs = C_Spell.GetSpellPowerCost(spellID)
        if not costs or #costs == 0 then
            _spellPowerCostCache[spellID] = false  -- no resource gate
            return true
        end
        _spellPowerCostCache[spellID] = costs
        cached = costs
    elseif cached == false then
        return true  -- no resource gate, cached
    end
    for _, c in ipairs(cached) do
        local powerType = c.type
        if powerType then
            local cost = c.cost or 0
            if c.costPercent and c.costPercent > 0 then
                -- Power can be SECRET in tainted combat: uncomparable, so default
                -- to castable rather than throw.
                local maxP = UnitPowerMax("player", powerType)
                if issecretvalue and issecretvalue(maxP) then return true end
                cost = math.max(cost, (c.costPercent / 100) * maxP)
            end
            if cost > 0 then
                local cur = UnitPower("player", powerType)
                if issecretvalue and issecretvalue(cur) then return true end
                if cur < cost then return false end
            end
        end
    end
    return true
end
ns.HasEnoughResources = HasEnoughResources

-- True once real UNIT_POWER_FREQUENT data arrives after PEW: at login
-- IsSpellUsable/GetSpellPowerCost can read stale/empty (0 cost = "enough"),
-- so glow decisions stay untrusted until then; listener re-fires QueueCDGlowUpdate.
ns._cdGlowPowerConfirmed = true

-------------------------------------------------------------------------------
--  Constants
-------------------------------------------------------------------------------
local VIEWER_NAMES = {
    "EssentialCooldownViewer",
    "UtilityCooldownViewer",
    "BuffIconCooldownViewer",
    "BuffBarCooldownViewer",
}

-- The 4 viewer frames are created once per session and never replaced: cache
-- them instead of repeating _G lookups (10Hz aura ticker + CD Ready Glow update
-- both loop all 4 often).
local _viewerFrameCache = {}
local function GetViewerFrame(vi)
    local f = _viewerFrameCache[vi]
    if not f then
        f = _G[VIEWER_NAMES[vi]]
        if f then _viewerFrameCache[vi] = f end
    end
    return f
end

local VIEWER_TO_BAR = {
    EssentialCooldownViewer = "cooldowns",
    UtilityCooldownViewer   = "utility",
    BuffIconCooldownViewer  = "buffs",
}

-- Master guard: suspend ALL hook logic while Blizzard CDM settings is open.
-- Any interaction with frames during settings editing causes taint.
local function IsCDMSettingsOpen()
    return CooldownViewerSettings and CooldownViewerSettings:IsShown()
end

-- Main-chunk locals the EUI_CDM_Hook*.lua files re-import by name.
EllesmereUI.NewInternals(ns, "_hookInternals", {
    _isDruid = _isDruid, FD = FD, GetViewerFrame = GetViewerFrame,
    hookFrameData = hookFrameData, IsCDMSettingsOpen = IsCDMSettingsOpen,
    VIEWER_NAMES = VIEWER_NAMES, VIEWER_TO_BAR = VIEWER_TO_BAR,
})
