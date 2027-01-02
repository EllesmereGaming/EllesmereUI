if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIDamageMeters_SpellHistory.lua
--  Standalone spell history tracker.  Two independent display modes:
--    - Icon strip: horizontal/vertical row of spell icons (grows configurable)
--    - Bar window: standalone window matching DM bar styling
--  Zero overhead when both features are disabled (no events registered).
-------------------------------------------------------------------------------
local _, ns = ...
local EUI = EllesmereUI

-------------------------------------------------------------------------------
--  Constants
-------------------------------------------------------------------------------
local MAX_HISTORY       = 80
local BAR_TEX           = "Interface\\Buttons\\WHITE8X8"
local ICON_POOL_SIZE    = 40
local BAR_POOL_SIZE     = 40

-- Interrupted/failed bar color (hardcoded)
local CLR_STOPPED       = { 0.859, 0.255, 0.255 }  -- #DB4141

-- Translated as a row is painted: the language files load after this one.
local function OutcomeText(status)
    local word = status == "failed" and EllesmereUI.L("Failed")
        or status == "interrupted" and EllesmereUI.L("Interrupted")
    return word and "|cffdb4141" .. word .. "|r" or nil
end

-------------------------------------------------------------------------------
--  DB defaults
-------------------------------------------------------------------------------
local SH_DEFAULTS = {
    iconEnabled     = false,
    barEnabled      = false,
    growDirection   = "LEFT",
    iconSize        = 36,
    iconZoom        = 0.08,
    iconFadeTime    = 0,
    iconSpacing     = 1,
    iconCount       = 5,
    iconOpacity     = 1,
    iconAnimation   = "none",  -- none, slide, fly, row, rowfly
    iconCenterRow   = false,
    maxBars         = 5,
    hideTopBar      = false,
    barWidth        = 300,
    barLocked       = false,
    barPos          = nil,
    iconPos         = nil,
    barColorUseClass  = false,
    barColorUseAccent = false,
    barColor        = { r = 0.298, g = 0.565, b = 0.494 },  -- #4C907E
    barOpacity      = 1,
    spellHistoryBarTexture = "match",
    textSize        = 11,
    textColorUseAccent = false,
    textColor       = { r = 1, g = 1, b = 1 },
    shBarHeight     = 20,
    bgR = 0, bgG = 0, bgB = 0, bgAlpha = 0.25,
    iconHideInDungeon    = false,
    iconHideInRaid       = false,
    iconHideInDelve      = false,
    iconHideInPvP        = false,
    iconHideOutOfInstance = false,
    barHideInDungeon     = false,
    barHideInRaid        = false,
    barHideInDelve       = false,
    barHideInPvP         = false,
    barHideOutOfInstance = false,
}

-------------------------------------------------------------------------------
--  Shared history buffer (newest at index 1)
-------------------------------------------------------------------------------
local _history = {}
local _pendingCasts = {}

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local floor, format, min, max = math.floor, string.format, math.min, math.max
local GetTime = GetTime

-- Spell info cache: spellID -> { name, iconID } (never changes for a given ID)
local _spellInfoCache = {}

-- Cached DB accessor; defaults are merged once at init, not per-call
local _shDB
local function DB()
    if _shDB then return _shDB end
    local d = ns.EDM.DB()
    if not d.spellHistory then d.spellHistory = {} end
    local sh = d.spellHistory
    for k, v in pairs(SH_DEFAULTS) do
        if sh[k] == nil then sh[k] = v end
    end
    _shDB = sh
    return sh
end

local function SetFont(fs, size) EllesmereUI.ApplyModuleFont(fs, nil, size, "damageMeters") end

-- Icon size is a coordinate value like the window width and icon spacing, so it
-- keeps its proportion at any UI scale; only snapped onto the pixel grid.
local function SnapSize(val)
    local PP = EUI and EUI.PP
    if PP and PP.Snap then return PP.Snap(val or 0) end
    return val or 0
end

local function GetBarTexturePath()
    local dmCfg = ns.EDM.DB()
    local sh = DB()
    local key = sh.spellHistoryBarTexture
    if not key or key == "match" then
        key = (dmCfg and dmCfg.barTexture) or "none"
    end
    local texTable = _G._EDM_BarTextures
    if texTable then return EUI.ResolveTexturePath(texTable, key, BAR_TEX) end
    return BAR_TEX
end

local function GetAccentRGB()
    local EG = EUI.ELLESMERE_GREEN
    if EG then return EG.r, EG.g, EG.b end
    return EUI.DEFAULT_ACCENT_R or 12/255, EUI.DEFAULT_ACCENT_G or 210/255, EUI.DEFAULT_ACCENT_B or 157/255
end

local function OutcomeColor(status)
    if status == "failed" or status == "interrupted" then
        return CLR_STOPPED[1], CLR_STOPPED[2], CLR_STOPPED[3]
    end
    local sh = DB()
    if sh.barColorUseClass then
        local _, classFile = UnitClass("player")
        local cc = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile] and EUI.GetClassColor(classFile)
        if cc then return cc.r, cc.g, cc.b end
    end
    if sh.barColorUseAccent then return GetAccentRGB() end
    local c = sh.barColor
    return c and c.r or 0.298, c and c.g or 0.565, c and c.b or 0.494
end

-- Resolve spell override (base -> active override) for correct name/icon
local function ResolveOverride(sid)
    if C_Spell and C_Spell.GetOverrideSpell then
        local ov = C_Spell.GetOverrideSpell(sid)
        if ov and ov ~= 0 and ov ~= sid then return ov end
    end
    local ov = C_SpellBook.FindSpellOverrideByID(sid)
    if ov and ov ~= 0 and ov ~= sid then return ov end
    return sid
end

local function FormatCastTime(entry)
    if entry.isInstant then return "" end
    local status = entry.status
    -- Active cast: show elapsed time counting up
    if status == "casting" or status == "channeling" then
        local elapsed = GetTime() - entry.startTime
        if elapsed > 0 then return format("%.1f", elapsed) end
        return ""
    end
    -- Completed/failed: show total duration
    if entry.castDuration and entry.castDuration > 0 then return format("%.1fs", entry.castDuration) end
    return ""
end

-- Build right-side text without allocating a temp table each time
local function BuildRightText(entry)
    local castStr = FormatCastTime(entry)
    local outcomeStr = OutcomeText(entry.status)
    -- Outcome (Interrupted/Failed) replaces target; otherwise show target.
    -- Enemy names in M+ are secret values but FontStrings can display them.
    local target = entry.target
    local isSecret = target and issecretvalue and issecretvalue(target)
    local hasTarget = target and (isSecret or target ~= "")
    -- Strip realm suffix for non-secret names (secret values pass through to FontString as-is)
    if hasTarget and not isSecret and not outcomeStr and Ambiguate then
        target = Ambiguate(target, "short")
    end
    local rightPart = outcomeStr or (hasTarget and target) or nil
    local result
    if castStr ~= "" and rightPart then
        result = castStr .. "  " .. rightPart
    elseif castStr ~= "" then
        result = castStr
    elseif rightPart then
        result = rightPart
    else
        result = ""
    end
    return result
end

-------------------------------------------------------------------------------
--  Forward declarations (defined after UI code)
-------------------------------------------------------------------------------
local RefreshBarWindow
local BuildIconStrip
local StartCastAnim

-------------------------------------------------------------------------------
--  History management
-------------------------------------------------------------------------------
local function RefreshViews()
    local sh = DB()
    if sh.iconEnabled  then BuildIconStrip() end
    if sh.barEnabled   then RefreshBarWindow() end
end

local function PushEntry(entry)
    table.insert(_history, 1, entry)
    if #_history > MAX_HISTORY then _history[#_history] = nil end
    RefreshViews()
end

local _pendingTargets = {}  -- castGUID -> target name (from UNIT_SPELLCAST_SENT)
local _activeChannelSpell = nil  -- spellID of currently channeling spell (suppress tick SUCCEEDEDs)
local _knownOverrides = {}  -- spellID -> true for override spells that pass IsSpellInSpellBook

