if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Loadouts.lua  --  Loadout Manager
--  Equips an Equipment Manager gear set and loads a talent loadout as you
--  enter an activity. A loadout is a gear set, a talent loadout or both, and
--  the places it applies to. Retail saves loadouts and picks one per place.
--  WoW Forever keeps one per activity and spec group.
--  Engine only: its tab on the AuraBuff Reminders page
--  (EUI_AuraBuffReminders_Loadouts_Options.lua) drives it through
--  ns.Loadouts. It runs on its own switch and shares nothing with the
--  reminders but the addon (it was a module of its own until 2026-11-17).
-------------------------------------------------------------------------------

local _, ns = ...
-- The addon whose page holds the tab, and the tab.
local ADDON_NAME = "EllesmereUIAuraBuffReminders"
local PAGE_NAME = "Loadout Manager"
local API = {}
ns.Loadouts = API
local Rules = ns.LoadoutRules
-- The options addon reaches it as LM.Saved.
API.Saved = ns.SavedLoadouts

-- Both frames are born here, and both stay inert while the Loadout Manager is
-- off: the event frame registers events only for live automation, a pending
-- swap or the open tab, and the combat queue only while it holds a swap.
local CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))
local eventFrame = CreateFrame("Frame")
-- WoW Forever runs the talent channel on its dual spec (see "WoW Forever: dual spec").
local IS_FOREVER = EllesmereUI.IS_FOREVER and true or false

-- Chat colors follow the live EllesmereUI accent.
local function AC() return EllesmereUI.HexColor(EllesmereUI.GetAccentColor()) end
local ERR = EllesmereUI.COLOR_CODES.BAD
local function Hi(text) return AC() .. tostring(text) .. "|r" end
local function Bad(text) return ERR .. tostring(text) .. "|r" end
local NO_ENTRIES = {} -- read-only stand-in for a missing table in a loop

-- The GENERAL section's settings are account-wide (owner 2026-11-17), in
-- EllesmereUIDB.loadoutManager: read through Gen, written through SetGen.
local GENERAL_DEFAULTS = {
    -- Off until the user opts in; switching it on is what registers events.
    enabled = false,
    gearEnabled = true,
    talentEnabled = true,
    announce = true,
    queueInCombat = true,
    specSwap = true,     -- re-run swaps when your specialization changes inside an instance
    specWarning = true,  -- the DON'T MOVE panel while a talent loadout loads
    askBeforeSwap = false, -- a Yes / No prompt before every automatic swap (the Auto-Swap dropdown)
    -- These only act while `enabled` is on, so they can default on.
    gearFollowsTalents = true, -- equips a talent loadout's gear set once it becomes active (retail)
    runesFollowTalents = true, -- puts its saved Omnium Folio runes back too (retail)
    saveButton = true, -- the talent screen's Save / Update Loadout button (retail)
}

-- The Auto-Swap dropdown is a view over three of them: { gearEnabled,
-- talentEnabled, askBeforeSwap }. Ask Before Swap swaps both, after a Yes.
local SWAP_MODES = {
    ask    = { true, true, true },
    gear   = { true, false, false },
    talent = { false, true, false },
    both   = { true, true, false },
}

-- The activities a loadout applies to (owner 2026-11-17). Every place is one
-- activity at most (ActivityFor); a place that is none swaps nothing.
-- Retail: each of the season's Mythic+ dungeons on Mythic and in keys
-- ("d:<instanceID>"), this season's raids ("raid", or for one boss
-- "rb:<instanceID>:<encounterID>"), every other raid, each arena
-- ("a:<instanceID>") and battleground ("b:<instanceID>") of
-- the Talent Reminders zone list, Timewalking, Delves and the open world. A
-- Normal or Heroic run of a season dungeon, the other dungeons and the
-- scenarios are none. WoW Forever: dungeons, raids, battlegrounds, the open
-- world and Riding (gear only: worn while mounted in the open world).
-- Labels are the tab's English text; L() translates them.
local ACTIVITY_LABELS = {
    raidold = "Old Raids",
    -- Talent Reminders' names for the season's raids. The Loadout
    -- Manager uses "raid".
    raidm = "Raid (Mythic)", raidn = "Raid (Non-Mythic)",
    tw = "Timewalking", delve = "Delves", pvp = "Battlegrounds",
    world = "Open World", dungeon = "Dungeons", riding = "Riding",
    -- Covers this season's raids on retail and every raid on WoW
    -- Forever.
    raid = IS_FOREVER and "Raids" or "All Raids",
    -- The categories' Default rows (retail).
    ["def:d"] = "Mythic+ Dungeons Default", ["def:a"] = "Arenas Default",
    ["def:b"] = "Battlegrounds Default",
}
-- WoW Forever's activities in the tab's order (retail's tab lists its own
-- groups: the season's dungeons, the raids, the arenas and battlegrounds, then
-- the rest).
local ACTIVITY_ORDER = { "dungeon", "raid", "pvp", "world", "riding" }

local UpdateRequestEvents -- forward: the event gating near the end
local TryEquipSet, TryLoadTalentLoadout, VerifyEquippedSet, CheckTalentCompletion
local RetryRequest, FinishRequest, CancelRequests, RequestIsCurrent
local HideSpecChangeWarning

-- One request per channel. Deferred event work keeps the request identity,
-- so an older operation cannot apply after another selection, reset, or
-- context.
local requests = {}
local REQUEST_KINDS = { "gear", "talent" }
local lastTalentRequest
local MAX_SWAP_RETRIES = 10
local autoCheckSerial = 0
-- The place (an instance on a difficulty, or the open world) and the spec
-- automation last saw: a new place is an entry, a new spec a spec change.
local lastPlaceKey, lastSpecID
-- raidPick is the loadout a raid stands for after a choice in the picker,
-- and raidDismissed is Not now. Both hold until the next kill, a new place,
-- a spec change or an edit.
local RB = ns.RaidBosses
local raidPick, raidDismissed
-- The open swap prompt's handle (ns.LoadoutPrompt), if any.
local swapPrompt
local function CloseSwapPrompt()
    if not swapPrompt then return end
    local handle = swapPrompt
    swapPrompt = nil
    ns.LoadoutPrompt.Close(handle)
end
-- WoW Forever's Riding set (see RidingSetNow): on since you mounted, and the
-- set worn before it. A swap back that waits carries them (request.fromRiding).
local ridingOn, ridingReturn
-- The Riding set's ID, how it stands (RidingStillOn), and the ID of the last set
-- put on during the ride, by us or by hand. ridingBase: how many of its pieces were on
-- already at the mount, where those were all you carry of it (RidingWhole).
local ridingID, ridingWorn, lastSetID, ridingBase
-- True while the tab is on screen (API.SetPageShown).
local pageShown = false

-- The loadouts are this character's own, in the character roster's
-- "loadouts" field (EllesmereUI.CharData; never exported): { [bucket] = {
-- { gear = set name, talent = stored loadout, acts = { [activity] = true } },
-- ... } }. A bucket is a retail spec ID, or on WoW Forever a spec group
-- (-1, -2), with bucket 0 shared by both groups. Reading never creates the
-- field.
local function Store(create) return EllesmereUI.CharData("loadouts", create) end

-- The account-wide GENERAL settings. Reading never creates the table; a
-- setting never changed reads its default.
local function Gen(key)
    local g = EllesmereUIDB and EllesmereUIDB.loadoutManager
    local v = g and g[key]
    if v == nil then return GENERAL_DEFAULTS[key] end
    return v
end
local function SetGen(key, value)
    local g = EllesmereUIDB.loadoutManager
    if type(g) ~= "table" then
        g = {}
        EllesmereUIDB.loadoutManager = g
    end
    g[key] = value
end

-- Automation can act: the Loadout Manager is on with at least one Auto-Swap channel.
local function AutomationLive()
    return (Gen("enabled") and (Gen("gearEnabled") or Gen("talentEnabled"))) and true or false
end

-- EllesmereUI's taint-safe print (it drops lines in raid and PvP combat and
-- during a running key). Announce is for a swap's progress, Print for a
-- problem.
local function ChatLevel() return Rules.ChatLevel(Gen("chatLevel"), Gen("announce")) end
local function Say(msg) EllesmereUI.Print("|cff0cd29fEllesmereUI|r", AC() .. EllesmereUI.L("Loadout Manager") .. ":|r", msg) end
local function Print(msg)
    if Rules.ChatAllowed(ChatLevel(), "warning") then Say(msg) end
end

local function Announce(msg)
    if Rules.ChatAllowed(ChatLevel(), "info") then Say(msg) end
end

-- Coalesce a burst of events into one refresh of the tab, and only while it
-- is on screen.
local refreshScheduled = false
local function FlushRefresh()
    refreshScheduled = false
    -- A value refresh repaints the page's live widgets; a forced rebuild
    -- would orphan any menu open on it.
    if API.OnStateChanged then API.OnStateChanged() end
end
local function RequestRefresh()
    if refreshScheduled or not pageShown then return end
    refreshScheduled = true
    C_Timer.After(0, FlushRefresh)
end

-- -----------------------------------------------------------------------------
-- WoW Forever: dual spec
-- Forever has one specialization per class and no saved loadouts. Its dual
-- spec is two spec groups (the talent window's Primary and Secondary tabs),
-- switched with a cast by C_SpecializationInfo.SetActiveSpecGroup. There the
-- talent channel picks a spec group: each unlocked group is listed as a
-- "loadout" whose configID is the negative group index (stable, never a real
-- config), named after its tab and the tree holding the most points.
-- Each spec group keeps a bucket of its own (-1, -2) and both read the shared
-- bucket 0 (Specializations and buckets, below); a loadout's talents are a
-- spec group. The negative active group still stands for the spec where a
-- place's context is compared, so a group switch re-runs the swaps like a
-- spec change does on retail.
-- -----------------------------------------------------------------------------


local function SpecGroupCount()
    local ok, n = pcall(GetNumSpecGroups)
    return (ok and type(n) == "number" and n > 0) and n or 1
end

local function ActiveSpecGroup()
    local ok, group = pcall(C_SpecializationInfo.GetActiveSpecGroup)
    if ok and type(group) == "number" then return group end
end

-- The tree with the most points in a group's build ("Holy"), or nil, from the
-- shared WoW Forever reader.
local function SpecGroupTopTree(group)
    local build = EllesmereUI.ForeverSpecGroupTalents(group)
    return build and build.lead and build.trees[build.lead].name or nil
end

local function SpecGroupName(group)
    local tab = group == 1 and (DUAL_SPEC_PRIMARY or EllesmereUI.L("Primary")) or (DUAL_SPEC_SECONDARY or EllesmereUI.L("Secondary"))
    local tree = SpecGroupTopTree(group)
    return tree and (tab .. " (" .. tree .. ")") or tab
end

local function SpecGroupOf(loadout)
    local id = loadout and tonumber(loadout.configID)
    if id and id < 0 then return -id end
end

-- The spec info call reports 0, not nil, for a slot with no specialization.
-- WoW Forever: the group switch the module last started ({ group, confirmed }),
-- until it lands or you change places. Its landing ends its own request (the
-- spec is part of a request's context), so the landing is matched here.
local ownSwitch = nil
-- Switch.pending is the spec change Switch started to reach another spec's
-- talent loadout. It ends when a spec lands, its cast fails, the place
-- changes, or combat starts before the cast does.
local Switch = { pending = nil }
-- Gear Follows Talents remembers each spec's last active talent loadout and
-- the spec it last saw (settleSpecID). playerPickedPlace is where the player
-- last chose a loadout themselves, and a place check there asks before
-- undoing it. managerLoad is the talent load this module started last. It
-- outlives its request, so a load that lands late still reads as ours.
Switch.lastActiveBySpec = {}
-- /elm trace prints each step of a Switch. /elm trace copy opens the last of
-- them, with the game events heard in between.
Switch.tracing = false
Switch.traceLog, Switch.TRACE_LINES = {}, 500
function Switch.Trace(request, msg)
    if not Switch.tracing then return end
    if type(request) == "table" and not request.manual then return end
    print("|cff0cd29fELM trace|r " .. tostring(msg))
    Rules.TraceAdd(Switch.traceLog, GetTime(), msg, Switch.TRACE_LINES)
end
-- Only goes to the copy. Chat would drown in these.
function Switch.TraceEvent(event, ...)
    local parts = { "    " .. event }
    for i = 1, math.min(select("#", ...), 4) do
        local v = select(i, ...)
        if issecretvalue(v) then v = "(secret)" elseif type(v) == "table" then v = "(table)" end
        parts[#parts + 1] = tostring(v)
    end
    Rules.TraceAdd(Switch.traceLog, GetTime(), table.concat(parts, "  "), Switch.TRACE_LINES)
end
function Switch.CopyTrace()
    if InCombatLockdown() then
        EllesmereUI.PrintError(EllesmereUI.L("Cannot open this during combat."))
        return
    end
    local text = Rules.TraceText(Switch.traceLog)
    if not text then
        EllesmereUI.PrintError(EllesmereUI.L("Nothing traced yet. Type /elm trace, switch loadouts, then /elm trace copy."))
        return
    end
    local version, build = GetBuildInfo()
    local addon = C_AddOns.GetAddOnMetadata("EllesmereUI", "Version")
    EllesmereUI:ShowCopyPopup(EllesmereUI.L("Loadout Manager Trace"), EllesmereUI.L("Press Ctrl+C to copy"),
        ("Loadout Manager trace, EllesmereUI %s, WoW %s (%s)\n%s"):format(tostring(addon), tostring(version),
            tostring(build), text), { keep = "loadoutTrace" })
end
local function GetCurrentSpecID()
    if IS_FOREVER then
        local group = ActiveSpecGroup()
        return group and -group or nil
    end
    local index = C_SpecializationInfo.GetSpecialization()
    if not index then return nil end
    local specID = C_SpecializationInfo.GetSpecializationInfo(index)
    if specID and specID ~= 0 then return specID end
    return nil
end


-- -----------------------------------------------------------------------------
-- Specializations and buckets
-- A loadout belongs to the spec it was added on: its bucket is the spec ID on
-- retail (nil before the character has a spec). On WoW Forever it is the spec
-- group of its talents, or with gear alone the group it was added on. Bucket
-- 0 there is shared: it holds Riding and the loadouts saved before spec
-- groups had their own (9.8.9), and applies in either group wherever that
-- group holds nothing of its own.
-- -----------------------------------------------------------------------------

local SHARED_BUCKET = 0
local RIDING_ONLY = { riding = true }
local function BucketKey() return GetCurrentSpecID() end
-- WoW Forever: the bucket of a stored talent pick (its spec group), or nil.
local function TalentBucket(talent)
    local id = IS_FOREVER and type(talent) == "table" and tonumber(talent.configID)
    return (id and id < 0) and id or nil
end

-- A bucket's loadouts, read only (an empty stand-in for none).
local function BucketList(key)
    local store = key ~= nil and Store(false)
    local list = store and store[key]
    return type(list) == "table" and list or NO_ENTRIES
end

-- The spec list is fixed for the session: cache the first non-empty result
-- (it is empty until spec info loads).
local specListCache = nil
local function GetSpecList()
    if IS_FOREVER then
        -- Live: the second group unlocks mid-session and the names follow the build.
        local list = {}
        for group = 1, SpecGroupCount() do list[group] = { id = -group, name = SpecGroupName(group) } end
        return list
    end
    if specListCache then return specListCache end
    local list = {}
    local _, _, classID = UnitClass("player")
    for i = 1, C_SpecializationInfo.GetNumSpecializationsForClassID(classID) or 0 do
        local id, name, _, icon = C_SpecializationInfo.GetSpecializationInfo(i)
        if id and id ~= 0 then list[#list + 1] = { id = id, name = name, icon = icon } end
    end
    if #list > 0 then specListCache = list end
    return list
end

local function SpecName(specID)
    if not specID then return nil end
    local list = GetSpecList()
    for i = 1, #list do
        if list[i].id == specID then return list[i].name end
    end
    return EllesmereUI.Lf("Spec %s", tostring(specID))
end

-- Shown while talents load or Switch changes spec. f.kind is which of the
-- two, so one ending never hides the other's panel.
local warningFrame = nil
HideSpecChangeWarning = function(kind)
    local f = warningFrame
    if f and (kind == nil or f.kind == kind) then f:Hide() end
end

-- The game fills the bar over your cast. A running fill can't be taken back,
-- so without a cast the bar hides.
function Switch.ArmBar(noCast)
    local f = warningFrame
    if not (f and f:IsShown()) then return end
    local duration = not noCast and UnitCastingDuration and UnitCastingDuration("player") or nil
    f.bar:SetShown(duration ~= nil)
    if not duration then return end
    f.bar:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.ElapsedTime)
end

-- noCast means the cast this is for hasn't started yet.
local function ShowSpecChangeWarning(kind, detail, noCast)
    if not Gen("specWarning") then return end
    kind = kind or "talents"
    local f = warningFrame
    if not f then
        local W, H = 380, 96
        f = CreateFrame("Frame", nil, UIParent)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetSize(W, H)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 170)
        f:EnableMouse(false)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.077, 0.068, 0.058, 0.96)
        local bc = EllesmereUI.BORDER_COLOR or { r = 1, g = 1, b = 1 }
        EllesmereUI.MakeRoundedBorder(f, bc.r, bc.g, bc.b, 0.15, bg)

        f.title = f:CreateFontString(nil, "OVERLAY")
        f.title:SetPoint("TOP", f, "TOP", 0, -18)
        f.title:SetWidth(W - 40)
        f.title:SetWordWrap(false)
        f.detail = f:CreateFontString(nil, "OVERLAY")
        f.detail:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
        f.detail:SetWidth(W - 40)
        f.detail:SetWordWrap(false)
        f.subtitle = f:CreateFontString(nil, "OVERLAY")
        f.subtitle:SetPoint("BOTTOM", f, "BOTTOM", 0, 20)
        f.subtitle:SetWidth(W - 40)
        f.subtitle:SetWordWrap(false)

        local track = f:CreateTexture(nil, "ARTWORK")
        track:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 10)
        track:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 10)
        track:SetHeight(3)
        track:SetColorTexture(1, 1, 1, 0.08)
        local bar = CreateFrame("StatusBar", nil, f)
        bar:SetAllPoints(track)
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:SetMinMaxValues(0, 1)
        f.bar = bar

        f:Hide()
        warningFrame = f
    end

    -- Font and accent are read per show, so a change since the last one lands.
    f.kind = kind
    EllesmereUI.ApplyModuleFont(f.title, nil, 18)
    EllesmereUI.ApplyModuleFont(f.detail, nil, 13)
    EllesmereUI.ApplyModuleFont(f.subtitle, nil, 12)
    local ar, ag, ab = EllesmereUI.GetAccentColor()
    local dim = EllesmereUI.TEXT_DIM or { r = 0.6, g = 0.6, b = 0.6, a = 1 }
    f.title:SetTextColor(1, 1, 1, 1)
    f.detail:SetTextColor(dim.r, dim.g, dim.b, dim.a or 1)
    f.subtitle:SetTextColor(ar, ag, ab, 1)
    f.bar:SetStatusBarColor(ar, ag, ab, 0.95)
    f.title:SetText(EllesmereUI.L(kind == "spec" and "Changing Specialization" or "Changing Talents"))
    f.detail:SetText(detail or "")
    f.subtitle:SetText(EllesmereUI.L("Don't move until it finishes."))
    f:Show()
    Switch.ArmBar(noCast)
end

-- A started key reports Mythic Keystone (8), but entries are at Mythic (23)
-- and swaps are locked mid-run. Read 8 as 23: a slot saved mid-run applies on
-- the next entry, and starting the key is not a change of context.
local function AssignmentDifficulty(difficultyID)
    if difficultyID == 8 then return 23 end
    return difficultyID
end

local function InstanceName(instanceID)
    local name = instanceID and GetRealZoneText(instanceID)
    if name and name ~= "" then return name end
    return EllesmereUI.Lf("Instance %s", tostring(instanceID))
end

