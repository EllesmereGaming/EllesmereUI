if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if EllesmereUI and EllesmereUI.IS_FOREVER then return end -- WoW Forever: no per-boss activities
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Bosses.lua  --  Loadout Manager raid bosses
--  The bosses of this season's raids as Loadout Manager activities
--  ("e:<journalEncounterID>"), read from the Encounter Journal, and the boss
--  ahead of you inside one. EUI_AuraBuffReminders_Loadouts.lua uses it
--  through ns.LoadoutBosses, which stays nil on WoW Forever.
-------------------------------------------------------------------------------
local _, ns = ...
local B = {}
ns.LoadoutBosses = B

local EMPTY = {}
local list            -- kept once the journal answers
local journalOf = {}  -- dungeon encounter ID (ENCOUNTER_END's) -> journal encounter ID
-- shortcut: kills are heard, not read (whether C_EncounterJournal.IsEncounterComplete
-- follows the lockout is undocumented), so a reload or a late join forgets
-- earlier kills; read the client's state once it is known to follow the instance.
local kills, visit, last = {}, nil, nil

-- This season's raids' bosses in journal order: { key, label, raid,
-- journalInstance, encounterID }. The journal's last tier is "Current
-- Season", so raids a season adds appear without a list to update. Its world
-- bosses entry (no difficulties) is left out: no raid instance holds them.
function B.List()
    if list then return list end
    local out = {}
    local tier = EJ_GetCurrentTier()
    EJ_SelectTier(EJ_GetNumTiers())
    local r = 1
    local journalInstance, raid, _, _, _, _, _, _, _, difficulties = EJ_GetInstanceByIndex(r, true)
    while journalInstance do
        EJ_SelectInstance(journalInstance)
        local i = 1
        local name, _, id = EJ_GetEncounterInfoByIndex(i)
        while difficulties and id and id > 0 do
            out[#out + 1] = { key = "e:" .. id, label = name, raid = raid, journalInstance = journalInstance, encounterID = id }
            local dungeonEncounterID = select(7, EJ_GetEncounterInfo(id))
            if dungeonEncounterID then journalOf[dungeonEncounterID] = id end
            i = i + 1
            name, _, id = EJ_GetEncounterInfoByIndex(i)
        end
        r = r + 1
        journalInstance, raid, _, _, _, _, _, _, _, difficulties = EJ_GetInstanceByIndex(r, true)
    end
    -- The selection is the journal's own: put back what it shows.
    if tier then EJ_SelectTier(tier) end
    local ej = EncounterJournal
    if ej and ej.instanceID then
        EJ_SelectInstance(ej.instanceID)
        if ej.encounterID then EJ_SelectEncounter(ej.encounterID) end
    end
    if #out > 0 then list = out end
    return out
end

-- Kills count for one visit: another raid or difficulty forgets them.
local function Visit(ctx)
    local place = tostring(ctx.instanceID) .. ":" .. tostring(ctx.difficultyID)
    if place ~= visit then
        wipe(kills)
        visit, last = place, nil
    end
end

-- The boss ahead inside a raid of this season: the first in journal order on your
-- map floor and not killed this visit. Its key, or nil.
function B.Ahead(ctx)
    Visit(ctx)
    local mapID = C_Map.GetBestMapForUnit("player")
    local here = mapID and C_EncounterJournal.GetEncountersOnMap(mapID) or EMPTY
    local journalInstance = ctx.instanceID and C_EncounterJournal.GetInstanceForGameMap(ctx.instanceID)
    last = nil
    for _, boss in ipairs(B.List()) do
        if boss.journalInstance == journalInstance and not kills[boss.encounterID] then
            for _, e in ipairs(here) do
                if e.encounterID == boss.encounterID then
                    last = boss.key
                    return last
                end
            end
        end
    end
end

-- True when the boss ahead is not the one the last read found.
function B.Changed(ctx)
    local before = last
    return B.Ahead(ctx) ~= before
end

-- A boss of this raid died (ENCOUNTER_END's dungeon encounter ID).
function B.Killed(ctx, dungeonEncounterID)
    Visit(ctx)
    B.List()
    local id = journalOf[dungeonEncounterID]
    if id then kills[id] = true end
end

-- The boss's name (the client's) for an "e:<id>" key, or nil.
function B.Name(key)
    local id = type(key) == "string" and tonumber(key:match("^e:(%d+)$"))
    return id and EJ_GetEncounterInfo(id) or nil
end