-- Healthstones and potions cast spells outside the spellbook, so the known-spell
-- filter lets exactly their cast ids through: the ids the shared consumables
-- catalogue lists (EllesmereUI.CONSUMABLES) plus each of its items' use spell.
-- Each id maps to the item whose icon its entry shows (a use spell's own icon
-- is often a generic one). An item the client has not cached yet adds its
-- spell once its data arrives, through a listener held only while one is
-- pending. Built when tracking first turns on.
local _consumableSpells = {}
local BuildConsumableSpells
do
    local built, pending, loader = false, {}, nil
    local function AddUseSpell(itemID)
        local _, sid = C_Item.GetItemSpell(itemID)
        if sid and not _consumableSpells[sid] then _consumableSpells[sid] = itemID end
    end
    local function AddItem(itemID)
        if C_Item.IsItemDataCachedByID(itemID) then AddUseSpell(itemID) else pending[itemID] = true end
    end
    BuildConsumableSpells = function()
        if built then return end
        built = true
        -- WoW Forever offers only the Healthstone family, with that client's stones.
        local fv = EUI.IS_FOREVER == true
        for key, fam in pairs(EUI.CONSUMABLES) do
            if not fv or key == "healthstone" then
                local ids = fam.spellIDs
                if ids then for i = 1, #ids do _consumableSpells[ids[i]] = fam.itemID end end
                AddItem(fam.itemID)
                local alts = fv and EUI.FOREVER_HEALTHSTONES or fam.altItemIDs
                if alts then for i = 1, #alts do AddItem(alts[i]) end end
            end
        end
        if not next(pending) then return end
        loader = CreateFrame("Frame")
        loader:SetScript("OnEvent", function(self, _, itemID, success)
            if not pending[itemID] then return end
            pending[itemID] = nil
            if success then AddUseSpell(itemID) end
            if not next(pending) then self:UnregisterAllEvents() end
        end)
        loader:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        for itemID in pairs(pending) do C_Item.RequestLoadItemDataByID(itemID) end
    end
end

-- An entry's icon: a consumable's item icon, else the spell's.
local function EntryIcon(spellID, info)
    local itemID = spellID and _consumableSpells[spellID]
    return itemID and C_Item.GetItemIconByID(itemID) or (info and info.iconID)
end

-- The castGUID of the consumable use the player last sent (UNIT_SPELLCAST_SENT).
-- One use can report a second cast, an effect it triggers, which is never
-- sent: a consumable cast not sent right after a consumable entry is that
-- same use, so it adds no entry.
local _sentConsumable = nil

local function FinishPending(castGUID, status)
    _pendingTargets[castGUID] = nil
    local entry = _pendingCasts[castGUID]
    if not entry then return end
    -- Don't downgrade a success (server accepted) to failed/interrupted (client race)
    if entry.status == "success" then _pendingCasts[castGUID] = nil; return end
    -- Snapshot fill progress for interrupted/failed casts so the bar freezes
    if status == "interrupted" or status == "failed" then
        local now = GetTime()
        local dur = entry.endTime - entry.startTime
        if dur > 0 then
            if entry.isChannel then
                entry.fillProgress = max(0, min(1, (entry.endTime - now) / dur))
            else
                entry.fillProgress = max(0, min(1, (now - entry.startTime) / dur))
            end
        end
    end
    entry.status = status
    entry.endTime = GetTime()
    if entry.startTime then entry.castDuration = entry.endTime - entry.startTime end
    _pendingCasts[castGUID] = nil
    RefreshViews()
end

-------------------------------------------------------------------------------
--  Event-driven spell tracking
--  Events are only registered when at least one feature is enabled.
-------------------------------------------------------------------------------
local _eventsActive = false
local eventFrame = CreateFrame("Frame")

local function OnSpellEvent(_, event, unit, ...)
    if unit ~= "player" then return end

    -- UNIT_SPELLCAST_SENT has unique args: unit, target, castGUID, spellID
    if event == "UNIT_SPELLCAST_SENT" then
        local target, castGUID2, sentSpellID = ...
        if castGUID2 and target then
            _pendingTargets[castGUID2] = target
        end
        if castGUID2 and sentSpellID and _consumableSpells[sentSpellID] then
            _sentConsumable = castGUID2
        end
        return
    end

    local castGUID, spellID = ...

    if event == "UNIT_SPELLCAST_START" then
        local name, _, _, startMS, endMS, _, castID = UnitCastingInfo("player")
        if not name or not spellID then return end
        -- On WoW Forever a cast out of a form can fire a START with no castGUID:
        -- the running cast's ID stands in, and a cast already pending adds no entry.
        castGUID = castGUID or castID
        if castGUID and _pendingCasts[castGUID] then return end
        spellID = ResolveOverride(spellID)
        local info = _spellInfoCache[spellID]
        if not info then info = C_Spell and C_Spell.GetSpellInfo(spellID); if info then _spellInfoCache[spellID] = info end end
        local entry = {
            spellID      = spellID,
            spellName    = name,
            icon         = EntryIcon(spellID, info),
            target       = castGUID and _pendingTargets[castGUID],
            startTime    = (startMS or 0) / 1000,
            endTime      = (endMS or 0) / 1000,
            castDuration = ((endMS or 0) - (startMS or 0)) / 1000,
            status       = "casting",
            castGUID     = castGUID,
            isInstant    = false,
            isChannel    = false,
            consumable   = _consumableSpells[spellID] and true or nil,
            timestamp    = GetTime(),
        }
        if castGUID then _pendingCasts[castGUID] = entry end
        PushEntry(entry)
        StartCastAnim()

    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        local name, _, _, startMS, endMS, _, _, chanSpellID = UnitChannelInfo("player")
        local sid = ResolveOverride(chanSpellID or spellID)
        if not name then return end
        local info = sid and _spellInfoCache[sid]
        if not info and sid then info = C_Spell and C_Spell.GetSpellInfo(sid); if info then _spellInfoCache[sid] = info end end
        local entry = {
            spellID      = sid,
            spellName    = name,
            icon         = EntryIcon(sid, info),
            target       = castGUID and _pendingTargets[castGUID],
            startTime    = (startMS or 0) / 1000,
            endTime      = (endMS or 0) / 1000,
            castDuration = ((endMS or 0) - (startMS or 0)) / 1000,
            status       = "channeling",
            isInstant    = false,
            isChannel    = true,
            consumable   = sid and _consumableSpells[sid] and true or nil,
            timestamp    = GetTime(),
        }
        _activeChannelSpell = sid
        if castGUID then _pendingCasts[castGUID] = entry end
        PushEntry(entry)
        StartCastAnim()

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if castGUID and _pendingCasts[castGUID] then
            FinishPending(castGUID, "success")
        else
            -- The cast is over, so its target goes, one frame later: a channel's
            -- SUCCEEDED can fire before its CHANNEL_START, which still reads it.
            if castGUID and _pendingTargets[castGUID] then
                C_Timer.After(0, function() _pendingTargets[castGUID] = nil end)
            end
            -- Skip channeled spell ticks (SUCCEEDED fires per tick during a channel)
            if _activeChannelSpell and spellID == _activeChannelSpell then return end
            -- Skip internal/system spells (LOGINEFFECT, DNT, etc.)
            -- IsSpellKnown catches most, but override/transform spells (e.g.
            -- Lightsmith armaments) fail it. Fall back to IsSpellInSpellBook
            -- and cache the result (that API is flaky on repeated calls).
            -- Healthstones and potions pass through the consumables set.
            local consumable = _consumableSpells[spellID] and true or nil
            if not C_SpellBook.IsSpellKnown(spellID) then
                if not _knownOverrides[spellID] then
                    if C_SpellBook.IsSpellInSpellBook(spellID, Enum.SpellBookSpellBank.Player, true) then
                        _knownOverrides[spellID] = true
                    elseif not consumable then
                        return
                    end
                end
            end
            if consumable then
                if castGUID and castGUID == _sentConsumable then
                    _sentConsumable = nil
                elseif _history[1] and _history[1].consumable then
                    return
                end
            end
            spellID = ResolveOverride(spellID)
            -- Latency race: INTERRUPTED/FAILED can fire before SUCCEEDED at
            -- the end of a cast.  The pending entry is already consumed and
            -- sitting in _history with a wrong status.  Scan recent history
            -- and fix it instead of creating a duplicate.
            local dominated = false
            -- Check pending casts first (different/nil castGUID race)
            for gid, pe in pairs(_pendingCasts) do
                if pe.spellID == spellID then
                    FinishPending(gid, "success")
                    dominated = true
                    break
                end
            end
            -- Check recent history (INTERRUPTED already consumed the entry)
            if not dominated then
                for hi = 1, min(#_history, 5) do
                    local he = _history[hi]
                    -- A hard cast is told by its castGUID: an instant of the same
                    -- spell right after one broken off is a cast of its own.
                    if he.spellID == spellID and (he.isChannel or he.castGUID == castGUID)
                       and (he.status == "interrupted" or he.status == "failed") then
                        he.status = "success"
                        he.fillProgress = nil
                        dominated = true
                        RefreshViews()
                        break
                    end
                end
            end
            if not dominated then
                local info = spellID and _spellInfoCache[spellID]
                if not info and spellID then info = C_Spell and C_Spell.GetSpellInfo(spellID); if info then _spellInfoCache[spellID] = info end end
                if not info then return end
                PushEntry({
                    spellID      = spellID,
                    spellName    = info.name or "?",
                    icon         = EntryIcon(spellID, info),
                    target       = castGUID and _pendingTargets[castGUID],
                    startTime    = GetTime(),
                    endTime      = GetTime(),
                    castDuration = 0,
                    status       = "success",
                    isInstant    = true,
                    isChannel    = false,
                    consumable   = consumable,
                    timestamp    = GetTime(),
                })
            end
        end

    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" then
        if castGUID then FinishPending(castGUID, "failed") end

    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        if castGUID then FinishPending(castGUID, "interrupted") end

    elseif event == "UNIT_SPELLCAST_STOP" then
        if not castGUID then return end
        local entry = _pendingCasts[castGUID]
        if entry and entry.status == "casting" then
            local gid = castGUID
            C_Timer.After(0, function()
                if _pendingCasts[gid] and _pendingCasts[gid].status == "casting" then
                    FinishPending(gid, "failed")
                end
            end)
        end

    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        _activeChannelSpell = nil
        if castGUID then
            _pendingTargets[castGUID] = nil
            local entry = _pendingCasts[castGUID]
            if entry then
                if entry.status == "channeling" then entry.status = "success" end
                entry.endTime = GetTime()
                if entry.startTime then entry.castDuration = entry.endTime - entry.startTime end
                _pendingCasts[castGUID] = nil
                RefreshViews()
            end
        end
    end
end

local function RegisterEvents()
    if _eventsActive then return end
    BuildConsumableSpells()
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")  -- player only (was global, fired for all units)
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED_QUIET", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    eventFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    eventFrame:SetScript("OnEvent", OnSpellEvent)
    _eventsActive = true
end

local function UnregisterEvents()
    if not _eventsActive then return end
    eventFrame:UnregisterAllEvents()
    eventFrame:SetScript("OnEvent", nil)
    _eventsActive = false
end

-------------------------------------------------------------------------------
--  Instance visibility check
-------------------------------------------------------------------------------
local function ShouldHide(hideInDungeon, hideInRaid, hideInDelve, hideInPvP, hideOutOfInstance)
    -- Always visible while configuring or positioning the element.
    if ns._optionsOpen or EUI._unlockActive then return false end
    -- Show/hide all windows hotkey. Both displays rebuild themselves on every cast, so
    -- the check belongs here rather than in a one-off hide from ns.ApplyDMToggleState.
    if ns._toggleHidden and ns.EDM.DB().toggleIncludeSpellHistory then return true end
    local _, iType = IsInInstance()
    if hideInDungeon and iType == "party" then return true end
    if hideInRaid and iType == "raid" then return true end
    if hideInDelve and EUI.IsInDelve() then return true end
    if hideInPvP and (iType == "pvp" or iType == "arena") then return true end
    if hideOutOfInstance and (iType == "none" or iType == nil) then return true end
    return false
end

-------------------------------------------------------------------------------
--  ICON STRIP  (standalone movable frame)
-------------------------------------------------------------------------------
local _iconContainer
local _iconStrip
local _iconPool = {}
local _iconGhost              -- carries the entry pushed off the end while it slides out
local _lastAnimTimestamp = 0  -- tracks when to animate icon 1
local _lastIconCount = 0      -- tracks visible count for minimal loop
local _iconLayoutKey = ""     -- tracks settings that affect icon layout (skip repositioning if unchanged)

local ANIM_DUR = 0.5
local ANIM_SLIDE_PX = 6

-- The saved iconPos is the TOPLEFT of the newest icon in a full row, matching
-- every existing profile.  The container spans the full row (the live row while
-- linked to another element); a shorter row keeps the newest icon on that spot,
-- or is centered with Center Row on.
local function IconStripGeometry(count)
    local sh = DB()
    local iconSz = SnapSize(sh.iconSize or 24)
    local gap = sh.iconSpacing or 1
    local dir = sh.growDirection or "LEFT"
    count = max(1, count or sh.iconCount or 5)
    local span = count * iconSz + (count - 1) * gap
    local horizontal = dir == "LEFT" or dir == "RIGHT"
    local width = horizontal and span or iconSz
    local height = horizontal and iconSz or span
    local leftOffset = dir == "LEFT" and (span - iconSz) or 0
    local upOffset = dir == "UP" and (span - iconSz) or 0
    return iconSz, gap, dir, width, height, leftOffset, upOffset
end

local function PositionIconContainer(count)
    if not _iconContainer or not _iconStrip then return end
    local iconSz, _, _, width, height, leftOffset, upOffset = IconStripGeometry(count)

    _iconContainer:SetSize(width, height)
    _iconStrip:ClearAllPoints()
    _iconStrip:SetAllPoints(_iconContainer)

    -- The shared anchor system owns placement while its link places this element.
    if EUI.UnlockAnchorPlaces("EDM_IconHistory", _iconContainer) then return end

    local pos = DB().iconPos
    local firstLeft, firstTop
    if pos and pos.x and pos.y then
        firstLeft, firstTop = pos.x, pos.y
    else
        firstLeft = UIParent:GetWidth() * 0.5 - iconSz * 0.5
        firstTop = UIParent:GetHeight() * 0.5 + iconSz * 0.5
    end
    _iconContainer:ClearAllPoints()
    _iconContainer:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
        firstLeft - leftOffset, firstTop + upOffset)