-- An activity as the tab and the chat lines name it: a dungeon, arena or
-- battleground by its name (the game's, translated), the others by their label.
local function ActivityLabel(key)
    local id = type(key) == "string" and key:match("^[dab]:(%d+)$")
    if id then return InstanceName(tonumber(id)) end
    local place, specID = Rules.SpecPlace(key)
    if place then return ActivityLabel(place) .. " (" .. SpecName(specID) .. ")" end
    local raidID, encounterID = Rules.ParseBossAct(key)
    if raidID then
        return (not IS_FOREVER and RB.BossName(raidID, encounterID)) or EllesmereUI.Lf("Boss %d", encounterID)
    end
    return EllesmereUI.L(ACTIVITY_LABELS[key] or tostring(key))
end

-- Fills ctx with where you are. GetCurrentInstanceContext reuses one table:
-- callers consume the result at once and never keep it.
local function ReadContext(ctx)
    local inInstance, instanceType = IsInInstance()
    local name, instanceType2, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
    ctx.inInstance = inInstance
    ctx.instanceType = instanceType2 or instanceType or "none"
    ctx.name = name or EllesmereUI.L("Unknown")
    ctx.difficultyID = difficultyID
    ctx.instanceID = instanceID
    -- A delve's data can arrive after you zone in. WALK_IN_DATA_UPDATE
    -- looks again then.
    local okDelve, inDelve = false, false
    if not IS_FOREVER and inInstance and C_PartyInfo and C_PartyInfo.IsDelveInProgress then
        okDelve, inDelve = pcall(C_PartyInfo.IsDelveInProgress)
    end
    ctx.delve = (okDelve and inDelve == true) or false
    return ctx
end

local contextCache = {}
local function GetCurrentInstanceContext() return ReadContext(contextCache) end

-- "world", or instance type, ID and assignment difficulty (nil inside an
-- instance that reports no ID).
local function BuildPlaceKey(ctx)
    if not ctx.inInstance then return "world" end
    if not ctx.instanceID then return nil end
    -- A delve can start after you zone in. That makes it a new place, so
    -- it gets its own check.
    return tostring(ctx.instanceType or "none") .. ":" .. tostring(ctx.instanceID) .. ":" ..
        tostring(AssignmentDifficulty(ctx.difficultyID) or 0) .. (ctx.delve and ":delve" or "")
end

-- A request's context: the place plus the spec. Either changing ends it.
local function BuildAutoInstanceKey(ctx)
    local place = BuildPlaceKey(ctx)
    if not place then return nil end
    return place .. ":" .. tostring(GetCurrentSpecID() or 0)
end

local function NoteCurrentPlace()
    lastPlaceKey = BuildPlaceKey(GetCurrentInstanceContext())
    lastSpecID = GetCurrentSpecID()
end

-- -----------------------------------------------------------------------------
-- Gear sets
-- -----------------------------------------------------------------------------

local GetEquipmentSetIDs, GetEquipmentSetIDByName = ns.SavedLoadouts.SetIDs, ns.SavedLoadouts.SetIDByName

-- A populated catalog can prove that a name is missing. An empty catalog is
-- not evidence of readiness; pending lookups wait for equipment/bag events.
local function EquipmentCacheReady(allowEmpty)
    local ids = GetEquipmentSetIDs()
    if not ids then return false end
    if #ids == 0 then return allowEmpty == true end
    -- IDs present but names not yet populated is also "warming up"
    local name = C_EquipmentSet.GetEquipmentSetInfo(ids[1])
    return name ~= nil
end

-- setID, name, isEquipped, numItems, numEquipped, numLost for a set name.
local function GetSetInfoByName(setName)
    local setID, canonicalName = GetEquipmentSetIDByName(setName)
    if not setID then return nil end
    local _, _, _, isEquipped, numItems, numEquipped, _, numLost = C_EquipmentSet.GetEquipmentSetInfo(setID)
    return setID, canonicalName, isEquipped, numItems, numEquipped, numLost
end

local function ByNameAsc(a, b) return a.name < b.name end
local function ByNameLowerAsc(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end

-- Read live: only the settings page lists sets, and only while it is open.
local function ListEquipmentSetsDetailed()
    local sets = {}
    for _, setID in ipairs(GetEquipmentSetIDs() or NO_ENTRIES) do
        local name, icon = C_EquipmentSet.GetEquipmentSetInfo(setID)
        if name then table.insert(sets, { name = name, icon = icon }) end
    end
    table.sort(sets, ByNameAsc)
    return sets
end

local function SetExists(setName)
    return GetEquipmentSetIDByName(setName) ~= nil
end

-- All of the Riding set that you carry is on, and something of it went on since the
-- mount: everyday pieces that were on all along are no Riding set.
local function RidingWhole()
    local name, _, _, _, numItems, numEquipped, _, numLost = C_EquipmentSet.GetEquipmentSetInfo(ridingID)
    return name ~= nil and numEquipped > (ridingBase or 0) and numEquipped + numLost >= numItems
end

-- Whether the Riding set is still what you wear. ridingWorn: true = it went on as a
-- set: one short of a piece still counts, as does one deleted while riding, not one
-- with nothing left on. false = another set was put on since, complete or not: your
-- own choice stays. nil = not on at the mount: put on piece by piece it counts once
-- all of it you carry is on. "beside" = a set that leaves some of its slots alone
-- (weapons) was put on since: the way back would replace that one too, so only a
-- question may offer it.
local function RidingStillOn()
    if ridingWorn == false or not ridingID then return false end
    local name, _, _, isEquipped, _, numEquipped = C_EquipmentSet.GetEquipmentSetInfo(ridingID)
    if ridingWorn == true then return not name or isEquipped or numEquipped > 0 end
    return RidingWhole() and (ridingWorn == nil or Gen("askBeforeSwap") == true)
end

-- Whether a set fills every slot the Riding set fills. Going back to one that
-- ignores some of them (weapons alone) would leave Riding pieces on.
local function TakesRidingOff(setID)
    local ridingIgnores = ridingID and C_EquipmentSet.GetIgnoredSlots(ridingID)
    if not ridingIgnores then return true end -- no such set (any more)
    for slot, ignored in pairs(C_EquipmentSet.GetIgnoredSlots(setID) or NO_ENTRIES) do
        if ignored and not ridingIgnores[slot] then return false end
    end
    return true
end

local function RestrictionActive(kind)
    local restriction = Enum.AddOnRestrictionType[kind]
    return restriction ~= nil and C_RestrictedActions.IsAddOnRestrictionActive(restriction)
end

-- A running key locks gear and talents for the whole run: nothing at all
-- happens then, and nothing is said.
local function KeystoneRunning()
    local ok, active = pcall(C_ChallengeMode.IsChallengeModeActive)
    return (ok and active == true) or RestrictionActive("ChallengeMode")
end

-- SwitchToLoadoutByName is restricted, so a talent load waits out these
-- add-on restrictions. Map is not one of them: raids, dungeons and arenas
-- keep it up and the load works there. Combat is last because it only lags
-- the end of lockdown.
local SWAP_RESTRICTIONS = { "PvPMatch", "Encounter", "Combat" }

local function RestrictionText(kind)
    if kind == "Encounter" then return EllesmereUI.L("Talent changes are blocked during this encounter.") end
    if kind == "PvPMatch" then return EllesmereUI.L("Talent changes are blocked while a PvP match clears.") end
    return EllesmereUI.L("Talent changes are blocked right after combat.")
end

-- An arena or battleground keeps the PvP match restriction up in the
-- preparation area too, where the load works; once the match is under way
-- talents stay locked until it is over.
local function PvPMatchBlock()
    local instanceType = GetCurrentInstanceContext().instanceType
    if instanceType ~= "arena" and instanceType ~= "pvp" then return "PvPMatch" end
    if C_PvP.GetActiveMatchState() >= Enum.PvPMatchState.Engaged then return "match" end
end

-- The first reason a talent load cannot start now. Cheap checks only: the
-- talent tree is never read while one of them holds.
local function TalentLoadBlocker()
    if KeystoneRunning() then return "keystone" end
    if InCombatLockdown() then return "combat" end
    if UnitIsDeadOrGhost("player") then return "dead" end
    for i = 1, #SWAP_RESTRICTIONS do
        local kind = SWAP_RESTRICTIONS[i]
        if RestrictionActive(kind) then
            local block = kind
            if kind == "PvPMatch" then block = PvPMatchBlock() end
            if block then return block end
        end
    end
    if IS_FOREVER then return nil end -- a spec group switch is not a trait edit
    local ok, canEdit = pcall(C_ClassTalents.CanEditTalents)
    if not ok or canEdit == false then return "edit" end
end

-- Ends a request new intent replaces. A swap back out of the Riding set that
-- has not started is still owed: the next check or mount event takes it up.
local function DropRequest(request)
    if request.fromRiding and not request.verifying and RidingStillOn() then
        ridingOn, ridingReturn = true, request.fromRiding
    end
    FinishRequest(request, true)
end

-- Request lifecycle shared by gear and talents: a request is tied to its
-- context and to its Auto-Swap channel staying on.
RequestIsCurrent = function(request)
    if not request or requests[request.kind] ~= request then return false end
    -- Gear Follows Talents and a Switch pick run whatever Auto-Swap is
    -- set to.
    if not Rules.RequestChannelOn({ enabled = Gen("enabled"), manual = request.manual,
        follow = request.follow, followOn = Gen("gearFollowsTalents"),
        channelOn = Gen(request.kind == "gear" and "gearEnabled" or "talentEnabled") }) then
        Switch.Trace(request, "ended: Loadout Manager or its Auto-Swap channel is off")
        FinishRequest(request)
        return false
    end
    if request.contextKey ~= BuildAutoInstanceKey(GetCurrentInstanceContext()) then
        Switch.Trace(request, "ended: place or spec changed since the request began")
        DropRequest(request)
        return false
    end
    return true
end

-- Gear held for a talent request goes on when that request ends, however it
-- ended. dropped is for one that is cancelled or replaced, which takes its
-- gear with it.
FinishRequest = function(request, dropped)
    if not request or requests[request.kind] ~= request then return end
    if Switch.tracing then Switch.Trace(request, "request finished at " .. (tostring(debugstack and debugstack(2, 1, 0) or "?"):match("([%w_]+%.lua:%d+)") or "?")) end
    requests[request.kind] = nil
    Switch.UndoSelect(request)
    if request.kind == "talent" then HideSpecChangeWarning("talents") else Switch.GearDone() end
    UpdateRequestEvents()
    local gear = Switch.TakeGear(request)
    if not dropped then Switch.EquipHeld(gear) end
end

CancelRequests = function()
    autoCheckSerial = autoCheckSerial + 1
    Switch.again = nil
    CloseSwapPrompt()
    ns.LoadoutPrompt.Close()
    for _, kind in ipairs(REQUEST_KINDS) do
        local request = requests[kind]
        if request then DropRequest(request) end
    end
end

local function BeginRequest(kind, value, reason)
    FinishRequest(requests[kind], true)
    local request = {
        kind = kind, value = value, reason = reason,
        contextKey = BuildAutoInstanceKey(GetCurrentInstanceContext()),
        tries = 0,
    }
    requests[kind] = request
    UpdateRequestEvents()
    return request
end

-- One flush per frame serves every queued request, after the handlers of a
-- burst of native events have unwound. No elapsed duration decides whether
-- data is ready or a swap succeeded.
local flushQueued = false
local function FlushRequests()
    flushQueued = false
    for i = 1, #REQUEST_KINDS do
        local request = requests[REQUEST_KINDS[i]]
        if request and request.resumeQueued then
            local verify = request.resumeCheckOnly
            request.resumeQueued, request.resumeCheckOnly = nil, nil
            if RequestIsCurrent(request) then RetryRequest(request, verify) end
        end
    end
end

-- checkOnly re-checks a swap in progress without spending a try.
local function ScheduleRequest(request, checkOnly)
    if not request then return end
    if request.resumeQueued then
        if not checkOnly then request.resumeCheckOnly = false end
        return
    end
    if not RequestIsCurrent(request) then return end
    request.resumeQueued, request.resumeCheckOnly = true, checkOnly
    if not flushQueued then
        flushQueued = true
        C_Timer.After(0, FlushRequests)
    end
end

-- Talents held for the gear load now, and a load the game refused meanwhile
-- tries again.
function Switch.GearDone()
    local request = requests.talent
    if request and (request.waitReason == "gear" or request.waitReason == "availability") then ScheduleRequest(request) end
end

-- Run once combat ends. The queue has no cancel, so each re-reads its
-- channel's live request and skips one that ended or stopped waiting on combat.
local RESUME_AFTER_COMBAT = {
    gear = function()
        local request = requests.gear
        if request and request.waitReason == "combat" then ScheduleRequest(request) end
    end,
    talent = function()
        local request = requests.talent
        if request and request.waitReason == "combat" then ScheduleRequest(request) end
    end,
}

-- The second sentence of a wait's chat line: when the swap runs.
local function WaitSuffix(request)
    local reason = request.waitReason
    if reason == "combat" then return EllesmereUI.L("Queued for after combat.") end
    if reason == "alive" then
        if request.kind == "gear" then return EllesmereUI.L("The gear swap waits until you are alive.") end
        return EllesmereUI.L("The talent swap waits until you are alive.")
    end
    if reason == "restricted" then return EllesmereUI.L("The swap runs once they are allowed again.") end
    return EllesmereUI.L("It retries on its own.")
end

-- quiet: announce no wait (automatic swaps held while you are dead, short
-- restrictions, a talent loadout most likely in place). A request that
-- announced an earlier wait still says when it gives up.
local function DeferRequest(request, message, combat, waitReason, quiet)
    if not RequestIsCurrent(request) then return end
    if Switch.tracing then
        Switch.Trace(request, ("held: %s (wait %s, try %d)"):format(tostring(message),
            tostring(combat and "combat" or waitReason or "availability"), request.tries or 0))
    end
    local silent = quiet and not (request.announcedWait or request.announcedCombat)
    -- Queue In Combat off drops a swap that comes due in combat, but not one
    -- waiting out a restriction: an encounter usually ends in combat.
    -- The swap back out of the Riding set always waits: a dismount in combat
    -- would otherwise leave it on.
    if combat and not Gen("queueInCombat") and request.waitReason ~= "restricted" and not request.fromRiding then
        if not silent then
            if request.kind == "gear" then
                Announce(EllesmereUI.L("Gear swap skipped: you are in combat."))
            else
                Announce(EllesmereUI.L("Talent swap skipped: you are in combat."))
            end
        end
        FinishRequest(request)
        return
    end
    -- Every wake-up spends one try (RetryRequest), so a wait cannot retry forever.
    if request.tries >= MAX_SWAP_RETRIES then
        if not silent or request.reportGiveUp then Print(message .. " " .. EllesmereUI.L("Retry limit reached; try again when ready.")) end
        FinishRequest(request)
        return
    end
    request.waitReason = combat and "combat" or waitReason or "availability"
    if combat then CombatQueue.Defer(request.kind, RESUME_AFTER_COMBAT[request.kind]) end
    -- Only an event ends this wait, so we take the panel down. Moving
    -- items are done in a moment, so a gear wait keeps it.
    if request.kind == "talent" and request.waitReason ~= "gear" then HideSpecChangeWarning("talents") end
    -- One line per kind of wait. Combat lines can be muted (EllesmereUI.Print
    -- in raid combat) and quiet waits print nothing; neither may swallow a
    -- later wait's line.
    local flag = combat and "announcedCombat" or "announcedWait"
    if not request[flag] and not quiet then
        request[flag] = true
        Announce(message .. " " .. WaitSuffix(request))
    end
    UpdateRequestEvents()
end

TryEquipSet = function(request)
    if not RequestIsCurrent(request) or request.verifying then return end
    if KeystoneRunning() then FinishRequest(request) return end -- gear is locked mid-key

    local setName = strtrim(tostring(request.value or ""))
    if setName == "" then FinishRequest(request) return end
    local setID, name, isEquipped, _, _, numLost = GetSetInfoByName(setName)
    if not setID then
        if not EquipmentCacheReady() then
            DeferRequest(request, EllesmereUI.L("Equipment sets are not available yet."), false, "catalog")
        else
            Print(EllesmereUI.Lf("Gear set %s not found; it may have been renamed or deleted.", Bad(setName)))
            FinishRequest(request)
        end
        return
    end
    -- Already worn: nothing to do, nothing to wait for, nothing to say (most
    -- entries need no change).
    if isEquipped then
        FinishRequest(request)
        return
    end
    if InCombatLockdown() then
        DeferRequest(request, EllesmereUI.L("You are in combat."), true)
        return
    end
    if UnitIsDeadOrGhost("player") then
        DeferRequest(request, EllesmereUI.L("You are dead."), false, "alive", true)
        return
    end
    -- Blizzard's own Equip button refuses while the set holds a locked item
    -- or you are casting; wait that out like any other availability hold.
    -- The cast name can read secret: only its type is tested.
    local castName = UnitCastingInfo("player")
    if C_EquipmentSet.EquipmentSetContainsLockedItems(setID) or type(castName) ~= "nil" then
        DeferRequest(request, EllesmereUI.L("Gear swap held: an item is locked or you are casting."), false, "availability")
        return
    end
    request.waitReason = nil

    if numLost and numLost > 0 then
        Announce(EllesmereUI.Lf("Gear set %1$s has %2$d missing item(s), maybe in your bank. Equipping the rest.", Hi(name), numLost))
    end
    request.setID, request.setName = setID, name
    request.verifying, request.swapFinished, request.swapResult = true, nil, nil
    UpdateRequestEvents()
    local okCall, result = pcall(C_EquipmentSet.UseEquipmentSet, setID)
    if not RequestIsCurrent(request) then return end
    if not okCall or result == false then
        request.verifying = nil
        -- This is often only a moment early, with items still moving
        -- or a spec change landing. We retry quietly and speak up
        -- only if every retry fails.
        request.reportGiveUp = true
        DeferRequest(request, EllesmereUI.Lf("Could not equip gear set %s.", Bad(name)), false, nil, true)
        return
    end
    ridingWorn, lastSetID = setID == ridingID, setID
    if ridingWorn then ridingBase = nil end
    if request.reason then
        Announce(EllesmereUI.Lf("Equipping gear set %1$s (%2$s).", Hi(name), request.reason))
    else
        Announce(EllesmereUI.Lf("Equipping gear set %s.", Hi(name)))
    end
    ScheduleRequest(request, true)
end

-- -----------------------------------------------------------------------------
-- Talent loadouts
-- -----------------------------------------------------------------------------

local function NormalizeTalentStored(stored)
    if not stored then return nil end
    if type(stored) == "table" then return stored end
    if type(stored) == "number" then return { configID = stored } end
    if type(stored) == "string" then return { name = stored } end
    return nil
end

local function ListTalentLoadouts()
    local specID = GetCurrentSpecID()
    local loadouts = {}
    if not specID then return loadouts end

    if IS_FOREVER then
        -- Spec groups in tab order, not by name.
        for group = 1, SpecGroupCount() do
            loadouts[#loadouts + 1] = { configID = -group, name = SpecGroupName(group), specID = specID }
        end
        return loadouts
    end

    local ok, configIDs = pcall(C_ClassTalents.GetConfigIDsBySpecID, specID)
    if not ok or type(configIDs) ~= "table" then return loadouts end

    for _, configID in ipairs(configIDs) do
        local okInfo, info = pcall(C_Traits.GetConfigInfo, configID)
        local name = okInfo and info and info.name
        if configID and name then
            table.insert(loadouts, { configID = configID, name = name, specID = specID })
        end
    end

    table.sort(loadouts, ByNameLowerAsc)
    return loadouts
end

local function GetTalentLoadoutInfoByID(configID)
    configID = tonumber(configID)
    if not configID then return nil end
    local specID = GetCurrentSpecID()
    if not specID then return nil end
    if IS_FOREVER then
        local group = -configID
        if group < 1 or group > SpecGroupCount() then return nil end
        return { configID = configID, name = SpecGroupName(group), specID = specID }
    end
    local okIDs, configIDs = pcall(C_ClassTalents.GetConfigIDsBySpecID, specID)
    if not okIDs or type(configIDs) ~= "table" then return nil end
    local belongsToSpec = false
    for _, id in ipairs(configIDs) do
        if id == configID then belongsToSpec = true; break end
    end
    if not belongsToSpec then return nil end
    local okInfo, info = pcall(C_Traits.GetConfigInfo, configID)
    if not okInfo or not info then return nil end
    return { configID = configID, name = info.name or EllesmereUI.Lf("Loadout %s", tostring(configID)), specID = specID }
end

local function FindTalentLoadoutByName(name)
    if not name or name == "" then return nil end
    local wanted = tostring(name):lower()
    for _, loadout in ipairs(ListTalentLoadouts()) do
        if loadout.name and loadout.name:lower() == wanted then
            return loadout
        end
    end
    return nil
end

local function GetTalentLoadoutFromStored(stored)
    stored = NormalizeTalentStored(stored)
    if not stored then return nil end
    local currentSpec = GetCurrentSpecID()
    if not IS_FOREVER and stored.specID and currentSpec and tonumber(stored.specID) ~= tonumber(currentSpec) then return nil end

    if stored.configID then
        local info = GetTalentLoadoutInfoByID(stored.configID)
        if info then return info end
    end

    if stored.name then
        return FindTalentLoadoutByName(stored.name)
    end

    return nil
end

local function StoreTalentLoadout(loadout)
    if not loadout then return nil end
    return {
        configID = tonumber(loadout.configID),
        name = loadout.name,
        -- A WoW Forever spec group belongs to no spec scope: any group's scope may assign it.
        specID = not IS_FOREVER and (loadout.specID or GetCurrentSpecID()) or nil,
    }
end

local function TalentDisplayName(stored)
    local info = GetTalentLoadoutFromStored(stored)
    if info and info.name then return info.name end
    stored = NormalizeTalentStored(stored)
    if stored and stored.name then return stored.name end
    if stored and stored.configID then return EllesmereUI.Lf("Loadout %s", tostring(stored.configID)) end
    return nil
end

-- A stored talent loadout is only usable by the spec it belongs to.
local function TalentMatchesSpec(stored, specID)
    if IS_FOREVER then return true end -- any spec group, from any group
    local sid = type(stored) == "table" and stored.specID or nil
    if not sid or not specID then return true end
    return tonumber(sid) == tonumber(specID)
end

-- -----------------------------------------------------------------------------
-- Gear and runes that follow talents (retail)
-- -----------------------------------------------------------------------------

-- The limit of the Equipment Manager's own edit box.
local MAX_SET_NAME = 16
API.MAX_SET_NAME = MAX_SET_NAME

-- Needs at least one saved loadout with both talents and gear.
local function GearFollowLive()
    if IS_FOREVER or not (Gen("enabled") and Gen("gearFollowsTalents")) then return false end
    return API.AnyOnConfig("gear")
end

-- Omnium Folio runes (retail). One table holds it all, because the main
-- chunk is at Lua's limit of 200 locals.
local Runes = {}

-- The Folio can read as locked early at login. We don't check for that here,
-- so the watch is already running once it unlocks.
function Runes.Live()
    return not IS_FOREVER and Gen("enabled") and Gen("runesFollowTalents") and true or false
end

-- Either follower needs the settle watch.
function Runes.FollowLive()
    return GearFollowLive() or (Runes.Live() and API.AnyOnConfig("runes"))
end

function API.AnyOnConfig(field)
    local SL = API.Saved
    return SL ~= nil and SL.AnyWithTalents(field)
end

-- The one saved loadout that follows talents becoming active, or nil when
-- none or several use them. Also returns how many do.
function API.FollowLoadout(by, configID)
    local SL = API.Saved
    if IS_FOREVER or not SL or not configID then return nil, 0 end
    local ids = SL.OnConfig(configID) or NO_ENTRIES
    local id = Rules.FollowLoadoutID(by, ids)
    return id and SL.Get(id) or nil, #ids
end

-- False when no spec of the class has it, nil while the lists can't be read
-- or are all still empty, as at login.
local function ConfigSpec(configID)
    local unknown, any = false, false
    for _, spec in ipairs(GetSpecList()) do
        local ok, ids = pcall(C_ClassTalents.GetConfigIDsBySpecID, spec.id)
        if not ok or type(ids) ~= "table" then
            unknown = true
        else
            for i = 1, #ids do
                if ids[i] == configID then return spec.id end
                any = true
            end
        end
    end
    if unknown or not any then return nil end
    return false
end

local function ConfigName(configID)
    local ok, info = pcall(C_Traits.GetConfigInfo, configID)
    return ok and info and info.name or nil
end

-- Difficulty IDs that place a run in an activity. Timewalking keeps its
-- parent instance type and Delves report as scenarios, so both are told by
-- difficulty. A started key reports Mythic Keystone (8): the same activity as
-- the Mythic (23) you enter at, and swaps are locked mid-run anyway.
local MPLUS_DIFFICULTIES = { [8] = true, [23] = true }         -- Keystone, Mythic
local TIMEWALKING_DIFFICULTIES = { [24] = true, [33] = true } -- TW dungeon, TW raid
local DELVE_DIFFICULTIES = { [208] = true }                    -- Delves

-- Finds a Talent Reminders zone by instance ID, including the ones other
-- queues use for it. Nil when the list doesn't have it.
local RAID_MYTHIC = 16
local listedOf
local function ListedZone(kind, instanceID)
    if not listedOf then
        listedOf = { arena = {}, pvp = {}, raid = {} }
        for _, z in ipairs(_G._EABR_TALENT_REMINDER_ZONES or NO_ENTRIES) do
            local byID = listedOf[z.type]
            if byID and z.instanceID then
                byID[z.instanceID] = z.instanceID
                for _, id in ipairs(z.alsoIDs or NO_ENTRIES) do byID[id] = z.instanceID end
            end
        end
    end
    return listedOf[kind][instanceID]
end

-- Talent Reminders still tell Mythic apart from the other raid difficulties,
-- by their own list. forReminders asks for their name.
local function ActivityFor(ctx, forReminders)
    if not ctx.inInstance then return "world" end
    local diff, kind = ctx.difficultyID, ctx.instanceType
    if IS_FOREVER then
        if kind == "party" then return "dungeon" end
        if kind == "raid" then return "raid" end
        if kind == "pvp" or kind == "arena" then return "pvp" end
        return nil
    end
    if diff and TIMEWALKING_DIFFICULTIES[diff] then return "tw" end
    if Rules.IsDelve(kind, diff and DELVE_DIFFICULTIES[diff], ctx.delve) then return "delve" end
    if kind == "party" then
        if diff and MPLUS_DIFFICULTIES[diff] and ctx.instanceID then return "d:" .. ctx.instanceID end
        return nil
    end
    if kind == "raid" then
        if not ctx.instanceID then return nil end
        if forReminders then
            if not ListedZone("raid", ctx.instanceID) then return "raidold" end
            return diff == RAID_MYTHIC and "raidm" or "raidn"
        end
        return RB.IsSeasonRaid(ctx.instanceID) and "raid" or "raidold"
    end
    if (kind == "arena" or kind == "pvp") and ctx.instanceID then
        return (kind == "arena" and "a:" or "b:") .. (ListedZone(kind, ctx.instanceID) or ctx.instanceID)
    end
    return nil
end

-- The loadout a bucket holds for an activity, or nil.
local function HeldIn(key, act)
    local list = BucketList(key)
    for i = 1, #list do
        local lo = list[i]
        if type(lo.acts) == "table" and lo.acts[act] then return lo end
    end
end
-- Puts a saved loadout in the shape the place checks read. We keep one table
-- per loadout so the raid picker can group bosses by it.
Switch.shaped = setmetatable({}, { __mode = "k" })
function Switch.Shape(saved)
    if type(saved) ~= "table" then return nil end
    local lo = Switch.shaped[saved]
    if not lo then
        lo = {}
        Switch.shaped[saved] = lo
    end
    lo.id, lo.name, lo.gear, lo.runes = saved.id, saved.name, saved.gear, saved.runes
    local configID = tonumber(saved.configID)
    lo.talent = configID and { configID = configID, name = saved.talentName, specID = tonumber(saved.specID) } or nil
    return lo
end
function Switch.PlaceOf(key)
    local SL = API.Saved
    return Switch.Shape(SL.Get(SL.Place(key)))
end
-- The loadout that applies to an activity: the current bucket's, or on WoW
-- Forever the shared bucket's where the spec group holds none. Retail goes
-- by Rules.PlaceKeys, so your spec's own pick wins, then the place's, then
-- its category's default.
local function LoadoutFor(act)
    if not act then return nil end
    if not IS_FOREVER then
        local def = Rules.FallbackKey(act, function(id)
            for _, d in ipairs(API.SeasonDungeons()) do
                if d.id == id then return true end
            end
            return false
        end)
        for _, key in ipairs(Rules.PlaceKeys(act, GetCurrentSpecID(), def)) do
            local lo = Switch.PlaceOf(key)
            if lo then return lo end
        end
        return nil
    end
    return HeldIn(BucketKey(), act) or HeldIn(SHARED_BUCKET, act)
end
-- WoW Forever: the other spec group's loadout that brings its talents to an
-- activity (entering switches to that group). Asked only where LoadoutFor
-- found nothing: neither this group nor the shared bucket holds it.
local function SwitchingLoadoutFor(act)
    if not (IS_FOREVER and act) or act == "riding" then return nil end
    local own = BucketKey()
    for group = 1, SpecGroupCount() do
        local lo = -group ~= own and HeldIn(-group, act)
        if lo and lo.talent then return lo end
    end
end

-- After a boss pick in a season raid, the picked loadout stands in for the
-- raid's, so a re-check keeps it.
local function PlaceLoadoutFor(ctx, act)
    if act == "raid" and raidPick and raidPick.instanceID == ctx.instanceID then return raidPick.lo end
    return LoadoutFor(act)
end

local function GetAssignedSetForContext(ctx)
    if ctx.inInstance and not ctx.instanceID then return nil, "missing-instance-id" end
    local act = ActivityFor(ctx)
    local lo = PlaceLoadoutFor(ctx, act)
    if lo and lo.gear then return lo.gear, "activity", act end
    return nil, "unassigned"
end

local function GetAssignedTalentForContext(ctx)
    if ctx.inInstance and not ctx.instanceID then return nil, "missing-instance-id" end
    local act = ActivityFor(ctx)
    local lo = PlaceLoadoutFor(ctx, act) or SwitchingLoadoutFor(act)
    -- This can be another spec's. The place check asks for a spec change
    -- first, and drops talents that can't apply.
    if lo and lo.talent then return lo.talent, "activity", act end
    return nil, "unassigned"
end

local function HasStagedTalentChanges(activeID)
    if not activeID then return nil end
    local ok, staged = pcall(C_Traits.ConfigHasStagedChanges, activeID)
    if ok and type(staged) == "boolean" then return staged end
    return nil
end

-- Undoes unsaved talent changes that hold up this swap. A selected loadout is
-- most likely on underneath them, so an automatic swap leaves edits to it
-- alone. True once they are gone.
function Switch.UndoStaged(request, activeID, selected)
    if selected and not (request.manual or request.confirmed) then return false end
    local ok, undone = pcall(C_Traits.RollbackConfig, activeID)
    if not ok or not undone or HasStagedTalentChanges(activeID) ~= false then return false end
    Announce(EllesmereUI.L("Undid your unsaved talent changes."))
    return true
end

-- A talent commit casting now (the talent UI's Apply, or an earlier load)
-- refuses another load until it ends. The cast's spell can read secret.
local function CommitCastRunning()
    local spellID = select(9, UnitCastingInfo("player"))
    if type(spellID) == "nil" or issecretvalue(spellID) then return false end
    return spellID == Constants.TraitConsts.COMMIT_COMBAT_TRAIT_CONFIG_CHANGES_SPELL_ID
end

local function GetTalentSelection(configID)
    if not configID then return nil end
    -- Compare purchased ranks and choices, not serialized export strings or
    -- automatic grants that can differ between a saved and an active config.
    local ok, value = pcall(function()
        local info = C_Traits.GetConfigInfo(configID)
        if not info or type(info.treeIDs) ~= "table" or #info.treeIDs == 0 then return nil end
        local entries, purchased = {}, 0
        for _, treeID in ipairs(info.treeIDs) do
            local nodes = C_Traits.GetTreeNodes(treeID)
            if type(nodes) ~= "table" or #nodes == 0 then return nil end
            entries[#entries + 1] = "tree:" .. tostring(treeID)
            for _, nodeID in ipairs(nodes) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                if not node or type(node.ranksPurchased) ~= "number" then return nil end
                local subTreeChoice = node.type == Enum.TraitNodeType.SubTreeSelection
                if node.ranksPurchased > 0 or (subTreeChoice and (node.activeRank or 0) > 0) then
                    local entryID = node.activeEntry and node.activeEntry.entryID
                    if not entryID then return nil end
                    entries[#entries + 1] = nodeID .. ":" .. node.ranksPurchased .. ":" .. entryID
                    purchased = purchased + 1
                end
            end
        end
        if purchased == 0 then return nil end -- empty/unpopulated data is not proof
        table.sort(entries)
        return table.concat(entries, ";")
    end)
    return ok and value or nil
end

local function ActiveTalentsMatch(request)
    local activeID = C_ClassTalents.GetActiveConfigID()
    if GetCurrentSpecID() ~= request.specID or HasStagedTalentChanges(activeID) ~= false then return nil end
    local target = request.talentSelection or GetTalentSelection(request.configID)
    local active = GetTalentSelection(activeID)
    if not target or not active then return nil end
    return target == active
end

local function HasUniqueLoadoutName(loadout)
    -- The native command chooses the first case-insensitive name match.
    -- Validate before the load, while its target still belongs to this spec.
    local ok, unique = pcall(function()
        local matches = 0
        for _, configID in ipairs(C_ClassTalents.GetConfigIDsBySpecID(loadout.specID)) do
            local info = C_Traits.GetConfigInfo(configID)
            if not info or not info.name then return false end
            if strcmputf8i(info.name, loadout.name) == 0 then matches = matches + 1 end
        end
        return matches == 1
    end)
    return ok and unique
end

local function CompleteTalentRequest(request)
    if not RequestIsCurrent(request) then return end
    request.movedFrom = nil -- landed, so the selection stays
    local gear = Switch.TakeGear(request)
    FinishRequest(request)
    Switch.Select(request)
    if Switch.tracing then Switch.Trace(request, "talents on, talent page shows " .. Switch.PanelShows()) end
    RequestRefresh()
    -- The loadout's linked gear follows when the place named none. The
    -- gear channel is free again by now.
    if not IS_FOREVER and request.specID and request.configID then
        Switch.OnLoadoutActive("manager", request.specID, request.configID, not gear and request.placeGear or nil, request.placeRunes)
        Switch.managerLoad = nil
    end
    -- Runes are talents too, so they go out before any item moves.
    Switch.EquipHeld(gear)
end

-- final: combat started, so the load ends here whatever the evidence says.
CheckTalentCompletion = function(request, final)
    if not RequestIsCurrent(request) or not request.inFlight or request.callingLoad or request.commitFailed then return end
    if IS_FOREVER then
        if ActiveSpecGroup() == request.group then
            CompleteTalentRequest(request)
        elseif final then
            FinishRequest(request)
        end
        return
    end
    if not final and Switch.Resend(request) then return end
    local activeID = C_ClassTalents.GetActiveConfigID()
    if not activeID or HasStagedTalentChanges(activeID) == true then
        if final then FinishRequest(request) end
        return
    end
    local matches = ActiveTalentsMatch(request)
    -- Without node data, an active-config update alone doesn't prove the
    -- load landed.
    if matches == true then
        CompleteTalentRequest(request)
    elseif matches == nil and request.commitCastSucceeded and request.commitSignal
        and (request.direct or C_ClassTalents.GetLastSelectedSavedConfigID(request.specID) == request.configID) then
        CompleteTalentRequest(request)
    elseif matches == false and request.commitCastSucceeded and request.updatedAfterCast then
        -- The commit went through and the active build updated since, yet it
        -- still differs: part of the loadout could not be applied.
        if Switch.AfterPassing(request) then return end
        Announce(EllesmereUI.Lf("Talent loadout %s did not fully apply.", Bad(request.loadoutName)))
        FinishRequest(request)
        Switch.Select(request)
    elseif final then
        FinishRequest(request)
    end
end

local function TalentCommitUpdated(request, configID)
    if issecretvalue(configID) then return end
    if not RequestIsCurrent(request) or not request.inFlight then return end
    local activeID = C_ClassTalents.GetActiveConfigID()
    if not activeID or configID ~= activeID then return end
    request.commitSignal = true
    if request.commitCastSucceeded then request.updatedAfterCast = true end
    ScheduleRequest(request, true)
end

local function TalentCommitFailed(request, configID)
    if issecretvalue(configID) then return end
    if not RequestIsCurrent(request) or not request.inFlight then return end
    local activeID = C_ClassTalents.GetActiveConfigID()
    if configID and configID ~= activeID and configID ~= request.activeConfigID and configID ~= request.configID then return end
    request.commitFailed = true
    if request.callingLoad then return end
    Announce(EllesmereUI.L("The talent change was interrupted."))
    Switch.Interrupted(request)
end

local function TalentCastEvent(event, unit, castGUID, spellID)
    if issecretvalue(unit) or issecretvalue(castGUID) or issecretvalue(spellID) then return end
    local request = requests.talent
    if unit ~= "player" then return end
    if not IS_FOREVER and spellID ~= Constants.TraitConsts.COMMIT_COMBAT_TRAIT_CONFIG_CHANGES_SPELL_ID then return end
    if not RequestIsCurrent(request) or not request.inFlight then return end
    if IS_FOREVER then
        -- The spec switch cast has no known spell ID here: it is the first
        -- player cast to start once the switch was called (nothing else was
        -- casting then), and the rest of its events carry its GUID.
        if event == "UNIT_SPELLCAST_START" then
            if request.commitCastGUID then return end
        elseif not castGUID or castGUID ~= request.commitCastGUID then
            return
        end
    end
    if castGUID and castGUID == request.supersededCastGUID then return end
    if event == "UNIT_SPELLCAST_START" then
        if request.commitCastGUID and request.commitCastGUID ~= castGUID then
            FinishRequest(request)
            return
        end
        request.commitCastGUID = castGUID
        request.casting = true
        if not request.callingLoad then ShowSpecChangeWarning("talents", TalentDisplayName(request.value)) end
    elseif request.commitCastGUID and request.commitCastGUID == castGUID then
        request.casting = nil
        HideSpecChangeWarning("talents")
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            request.commitCastSucceeded = true
            request.commitSignal = true
            ScheduleRequest(request, true)
        elseif event == "UNIT_SPELLCAST_STOP" then
            ScheduleRequest(request, true)
        else
            TalentCommitFailed(request)
        end
    end
end

-- Holds (or drops) a talent request that TalentLoadBlocker stopped.
-- quiet: the loadout is most likely in place already, so say nothing.
local function HoldTalentRequest(request, blocker, quiet)
    if blocker == "match" then
        -- Locked until the match is over: a load on the scoreboard helps no one.
        if not quiet then Announce(EllesmereUI.L("Talent changes are locked once a PvP match starts. Talent swap skipped.")) end
        FinishRequest(request)
    elseif blocker == "combat" then
        DeferRequest(request, EllesmereUI.L("You are in combat."), true, nil, quiet)
    elseif blocker == "dead" then
        DeferRequest(request, EllesmereUI.L("You are dead."), false, "alive", true)
    elseif blocker == "edit" then
        -- A spec change fires many events before talents open up. We
        -- sent nothing here, so it costs no try.
        request.tries = request.tries - 1
        DeferRequest(request, EllesmereUI.L("Talents cannot be changed here yet."), false, nil, quiet)
    else
        -- A restriction: resume when it lifts. An automatic swap waits out the
        -- Combat one (it outlasts lockdown by moments) and a PvP match
        -- clearing outside its arena or battleground without a word.
        request.restriction = blocker
        DeferRequest(request, RestrictionText(blocker), false, "restricted",
            quiet or blocker == "Combat" or blocker == "PvPMatch")
    end
end

-- WoW Forever: switch to the assigned spec group (see "WoW Forever: dual spec").
local function TryActivateSpecGroup(request)
    local blocker = TalentLoadBlocker()
    if blocker == "keystone" then FinishRequest(request) return end
    local stored = NormalizeTalentStored(request.value)
    local loadout = stored and GetTalentLoadoutFromStored(stored)
    local group = SpecGroupOf(loadout)
    if not group then
        Print(EllesmereUI.L("The assigned talent loadout was not found for your current specialization."))
        FinishRequest(request)
        return
    end
    request.configID, request.specID, request.loadoutName, request.group = loadout.configID, loadout.specID, loadout.name, group
    -- Already active: like a worn gear set, nothing to do or say.
    if ActiveSpecGroup() == group then
        FinishRequest(request)
        return
    end
    if blocker then
        HoldTalentRequest(request, blocker, false)
        return
    end
    -- The switch is a cast: it waits while you move (one that cannot start is
    -- never retried, and the next cast would be taken for it) and for any cast
    -- in progress to end. A restricted speed counts as standing still; the
    -- cast name can read secret: only its type is tested. The parentheses keep
    -- one value: with no cast, WoW Forever returns none at all and type() errors.
    local speed = GetUnitSpeed("player")
    if (not issecretvalue(speed) and (speed or 0) > 0)
        or type((UnitCastingInfo("player"))) ~= "nil" or type((UnitChannelInfo("player"))) ~= "nil" then
        DeferRequest(request, EllesmereUI.L("Talent swap held: you are moving or casting."), false, "availability")
        return
    end
    request.waitReason, request.restriction = nil, nil

    request.callingLoad, request.inFlight = true, true
    request.commitCastGUID, request.commitFailed, request.casting = nil, nil, nil
    request.commitCastSucceeded, request.commitSignal = nil, nil
    UpdateRequestEvents()
    ownSwitch = { group = group, confirmed = request.confirmed }
    local okCall = pcall(C_SpecializationInfo.SetActiveSpecGroup, group)
    request.callingLoad = nil
    if not RequestIsCurrent(request) then return end
    if not okCall or request.commitFailed then
        request.inFlight = nil
        HideSpecChangeWarning("talents")
        DeferRequest(request, EllesmereUI.Lf("Could not load talent loadout %s.", Bad(loadout.name)))
        return
    end
    if request.casting then ShowSpecChangeWarning("talents", TalentDisplayName(request.value)) end
    if request.reason then
        Announce(EllesmereUI.Lf("Loading talent loadout %1$s (%2$s).", Hi(loadout.name), request.reason))
    else
        Announce(EllesmereUI.Lf("Loading talent loadout %s.", Hi(loadout.name)))
    end
    ScheduleRequest(request, true)
end

-- The game refuses a talent load while items are moving.
function Switch.GearMoving() return requests.gear ~= nil and requests.gear.verifying == true end

-- Gives the game's reason if there is one, then waits for the next event to
-- retry.
function Switch.LoadFailed(request, loadout)
    request.inFlight = nil
    Switch.UndoSelect(request)
    -- Items can still be settling right after the gear swap reports its end.
    -- The game then refuses without a reason and sends no event once it would
    -- accept, so this one retry has to go by time.
    if not request.loadError and not request.settleRetried then
        request.settleRetried = true
        request.tries = request.tries - 1
        DeferRequest(request, "refused without a reason, items may be settling", false, "gear", true)
        C_Timer.After(1, function()
            if requests.talent == request and request.waitReason == "gear" then ScheduleRequest(request) end
        end)
        return
    end
    request.reportGiveUp = true
    local message = EllesmereUI.Lf("Could not load talent loadout %s.", Bad(loadout.name))
    if request.loadError then message = message .. " (" .. request.loadError .. ")" end
    DeferRequest(request, message)
end

-- Blizzard's talent panel, once it has a selected loadout, never reads it
-- again after an addon's load. It would keep showing the old name, and saving
-- there would overwrite the old loadout. Setting its dropdown ourselves would
-- taint it, so the load goes through the panel. False when the panel shows the
-- right loadout, will read it on its next opening, or would refuse.
function Switch.PanelIsStale(request)
    local panel = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    if not panel then return false end
    local ok, stale = pcall(function()
        local shown = panel.LoadSystem:GetSelectionID()
        if shown == request.configID then return false end
        local held = shown ~= nil and panel.LoadSystem:IsSelectionIDValid(shown)
        if not (held or panel:IsShown()) then return false end
        return panel.variablesLoaded and panel.configIDToName[request.configID] == request.loadoutName
            and not (panel:IsInspecting() or panel:IsCommitInProgress() or panel:IsSpecActivationInProgress())
    end)
    return ok and stale and ActiveTalentsMatch(request) ~= true
end

-- For the trace: what the panel shows, or "none" before its first opening.
function Switch.PanelShows()
    local ok, text = pcall(function()
        local panel = PlayerSpellsFrame.TalentsFrame
        return ("%s (open %s, busy %s)"):format(tostring(panel.LoadSystem:GetSelectionID()), tostring(panel:IsShown()),
            tostring(panel:IsCommitInProgress()))
    end)
    return ok and text or "none"
end

-- The panel refuses without an event. Once it takes a load, it has a commit
-- in progress.
function Switch.PanelRefused(request)
    if not request.viaPanel or request.commitCastGUID or request.commitSignal then return false end
    local ok, busy = pcall(function() return PlayerSpellsFrame.TalentsFrame:IsCommitInProgress() end)
    return not (ok and busy)
end

-- We load by config ID because the by-name command goes through Blizzard's
-- talent panel, which can refuse silently. By name is for leaving the Starter
-- Build, so the panel clears its flag, and once for a panel left stale.
function Switch.SendLoad(request)
    request.sends = (request.sends or 0) + 1
    request.talentEvent = nil
    request.callingLoad = true
    local okStarter, starter = pcall(C_ClassTalents.GetStarterBuildActive)
    request.viaPanel = not (okStarter and starter) and not request.panelTried and Switch.PanelIsStale(request)
    request.panelTried = request.panelTried or request.viaPanel
    request.direct = not (okStarter and starter) and not request.viaPanel
    local ok, result, reason
    if request.direct then
        ok, result, reason = pcall(C_ClassTalents.LoadConfig, request.configID, true)
    else
        ok = pcall(C_ClassTalents.SwitchToLoadoutByName, request.loadoutName)
    end
    request.callingLoad = nil
    -- The panel is only up for a cast that has started. A load the game
    -- never casts sends no event to take it down.
    if request.casting then
        ShowSpecChangeWarning("talents", TalentDisplayName(request.value))
    else
        HideSpecChangeWarning("talents")
    end
    request.loadError = ok and type(reason) == "string" and not issecretvalue(reason) and reason ~= "" and reason or nil
    local results = Enum.LoadConfigResult
    local outcome = Rules.LoadOutcome({ ok = ok, result = result, commitFailed = request.commitFailed,
        error = results and results.Error or 0, noChange = results and results.NoChangesNecessary or 1 })
    if Switch.tracing then
        Switch.Trace(request, ("load %s (config %s, send %d, direct %s) -> %s, result %s, reason %s, casting %s"):format(
            tostring(request.loadoutName), tostring(request.configID), request.sends, tostring(request.direct),
            outcome, tostring(result), tostring(request.loadError), tostring(request.casting)))
        Switch.Trace(request, "talent page shows " .. Switch.PanelShows())
    end
    if outcome == "sent" then Switch.SelectEarly(request) end
    return outcome
end
-- A direct load leaves the talent panel's selected loadout alone, so we move
-- it once the talents are on.
function Switch.Select(request)
    if not request.direct then return end
    local ok, selected = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, request.specID)
    if ok and selected == request.configID then return end
    pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, request.specID, request.configID)
end
-- A panel with nothing selected yet reads the selected loadout when it opens.
-- That can be while our cast still runs, so we move the selection as the load
-- starts and take it back if the load doesn't land.
function Switch.SelectEarly(request)
    if not request.direct or request.movedFrom then return end
    local held, shown = pcall(function() return PlayerSpellsFrame.TalentsFrame.LoadSystem:GetSelectionID() end)
    if held and shown ~= nil then return end
    local ok, selected = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, request.specID)
    if not ok or selected == request.configID then return end
    request.movedFrom = { configID = selected }
    pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, request.specID, request.configID)
end
function Switch.UndoSelect(request)
    local from = request.movedFrom
    if not from then return end
    request.movedFrom = nil
    -- Something else selected since then stays.
    local ok, selected = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, request.specID)
    if ok and selected == request.configID then
        pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, request.specID, from.configID)
    end
