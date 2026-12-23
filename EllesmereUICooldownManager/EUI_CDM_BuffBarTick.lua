if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_BuffBarTick.lua
--
--  The combat and visibility gates and UpdateTrackedBuffBarTimers, the
--  per-frame tick.
--  Reads the earlier Tracking Bars files through ns and ns._buffBarInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._buffBarInternals
-- EllesmereUICdmBuffBars.lua or an earlier Tracking Bars file failed to load.
if not I or I.broken then return end
I.broken = true

local GetTime = GetTime
local pcall = pcall
-- 12.2 UNTAGGED [AuraData.applications, Blizzard buff bar GetValue] and 12.2
-- ACCESS [CooldownViewer Buff Bar items]: a bar takes a secret only when it is a
-- tagged quantity (unit health and power): an aura's stack count and Blizzard's
-- buff bar values are not, and Blizzard's buff bar refuses our reads while auras
-- are secret. Each is unreadable then, and an unreadable fill here shows full.
-- The four sites below are tagged the same (blzLocked: the paired item's reads).
local IS_122 = EllesmereUI.IS_122 == true
local CanAccessObject = EllesmereUI.CanAccessObject
local abs = math.abs
local min = math.min

local _pandemicState, FormatTime = I._pandemicState, I.FormatTime
local LifebloomPandemic, _tbbWake = I.LifebloomPandemic, I._tbbWake
local ReflowVisibleGroupedTBBars, tbbFrames = I.ReflowVisibleGroupedTBBars, I.tbbFrames
local AnchorTBBSparkState, ApplyTBBTickMarks = I.AnchorTBBSparkState, I.ApplyTBBTickMarks
local FeedTBBThresholdOverlay, _tbbStickyCdID = I.FeedTBBThresholdOverlay, I._tbbStickyCdID
local AssignFramesToConfigs, CfgWantsSID = I.AssignFramesToConfigs, I.CfgWantsSID
local MatchesSID, TbbCfgFamilyMatch = I.MatchesSID, I.TbbCfgFamilyMatch
local TbbNameFamily, TbbSlotVariantLabeled = I.TbbNameFamily, I.TbbSlotVariantLabeled
local _potionDur, _potionExpiry, _ts = I._potionDur, I._potionExpiry, I._ts
local _UpdateSelfTimedBar, ClearPandemic = I._UpdateSelfTimedBar, I.ClearPandemic
local EffectiveIconSpellID = I.EffectiveIconSpellID
local GetBlizzBarFontStrings, MirrorEngineTimer = I.GetBlizzBarFontStrings, I.MirrorEngineTimer
local TIME_SPIRAL_DURATION, UpdateLustBar = I.TIME_SPIRAL_DURATION, I.UpdateLustBar
local UpdatePandemic, UpdateStacks = I.UpdatePandemic, I.UpdateStacks
local _UpdateCooldownBar, SetAssignDirty = I._UpdateCooldownBar, I.SetAssignDirty

-- A totem's or a guardian's time on a paired bar (the mirror branch calls
-- TotemBarFill only while Blizzard's bar cannot be read or fed). Blizzard's bar
-- shows its item's totem time there; ours takes the totem slot's own timer
-- object, which the status bar drains by itself and the timer text reads, hidden
-- or not. The slot is Blizzard's own record while that reads plain, else the
-- slot the player's own cast filled (EUI_CDM_TotemSlots.lua). The timer is
-- handed over again only when the slot, the bar's config or the totems change
-- (ns._totemGen: one step per totem update), or when the bar drew no totem
-- timer in the pass before (_tbbWake._totemPrev). False: no totem, or no slot
-- known, and the caller keeps the full bar.
-- 12.2 ACCESS [CooldownViewer Buff Bar items]: defined on 12.2 only.
local TotemBarFill
if IS_122 then
    local GetTotemDuration = GetTotemDuration
    local IMMEDIATE = Enum.StatusBarInterpolation.Immediate
    local REMAINING = Enum.StatusBarTimerDirection.RemainingTime
    TotemBarFill = function(bar, blzChild, cfg, sb, smooth, now)
        local slot
        local td = blzChild.totemData
        if issecretvalue(td) then
            slot = ns.TotemSlotForEntry(blzChild.cooldownID)
        elseif type(td) == "table" then
            slot = td.slot
            if issecretvalue(slot) then slot = ns.TotemSlotForEntry(blzChild.cooldownID) end
        end
        if type(slot) ~= "number" then return false end
        local gen = ns._totemGen
        local fresh = bar._totemAt == nil or bar._totemAt ~= _tbbWake._totemPrev
        if fresh or bar._totemSlot ~= slot or bar._totemGen ~= gen or bar._totemCfg ~= cfg then
            local dur = GetTotemDuration(slot)
            if not issecretvalue(dur) and dur == nil then return false end
            bar._totemSlot, bar._totemGen, bar._totemCfg, bar._totemDur = slot, gen, cfg, dur
            sb:SetMinMaxValues(0, 1)
            sb:SetTimerDuration(dur, smooth or IMMEDIATE, REMAINING)
            -- A bar that comes from another fill snaps to the timer.
            if fresh then sb:SetToTargetValue() end
        end
        bar._totemAt = now
        return true
    end
end

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._buffBarInternals, which hands the value to every copy.
local ECME
I.ecmeSetters[#I.ecmeSetters + 1] = function(v) ECME = v end
-- Feature-gating flags (rebuilt in BuildTrackedBuffBars, read in tick)
local _anyPandemic = false
I.anyPandemicSetters[#I.anyPandemicSetters + 1] = function(v) _anyPandemic = v end
local _anyThreshold = false
I.anyThresholdSetters[#I.anyThresholdSetters + 1] = function(v) _anyThreshold = v end
local _anyStacks = false
I.anyStacksSetters[#I.anyStacksSetters + 1] = function(v) _anyStacks = v end
local _anyVisCond = false
I.anyVisCondSetters[#I.anyVisCondSetters + 1] = function(v) _anyVisCond = v end
local tbbTickFrame
I.tickFrameSetters[#I.tickFrameSetters + 1] = function(v) tbbTickFrame = v end
-- Group reflow gate: see _MarkTBBReflowDirty in EUI_CDM_BuffBarGroups.lua.
local _tbbReflowDirty = true
I.reflowDirtySetters[#I.reflowDirtySetters + 1] = function(v) _tbbReflowDirty = v end
-- Smooth-fill switch memo for the tick: GetTBBSmoothSettings walks the profile store,
-- and its result can only change with the active profile name or the live spec-profile bucket, both re-read per tick without a call.
local _tickSm, _tickSmProf, _tickSmSp
-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off.
-- The Tracking Bars' one setter: it also puts the engine's table on
-- ns._motion, which the presets, cooldown and build files read at their
-- seams (a harness loads the cooldown file whole over a stand-in). A bar the
-- tick shows fades in (M.Arrive, "element"), except under a Decimals timer
-- twin (bar._tbbEngineFS: its timer is a frame of its own over the bar,
-- drawn at the bar's opacity, so it would not fade with it) and a game-drawn
-- bar (bar._tbbEngineMode: its twin carries the opacity). The opacity lerp
-- at the end of the tick may write the bar's alpha while the fade plays; that
-- write is lost when the fade lands on the alpha the bar had at its show, and
-- the lerp goes on from there to its target. While the feature is on, the
-- idle sleeper never parks the tick with a lerp still on its way, so the bar
-- always ends where the lerp takes it.
local M
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v; ns._motion = v end

-------------------------------------------------------------------------------
--  "Only In Combat" gate
--  Combat state comes from the main module's event-tracked flag (debounced combat
--  exit, so a mob dying between pulls does not flash every bar away).
--  InCombatLockdown() is only the fallback for a load order that has not published
--  the shared read yet.
-------------------------------------------------------------------------------
local function TBBInCombat()
    if ns.CDMInCombat then return ns.CDMInCombat() end
    return InCombatLockdown() and true or false
end

-- Park a bar the combat gate hides. Drops the same transient render state the inactive
-- branches drop, so the next in-combat show re-resolves icon/name/fill from scratch instead of mirroring a stale frame.
local function HideTBBBarForCombat(bar)
    -- Already parked: nothing to tear down, and clearing _nameSet here would make the
    -- deferred name-fill pass re-resolve the spell every frame for the whole time out of combat.
    if not bar:IsShown() then return end
    if bar._pandemicGlowActive then ClearPandemic(bar) end
    if bar._stacksText then bar._stacksText:Hide() end
    bar._stackCount = 0
    bar._cachedBlizzFillTex   = nil
    bar._cachedOurFillTex     = nil
    bar._cachedBlizzIconTex   = nil
    bar._cachedBlizzIconOwner = nil
    bar._lastIconSID = nil
    bar._nameSet     = nil
    bar:Hide()
end

-------------------------------------------------------------------------------
--  "Visibility" gate (CDM-Bars-style mode + options, TBB-scoped)
--  Mirrors _CDMApplyVisibility's priority-2/3 checks (EUI_CDM_Rebuild.lua),
--  but folded into TBB's own tick since TBB bars are not native CDM bars.
--  Zero cost for bars without a condition: the tick consults the gate only
--  for bars flagged at build (bar._tbbVisCond) and fills the shared state
--  table ONCE per pass (TBBFillVisState) when any bar carries a condition.
-------------------------------------------------------------------------------
local _tbbVisState = {}

local function TBBFillVisState()
    local inRaid = IsInRaid and IsInRaid() or false
    _tbbVisState.inCombat = TBBInCombat()
    _tbbVisState.inRaid = inRaid
    _tbbVisState.inParty = not inRaid and (IsInGroup and IsInGroup() or false)
end

local function TBBVisibilityHides(cfg)
    if EllesmereUI.CheckVisibilityOptions(cfg) then
        return true
    end

    local vis = cfg.barVisibility or "always"
    local visExt = EllesmereUI.EvalVisibilityExtended(cfg, "barVisibility", _tbbVisState, EllesmereUI.VIS_CAPS_DEFAULT)
    if visExt ~= nil then return not visExt end
    if vis == "never" then return true end
    if vis == "in_combat" then return not _tbbVisState.inCombat end
    if vis == "out_of_combat" then return _tbbVisState.inCombat end
    if vis == "in_raid" then return not _tbbVisState.inRaid end
    if vis == "in_party" then return not _tbbVisState.inParty end
    if vis == "solo" then return _tbbVisState.inRaid or _tbbVisState.inParty end
    return false
end

-- Does this bar rely on a Visibility mode or option? Mirrors what TBBVisibilityHides reads,
-- minus hideWhenInactive/onlyInCombat, which flip on the aura and combat edges the sleeper
-- already wakes on. Option keys come from the shared list so a new one is covered here too.
local function TBBUsesVisCondition(cfg)
    if not cfg then return false end
    local vis = cfg.barVisibility
    if vis and vis ~= "always" then return true end
    local vm = cfg.visibilityModes
    if type(vm) == "table" and next(vm) then return true end
    local keys = EllesmereUI.VIS_OPT_KEYS
    if keys then
        for i = 1, #keys do
            if cfg[keys[i]] then return true end
        end
    end
    return false
end

-- Name, icon, auto fill color and stacks on a mirrored bar change only when
-- Blizzard refreshes the bound frame's data: on player and target aura events
-- and target changes (the wake frame counts both), a new binding or slot, and
-- the active edge. So the tick re-reads them on those edges, once more on the
-- tick after (Blizzard cleans a dirty frame in its own OnUpdate, which may run
-- after ours), and at least every TBB_CONTENT_REFRESH seconds for the edges it
-- does not count (totems, spell overrides, icon updates). Every path that
-- leaves the active mirror, and every settings apply, clears bar._cChild, so a
-- return is always an edge. An unreadable cooldownID fails open to every tick.
local TBB_CONTENT_REFRESH = 0.25
local function TBBContentDue(bar, blzChild, cfg, wasShown, now)
    local cd = blzChild.cooldownID
    local pGen, tGen = _tbbWake._fbPGen, _tbbWake._fbTGen
    local sticky = _tbbStickyCdID[cfg]
    if not wasShown or bar._cChild ~= blzChild or bar._cPGen ~= pGen
       or bar._cTGen ~= tGen or bar._cSticky ~= sticky
       or issecretvalue(cd) or bar._cCdID ~= cd then
        bar._cChild, bar._cPGen, bar._cTGen, bar._cSticky = blzChild, pGen, tGen, sticky
        bar._cCdID = not issecretvalue(cd) and cd or nil
        bar._cAgain = true
        bar._cAt = now
        return true
    end
    if bar._cAgain or now - bar._cAt >= TBB_CONTENT_REFRESH then
        bar._cAgain = nil
        bar._cAt = now
        return true
    end
    return false
end

-- WoW Forever linked-aura bar (EUI_CDM_ForeverLinkedAura.lua) with Decimals:
-- tenths while the time left the module keeps is under the bar's threshold
-- (true); false leaves the timer to Blizzard's text.
local function LinkedTenths(bar, blzChild, cfg, now)
    local left = ns.CDM_LinkedAuraLeft(blzChild, now)
    if not left or left >= ns.TBBDecimalThreshold(cfg.timerDecimalThreshold) then return false end
    bar._timerText:SetFormattedText("%.1f", left)
    return true
end

-------------------------------------------------------------------------------
--  Main Tick: UpdateTrackedBuffBarTimers
--  Direct reskin of Blizzard's BuffBarCooldownViewer StatusBars: reads
--  min/max/value from Blizzard's Bar, zero duration computation.
-------------------------------------------------------------------------------
function ns.UpdateTrackedBuffBarTimers()
    if not ECME or not ECME.db then return end
    local tbb = ns.GetTrackedBuffBars()
    local bars = tbb.bars
    if not bars then return end

    -- Liveness for the idle sleeper: set by any branch below that is actually animating or tracking something this tick.
    local tickLive = false
    local now = GetTime()
    -- 12.2 ACCESS [CooldownViewer Buff Bar items]: the pass before this one, for
    -- TotemBarFill (top of the file).
    if IS_122 then _tbbWake._totemPrev, _tbbWake._totemNow = _tbbWake._totemNow, now end

    -- Resolved once per tick, not per bar: the bind-miss fallback below asks the target
    -- for a debuff the player applied, and there is no point asking with nothing targeted.
    local hasTarget = UnitExists and UnitExists("target") and true or false
    -- Aura restriction, asked once per pass and only when a custom-ID bar needs it.
    local auraClear

    -- Profile-wide smooth-fill switches, resolved once per tick for every fill site (absent buffs key = enabled; absent cooldowns key = OFF).
    local sm
    do
        local pn = EllesmereUIDB and EllesmereUIDB.activeProfile
        local sp = ns._cachedSpecProfiles
        if _tickSm and pn == _tickSmProf and sp == _tickSmSp then
            sm = _tickSm
        else
            sm = ns.GetTBBSmoothSettings and ns.GetTBBSmoothSettings()
            _tickSm, _tickSmProf, _tickSmSp = sm, pn, sp
        end
    end
    if sm then
        _tbbWake._smoothBuffs = sm.buffs ~= false
        _tbbWake._smoothCooldowns = sm.cooldowns == true
    else
        _tbbWake._smoothBuffs, _tbbWake._smoothCooldowns = true, false
    end

    -- Self-heal placeholder mode when the user navigates away from Tracking Bars
    if ns._tbbPlaceholderMode then
        local am = EllesmereUI:GetActiveModule()
        local ap = EllesmereUI:GetActivePage()
        if am ~= "EllesmereUICooldownManager" or ap ~= "Tracking Bars" then
            ns._tbbPlaceholderMode = false
            if ns.HideTBBPlaceholders then ns.HideTBBPlaceholders() end
            -- Auras may have moved while the preview was up: re-pair on the first real mirror tick.
            SetAssignDirty(true)
            -- The preview may have written the self-timed bars' timer text and
            -- the mirrored bars' name, icon and stacks: drop their stamps so the
            -- next live tick rewrites them.
            for bi = 1, #tbbFrames do
                local b = tbbFrames[bi]
                if b then b._stTxtKey = nil; b._cChild = nil end
            end
        end
    end


    -- Pair configs to Blizzard frames ONE-TO-ONE up front, consuming each frame once, so two
    -- configs sharing a cooldownInfo (Eclipse Solar+Lunar) cannot both mirror the same frame and show twice.
    local assignment = AssignFramesToConfigs(bars)

    -- Visibility gate inputs, once per pass, only when some bar has a condition.
    if _anyVisCond then TBBFillVisState() end

    -- Audio on Buff Loss for the self-timed presets: a latch the gain armed
    -- fires at the window's end ahead of every visibility gate below, so a bar
    -- parked at that moment (Only In Combat after combat drops) still cues.
    -- The window has no end event, so a pending latch keeps the tick awake;
    -- one found long past its end (the tick was parked) clears silently.
    local lossLatch = ns._tbbPresetLoss
    if next(lossLatch) then
        for pk, at in pairs(lossLatch) do
            if now >= at then
                lossLatch[pk] = nil
                if now - at < 1 then ns.TBBPresetSoundEdge(pk, false) end
            else
                tickLive = true
            end
        end
    end

    for i, cfg in ipairs(bars) do
        local bar = tbbFrames[i]
        if not bar or not bar._tbbReady then
            -- skip
        elseif ns._tbbPlaceholderMode then
            tickLive = true
            -- An engine bar (EllesmereUICdmTbbDecimals.lua): the preview shows the
            -- bar itself whole, its game-drawn twin off (a stack twin's too).
            if bar._tbbEngineMode then
                bar._tbbIdleHidden = nil
                bar._tbbIdleSet = nil
                ns.TBBTwin_Set(bar, false)
            elseif bar._tbbStackTwin then
                ns.TBBTwin_Set(bar, false)
            -- 12.2 ACCESS [CooldownViewer Buff Bar items]: a time twin
            -- (EllesmereUICdmTbbDecimals.lua, TIME FILL) stands aside too.
            elseif IS_122 and bar._tbbTimeTwin then
                ns.TBBTwin_Set(bar, false)
            end
            -- A Decimals timer twin stands aside for the preview's own text.
            ns.TBBEngineTimerOff(bar)
            if not bar:IsShown() then bar:Show() end
        elseif cfg.enabled == false then
            bar:Hide()
        elseif bar._tbbVisCond and TBBVisibilityHides(cfg) then
            HideTBBBarForCombat(bar)
        elseif cfg.onlyInCombat and not TBBInCombat() then
            -- "Only In Combat": out of combat the bar is gone regardless of aura/cooldown state, and regardless of Hide When Inactive.
            HideTBBBarForCombat(bar)
        elseif cfg.popularKey == "bloodlust" then
            -- Self-driven 40s lust bar; no Blizzard frame to mirror.
            if UpdateLustBar(bar, cfg) then tickLive = true end
        elseif cfg.popularKey == "timespiral" then
            -- Self-driven 10s Time Spiral "Free Move" bar; glow-armed, no frame.
            if _UpdateSelfTimedBar(bar, cfg, _ts.expiry, TIME_SPIRAL_DURATION) then tickLive = true end
        elseif cfg.popularKey and _potionDur[cfg.popularKey] then
            -- Self-cast potion preset: hardcoded window off the spell-cast edge; no aura tracking, no Blizzard frame to mirror.
            if _UpdateSelfTimedBar(bar, cfg, _potionExpiry[cfg.popularKey] or 0,
                _potionDur[cfg.popularKey]) then tickLive = true end
        elseif cfg.trackType == "cooldown" then
            -- Spell-cooldown tracking: self-driven, no Blizzard frame/aura.
            _UpdateCooldownBar(bar, cfg)
            -- Live while an engine handle drives the fill OR the bar is on screen: covers the
            -- secret-timing mirror drain and always-shown bars, both needing per-tick updates.
            if bar._cdDurObj or bar:IsShown() then tickLive = true end
        else
            local blzChild = assignment[cfg]
            if blzChild then ns.HookPandemicState(blzChild) end
            -- Engine mode (EllesmereUICdmTbbDecimals.lua): no Blizzard bar frame
            -- draws this aura, so the bar's game-drawn twin does, in and out of
            -- restriction. A Blizzard frame that now pairs takes the bar back.
            local engine = bar._tbbEngineMode and not blzChild
            -- A spell Blizzard's catalogue says is unlearned: no twin, no aura read,
            -- the inactive look below (hidden, or the empty bar with Hide When Inactive off).
            local unlearned = bar._tbbUnlearned and not blzChild
            -- No Blizzard frame and no twin yet: have the engine file look again
            -- (once per rebuild; Blizzard's frames can come after the last one).
            if not blzChild and not bar._tbbEngineMode and not unlearned
               and ns.TBBDecimals_RequestSync then
                ns.TBBDecimals_RequestSync(bar)
            end
            if bar._tbbEngineMode and not engine then
                bar._tbbIdleHidden = nil
                bar._tbbIdleSet = nil
                ns.TBBTwin_Set(bar, false)
            end

            -- Active state MUST come from the CooldownViewer item's IsActive() (real
            -- aura state: expirationTime > now, or infinite auras), NEVER IsShown(): a
            -- buff-bar item stays SHOWN while inactive unless the user enabled
            -- Blizzard's "Hide When Inactive" edit-mode option (off by default), which
            -- would leave our bar visible 100% of the time. Fall back to IsShown() only
            -- if IsActive is absent.
            local isActive = false
            if blzChild then
                if blzChild.IsActive then
                    isActive = blzChild:IsActive() and true or false
                elseif blzChild.IsShown then
                    isActive = blzChild:IsShown() or false
                end
            end

            -- Custom-ID engine bar: its twin's ids decide its group slot, read only in a
            -- pass where auras are not restricted. Restricted or unknown keeps the slot.
            if engine and bar._tbbCustom then
                if auraClear == nil then
                    local akr = EllesmereUI.AuraKit and EllesmereUI.AuraKit.AurasRestricted
                    auraClear = not (akr and akr())
                end
                if not auraClear then
                    bar._tbbSlotUp, bar._tbbSlotGen = nil, nil
                elseif bar._tbbSlotGen ~= _tbbWake._fbPGen then
                    bar._tbbSlotGen = _tbbWake._fbPGen
                    bar._tbbSlotUp = ns.TBBTwin_AuraUp(bar)
                end
            end

            -- Blizzard viewer bind-miss / not-tracked-at-all fallback: covers (1) the
            -- buff-bar viewer failing to bind a freshly applied aura (auraInstanceID
            -- never set, IsActive stuck false until another bar's activation forces a
            -- refresh) and (2) a spell absent from every CooldownViewer category
            -- (blzChild permanently nil, e.g. a hero-talent proc CDM never registers).
            -- Either way, when the player demonstrably carries the aura (known-spellID
            -- player-aura query, no scanning), drive the bar from the aura data --
            -- reads only, our own frames only, NEVER pokes the Blizzard frame.
            local fbAura
            if not isActive and not unlearned and not cfg.spellIDs
               and cfg.spellID and cfg.spellID > 0
               and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
                -- Each half re-queries only after its own aura edge (the wake frame
                -- counts player aura events in _fbPGen; target aura events and target
                -- changes in _fbTGen), not on every tick: a refresh or an expiry is
                -- such an event, so the kept aura data stays current.
                if bar._fbCfg ~= cfg or bar._fbSpell ~= cfg.spellID or bar._fbBase ~= cfg.baseSpellID then
                    bar._fbCfg, bar._fbSpell, bar._fbBase = cfg, cfg.spellID, cfg.baseSpellID
                    bar._fbPGen, bar._fbTGen = nil, nil
                end
                if engine then
                    -- The engine slot draws the player's own aura; only the
                    -- target half below still reads here.
                    bar._fbPAura, bar._fbPGen = false, nil
                elseif bar._fbPGen ~= _tbbWake._fbPGen then
                    bar._fbPGen = _tbbWake._fbPGen
                    local a = C_UnitAuras.GetPlayerAuraBySpellID(cfg.spellID)
                    if not a and cfg.baseSpellID and cfg.baseSpellID > 0 then
                        a = C_UnitAuras.GetPlayerAuraBySpellID(cfg.baseSpellID)
                    end
                    bar._fbPAura = a or false
                end
                fbAura = bar._fbPAura or nil
                -- Same net for a debuff the player put on the TARGET, which the queries
                -- above can never see. Blizzard's viewer stalls exactly there after a
                -- macro that clears and restores the target inside one frame: its
                -- OnPlayerTargetChanged compares GUIDs, sees the same one it stored, and
                -- never refreshes, so the item stays inactive until a real target switch.
                if not fbAura and hasTarget then
                    if bar._fbTGen ~= _tbbWake._fbTGen then
                        bar._fbTGen = _tbbWake._fbTGen
                        bar._fbTAura = _tbbWake.GetTargetAura(cfg) or false
                    end
                    fbAura = bar._fbTAura or nil
                end
                -- Fallback driving means the viewer has not bound this aura yet, and
                -- Blizzard's late-bind can land WITHOUT a fresh player aura event. Keep
                -- the memo dirty while any fallback is live so the next tick re-pairs
                -- the moment the frame appears (restoring stacks/pandemic from mirror).
                if fbAura then SetAssignDirty(true) end
            end
            if isActive or fbAura then tickLive = true end

            -- Read Blizzard's StatusBar (the data source for fill/timer)
            local blizzBar = blzChild and blzChild.Bar
            -- 12.2 ACCESS [CooldownViewer Buff Bar items]: the paired item refuses our
            -- calls while auras are secret (ns.CdmSkip): its fill color, label,
            -- timer text and icon are not read then (the color and label kept, the
            -- timer hidden, the icon from the aura data or the bar's spell).
            local blzLocked = IS_122 and blzChild and ns.CdmSkip(blzChild)
            -- 12.2 ACCESS [CooldownViewer Buff Bar items]: whether the bar's time
            -- twin draws this pass (EllesmereUICdmTbbDecimals.lua, TIME FILL). It
            -- reads an aura, so it stands aside while the paired item's time is a
            -- totem's (its own record, plain or hidden: Consecration is an aura
            -- entry whose time is its totem's), and the bar's own timer is back.
            local timeTwin, twinAside = false, false
            if IS_122 and bar._tbbTimeTwin and blzChild then
                local td = blzChild.totemData
                if issecretvalue(td) or td ~= nil then
                    twinAside = true
                    ns.TBBTwin_Set(bar, false)
                    ns.TBBEngineTimerOff(bar)
                else
                    timeTwin = true
                end
            end

            if isActive then
                local wasShown = bar:IsShown()
                if not wasShown then
                    bar:Show()
                    if M and not (bar._tbbEngineFS or bar._tbbEngineMode) then M.Arrive(bar, "element") end
                end
                local sb = bar._bar
                -- Name, icon, auto fill color and stacks: on edges only (TBBContentDue).
                local content = TBBContentDue(bar, blzChild, cfg, wasShown, now)
                -- WoW Forever: a buff whose bar Blizzard draws against a wrong duration
                -- and without stacks (EUI_CDM_ForeverLinkedAura.lua): its full duration.
                if content then
                    local linked = ns.CDM_LinkedAuraBarFull
                    bar._linkedFull = linked and linked(blzChild) or nil
                    local recast = ns.CDM_RecastBarFull
                    bar._fillFull = bar._linkedFull or (recast and recast(blzChild)) or nil
                end

                -- Stacks (gated)
                if _anyStacks and content then UpdateStacks(bar, blzChild, cfg) end

                if blizzBar then
                    -- Mirror Blizzard's bar onto ours. Secret values pass natively to widget
                    -- setters (NEVER compared in Lua). Smooth fill is baseline (see UpdateLustBar note).
                    local smooth = _tbbWake._smoothBuffs and wasShown and Enum
                        and Enum.StatusBarInterpolation
                        and Enum.StatusBarInterpolation.ExponentialEaseOut
                    -- True while the fill is a totem slot's own timer (TotemBarFill).
                    local totemRoute = false
                    if cfg.stackBasedBar and cfg.trackType ~= "cooldown"
                       and cfg.stackThresholdMaxEnabled then
                        -- Stack-based fill: current stacks over the user's Max Stacks instead
                        -- of the time mirror. An unreadable count (no cached aura data, no
                        -- readable instance id) fails open to a full bar, like every unreadable fill here.
                        -- A stack twin (EllesmereUICdmTbbDecimals.lua, where a count can hide)
                        -- draws the fill from the game's own count over ours, held empty.
                        if bar._tbbStackTwin then
                            sb:SetMinMaxValues(0, 1)
                            sb:SetValue(0)
                            ns.TBBTwin_Set(bar, true)
                        -- 12.2 UNTAGGED [AuraData.applications]: once tagged, drop the IS_122 test.
                        elseif bar._stackUnreadable or (IS_122 and issecretvalue(bar._stackCount)) then
                            sb:SetMinMaxValues(0, 1)
                            sb:SetValue(1)
                        else
                            sb:SetMinMaxValues(0, cfg.stackThresholdMax or 10)
                            if smooth then
                                sb:SetValue(bar._stackCount or 0, smooth)
                            else
                                sb:SetValue(bar._stackCount or 0)
                            end
                        end
                        if not bar._tbbStackTwin then ns.TBBStackTwin_Ask(bar) end
                    -- 12.2 ACCESS [CooldownViewer Buff Bar items]: a time twin draws
                    -- the fill, spark and timer from the game's own time over ours,
                    -- held empty (EllesmereUICdmTbbDecimals.lua, TIME FILL).
                    elseif timeTwin then
                        sb:SetMinMaxValues(0, 1)
                        sb:SetValue(0)
                        ns.TBBTwin_Set(bar, true)
                    -- 12.2 ACCESS [CooldownViewer Buff Bar items] + UNTAGGED [Blizzard
                    -- buff bar GetValue]: full while the mirror cannot be read or fed.
                    -- A totem's or a guardian's time is drawn from its slot's own
                    -- timer (TotemBarFill, top of the file).
                    elseif IS_122 and not (CanAccessObject(blizzBar) and not issecretvalue(blizzBar:GetValue())) then
                        totemRoute = TotemBarFill(bar, blzChild, cfg, sb, smooth, now)
                        if not totemRoute then
                            sb:SetMinMaxValues(0, 1)
                            sb:SetValue(1)
                            -- A frame that paired after the last sync: ask for its time twin.
                            ns.TBBStackTwin_Ask(bar)
                        end
                    elseif bar._fillFull then
                        -- Blizzard's time left over the full duration, not over the
                        -- refreshed aura's duration (its time left: a full bar).
                        sb:SetMinMaxValues(0, bar._fillFull)
                        if smooth then
                            sb:SetValue(blizzBar:GetValue(), smooth)
                        else
                            sb:SetValue(blizzBar:GetValue())
                        end
                    elseif smooth then
                        sb:SetMinMaxValues(blizzBar:GetMinMaxValues())
                        sb:SetValue(blizzBar:GetValue(), smooth)
                    else
                        sb:SetMinMaxValues(blizzBar:GetMinMaxValues())
                        sb:SetValue(blizzBar:GetValue())
                    end
                    -- A stack twin draws its own spark on its fill.
                    -- So does a time twin that draws this pass (timeTwin, above).
                    if cfg.showSpark and bar._spark then
                        bar._spark:SetShown(not (bar._tbbStackTwin or timeTwin))
                    end

                    -- Auto fill color from Blizzard's bar texture
                    -- 12.2 ACCESS [CooldownViewer Buff Bar items]: blzLocked (above).
                    if content and not blzLocked and (cfg.fillColorMode or "auto") == "auto" then
                        -- Cache texture refs: GetStatusBarTexture() allocates userdata per call.
                        local blizzFillTex = bar._cachedBlizzFillTex
                        if not blizzFillTex then
                            blizzFillTex = blizzBar:GetStatusBarTexture()
                            bar._cachedBlizzFillTex = blizzFillTex
                        end
                        if blizzFillTex then
                            local br, bg, bb, ba = blizzFillTex:GetVertexColor()
                            -- 12.2 ACCESS [CooldownViewer Buff Bar items]: a plain read is
                            -- kept for the bar's time twin, which paints its own fill.
                            if IS_122 and not (issecretvalue(br) or issecretvalue(bg)
                                or issecretvalue(bb) or issecretvalue(ba)) and br then
                                if bar._autoFillCfg ~= cfg or bar._autoFillR ~= br or bar._autoFillG ~= bg
                                   or bar._autoFillB ~= bb or bar._autoFillA ~= (ba or 1) then
                                    bar._autoFillCfg = cfg
                                    bar._autoFillR, bar._autoFillG, bar._autoFillB, bar._autoFillA = br, bg, bb, ba or 1
                                    if bar._tbbTimeTwin then ns.TBBTwin_Restyle(bar) end
                                end
                            end
                            if br then
                                if bar._gradientActive and bar._gradTex then
                                    -- Painted only when it changed; a secret color stays flat.
                                    EllesmereUI.Gradient.Paint(bar._gradTex, cfg.gradientDir or "HORIZONTAL", br, bg, bb, ba or 1,
                                        cfg.gradientR or 0.20, cfg.gradientG or 0.20, cfg.gradientB or 0.80, cfg.gradientA or 1)
                                else
                                    local ourFillTex = bar._cachedOurFillTex
                                    if not ourFillTex then
                                        ourFillTex = sb:GetStatusBarTexture()
                                        bar._cachedOurFillTex = ourFillTex
                                    end
                                    if ourFillTex then ourFillTex:SetVertexColor(br, bg, bb, ba or 1) end
                                end
                            end
                        end
                    end

                    -- Name resolution ladder:
                    --  1. Blizzard's rendered label FontString on the BOUND
                    --     frame -- the only channel carrying live variant
                    --     names (Diabolist probe 2026-08-16: on the active
                    --     ritual frame every id AND the aura-instance read are
                    --     secret even out of combat; only the label knows
                    --     which ritual is up). FIELD-PROVEN 2026-08: a hidden
                    --     pool frame's label can ALSO hold another slot's
                    --     readable text persistently after re-acquire (binding
                    --     right, label lying -- SotR as "Consecration", Bone
                    --     Shield as "Blood Draw"), so the label is trusted
                    --     only inside the config's name family: readable text
                    --     must be family-compatible, and secret text paints
                    --     only on slots whose linked forms provably render
                    --     distinct names. Secrets pass straight to SetText
                    --     (never compared or stored).
                    --  2. Live aura data, when readable and provably this bar's
                    --     family (exact config ids or the bound slot's
                    --     cooldownInfo override/spellID/linkedSpellIDs).
                    --  3. The configured spell's name (deterministic).
                    -- None of it runs for a bar with a custom name: the build painted
                    -- that, and nothing else writes the label.
                    if content and bar._nameText and bar._nameText:IsShown()
                       and not ns.TBBCustomName(cfg) then
                        local nameStr
                        -- auraInstanceID may itself be SECRET on the active frame
                        -- (probe-confirmed): type() reads the tag without touching
                        -- the value -- the taint-safe presence test for secrets.
                        -- SLOT CHECK (the Wardead class, 2+ bars in one group in
                        -- combat): cooldownID stays a plain readable number in
                        -- secret windows, so a pooled frame moved to another slot
                        -- since binding is caught before its label is read (the
                        -- sticky pass applies the identical test on its own
                        -- schedule); a mismatch skips the label and falls through.
                        -- 12.2 ACCESS [CooldownViewer Buff Bar items]: blzLocked (above).
                        if blzChild and not blzLocked and blzChild:IsShown() and blizzBar
                           and type(blzChild.auraInstanceID) ~= "nil"
                           and (_tbbStickyCdID[cfg] == nil
                                or blzChild.cooldownID == _tbbStickyCdID[cfg]) then
                            local blizzNameFS = GetBlizzBarFontStrings(blizzBar)
                            if blizzNameFS then
                                local ok, txt = pcall(blizzNameFS.GetText, blizzNameFS)
                                if ok and txt ~= nil then
                                    if issecretvalue and issecretvalue(txt) then
                                        if TbbSlotVariantLabeled(bar, blzChild.cooldownID) then
                                            nameStr = txt
                                        end
                                    elseif txt ~= "" then
                                        -- Family gate memoized on (cfg, cfg.name,
                                        -- text): the verdict only moves when the
                                        -- rendered string or the config does.
                                        if bar._labelGateCfg ~= cfg
                                           or bar._labelGateNm ~= cfg.name
                                           or bar._labelGateTxt ~= txt then
                                            bar._labelGateCfg = cfg
                                            bar._labelGateNm  = cfg.name
                                            bar._labelGateTxt = txt
                                            bar._labelGateOk  = TbbCfgFamilyMatch(
                                                cfg, TbbNameFamily(txt), true)
                                        end
                                        if bar._labelGateOk then nameStr = txt end
                                    end
                                end
                            end
                        end
                        if not nameStr and blzChild and blzChild.auraInstanceID and blzChild.auraDataUnit
                           and not (issecretvalue and issecretvalue(blzChild.auraInstanceID)) then
                            local ok, ad = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID,
                                blzChild.auraDataUnit, blzChild.auraInstanceID)
                            if ok and ad and ad.name and not (issecretvalue and issecretvalue(ad.name)) then
                                local sid = ad.spellId
                                if sid ~= nil and not (issecretvalue and issecretvalue(sid)) then
                                    local mine = CfgWantsSID(cfg, sid)
                                    if not mine and blzChild.cooldownID
                                       and not (issecretvalue and issecretvalue(blzChild.cooldownID))
                                       and C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo then
                                        local ok2, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, blzChild.cooldownID)
                                        if ok2 and info then
                                            local ok3, m = pcall(MatchesSID, info, sid)
                                            mine = ok3 and m
                                        end
                                    end
                                    if mine then nameStr = ad.name end
                                end
                            end
                        end
                        if not nameStr and cfg.spellID and cfg.spellID > 0 then
                            local spInfo = C_Spell.GetSpellInfo(cfg.spellID)
                            if spInfo then
                                nameStr = spInfo.name
                            elseif C_Spell.RequestLoadSpellData then
                                C_Spell.RequestLoadSpellData(cfg.spellID)
                            end
                        end
                        if not nameStr and cfg.baseSpellID and cfg.baseSpellID > 0 then
                            local spInfo = C_Spell.GetSpellInfo(cfg.baseSpellID)
                            if spInfo then nameStr = spInfo.name end
                        end
                        if nameStr then
                            bar._nameText:SetText(nameStr)
                            bar._nameSet = true
                        end
                    end
                    -- Timer: a Decimals timer twin first (the engine formats the secret
                    -- remaining time and draws it over the bar itself). Fallback: passthrough
                    -- from Blizzard's FontString every frame (it changes constantly).
                    -- (A time twin standing aside for a totem leaves the timer to the
                    -- branches below: twinAside, above.)
                    if not twinAside and MirrorEngineTimer(bar, cfg) then
                        bar._timerText:Show()
                    -- A totem's time (totemRoute, the fill above): what is left on the
                    -- slot's timer, which the text takes hidden or not. A timer object
                    -- the game hides whole is never asked.
                    elseif totemRoute then
                        local dur = bar._totemDur
                        if cfg.showTimer and bar._timerText and not issecretvalue(dur) then
                            bar._timerText:SetFormattedText(cfg.timerDecimals and "%.1f" or "%.0f",
                                dur:GetRemainingDuration())
                            bar._timerText:Show()
                        elseif bar._timerText then
                            bar._timerText:Hide()
                        end
                    -- 12.2 ACCESS [CooldownViewer Buff Bar items]: Blizzard's timer
                    -- text cannot be read (blzLocked, above): no stale number.
                    elseif blzLocked then
                        if bar._timerText then bar._timerText:Hide() end
                    -- WoW Forever linked aura with Decimals: tenths below the
                    -- threshold (LinkedTenths), Blizzard's text otherwise.
                    elseif bar._linkedFull and cfg.timerDecimals and cfg.showTimer
                       and bar._timerText and LinkedTenths(bar, blzChild, cfg, now) then
                        bar._timerText:Show()
                    else
                        local _, blizzTimerFS = GetBlizzBarFontStrings(blizzBar)
                        if cfg.showTimer and bar._timerText and blizzTimerFS then
                            bar._timerText:SetText(blizzTimerFS:GetText())
                            bar._timerText:Show()
                        elseif bar._timerText then
                            bar._timerText:Hide()
                        end
                    end

                    -- Icon source priority: 1) Blizzard's icon texture on the bound
                    -- frame (SetBarContent already resolved the override/variant form,
                    -- so mirroring the file can never disagree with Blizzard's own CDM;
                    -- mirrored on the content edges like the fill color, passes through
                    -- even when secret since SetTexture accepts secrets); 2) live aura data
                    -- (frames without an icon region), so dynamic buffs (Roll the
                    -- Bones) show the rolled buff; 3) effective config spell
                    -- (override-resolved saved id). Every non-config write clears
                    -- _lastIconSID so the config fallback can't skip its SetTexture
                    -- against a stale cache and strand another source's icon.
                    if content and bar._icon and bar._icon:IsShown() then
                        local gotIcon = false
                        if bar._cachedBlizzIconOwner ~= blzChild then
                            local iconRegion = blzChild.Icon
                            bar._cachedBlizzIconTex = (iconRegion and iconRegion.Icon) or false
                            bar._cachedBlizzIconOwner = blzChild
                        end
                        local blzIconTex = bar._cachedBlizzIconTex
                        -- 12.2 ACCESS [CooldownViewer Buff Bar items]: blzLocked (above).
                        if blzIconTex and not blzLocked then
                            local file = blzIconTex:GetTexture()
                            if file then
                                ns.SetTBBIconTexture(bar._icon, file)
                                bar._lastIconSID = nil
                                gotIcon = true
                            end
                        end
                        if not gotIcon and blzChild.auraInstanceID and blzChild.auraDataUnit then
                            local ok, ad = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID,
                                blzChild.auraDataUnit, blzChild.auraInstanceID)
                            -- Instance ids recycle onto other buffs; only trust a match.
                            if ok and ad and ad.icon and CfgWantsSID(cfg, ad.spellId) then
                                ns.SetTBBIconTexture(bar._icon, ad.icon)
                                bar._lastIconSID = nil
                                gotIcon = true
                            end
                        end
                        if not gotIcon then
                            local iconSID = EffectiveIconSpellID(cfg)
                            if iconSID and iconSID ~= bar._lastIconSID then
                                local spInfo = C_Spell.GetSpellInfo(iconSID)
                                if spInfo and spInfo.iconID then
                                    ns.SetTBBIconTexture(bar._icon, spInfo.iconID)
                                    bar._lastIconSID = iconSID
                                end
                            end
                        end
                    end

                    -- Pandemic glow: the ShowPandemicStateFrame hook sets _pandemicState.
                    -- Requires the user to enable pandemic alerts in Blizzard CDM settings.
                    -- _anyPandemic is never set on WoW Forever (ns.CDM_NO_PANDEMIC).
                    if _anyPandemic and cfg.pandemicGlow then
                        local inPandemic = blzChild and _pandemicState[blzChild]
                        -- Fallback for auras Blizzard never pandemic-flags (currently only
                        -- Lifebloom). bar._isLifebloom is cached after the first resolve, so a
                        -- bar known not to be Lifebloom costs one table read and skips.
                        if not inPandemic and blzChild and bar._isLifebloom ~= false then
                            inPandemic = LifebloomPandemic(bar, blzChild)
                        end
                        -- TBBs always show OUR glow (Blizzard Default included): the native
                        -- PandemicIcon lives on the hidden blzChild frame, not our visible TBB bar.
                        if inPandemic then
                            if not bar._pandemicGlowActive then UpdatePandemic(bar, cfg) end
                            if bar._pandemicGlowTarget then bar._pandemicGlowTarget:SetAlpha(1) end
                        elseif bar._pandemicGlowActive then
                            ClearPandemic(bar)
                        end
                    elseif bar._pandemicGlowActive then
                        ClearPandemic(bar)
                    end
                else
                    -- Active aura but no Blizzard bar data: show full bar
                    sb:SetMinMaxValues(0, 1)
                    sb:SetValue(1)
                    if bar._timerText then bar._timerText:Hide() end
                    if bar._spark then bar._spark:Hide() end
                    if bar._pandemicGlowActive then ClearPandemic(bar) end
                end

                -- Threshold feed (gated)
                if _anyThreshold and cfg.stackThresholdEnabled then
                    FeedTBBThresholdOverlay(bar)
                end

                -- Deferred tick marks
                if bar._ticksDirty and sb then
                    local bw = sb:GetWidth()
                    if bw and bw > 0 then
                        ApplyTBBTickMarks(sb, cfg, bar._threshTicks,
                            cfg.verticalOrientation, bar._tickOverlay)
                        bar._ticksDirty = nil
                    end
                end
            elseif fbAura then
                -- Bind-miss fallback: self-drive fill/timer from the live aura until
                -- Blizzard's frame catches up; isActive then resumes the normal mirror path seamlessly.
                -- An engine bar shows a target debuff this way (plain reads, out of
                -- restriction): its twin (the player's own aura) stands aside meanwhile.
                if engine then
                    bar._tbbIdleHidden = nil
                    bar._tbbIdleSet = nil
                    ns.TBBTwin_Set(bar, false)
                end
                bar._cChild = nil
                local wasShown = bar:IsShown()
                if not wasShown then
                    bar:Show()
                    if M and not (bar._tbbEngineFS or bar._tbbEngineMode) then M.Arrive(bar, "element") end
                end
                local sb = bar._bar
                local dur = fbAura.duration
                local exp = fbAura.expirationTime
                local isSec = issecretvalue
                local clean = dur and exp and not (isSec and (isSec(dur) or isSec(exp)))
                -- Stack-based fill works in fallback mode too: fill and stacks text come from
                -- the live aura's applications (plain or secret; SetValue/SetText accept both) while the timer keeps tracking remaining time.
                local fbStackFill = cfg.stackBasedBar
                    and cfg.trackType ~= "cooldown"
                    and cfg.stackThresholdMaxEnabled
                if sb and fbStackFill then
                    local apps = fbAura.applications
                    -- The aura is up, so a readable count floors at 1 even when applications reads 0/nil (non-stacking aura).
                    if not apps or (not (isSec and isSec(apps)) and apps < 1) then
                        apps = 1
                    end
                    local smooth = _tbbWake._smoothBuffs and wasShown and Enum
                        and Enum.StatusBarInterpolation
                        and Enum.StatusBarInterpolation.ExponentialEaseOut
                    if bar._tbbStackTwin then
                        -- A stack twin draws the fill and the count (as in the mirror branch).
                        sb:SetMinMaxValues(0, 1)
                        sb:SetValue(0)
                        ns.TBBTwin_Set(bar, true)
                    -- 12.2 UNTAGGED [AuraData.applications]: once tagged, drop this branch.
                    elseif IS_122 and isSec and isSec(apps) then
                        sb:SetMinMaxValues(0, 1)
                        sb:SetValue(1)
                    else
                        sb:SetMinMaxValues(0, cfg.stackThresholdMax or 10)
                        if smooth then
                            sb:SetValue(apps, smooth)
                        else
                            sb:SetValue(apps)
                        end
                    end
                    bar._stackCount = apps
                    if bar._stacksText and not bar._stacksHidden and not bar._tbbStackTwin then
                        bar._stacksText:SetText(apps)
                        bar._stacksText:Show()
                    elseif bar._stacksText then
                        bar._stacksText:Hide()
                    end
                    -- Timer text: same handling as the duration fill below.
                    if clean and dur > 0 then
                        if cfg.showTimer and bar._timerText then
                            local remaining = exp - GetTime()
                            if remaining < 0 then remaining = 0 end
                            -- A readable time: the bar's own text (a Decimals twin
                            -- reads the player's auras, and this one may be the target's).
                            ns.TBBEngineTimerOff(bar)
                            bar._timerText:SetText(FormatTime(remaining))
                            bar._timerText:Show()
                        elseif bar._timerText then
                            bar._timerText:Hide()
                        end
                    elseif bar._timerText then
                        bar._timerText:SetShown(MirrorEngineTimer(bar, cfg))
                    end
                    if cfg.showSpark and bar._spark then bar._spark:SetShown(not bar._tbbStackTwin) end
                elseif sb then
                    -- 12.2 ACCESS [CooldownViewer Buff Bar items]: a time twin stands
                    -- aside for a plain read and draws a time that cannot be read.
                    local twinDraws = IS_122 and bar._tbbTimeTwin and not (clean and dur > 0)
                    if IS_122 and bar._tbbTimeTwin then ns.TBBTwin_Set(bar, twinDraws) end
                    if clean and dur > 0 then
                        local remaining = exp - GetTime()
                        if remaining < 0 then remaining = 0 end
                        sb:SetMinMaxValues(0, dur)
                        local smooth = _tbbWake._smoothBuffs and wasShown and Enum
                            and Enum.StatusBarInterpolation
                            and Enum.StatusBarInterpolation.ExponentialEaseOut
                        if smooth then
                            sb:SetValue(remaining, smooth)
                        else
                            sb:SetValue(remaining)
                        end
                        if cfg.showTimer and bar._timerText then
                            -- A readable time: the bar's own text (as above).
                            ns.TBBEngineTimerOff(bar)
                            bar._timerText:SetText(FormatTime(remaining))
                            bar._timerText:Show()
                        elseif bar._timerText then
                            bar._timerText:Hide()
                        end
                    else
                        -- Duration unreadable (secret) or infinite aura: show a full bar with no countdown.
                        sb:SetMinMaxValues(0, 1)
                        sb:SetValue(twinDraws and 0 or 1)
                        if bar._timerText then
                            -- A Decimals twin can draw the secret remaining time we
                            -- cannot; otherwise no readable time -> no text.
                            bar._timerText:SetShown(MirrorEngineTimer(bar, cfg))
                        end
                    end
                    if cfg.showSpark and bar._spark then
                        if twinDraws then bar._spark:Hide() else bar._spark:Show() end
                    end
                end
                -- Icon/name from the aura data itself: fires when the frame mirror is
                -- unavailable, and for override/variant spells the build-time saved-form
                -- icon can be the wrong form, so the live aura is the truth. Icon passes
                -- through even when secret (SetTexture accepts secrets); name applies
                -- only on a clean read (font strings need a plain string) and never
                -- over a bar's custom name.
                if bar._icon and bar._icon:IsShown() and fbAura.icon then
                    ns.SetTBBIconTexture(bar._icon, fbAura.icon)
                    bar._lastIconSID = nil
                end
                local fbName = fbAura.name
                if bar._nameText and bar._nameText:IsShown() and fbName
                   and not (isSec and isSec(fbName)) and not ns.TBBCustomName(cfg) then
                    bar._nameText:SetText(fbName)
                    bar._nameSet = true
                end
                -- Extras stay quiet in fallback mode: no Blizzard child to read stacks/pandemic from. Skipped when the stack fill drove them.
                if not (sb and fbStackFill) then
                    if bar._stacksText then bar._stacksText:Hide() end
                    bar._stackCount = 0
                end
                if bar._pandemicGlowActive then ClearPandemic(bar) end
            elseif engine then
                -- Engine mode (EllesmereUICdmTbbDecimals.lua): Lua cannot know whether
                -- the aura is up, so the bar stays shown in its IDLE look (an empty
                -- bar, or nothing at all under Hide When Inactive: the opacity pass
                -- below) and its game-drawn twin shows the active look over it while
                -- the aura is up. It keeps its group slot, unless it is a custom-ID bar below.
                bar._cChild = nil
                if _anyPandemic and bar._pandemicGlowActive then ClearPandemic(bar) end
                -- A custom-ID bar whose aura is known to be down gives up its slot.
                if bar._tbbCustom and bar._tbbSlotUp == false and cfg.hideWhenInactive ~= false then
                    if bar:IsShown() then bar:Hide() end
                elseif not bar:IsShown() then
                    bar:Show()
                end
                bar._tbbIdleHidden = cfg.hideWhenInactive ~= false
                if not bar._tbbIdleSet then
                    bar._tbbIdleSet = true
                    local sbI = bar._bar
                    if sbI then sbI:SetMinMaxValues(0, 1); sbI:SetValue(0) end
                    if bar._timerText then bar._timerText:Hide() end
                    if bar._spark then bar._spark:Hide() end
                    if bar._stacksText then bar._stacksText:Hide() end
                    bar._stackCount = 0
                end
                -- Icon: the configured spell (the twin shows the same art).
                if bar._icon and bar._icon:IsShown() then
                    local iconSID = EffectiveIconSpellID(cfg)
                    if iconSID and iconSID ~= bar._lastIconSID then
                        local spInfo = C_Spell.GetSpellInfo(iconSID)
                        if spInfo and spInfo.iconID then
                            ns.SetTBBIconTexture(bar._icon, spInfo.iconID)
                            bar._lastIconSID = iconSID
                        end
                    end
                end
                -- Deferred tick marks, as on a mirrored bar.
                local sbE = bar._bar
                if bar._ticksDirty and sbE then
                    local bw = sbE:GetWidth()
                    if bw and bw > 0 then
                        ApplyTBBTickMarks(sbE, cfg, bar._threshTicks,
                            cfg.verticalOrientation, bar._tickOverlay)
                        bar._ticksDirty = nil
                    end
                end
                ns.TBBTwin_Set(bar, true)
            else
                -- Inactive: clear transient state
                bar._cChild = nil
                bar._cachedBlizzFillTex = nil
                bar._cachedOurFillTex = nil
                bar._cachedBlizzIconTex = nil
                bar._cachedBlizzIconOwner = nil
                bar._lastIconSID = nil
                if _anyPandemic and bar._pandemicGlowActive then ClearPandemic(bar) end
                if bar._stacksText then bar._stacksText:Hide() end
                bar._stackCount = 0
                ns.TBBEngineTimerOff(bar)
                if cfg.hideWhenInactive == false then
                    -- "Hide When Inactive" off: keep the bar on screen as an empty idle bar (name visible, no fill/timer/spark).
                    if not bar:IsShown() then
                        bar:Show()
                        if M and not (bar._tbbEngineFS or bar._tbbEngineMode) then M.Arrive(bar, "element") end
                    end
                    local sb = bar._bar
                    if sb then sb:SetMinMaxValues(0, 1); sb:SetValue(0) end
                    if bar._timerText then bar._timerText:Hide() end
                    if bar._spark then bar._spark:Hide() end
                elseif bar:IsShown() then
                    -- Clear the name latch on the hide EDGE only: clearing it every hidden
                    -- tick would make the deferred name fill call C_Spell.GetSpellInfo every tick for every hidden bar.
                    bar._nameSet = nil
                    bar:Hide()
                end
            end
        end
    end

    -- Re-pack visible grouped Tracking Bars after the active/inactive pass so hidden buffs do not reserve a slot in the group.
    if _tbbReflowDirty then ReflowVisibleGroupedTBBars(tbb, bars) end

    -- Deferred name fill: retry each tick when BuildTrackedBuffBars could not resolve the spell name (spell data not loaded yet).
    for i, cfg in ipairs(bars) do
        local bar = tbbFrames[i]
        if bar and bar._nameText and not bar._nameSet then
            local customName = ns.TBBCustomName(cfg)
            if customName then
                bar._nameText:SetText(customName)
                bar._nameSet = true
            elseif cfg.spellID and cfg.spellID > 0 then
                local si = C_Spell.GetSpellInfo(cfg.spellID)
                if si and si.name then
                    bar._nameText:SetText(si.name)
                    bar._nameSet = true
                end
            end
        end
    end

    -- Normal-fill spark maintenance (hash-fill sparks are anchored by their own renderer).
    -- Both paths use AnchorTBBSparkState's scalar signature, so unchanged anchors do no native layout work and allocate nothing.
    for _, bar in ipairs(tbbFrames) do
        -- bar:IsShown() gate: a child spark's own shown flag stays latched true after its
        -- parent bar Hides, so without this the loop would keep anchoring sparks of hidden bars every tick forever.
        if bar and bar:IsShown() and bar._spark and bar._spark:IsShown() and bar._bar then
            if not bar._chargeHashFillActive then
                local anchor = (bar._gradientActive and bar._gradClip)
                    or bar._cachedOurFillTex
                if not anchor then
                    anchor = bar._bar:GetStatusBarTexture()
                    bar._cachedOurFillTex = anchor
                end
                if anchor then
                    AnchorTBBSparkState(bar, anchor, bar._lastVertical,
                        bar._lastReverse, false)
                end
            end
        end
    end

    -- Smooth opacity lerp
    local dt = tbbTickFrame and tbbTickFrame._lastDt or 0.016
    local lerpSpeed = dt * 8
    local lerping = false
    for _, f in ipairs(tbbFrames) do
        if f and f._opacityTarget then
            local tgt = f._opacityTarget
            if f._tbbEngineMode then
                -- A game-drawn bar (EllesmereUICdmTbbDecimals.lua): its twin carries
                -- the bar's opacity; the bar itself shows only its idle look, none
                -- under Hide When Inactive. Set straight (the twin does not lerp).
                local want = f._tbbIdleHidden and 0 or tgt
                if abs(f:GetAlpha() - want) > 0.005 then f:SetAlpha(want) end
            else
                local cur = f:GetAlpha()
                if abs(cur - tgt) > 0.005 then
                    f:SetAlpha(cur + (tgt - cur) * min(1, lerpSpeed))
                    if M then lerping = true end
                elseif cur ~= tgt then
                    f:SetAlpha(tgt)
                end
            end
        end
    end

    -- Idle sleeper: after ~0.5s of ticks with nothing live, park the OnUpdate entirely and
    -- let the wake listeners re-arm it. The settle window lets smooth fills and the opacity
    -- lerp converge (both ease within ~0.35s) before updates stop, and stays short so wake bursts remain cheap.
    -- Relaxed Animations on: a lerp still on its way (its writes a fade-in took)
    -- keeps the tick awake until it lands.
    if tickLive or lerping then
        _tbbWake._idleTicks = 0
    elseif tbbTickFrame and tbbTickFrame:IsShown() then
        local n = _tbbWake._idleTicks + 1
        _tbbWake._idleTicks = n
        if n >= 30 then _tbbWake.Sleep() end
    end
end

I.TBBUsesVisCondition = TBBUsesVisCondition
I.broken = false