end

local function SaveIconPositionFromFrame(count)
    if not _iconContainer then return end
    local left, top = _iconContainer:GetLeft(), _iconContainer:GetTop()
    if not left or not top then return end
    local _, _, _, _, _, leftOffset, upOffset = IconStripGeometry(count)
    DB().iconPos = { x = left + leftOffset, y = top - upOffset }
end

local function StartIconDrag(btn)
    local anchored = EUI.IsUnlockAnchored and EUI.IsUnlockAnchored("EDM_IconHistory")
    if btn == "LeftButton" and IsShiftKeyDown() and _iconContainer and not anchored then
        _iconContainer._dragging = true
        _iconContainer:StartMoving()
    end
end

local function StopIconDrag()
    if not _iconContainer then return end
    _iconContainer._dragging = nil
    _iconContainer:StopMovingOrSizing()
    SaveIconPositionFromFrame(_iconContainer._layoutCount)
    -- Shift may have been released during drag; disable mouse now.
    if not IsShiftKeyDown() then
        _iconStrip:EnableMouse(false)
        for _, ic in ipairs(_iconPool) do ic.frame:EnableMouse(false) end
    end
end

-------------------------------------------------------------------------------
--  Fade-out clock (iconFadeTime > 0): each icon expires individually once
--  its cast is older than the configured time, fading to zero over FADE_DUR.
--  Event-driven -- nothing runs while no icon is inside its fade window:
--    * out of combat, ONE one-shot timer is armed for the moment the next
--      icon begins fading; while an icon is actively fading, a throttled
--      OnUpdate driver (hidden when idle) repaints the strip;
--    * in combat everything is parked, so the history stays readable
--      through a fight. PLAYER_REGEN_ENABLED credits each entry the time
--      it spent in combat (per-entry base: icons cast mid-fight are
--      credited only their own in-combat lifetime) and restarts the clock.
-------------------------------------------------------------------------------
local FADE_DUR = 1.5
local _fadeTimer    -- one-shot C_Timer.NewTimer for the next fade start
local _fadeDriver   -- throttled OnUpdate frame, shown only while fading
local _fadeEvents   -- REGEN watcher, created on first use
local _combatStart

local function FadeBase(e)
    return e._fadeBase or e.timestamp or 0
end

local function StopFadeClock()
    if _fadeTimer then _fadeTimer:Cancel(); _fadeTimer = nil end
    if _fadeDriver then _fadeDriver:Hide() end
end

-- Arms exactly one of: the fast driver (an icon is mid-fade) or a one-shot timer for
-- the next fade start. Out-of-combat only; entries are newest first, so effective ages
-- grow with the index and the scan can stop at the first fully-faded entry.
local function ScheduleFade(fadeTime, maxIcons)
    StopFadeClock()
    local n = min(#_history, maxIcons)
    if n == 0 then return end
    local now = GetTime()
    local fading = false
    local nextIn
    for i = 1, n do
        local age = now - FadeBase(_history[i])
        if age < fadeTime then
            local d = fadeTime - age
            if not nextIn or d < nextIn then nextIn = d end
        elseif age < fadeTime + FADE_DUR then
            fading = true
            break
        else
            break
        end
    end
    if fading then
        if not _fadeDriver then
            _fadeDriver = CreateFrame("Frame")
            _fadeDriver:Hide()
            local acc = 0
            _fadeDriver:SetScript("OnUpdate", function(_, dt)
                acc = acc + dt
                if acc < 0.05 then return end
                acc = 0
                BuildIconStrip()
            end)
        end
        _fadeDriver:Show()
    elseif nextIn then
        _fadeTimer = C_Timer.NewTimer(nextIn + 0.02, BuildIconStrip)
    end
end

local function EnsureFadeEvents()
    if _fadeEvents then return end
    _fadeEvents = CreateFrame("Frame")
    if InCombatLockdown() then _combatStart = GetTime() end
    _fadeEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
    _fadeEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
    _fadeEvents:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            _combatStart = GetTime()
            StopFadeClock()
        else
            local cs = _combatStart
            _combatStart = nil
            if (DB().iconFadeTime or 0) <= 0 then return end
            local now = GetTime()
            cs = cs or now
            for i = 1, #_history do
                local e = _history[i]
                local base = FadeBase(e)
                e._fadeBase = base + (now - max(cs, base))
            end
            BuildIconStrip()
        end
    end)