end
-- If the load's cast never started, the next check may send it again. Events
-- fired inside our own call don't count.
function Switch.NoteTalentEvent()
    local request = requests.talent
    if IS_FOREVER or not (request and request.inFlight) or request.callingLoad or request.commitCastGUID then return end
    request.talentEvent = true
    ScheduleRequest(request, true)
end
-- Right after a spec change, the cast that ended can be the spec's own last
-- loadout landing. We send the pick once more then. Returns true when sent.
function Switch.AfterPassing(request)
    if not request.afterSpec then return false end
    request.afterSpec = nil
    request.supersededCastGUID = request.commitCastGUID
    request.panelTried = nil
    request.commitCastGUID, request.commitCastSucceeded, request.updatedAfterCast, request.commitSignal = nil, nil, nil, nil
    local outcome = Switch.SendLoad(request)
    if outcome == "failed" then Switch.LoadFailed(request, { name = request.loadoutName }) end
    return outcome ~= "done"
end
-- Returns true when it ended the request or sent the load again.
function Switch.Resend(request)
    if Switch.PanelRefused(request) then
        local outcome = Switch.SendLoad(request)
        if outcome == "done" then
            CompleteTalentRequest(request)
        elseif outcome == "failed" then
            Switch.LoadFailed(request, { name = request.loadoutName })
        end
        return true
    end
    if not request.talentEvent then return false end
    local cast = request.commitCastGUID or request.commitCastSucceeded
    local busy = CommitCastRunning() or Switch.GearMoving()
    -- We only compare the trees when nothing else says to wait.
    local matches = not cast and not busy and ActiveTalentsMatch(request) == true
    local step = Rules.LoadResend({ cast = cast, busy = busy, matches = matches,
        sends = request.sends or 0, max = MAX_SWAP_RETRIES })
    if step == "wait" then return false end
    if step == "send" then
        -- A refusal here isn't a failure, since the first load may
        -- still be starting.
        local outcome = Switch.SendLoad(request)
        request.commitFailed = nil
        if outcome == "done" then CompleteTalentRequest(request) end
    else
        Announce(EllesmereUI.Lf("Talent loadout %s did not load.", Bad(request.loadoutName)))
        FinishRequest(request)
    end
    return true
