if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Lifecycle.lua
--
--  The main event frame, OnInitialize, OnEnable, the event handler, the
--  item-use detection and the event registration.
--  Reads the earlier AuraBuff Reminders files through ns._abrInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._abrInternals
-- EllesmereUIAuraBuffReminders.lua or an earlier AuraBuff Reminders file
-- failed to load.
if not I or I.broken then return end
I.broken = true

local floor = math.floor

local CacheInstanceInfo, EABR = I.CacheInstanceInfo, I.EABR
local EnsureGlowModeMigrated, GetPlayerClass = I.EnsureGlowModeMigrated, I.GetPlayerClass
local GetSpecID, InCombat = I.GetSpecID, I.InCombat
local InRealInstancedContent, Known = I.InRealInstancedContent, I.Known
local MarkDungeonPullStarted, Tex = I.MarkDungeonPullStarted, I.Tex
local _ownOnRaidIDs, _preCombatOwnOnRaidCache = I._ownOnRaidIDs, I._preCombatOwnOnRaidCache
local _unitInRange, GetWeaponCategory = I._unitInRange, I.GetWeaponCategory
local SnapshotOwnOnRaidBuffs = I.SnapshotOwnOnRaidBuffs
local SnapshotPlayerAuras, _bagCounts, AURAS = I.SnapshotPlayerAuras, I._bagCounts, I.AURAS
local FLASK_ITEMS, FOOD_ITEMS = I.FLASK_ITEMS, I.FOOD_ITEMS
local InvalidateItemCountCache, PALADIN_RITES = I.InvalidateItemCountCache, I.PALADIN_RITES
local RAID_BUFFS, RebuildBagCounts = I.RAID_BUFFS, I.RebuildBagCounts
local ROGUE_POISONS, SHAMAN_IMBUES = I.ROGUE_POISONS, I.SHAMAN_IMBUES
local SHAMAN_SHIELDS, WARLOCK_PETS = I.SHAMAN_SHIELDS, I.WARLOCK_PETS
local WEAPON_ENCHANT_CHOICES = I.WEAPON_ENCHANT_CHOICES
local WEAPON_ENCHANT_ITEMS, _dismissedUntilLoad = I.WEAPON_ENCHANT_ITEMS, I._dismissedUntilLoad
local defaults, GLOW_VIEW, combatIconPool = I.defaults, I.GLOW_VIEW, I.combatIconPool
local receiverIconPool = I.receiverIconPool
local GetStrata, HideCombatIcons = I.GetStrata, I.HideCombatIcons
local HideCursorIcons, ICON_SIZE, iconPool = I.HideCursorIcons, I.ICON_SIZE, I.iconPool
local HideAllIcons, RequestRefresh = I.HideAllIcons, I.RequestRefresh
local ApplyUnlockPos, RegisterUnlockElements = I.ApplyUnlockPos, I.RegisterUnlockElements
local BeaconInit, BeaconRefresh, TrackItemUse = I.BeaconInit, I.BeaconRefresh, I.TrackItemUse
local BeaconCombatEdge, CursorAttachActive = I.BeaconCombatEdge, I.CursorAttachActive
local SetDB, SetIconAnchor, SetCombatAnchor = I.SetDB, I.SetIconAnchor, I.SetCombatAnchor
local SetCursorAnchor, SetPanelOpen = I.SetCursorAnchor, I.SetPanelOpen
local SetInCombat, SetHuntersMarkNeeded = I.SetInCombat, I.SetHuntersMarkNeeded