end

-- Center offset of slot i in a centered row of n icons; slot 1 is the newest
-- and the row grows toward dir. Slot 0 is the spot a new icon slides in from.
local function SlotOffset(i, n, dir, step)
    local d = ((i - 1) - (n - 1) * 0.5) * step
    if dir == "LEFT" then return -d, 0
    elseif dir == "RIGHT" then return d, 0
    elseif dir == "DOWN" then return 0, -d
    end
    return 0, d
end

local function MoveIcon(ic, x, y)
    ic.x, ic.y = x, y
    -- SetPoint offsets are in the frame's own scale; divide so a scaled
    -- (fly-in) icon stays centered on its slot.
    local s = ic.frame:GetScale()
    ic.frame:SetPoint("CENTER", _iconStrip, "CENTER", x / s, y / s)
end

local function StopIconAnim(ic)
    ic.anim = nil
    ic.frame:SetScript("OnUpdate", nil)
    ic.frame:SetScale(1)
    if ic.alphaTo then
        ic.frame:SetAlpha(ic.alphaTo)
        ic.alphaTo = nil
    end
end

local function SnapIcon(ic, x, y)
    StopIconAnim(ic)
    ic.tx, ic.ty = x, y
    MoveIcon(ic, x, y)
end

local function HideIcon(ic)
    StopIconAnim(ic)
    ic.tx, ic.ty = nil, nil
    ic.frame:Hide()
end

-- One handler for every icon: the tween's values sit on the icon, so a cast that
-- moves the whole row makes no functions.
local function AnimStep(self, dt)
    local ic = self.ic
    ic.t = ic.t + dt
    local t = min(ic.t / ANIM_DUR, 1)
    local inv = 1 - t
    local ease = 1 - inv * inv * inv
    if ic.scaleFrom then self:SetScale(ic.scaleFrom + (ic.scaleTo - ic.scaleFrom) * ease) end
    if ic.alphaTo then self:SetAlpha(ic.alphaFrom + (ic.alphaTo - ic.alphaFrom) * ease) end
    MoveIcon(ic, ic.sx + (ic.tx - ic.sx) * ease, ic.sy + (ic.ty - ic.sy) * ease)
    if t >= 1 then
        self:SetScript("OnUpdate", nil)
        ic.anim = nil
        ic.alphaTo = nil
        if ic.onDone then ic.onDone(ic) end
    end
end

-- Alpha and scale tween only when a start value is given, so the fade clock
-- keeps owning alpha otherwise.
local function AnimateIcon(ic, sx, sy, tx, ty, fromAlpha, toAlpha, fromScale, toScale, onDone)
    local f = ic.frame
    -- A restart mid-tween (rapid casts) picks the alpha and scale up where
    -- they are instead of freezing them half-done.
    if not fromAlpha and ic.alphaTo then fromAlpha, toAlpha = f:GetAlpha(), ic.alphaTo end
    if not fromScale and f:GetScale() ~= 1 then fromScale = f:GetScale() end
    ic.alphaFrom, ic.alphaTo = fromAlpha, fromAlpha and toAlpha or nil
    ic.scaleFrom, ic.scaleTo = fromScale, toScale or 1
    ic.sx, ic.sy, ic.tx, ic.ty = sx, sy, tx, ty
    ic.t, ic.onDone = 0, onDone
    f:SetScale(fromScale or 1)
    if fromAlpha then f:SetAlpha(fromAlpha) end
    MoveIcon(ic, sx, sy)
    ic.anim = true
    f:SetScript("OnUpdate", AnimStep)
end

local function MakeIcon(parent)
    local ic = {}
    ic.frame = CreateFrame("Frame", nil, parent)
    ic.frame.ic = ic
    ic.frame:EnableMouse(false)
    -- Shift+drag on any icon moves the entire strip
    ic.frame:SetScript("OnMouseDown", function(_, btn)
        StartIconDrag(btn)
    end)
    ic.frame:SetScript("OnMouseUp", StopIconDrag)
    local bg = ic.frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.4)
    ic.bg = bg
    ic.tex = ic.frame:CreateTexture(nil, "ARTWORK")
    ic.tex:SetAllPoints()
    local z = DB().iconZoom or 0.08
    ic.tex:SetTexCoord(z, 1 - z, z, 1 - z)
    ic.frame:Hide()
    return ic
end