end

TryLoadTalentLoadout = function(request)
    if not RequestIsCurrent(request) or request.inFlight then return end
    if IS_FOREVER then return TryActivateSpecGroup(request) end
    local blocker = TalentLoadBlocker()
    if blocker == "keystone" then FinishRequest(request) return end -- talents are locked for the whole run
    local stored = NormalizeTalentStored(request.value)
    if not stored then FinishRequest(request) return end
    if not TalentMatchesSpec(stored, GetCurrentSpecID()) then
        Print(EllesmereUI.L("The selected talent loadout belongs to another specialization."))
        FinishRequest(request)
        return
    end

    local loadout = GetTalentLoadoutFromStored(stored)
    if not loadout then
        if #ListTalentLoadouts() == 0 then
            DeferRequest(request, EllesmereUI.L("Talent loadouts are not available yet."), false, "catalog")
        else
            Print(EllesmereUI.L("The assigned talent loadout was not found for your current specialization."))
            FinishRequest(request)
        end
        return
    end
    request.configID, request.specID, request.loadoutName = loadout.configID, loadout.specID, loadout.name
    local selected = C_ClassTalents.GetLastSelectedSavedConfigID(loadout.specID) == loadout.configID
    if Switch.tracing then
        Switch.Trace(request, ("try: found %s, blocker %s, selected %s, commit running %s, staged %s"):format(
            tostring(loadout.name), tostring(blocker), tostring(selected), tostring(CommitCastRunning()),
            tostring(HasStagedTalentChanges(C_ClassTalents.GetActiveConfigID()))))
    end
    if blocker then
        -- Nothing reads the talent tree while a check blocks the load. A
        -- selected loadout is most likely in place already, so an automatic
        -- swap holds it without a word; the comparison below settles it.
        HoldTalentRequest(request, blocker, selected)
        return
    end
    -- This is over in a moment, so only the trace mentions it and the
    -- panel stays up.
    if Switch.GearMoving() then
        request.tries = request.tries - 1
        DeferRequest(request, "the gear swap is moving items", false, "gear", true)
        return
    end
    if CommitCastRunning() then
        request.tries = request.tries - 1 -- nothing was sent, so this costs no try
        DeferRequest(request, EllesmereUI.L("Talent swap held: a talent change is in progress."), false, "availability")
        return
    end
    -- Changes staged in the talent UI would hide whether the load landed, so the
    -- swap undoes them first. It waits only if the game won't, or without a word
    -- while its loadout is selected (most likely in place already).
    local activeID = C_ClassTalents.GetActiveConfigID()
    if HasStagedTalentChanges(activeID) == true and not Switch.UndoStaged(request, activeID, selected) then
        -- Those edits may never be applied, and the right loadout is on
        -- under them, so its gear doesn't wait.
        if selected then Switch.EquipHeld(Switch.TakeGear(request)) end
        DeferRequest(request, EllesmereUI.L("Talent swap held: you have unsaved talent changes."), false, "availability", selected)
        return
    end
    request.waitReason, request.restriction = nil, nil

    -- Already applied (selected, and its talents match the live build): like
    -- a worn gear set, nothing to load or say.
    request.talentSelection = nil
    if selected then
        request.talentSelection = GetTalentSelection(loadout.configID)
        if ActiveTalentsMatch(request) == true then
            local gear = Switch.TakeGear(request)
            FinishRequest(request)
            -- The spec already had this loadout selected. No
            -- load comes, so its gear follows from here.
            if request.manual then
                Switch.Trace(true, ("%s already in place: its gear follows"):format(tostring(loadout.name)))
                Switch.OnLoadoutActive("manager", loadout.specID, loadout.configID, not gear and request.placeGear or nil, request.placeRunes)
            elseif request.placeRunes then
                -- The place's talents are already on, so its
                -- runes go on now.
                Runes.ApplyPlace(request.placeRunes, loadout.specID)
            end
            Switch.EquipHeld(gear)
            return
        end
    end

    if not HasUniqueLoadoutName(loadout) then
        Print(EllesmereUI.L("Talent swap skipped: another loadout has the same name. Rename one of them."))
        FinishRequest(request)
        return
    end

    -- LastSelected alone is not proof of the applied build.
    request.activeConfigID = C_ClassTalents.GetActiveConfigID()
    request.talentSelection = request.talentSelection or GetTalentSelection(loadout.configID)
    request.supersededCastGUID = lastTalentRequest and lastTalentRequest.commitCastGUID
    lastTalentRequest = request
    request.inFlight, request.sends, request.panelTried = true, 0, nil
    request.commitSignal, request.commitCastGUID, request.commitFailed = nil, nil, nil
    request.commitCastSucceeded, request.updatedAfterCast, request.casting = nil, nil, nil
    UpdateRequestEvents()
    Switch.managerLoad = { specID = loadout.specID, configID = loadout.configID, placeGear = request.placeGear,
        placeRunes = request.placeRunes }
    local outcome = Switch.SendLoad(request)
    if not RequestIsCurrent(request) then return end
    if outcome == "failed" then
        Switch.LoadFailed(request, loadout)
        return
    elseif outcome == "done" then
        CompleteTalentRequest(request)
        return
    end
    -- An accepted load proves nothing. Only the game's events and the
    -- applied nodes confirm it.
    if request.reason then
        Announce(EllesmereUI.Lf("Loading talent loadout %1$s (%2$s).", Hi(loadout.name), request.reason))
    else
        Announce(EllesmereUI.Lf("Loading talent loadout %s.", Hi(loadout.name)))
    end
    ScheduleRequest(request, true)
end

RetryRequest = function(request, checkOnly)
    if not RequestIsCurrent(request) then return end
    if request.kind == "gear" and request.verifying then
        VerifyEquippedSet(request)
    elseif request.kind == "talent" and request.inFlight then
        CheckTalentCompletion(request)
    elseif not checkOnly then
        -- Each wake-up of a waiting swap spends one try (see DeferRequest).
        request.tries = request.tries + 1
        if request.kind == "gear" then TryEquipSet(request) else TryLoadTalentLoadout(request) end
    end
end

-- -----------------------------------------------------------------------------
-- Assignment helpers
-- -----------------------------------------------------------------------------

-- Where a resolved loadout came from, for the swap's chat line: the
-- instance's name inside one, else the activity ("Open World", "Riding").
local function SourceLabel(ctx, source, key)
    if source == "dismount" then return EllesmereUI.L("dismounted") end
    if ctx.inInstance and ctx.name then return ctx.name end
    return ActivityLabel(key)
end

-- Whether equipping this set would change anything (reads the worn flag).
local function GearNeedsSwap(setName)
    if not setName then return false end
    local setID, _, isEquipped = GetSetInfoByName(strtrim(tostring(setName)))
    return not (setID and isEquipped)
end

-- Whether loading this talent loadout would change anything, so Ask Before
-- Swap never asks about talents already in place (logic of PR #2979 by
-- TzahalHPal). WoW Forever: the spec group. Retail: the applied tree against
-- the loadout's while nothing blocks reading it, else the selected loadout.
-- Anything unknown counts as a change: the prompt errs toward asking.
local function TalentNeedsSwap(stored)
    if not stored then return false end
    local loadout = GetTalentLoadoutFromStored(stored)
    if not loadout then return true end
    if IS_FOREVER then
        local group = SpecGroupOf(loadout)
        return group == nil or group ~= ActiveSpecGroup()
    end
    if TalentLoadBlocker() then
        return C_ClassTalents.GetLastSelectedSavedConfigID(loadout.specID) ~= loadout.configID
    end
    local activeID = C_ClassTalents.GetActiveConfigID()
    if HasStagedTalentChanges(activeID) ~= false then return true end
    local target, active = GetTalentSelection(loadout.configID), GetTalentSelection(activeID)
    return not (target and active and target == active)
end

local QueueAutoCheck -- forward, defined below

-- Checks the place of key again, if you are still there.
function Switch.Recheck(key)
    if AutomationLive() and key == BuildAutoInstanceKey(GetCurrentInstanceContext()) then QueueAutoCheck() end
end
function Switch.RecheckAfterCombat(key)
    CombatQueue.Defer("recheck", function() Switch.Recheck(key) end)
end

function Switch.SpecIcon(specID)
    for _, s in ipairs(GetSpecList()) do
        if s.id == specID then return s.icon end
    end
end

function Runes.Any(saved) return type(saved) == "table" and next(saved) ~= nil end

-- Saved runes as the prompt shows them: their icons, or a plain name when a
-- locked Folio can't describe them. Nothing when none are saved.
function Runes.ForPrompt(saved)
    if not Runes.Any(saved) then return nil end
    local list = ns.Folio.ConfigID() and ns.Folio.Describe(saved) or NO_ENTRIES
    if #list > 0 then return list end
    return nil, EllesmereUI.L("Omnium Folio")
end

-- Asks before a swap: a line each for the spec, the loadout, its gear set
-- and runes, then Not now and Swap. Swap runs onYes, which checks you are
-- still where you were asked. Not now or Escape skips the swap until the
-- next one. A newer prompt, new intent or leaving Ask Before Swap closes an
-- open one without an answer. toSpec is the ID of the spec a loadout of
-- another spec changes to.
--
-- A preview swaps nothing and isn't asked again after combat. Its tag goes
-- after the title, and done gets "pick" or how the window closed. again is
-- for a swap that was cut off, and asks after combat in the place's stead.
local OnMountChanged
local function ShowSwapPrompt(where, setName, talentStored, onYes, toSpec, runes, lo, preview)
    CloseSwapPrompt()
    local facts = {}
    local loSpec = lo and lo.talent and tonumber(lo.talent.specID)
    local spec = toSpec or loSpec
    if spec then
        local value, icon = SpecName(spec), Switch.SpecIcon(spec)
        if icon then value = ("|T%s:16:16:0:0:64:64:5:59:5:59|t %s"):format(icon, value) end
        facts[1] = { label = EllesmereUI.L("Spec"), value = value }
    end
    local name = lo and lo.name or (talentStored and TalentDisplayName(talentStored))
    if name then facts[#facts + 1] = { label = EllesmereUI.L("Loadout"), value = name } end
    local gear = lo and lo.gear or setName
    if gear then facts[#facts + 1] = { label = EllesmereUI.L("Gear Set"), value = gear } end
    local icons, text = Runes.ForPrompt(runes)
    if icons or text then facts[#facts + 1] = { label = EllesmereUI.L("Runes"), icons = icons, value = text } end
    -- Combat closes the window or keeps it from opening, so we ask again
    -- afterwards if you are still here.
    local key = BuildAutoInstanceKey(GetCurrentInstanceContext())
    local function AfterCombat()
        if preview then
            if preview.again then preview.again() end
            return
        end
        Switch.RecheckAfterCombat(key)
    end
    local handle
    handle = ns.LoadoutPrompt.Show({
        title = EllesmereUI.L("Swap Loadout") .. (preview and preview.tag or ""),
        subtitle = where,
        facts = facts,
        confirmText = toSpec and EllesmereUI.L("Change Spec") or EllesmereUI.L("Swap"),
        onPick = function()
            if swapPrompt ~= handle then return end
            swapPrompt = nil
            onYes()
            if preview and preview.done then preview.done("pick") end
        end,
        onDismiss = function(why)
            if swapPrompt ~= handle then return end
            swapPrompt = nil
            if preview and not preview.again then
                if why ~= "combat" then Print(EllesmereUI.L("Preview: Not now.")) end
                if preview.done then preview.done(why) end
                return
            end
            if why == "combat" then return AfterCombat() end
            -- No also answers the swap back out of the Riding set, where gear was asked.
            if ridingOn and setName and not IsMounted() then
                ridingOn, ridingReturn = nil, nil
                UpdateRequestEvents()
            end
            Announce(EllesmereUI.Lf("Swap skipped for %s.", where))
            -- No to talents alone: the swap out of the Riding set is asked next, a frame
            -- later: opened in here, its popup would pass this one's Escape on to the game.
            if ridingOn then
                C_Timer.After(0, function()
                    if ridingOn and not IsMounted() then OnMountChanged() end
                end)
            end
        end,
    })
    if not handle then return AfterCombat() end
    swapPrompt = handle
end

-- what names it in the trace.
function Runes.Put(saved, what, doneMsg)
    local result = ns.Folio.Apply(saved)
    Switch.Trace(true, ("%s: %s"):format(what, tostring(result)))
    if result == "applied" then
        Announce(doneMsg)
    elseif result == "failed" then
        Print(EllesmereUI.L("Could not apply Omnium Folio runes."))
    end
end

-- In combat the runes wait, and only go on afterwards if this talent loadout
-- is still active.
function Runes.ApplyFor(specID, configID, saved, name)
    if not Runes.Any(saved) or not Runes.Live() or KeystoneRunning() then return end
    if InCombatLockdown() then
        CombatQueue.Defer("folioRunes", function()
            local ok, now = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, specID)
            if ok and now == configID and GetCurrentSpecID() == specID then Runes.ApplyFor(specID, configID, saved, name) end
        end)
        return
    end
    Runes.Put(saved, "runes follow",
        EllesmereUI.Lf("Applied Omnium Folio runes for %s.", Hi(name or ConfigName(configID) or EllesmereUI.L("talent loadout"))))
end

-- A place's runes go on whatever Runes Follow Talents says. In combat they
-- wait, and only go on afterwards in the same spec.
function Runes.ApplyPlace(saved, specID)
    if IS_FOREVER or not Runes.Any(saved) or not Gen("enabled") or KeystoneRunning() then return end
    if InCombatLockdown() then
        CombatQueue.Defer("folioRunes", function()
            if GetCurrentSpecID() == specID then Runes.ApplyPlace(saved, specID) end
        end)
        return
    end
    Runes.Put(saved, "place runes", EllesmereUI.L("Applied Omnium Folio runes."))
end
-- What the Folio holds now, to tell a real change from an update that
-- changed nothing. It can read empty early at login.
function Runes.NoteCurrent()
    local now = ns.Folio.Capture()
    Runes.last = next(now) and now or nil
end
-- A rune the player changes is saved to the loadout they have on. One saved
-- without runes stays that way.
function Runes.OnFolioUpdate(configID)
    if not Runes.Live() or issecretvalue(configID) or configID ~= ns.Folio.ConfigID() then return end
    local before = Runes.last
    Runes.NoteCurrent()
    local now = Runes.last
    if not (before and now) or ns.Folio.OwnCommit() or Rules.SameRunes(before, now) then return end
    -- Between two loadouts, the change belongs to neither for sure.
    if requests.talent or Switch.pending or Switch.landing then return end
    local spec = GetCurrentSpecID()
    local active = spec and API.ActiveTalentConfig(spec)
    local id = active and Rules.RuneSaveID(API.Saved.OnConfig(active) or NO_ENTRIES, Runes.loadedID)
    local lo = id and API.Saved.Get(id)
    Switch.Trace(true, ("rune changed: %s"):format(lo and "loadout " .. tostring(lo.name) or "no single loadout on"))
    if not lo or type(lo.runes) ~= "table" or Rules.SameRunes(lo.runes, now) then return end
    API.SaveRunes(lo, now)
    Announce(EllesmereUI.Lf("Saved your Omnium Folio runes to loadout %s.", Hi(lo.name)))
end
-- Never true while the Folio is locked.
function Runes.Differ(saved)
    if IS_FOREVER or not Runes.Any(saved) then return false end
    local configID = ns.Folio.ConfigID()
    if not configID then return false end
    return #Rules.RuneChanges(saved, ns.Folio.ReadNodes(configID)) > 0
end

-- Talents loaded outside the manager bring the gear and runes of the one
-- saved loadout that uses them. by is "player", "spec", or "manager" for our
-- own load, which brings its own placeGear and placeRunes and nothing else.
--
-- A loadout the player picked marks the place, so a check there asks before
-- undoing it.
function Switch.OnLoadoutActive(by, specID, configID, placeGear, placeRunes)
    if specID and configID then Switch.lastActiveBySpec[specID] = configID end
    -- The spec change landed on another loadout on its way to the pick.
    -- The pick's runes and gear follow later.
    if not Rules.SpecLandFollows({ by = by, switching = Switch.landing ~= nil }) then
        Switch.Trace(true, ("passing loadout %s: runes and gear wait for the pick"):format(tostring(ConfigName(configID))))
        return
    end
    -- Loadouts can share talents, so loading them by hand doesn't say which
    -- loadout was meant.
    if by ~= "manager" then Runes.loadedID = nil end
    -- The settle watch also runs for runes alone, and that must not
    -- change how places swap.
    if by ~= "manager" and GearFollowLive() then Switch.playerPickedPlace = BuildPlaceKey(GetCurrentInstanceContext()) end
    if by == "manager" then
        if placeRunes then Runes.ApplyPlace(placeRunes, specID) end
        -- With Auto-Swap leaving gear alone, Gear Follows Talents
        -- still wears the loadout's set. We skip it when that set is
        -- already on its way.
        if placeGear and not Gen("gearEnabled") and GearFollowLive() and not KeystoneRunning()
            and GearNeedsSwap(placeGear) and not (requests.gear and requests.gear.value == placeGear) then
            Switch.Trace(true, ("gear follows: manager load, set %s"):format(tostring(placeGear)))
            local request = BeginRequest("gear", placeGear, ConfigName(configID) or EllesmereUI.L("talent loadout"))
            request.follow = true
            TryEquipSet(request)
        end
        return
    end
    local lo, users = API.FollowLoadout(by, configID)
    if not lo then
        if Switch.tracing then
            Switch.Trace(true, ("talents %s active (%s): %d loadouts use them, nothing follows"):format(
                tostring(ConfigName(configID)), tostring(by), users))
        end
        return
    end
    if KeystoneRunning() then return end
    if lo.runes and Runes.Live() then Runes.ApplyFor(specID, configID, lo.runes, lo.name) end
    if not (lo.gear and GearFollowLive()) then return end
    local needed = GearNeedsSwap(lo.gear)
    Switch.Trace(true, ("gear follows: loadout %s, set %s%s"):format(tostring(lo.name), tostring(lo.gear),
        needed and "" or " (already worn)"))
    if not needed then return end
    local request = BeginRequest("gear", lo.gear, lo.name or ConfigName(configID) or EllesmereUI.L("talent loadout"))
    request.follow = true
    TryEquipSet(request)
end

-- Records the active loadout so it doesn't count as a change.
function Switch.NoteActiveLoadout()
    if IS_FOREVER then return end
    local spec = GetCurrentSpecID()
    if not spec then return end
    local ok, configID = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, spec)
    if ok and configID then Switch.lastActiveBySpec[spec] = configID end
    Switch.settleSpecID = spec
end

-- Looks for a newly active loadout once talents have settled. Opening the
-- talent panel re-selects the same one, which is no change.
function Switch.SettleLoadout()
    Switch.settleQueued = false
    if not Runes.FollowLive() then return end
    local spec = GetCurrentSpecID()
    if not spec then return end
    local talent = requests.talent
    if (talent and talent.inFlight) or CommitCastRunning() then return end
    if HasStagedTalentChanges(C_ClassTalents.GetActiveConfigID()) == true then return end
    local okSel, configID = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, spec)
    if not okSel or not configID then return end
    local specChanged = Switch.settleSpecID ~= nil and Switch.settleSpecID ~= spec
    if not specChanged and not Rules.IsRealChange(Switch.lastActiveBySpec, spec, configID) then
        Switch.lastActiveBySpec[spec] = configID
        Switch.settleSpecID = spec
        return
    end
    -- The selection moves before the commit lands and stays moved when
    -- it fails. We wait until the talents themselves match, and the next
    -- talent event looks again.
    local landed = Rules.LoadoutLanded(GetTalentSelection(configID), GetTalentSelection(C_ClassTalents.GetActiveConfigID()))
    if landed ~= true then return end
    local own = Switch.managerLoad and Switch.managerLoad.specID == spec and Switch.managerLoad or nil
    local by = Rules.ChangeSource({ specChanged = specChanged, configID = configID,
        managerConfigID = own and own.configID or nil })
    Switch.lastActiveBySpec[spec] = configID
    Switch.settleSpecID = spec
    if by == "manager" then Switch.managerLoad = nil end
    Switch.OnLoadoutActive(by, spec, configID, by == "manager" and own.placeGear or nil, by == "manager" and own.placeRunes or nil)