local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end
local iconAnchor
I.iconAnchorSetters[#I.iconAnchorSetters + 1] = function(v) iconAnchor = v end
local combatAnchor
I.combatAnchorSetters[#I.combatAnchorSetters + 1] = function(v) combatAnchor = v end
local cursorAnchor
I.cursorAnchorSetters[#I.cursorAnchorSetters + 1] = function(v) cursorAnchor = v end

local _encounterSnapshotTime = nil
local _needGroupAura = false
local _isEvokerOwnOnRaid = false
local _groupAuraBroadActive = false
local _groupAuraDirty = false
local pendingOOCRefresh = false
local pendingStrata = false

-------------------------------------------------------------------------------
--  MAIN EVENT FRAME (forward-declared so OnEnable can reference it)
-------------------------------------------------------------------------------
local mainFrame = CreateFrame("Frame")

-- Toggles broad vs player-only UNIT_AURA registration; file-scope so OnEnable and the event handler can both use it.
local function _setBroad(on)
    if on and not _groupAuraBroadActive then
        mainFrame:RegisterEvent("UNIT_AURA")
        _groupAuraBroadActive = true
    elseif not on and _groupAuraBroadActive then
        mainFrame:UnregisterEvent("UNIT_AURA")
        mainFrame:RegisterUnitEvent("UNIT_AURA", "player")
        _groupAuraBroadActive = false
    end
end

-- Whether group-wide UNIT_AURA stays registered through combat: the Evoker
-- own-cast cache, the targeted own-aura tracker and the provider view
-- ("others missing") read group aura changes mid-fight. One predicate for the
-- pull edge and the registration pass so the two cannot drift.
function EABR.KeepGroupAuraInCombat()
    if _isEvokerOwnOnRaid or EABR._trackOwnOtherAuraID ~= nil then return true end
    local rbSW = db and db.profile.raidBuffs and db.profile.raidBuffs.showWhen
    if not (EABR._needsProviderCoverage and rbSW) then return false end
    return rbSW.othersMissing ~= false
end

-- Also run by Compare Profiles on its copy of a profile not in use.
function ns.MigrateProfile(p)
    ---------------------------------------------------------------------------
    --  Legacy visibility-model migration. Keyed off LEGACY field presence
    --  (the DB layer has already merged the new defaults, so nil checks on
    --  the new keys cannot detect an old profile); fresh installs carry no
    --  legacy keys and every block no-ops.
    ---------------------------------------------------------------------------
    local co = p and p.consumables
    -- Old single Augment Rune dropdown -> the dormant per-item "Show In"
    -- tier set (kept for the future per-item conditions cog).
    if co and co.runeDisplayMode ~= nil then
        co.showIn = co.showIn or {}
        co.showIn.augment_rune = co.runeDisplayMode
        co.runeDisplayMode = nil
    end
    -- Old tiered "Show In" strings -> per-difficulty override sets. Absent
    -- category = on, so only unchecked difficulties store false ("all" =
    -- cleared entirely).
    if co and co.showIn then
        local function tierToSet(tier)
            if tier == "heroic_mythic" then
                return { d_normal=false, r_normal=false, r_lfr=false }
            elseif tier == "mythic" then
                return { d_normal=false, d_heroic=false, r_lfr=false, r_normal=false, r_heroic=false }
            end
            return nil  -- "all" or unknown => every difficulty on
        end
        for k, v in pairs(co.showIn) do
            if type(v) == "string" then
                co.showIn[k] = tierToSet(v)
            end
        end
    end
    -- Per-spell/open-world/others-missing model -> per-section "Where to
    -- Show" + "Show When". Open-world masters map to the open_world bucket;
    -- everything else is retired.
    local rb = p and p.raidBuffs
    if rb and (rb.showOthersMissing ~= nil or rb.showNonInstanced ~= nil) then
        rb.showWhen = { othersMissing = (rb.showOthersMissing ~= false), iAmMissing = false }
        rb.whereToShow = { open_world = (rb.showNonInstanced == true) }
        rb.showOthersMissing, rb.showNonInstanced = nil, nil
    end
    local au = p and p.auras
    if au and au.showNonInstanced ~= nil then
        au.whereToShow = { open_world = (au.showNonInstanced ~= false) }
        au.showNonInstanced = nil
    end
    if co and co.showSpecialsNonInstanced ~= nil then
        co.specialsWhereToShow = { open_world = (co.showSpecialsNonInstanced ~= false) }
        co.showSpecialsNonInstanced = nil
    end
    -- Old party/raid consumable thresholds -> the global timing pair.
    local disp = p and p.display
    if disp then
        if disp.showUnderDurationDungeon ~= nil or disp.showUnderDurationRaid ~= nil then
            -- The defaults stand in the new keys by now: an old key left over is this profile's own
            -- pick, unless the new one was moved since (this runs at login, never at a profile switch).
            local raid, dungeon = disp.showUnderDurationRaid, disp.showUnderDurationDungeon
            if raid ~= nil and (disp.showUnder or 5) == 5 then disp.showUnder = raid end
            if dungeon ~= nil and (disp.showUnderMPlus or 40) == 40 then disp.showUnderMPlus = dungeon end
            disp.showUnderDurationDungeon = nil
            disp.showUnderDurationRaid = nil
        end
        if disp.showUnder == nil then disp.showUnder = 5 end
        if disp.showUnderMPlus == nil then disp.showUnderMPlus = 40 end
    end
    -- Retired per-section scale keys (display scale is the one knob).
    if rb then rb.scale = nil end
    if au then au.scale = nil end
    if co then co.scale = nil end
end

-------------------------------------------------------------------------------
--  Lifecycle: OnInitialize (fires at ADDON_LOADED time). Creates the DB early so EABR is in _dbRegistry before PreSeedSpecProfile.
-------------------------------------------------------------------------------
function EABR:OnInitialize()
    SetDB(EllesmereUI.Lite.NewDB("EllesmereUIAuraBuffRemindersDB", defaults, true))
    ns.MigrateProfile(db.profile)

    -- Migrates the login-active profile eagerly; profiles activated later are covered by the read-path call in ResolveGlowTint.
    EnsureGlowModeMigrated(db.profile.display)
end

-------------------------------------------------------------------------------
--  Lifecycle: OnEnable (fires at PLAYER_LOGIN time, after PreSeedSpecProfile). All UI creation and event wiring that depends on db being ready.
-------------------------------------------------------------------------------
function EABR:OnEnable()
    -- Expose globals for options
    _G._EABR_AceDB = db

    -- Talent reminder migration handled by EllesmereUIABR_TalentReminders.lua

    _G._EABR_RequestRefresh = RequestRefresh
    _G._EABR_OnTaxi = I.OnTaxi
    _G._EABR_ApplyIconBorder = EABR.ApplyIconBorder
    _G._EABR_FitRowNames = EABR.FitRowNames
    _G._EABR_ApplyAllIconBorders = EABR.ApplyAllIconBorders
    _G._EABR_HideAllIcons = HideAllIcons
    _G._EABR_GLOW_VIEW = GLOW_VIEW
    _G._EABR_EnsureGlowModeMigrated = EnsureGlowModeMigrated
    _G._EABR_RegisterUnlock = RegisterUnlockElements
    _G._EABR_ApplyUnlockPos = ApplyUnlockPos
    _G._EABR_RAID_BUFFS = RAID_BUFFS
    _G._EABR_AURAS = AURAS
    _G._EABR_ROGUE_POISONS = ROGUE_POISONS
    _G._EABR_PALADIN_RITES = PALADIN_RITES
    _G._EABR_SHAMAN_IMBUES = SHAMAN_IMBUES
    _G._EABR_SHAMAN_SHIELDS = SHAMAN_SHIELDS
    _G._EABR_SPECIALS = EABR.SPECIALS
    _G._EABR_SpecialsWhere = EABR.SpecialsWhere
    _G._EABR_SpecialsSound = EABR.SpecialsSound
    _G._EABR_WARLOCK_PETS = WARLOCK_PETS
    _G._EABR_WEAPON_ENCHANT_ITEMS = WEAPON_ENCHANT_ITEMS
    _G._EABR_Tex = Tex
    _G._EABR_Known = Known
    _G._EABR_ICON_SIZE = ICON_SIZE
    _G._EABR_FLASK_ITEMS = FLASK_ITEMS
    _G._EABR_FOOD_ITEMS = FOOD_ITEMS
    _G._EABR_WEAPON_ENCHANT_CHOICES = WEAPON_ENCHANT_CHOICES
    _G._EABR_FV_WEAPON_BUFFS = EABR.FV_WEAPON_BUFFS
    _G._EABR_FvClassBuffs = EABR.FvClassBuffs
    _G._EABR_FvClassBuffOn = EABR.FvClassBuffs and EABR.FvClassBuffOn
    -- _EABR_TALENT_REMINDER_ZONES set by EllesmereUIABR_TalentReminders.lua

    local STRATA_VALUES = EllesmereUI.FRAME_STRATA_LABELS
    local STRATA_ORDER = EllesmereUI.FRAME_STRATA_ORDER_FULL
    _G._EABR_STRATA_VALUES = STRATA_VALUES
    _G._EABR_STRATA_ORDER = STRATA_ORDER

    SetIconAnchor(CreateFrame("Frame", "EABR_Anchor", UIParent))
    iconAnchor:SetSize(1, 1)
    iconAnchor:SetFrameStrata(GetStrata())
    iconAnchor:EnableMouse(false)
    ApplyUnlockPos()

    -- Combat anchor: non-secure, follows iconAnchor position; parented to UIParent so Show/Hide is never blocked by combat lockdown.
    SetCombatAnchor(CreateFrame("Frame", "EABR_CombatAnchor", UIParent))
    combatAnchor:SetSize(1, 1)
    combatAnchor:SetFrameStrata(GetStrata())
    combatAnchor:SetFrameLevel(110)
    combatAnchor:EnableMouse(false)
    combatAnchor:SetAllPoints(iconAnchor)
    combatAnchor:Show()
    EllesmereUI.SetElementVisibility(combatAnchor, false)

    -- Cursor anchor: tracks cursor position via OnUpdate (same as CDM).
    SetCursorAnchor(CreateFrame("Frame", "EABR_CursorAnchor", UIParent))
    cursorAnchor:SetSize(1, 1)
    cursorAnchor:SetFrameStrata("TOOLTIP")
    cursorAnchor:SetFrameLevel(9980)
    cursorAnchor:EnableMouse(false)
    cursorAnchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    do
        -- Cursor glue on the suite's shared cursor service (Tier A motionOnly: fires per render frame while the cursor MOVES, parked at rest). Subscription follows the frame's own OnShow/OnHide; OnShow snaps once via M.Get() so a cursor that moved while hidden never shows stale.
        local lastMX, lastMY
        local function GlueBody(rawX, rawY)
            local s = UIParent:GetEffectiveScale()
            local cx = floor(rawX / s + 0.5)
            local cy = floor(rawY / s + 0.5)
            if cx ~= lastMX or cy ~= lastMY then
                lastMX, lastMY = cx, cy
                cursorAnchor:ClearAllPoints()
                cursorAnchor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy + 60)
            end
        end
        cursorAnchor:SetScript("OnShow", function()
            local M = EllesmereUI.Mouse
            if M then
                GlueBody(M.Get())
                M.SubscribeFrame("abrCursor", GlueBody, true)
            end
        end)
        cursorAnchor:SetScript("OnHide", function()
            local M = EllesmereUI.Mouse
            if M then M.UnsubscribeFrame("abrCursor") end
        end)
    end
    -- Starts hidden: OnUpdate only runs while :IsShown(), saving CPU when no cursor-attached reminders are active.
    cursorAnchor:Hide()
    EllesmereUI.SetElementVisibility(cursorAnchor, false)

    -- Talent reminder anchor created by EllesmereUIABR_TalentReminders.lua (independent of iconAnchor so parent alpha doesn't hide it).

    -- The row anchor is protected through the secure icons it holds, so it waits for the end of combat with them.
    local function ApplyStrata()
        local strata = GetStrata()
        combatAnchor:SetFrameStrata(strata)
        for _, f in pairs(combatIconPool) do f:SetFrameStrata(strata) end
        for _, f in pairs(receiverIconPool) do f:SetFrameStrata(strata) end
        if InCombatLockdown() then
            pendingStrata = true
        else
            pendingStrata = false
            iconAnchor:SetFrameStrata(strata)
            for _, btn in pairs(iconPool) do btn:SetFrameStrata(strata) end
            if EABR._providerCastBtn then EABR._providerCastBtn:SetFrameStrata(strata) end
        end
        EABR.ApplyAllIconBorders()
    end
    _G._EABR_ApplyStrata = ApplyStrata

    -- Hook EUI panel show/hide
    if EllesmereUI then
        EllesmereUI:RegisterOnShow(function()
            SetPanelOpen(true); HideAllIcons(); HideCursorIcons(); BeaconRefresh()
        end)
        EllesmereUI:RegisterOnHide(function()
            SetPanelOpen(false); RequestRefresh(); BeaconRefresh()
        end)
    end

    -- Group spec intel over addon comms (LibSpecialization): the lib
    -- handles all transmission itself (request on group join, broadcast on
    -- spec change, chat-lockdown deferral); we only consume its callback.
    -- Never call its request functions -- registration is the whole
    -- integration. Cache writes fire one coalesced refresh on CHANGE only,
    -- so the join burst (one callback per responding member) costs table
    -- writes plus a single refresh.
    do
        local LS = LibStub and LibStub("LibSpecialization", true)
        if LS then
            LS.RegisterGroup(EABR, function(specID, _, _, playerName)
                if type(specID) == "number" and type(playerName) == "string" then
                    if EABR._groupSpecs[playerName] ~= specID then
                        EABR._groupSpecs[playerName] = specID
                        RequestRefresh()
                    end
                end
            end)
        end
    end

    EABR.ScanEatingState()
    EABR.SyncProviderCastSpell()
    RequestRefresh()
    if not EABR.FOREVER then BeaconInit() end  -- retail Holy Paladin beacons only
    C_Timer.After(0.5, RegisterUnlockElements)

    -- Registers broad UNIT_AURA only when the class needs group aura tracking AND only OOC: it fires 100+/sec in a raid, but in-combat CollectRaidBuffs only checks the player's own auras (PlayerHasAuraByID), so group events are pure waste. Evoker keeps broad in combat for ownOnRaid cache updates but skips RequestRefresh on group events (handler below).
    -- With Enable AuraBuff Reminders off nothing here listens to the group; the settings setters, profile and override applies re-run it.
    local _setRangeTracking
    local function UpdateGroupAuraRegistration()
        -- WoW Forever keeps the player-only UNIT_AURA from file scope,
        -- whichever caller (loading screen, profile, spec override, options)
        -- runs this pass: its one group reader, Raid Buffs, has its own watch,
        -- synced by every refresh (EABR.FvSyncGroupWatch).
        if EABR.FOREVER then return end
        local playerClass = GetPlayerClass()
        local remindersOn = db.profile.display.remindersEnabled ~= false
        EABR._remindersOff = not remindersOn
        local moonkinOn = playerClass == "DRUID"
            and db.profile.auras.enabled.moonkin_form == true
            and remindersOn
            and GetSpecID() == 102 and Known(24858)
        if moonkinOn then
            mainFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
            mainFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
        else
            mainFrame:UnregisterEvent("UPDATE_SHAPESHIFT_FORM")
            mainFrame:UnregisterEvent("UPDATE_SHAPESHIFT_FORMS")
        end
        _needGroupAura = false
        _isEvokerOwnOnRaid = false
        EABR._needsProviderCoverage = false
        EABR._needsGroupAuraRefresh = false
        -- Only the own-cast group checks re-evaluate on roster changes: a
        -- provider's coverage already follows the joiner's UNIT_AURA.
        EABR._rosterRefresh = false
        -- One gate controls the targeted own-aura cache. Do not pay its cost
        -- unless the relevant reminder can actually be used/shown.
        local prevTrackID = EABR._trackOwnOtherAuraID
        EABR._trackOwnOtherAuraID = nil
        local co = db.profile.consumables
        local au = db.profile.auras
        if remindersOn and playerClass == "SHAMAN" and Known(383010)
           and co and co.enabled and co.enabled.es_ally == true
           and (IsInGroup() or IsInRaid()) then
            EABR._trackOwnOtherAuraID = 974
        elseif remindersOn and playerClass == "EVOKER" and Known(369459)
           and au and au.enabled and au.enabled.som ~= false
           and InRealInstancedContent() and (IsInGroup() or IsInRaid()) then
            EABR._trackOwnOtherAuraID = 369459
        end
        local trackID = EABR._trackOwnOtherAuraID
        if prevTrackID and prevTrackID ~= trackID then
            -- State kept while untracked goes stale: the old id reads as
            -- unknown (suppressed) until a scan proves it again.
            local wasKnown = EABR._ownOtherAuraCache[prevTrackID] ~= nil
            EABR._ownOtherAuraCache[prevTrackID] = nil
            EABR._ownOtherAuraTargetGUID[prevTrackID] = nil
            EABR._ownOtherAuraDuration[prevTrackID] = nil
            EABR._ownOtherAuraExpiration[prevTrackID] = nil
            if wasKnown then RequestRefresh() end
        end
        if trackID then
            _needGroupAura = true
            EABR._rosterRefresh = true
        end
        for _, buff in ipairs(RAID_BUFFS) do
            if remindersOn and buff.class == playerClass then
                _needGroupAura = true
                EABR._needsProviderCoverage = true
                EABR._needsGroupAuraRefresh = true
                break
            end
        end
        for _, aura in ipairs(AURAS) do
            if aura.class == playerClass and aura.key ~= "som"
                and (aura.check == "ownOnRaid" or aura.check == "ownGroupOrSelf")
                and db.profile.auras.enabled[aura.key] ~= false then
                if remindersOn then
                    _needGroupAura = true
                    EABR._rosterRefresh = true
                    EABR._needsGroupAuraRefresh = true
                end
                -- Set with the reminders off too: our own casts and pulls keep
                -- the own-cast cache right, which a key gives no way to re-read.
                if playerClass == "EVOKER" and aura.check == "ownOnRaid" and aura.key ~= "som" then
                    _isEvokerOwnOnRaid = true
                end
                break
            end
        end
        if _needGroupAura then
            mainFrame:RegisterEvent("GROUP_JOINED")
            mainFrame:RegisterEvent("GROUP_LEFT")
            -- Start broad if OOC; in combat only while a group reader needs it
            -- (the same predicate as the pull edge).
            if InCombat() and not EABR.KeepGroupAuraInCombat() then
                _setBroad(false)
            else
                _setBroad(true)
            end
        else
            _setBroad(false)
            mainFrame:UnregisterEvent("GROUP_JOINED")
            mainFrame:UnregisterEvent("GROUP_LEFT")
        end
        -- Tracking just turned on: seed the cache (the scan is OOC-only;
        -- combat end rescans otherwise).
        if trackID and trackID ~= prevTrackID then EABR.RescanOwnOtherAuras() end
        _setRangeTracking(remindersOn)
    end
    _G._EABR_UpdateGroupAuraRegistration = UpdateGroupAuraRegistration

    -- Register spellcast tracking for Hunters (combat reminder for Hunter's Mark)
    if not EABR.FOREVER and (GetPlayerClass() == "HUNTER" or GetPlayerClass() == "EVOKER") then
        mainFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    end

    -- WoW Forever's Raid Buffs watch tracks its own range (EABR.FvSyncGroupWatch).
    if EABR.FOREVER then return end

    ---------------------------------------------------------------------------
    --  Range updates: UNIT_IN_RANGE_UPDATE mirrors the raid frames' range path, so range changes retrigger group-buff evaluation without polling.
    ---------------------------------------------------------------------------
    local _lastRangeSet = {}   -- [unitToken] = true/false (last known in-range state)

    -- Pre-build unit token strings to avoid per-poll allocations
    local _raidTokens = {}
    local _partyTokens = {}
    for i = 1, 40 do _raidTokens[i] = "raid" .. i end
    for i = 1, 4 do _partyTokens[i] = "party" .. i end

    local rangeFrame = CreateFrame("Frame")
    local _rangeTrackers = {}
    local function _checkUnit(u)
        if not UnitExists(u) then
            if _lastRangeSet[u] ~= nil then
                _lastRangeSet[u] = nil
                return true
            end
            return false
        end
        local state = _unitInRange(u)
        if _lastRangeSet[u] ~= state then
            _lastRangeSet[u] = state
            return true
        end
        return false
    end

    local function _checkAllRangeUnits()
        local changed = false
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do
                if _checkUnit(_raidTokens[i]) then changed = true end
            end
        elseif IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do
                if _checkUnit(_partyTokens[i]) then changed = true end
            end
        end
        return changed
    end

    local function _onRangeEvent(_, event, unit)
        if event == "UNIT_PHASE" then
            if _checkAllRangeUnits() then RequestRefresh() end
        elseif unit and _checkUnit(unit) then
            RequestRefresh()
        end
    end

    local function _clearRangeTrackers()
        for _, tracker in pairs(_rangeTrackers) do
            tracker:UnregisterAllEvents()
        end
    end

    local function _trackRangeUnit(unit)
        if UnitIsUnit(unit, "player") then return end
        local tracker = _rangeTrackers[unit]
        if not tracker then
            tracker = CreateFrame("Frame")
            tracker:SetScript("OnEvent", _onRangeEvent)
            _rangeTrackers[unit] = tracker
        end
        tracker:RegisterUnitEvent("UNIT_IN_RANGE_UPDATE", unit)
        tracker:RegisterUnitEvent("UNIT_CONNECTION", unit)
    end

    local function _rebuildRangeTracking()
        _clearRangeTrackers()
        wipe(_lastRangeSet)
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do _trackRangeUnit(_raidTokens[i]) end
        elseif IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do _trackRangeUnit(_partyTokens[i]) end
        end
        if _checkAllRangeUnits() then RequestRefresh() end
    end

    rangeFrame:SetScript("OnEvent", function(_, event)
        if event == "UNIT_PHASE" then
            _onRangeEvent(nil, event)
        else
            _rebuildRangeTracking()
        end
    end)

    local _rangeTracking = false
    _setRangeTracking = function(on)
        if on == _rangeTracking then return end
        _rangeTracking = on
        if on then
            rangeFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
            rangeFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
            rangeFrame:RegisterEvent("UNIT_PHASE")
            _rebuildRangeTracking()
        else
            rangeFrame:UnregisterAllEvents()
            _clearRangeTrackers()
        end
    end

    -- Also seeds the targeted-aura cache when tracking turns on.
    UpdateGroupAuraRegistration()
end

-- Combat start with the buffs on the cursor (Only on Cursor in Combat turns
-- that on here): the buff you provide moves from its secure button to the
-- cursor, so the button parks now, while moving it and its mouse is still
-- allowed. In combat it could only fade, and would stay clickable where it sat.
local function ParkProviderForCursor()
    if db and CursorAttachActive(db.profile.display) then EABR.ParkProviderCastButton() end
end

-------------------------------------------------------------------------------
--  MAIN EVENT HANDLER (OnEvent script for runtime events)
-------------------------------------------------------------------------------
function EABR.ClearSleepProgress()
    EABR._fvSleepStartedAt, EABR._fvSleepProgressEnd, EABR._fvSleepStacks = nil, nil, nil
    EABR._fvSleepProfile, EABR._fvSleepAuraInstance, EABR._fvSleepReloaded = nil, nil, nil
    mainFrame:UnregisterEvent("PLAYER_LOGOUT")
end

function EABR.StartSleepProgress(instanceID)
    EABR._fvSleepProfile = db.profile
    EABR._fvSleepAuraInstance = instanceID
    EABR._fvSleepStartedAt = GetTime()
    EABR._fvSleepProgressEnd, EABR._fvSleepStacks = nil, nil
    mainFrame:RegisterEvent("PLAYER_LOGOUT")
end

-- Taxi flights hide reminders (Refresh). UnitOnTaxi is still false at takeoff's
-- PLAYER_CONTROL_LOST, so a flight-map click under 5 s old marks the flight.
local _taxiClicked
hooksecurefunc("TakeTaxiNode", function() _taxiClicked = GetTime() end)
mainFrame:RegisterEvent("PLAYER_CONTROL_LOST")
mainFrame:RegisterEvent("PLAYER_CONTROL_GAINED")

-- EABR._onTaxi is "takeoff" until UnitOnTaxi reads true, then "air". The
-- player's UNIT_FLAGS, watched only while it is set, sees the taxi flag clear.
local taxiWatch
local function TaxiEnded(loading)
    EABR._onTaxi = nil
    if taxiWatch then taxiWatch:UnregisterEvent("UNIT_FLAGS") end
    -- A loading screen's own refresh follows once the new zone reads right.
    if not loading then RequestRefresh() end
    BeaconRefresh()
    if _G._EABR_TR_RequestRefresh then _G._EABR_TR_RequestRefresh() end
end
function EABR.TaxiMark(state)
    EABR._onTaxi = state
    if not taxiWatch then
        taxiWatch = CreateFrame("Frame")
        taxiWatch:SetScript("OnEvent", function()
            if UnitOnTaxi("player") then
                EABR._onTaxi = "air"
            elseif EABR._onTaxi == "air" then
                TaxiEnded()
            end
        end)
    end
    taxiWatch:RegisterUnitEvent("UNIT_FLAGS", "player")
end

local consumableItemLevels, consumableItemPending, consumableItemFailed

mainFrame:SetScript("OnEvent", function(_, e, arg1, arg2, arg3)
    if e == "BAG_UPDATE_COOLDOWN" then
        EABR.FvUpdateStatItemCooldowns()
        return
    end
    if e == "ITEM_DATA_LOAD_RESULT" then
        local customPending = EABR._fvCustomItemPending
        local inStat = consumableItemPending and consumableItemPending[arg1] ~= nil
        local inCustom = customPending and customPending[arg1] ~= nil
        if not inStat and not inCustom then return end
        if inStat then consumableItemPending[arg1] = nil end
        if inCustom then customPending[arg1] = nil end
        if not (consumableItemPending and next(consumableItemPending))
            and not (customPending and next(customPending)) then
            mainFrame:UnregisterEvent(e)
        end
        local wantRefresh = false
        if inCustom then
            if arg2 then
                wantRefresh = true
            else
                local failed = EABR._fvCustomItemFailed
                if not failed then failed = {}; EABR._fvCustomItemFailed = failed end
                failed[arg1] = true
            end
        end
        if inStat then
            local level = arg2 and select(5, C_Item.GetItemInfo(arg1))
            if level then
                consumableItemLevels[arg1] = level
                wantRefresh = true
            else
                consumableItemFailed = consumableItemFailed or {}
                consumableItemFailed[arg1] = true
            end
        end
        if wantRefresh then RequestRefresh() end
        return
    end
    if e == "PLAYER_LOGOUT" then
        local startedAt = EABR._fvSleepStartedAt
        if startedAt and db and EABR._fvSleepProfile == db.profile
            and db.profile.forever.sleepingBagShowProgress ~= false then
            local saved = EllesmereUI.CharData("sleepingBagProgress", true)
            if saved then
                saved.startedAt = startedAt
                saved.endsAt = EABR._fvSleepProgressEnd
                saved.stacks = EABR._fvSleepStacks
            end
        end
        return
    end
    if EABR._fvSleepStartedAt and (e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA") then
        EABR.ClearSleepProgress()
    end
    if e == "ENCOUNTER_START" then
        SnapshotPlayerAuras()
        if _isEvokerOwnOnRaid then SnapshotOwnOnRaidBuffs() end
        _encounterSnapshotTime = GetTime()
        -- Marks combat immediately: ENCOUNTER_START fires before InCombatLockdown() returns true but aura APIs are already restricted; without this, non-whitelisted buffs flash "missing" for ~1s.
        SetInCombat(true)
        ParkProviderForCursor()
        BeaconCombatEdge()
        RequestRefresh()
        return
    end

    if e == "PLAYER_REGEN_DISABLED" then
        -- First pull of this dungeon visit: the elevated pre-key/pre-pull
        -- threshold (EABR.GetShowUnderMinutes' showUnderMPlus) is over.
        -- WoW Forever has no pre-key window, none of retail's broad group aura
        -- registration (its Raid Buffs keep their own watch) and no Hunter's
        -- Mark combat reminder: the whole retail pull bookkeeping is skipped.
        if not EABR.FOREVER then
        MarkDungeonPullStarted()
        -- Drops broad UNIT_AURA in combat unless a group reader needs it (EABR.KeepGroupAuraInCombat).
        if _needGroupAura and not EABR.KeepGroupAuraInCombat() then _setBroad(false) end
        -- Only flag Hunter's Mark needed if the target doesn't already have it
        SetHuntersMarkNeeded(true)
        if C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
            and UnitExists("target") and C_UnitAuras.GetUnitAuraBySpellID("target", 257284) then
            SetHuntersMarkNeeded(false)
        end
        end -- not FOREVER
        -- Hide secure buttons before lockdown. ENCOUNTER_START may already have
        -- set our combat flag, so HideAllIcons guards on InCombatLockdown itself.
        HideAllIcons()
        HideCursorIcons()
        -- Re-snapshots only if ENCOUNTER_START didn't just do it (fires ms before REGEN_DISABLED, producing a cleaner snapshot since the aura API is fully available pre-lockdown).
        -- Must snapshot before marking combat, or the group-buff lookup treats itself as restricted and reports nothing found.
        if not _encounterSnapshotTime or (GetTime() - _encounterSnapshotTime) > 1 then
            SnapshotPlayerAuras()
            if _isEvokerOwnOnRaid then SnapshotOwnOnRaidBuffs() end
        end
        SetInCombat(true)
        _encounterSnapshotTime = nil
        ParkProviderForCursor()
        BeaconCombatEdge()
        RequestRefresh()
        return
    end

    -- A fast encounter reset can end without a player combat transition, so
    -- clear ENCOUNTER_START's synthetic flag when lockdown is already gone.
    if e == "PLAYER_REGEN_ENABLED" or (e == "ENCOUNTER_END" and not InCombatLockdown()) then
        SetInCombat(false)
        -- Restore broad UNIT_AURA for OOC group buff tracking
        if _needGroupAura then _setBroad(true) end
        -- Leaving combat: clean up combat icons, do full OOC refresh with secure buttons
        SetHuntersMarkNeeded(false)
        HideCombatIcons()
        HideCursorIcons()
        BeaconCombatEdge()
        pendingOOCRefresh = false
        if pendingStrata then _G._EABR_ApplyStrata() end
        if EABR._unlockPosPending then ApplyUnlockPos() end
        EABR.RescanOwnOtherAuras()
        -- The end of the eating buff can have passed unread in the fight.
        EABR.ScanEatingState()
        RequestRefresh()
        return
    end

    if e == "UNIT_SPELLCAST_SUCCEEDED" then
        -- arg1 = unit ("player"), arg2 = castGUID, arg3 = spellID
        if arg3 == 257284 then
            SetHuntersMarkNeeded(false)
            RequestRefresh()
        elseif arg3 == 369459 and EABR._trackOwnOtherAuraID == 369459 then
            -- Cast success is an immediate fallback; UNIT_AURA will subsequently
            -- attach the concrete target GUID/auraInstanceID via HELPFUL|PLAYER.
            EABR.SetOwnOtherAuraState(369459, true)
        elseif arg3 == 360827 and _isEvokerOwnOnRaid then
            -- Blistering Scales is secret in a key, so the aura lookups miss it;
            -- our own successful cast is the only proof it went out.
            _preCombatOwnOnRaidCache[360827] = true
            RequestRefresh()
        end
        return
    end

    if e == "PLAYER_CONTROL_LOST" then
        local clicked = _taxiClicked
        _taxiClicked = nil
        if not clicked or GetTime() - clicked >= 5 then return end
        EABR.TaxiMark("takeoff")
        RequestRefresh(); BeaconRefresh()
        if _G._EABR_TR_RequestRefresh then _G._EABR_TR_RequestRefresh() end
        return
    end
    if e == "PLAYER_CONTROL_GAINED" then
        if not EABR._onTaxi then return end
        -- UnitOnTaxi can still read true here; the taxi watch ends the flight then.
        if UnitOnTaxi("player") then
            EABR._onTaxi = "air"; return
        end
        TaxiEnded()
        return
    end

    if e == "PLAYER_DEAD" then
        -- Inky Blackness (and other buffs) drop on death; refresh so aura-based reminders re-evaluate and reappear once lost.
        RequestRefresh()
        return
    end

    if e == "PLAYER_ENTERING_WORLD" then
        -- A flight ended by a loading screen may never send PLAYER_CONTROL_GAINED.
        if EABR._onTaxi and not UnitOnTaxi("player") then TaxiEnded(true) end
        wipe(_dismissedUntilLoad)
        if EABR.FOREVER then EABR.FvInvalidateCampStats() end
        -- Preserve the last known targeted-aura state across loading screens;
        -- nil is unknown and readers suppress until the delayed rescan resolves it.
        -- WoW Forever has no targeted own-aura tracking (its Raid Buffs keep
        -- their own group watch).
        if not EABR.FOREVER then
            C_Timer.After(0.5, function()
                CacheInstanceInfo()
                EABR.ReevaluateOwnOtherAuraTracking()
            end)
        else
            -- The minimap's trackers, the leading talent tree, the Sleeping Bag
            -- and the Arcane Censer are read afresh after a loading screen.
            EABR._fvTrackDirty = true
            EABR._fvLeadTree = nil
            if EABR._fvHunterTrackingEvents then EABR._fvHunterMatchMask = nil end
            EABR._fvSleepBag, EABR._fvCenser = nil, nil
            local guid = EllesmereUI.CharGUID()
            local saved = guid and EllesmereUI.CharData("sleepingBagProgress")
            if saved then
                EllesmereUI.ForgetCharField(guid, "sleepingBagProgress")
                local fo = db and db.profile.forever
                -- Resume only a confirmed session from a UI reload. A fresh login discards it.
                if arg2 and fo and fo.sleepingBag == true and fo.sleepingBagShowProgress ~= false
                    and db.profile.display.remindersEnabled ~= false and not InCombat()
                    and type(saved) == "table" and type(saved.startedAt) == "number"
                    and saved.startedAt >= 0 and saved.startedAt <= GetTime()
                    and (saved.endsAt == nil or saved.endsAt == false
                        or (type(saved.endsAt) == "number" and saved.endsAt >= saved.startedAt and saved.endsAt < math.huge))
                    and (saved.stacks == nil or (type(saved.stacks) == "number" and saved.stacks >= 0
                        and saved.stacks <= EABR.SLEEPING_BAG_STACKS and saved.stacks % 1 == 0)) then
                    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, EABR.SLEEPING_BAG_TRACKING)
                    if ok and not I.isSecret(aura) and aura then
                        EABR._fvSleepStartedAt, EABR._fvSleepProgressEnd, EABR._fvSleepStacks =
                            saved.startedAt, saved.endsAt, saved.stacks
                        EABR._fvSleepProfile = db.profile
                        mainFrame:RegisterEvent("PLAYER_LOGOUT")
                        EABR._fvSleepReloaded = true
                    end
                end
            end
        end
        EABR.ScanEatingState()
        if not InCombatLockdown() then EABR.SyncProviderCastSpell() end
        -- GetInstanceInfo() can return stale data on the first frame after a loading screen (e.g. still
        -- reporting the previous zone on delve entry), which would show a reminder that "Where to Show"
        -- disables for the new location. Skip the immediate refresh and wait for the corrected one.
        C_Timer.After(0.5, RequestRefresh)
        return
    end

    if e == "UNIT_AURA" then
        -- arg1 = unit token. Player aura changes always refresh; group member changes only matter for Evoker ownOnRaid cache updates and OOC raid buff checks (broad UNIT_AURA is only registered for classes needing group tracking).
        if arg1 == "player" then
            if EABR.FOREVER then EABR.FvInvalidateCampStats(arg2)
            else EABR.UpdateEatingState(arg2) end  -- eating channel feeds the retail food reminder only
            local isEvoker = GetPlayerClass() == "EVOKER"
            if isEvoker and InCombat() and IsInGroup() then
                for _, id in ipairs(_ownOnRaidIDs) do
                    if EABR._OwnCastOn("player", id) then
                        _preCombatOwnOnRaidCache[id] = true
                    end
                end
            end
            RequestRefresh()
        elseif arg1 == "target" and EABR._fvHuntersMarkEvents and not InCombat() then
            -- Only a change of the target's mark state (EABR.FvMarkAuraRelevant).
            if EABR.FvMarkAuraRelevant(arg2) then RequestRefresh() end
        else
            -- Group member aura change (fast unit-type check via first byte). Broad UNIT_AURA stays registered in combat for Evoker ownOnRaid / provider-view coverage tracking; coalesces group events into one deferred refresh.
            if arg1 and (arg1:match("^party%d+$") or arg1:match("^raid%d+$")) then
                if EABR._trackOwnOtherAuraID then
                    EABR.UpdateOwnOtherAuraForUnit(arg1)
                end
                if _isEvokerOwnOnRaid and InCombat() and IsInGroup() then
                    for _, id in ipairs(_ownOnRaidIDs) do
                        if not _preCombatOwnOnRaidCache[id] and EABR._OwnCastOn(arg1, id) then
                            _preCombatOwnOnRaidCache[id] = true
                        end
                    end
                end
                -- The targeted tracker refreshes only when its own cached
                -- state changes. Do not rebuild the whole reminder list for
                -- unrelated group aura traffic when that tracker is the sole
                -- reason broad UNIT_AURA is registered.
                if EABR._needsGroupAuraRefresh and not _groupAuraDirty then
                    _groupAuraDirty = true
                    C_Timer.After(0.3, function()
                        _groupAuraDirty = false
                        RequestRefresh()
                    end)
                end
            end
        end
        return
    end

    if e == "UNIT_ENTERED_VEHICLE" or e == "UNIT_EXITED_VEHICLE" then
        if arg1 == "player" then RequestRefresh() end
        return
    end

    -- Roster changes do not touch player buffs/consumables; only the receiver
    -- view (class presence), the own-cast group checks, and Forever's custom
    -- Solo/Party/Raid visibility conditions re-evaluate here.
    if e == "GROUP_ROSTER_UPDATE" then
        if EABR.FOREVER then
            -- The Solo / Party / Raid conditions read only the group's kind.
            if EABR._fvCustomRosterEv then
                local kind = EABR.FvGroupKind()
                if kind ~= EABR._fvRosterKind then
                    EABR._fvRosterKind = kind
                    RequestRefresh()
                end
            end
            return
        end
        -- Also reads the enable switch afresh (_remindersOff, _rosterRefresh).
        EABR.ReevaluateOwnOtherAuraTracking()
        local rbSW = db and db.profile.raidBuffs and db.profile.raidBuffs.showWhen
        if EABR._rosterRefresh
            or (not EABR._remindersOff and rbSW and rbSW.iAmMissing == true) then RequestRefresh() end
        return
    end

    -- Only bag content changes invalidate item counts and resolution.
    if e == "BAG_UPDATE_DELAYED" or e == "BAG_UPDATE" then
        InvalidateItemCountCache()
        consumableItemFailed = nil
        EABR._fvSleepBag, EABR._fvCenser = nil, nil
    end

    -- Equipped-weapon changes alter weapon-enchant resolution (weapon type -> which enchant item/slots show). Item counts are unchanged, so only the resolved cache needs rebuilding.
    if e == "UNIT_INVENTORY_CHANGED" then
        -- UNIT_INVENTORY_CHANGED also fires for temp enchants, procs, durability, etc.; only the WEAPON TYPE feeds resolution, so re-resolves only when the category changed (vs the last-resolved cat).
        local R = EABR._resolved
        if GetWeaponCategory(16) ~= R.we[16].cat or GetWeaponCategory(17) ~= R.we[17].cat then
            R.dirty = true
        end
    end

    -- Dismount: the pet comes back a moment AFTER the mount display drops, so the "Pet" reminder would flash in that gap. Grace-window it, and schedule the refresh that closes the window (nothing else fires when the pet is genuinely absent, which would latch the reminder off).
    if e == "PLAYER_MOUNT_DISPLAY_CHANGED" and not IsMounted() then
        EABR._petRemountGrace = GetTime() + 2
        C_Timer.After(2.1, RequestRefresh)
    end

    -- WoW Forever: a talent change re-reads the leading tree of the class buff tree filter and Stance (EABR.FvSyncTalentEvents).
    -- Retail: talent/spec changes affect group aura tracking and form availability.
    if EABR.FOREVER then
        if EABR.FV_TALENT_EVENT_SET[e] then EABR._fvLeadTree = nil end
    elseif e == "PLAYER_TALENT_UPDATE" or e == "TRAIT_CONFIG_UPDATED"
       or e == "PLAYER_SPECIALIZATION_CHANGED" then
        EABR.ReevaluateOwnOtherAuraTracking()
    end

    -- WoW Forever (its only registrations): a new rank joins the custom spells'
    -- rank families on the next pass (EABR.ForeverFamily) and the minimap's
    -- trackers are read again (EABR.FvTrackingState); a spellbook change the
    -- Action Picker listens to (a respec can take a spell away) rebuilds the
    -- families and the class buff choices; a gear change outside the two
    -- weapon slots is ignored.
    if e == "LEARNED_SPELL_IN_SKILL_LINE" or (EABR.FOREVER and e == "SPELLS_CHANGED") then
        EABR._fvFamDirty = true
        EABR._fvClassPickerGroups = nil
        if EABR._fvHunterTrackingEvents then EABR._fvHunterMatchMask = nil end
        if e == "LEARNED_SPELL_IN_SKILL_LINE" then EABR._fvTrackDirty = true end
        if ns.RefreshStatConsumableOptions then ns.RefreshStatConsumableOptions() end
    elseif e == "MINIMAP_UPDATE_TRACKING" then
        EABR._fvTrackDirty = true
        if EABR._fvHunterTrackingEvents then EABR._fvHunterMatchMask = nil end
    elseif e == "PLAYER_EQUIPMENT_CHANGED" and arg1 ~= 16 and arg1 ~= 17 then
        -- Weapon Buffs (its only registration): only a weapon slot matters.
        return
    end

    -- All other events: just refresh
    RequestRefresh()
end)

-- Item use tracking: _bagCounts (built by RebuildBagCounts, shared with the consumable item-count cache) is the
-- single source of truth for bag contents. On BAG_UPDATE_DELAYED, rebuilds ONCE and diffs against the previous snapshot to detect dropped (used) items -- no second bag walk.
local _prevBagCounts = {}

local function DetectUsedItem()
    if not db then return end
    RebuildBagCounts()
    for itemID, oldCount in pairs(_prevBagCounts) do
        if (_bagCounts[itemID] or 0) < oldCount then
            TrackItemUse(itemID)
        end
    end
    wipe(_prevBagCounts)
    for k, v in pairs(_bagCounts) do _prevBagCounts[k] = v end
end

-- Item-use history serves the retail consumable pickers.
if not EABR.FOREVER then
    local f = CreateFrame("Frame")
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(_, ev)
        if ev == "PLAYER_LOGIN" then
            C_Timer.After(1, function()
                RebuildBagCounts()
                wipe(_prevBagCounts)
                for k, v in pairs(_bagCounts) do _prevBagCounts[k] = v end
            end)
        elseif ev == "BAG_UPDATE_DELAYED" then
            DetectUsedItem()
        end
    end)
end

if EABR.FOREVER then
    -- WoW Forever: only what its sections need -- combat edges, zone changes,
    -- the player's own aura changes, vehicles, the death states, the rested
    -- state's edges and newly learned spells (a rank joins the custom spells'
    -- families, a raid buff becomes castable). Raid Buffs adds its group
    -- events itself (EABR.FvSyncGroupWatch), the two trackers their minimap
    -- event (EABR.FvSyncTrackingEvent), the Action Picker and stat consumables
    -- share the spellbook event (EABR.FvSyncSpellbookEvents).
    -- Hunter tracking and the pre-combat Mark reminder share their target events,
    -- a warrior's Stance has the stance bar's two (EABR.FvSyncStanceEvents).
    mainFrame:RegisterEvent("PLAYER_UPDATE_RESTING")
    mainFrame:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE")
    mainFrame:RegisterEvent("ENCOUNTER_START")
    mainFrame:RegisterEvent("ENCOUNTER_END")
    mainFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    mainFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    mainFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    mainFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    mainFrame:RegisterUnitEvent("UNIT_AURA", "player")
    mainFrame:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
    mainFrame:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
    mainFrame:RegisterEvent("PLAYER_DEAD")
    mainFrame:RegisterEvent("PLAYER_ALIVE")
    mainFrame:RegisterEvent("PLAYER_UNGHOST")
    -- Class trackers and Find Treasure have no aura edge: their minimap event
    -- is listened to only while a reminder that reads them can show
    -- (EABR.CollectForever; EABR.FvStandDown turns it off).
    function EABR.FvSyncTrackingEvent(want)
        if want == (EABR._fvTrackEv or false) then return end
        EABR._fvTrackEv = want
        if want then
            -- Nothing was heard while it was off: the minimap is read afresh.
            EABR._fvTrackDirty = true
            mainFrame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
        else
            mainFrame:UnregisterEvent("MINIMAP_UPDATE_TRACKING")
        end
    end
    function EABR.FvSyncHunterTargetEvents(tracking, mark)
        local wasWatching = EABR._fvHunterTrackingEvents or EABR._fvHuntersMarkEvents or false
        if tracking ~= (EABR._fvHunterTrackingEvents or false) then
            EABR._fvHunterTrackingEvents = tracking
            EABR._fvHunterMatchMask = nil
        end
        local want = tracking or mark
        if want ~= wasWatching then
            if want then
                mainFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
                mainFrame:RegisterUnitEvent("UNIT_FLAGS", "target")
                mainFrame:RegisterUnitEvent("UNIT_FACTION", "target")
            else
                mainFrame:UnregisterEvent("PLAYER_TARGET_CHANGED")
                mainFrame:UnregisterEvent("UNIT_FLAGS")
                mainFrame:UnregisterEvent("UNIT_FACTION")
            end
        end
        if mark ~= (EABR._fvHuntersMarkEvents or false) then
            EABR._fvHuntersMarkEvents = mark
            if mark then mainFrame:RegisterUnitEvent("UNIT_AURA", "player", "target")
            else
                -- The docs do not say a unit registration replaces the last.
                mainFrame:UnregisterEvent("UNIT_AURA")
                mainFrame:RegisterUnitEvent("UNIT_AURA", "player")
                EABR._fvMarkSeen = false
            end
        end
    end
    function EABR.FvSyncStanceEvents(want)
        if want == (EABR._fvStanceEv or false) then return end
        EABR._fvStanceEv = want
        if want then
            mainFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
            mainFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORMS")
        else
            mainFrame:UnregisterEvent("UPDATE_SHAPESHIFT_FORM")
            mainFrame:UnregisterEvent("UPDATE_SHAPESHIFT_FORMS")
        end
    end
    -- Picker choices and stat consumable locks can change when a spell is unlearned.
    function EABR.FvSyncSpellbookEvents(want)
        EABR._fvSpellbookEvents = want
        if want then
            -- Talent changes may have happened while this listener was off.
            EABR._fvFamDirty = true
            EABR._fvClassPickerGroups = nil
            mainFrame:RegisterEvent("SPELLS_CHANGED")
        else
            mainFrame:UnregisterEvent("SPELLS_CHANGED")
        end
    end
    -- The events a spec group switch, a respec or a talent point fires: each can move the leading tree.
    EABR.FV_TALENT_EVENT_SET = { PLAYER_TALENT_UPDATE = true, ACTIVE_COMBAT_CONFIG_CHANGED = true,
        CHARACTER_POINTS_CHANGED = true, TRAIT_CONFIG_UPDATED = true, TRAIT_TREE_CURRENCY_INFO_UPDATED = true,
        TRAIT_CONFIG_LIST_UPDATED = true }
    function EABR.FvSyncTalentEvents(want)
        if want == (EABR._fvTalentEvents or false) then return end
        EABR._fvTalentEvents = want
        EABR._fvLeadTree = nil
        for ev in pairs(EABR.FV_TALENT_EVENT_SET) do
            if want then mainFrame:RegisterEvent(ev) else mainFrame:UnregisterEvent(ev) end
        end
    end
    function EABR.FvSyncWeaponEvents(want)
        if want == (EABR._fvWeaponEv or false) then return end
        EABR._fvWeaponEv = want
        if want then
            mainFrame:RegisterEvent("WEAPON_ENCHANT_CHANGED")
            mainFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        else
            mainFrame:UnregisterEvent("WEAPON_ENCHANT_CHANGED")
            mainFrame:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED")
        end
    end
    function EABR.FvSyncPetEvent(want)
        if want == (EABR._fvPetEv or false) then return end
        EABR._fvPetEv = want
        if want then
            mainFrame:RegisterUnitEvent("UNIT_PET", "player")
        else
            mainFrame:UnregisterEvent("UNIT_PET")
        end
    end
    function EABR.FvSyncBagEvent(want)
        if want == (EABR._fvBagEv or false) then return end
        EABR._fvBagEv = want
        if want then
            InvalidateItemCountCache()
            mainFrame:RegisterEvent("BAG_UPDATE_DELAYED")
        else
            mainFrame:UnregisterEvent("BAG_UPDATE_DELAYED")
        end
    end
    function EABR.FvConsumableItemLevel(id)
        consumableItemLevels = consumableItemLevels or {}
        local level = consumableItemLevels[id]
        if level ~= nil then return level end
        if consumableItemPending and consumableItemPending[id] ~= nil then
            consumableItemPending[id] = true
            return
        end
        -- A failed load can retry on the next bag change or activation.
        if consumableItemFailed and consumableItemFailed[id] then return end
        level = select(5, C_Item.GetItemInfo(id))
        if level ~= nil then
            consumableItemLevels[id] = level
            return level
        end
        consumableItemPending = consumableItemPending or {}
        if not next(consumableItemPending) then mainFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT") end
        consumableItemPending[id] = true
        C_Item.RequestLoadItemDataByID(id)
        return consumableItemLevels[id]
    end
    function EABR.FvSyncConsumableItemEvents(active, watchLevel, watchCooldown)
        if consumableItemPending and next(consumableItemPending) then
            -- Retain only requests that could improve this pass's choice.
            for id, seen in pairs(consumableItemPending) do
                if active and seen then consumableItemPending[id] = false
                else consumableItemPending[id] = nil end
            end
            if not next(consumableItemPending) and not (EABR._fvCustomItemPending and next(EABR._fvCustomItemPending)) then
                mainFrame:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
            end
        end
        if not active then consumableItemFailed = nil end
        watchCooldown = watchCooldown == true
        if watchCooldown ~= (EABR._fvConsumableCooldownEvent or false) then
            EABR._fvConsumableCooldownEvent = watchCooldown
            if watchCooldown then mainFrame:RegisterEvent("BAG_UPDATE_COOLDOWN")
            else mainFrame:UnregisterEvent("BAG_UPDATE_COOLDOWN") end
        end
        if watchLevel == (EABR._fvConsumableLevelEvent or false) then return end
        EABR._fvConsumableLevelEvent = watchLevel
        if watchLevel then
            mainFrame:RegisterEvent("PLAYER_LEVEL_UP")
        else
            mainFrame:UnregisterEvent("PLAYER_LEVEL_UP")
        end
    end
    -- A Cozy Sleeping Bag or an Arcane Censer bought or looted while none is
    -- owned and the shared bag listener above is off: one frame, one item
    -- count per watched item per bag change until it shows up, which marks it
    -- owned and wakes the reminder; that listener takes over from there
    -- (EABR.FvSleepingBagOwned, EABR.FvCenserOwned).
    local arrivalWatch
    local function SyncArrivalWatch()
        if EABR._fvSleepWatch or EABR._fvCenserWatch then
            if not arrivalWatch then
                arrivalWatch = CreateFrame("Frame")
                arrivalWatch:SetScript("OnEvent", function()
                    local came = false
                    if EABR._fvSleepWatch and (C_Item.GetItemCount(EABR.SLEEPING_BAG_ITEM) or 0) > 0 then
                        EABR._fvSleepBag, EABR._fvSleepWatch, came = true, false, true
                    end
                    local censer = EABR._fvCenserWatch and EABR.FvCenserInBags()
                    if censer then
                        EABR._fvCenser, EABR._fvCenserWatch, came = censer, false, true
                    end
                    if came then
                        SyncArrivalWatch()
                        RequestRefresh()
                    end
                end)
            end
            arrivalWatch:RegisterEvent("BAG_UPDATE_DELAYED")
        elseif arrivalWatch then
            arrivalWatch:UnregisterEvent("BAG_UPDATE_DELAYED")
        end
    end
    function EABR.FvSyncSleepBagWatch(want)
        if want == (EABR._fvSleepWatch or false) then return end
        EABR._fvSleepWatch = want
        SyncArrivalWatch()
    end
    function EABR.FvSyncCenserWatch(want)
        if want == (EABR._fvCenserWatch or false) then return end
        EABR._fvCenserWatch = want
        SyncArrivalWatch()
    end

    -- 0 solo, 1 party, 2 raid: all the Solo / Party / Raid conditions read.
    function EABR.FvGroupKind()
        return IsInRaid() and 2 or IsInGroup() and 1 or 0
    end

    -- GROUP_ROSTER_UPDATE only while a reminder filters on Solo / Party / Raid;
    -- the kind is noted at the register, by the pass that just read it.
    function EABR.FvSyncCustomRosterEvent(want)
        want = want == true
        if want == (EABR._fvCustomRosterEv or false) then return end
        EABR._fvCustomRosterEv = want
        if want then
            EABR._fvRosterKind = EABR.FvGroupKind()
            mainFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        else
            EABR._fvRosterKind = nil
            mainFrame:UnregisterEvent("GROUP_ROSTER_UPDATE")
        end
    end

    function EABR.FvRequestCustomItemData(itemID)
        local failed = EABR._fvCustomItemFailed
        if failed and failed[itemID] then return end
        local pending = EABR._fvCustomItemPending
        if not pending then pending = {}; EABR._fvCustomItemPending = pending end
        if pending[itemID] ~= nil then return end
        pending[itemID] = true
        mainFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        C_Item.RequestLoadItemDataByID(itemID)
    end

    function EABR.FvClearCustomItemPending()
        local pending = EABR._fvCustomItemPending
        local failed = EABR._fvCustomItemFailed
        local hadPending = pending and next(pending) ~= nil
        local hadFailed = failed and next(failed) ~= nil
        if not hadPending and not hadFailed then return end
        if hadPending then
            for k in pairs(pending) do pending[k] = nil end
        end
        if hadFailed then
            for k in pairs(failed) do failed[k] = nil end
        end
        if hadPending and not (consumableItemPending and next(consumableItemPending)) then
            mainFrame:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
        end
    end
else
mainFrame:RegisterEvent("ENCOUNTER_START")
mainFrame:RegisterEvent("ENCOUNTER_END")
mainFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
mainFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
mainFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
mainFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
mainFrame:RegisterEvent("PLAYER_UPDATE_RESTING")
mainFrame:RegisterEvent("SPELLS_CHANGED")
mainFrame:RegisterEvent("PLAYER_TALENT_UPDATE")
mainFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
mainFrame:RegisterEvent("PLAYER_LEVEL_CHANGED")
mainFrame:RegisterEvent("TRAIT_CONFIG_UPDATED")
mainFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
mainFrame:RegisterUnitEvent("UNIT_AURA", "player")
mainFrame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
mainFrame:RegisterEvent("CHALLENGE_MODE_START")
mainFrame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
mainFrame:RegisterEvent("CHALLENGE_MODE_RESET")
mainFrame:RegisterEvent("BAG_UPDATE_DELAYED")
mainFrame:RegisterEvent("WEAPON_ENCHANT_CHANGED")
mainFrame:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
mainFrame:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
mainFrame:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
mainFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
mainFrame:RegisterEvent("PLAYER_DEAD")
mainFrame:RegisterEvent("PLAYER_ALIVE")
mainFrame:RegisterEvent("PLAYER_UNGHOST")
mainFrame:RegisterEvent("BAG_UPDATE")
mainFrame:RegisterUnitEvent("UNIT_PET", "player")
-- UNIT_PET fires on pet summon/dismiss, NOT stance changes. Pet on Passive reacts to the pet's command state via the pet action bar -- PET_BAR_UPDATE is that event; without it the reminder only re-evaluated on reload.
mainFrame:RegisterEvent("PET_BAR_UPDATE")
end

I.broken = false
