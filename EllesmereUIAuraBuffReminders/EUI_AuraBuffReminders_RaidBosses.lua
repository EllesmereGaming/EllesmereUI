if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_RaidBosses.lua  --  Loadout Manager raid bosses
--  This season's raids, their bosses, and which of them are dead.
--  EUI_AuraBuffReminders_Loadouts.lua decides when to ask. Retail only.
-------------------------------------------------------------------------------
local _, ns = ...
local RB = {}
ns.RaidBosses = RB
if EllesmereUI.IS_FOREVER then return end

local NO_ENTRIES = {}
local RAID_MYTHIC, RAID_FINDER = 16, 17

-- The journal can stay empty until Blizzard_EncounterJournal has loaded.
local journalLoaded
local function EnsureJournal()
    if journalLoaded or not (C_AddOns and C_AddOns.LoadAddOn and C_AddOns.IsAddOnLoaded) then return end
    if C_AddOns.IsAddOnLoaded("Blizzard_EncounterJournal") then journalLoaded = true return end
    if InCombatLockdown() then return end
    journalLoaded = true
    pcall(C_AddOns.LoadAddOn, "Blizzard_EncounterJournal")
end

-------------------------------------------------------------------------------
--  Season raids, from the Encounter Journal
-------------------------------------------------------------------------------
local function JournalReady()
    return EJ_GetNumTiers and EJ_SelectTier and EJ_GetCurrentTier and EJ_GetInstanceByIndex and EJ_GetInstanceInfo
end

-- Calls visit with the journal ID of each raid, from one tier down to
-- another, until it returns true. The journal window shares the selected
-- tier, so we put it back.
local function WalkRaids(fromTier, toTier, visit)
    local saved = EJ_GetCurrentTier()
    local done
    for tier = fromTier, toTier, -1 do
        EJ_SelectTier(tier)
        local i = 1
        while not done do
            local journalID = EJ_GetInstanceByIndex(i, true)
            if not journalID then break end
            done = visit(journalID)
            i = i + 1
        end
        if done then break end
    end
    if saved and saved ~= EJ_GetCurrentTier() then EJ_SelectTier(saved) end
end