end
function Switch.QueueLoadoutSettle()
    if Switch.settleQueued or not Runes.FollowLive() then return end
    Switch.settleQueued = true
    -- One change fires several events in a frame. We look once, after
    -- the last of them.
    C_Timer.After(0, Switch.SettleLoadout)
end

-- Riding (WoW Forever only): a gear set worn while mounted in the open world
-- (riding trinkets and the like). It outranks the Open World default for as long as you are
-- mounted; on dismount, wherever that is, the place's own gear comes on, or
-- with none assigned the set that was worn when the Riding set went on, unless
-- you have put another one on since (RidingStillOn).

-- The gear set of the loadout that holds Riding (gear only).
local function RidingSet()
    local list = BucketList(SHARED_BUCKET)
    for i = 1, #list do
        local lo = list[i]
        if type(lo.acts) == "table" and lo.acts.riding and lo.gear then return lo.gear end
    end
end

-- The mount event is heard only while it can do something: the gear channel
-- on, and a loadout holding Riding (or its set worn, so a set deleted while
-- riding still comes off at the dismount).
local function RidingWatchWanted()
    if not IS_FOREVER then return false end
    if not (Gen("enabled") and Gen("gearEnabled")) then return false end
    return (ridingOn or RidingSet() ~= nil) and true or false
end

-- The Riding set, when it applies here and now. Notes the set it replaces.
local function RidingSetNow(ctx)
    if not IS_FOREVER or ctx.inInstance or not IsMounted() then return nil end
    local riding = RidingSet()
    if not riding then return nil end
    local wanted = strtrim(tostring(riding)):lower()
    ridingID = GetEquipmentSetIDByName(wanted) or ridingID
    if ridingOn then return riding end
    ridingWorn, lastSetID, ridingBase = not GearNeedsSwap(riding) or nil, nil, nil
    if not ridingWorn then
        ridingReturn = nil
        if ridingID and RidingWhole() then
            ridingBase = select(6, C_EquipmentSet.GetEquipmentSetInfo(ridingID))
        end
        for _, setID in ipairs(GetEquipmentSetIDs() or NO_ENTRIES) do
            local name, _, _, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(setID)
            if name and isEquipped and name:lower() ~= wanted then
                if TakesRidingOff(setID) then ridingReturn = name break end
                -- One that takes only part of it off, where no better one is worn.
                ridingReturn = ridingReturn or name
            end
        end
    end
    ridingOn = true
    UpdateRequestEvents() -- a set put on by hand is heard while riding
    return riding
end

-- What to wear once dismounted: the place's gear, else the set worn before the
-- ride, while the Riding set is still on. The fourth value marks the request
-- (request.fromRiding): the set to go back to should the place change before the
-- swap starts.
local function DismountSet(ctx)
    local setName, source, key = GetAssignedSetForContext(ctx)
    local back = RidingStillOn() and ridingReturn or nil
    if setName then return setName, source, key, back or setName end
    return back, "dismount", nil, back
end

-- Ask Before Swap: a dismount in combat asks once the fight is over, unless
-- you are mounted again by then.
local function DismountAskWaits()
    if not (Gen("askBeforeSwap") and InCombatLockdown()) then return false end
    CombatQueue.Defer("riding", function()
        if not IsMounted() then OnMountChanged() end
    end)
    return true
end

-- Mounting and dismounting move the gear channel only: a talent request in
-- flight is left alone.
OnMountChanged = function()
    if not (Gen("enabled") and Gen("gearEnabled")) or KeystoneRunning() then return end
    local ctx = GetCurrentInstanceContext()
    local setName, source, key, fromRiding = RidingSetNow(ctx), "activity", "riding", nil
    local dismounted = not setName
    if dismounted then
        if not ridingOn or IsMounted() or DismountAskWaits() then return end
        -- An instance's own open question goes first: until it is answered, the swap
        -- back stays owed.
        if swapPrompt and ctx.inInstance then return end
        setName, source, key, fromRiding = DismountSet(ctx)
    end
    local swap = setName and GearNeedsSwap(setName)
    if dismounted and not (swap and Gen("askBeforeSwap")) then
        ridingOn, ridingReturn = nil, nil
        -- A Riding set cleared while riding: nothing left to hear.
        UpdateRequestEvents()
    end
    if swap then
        local function Equip()
            if dismounted then ridingOn, ridingReturn = nil, nil end
            local request = BeginRequest("gear", setName, SourceLabel(ctx, source, key))
            request.fromRiding, request.swapBack = fromRiding, source == "dismount"
            TryEquipSet(request)
        end
        if not Gen("askBeforeSwap") then return Equip() end
        -- Ask Before Swap: Yes counts only while you are still mounted (or
        -- still not), in the same place and no key has started.
        local place = BuildPlaceKey(ctx)
        ShowSwapPrompt(ctx.inInstance and ctx.name or ActivityLabel(dismounted and "world" or "riding"), setName, nil, function()
            if (IsMounted() and true or false) == dismounted or KeystoneRunning() then return end
            if BuildPlaceKey(GetCurrentInstanceContext()) ~= place then return end
            Equip()
        end)
    end
end

-- gearOnly: a recheck after a WoW Forever spec group switch. It applies the
-- new group's gear and never switches talents again (no ping-pong, and a
-- switch you made yourself is never undone). confirmed: Ask Before Swap's Yes
-- (or the Yes that started this spec group switch).
local CheckAndSwap