-- Preview icons: random spells from the player's action bars
local _previewIcons
local function GetPreviewIcons()
    if _previewIcons then return _previewIcons end
    _previewIcons = {}
    -- Pull from action bars first (most recognizable spells)
    for slot = 1, 120 do
        local actionType, id = GetActionInfo(slot)
        if actionType == "spell" and id and id > 0 then
            local tex = C_ActionBar.GetActionTexture(slot)
            if tex then
                -- Deduplicate
                local dup = false
                for _, t in ipairs(_previewIcons) do
                    if t == tex then dup = true; break end
                end
                if not dup then
                    _previewIcons[#_previewIcons + 1] = tex
                    if #_previewIcons >= 10 then break end
                end
            end
        end
    end
    -- Fallback if action bars returned nothing
    if #_previewIcons == 0 then
        _previewIcons = { 134400, 134400, 134400 }
    end
    return _previewIcons
end

BuildIconStrip = function()
    local sh = DB()
    if not sh.iconEnabled or ShouldHide(sh.iconHideInDungeon, sh.iconHideInRaid, sh.iconHideInDelve, sh.iconHideInPvP, sh.iconHideOutOfInstance) then
        if _iconContainer then _iconContainer:Hide() end
        StopFadeClock()
        return
    end

    if not _iconContainer then
        _iconContainer = CreateFrame("Frame", "EllesmereUIDMIconHistoryFrame", UIParent)
        _iconContainer:SetFrameStrata("MEDIUM")
        _iconContainer:SetFrameLevel(10)
        _iconContainer:SetClampedToScreen(true)
        _iconContainer:SetMovable(true)
        _iconContainer:EnableMouse(false)

        _iconStrip = CreateFrame("Frame", "EllesmereUIDMIconStrip", _iconContainer)
        _iconStrip:SetFrameStrata("MEDIUM")
        _iconStrip:SetFrameLevel(10)
        _iconStrip:EnableMouse(false)
        _iconStrip:SetScript("OnMouseDown", function(_, btn) StartIconDrag(btn) end)
        _iconStrip:SetScript("OnMouseUp", StopIconDrag)
        -- Click-through unless shift is held (strip + all icon children).
        -- The Shift watch is registered only while the strip is visible; each
        -- show re-reads Shift so a press or release made while hidden is not missed.
        local modFrame = CreateFrame("Frame")
        local function SetShiftMouse(on)
            -- Don't disable mouse mid-drag; let OnMouseUp end it naturally
            if not on and _iconContainer._dragging then return end
            _iconStrip:EnableMouse(on)
            for _, ic in ipairs(_iconPool) do
                ic.frame:EnableMouse(on)
            end
        end
        modFrame:SetScript("OnEvent", function(_, _, key, down)
            if key == "LSHIFT" or key == "RSHIFT" then SetShiftMouse(down == 1) end
        end)
        _iconContainer:SetScript("OnShow", function()
            modFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
            SetShiftMouse(IsShiftKeyDown() and true or false)
        end)
        _iconContainer:SetScript("OnHide", function()
            modFrame:UnregisterEvent("MODIFIER_STATE_CHANGED")
        end)
        -- Starts hidden so the first Show below runs the OnShow registration.
        _iconContainer:Hide()
        -- Per-icon backgrounds (created in MakeIcon) travel with each icon
        -- during animation. No strip-level background needed.
    end

    local iconSz = SnapSize(sh.iconSize or 24)
    local gap = sh.iconSpacing or 1
    local dir = sh.growDirection or "LEFT"
    local iconZoom = sh.iconZoom or 0.08

    local maxIcons = sh.iconCount or 5
    local histCount = min(#_history, maxIcons)

    -- Fade-out: out of combat, entries past fadeTime+FADE_DUR drop off the
    -- strip (newest first, so the scan stops at the first faded one) and the
    -- clock re-arms for whatever comes next. In combat nothing runs; the
    -- REGEN watcher restarts the clock. fadeNow doubles as the "fade math
    -- active" flag for the alpha pass in the icon loop below.
    local fadeTime = sh.iconFadeTime or 0
    local fadeNow
    if fadeTime > 0 then
        EnsureFadeEvents()
        -- In combat the clock is frozen at combat start instead of skipped:
        -- skipping it would bring every faded icon back on the first cast.
        local inCombat = InCombatLockdown()
        fadeNow = inCombat and _combatStart or GetTime()
        if histCount > 0 then
            local visible = 0
            for i = 1, histCount do
                if fadeNow - FadeBase(_history[i]) < fadeTime + FADE_DUR then
                    visible = i
                else
                    break
                end
            end
            histCount = visible
        end
        if not inCombat then ScheduleFade(fadeTime, maxIcons) end
    else
        StopFadeClock()
    end

    -- Unlock Mode always reserves the configured maximum footprint. Live
    -- history and fade state may change the icon contents, but never the mover
    -- size while the user is positioning it. The options preview keeps its
    -- existing behavior and does not backfill slots vacated by faded icons.
    local showPreview = EUI._unlockActive or (ns._optionsOpen and histCount < maxIcons
        and not (fadeTime > 0 and #_history > 0))
    local count = showPreview and maxIcons or histCount

    if count == 0 then
        for i = 1, _lastIconCount do HideIcon(_iconPool[i]) end
        _lastIconCount = 0
        _iconContainer:Hide()
        return
    end

    local iconAlpha = sh.iconOpacity or 1
    local centerRow = sh.iconCenterRow and true or false
    -- The box spans the full row. Linked to another element it holds the live
    -- row, so the linked side stays on that element while the row fills.
    local boxCount = not centerRow and EUI.UnlockAnchorPlaces("EDM_IconHistory", _iconContainer) and count or maxIcons
    local layoutKey = iconSz .. "|" .. gap .. "|" .. dir .. "|" .. boxCount .. "|" .. iconAlpha .. "|" .. tostring(centerRow)
    local layoutChanged = layoutKey ~= _iconLayoutKey
    if layoutChanged then
        _iconLayoutKey = layoutKey
        _iconContainer._layoutCount = boxCount
        PositionIconContainer(boxCount)
    end

    while #_iconPool < ICON_POOL_SIZE do
        _iconPool[#_iconPool + 1] = MakeIcon(_iconStrip)
    end
    -- The whole pool, not just the visible slots: icons that appear later
    -- (more casts) are never re-laid out, so they'd stay unsized.
    if layoutChanged then
        for _, ic in ipairs(_iconPool) do
            ic.frame:SetSize(iconSz, iconSz)
            ic.frame:SetAlpha(iconAlpha)
            ic._fading = nil
        end
    end

    local step = iconSz + gap
    -- Slots laid out: the full row keeps the newest icon on the saved spot,
    -- the live count centers the row.
    local slots = centerRow and count or boxCount
    local animType = sh.iconAnimation or "slide"
    local animate = animType ~= "none" and not layoutChanged and not showPreview
    -- Slide In / Fly In animate only the newest icon; Shift Row moves the
    -- whole row a slot per cast.
    local rowAnim = animType == "row" or animType == "rowfly"
    local flyAnim = animType == "fly" or animType == "rowfly"
    local prevCount = _lastIconCount

    local newCast = histCount > 0 and _history[1].timestamp ~= _lastAnimTimestamp
    if newCast then _lastAnimTimestamp = _history[1].timestamp end
    local shifted = animate and newCast and rowAnim
    -- Slide In / Fly In play on every new cast, preview and layout changes
    -- included.
    local intro = newCast and animType ~= "none" and not rowAnim

    -- The entry that was last in the row has nowhere to go: a ghost copy of it
    -- slides one more slot out while fading away.
    local last = shifted and prevCount > 0 and count <= prevCount and _iconPool[prevCount]
    if last and last.x then
        if not _iconGhost then _iconGhost = MakeIcon(_iconStrip) end
        local g = _iconGhost
        g.frame:SetSize(iconSz, iconSz)
        g.tex:SetTexCoord(iconZoom, 1 - iconZoom, iconZoom, 1 - iconZoom)
        g.tex:SetTexture(last.tex:GetTexture())
        g.tex:SetVertexColor(last.tex:GetVertexColor())
        g.tex:SetAlpha(last.tex:GetAlpha())
        g.frame:Show()
        local gx, gy = SlotOffset(prevCount + 1, slots, dir, step)
        AnimateIcon(g, last.x, last.y, gx, gy, last.frame:GetAlpha(), 0, 1,
            flyAnim and 1.35 or 1, HideIcon)
    end

    -- Walk the row from the end: a shifted icon starts where its entry sat
    -- last frame, which is slot i-1's position before slot i-1 is moved.
    for i = max(count, prevCount), 1, -1 do
        local ic = _iconPool[i]
        if i <= count then
            if ic._cachedZoom ~= iconZoom then
                ic._cachedZoom = iconZoom
                ic.tex:SetTexCoord(iconZoom, 1 - iconZoom, iconZoom, 1 - iconZoom)
            end

            if i <= histCount then
                local entry = _history[i]
                -- Only update texture/color when entry changes
                if ic._cachedEntry ~= entry then
                    ic._cachedEntry = entry
                    if entry.icon then ic.tex:SetTexture(entry.icon) end
                    ic._cachedStatus = nil
                end
                local st = entry.status
                if ic._cachedStatus ~= st then
                    ic._cachedStatus = st
                    if st == "failed" or st == "interrupted" then
                        ic.tex:SetVertexColor(CLR_STOPPED[1], CLR_STOPPED[2], CLR_STOPPED[3], 1)
                    else
                        ic.tex:SetVertexColor(1, 1, 1, 1)
                    end
                    ic.tex:SetAlpha(1)
                end
                if fadeNow then
                    local age = fadeNow - FadeBase(entry)
                    if age > fadeTime then
                        local k = 1 - (age - fadeTime) / FADE_DUR
                        if k < 0 then k = 0 end
                        ic.frame:SetAlpha(iconAlpha * k)
                        ic._fading = true
                    elseif ic._fading then
                        ic.frame:SetAlpha(iconAlpha)
                        ic._fading = nil
                    end
                elseif ic._fading then
                    ic.frame:SetAlpha(iconAlpha)
                    ic._fading = nil
                end
            else
                if not ic._isPreview then
                    ic._isPreview = true
                    ic._cachedEntry = nil
                    local previews = GetPreviewIcons()
                    local pIdx = ((i - 1) % #previews) + 1
                    ic.tex:SetTexture(previews[pIdx])
                    ic.tex:SetVertexColor(1, 1, 1, 1)
                    ic.tex:SetAlpha(0.75)
                end
            end
            if i <= histCount then ic._isPreview = nil end

            local tx, ty = SlotOffset(i, slots, dir, step)
            local wasShown = ic.frame:IsShown()
            ic.frame:Show()
            -- A shifted icon starts from its entry's spot last paint, but only
            -- if that slot was in the row then; a row that grew by 2+ in one
            -- paint (zoning back in) has unplaced slots, which snap.
            local prev = shifted and i > 1 and i - 1 <= prevCount and _iconPool[i - 1]
            if shifted and i == 1 then
                if flyAnim then
                    AnimateIcon(ic, tx, ty, tx, ty, 0, iconAlpha, 1.35)
                else
                    local sx, sy = SlotOffset(0, slots, dir, step)
                    AnimateIcon(ic, sx, sy, tx, ty, 0, iconAlpha)
                end
            elseif prev and prev.x then
                AnimateIcon(ic, prev.x, prev.y, tx, ty)
            elseif intro and i == 1 then
                local sx, sy = tx, ty
                if not flyAnim then
                    local zx, zy = SlotOffset(0, slots, dir, step)
                    sx = tx + (zx - tx) / step * ANIM_SLIDE_PX
                    sy = ty + (zy - ty) / step * ANIM_SLIDE_PX
                end
                AnimateIcon(ic, sx, sy, tx, ty, iconAlpha * 0.5, iconAlpha, flyAnim and 1.35 or nil)
            elseif rowAnim and animate and wasShown and ic.x and (ic.tx ~= tx or ic.ty ~= ty) then
                AnimateIcon(ic, ic.x, ic.y, tx, ty)
            elseif ic.tx ~= tx or ic.ty ~= ty or (ic.anim and layoutChanged) then
                SnapIcon(ic, tx, ty)
            end
        else
            HideIcon(ic)
        end
    end
    _lastIconCount = count

    _iconStrip:Show()
    _iconContainer:Show()
end

-- First-class Unlock Mode element.  The frame spans every configured icon in
-- preview mode, giving the strip the same labeled placement box as Combat Timer.
ns.MakeIconHistoryUnlockElement = function(MK)
    local function UnlockGeometry()
        return IconStripGeometry(DB().iconCount or 5)
    end
    return MK({
        key   = "EDM_IconHistory",
        label = "Icon History",
        group = "Damage Meters",
        order = 657,
        noResize = true,
        noAnchorTarget = true,
        -- Self-positioning: noInitHook delegates both the login apply and every
        -- resize re-apply to applyPos below, which converts the legacy
        -- newest-icon TOPLEFT in iconPos (PositionIconContainer).
        noInitHook = true,
        getFrame = function() return _iconContainer end,
        getSize = function()
            local _, _, _, width, height = UnlockGeometry()
            return width, height
        end,
        isHidden = function() return not DB().iconEnabled end,
        savePos = function(_, point, relPoint, x, y)
            -- Unlock Mode stores registered elements as CENTER/CENTER offsets.
            -- Convert that full-container center back to the legacy first-icon
            -- TOPLEFT convention so old profiles and Shift-drag keep agreeing.
            local iconSz, _, dir, width, height = UnlockGeometry()
            local centerX = UIParent:GetWidth() * 0.5 + (x or 0)
            local centerY = UIParent:GetHeight() * 0.5 + (y or 0)
            local firstLeft = centerX - width * 0.5
            local firstTop = centerY + height * 0.5
            if dir == "LEFT" then firstLeft = firstLeft + width - iconSz end
            if dir == "UP" then firstTop = firstTop - height + iconSz end
            DB().iconPos = { x = firstLeft, y = firstTop }
        end,
        loadPos = function()
            local pos = DB().iconPos
            local iconSz, _, dir, width, height = UnlockGeometry()
            local firstLeft = pos and pos.x or (UIParent:GetWidth() * 0.5 - iconSz * 0.5)
            local firstTop = pos and pos.y or (UIParent:GetHeight() * 0.5 + iconSz * 0.5)
            local left = firstLeft - (dir == "LEFT" and (width - iconSz) or 0)
            local top = firstTop + (dir == "UP" and (height - iconSz) or 0)
            return {
                point = "CENTER", relPoint = "CENTER",
                x = left + width * 0.5 - UIParent:GetWidth() * 0.5,
                y = top - height * 0.5 - UIParent:GetHeight() * 0.5,
            }
        end,
        clearPos = function() DB().iconPos = nil end,
        applyPos = function()
            PositionIconContainer((EUI._unlockActive and DB().iconCount) or _iconContainer and _iconContainer._layoutCount)
        end,
    })
end

-- Compare Profiles (EUI_Profiles_Compare.lua): the strip of the profile in use.
-- DB() keeps the active profile's table and fills it with the defaults, so for
-- this one read it answers from the profile in use and writes nothing.
function ns.CompareIconHistory()
    local sh, keep = ns.EDM.DB().spellHistory or {}, _shDB
    if not sh.iconEnabled then return { key = "EDM_IconHistory", off = true } end
    _shDB = setmetatable({}, { __index = function(_, k)
        local v = sh[k]
        if v == nil then v = SH_DEFAULTS[k] end
        return v
    end })
    local ok, e = pcall(function()
        local el = ns.MakeIconHistoryUnlockElement(EUI.MakeUnlockElement)
        local w, h = el.getSize()
        local p = el.loadPosition()
        return { key = el.key, label = el.label, w = w, h = h, own = true,
            point = p.point, relPoint = p.relPoint, x = p.x, y = p.y }
    end)
    _shDB = keep
    return ok and e or nil
end

-------------------------------------------------------------------------------
--  BAR WINDOW  (standalone, matches DM window styling)
-------------------------------------------------------------------------------
local _barWin
local _barPool = {}
local _barScroll = 0
local _barFontCache = ""  -- tracks font changes to avoid per-bar SetFont calls
local _barLayoutCache = "" -- tracks layout changes (barH, spacing, texture)
local _barColorCache = {} -- tracks the row colors last painted (text r/g/b, fill r/g/b, fill alpha)
local _lastBarVisible = 0 -- tracks visible bar count for minimal loop

local function MakeHistoryBar(parent)
    local bar = {}
    bar.row = CreateFrame("Frame", nil, parent)
    bar.row:SetHeight(18)

    -- Icon anchored to row left; fill starts right of icon
    bar.icon = bar.row:CreateTexture(nil, "OVERLAY")
    bar.icon:SetSize(18, 18)
    bar.icon:SetPoint("LEFT", bar.row, "LEFT", 0, 0)
    local z = DB().iconZoom or 0.08
    bar.icon:SetTexCoord(z, 1 - z, z, 1 - z)

    bar.fill = CreateFrame("StatusBar", nil, bar.row)
    bar.fill:SetPoint("TOPLEFT", bar.icon, "TOPRIGHT", 0, 0)
    bar.fill:SetPoint("BOTTOMRIGHT", bar.row, "BOTTOMRIGHT", 0, 0)
    bar.fill:SetMinMaxValues(0, 1)
    bar.fill:SetValue(1)
    bar.fill:SetStatusBarTexture(BAR_TEX)
    -- Blizzard Style: the same track and edge as the meter's own rows
    -- (Classic WoW UI rows stay plain).
    if ns.DMStyle() == "blizzard" then
        bar._bg = bar.row:CreateTexture(nil, "BACKGROUND")
        ns.DMApplyBlizzBarBg(bar)
    end

    local tf = CreateFrame("Frame", nil, bar.fill)
    tf:SetAllPoints(bar.fill)
    tf:SetFrameLevel(bar.fill:GetFrameLevel() + 2)

    local sh = DB()
    local fs = sh.textSize or 11

    bar.label = tf:CreateFontString(nil, "OVERLAY")
    bar.label:SetPoint("LEFT", bar.icon, "RIGHT", 4, 0)
    bar.label:SetJustifyH("LEFT")
    bar.label:SetWordWrap(false)
    SetFont(bar.label, fs)

    bar.rightText = tf:CreateFontString(nil, "OVERLAY")
    bar.rightText:SetPoint("RIGHT", tf, "RIGHT", -3, 0)
    bar.rightText:SetJustifyH("RIGHT")
    bar.rightText:SetWordWrap(false)
    SetFont(bar.rightText, fs)

    bar.label:SetPoint("RIGHT", bar.rightText, "LEFT", -4, 0)

    bar.row:Hide()
    return bar
end

local MEDIA       = "Interface\\AddOns\\EllesmereUIDamageMeters\\Media\\"
local RESIZE_ICON = "Interface\\AddOns\\EllesmereUI\\media\\icons\\resize_element.png"
local MIN_W, MIN_H = 150, 80

local function BuildBarWindow()
    local sh = DB()
    local dmCfg = ns.EDM.DB()
    if not sh.barEnabled or ShouldHide(sh.barHideInDungeon, sh.barHideInRaid, sh.barHideInDelve, sh.barHideInPvP, sh.barHideOutOfInstance) then
        if _barWin then _barWin:Hide() end
        return
    end

    if not _barWin then
        local frame = CreateFrame("Frame", "EllesmereUIDMBarHistory", UIParent)
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:SetFrameStrata("MEDIUM")
        frame:EnableMouse(false)
        frame._visSlots = 1
        frame._locked = sh.barLocked or false
        frame._isHovered = false
        _barWin = frame
        -- A cast already underway animates the moment the window shows
        -- (instance rules, hotkey, options, Alt-Z). Starts hidden so the
        -- first Show below runs it too.
        frame:SetScript("OnShow", function()
            if next(_pendingCasts) then StartCastAnim(true) end
        end)
        frame:Hide()

        frame._bg = frame:CreateTexture(nil, "BACKGROUND")
        frame._bg:SetAllPoints()

        -- Header (inside the classic box's line; flush on every other look)
        local ci = ns.DMClassicInset()
        -- (Its fixed 22, plus the Forever header band's rail under the variant.)
        local hdr = CreateFrame("Frame", nil, frame)
        hdr:SetHeight(22 + ns.DMFvRail(22))
        hdr:SetPoint("TOPLEFT", frame, "TOPLEFT", ci, -ci); hdr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -ci, -ci)
        hdr:SetFrameLevel(frame:GetFrameLevel() + 5)
        hdr:EnableMouse(true)
        frame._hdr = hdr

        local hdrBg = hdr:CreateTexture(nil, "BACKGROUND")
        hdrBg:SetAllPoints()
        frame._hdrBg = hdrBg

        local title = hdr:CreateFontString(nil, "OVERLAY")
        title:SetPoint("LEFT", hdr, "LEFT", 6, ns.DMHdrLift(22))
        SetFont(title, 11)
        title:SetText(EllesmereUI.L("Spell History"))
        frame._title = title

        -- Header icons (right-aligned, matching DM window style)
        local ICON_A = 0.4
        local ICON_HA = 0.9
        -- Size and gap follow the style (the main window's rule at its
        -- fixed 22 base): ns.DMHdrIconSize / ns.DMHdrIconPad.
        local btnSize = ns.DMHdrIconSize(nil)
        local btnPad = ns.DMHdrIconPad()

        -- artKey: the header key whose stock-style art replaces the glyph
        -- under a stock style (ns.DM_HDR_ART); the glyph stays where none exists.
        local function MakeHdrBtn(texFile, xOff, tooltip, onClick, artKey)
            local btn = CreateFrame("Button", nil, hdr)
            btn:SetSize(btnSize, btnSize)
            btn:SetPoint("RIGHT", hdr, "RIGHT", xOff, ns.DMHdrLift(22))
            btn:SetFrameLevel(hdr:GetFrameLevel() + 2)
            local icon = btn:CreateTexture(nil, "ARTWORK")
            icon:SetAllPoints()
            btn._hdrIcon = icon
            if not ns.DMPaintHdrArt(icon, artKey) then
                icon:SetTexture(texFile)
                icon:SetDesaturated(true)
                icon:SetVertexColor(1, 1, 1, ICON_A)
            end
            btn:SetScript("OnEnter", function()
                if not ns.DMHdrHover(icon, true) then icon:SetVertexColor(1, 1, 1, ICON_HA) end
                EUI.ShowWidgetTooltip(btn, tooltip)
            end)
            btn:SetScript("OnLeave", function()
                if not ns.DMHdrHover(icon, false) then icon:SetVertexColor(1, 1, 1, ICON_A) end
                EUI.HideWidgetTooltip()
            end)
            btn:SetScript("OnClick", function()
                EUI.HideWidgetTooltip()
                onClick(btn)
            end)
            btn._icon = icon
            return btn
        end

        -- Btn 1 (rightmost): Settings
        MakeHdrBtn(MEDIA .. "dm_settings.png", -(btnPad + 2), "Settings", function()
            -- Folded to the mini window: fall through to ShowModule, which unfolds it.
            if ns._optionsOpen and not EUI._panelCollapsed then
                EUI:Hide()
                return
            end
            if EUI.ShowModule then
                EUI:ShowModule("EllesmereUIDamageMeters")
                C_Timer.After(0, function()
                    -- An override editing session keeps Damage Meters locked: another module stays open.
                    if EUI:GetActiveModule() == "EllesmereUIDamageMeters" then
                        EUI:SelectPage("Spell History")
                    end
                end)
            end
        end, "settings")

        -- Btn 2: Lock/Unlock
        local lockBtnHdr = MakeHdrBtn(
            frame._locked and (MEDIA .. "dm_locked_top.png") or (MEDIA .. "dm_unlock_top.png"),
            -(btnSize + btnPad * 2 + 2), frame._locked and "Locked" or "Unlocked",
            function()
                frame._locked = not frame._locked
                DB().barLocked = frame._locked
                local ic = frame._lockBtn._icon
                if not ns.DMPaintHdrArt(ic, frame._locked and "locked" or "unlocked") then
                    ic:SetTexture(frame._locked and (MEDIA .. "dm_locked_top.png") or (MEDIA .. "dm_unlock_top.png"))
                end
            end,
            frame._locked and "locked" or "unlocked"
        )
        frame._lockBtn = lockBtnHdr
        lockBtnHdr:SetScript("OnEnter", function()
            if not ns.DMHdrHover(lockBtnHdr._icon, true) then lockBtnHdr._icon:SetVertexColor(1, 1, 1, ICON_HA) end
            EUI.ShowWidgetTooltip(lockBtnHdr, frame._locked and "Locked" or "Unlocked")
        end)

        -- Btn 3: Resize (width drag)
        local resizeBtnHdr = MakeHdrBtn(MEDIA .. "dm_width_resize.png", -(btnSize * 2 + btnPad * 3 + 2), "Resize Width", function() end, "resize")
        -- Override: drag to resize width
        local resizeStartX, resizeStartW
        local resizeFrame = CreateFrame("Frame")
        resizeFrame:Hide()
        local function StopResize()
            frame._resizing = false
            resizeFrame:Hide()
            DB().barWidth = floor(frame:GetWidth() + 0.5)
        end
        resizeFrame:SetScript("OnUpdate", function()
            if not frame._resizing then return end
            -- A grip hidden mid-drag (hotkey, visibility rules) gets no OnMouseUp.
            if not IsMouseButtonDown("LeftButton") then StopResize(); return end
            local cx = GetCursorPosition()
            local es = frame:GetEffectiveScale()
            frame:SetWidth(max(MIN_W, resizeStartW + (cx / es - resizeStartX)))
        end)
        resizeBtnHdr:SetScript("OnMouseDown", function(_, btn)
            if btn ~= "LeftButton" or frame._locked then return end
            local left, top = frame:GetLeft(), frame:GetTop()
            if left and top then
                frame:ClearAllPoints()
                frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
            end
            local cx = GetCursorPosition()
            resizeStartX = cx / frame:GetEffectiveScale()
            resizeStartW = frame:GetWidth()
            frame._resizing = true
            resizeFrame:Show()
        end)
        resizeBtnHdr:SetScript("OnMouseUp", function(_, btn)
            if btn ~= "LeftButton" or not frame._resizing then return end
            StopResize()
        end)

        -- Header drag
        hdr:SetScript("OnMouseDown", function(_, btn)
            if btn == "LeftButton" and not frame._locked then frame:StartMoving() end
        end)
        hdr:SetScript("OnMouseUp", function()
            frame:StopMovingOrSizing()
            local l, t = frame:GetLeft(), frame:GetTop()
            if l and t then DB().barPos = { x = l, y = t } end
        end)

        -- Content (click-through, mouse wheel only)
        local content = CreateFrame("Frame", nil, frame)
        content:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, 0)
        content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        content:EnableMouse(false)
        frame._content = content

        content:EnableMouseWheel(true)
        content:SetScript("OnMouseWheel", function(_, delta)
            -- Rows stop at Max Bars, so the scroll range does too.
            local maxS = max(0, min(#_history, DB().maxBars or 5) - (frame._visSlots or 1))
            local new = max(0, min(_barScroll - delta, maxS))
            if new == _barScroll then return end -- a notch that moves nothing redraws nothing
            _barScroll = new
            RefreshBarWindow()
        end)

        -- The rows follow a live accent change.
        EUI.RegAccent({ type = "callback", fn = RefreshBarWindow })
    end

    -- Apply styling (bg from spell history settings, header from DM settings;
    -- the classic header shade follows this window's own color)
    ns.DMPaintWindowBg(_barWin._bg, sh.bgR or 0, sh.bgG or 0, sh.bgB or 0, sh.bgAlpha or 0.25, true)

    local hc = dmCfg.hdrBgColor
    local hR, hG, hB = hc and hc.r or 0x1B/255, hc and hc.g or 0x1B/255, hc and hc.b or 0x1B/255
    ns.DMPaintHeaderBg(_barWin._hdrBg, hR, hG, hB, dmCfg.hdrBgAlpha or 1, sh.bgR or 0, sh.bgG or 0, sh.bgB or 0)

    local tR, tG, tB
    if dmCfg.hdrTextUseAccent ~= false then tR, tG, tB = ns.DMTitleRGB()
    else local tc = dmCfg.hdrTextColor; tR = tc and tc.r or 1; tG = tc and tc.g or 1; tB = tc and tc.b or 1 end
    _barWin._title:SetTextColor(tR, tG, tB, 1)

    -- Hide/show top bar
    local hideTop = sh.hideTopBar
    local ci = ns.DMClassicInset()
    if hideTop then _barWin._hdr:Hide() else _barWin._hdr:Show() end
    _barWin._content:ClearAllPoints()
    if hideTop then
        _barWin._content:SetPoint("TOPLEFT", _barWin, "TOPLEFT", ci, -ci)
    else
        _barWin._content:SetPoint("TOPLEFT", _barWin._hdr, "BOTTOMLEFT", 0, 0)
    end
    _barWin._content:SetPoint("BOTTOMRIGHT", _barWin, "BOTTOMRIGHT", -ci, ci)

    -- Size: width from DB, height auto-calculated from maxBars (plus the
    -- classic box's inset above and below)
    local hdrH = hideTop and 0 or (22 + ns.DMFvRail(22))
    local maxBars = sh.maxBars or 5
    local _, _, stride = ns._RowMetrics(sh.shBarHeight or 18, dmCfg.barSpacing or 2, _barWin:GetEffectiveScale())
    local autoH = hdrH + maxBars * stride + ci * 2
    _barWin:SetSize(sh.barWidth or 300, autoH)
    _barWin._locked = sh.barLocked or false
    local pos = sh.barPos
    if pos and pos.x and pos.y then
        _barWin:ClearAllPoints()
        _barWin:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    elseif not _barWin._positioned then
        _barWin:ClearAllPoints()
        _barWin:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        _barWin._positioned = true
    end

    while #_barPool < BAR_POOL_SIZE do
        _barPool[#_barPool + 1] = MakeHistoryBar(_barWin._content)
    end

    _barWin:Show()
    RefreshBarWindow()
end

RefreshBarWindow = function()
    if not _barWin or not _barWin:IsShown() then return end

    local dmCfg = ns.EDM.DB()
    local sh = DB()
    local barH, barSp, stride = ns._RowMetrics(sh.shBarHeight or 18, dmCfg.barSpacing or 2, _barWin:GetEffectiveScale())
    local texPath = GetBarTexturePath()
    local fontSize = sh.textSize or 11
    local content = _barWin._content
    local frameH = content:GetHeight()
    local visSlots = max(1, floor(frameH / stride + 0.5))
    _barWin._visSlots = visSlots

    -- Text color from spell history settings
    local txR, txG, txB
    if sh.textColorUseAccent then txR, txG, txB = GetAccentRGB()
    else local tc = sh.textColor; txR = tc and tc.r or 1; txG = tc and tc.g or 1; txB = tc and tc.b or 1 end

    -- Re-apply fonts to ALL pool bars when settings change (not just visible ones)
    local fontKey = fontSize .. "|" .. EUI.GetFontPath("damageMeters") .. "|" .. EUI.GetFontOutlineFlag("damageMeters")
    local fontChanged = (fontKey ~= _barFontCache)
    if fontChanged then
        _barFontCache = fontKey
        for fi = 1, #_barPool do
            SetFont(_barPool[fi].label, fontSize)
            SetFont(_barPool[fi].rightText, fontSize)
        end
    end

    -- Precompute normal bar color outside loop (OutcomeColor calls DB per bar)
    local nR, nG, nB = OutcomeColor("success")
    local barAlpha = sh.barOpacity or 1
    local stR, stG, stB = CLR_STOPPED[1], CLR_STOPPED[2], CLR_STOPPED[3]

    local total = min(#_history, sh.maxBars or 5)
    -- The draw loop owns the scroll range: an offset left from an older window
    -- height (Spacing changed with the options open) comes back into it here.
    if _barScroll > max(0, total - visSlots) then _barScroll = max(0, total - visSlots) end
    local loopEnd = max(visSlots, _lastBarVisible)
    local barIconZoom = sh.iconZoom or 0.08

    -- Layout key: only rebuild positions/sizes when settings change
    local layoutKey = barH .. "|" .. barSp .. "|" .. texPath
    local layoutChanged = (layoutKey ~= _barLayoutCache)
    if layoutChanged then _barLayoutCache = layoutKey end

    -- Row colors: repaint the shown rows only when a color setting changes
    local cc = _barColorCache
    local colorsChanged = cc[1] ~= txR or cc[2] ~= txG or cc[3] ~= txB
        or cc[4] ~= nR or cc[5] ~= nG or cc[6] ~= nB or cc[7] ~= barAlpha
    if colorsChanged then
        cc[1], cc[2], cc[3], cc[4], cc[5], cc[6], cc[7] = txR, txG, txB, nR, nG, nB, barAlpha
    end

    for i = 1, loopEnd do
        local bar = _barPool[i]
        if not bar then break end
        local idx = _barScroll + i
        if i <= visSlots and idx <= total then
            local entry = _history[idx]

            if bar._cachedZoom ~= barIconZoom then
                bar._cachedZoom = barIconZoom
                bar.icon:SetTexCoord(barIconZoom, 1 - barIconZoom, barIconZoom, 1 - barIconZoom)
            end

            -- Layout: only on settings change or slot reuse
            if layoutChanged or bar._cachedSlot ~= i then
                bar._cachedSlot = i
                local y = -(i - 1) * stride
                bar.row:ClearAllPoints()
                bar.row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
                bar.row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
                bar.row:SetHeight(barH)
                bar.fill:SetStatusBarTexture(texPath)
                -- Blizzard Style: the stock bevel over the user's texture
                -- (none under Classic WoW UI).
                if ns.DMStyle() == "blizzard" then ns.DMApplyBlizzFill(bar.fill) end
                bar.icon:SetSize(barH, barH)
                bar._cachedEntry = nil -- force content rebuild
            end

            -- Content: only when entry changes
            if bar._cachedEntry ~= entry then
                bar._cachedEntry = entry
                if entry.icon then bar.icon:SetTexture(entry.icon); bar.icon:Show()
                else bar.icon:Hide() end
                bar.label:SetText(entry.spellName or "?")
                bar._cachedStatus = nil -- force color/fill rebuild
                bar._cachedFillDone = nil -- force fill value reset
            end

            -- Bar color: update when the status or a color setting changes
            local status = entry.status
            if colorsChanged or bar._cachedStatus ~= status then
                bar._cachedStatus = status
                local cr, cg, cb
                if status == "failed" or status == "interrupted" then
                    cr, cg, cb = stR, stG, stB
                else
                    cr, cg, cb = nR, nG, nB
                end
                bar.fill:SetStatusBarColor(cr, cg, cb, barAlpha)
            end

            -- Fill value: always set for active casts, once for finished
            if entry.fillProgress then
                bar.fill:SetValue(entry.fillProgress)
            elseif status == "casting" or status == "channeling" then
                local now = GetTime()
                local dur = entry.endTime - entry.startTime
                if dur > 0 then
                    local progress = status == "channeling"
                        and (entry.endTime - now) / dur
                        or  (now - entry.startTime) / dur
                    bar.fill:SetValue(min(max(progress, 0), 1))
                else
                    bar.fill:SetValue(1)
                end
            elseif not bar._cachedFillDone then
                bar._cachedFillDone = true
                bar.fill:SetValue(1)
            end

            -- Text color: only on settings change
            if layoutChanged or colorsChanged or not bar._cachedTxColor then
                bar._cachedTxColor = true
                bar.label:SetTextColor(txR, txG, txB, 1)
                bar.rightText:SetTextColor(txR, txG, txB, 1)
            end

            bar.rightText:SetText(BuildRightText(entry))
            bar.row:Show()
        else
            if bar then
                bar.row:Hide()
                bar._cachedSlot = nil; bar._cachedEntry = nil; bar._cachedStatus = nil
                bar._cachedFillDone = nil; bar._cachedTxColor = nil
            end
        end
    end
    _lastBarVisible = visSlots
end
ns.RefreshBarHistoryRows = RefreshBarWindow

-------------------------------------------------------------------------------
--  Active-cast fill animation
--  Only runs while there are pending (in-progress) casts to animate and the
--  bar window is visible.  Stops itself when all casts resolve or the window
--  hides; the window's OnShow restarts it.  Zero cost when idle or hidden.
-------------------------------------------------------------------------------
-- Lightweight per-frame updater: only touches fill values + right text on
-- bars with active casts.  Full RefreshBarWindow runs on PushEntry/Finish.
local _castAnimFrame = CreateFrame("Frame")
_castAnimFrame:Hide()
_castAnimFrame:SetScript("OnUpdate", function(self)
    if not next(_pendingCasts) then self:Hide(); return end
    if not _barWin or not _barWin:IsVisible() then self:Hide(); return end
    local now = GetTime()
    local visSlots = _barWin._visSlots or 5
    local scroll = _barScroll or 0
    for i = 1, min(visSlots, BAR_POOL_SIZE) do
        local idx = scroll + i
        local entry = _history[idx]
        if not entry then break end
        local status = entry.status
        if status == "casting" or status == "channeling" then
            local bar = _barPool[i]
            if bar and bar.row:IsShown() then
                local dur = entry.endTime - entry.startTime
                if dur > 0 then
                    local progress = status == "channeling"
                        and (entry.endTime - now) / dur
                        or  (now - entry.startTime) / dur
                    bar.fill:SetValue(min(max(progress, 0), 1))
                end
                bar.rightText:SetText(BuildRightText(entry))
            end
        end
    end
end)

-- onShow: called from the bar window's OnShow, which already means it is visible.
StartCastAnim = function(onShow)
    if onShow or (_barWin and _barWin:IsVisible()) then _castAnimFrame:Show() end
end
local function StopCastAnim()  _castAnimFrame:Hide() end

-------------------------------------------------------------------------------
--  Public API
-------------------------------------------------------------------------------
function ns.ApplySpellHistory()
    local sh = DB()
    local active = sh.iconEnabled or sh.barEnabled

    -- Dynamic event registration: zero overhead when disabled
    if active then RegisterEvents() else UnregisterEvents(); StopCastAnim() end

    if sh.iconEnabled then BuildIconStrip()
    elseif _iconContainer then _iconContainer:Hide() end

    if sh.barEnabled then BuildBarWindow()
    elseif _barWin then _barWin:Hide() end

    -- Keep disabled cost at zero: only subscribe to unlock transitions while
    -- Icon History itself is enabled.
    if sh.iconEnabled and not ns._iconUnlockListenerRegistered and EUI.RegisterUnlockModeListener then
        ns._iconUnlockListenerRegistered = true
        local function OnUnlock()
            if DB().iconEnabled then BuildIconStrip() end
        end
        EUI:RegisterUnlockModeListener("EDM_IconHistory", OnUnlock, OnUnlock)
    elseif not sh.iconEnabled and ns._iconUnlockListenerRegistered and EUI.UnregisterUnlockModeListener then
        EUI:UnregisterUnlockModeListener("EDM_IconHistory")
        ns._iconUnlockListenerRegistered = nil
    end
end

function ns.RefreshSpellHistoryProfile()
    _shDB = nil
    _iconLayoutKey = ""
    ns.ApplySpellHistory()
end

-------------------------------------------------------------------------------
--  Init (deferred to PLAYER_LOGIN so DM DB is ready)
-------------------------------------------------------------------------------
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    C_Timer.After(0.1, function()
        _shDB = nil  -- force defaults merge on first access
        ns.ApplySpellHistory()
    end)
end)

-- Re-evaluate visibility when entering/leaving instances; refresh preview on spec change
local zoneFrame = CreateFrame("Frame")
zoneFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
zoneFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
zoneFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
zoneFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_SPECIALIZATION_CHANGED" then _previewIcons = nil end
    if ns.ApplySpellHistory then ns.ApplySpellHistory() end
end)