-- The Current Season tier sits one past the last expansion's, and is missing
-- between seasons.
local function ReadSeasonRaids()
    local list = {}
    if not (JournalReady() and LE_EXPANSION_LEVEL_CURRENT) then return list end
    local tier = LE_EXPANSION_LEVEL_CURRENT + 2
    if EJ_GetNumTiers() < tier then return list end
    -- World bosses have an entry too, but you fight them in the open world,
    -- where we can't tell which boss to prompt for. Only its name gives the
    -- entry away, because it is the expansion's.
    local worldBosses = EJ_GetTierInfo and EJ_GetTierInfo(tier - 1)
    WalkRaids(tier, tier, function(journalID)
        local name, _, _, _, _, _, _, _, showsDifficulty, instanceID = EJ_GetInstanceInfo(journalID)
        if name and name ~= worldBosses and showsDifficulty and instanceID and instanceID ~= 0 then
            list[#list + 1] = { id = instanceID, name = name }
        end
    end)
    return list
end

-- We keep the journal's list once it answers. Until then the raids of the
-- Talent Reminders zone list stand in, as they do for the dungeons.
local seasonRaids
function RB.SeasonRaids()
    if seasonRaids then return seasonRaids end
    local list = ReadSeasonRaids()
    if #list == 0 then
        EnsureJournal()
        list = ReadSeasonRaids()
    end
    if #list > 0 then
        seasonRaids = list
        return list
    end
    for _, z in ipairs(_G._EABR_TALENT_REMINDER_ZONES or NO_ENTRIES) do
        if z.type == "raid" and z.instanceID then
            local name = GetRealZoneText(z.instanceID)
            list[#list + 1] = { id = z.instanceID, name = name and name ~= "" and name or z.name }
        end
    end
    return list
end

function RB.IsSeasonRaid(instanceID)
    if not instanceID then return false end
    for _, raid in ipairs(RB.SeasonRaids()) do
        if raid.id == instanceID then return true end
    end
    return false
end

-------------------------------------------------------------------------------
--  Bosses, from the Encounter Journal
-------------------------------------------------------------------------------
local journalOf = {} -- map instance ID to journal instance ID
local bossesOf = {} -- map instance ID to its bosses in journal order

-- Newest tier first.
local function JournalInstance(instanceID)
    if journalOf[instanceID] then return journalOf[instanceID] end
    if not JournalReady() then return nil end
    WalkRaids(EJ_GetNumTiers(), 1, function(journalID)
        if select(10, EJ_GetInstanceInfo(journalID)) ~= instanceID then return false end
        journalOf[instanceID] = journalID
        return true
    end)
    return journalOf[instanceID]
end

-- In journal order. encounterID is the DungeonEncounterID that ENCOUNTER_END
-- reports. We only keep the list once the journal has answered.
function RB.Bosses(instanceID)
    if not instanceID then return NO_ENTRIES end
    if bossesOf[instanceID] then return bossesOf[instanceID] end
    EnsureJournal()
    local journalID = JournalInstance(instanceID)
    if not (journalID and EJ_GetEncounterInfoByIndex) then return NO_ENTRIES end
    local function Read()
        local list, i = {}, 1
        while true do
            local name, _, _, _, _, _, encounterID = EJ_GetEncounterInfoByIndex(i, journalID)
            if not name then break end
            if encounterID then list[#list + 1] = { encounterID = encounterID, name = name } end
            i = i + 1
        end
        return list
    end
    local list = Read()
    -- The journal may only answer for the instance it has selected.
    if #list == 0 and EJ_SelectInstance and not InCombatLockdown() then
        pcall(EJ_SelectInstance, journalID)
        list = Read()
    end
    if #list == 0 then return NO_ENTRIES end
    bossesOf[instanceID] = list
    return list
end

function RB.BossName(instanceID, encounterID)
    for _, b in ipairs(RB.Bosses(instanceID)) do
        if b.encounterID == encounterID then return b.name end
    end
end

-------------------------------------------------------------------------------
--  Kills
-------------------------------------------------------------------------------
local sessionKills = {} -- map instance ID to a set of encounter IDs

function RB.NoteKill(instanceID, encounterID)
    if not (instanceID and encounterID) then return end
    local kills = sessionKills[instanceID]
    if not kills then
        kills = {}
        sessionKills[instanceID] = kills
    end
    kills[encounterID] = true
end

-- The instance lock still knows the real kills.
function RB.ResetSession() wipe(sessionKills) end

-- The lock and the journal can name a boss differently. Then we go by its
-- place in the list.
local function MarkByLock(bosses, byName, index, total, name, into)
    local enc = name and byName[name]
    if not enc and total == #bosses and bosses[index] then enc = bosses[index].encounterID end
    if enc then into[enc] = true end
    return enc
end

-- Returns the dead bosses and, in Raid Finder, the bosses of your wing. The
-- second is nil when every boss is in the run.
function RB.Killed(instanceID, difficultyID)
    local killed, inRun = {}, nil
    for enc in pairs(sessionKills[instanceID] or NO_ENTRIES) do killed[enc] = true end
    local bosses = RB.Bosses(instanceID)
    if #bosses == 0 then return killed, nil end
    local byName = {}
    for _, b in ipairs(bosses) do byName[b.name] = b.encounterID end

    if select(8, GetInstanceInfo()) == instanceID and GetInstanceLockTimeRemaining and GetInstanceLockTimeRemainingEncounter then
        local _, _, total = GetInstanceLockTimeRemaining()
        if total and total > 0 then
            local wing = (difficultyID == RAID_FINDER) and {} or nil
            for i = 1, total do
                local name, _, isKilled = GetInstanceLockTimeRemainingEncounter(i)
                local enc = MarkByLock(bosses, byName, i, total, name, isKilled and killed or {})
                if enc and wing then wing[enc] = true end
            end
            -- If no name matched, the wing would hide every
            -- boss, so we ignore it.
            if wing and next(wing) then inRun = wing end
        end
    end

    -- The saved lockout answers before the instance lock does.
    if difficultyID == RAID_MYTHIC and GetNumSavedInstances and GetSavedInstanceInfo and GetSavedInstanceEncounterInfo then
        for index = 1, GetNumSavedInstances() do
            local _, _, reset, savedDiff, locked, _, _, _, _, _, numEncounters, _, _, savedID = GetSavedInstanceInfo(index)
            -- An expired lockout stays listed so it can be
            -- extended. Its kills are last week's.
            if savedID == instanceID and savedDiff == difficultyID and locked and (reset or 0) > 0 then
                for j = 1, numEncounters or 0 do
                    local name, _, isKilled = GetSavedInstanceEncounterInfo(index, j)
                    if isKilled then MarkByLock(bosses, byName, j, numEncounters, name, killed) end
                end
            end
        end
    end
    return killed, inRun
end