-- The picks of every spec count.
function Switch.HasBossLoadouts(instanceID)
    local prefix = "rb:" .. instanceID .. ":"
    for act in pairs(EllesmereUI.CharData("places", false) or NO_ENTRIES) do
        if type(act) == "string" and act:sub(1, #prefix) == prefix and API.Saved.Place(act) then return true end
    end
    return false
end

-- Each boss needs its own loadout, else the raid's Default.
function Switch.BossChoices(instanceID, bosses)
    local raidLo = LoadoutFor("raid")
    return Rules.GroupChoices(bosses, function(b)
        return Switch.PlaceOf(Rules.BossAct(instanceID, b.encounterID)) or raidLo
    end)
end
function Switch.PickerRows(choices)
    local gearOn, talentOn = Gen("gearEnabled"), Gen("talentEnabled")
    local rows = {}
    for i, c in ipairs(choices) do
        local lo = c.lo
        local spec = lo.talent and tonumber(lo.talent.specID)
        local runes, runesText = Runes.ForPrompt(lo.runes)
        rows[i] = { name = lo.name, bosses = table.concat(c.names, "\n"),
            spec = SpecName(spec), icon = spec and Switch.SpecIcon(spec),
            talents = lo.talent and TalentDisplayName(lo.talent), gear = lo.gear,
            runes = runes, runesText = runesText,
            current = not (gearOn and GearNeedsSwap(lo.gear)) and not (talentOn and TalentNeedsSwap(lo.talent)) }
    end
    return rows
end

-- The bosses still alive decide a season raid's loadout. If they share one
-- we swap as usual and keep it in raidPick. If they need several the picker
-- opens. Returns true when there is nothing left to check.
local function RaidBossCheck(ctx)
    local instanceID = ctx.instanceID
    if IS_FOREVER or not ctx.inInstance or ActivityFor(ctx) ~= "raid" or not RB.IsSeasonRaid(instanceID) then return false end
    if raidPick and raidPick.instanceID == instanceID then return false end
    if not Switch.HasBossLoadouts(instanceID) then return false end
    local killed, inRun = RB.Killed(instanceID, ctx.difficultyID)
    local choices = Switch.BossChoices(instanceID, Rules.AliveBosses(RB.Bosses(instanceID), killed, inRun))
    local path = Rules.BossPath(choices)
    if Switch.tracing then
        local dead = 0
        for _ in pairs(killed) do dead = dead + 1 end
        Switch.Trace(true, ("raid bosses: %d listed, %d dead, %d loadouts needed -> %s%s"):format(#RB.Bosses(instanceID),
            dead, #choices, path, raidDismissed and " (Not now holds)" or ""))
    end
    if path == "none" then
        -- Until the journal has been read, the raid's own loadout
        -- applies.
        return #RB.Bosses(instanceID) > 0
    end
    if path == "single" then
        raidPick = { instanceID = instanceID, lo = choices[1].lo }
        return false
    end
    if raidDismissed then return true end
    local key, where = BuildAutoInstanceKey(ctx), ctx.name
    local shown = ns.LoadoutPrompt.Show({
        title = EllesmereUI.L("Raid Loadout"),
        subtitle = where,
        choices = Switch.PickerRows(choices),
        onPick = function(i)
            -- You may have moved or changed spec since the
            -- picker opened.
            if key ~= BuildAutoInstanceKey(GetCurrentInstanceContext()) then return end
            local lo = choices[i].lo
            raidPick = { instanceID = instanceID, lo = lo }
            -- The click confirms the spec change too. The whole
            -- loadout goes on whatever Auto-Swap is set to, and a
            -- check only covers what it is set to.
            local spec, talentID = lo.talent and lo.talent.specID, lo.talent and lo.talent.configID
            local partly = not (Gen("gearEnabled") and Gen("talentEnabled"))
            if (partly or (spec and spec ~= GetCurrentSpecID())) and not Switch.TalentMissing(talentID) then
                API.SwitchToLoadout(lo.id)
            else
                CheckAndSwap(nil, true)
            end
        end,
        onDismiss = function(why)
            if why == "combat" then Switch.RecheckAfterCombat(key) return end
            if why ~= "user" and why ~= "escape" then return end
            raidDismissed = true
            Announce(EllesmereUI.Lf("Swap skipped for %s.", where))
        end,
    })
    -- Combat keeps it from opening.
    if not shown then Switch.RecheckAfterCombat(key) end
    return true
end

-- Nothing counts as missing until the game's lists have loaded.
function Switch.TalentMissing(configID)
    configID = tonumber(configID)
    return configID ~= nil and ConfigSpec(configID) == false
end
-- A talent loadout deleted and made again has a new ID. The saved loadouts on
-- it find it by its name, unless two in that spec share the name.
function Switch.Relink()
    local changed = API.Saved.Relink(function(lo)
        if not (lo.specID and lo.talentName) or not Switch.TalentMissing(lo.configID) then return nil end
        local wanted, found = tostring(lo.talentName):lower(), nil
        for _, talents in ipairs(API.ListTalentLoadoutsForSpec(lo.specID)) do
            if talents.name:lower() == wanted then
                if found then return nil end
                found = talents.configID
            end
        end
        return found
    end)
    if changed then RequestRefresh() end
end
function Switch.GearMissing(setName)
    return setName ~= nil and EquipmentCacheReady(true) and not GetSetInfoByName(setName) or false
end

-- Decides a place check on retail. Another spec's loadout brings up the spec
-- prompt whatever Auto-Swap is set to, except in the open world. A piece
-- that no longer exists is left out, with one warning per visit.
--
-- Returns Rules.EnterAction's answer, then the set, talents, runes and
-- loadout that are left. A confirmed check gets nil for the answer.
function Switch.Enter(ctx, setName, talentStored, confirmed, pickedHere)
    local act = ActivityFor(ctx)
    local lo = act and not (ctx.inInstance and not ctx.instanceID) and PlaceLoadoutFor(ctx, act) or nil
    local loTalent, loGear = lo and lo.talent, lo and lo.gear
    local missing = {}
    if loTalent and Switch.TalentMissing(loTalent.configID) then
        missing[#missing + 1] = EllesmereUI.Lf("talent loadout %s", Bad(loTalent.name or loTalent.configID))
        loTalent, talentStored = nil, nil
    end
    if loGear and Switch.GearMissing(loGear) then
        missing[#missing + 1] = EllesmereUI.Lf("gear set %s", Bad(loGear))
        if setName == loGear then setName = nil end
        loGear = nil
    end
    local place = BuildPlaceKey(ctx)
    if #missing > 0 and Switch.missingWarned ~= place then
        Switch.missingWarned = place
        API.Say(EllesmereUI.Lf("Loadout %s is missing %s; the rest still swaps.", Hi(lo and lo.name or "?"),
            table.concat(missing, ", ")), "warning")
    end
    local loRunes = lo and Runes.Any(lo.runes) and lo.runes or nil
    local runes = Gen("talentEnabled") and loRunes or nil
    local current = GetCurrentSpecID()
    local pickSpec = loTalent and tonumber(loTalent.specID) or nil
    local specFree = act == "world" or act == "riding"
    if pickSpec and pickSpec ~= current and (confirmed or specFree or not current) then
        talentStored, pickSpec = nil, nil
    end
    if confirmed then return nil, setName, talentStored, runes, lo end
    -- This only decides whether to ask, so we skip it when nothing asks.
    local asks = pickedHere or Gen("askBeforeSwap") or Switch.tracing
    local differs = asks and ((setName and GearNeedsSwap(setName)) or (talentStored and TalentNeedsSwap(talentStored))
        or Runes.Differ(runes))
    local action = Rules.EnterAction({ hasPick = (setName or talentStored or runes or pickSpec) ~= nil,
        pickSpec = pickSpec, currentSpec = current, specFree = specFree, differs = differs and true or false,
        ask = Gen("askBeforeSwap"), pickedHere = pickedHere })
    if Switch.tracing then
        Switch.Trace(true, ("enter: loadout %s, its spec %s (now %s), runes %s, differs %s -> %s"):format(
            tostring(lo and lo.name), tostring(pickSpec), tostring(current), tostring(runes ~= nil),
            tostring(differs and true or false), action))
    end
    if action == "spec" then
        -- The prompt names the whole loadout, so all of it goes on
        -- whatever the channels say.
        local key = BuildAutoInstanceKey(ctx)
        local where = ctx.inInstance and ctx.name or ActivityLabel(act)
        local talentID = tonumber(loTalent.configID)
        ShowSwapPrompt(where, loGear, loTalent, function()
            -- You may have moved or changed spec since the
            -- prompt opened.
            if key ~= BuildAutoInstanceKey(GetCurrentInstanceContext()) then return end
            Runes.loadedID = lo.id
            API.SwitchToTalentLoadout(pickSpec, talentID, loGear, loRunes)
        end, pickSpec, loRunes, lo)
    end
    return action, setName, talentStored, runes, lo
end

CheckAndSwap = function(gearOnly, confirmed)
    if not Gen("enabled") then return end
    if KeystoneRunning() then return end -- gear and talents are locked mid-key
    local ctx = GetCurrentInstanceContext()
    -- After the player's own pick here we ask before undoing it. The
    -- gear that pick started keeps going until they answer.
    local pickedHere = not confirmed and Switch.playerPickedPlace ~= nil and Switch.playerPickedPlace == BuildPlaceKey(ctx)
    -- This check expresses new intent, including the absence of an assignment.
    -- Cancel an older request before resolving the new context.
    if pickedHere then CloseSwapPrompt() else CancelRequests() end
    Switch.Relink()
    if not confirmed and RaidBossCheck(ctx) then return end

    local setName, gearSource, gearKey, talentStored, talentSource, talentKey
    if Gen("gearEnabled") then setName, gearSource, gearKey = GetAssignedSetForContext(ctx) end
    if Gen("talentEnabled") and not gearOnly then talentStored, talentSource, talentKey = GetAssignedTalentForContext(ctx) end
    -- WoW Forever: after a spec group switch, a loadout's gear follows only
    -- while its talents are that group (or it has none): a loadout of the other
    -- group waits for its own switch, so a group you picked yourself keeps its gear.
    if gearOnly and IS_FOREVER and setName then
        local stored = GetAssignedTalentForContext(ctx)
        local group = stored and SpecGroupOf(GetTalentLoadoutFromStored(stored))
        if group and group ~= ActiveSpecGroup() then setName = nil end
    end
    -- WoW Forever: a talent assignment that switches spec groups brings the
    -- target group's gear: no gear is equipped now, and the group change
    -- re-runs the check, gear only, once the switch lands.
    local gearAfterSwitch
    if IS_FOREVER and talentStored then
        local target = SpecGroupOf(GetTalentLoadoutFromStored(talentStored))
        gearAfterSwitch = target ~= nil and target ~= ActiveSpecGroup()
    end
    -- Mounted in the open world, the Riding set stands in for the place's gear.
    -- Dismounted with it still on (the entrance took the mount, or the swap back
    -- was waiting), it comes off here.
    local fromRiding
    if Gen("gearEnabled") and not gearAfterSwitch then
        local riding = RidingSetNow(ctx)
        if riding then
            setName, gearSource, gearKey = riding, "activity", "riding"
        elseif ridingOn and not IsMounted() and (confirmed or not DismountAskWaits()) then
            local back = RidingStillOn() and ridingReturn or nil
            fromRiding = back or setName
            if not fromRiding then
                ridingOn, ridingReturn = nil, nil -- no set to go back to
                UpdateRequestEvents()
            elseif not setName then
                setName, gearSource = back, "dismount"
            end
        end
    end
    if Switch.tracing then
        local act = ActivityFor(ctx)
        local held = act and LoadoutFor(act)
        Switch.Trace(true, ("check: %s, type %s, difficulty %s, id %s -> activity %s; loadout %s (talent %s, gear %s); applies: talent %s, gear %s; ask %s"):format(
            tostring(ctx.name), tostring(ctx.instanceType), tostring(ctx.difficultyID), tostring(ctx.instanceID),
            tostring(act), held and "found" or "none", tostring(held and held.talent and held.talent.name),
            tostring(held and held.gear), tostring(talentStored and TalentDisplayName(talentStored)),
            tostring(setName), tostring(Gen("askBeforeSwap"))))
    end
    -- The spec prompt takes over the whole check, so we stop there.
    local action, placeRunes, placeLo
    if not IS_FOREVER and not gearOnly then
        action, setName, talentStored, placeRunes, placeLo = Switch.Enter(ctx, setName, talentStored, confirmed, pickedHere)
        if action == "spec" then return end
    end
    -- Nothing assigned here: silent (most places have nothing assigned).
    if not setName and not talentStored and not placeRunes then return end

    -- After the player's own pick here we ask in any mode, and a swap
    -- that would change nothing stays quiet.
    if not confirmed and (pickedHere or Gen("askBeforeSwap")) then
        local gearAsk = setName and not gearAfterSwitch and GearNeedsSwap(setName) and setName or nil
        local talentAsk = TalentNeedsSwap(talentStored) and talentStored or nil
        local runesAsk = Runes.Differ(placeRunes) and placeRunes or nil
        -- Retail already has its answer from Switch.Enter.
        local mode = action or Rules.RecheckMode({ differs = (gearAsk or talentAsk) ~= nil,
            playerPickedHere = pickedHere, askBeforeSwap = Gen("askBeforeSwap") })
        if mode == "none" and pickedHere then return end
        if mode == "ask" then
            local key = BuildAutoInstanceKey(ctx)
            local where = ctx.inInstance and ctx.name
                or ActivityLabel((setName and gearKey == "riding") and "riding" or "world")
            ShowSwapPrompt(where, gearAsk, talentAsk, function()
                -- Still where (and on the spec) you were asked.
                if key ~= BuildAutoInstanceKey(GetCurrentInstanceContext()) then return end
                CheckAndSwap(gearOnly, true)
            end, nil, runesAsk, gearKey ~= "riding" and placeLo or nil)
            return
        end
    end

    -- The game refuses runes while items move, so they go on before the gear.
    -- If the talents have to change, both wait for them.
    local talentsFirst = not IS_FOREVER and TalentNeedsSwap(talentStored)
    if not talentsFirst then Runes.ApplyPlace(placeRunes, GetCurrentSpecID()) end
    if setName and not gearAfterSwitch and not talentsFirst then
        if fromRiding then ridingOn, ridingReturn = nil, nil end
        local request = BeginRequest("gear", setName, SourceLabel(ctx, gearSource, gearKey))
        request.fromRiding, request.swapBack = fromRiding, gearSource == "dismount"
        TryEquipSet(request)
    end
    if placeLo then Runes.loadedID = placeLo.id end
    if talentStored then
        local request = BeginRequest("talent", StoreTalentLoadout(NormalizeTalentStored(talentStored)),
            SourceLabel(ctx, talentSource, talentKey))
        request.confirmed = confirmed
        -- The place's own set wins over the loadout's linked gear
        -- once the talents land, even while Auto-Swap leaves gear
        -- alone. With none here, the linked set follows.
        request.placeGear = setName or (not IS_FOREVER and (GetAssignedSetForContext(ctx))) or nil
        if talentsFirst then
            request.placeRunes = placeRunes
            if setName then Switch.HoldGear(request, setName, SourceLabel(ctx, gearSource, gearKey)) end
        end
        TryLoadTalentLoadout(request)
        -- Refused at once (a match under way): no check follows to take the Riding set off.
        if not requests.talent and ridingOn and not IsMounted() then OnMountChanged() end
    end
end

-- One automatic check per frame: the latest request wins, and CancelRequests
-- (which bumps the serial) drops one still queued.
-- opts (WoW Forever group switches): gearOnly, confirmed.
local autoCheckQueued, autoCheckQueuedSerial, autoCheckKey, autoCheckOpts = false, nil, nil, nil
local function RunAutoCheck()
    autoCheckQueued = false
    local opts = autoCheckOpts or NO_ENTRIES
    if autoCheckQueuedSerial ~= autoCheckSerial or not AutomationLive() then return end
    if autoCheckKey ~= BuildAutoInstanceKey(GetCurrentInstanceContext()) then
        -- The place can change while the check is queued, since a
        -- raid's difficulty can arrive after you zone in. The new
        -- place gets its own check.
        Switch.CheckEntry()
        return
    end
    -- The Yes to the talents (confirmed) named no gear: weapons put on beside the
    -- Riding set, while that is on, are only replaced after one that does.
    CheckAndSwap(opts.gearOnly, opts.confirmed and not (ridingOn and ridingWorn == "beside" and RidingWhole()))
end

QueueAutoCheck = function(opts)
    autoCheckSerial = autoCheckSerial + 1
    autoCheckQueuedSerial = autoCheckSerial
    autoCheckOpts = opts
    autoCheckKey = BuildAutoInstanceKey(GetCurrentInstanceContext())
    if not autoCheckQueued then
        autoCheckQueued = true
        C_Timer.After(0, RunAutoCheck)
    end
end

function Switch.CheckEntry()
    local ctx = GetCurrentInstanceContext()
    local place = BuildPlaceKey(ctx)
    if Switch.tracing then
        Switch.Trace(true, ("entry: place %s (was %s), automation %s"):format(tostring(place),
            tostring(lastPlaceKey), tostring(AutomationLive())))
    end
    if place == lastPlaceKey then return end
    lastPlaceKey = place
    -- A new place, so the player's pick no longer holds. After a reload we
    -- can't tell whether they picked what they have on, so that instance
    -- counts as picked and always asks. We go by its ID because its
    -- difficulty can arrive later and make it a new place.
    if not ctx.inInstance or ctx.instanceID ~= Switch.reloadedIn then Switch.reloadedIn = nil end
    Switch.playerPickedPlace = Switch.reloadedIn and place or nil
    Switch.managerLoad = nil
    Switch.Drop("the place changed")
    Switch.missingWarned = nil -- a new visit warns again
    lastSpecID = GetCurrentSpecID()
    ownSwitch = nil
    -- A new difficulty is a new place too. The instance lock keeps the
    -- real kills.
    raidPick, raidDismissed = nil, nil
    if not IS_FOREVER then RB.ResetSession() end
    UpdateRequestEvents() -- the kill event follows the place
    -- Switched off, nothing runs.
    if not AutomationLive() then return end
    CancelRequests()
    if place then QueueAutoCheck() end
end

-- The swap ends once the set is worn or the game reports a result. If it
-- failed, we name what didn't equip.
VerifyEquippedSet = function(request)
    if not RequestIsCurrent(request) or not request.verifying then return end
    local wanted = request.setName
    local setID, _, isEquipped, numItems, numEquipped, numLost = GetSetInfoByName(wanted)
    local verdict = Rules.SwapVerdict({ equipped = isEquipped, finished = request.swapFinished, result = request.swapResult })
    if verdict == "wait" then return end
    request.verifying = nil
    FinishRequest(request)
    if setID and verdict == "report" then
        local missing = (tonumber(numItems) or 0) - (tonumber(numEquipped) or 0)
        if missing <= 0 then
            Print(EllesmereUI.Lf("Gear set %s did not finish equipping.", Bad(wanted)))
        elseif numLost and numLost > 0 then
            Print(EllesmereUI.Lf("Gear set %1$s did not fully equip: %2$d item(s) missing (check your bank).", Bad(wanted), missing))
        else
            Print(EllesmereUI.Lf("Gear set %1$s did not fully equip: %2$d item(s) missing.", Bad(wanted), missing))
        end
    end
    RequestRefresh()
end

local function ResumeRequests(waitReason)
    for i = 1, #REQUEST_KINDS do
        local request = requests[REQUEST_KINDS[i]]
        if request and (not waitReason or request.waitReason == waitReason) then
            ScheduleRequest(request)
        end
    end
    Switch.WakeLanding()
end

-- -----------------------------------------------------------------------------
-- Loadouts: what the tab adds and deletes, and what it shows as missing
-- -----------------------------------------------------------------------------

local function SameTalent(a, b)
    if a == nil or b == nil then return a == b end
    return tonumber(a.configID) == tonumber(b.configID) and a.name == b.name
end

-- Adds a loadout to the current bucket for the activities in acts (a set).
-- An activity holds one loadout per bucket: one another loadout held moves
-- here, and a loadout left with none goes. A loadout with the same gear and
-- talents takes the activities instead of a second one. Returns true, or
-- false and why: "empty" (no gear and no talents), "noacts", "ridinggear"
-- (Riding needs a gear set), "nospec" or "nochar" (the character's data is
-- not readable yet).
local function AddToBucket(key, gear, talent, acts)
    local store = Store(true)
    local list = store[key]
    if type(list) ~= "table" then
        list = {}
        store[key] = list
    end
    for act in pairs(acts) do Rules.AssignPlace(list, act, gear, talent, SameTalent) end
end
local function AddLoadout(gear, talent, acts)
    if gear == nil and talent == nil then return false, "empty" end
    if type(acts) ~= "table" or not next(acts) then return false, "noacts" end
    if acts.riding and not gear then return false, "ridinggear" end
    local key = TalentBucket(talent) or BucketKey()
    if key == nil then return false, "nospec" end
    if not Store(true) then return false, "nochar" end
    -- WoW Forever: Riding is the gear set alone, in the shared bucket; the
    -- other activities go to the spec group, above anything shared.
    if IS_FOREVER and acts.riding then
        AddToBucket(SHARED_BUCKET, gear, nil, RIDING_ONLY)
        local rest
        for act in pairs(acts) do
            if act ~= "riding" then rest = rest or {}; rest[act] = true end
        end
        if not rest then return true, nil, SHARED_BUCKET end
        acts = rest
    end
    AddToBucket(key, gear, talent, acts)
    return true, nil, key
end
-- Deletes one loadout of a bucket, or the whole bucket (index nil); a bucket
-- left empty goes.
local function DeleteLoadouts(key, index)
    local store = Store(false)
    local list = store and store[key]
    if type(list) ~= "table" then return false end
    if index then
        if not list[index] then return false end
        table.remove(list, index)
        if #list > 0 then return true end
    end
    store[key] = nil
    return true
end

-- A saved gear set the Equipment Manager no longer has; nil while its sets
-- are still loading.
local function GearMissing(name)
    if not name then return false end
    if not EquipmentCacheReady(true) then return nil end
    return not SetExists(name)
end

-- Whether a stored loadout names a spec group you don't have (WoW Forever).
local function TalentMissing(stored)
    stored = NormalizeTalentStored(stored)
    if not stored then return false end
    local configID = tonumber(stored.configID)
    local group = configID and -configID
    return not (group and group >= 1 and group <= SpecGroupCount())
end

-- -----------------------------------------------------------------------------
-- Events
-- -----------------------------------------------------------------------------

local TALENT_CATALOG_EVENTS = {
    "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_CREATED", "TRAIT_CONFIG_DELETED",
    "TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "SELECTED_LOADOUT_CHANGED",
}
local TALENT_REQUEST_EVENTS = { "PLAYER_TALENT_UPDATE", "TRAIT_NODE_CHANGED", "TRAIT_TREE_CHANGED" }
-- WoW Forever: the events a spec group switch fires, also watched while
-- automation is live (each stays on its own list above).
local FOREVER_GROUP_EVENTS = IS_FOREVER and { PLAYER_TALENT_UPDATE = true, ACTIVE_COMBAT_CONFIG_CHANGED = true } or {}
local TALENT_CAST_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }

local EVENT_HANDLERS = {}

EVENT_HANDLERS.PLAYER_ENTERING_WORLD = function(_, initialLogin, reloading)
    if initialLogin or reloading then
        -- Logging in is no entry, and neither is a reload in the open world.
        -- We only note where you are.
        CancelRequests()
        NoteCurrentPlace()
        -- A ride goes on over a reload (PLAYER_LOGOUT below), not over a login. One saved
        -- longer ago is from before the addon was off, and nobody watched the gear since.
        local ride = IS_FOREVER and EllesmereUI.CharData("loadoutRide")
        if ride then
            EllesmereUI.ForgetCharField(EllesmereUI.CharGUID(), "loadoutRide")
            if reloading and time() - ride.at < 300 then
                ridingOn, ridingReturn = true, ride.back
                ridingID, ridingWorn, ridingBase = ride.id, ride.worn, ride.base
                UpdateRequestEvents()
            end
        end
        -- A reload inside an instance checks it like walking in, but always
        -- asks. The place was just noted, so we forget it or the check sees
        -- no change.
        local ctx = GetCurrentInstanceContext()
        if reloading and ctx.inInstance then
            Switch.reloadedIn = ctx.instanceID
            lastPlaceKey = nil
            Switch.CheckEntry()
        elseif ridingOn and not IsMounted() then
            -- The swap back was waiting, or the mount went in the meantime.
            OnMountChanged()
        end
    else
        Switch.CheckEntry()
        ResumeRequests()
    end
    if Runes.Live() and Runes.followOn and not Runes.last then Runes.NoteCurrent() end
    -- Past the login's own loading screen the talent lists are in, so
    -- old data still waiting can convert.
    if Switch.migrating then API._MigrateSaved(not initialLogin) end
    RequestRefresh()
end

EVENT_HANDLERS.ZONE_CHANGED_NEW_AREA = function()
    Switch.CheckEntry()
    ResumeRequests("availability")
    RequestRefresh()
end

-- A delve's data and an instance's difficulty can arrive after the zone
-- events.
EVENT_HANDLERS.WALK_IN_DATA_UPDATE = function() Switch.CheckEntry() end
EVENT_HANDLERS.PLAYER_DIFFICULTY_CHANGED = EVENT_HANDLERS.WALK_IN_DATA_UPDATE

EVENT_HANDLERS.CHALLENGE_MODE_START = function()
    CancelRequests()
end

-- A kill ends the pick and Not now, and the bosses still alive are checked
-- again after combat. A wipe changes nothing.
EVENT_HANDLERS.ENCOUNTER_END = function(_, encounterID, _, _, _, success)
    if issecretvalue(encounterID) or issecretvalue(success) or success ~= 1 then return end
    local ctx = GetCurrentInstanceContext()
    if not (ctx.inInstance and RB.IsSeasonRaid(ctx.instanceID)) then return end
    RB.NoteKill(ctx.instanceID, encounterID)
    raidPick, raidDismissed = nil, nil
    local key = BuildAutoInstanceKey(ctx)
    if InCombatLockdown() then Switch.RecheckAfterCombat(key) else Switch.Recheck(key) end
end

-- The game refuses talents while items move or settle, so a swap's gear waits
-- on its talent request.
function Switch.HoldGear(request, name, reason, manual)
    request.heldGear = { name = name, reason = reason, manual = manual }
    Switch.Trace(request, ("gear set %s waits for the talents"):format(tostring(name)))
end
function Switch.TakeGear(request)
    local gear = request.heldGear
    request.heldGear = nil
    return gear
end
function Switch.EquipHeld(gear)
    if not gear or not GearNeedsSwap(gear.name) then return end
    local request = BeginRequest("gear", gear.name, gear.reason)
    request.manual = gear.manual
    TryEquipSet(request)
end

-- A swap that moving or combat cut off isn't tried again by itself. We ask,
-- and a yes starts it over with the same gear and runes.
function Switch.AskAgain(ask)
    if not Gen("enabled") then return end
    Switch.again = ask
    ask.key = ask.key or BuildAutoInstanceKey(GetCurrentInstanceContext())
    local function Current()
        return Switch.again == ask and ask.key == BuildAutoInstanceKey(GetCurrentInstanceContext())
    end
    local function AfterCombat()
        CombatQueue.Defer("askAgain", function()
            if Current() then Switch.AskAgain(ask) end
        end)
    end
    if ask.combat then
        ask.combat = nil
        AfterCombat()
        return
    end
    local ctx = GetCurrentInstanceContext()
    local lo = not IS_FOREVER and Switch.Shape(API.Saved.Get(ask.loadedID)) or nil
    if not (lo and lo.talent and lo.talent.configID == ask.configID) then lo = nil end
    ShowSwapPrompt(ctx.inInstance and ctx.name or ActivityLabel("world"), ask.gear, ask.stored, function()
        if not Current() then return end
        Switch.again = nil
        if IS_FOREVER then return CheckAndSwap(false, true) end
        Runes.loadedID = ask.loadedID
        API.SwitchToTalentLoadout(ask.specID, ask.configID, ask.gear, ask.runes)
    end, ask.specID ~= GetCurrentSpecID() and ask.specID or nil, ask.runes, lo, { again = AfterCombat })
end
function Switch.Interrupted(request, combat)
    local held = Switch.TakeGear(request)
    local ask = { specID = request.specID, configID = request.configID, stored = request.value,
        gear = held and held.name or (GearFollowLive() and request.placeGear) or nil,
        runes = request.placeRunes, loadedID = Runes.loadedID, combat = combat or InCombatLockdown() }
    FinishRequest(request, true)
    Switch.managerLoad = nil
    -- The cut-off load leaves its own talents behind as unsaved changes.
    local activeID = not IS_FOREVER and C_ClassTalents.GetActiveConfigID()
    if activeID and HasStagedTalentChanges(activeID) == true then pcall(C_Traits.RollbackConfig, activeID) end
    RequestRefresh()
    Switch.AskAgain(ask)
end
-- The same for a spec change on its way to a loadout.
function Switch.SpecInterrupted(why, combat)
    local picked = Switch.pending
    Switch.Drop(why)
    Switch.AskAgain({ specID = picked.specID, configID = picked.configID,
        stored = { configID = picked.configID, specID = picked.specID, name = ConfigName(picked.configID) },
        gear = picked.placeGear, runes = picked.placeRunes, loadedID = Runes.loadedID,
        combat = combat or InCombatLockdown() })
end

-- A pick's gear replaces gear still waiting to go on. One already moving has
-- to finish first.
function Switch.ReplaceGear(placeGear)
    if placeGear and not Switch.GearMoving() then FinishRequest(requests.gear, true) end
end
-- The player picked this loadout, so the place's own swap asks before
-- undoing it. The runes go first, since the game refuses them while items
-- move.
function Switch.PlaceGear(placeGear, placeRunes)
    Runes.ApplyPlace(placeRunes, GetCurrentSpecID())
    Switch.ReplaceGear(placeGear)
    -- The prompt or picker named this gear, so it goes on whatever
    -- Auto-Swap is set to.
    if placeGear and GearNeedsSwap(placeGear) then
        local gearRequest = BeginRequest("gear", placeGear, EllesmereUI.L("your pick"))
        gearRequest.manual = true
        TryEquipSet(gearRequest)
    end
    Switch.playerPickedPlace = BuildPlaceKey(GetCurrentInstanceContext())
end
-- The spec landed on the pick itself, so no load comes and only its gear and
-- runes go on.
function Switch.Applied(picked)
    Switch.landing = nil
    HideSpecChangeWarning()
    Switch.PlaceGear(picked.placeGear, picked.placeRunes)
    Switch.Trace(true, ("spec landed on %s: no talent load, its gear follows"):format(tostring(ConfigName(picked.configID))))
    Switch.OnLoadoutActive("manager", picked.specID, picked.configID)
    -- Without this the settle watch would take the loadout for a new one
    -- and send a second equip over this one.
    Switch.settleSpecID = picked.specID
end
function Switch.Load(specID, configID, placeGear, placeRunes, afterSpec)
    Switch.landing = nil
    Switch.ReplaceGear(placeGear)
    Switch.playerPickedPlace = BuildPlaceKey(GetCurrentInstanceContext())
    local stored = StoreTalentLoadout({ configID = configID, name = ConfigName(configID), specID = specID })
    local request = BeginRequest("talent", stored, EllesmereUI.L("your pick"))
    request.manual = true
    request.placeGear, request.placeRunes, request.afterSpec = placeGear, placeRunes, afterSpec
    if placeGear then Switch.HoldGear(request, placeGear, EllesmereUI.L("your pick"), true) end
    Switch.Trace(true, ("load %s (config %s, spec %s)"):format(tostring(stored.name), tostring(configID), tostring(specID)))
    TryLoadTalentLoadout(request)
end

-- The new spec's talent list can lag its spec event, so the pick waits for
-- it. The spec's own last loadout may still be applying after that, and
-- nothing reports its end. Switch.Resend covers a load lost to it.
function Switch.LandCheck()
    Switch.landQueued = nil
    local picked = Switch.landing
    if not picked then return end
    if InCombatLockdown() then CombatQueue.Defer("talentSwitch", Switch.LandCheck) return end
    local listed = GetTalentLoadoutInfoByID(picked.configID) ~= nil
    local settled = not (CommitCastRunning() or (ns.Folio and ns.Folio.applying))
    local step = Rules.SwitchLoadStep({
        listed = listed, settled = settled, listLoaded = picked.listLoaded,
        specChanged = GetCurrentSpecID() ~= picked.specID,
    })
    Switch.Trace(true, ("wait for the new spec: listed %s, settled %s, list loaded %s -> %s"):format(
        tostring(listed), tostring(settled), tostring(picked.listLoaded), step))
    if step == "load" then
        Switch.Load(picked.specID, picked.configID, picked.placeGear, picked.placeRunes, true)
    elseif step == "drop" then
        Switch.landing = nil
        UpdateRequestEvents()
        HideSpecChangeWarning("talents")
    end
end
-- Looks again next frame, at most once per frame.
function Switch.WakeLanding()
    if Switch.landQueued or not Switch.landing then return end
    Switch.landQueued = true
    C_Timer.After(0, Switch.LandCheck)
end
function Switch.Land(picked)
    Switch.landing = picked
    Switch.WakeLanding()
end
-- Forgets a pick still waiting for its spec, so a later spec change can't
-- load it.
function Switch.Drop(why)
    if not (Switch.pending or Switch.landing) then return end
    Switch.Trace(true, "spec change dropped: " .. why)
    Switch.pending, Switch.landing = nil, nil
    UpdateRequestEvents()
    HideSpecChangeWarning()
end

-- Registered for the player only. It also fires without a spec change
-- (entering an arena, for one): only a new spec ID counts, so a spec event
-- that lands before the zone events of an entry never swallows the entry.
local function OnSpecChanged()
    -- Queued first so it lands before the re-swap's check. We mark the
    -- place now, so that check asks before undoing the player's spec
    -- change even while the new loadout settles.
    if GearFollowLive() and Switch.settleSpecID and GetCurrentSpecID() ~= Switch.settleSpecID then
        Switch.playerPickedPlace = BuildPlaceKey(GetCurrentInstanceContext())
    end
    Switch.QueueLoadoutSettle()
    Switch.WakeLanding()
    local specID = GetCurrentSpecID()
    -- Switch changed spec to reach a loadout. We load that now and skip
    -- the re-swap, which would undo the pick. This comes before the
    -- engine's own spec sighting, which can be stale while nothing is
    -- automated.
    local picked = Switch.pending
    local step = picked and Rules.SwitchOnSpec({ fromSpecID = picked.fromSpecID,
        targetSpecID = picked.specID, currentSpecID = specID })
    if picked then
        Switch.Trace(true, ("spec event: now %s (from %s, want %s) -> %s"):format(tostring(specID),
            tostring(picked.fromSpecID), tostring(picked.specID), tostring(step)))
    end
    if step and step ~= "wait" then
        Switch.pending = nil
        UpdateRequestEvents()
        if step ~= "load" then HideSpecChangeWarning("spec") end
    end
    if step == "load" then
        lastSpecID = specID
        raidPick, raidDismissed = nil, nil
        CancelRequests()
        -- The spec already has the pick selected, so there is no
        -- load to wait for.
        local okSel, selNow = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, picked.specID)
        if Rules.PickAlreadySelected({ selectedConfigID = okSel and selNow or nil, targetConfigID = picked.configID }) then
            Switch.Applied(picked)
            UpdateRequestEvents()
            RequestRefresh()
            return
        end
        -- The panel reads Changing Talents until the pick's load is
        -- sent. From then on its cast shows it.
        ShowSpecChangeWarning("talents", ConfigName(picked.configID), true)
        Switch.Land(picked)
        UpdateRequestEvents()
        RequestRefresh()
        return
    end
    if specID == lastSpecID then return end
    local known = lastSpecID ~= nil
    lastSpecID = specID
    if not known then return end
    -- A new spec has its own loadouts, so neither holds any more.
    raidPick, raidDismissed = nil, nil
    -- WoW Forever: the module's own group switch just landed.
    local own = IS_FOREVER and ownSwitch and ownSwitch.group == ActiveSpecGroup() and ownSwitch or nil
    ownSwitch = nil
    CancelRequests()
    local ctx = GetCurrentInstanceContext()
    if own then
        -- Its gear follows, without another switch.
        lastPlaceKey = BuildPlaceKey(ctx)
        QueueAutoCheck({ gearOnly = true, confirmed = own.confirmed })
    elseif AutomationLive() and Gen("specSwap") and (ctx.inInstance or IS_FOREVER) then
        -- Re-run the swap for the new spec; it covers this place too. On
        -- WoW Forever a group you switched to yourself is never switched
        -- back, and a loadout's gear follows only while it is that group's.
        lastPlaceKey = BuildPlaceKey(ctx)
        QueueAutoCheck(IS_FOREVER and { gearOnly = true } or nil)
    elseif ridingOn and not IsMounted() then
        -- The swap back out of the Riding set was waiting: it goes on.
        OnMountChanged()
    end
    RequestRefresh()
end
EVENT_HANDLERS.PLAYER_SPECIALIZATION_CHANGED = OnSpecChanged

-- A spec change whose cast hasn't started by now never will. One already
-- casting has its own failure event.
EVENT_HANDLERS.PLAYER_REGEN_DISABLED = function()
    HideSpecChangeWarning()
    if Switch.pending and not Switch.pending.castGUID then
        Switch.SpecInterrupted("combat started before its cast", true)
    end
    local request = requests.talent
    if not (request and request.inFlight) or request.casting or request.callingLoad then return end
    if not request.commitCastGUID then
        -- Blizzard's queued load can refuse without a word; one that never
        -- started its commit cast by the time combat starts did not happen.
        Announce(EllesmereUI.Lf("Talent loadout %s did not load.", Bad(request.loadoutName)))
        Switch.Interrupted(request, true)
    else
        CheckTalentCompletion(request, true)
    end
end

EVENT_HANDLERS.PLAYER_MOUNT_DISPLAY_CHANGED = OnMountChanged

-- Registered only while the Riding set still has to come off: what the ride knows,
-- for the session after a reload, in the character roster's "loadoutRide" field.
EVENT_HANDLERS.PLAYER_LOGOUT = function()
    if requests.gear then DropRequest(requests.gear) end -- a swap back that waits is owed again
    local ride = ridingOn and EllesmereUI.CharData("loadoutRide", true)
    if not ride then return end
    ride.at, ride.back = time(), ridingReturn
    ride.id, ride.worn, ride.base = ridingID, ridingWorn, ridingBase
end

EVENT_HANDLERS.PLAYER_STOPPED_MOVING = function()
    ResumeRequests("availability")
    Switch.NoteTalentEvent()
end
EVENT_HANDLERS.PLAYER_UPDATE_RESTING = EVENT_HANDLERS.PLAYER_STOPPED_MOVING
-- A channel's end is its own event (a cast's is UNIT_SPELLCAST_STOP, below).
EVENT_HANDLERS.UNIT_SPELLCAST_CHANNEL_STOP = EVENT_HANDLERS.PLAYER_STOPPED_MOVING

EVENT_HANDLERS.ADDON_RESTRICTION_STATE_CHANGED = function(_, restriction, state)
    -- Only the lift of the restriction the talent swap waits on resumes it.
    -- The probe reads false during this dispatch, so the re-check runs next
    -- frame.
    local request = requests.talent
    if not request or issecretvalue(restriction) or issecretvalue(state) then return end
    if request.waitReason == "restricted" and state == Enum.AddOnRestrictionState.Inactive
        and restriction == Enum.AddOnRestrictionType[request.restriction] then
        ScheduleRequest(request)
    end
end

EVENT_HANDLERS.PLAYER_ALIVE = function()
    -- PLAYER_ALIVE also fires on release, when you are still a ghost.
    if not UnitIsDeadOrGhost("player") then ResumeRequests("alive") end
end
EVENT_HANDLERS.PLAYER_UNGHOST = EVENT_HANDLERS.PLAYER_ALIVE

EVENT_HANDLERS.CONFIG_COMMIT_FAILED = function(_, configID)
    TalentCommitFailed(requests.talent, configID)
    Switch.WakeLanding() -- it may have waited on a rune commit
end
-- The last event a talent or spec change sends.
EVENT_HANDLERS.SPELLS_CHANGED = function()
    Switch.WakeLanding()
    Switch.NoteTalentEvent()
    local request = requests.talent
    if request and request.waitReason == "availability" then ScheduleRequest(request) end
end
EVENT_HANDLERS.SPECIALIZATION_CHANGE_CAST_FAILED = function()
    if not Switch.pending then return end
    Switch.SpecInterrupted("the game says its cast failed")
    Print(EllesmereUI.L("Specialization change cancelled."))
end

local function OnTalentTreeEvent()
    local request = requests.talent
    if request and request.inFlight then ScheduleRequest(request, true) end
end
EVENT_HANDLERS.PLAYER_TALENT_UPDATE = function()
    OnTalentTreeEvent()
    Switch.NoteTalentEvent()
end
EVENT_HANDLERS.TRAIT_NODE_CHANGED = OnTalentTreeEvent
EVENT_HANDLERS.TRAIT_TREE_CHANGED = OnTalentTreeEvent
-- WoW Forever: a spec group switch (ours or yours) is a spec change. It also
-- fires ACTIVE_COMBAT_CONFIG_CHANGED, handled with the catalog events.
if IS_FOREVER then
    local function OnForeverTalentEvent()
        OnTalentTreeEvent()
        OnSpecChanged()
    end
    EVENT_HANDLERS.PLAYER_TALENT_UPDATE = OnForeverTalentEvent
end

-- Player casts: the talent commit cast, and the end of any cast an
-- availability wait (gear held by a cast) is waiting on.
--
-- Where the game can't say which spell is a spec change, we take the first
-- cast to start after SetSpecialization.
function Switch.CastEvent(event, unit, castGUID, spellID)
    if not Switch.pending or issecretvalue(unit) or issecretvalue(castGUID) or unit ~= "player" then return end
    local specCast
    if IsSpecializationActivateSpell and not issecretvalue(spellID) and spellID then
        specCast = IsSpecializationActivateSpell(spellID) and true or false
    end
    local step = Rules.SwitchCastStep({ event = event, castGUID = castGUID, specCast = specCast,
        pendingGUID = Switch.pending.castGUID })
    if step ~= "none" then Switch.Trace(true, ("spec cast %s -> %s"):format(event, step)) end
    if step == "track" then
        Switch.pending.castGUID = castGUID
        ShowSpecChangeWarning("spec", EllesmereUI.Lf("%s, then %s", SpecName(Switch.pending.specID),
            ConfigName(Switch.pending.configID) or "?"))
    elseif step == "drop" then
        Switch.SpecInterrupted("its cast failed")
        Print(EllesmereUI.L("Specialization change cancelled."))
    end
end

local function OnCastEvent(event, unit, castGUID, spellID)
    Switch.CastEvent(event, unit, castGUID, spellID)
    TalentCastEvent(event, unit, castGUID, spellID)
    if event == "UNIT_SPELLCAST_STOP" then
        ResumeRequests("availability")
        Switch.NoteTalentEvent()
        -- A talent commit may have just ended, so its loadout could
        -- be active now.
        if not issecretvalue(spellID)
            and spellID == Constants.TraitConsts.COMMIT_COMBAT_TRAIT_CONFIG_CHANGES_SPELL_ID then
            Switch.QueueLoadoutSettle()
        end
    end
end
for i = 1, #TALENT_CAST_EVENTS do EVENT_HANDLERS[TALENT_CAST_EVENTS[i]] = OnCastEvent end

EVENT_HANDLERS.EQUIPMENT_SWAP_FINISHED = function(_, completed, setID)
    if issecretvalue(setID) or issecretvalue(completed) then return end
    local request = requests.gear
    if setID and setID == ridingID then
        ridingWorn, lastSetID, ridingBase = true, setID, nil
    elseif setID and setID ~= lastSetID and not (request and request.setID == setID) then
        -- Not a swap of ours: you put it on. The Riding set still has to come off,
        -- though, while pieces you carry are not on (in combat few of them go on) and
        -- this is the set to go back to, or it failed with the Riding set on whole.
        local name, _, _, _, numItems, numEquipped, _, numLost = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local owed = name and numEquipped + numLost < numItems
            and (name == (request and request.fromRiding or ridingReturn)
                or (not completed and ridingWorn ~= false and ridingID and RidingWhole()))
        if not owed then
            lastSetID = setID
            -- Beside it only while there is a set to go back to that takes it off.
            local back = request and request.fromRiding or ridingReturn
            back = back and GetEquipmentSetIDByName(back)
            if TakesRidingOff(setID) or not (back and TakesRidingOff(back)) then ridingWorn = false
            elseif ridingWorn ~= false then ridingWorn = "beside" end
            -- The set to go back to, should the Riding set go on again in this ride.
            if ridingOn and (not ridingReturn or TakesRidingOff(setID)) then ridingReturn = name end
            -- A set from before the ride that still waits gives way to it. Where the
            -- Riding set is still to come off, the way back is asked about anew.
            if request and request.swapBack and not request.verifying then
                DropRequest(request)
                if ridingOn and not IsMounted() then OnMountChanged() end
            end
        end
    end
    if not (request and request.verifying) then return end
    -- Any finished swap settles this, even another set's that took over.
    request.swapFinished = true
    request.swapResult = completed and (setID == nil or setID == request.setID) or false
    ScheduleRequest(request, true)
end

-- Combat and resurrection waits have their own wake-up event.
local function OnGearChange()
    local request = requests.gear
    if request and (request.verifying or request.waitReason == "catalog" or request.waitReason == "availability") then
        ScheduleRequest(request)
    end
end
EVENT_HANDLERS.BAG_UPDATE_DELAYED = OnGearChange
EVENT_HANDLERS.PLAYER_EQUIPMENT_CHANGED = OnGearChange
EVENT_HANDLERS.EQUIPMENT_SETS_CHANGED = function()
    OnGearChange()
    RequestRefresh()
end

local function OnTalentCatalog(event, configID)
    if event == "TRAIT_CONFIG_LIST_UPDATED" or event == "TRAIT_CONFIG_CREATED" then Switch.Relink() end
    if event == "TRAIT_CONFIG_UPDATED" then Runes.OnFolioUpdate(configID) end
    Switch.QueueLoadoutSettle()
    if Switch.landing and event == "TRAIT_CONFIG_LIST_UPDATED" then Switch.landing.listLoaded = true end
    Switch.WakeLanding()
    Switch.NoteTalentEvent()
    if Switch.migrating and event == "TRAIT_CONFIG_LIST_UPDATED" then API._MigrateSaved(true) end
    local request = requests.talent
    if request then
        if event == "TRAIT_CONFIG_UPDATED" and request.inFlight then
            TalentCommitUpdated(request, configID)
        elseif event == "TRAIT_CONFIG_DELETED" and not issecretvalue(configID) and configID == request.configID then
            FinishRequest(request)
        elseif request.inFlight then
            ScheduleRequest(request, true)
        elseif request.waitReason == "catalog" or request.waitReason == "availability" then
            ScheduleRequest(request)
        end
    end
    RequestRefresh()
    if IS_FOREVER and event == "ACTIVE_COMBAT_CONFIG_CHANGED" then OnSpecChanged() end
end
for i = 1, #TALENT_CATALOG_EVENTS do EVENT_HANDLERS[TALENT_CATALOG_EVENTS[i]] = OnTalentCatalog end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if Switch.tracing then Switch.TraceEvent(event, ...) end
    local handler = EVENT_HANDLERS[event]
    if handler then handler(event, ...) end
end)

local registeredEvents = {}
local function SetEventState(event, wanted, playerOnly)
    wanted = wanted and true or false
    if (registeredEvents[event] or false) == wanted then return end
    registeredEvents[event] = wanted or nil
    if not wanted then
        eventFrame:UnregisterEvent(event)
    elseif playerOnly then
        eventFrame:RegisterUnitEvent(event, "player")
    else
        eventFrame:RegisterEvent(event)
    end
end

-- Each event is registered only for the phase that uses it.
UpdateRequestEvents = function()
    local gear, talent = requests.gear, requests.talent
    -- Context: live automation or a pending swap. Coming back on, they start
    -- from where you are, so the next zone event compares against a current
    -- place. The open page needs no zone event (it shows no place), only the
    -- spec: its talent list and its first card are your spec's.
    local context = AutomationLive() or gear or talent
    local specWatch = context or pageShown
    if context and not Switch.contextOn then NoteCurrentPlace() end
    Switch.contextOn = context and true or false
    local landing, migrating = Switch.landing, Switch.migrating
    SetEventState("PLAYER_ENTERING_WORLD", context or migrating)
    SetEventState("ZONE_CHANGED_NEW_AREA", context)
    SetEventState("PLAYER_DIFFICULTY_CHANGED", context)
    SetEventState("CHALLENGE_MODE_START", context)
    SetEventState("WALK_IN_DATA_UPDATE", not IS_FOREVER and context)
    -- Boss kills only matter in a season raid.
    local here = not IS_FOREVER and AutomationLive() and GetCurrentInstanceContext()
    SetEventState("ENCOUNTER_END", here and here.inInstance and here.instanceType == "raid" and RB.IsSeasonRaid(here.instanceID) or false)
    SetEventState("PLAYER_MOUNT_DISPLAY_CHANGED", RidingWatchWanted())
    SetEventState("PLAYER_LOGOUT", ridingOn or (gear and gear.fromRiding))
    local follow = Runes.FollowLive()
    -- When the watch turns on, the active loadout is the baseline and
    -- not a change to follow.
    if follow and not Runes.followOn then
        Switch.NoteActiveLoadout()
        if Runes.Live() then Runes.NoteCurrent() end
    end
    Runes.followOn = follow
    SetEventState("PLAYER_SPECIALIZATION_CHANGED", specWatch or follow or Switch.pending or landing, true)
    -- Catalogs: a request on that channel, or the open page.
    SetEventState("EQUIPMENT_SETS_CHANGED", gear or pageShown)
    for i = 1, #TALENT_CATALOG_EVENTS do
        local event = TALENT_CATALOG_EVENTS[i]
        SetEventState(event, talent or pageShown or follow or landing
            or (migrating and event == "TRAIT_CONFIG_LIST_UPDATED") or (FOREVER_GROUP_EVENTS[event] and specWatch))
    end
    -- Gear: while a swap is verified, or waits on the catalog or availability. A
    -- finished set swap is also heard while riding, for one you make by hand.
    local gearWait = gear and (gear.verifying or gear.waitReason == "catalog" or gear.waitReason == "availability")
    SetEventState("EQUIPMENT_SWAP_FINISHED", ridingOn or (gear and (gear.verifying or gear.swapBack)))
    SetEventState("BAG_UPDATE_DELAYED", gearWait)
    SetEventState("PLAYER_EQUIPMENT_CHANGED", gearWait)
    -- Talents: while a load is in flight.
    local inFlight = talent and talent.inFlight
    for i = 1, #TALENT_REQUEST_EVENTS do
        local event = TALENT_REQUEST_EVENTS[i]
        SetEventState(event, inFlight or (FOREVER_GROUP_EVENTS[event] and specWatch))
    end
    SetEventState("PLAYER_REGEN_DISABLED", inFlight or Switch.pending)
    SetEventState("CONFIG_COMMIT_FAILED", inFlight or landing)
    SetEventState("SPECIALIZATION_CHANGE_CAST_FAILED", Switch.pending)
    -- A talent load the game has yet to start and a Switch pick both
    -- wake on this.
    SetEventState("SPELLS_CHANGED", not IS_FOREVER and (inFlight or landing
        or (talent and talent.waitReason == "availability")))
    -- Movement, resting and the end of a cast can each end an
    -- availability wait.
    local availability = landing or (gear and gear.waitReason == "availability")
        or (talent and talent.waitReason == "availability")
    for i = 1, #TALENT_CAST_EVENTS do
        local event = TALENT_CAST_EVENTS[i]
        SetEventState(event, inFlight or (availability and event == "UNIT_SPELLCAST_STOP")
            or (follow and event == "UNIT_SPELLCAST_STOP")
            or (Switch.pending and (event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_FAILED"
                or event == "UNIT_SPELLCAST_INTERRUPTED")), true)
    end
    SetEventState("UNIT_SPELLCAST_CHANNEL_STOP", availability, true)
    SetEventState("PLAYER_STOPPED_MOVING", availability or inFlight)
    SetEventState("PLAYER_UPDATE_RESTING", availability)
    SetEventState("ADDON_RESTRICTION_STATE_CHANGED", talent and talent.waitReason == "restricted")
    local alive = (gear and gear.waitReason == "alive") or (talent and talent.waitReason == "alive")
    SetEventState("PLAYER_ALIVE", alive)
    SetEventState("PLAYER_UNGHOST", alive)
end

-- /elm opens the tab, one frame later so the panel build stays out of the
-- chat edit box's execution; the tab is selected once the page is up.
local function OpenSettingsPage()
    if InCombatLockdown() then
        EllesmereUI.PrintError(EllesmereUI.L("Cannot open options during combat."))
        return
    end
    EllesmereUI:ShowModule(ADDON_NAME)
    C_Timer.After(0, function()
        if EllesmereUI:GetActiveModule() == ADDON_NAME and EllesmereUI:GetActivePage() ~= PAGE_NAME then
            EllesmereUI:SelectPage(PAGE_NAME)
        end
    end)
end
SLASH_EUILOADOUTMANAGER1 = "/elm"
-- /elm preview shows the real windows with sample text, or what applies
-- here. Nothing swaps. step has the tag that follows the title and done,
-- which hears "pick" or how the window closed.
function Switch.PreviewRaid(step)
    local ctx = GetCurrentInstanceContext()
    local instanceID = ctx.inInstance and RB.IsSeasonRaid(ctx.instanceID) and ctx.instanceID or nil
    if not instanceID then
        local raids = RB.SeasonRaids()
        instanceID = raids[1] and raids[1].id
    end
    local list = instanceID and Switch.PickerRows(Switch.BossChoices(instanceID, RB.Bosses(instanceID))) or {}
    -- The picker only opens with two or more choices.
    if #list < 2 then
        local spec = GetCurrentSpecID()
        local specName, icon = SpecName(spec), spec and Switch.SpecIcon(spec)
        list = {
            { name = EllesmereUI.L("Sample loadout"), spec = specName, icon = icon,
                talents = EllesmereUI.L("Sample talents"), gear = EllesmereUI.L("Sample gear"),
                bosses = EllesmereUI.L("Boss one") .. "\n" .. EllesmereUI.L("Boss two") },
            { name = EllesmereUI.L("Other loadout"), spec = specName, icon = icon,
                talents = EllesmereUI.L("Other talents"), gear = EllesmereUI.L("Other gear"),
                bosses = EllesmereUI.L("Boss three"), current = true },
        }
    end
    local shown = ns.LoadoutPrompt.Show({
        title = EllesmereUI.L("Raid Loadout") .. step.tag,
        subtitle = instanceID and InstanceName(instanceID) or EllesmereUI.L("Raid"),
        choices = list,
        onPick = function(i)
            Print(EllesmereUI.Lf("Preview: would load %s.", Hi(list[i].name)))
            if step.done then step.done("pick") end
        end,
        onDismiss = function(why)
            if why ~= "combat" then Print(EllesmereUI.L("Preview: Not now.")) end
            if step.done then step.done(why) end
        end,
    })
    if not shown then Print(EllesmereUI.L("Cannot preview in combat.")) end
end

-- A sample place of each kind, by the game's name where we have one.
function Switch.PreviewWhere(kind)
    local first
    if (kind == "dungeon" or kind == "spec") and not IS_FOREVER then first = API.SeasonDungeons()[1] end
    if kind == "arena" then first = API.PvpMaps("arena")[1] end
    if kind == "battleground" then first = API.PvpMaps("pvp")[1] end
    if first then return first.name end
    if kind == "arena" then return EllesmereUI.L("Arenas") end
    local labels = { battleground = "pvp", timewalking = "tw", spec = "dungeon" }
    return ActivityLabel(labels[kind] or kind)
end

-- The swap prompt as one kind of place shows it, with your first saved
-- loadout or a sample. Riding is gear only, and spec offers another spec.
function Switch.PreviewPlace(kind, step)
    if InCombatLockdown() then return Print(EllesmereUI.L("Cannot preview in combat.")) end
    if kind == "raid" and not IS_FOREVER then return Switch.PreviewRaid(step) end
    local lo = Switch.Shape((API.Saved.List() or NO_ENTRIES)[1])
    local gear, talent = lo and lo.gear, lo and lo.talent
    if kind == "riding" then lo, talent = nil, nil end
    if not gear and not talent then
        gear = EllesmereUI.L("Sample gear")
        talent = kind ~= "riding" and { name = EllesmereUI.L("Sample talents") } or nil
        lo = nil
    end
    local toSpec
    if kind == "spec" then
        for _, s in ipairs(GetSpecList()) do
            if s.id ~= GetCurrentSpecID() then toSpec = s.id break end
        end
    end
    ShowSwapPrompt(Switch.PreviewWhere(kind), gear, talent, function()
        Print(EllesmereUI.L("Preview: would swap now."))
    end, toSpec, lo and lo.runes, lo, step)
end

-- Steps through every kind of place. Picking the row or Not now goes on to
-- the next, and Escape or combat stops.
function Switch.PreviewAll()
    if InCombatLockdown() then return Print(EllesmereUI.L("Cannot preview in combat.")) end
    local kinds = Rules.PreviewKinds(IS_FOREVER)
    local function Show(i)
        if i > #kinds then return Print(EllesmereUI.L("Preview: that was the last one.")) end
        Switch.PreviewPlace(kinds[i], {
            tag = " (" .. EllesmereUI.Lf("preview %d/%d", i, #kinds) .. ")",
            done = function(why)
                if why == "pick" or why == "user" then Show(i + 1) end
            end,
        })
    end
    Show(1)
end

function Switch.PreviewSwap()
    if InCombatLockdown() then return Print(EllesmereUI.L("Cannot preview in combat.")) end
    local ctx = GetCurrentInstanceContext()
    local act = ActivityFor(ctx)
    local where = ctx.inInstance and ctx.name or ActivityLabel(act or "world")
    -- Falls back to the first saved loadout.
    local lo = act and PlaceLoadoutFor(ctx, act) or Switch.Shape((API.Saved.List() or NO_ENTRIES)[1])
    local gear, talent = lo and lo.gear, lo and lo.talent
    local spec = talent and tonumber(talent.specID)
    local toSpec = spec and spec ~= GetCurrentSpecID() and spec or nil
    if not gear and not talent then
        gear, talent = EllesmereUI.L("Sample gear"), { name = EllesmereUI.L("Sample talents") }
    end
    ShowSwapPrompt(where, gear, talent, function()
        Print(EllesmereUI.L("Preview: would swap now."))
    end, toSpec, lo and lo.runes, lo, { tag = " (" .. EllesmereUI.L("preview") .. ")" })
end

SlashCmdList.EUILOADOUTMANAGER = function(msg)
    local command = Rules.SlashCommand(msg)
    if not IS_FOREVER and command == "trace" then
        Switch.tracing = not Switch.tracing
        print("|cff0cd29fELM trace|r " .. (Switch.tracing and "on" or "off") .. " (/elm trace copy: copy it)")
        return
    end
    if not IS_FOREVER and command == "trace copy" then return Switch.CopyTrace() end
    if not IS_FOREVER and command == "save" and API.PromptSaveLoadout then
        API.PromptSaveLoadout()
        return
    end
    if command == "preview all" then return Switch.PreviewAll() end
    if not IS_FOREVER and command == "preview swap" then return Switch.PreviewSwap() end
    local kind = command:match("^preview (%a+)$")
    if kind then
        for _, k in ipairs(Rules.PreviewKinds(IS_FOREVER)) do
            if k == kind then return Switch.PreviewPlace(kind, { tag = " (" .. EllesmereUI.L("preview") .. ")" }) end
        end
        return Print(EllesmereUI.Lf("Previews: /elm preview all, or one of %s.",
            table.concat(Rules.PreviewKinds(IS_FOREVER), ", ")))
    end
    -- ns.LoadoutTour only exists once the options addon has loaded.
    if command == "tour" then
        C_Timer.After(0, function()
            OpenSettingsPage()
            if ns.LoadoutTour and not InCombatLockdown() then ns.LoadoutTour.Start(true) end
        end)
        return
    end
    C_Timer.After(0, OpenSettingsPage)
end

-- /euiresethint also brings back the setup checklist and the first-time
-- tour.
hooksecurefunc(SlashCmdList, "EUIRESETHINT", function()
    if not EllesmereUIDB then return end
    EllesmereUIDB.loadoutChecklistHidden = nil
    EllesmereUIDB.loadoutTourSeen = nil
end)

-- -----------------------------------------------------------------------------
-- ns.Loadouts: everything the tab drives
-- -----------------------------------------------------------------------------

-- The GENERAL settings as the tab reads and writes them (account-wide).
local DB_VIEW = setmetatable({}, {
    __index = function(_, key) return Gen(key) end,
    __newindex = function(_, key, value) SetGen(key, value) end,
})
function API.DB() return DB_VIEW end

-- The tab reports when it is on screen: the catalog and spec events that
-- keep its pickers and cards live are registered only then, or for a pending swap.
function API.SetPageShown(shown)
    shown = shown and true or false
    if pageShown == shown then return end
    pageShown = shown
    if shown and Switch.migrating then API._MigrateSaved(true) end
    if shown then Switch.Relink() end
    UpdateRequestEvents()
end

-- Listings
function API.GetSpecList() return GetSpecList() end
function API.SpecName(specID) return SpecName(specID) end
function API.GetCurrentSpecID() return GetCurrentSpecID() end
function API.BucketKey() return BucketKey() end
function API.ListEquipmentSets() return ListEquipmentSetsDetailed() end
function API.ListTalentLoadouts() return ListTalentLoadouts() end
function API.StoreTalentLoadout(loadout) return StoreTalentLoadout(loadout) end
function API.TalentDisplayName(stored) return TalentDisplayName(stored) end
function API.ActivityLabel(key) return ActivityLabel(key) end
function API.ActivityOrder() return ACTIVITY_ORDER end
-- Every bucket's loadouts, read only: { [bucket] = { loadout, ... } }.
function API.Buckets()
    local store = Store(false)
    return type(store) == "table" and store or NO_ENTRIES
end
-- The loadout that a new one would take act from. talentKey is the new one's
-- talents, since WoW Forever files a loadout under its talents' spec group.
function API.HolderOf(act, talentKey)
    if not act then return nil end
    local id = tonumber(talentKey)
    return HeldIn(act == "riding" and SHARED_BUCKET or (id and id < 0 and id) or BucketKey(), act)
end
function API.GearMissing(name) return GearMissing(name) end
function API.TalentMissing(stored) return TalentMissing(stored) end

-- This season's Mythic+ dungeons, { id = instance ID, name } in name order,
-- from the game's own season list, kept once it answers; until then the
-- Talent Reminders zone list's dungeons stand in.
local seasonDungeons
function API.SeasonDungeons()
    if seasonDungeons then return seasonDungeons end
    local list, seen = {}, {}
    local ok, maps = pcall(C_ChallengeMode.GetMapTable)
    local fromGame = ok and type(maps) == "table" and #maps > 0
    if fromGame then
        for _, mapID in ipairs(maps) do
            local okInfo, _, _, _, _, _, instanceID = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
            if okInfo and type(instanceID) == "number" and not seen[instanceID] then
                seen[instanceID] = true
                list[#list + 1] = { id = instanceID, name = InstanceName(instanceID) }
            end
        end
    end
    if #list == 0 then
        fromGame = false
        for _, z in ipairs(_G._EABR_TALENT_REMINDER_ZONES or NO_ENTRIES) do
            if z.type == "dungeon" and z.instanceID and not seen[z.instanceID] then
                seen[z.instanceID] = true
                list[#list + 1] = { id = z.instanceID, name = InstanceName(z.instanceID) }
            end
        end
    end
    table.sort(list, ByNameLowerAsc)
    if fromGame then seasonDungeons = list end
    return list
end

-- The arenas (kind "arena") or battlegrounds ("pvp") of the Talent Reminders
-- zone list, { id = instance ID, name } in name order, by the game's names;
-- kept once every name has loaded.
local pvpMaps = {}
function API.PvpMaps(kind)
    if pvpMaps[kind] then return pvpMaps[kind] end
    local list, named = {}, true
    for _, z in ipairs(_G._EABR_TALENT_REMINDER_ZONES or NO_ENTRIES) do
        if z.type == kind and z.instanceID then
            local name = GetRealZoneText(z.instanceID)
            if not name or name == "" then named = false end
            list[#list + 1] = { id = z.instanceID, name = InstanceName(z.instanceID) }
        end
    end
    table.sort(list, ByNameLowerAsc)
    if named then pvpMaps[kind] = list end
    return list
end

-- Retail only. A raid's bosses are empty until the journal answers.
function API.SeasonRaids() return IS_FOREVER and NO_ENTRIES or RB.SeasonRaids() end
function API.RaidBosses(instanceID) return IS_FOREVER and NO_ENTRIES or RB.Bosses(instanceID) end
function API.BossAct(instanceID, encounterID) return Rules.BossAct(instanceID, encounterID) end

-- Where you are, as Talent Reminders name it. GetTime() is fixed within a
-- frame, so this reads the context once per frame.
local pageCtx, pageCtxStamp = {}, nil
function API.Activity()
    local now = GetTime()
    if pageCtxStamp ~= now then
        pageCtxStamp = now
        ReadContext(pageCtx)
    end
    return (not pageCtx.inInstance or pageCtx.instanceID) and ActivityFor(pageCtx, true) or nil
end

-- An edit is new intent: an automatic swap in flight ends, and a Riding
-- loadout added or deleted turns the mount event on or off.
local function Edited()
    raidPick = nil -- the picked loadout may have changed or gone
    CancelRequests()
    UpdateRequestEvents()
end
-- The saved loadouts' writes end the same way.
API._Edited = Edited
function API.AddLoadout(gear, talent, acts)
    local ok, why, key = AddLoadout(gear, talent, acts)
    if ok then Edited() end
    return ok, why, key
end
-- A raid boss falls back to the raid's own pick.
function API.DefaultKeyOf(act)
    if Rules.ParseBossAct(act) then return "raid" end
    return Rules.DefaultKeyOf(act)
end
function API.DeleteLoadout(key, index)
    local ok = DeleteLoadouts(key, index)
    if ok then Edited() end
    return ok
end
function API.ClearBucket(key)
    local ok = DeleteLoadouts(key, nil)
    if ok then Edited() end
    return ok
end

-- Sorted by name (retail).
function API.ListTalentLoadoutsForSpec(specID)
    local list = {}
    if IS_FOREVER or not specID then return list end
    local ok, ids = pcall(C_ClassTalents.GetConfigIDsBySpecID, specID)
    if not ok or type(ids) ~= "table" then return list end
    for _, configID in ipairs(ids) do
        local name = ConfigName(configID)
        if name then list[#list + 1] = { configID = configID, name = name } end
    end
    table.sort(list, ByNameLowerAsc)
    return list
end
-- Nil when the spec has none selected. A load still casting has its loadout
-- selected already, but until it lands the one before it is on.
function API.ActiveTalentConfig(specID)
    if IS_FOREVER or not specID then return nil end
    local loading = requests.talent
    if loading and loading.movedFrom and loading.specID == specID then return loading.movedFrom.configID end
    local ok, configID = pcall(C_ClassTalents.GetLastSelectedSavedConfigID, specID)
    return ok and configID or nil
end
function API.ConfigName(configID) return ConfigName(configID) end
-- A gear-only loadout is never active.
function API.LoadoutActive(id)
    local lo = API.Saved and API.Saved.Get(id)
    if IS_FOREVER or not (lo and lo.configID and lo.specID) then return false end
    return Rules.LoadoutActive(lo.specID, GetCurrentSpecID(), API.ActiveTalentConfig(lo.specID), lo.configID) and true or false
end
function API.Relink() Switch.Relink() end
-- Both are false while the game's lists are still loading.
function API.SavedTalentMissing(configID) return not IS_FOREVER and Switch.TalentMissing(configID) or false end
function API.SavedGearMissing(setName) return not IS_FOREVER and Switch.GearMissing(setName) or false end
-- Omnium Folio runes (retail).
function API.FolioUnlocked() return ns.Folio.ConfigID() ~= nil end
-- Changes spec first when the loadout is another spec's. Returns
-- Rules.SwitchStep's answer, or "failed". placeGear and placeRunes go on
-- once the talents land.
function API.SwitchToTalentLoadout(specID, configID, placeGear, placeRunes)
    specID, configID = tonumber(specID), tonumber(configID)
    if IS_FOREVER or not (specID and configID) then return "failed" end
    -- A new pick replaces a question still open or waiting for combat.
    Switch.again = nil
    CloseSwapPrompt()
    local current = GetCurrentSpecID()
    local step = Rules.SwitchStep({
        inCombat = InCombatLockdown(), currentSpecID = current, targetSpecID = specID,
        activeConfigID = API.ActiveTalentConfig(current),
        targetConfigID = configID, loading = requests.talent ~= nil,
    })
    Switch.Trace(true, ("Switch: spec %s -> %s, config %s -> %s"):format(tostring(current), tostring(specID),
        tostring(configID), tostring(step)))
    if step ~= "combat" then Switch.Drop("a newer pick") end
    if step == "load" then
        Switch.Load(specID, configID, placeGear, placeRunes)
    elseif step == "spec" then
        local index
        local _, _, classID = UnitClass("player")
        for i = 1, C_SpecializationInfo.GetNumSpecializationsForClassID(classID) or 0 do
            if C_SpecializationInfo.GetSpecializationInfo(i) == specID then index = i break end
        end
        if not index then return "failed" end
        local pending = { specID = specID, configID = configID, fromSpecID = current, placeGear = placeGear,
            placeRunes = placeRunes }
        Switch.pending = pending
        UpdateRequestEvents()
        -- If accepted, the spec event, the cast's failure, combat or
        -- a change of place ends it.
        local ok, accepted = pcall(C_SpecializationInfo.SetSpecialization, index)
        if not ok or accepted == false then
            if Switch.pending == pending then Switch.Drop("the game refused it") end
            return "failed"
        end
    end
    return step
end
-- Loads the talents, then the runes and gear. A gear-only loadout skips the
-- talents. Returns "gear", "failed" or Rules.SwitchStep's answer.
function API.SwitchToLoadout(id)
    Switch.Relink()
    local lo = API.Saved and API.Saved.Get(id)
    if IS_FOREVER or not lo then return "failed" end
    Runes.loadedID = id
    local specID = lo.configID and (lo.specID or ConfigSpec(lo.configID)) or nil
    if not specID then
        if not lo.gear then return "failed" end
        if InCombatLockdown() then return "combat" end
        Switch.Trace(true, ("Switch: gear-only loadout %s, set %s"):format(tostring(lo.name), tostring(lo.gear)))
        Switch.PlaceGear(lo.gear, lo.runes)
        return "gear"
    end
    local step = API.SwitchToTalentLoadout(specID, lo.configID, lo.gear, lo.runes)
    -- No load comes when its talents are already on.
    if step == "active" then Switch.PlaceGear(lo.gear, lo.runes) end
    return step
end
function API.SetRunesFollowTalents(value)
    SetGen("runesFollowTalents", value and true or false)
    Switch.NoteActiveLoadout()
    if Runes.Live() then Runes.NoteCurrent() end
    UpdateRequestEvents()
    RequestRefresh()
end
function API.SetGearFollowsTalents(value)
    SetGen("gearFollowsTalents", value and true or false)
    Switch.NoteActiveLoadout()
    UpdateRequestEvents()
    RequestRefresh()
end

-- The button isn't built or hooked until this is on.
function API.SetSaveButton(value)
    SetGen("saveButton", value and true or false)
    if API._OnEnabled then API._OnEnabled() end
end

-- The master switch also decides which events are registered: route through here.
function API.SetEnabled(value)
    CancelRequests()
    SetGen("enabled", value and true or false)
    if value then
        API._MigrateSaved(true)
    else
        Switch.pending, Switch.landing, Switch.migrating = nil, nil, nil
        ridingOn, ridingReturn = nil, nil
        HideSpecChangeWarning()
    end
    if API._OnEnabled then API._OnEnabled() end
    NoteCurrentPlace()
    Switch.NoteActiveLoadout()
    UpdateRequestEvents()
    RequestRefresh()
end

-- The Auto-Swap dropdown: "ask", "gear", "talent" or "both".
function API.GetSwapMode()
    if Gen("askBeforeSwap") then return "ask" end
    local gear, talent = Gen("gearEnabled"), Gen("talentEnabled")
    if gear and not talent then return "gear" end
    if talent and not gear then return "talent" end
    return "both"
end
function API.SetSwapMode(mode)
    local m = SWAP_MODES[mode]
    if not m then return end
    local wasLive = AutomationLive()
    SetGen("gearEnabled", m[1])
    SetGen("talentEnabled", m[2])
    SetGen("askBeforeSwap", m[3])
    -- A channel switched off ends its automatic request, and RequestIsCurrent
    -- does that. Leaving Ask closes an open prompt without swapping, and the
    -- next swap runs on its own.
    for _, kind in ipairs(REQUEST_KINDS) do RequestIsCurrent(requests[kind]) end
    if not m[1] then ridingOn, ridingReturn = nil, nil end
    if not m[3] then CloseSwapPrompt() end
    if not wasLive and AutomationLive() then NoteCurrentPlace() end
    UpdateRequestEvents()
    RequestRefresh()
end

function API.SetQueueInCombat(value)
    SetGen("queueInCombat", value and true or false)
    if not value then
        for _, kind in ipairs(REQUEST_KINDS) do
            local request = requests[kind]
            if request and request.waitReason == "combat" then FinishRequest(request) end
        end
    end
end

-- We keep the old Announce Swaps In Chat toggle in step. It decides where no
-- level is stored yet.
function API.GetChatLevel() return ChatLevel() end
function API.SetChatLevel(level)
    level = Rules.ChatLevel(level, true)
    SetGen("chatLevel", level)
    SetGen("announce", level == "all")
end
-- Lets the rest of the module print under the same chat setting. kind is
-- "info" or "warning".
function API.Say(msg, kind)
    if Rules.ChatAllowed(ChatLevel(), kind or "info") then Say(msg) end
end

function API.SetSpecWarning(value)
    SetGen("specWarning", value and true or false)
    if not value then HideSpecChangeWarning() end
end

-- The AuraBuff Reminders module reset: the account-wide GENERAL settings and
-- this character's loadouts go (other characters keep theirs).
function API.ResetAll()
    CancelRequests()
    Switch.pending, Switch.landing, Switch.migrating = nil, nil, nil
    ridingOn, ridingReturn = nil, nil
    EllesmereUIDB.loadoutManager = nil
    if API._OnEnabled then API._OnEnabled() end
    local guid = EllesmereUI.CharGUID()
    if guid then
        EllesmereUI.ForgetCharField(guid, "loadouts")
        EllesmereUI.ForgetCharField(guid, "talentGear")
        EllesmereUI.ForgetCharField(guid, "savedLoadouts")
        EllesmereUI.ForgetCharField(guid, "places")
    end
    NoteCurrentPlace()
    UpdateRequestEvents()
    RequestRefresh()
end

-- Converts the old loadouts, gear links and runes once per character. At
-- login a spec's talent list can still be loading, so this waits for the
-- list event, the next loading screen or the page opening. Those pass
-- loaded, and it then runs with what it can read.
function API._MigrateSaved(loaded)
    local SL = ns.SavedLoadouts
    if IS_FOREVER or not SL then return end
    local saved = EllesmereUI.CharData("savedLoadouts", false)
    if saved and saved.migrated then Switch.migrating = nil return end
    local specs = GetSpecList()
    local lists = {}
    for _, spec in ipairs(specs) do
        local ok, ids = pcall(C_ClassTalents.GetConfigIDsBySpecID, spec.id)
        lists[#lists + 1] = { ok = ok, ids = ids }
    end
    local configs = {}
    local oldGear = EllesmereUI.CharData("talentGear", false) or NO_ENTRIES
    local oldRunes = EllesmereUI.CharData("talentRunes", false) or NO_ENTRIES
    for configID in pairs(oldGear) do configs[#configs + 1] = configID end
    for _, list in pairs(Store(false) or NO_ENTRIES) do
        for _, lo in ipairs(type(list) == "table" and list or NO_ENTRIES) do
            local id = type(lo) == "table" and type(lo.talent) == "table" and tonumber(lo.talent.configID)
            if id then configs[#configs + 1] = id end
        end
    end
    -- The current spec decides a place that two specs held, so we wait
    -- for it too.
    local current = GetCurrentSpecID()
    local unknown, live = false, {}
    for _, configID in ipairs(configs) do
        live[configID] = Rules.ConfigLiveness(configID, lists)
        if live[configID] == nil then unknown = true end
    end
    if not Rules.MigrateReady({ specs = #specs, current = current, unknown = unknown, loaded = loaded }) then
        Switch.migrating = true
        UpdateRequestEvents()
        return
    end
    local late = Switch.migrating
    Switch.migrating = nil
    local gear, runes = {}, {}
    for configID, setName in pairs(oldGear) do
        if live[configID] ~= false then gear[configID] = setName end
    end
    for configID, saved in pairs(oldRunes) do
        if Rules.ConfigLiveness(configID, lists) ~= false then runes[configID] = saved end
    end
    local order = {}
    for i, spec in ipairs(specs) do order[i] = spec.id end
    SL.Migrate(current, order,
        ConfigName,
        function(configID) return ConfigSpec(configID) or nil end,
        gear, runes)
    -- A late migration counts as an edit. An open page has to show the
    -- new loadouts, and the place was checked before there were any.
    if late then API._Edited() else UpdateRequestEvents() end
    if late and AutomationLive() then QueueAutoCheck() end
end

-- At login, once the roster can be read: both Auto-Swap channels off (the old
-- checkbox dropdown allowed it) swapped nothing, and the dropdown has no such
-- choice, so it becomes the Loadout Manager off with both channels back,
-- which swaps nothing either. Then what live automation needs is registered.
local function Init()
    if Gen("gearEnabled") == false and Gen("talentEnabled") == false then
        SetGen("enabled", false)
        SetGen("gearEnabled", true)
        SetGen("talentEnabled", true)
    end
    if not Gen("enabled") then return end
    API._MigrateSaved()
    if API._OnEnabled then API._OnEnabled() end
    Switch.NoteActiveLoadout()
    UpdateRequestEvents()
end
EVENT_HANDLERS.PLAYER_LOGIN = function()
    SetEventState("PLAYER_LOGIN", false)
    Init()
end
if IsLoggedIn() then Init() else SetEventState("PLAYER_LOGIN", true) end
