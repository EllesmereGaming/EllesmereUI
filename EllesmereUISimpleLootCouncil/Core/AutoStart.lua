if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end



SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text
local Ambiguate = addon.Ambiguate

local AutoStart = {}
addon.AutoStart = AutoStart



local MAX_KILLS = 4

local kills = {}
local queued = {}
local frame
local listening = false
local flushPending = false
local toldCouncil = false
local warnedFor

local pendingKill

local boeKill
local BOE_WAIT = 10


local function IsHost()
    return IsInRaid() and addon.PlayerIsMasterLooter() and addon.Loot.handling == true
end

local function Enabled()
    return not addon.db or addon.db.autoStart == true
end



local function SyncEvents()
    local want = #kills > 0
    if want == listening then return end
    listening = want
    if want then
        frame:RegisterEvent("LOOT_HISTORY_UPDATE_DROP")
        frame:RegisterEvent("LOOT_HISTORY_CLEAR_HISTORY")
    else
        frame:UnregisterEvent("LOOT_HISTORY_UPDATE_DROP")
        frame:UnregisterEvent("LOOT_HISTORY_CLEAR_HISTORY")
    end
end

local function Forget(why)
    boeKill = nil
    if #kills == 0 and #queued == 0 then return end
    wipe(kills)
    wipe(queued)
    toldCouncil = false
    SyncEvents()
    addon.Log:D("AutoStart", "boss loot no longer followed -", why)
end

local function FindKill(encounterID)
    for _, kill in ipairs(kills) do
        if kill.id == encounterID then return kill end
    end
    return nil
end


local function Finished()
    for _, item in ipairs(addon.Session:GetItems()) do
        if not item.simulated and not item.awarded and not item.removed
            and (not item.gone or item.gone == "pending") then
            return false
        end
    end
    return true
end

local function WinnerName(winner)
    local name = winner and winner.playerName
    if type(name) ~= "string" or addon.IsSecret(name) or name == "" then return nil end
    return Ambiguate(name, "short")
end



local function Settle(kill, listID, drop)
    local id = kill.items[listID]
    if not id then return end
    local winner = drop.winner
    local lost = drop.allPassed == true or (winner ~= nil and winner.isSelf ~= true)
    if not lost and not winner then return end
    kill.items[listID] = nil
    if not addon.Session:DropSettled(id, not lost) or not lost then return end
    local name = not drop.allPassed and WinnerName(winner)
    if name then
        addon.Chat.Warn(addon.Locale.Format(
            T["%s went to %s in the loot roll, so the council cannot award it. Right-click it in the council list to remove it from the session."],
            drop.itemHyperlink, name))
    else
        addon.Chat.Warn(addon.Locale.Format(
            T["%s did not come to you in the loot roll, so the council cannot award it. Right-click it in the council list to remove it from the session."],
            drop.itemHyperlink))
    end
end


local Flush

local function FlushSoon()
    if flushPending or (#queued == 0 and not boeKill) then return end
    flushPending = true
    C_Timer.After(0, function()
        flushPending = false
        Flush()
    end)
end


local function AddBoEs(kill, holders)
    local added = 0
    for _, holder in ipairs(holders) do
        local ids = {}
        for i = 1, #holder.links do ids[i] = kill.id end
        local count = #addon.Session:AddItems(holder.links, holder.owner, kill.name, ids)
        addon.Log:I("AutoStart", count, "BoE(s) added from the bags of", tostring(holder.owner))
        added = added + count
    end
    return added
end

Flush = function()
    local boesDue = boeKill ~= nil and (#queued > 0 or GetTime() >= boeKill.due)
    if #queued == 0 and not boesDue then return end
    if not IsHost() then
        Forget("no longer running the loot")
        return
    end
    if not Enabled() then
        Forget("automatic start turned off")
        return
    end

    if addon.Restrictions:IsBlocked() then return end
    local Session = addon.Session
    local boes = boesDue and addon.BagShare:TimedBoEs() or {}
    if #queued == 0 and #boes == 0 then
        boeKill = nil
        return
    end
    if Session:IsRunning() and Finished() then
        addon.Log:I("AutoStart", "every item of the open run is settled - ending it for the new loot")
        Session:End()
        if boesDue then boes = addon.BagShare:TimedBoEs() end
    end

    if not Session:IsRunning() and addon.Council:GetCount() == 0 then
        if not toldCouncil then
            toldCouncil = true
            addon.Chat.Print(addon.Locale.Format(T["could not start the session: %s"],
                T["the council is not ready"]))
        end
        return
    end
    toldCouncil = false

    local batch = queued
    queued = {}
    local links, bosses, encounterIDs = {}, {}, {}
    for i, entry in ipairs(batch) do
        links[i], bosses[i], encounterIDs[i] = entry.link, entry.kill.name, entry.kill.id
    end

    local running = Session:IsRunning()
    local indices = #links > 0 and Session:AddDrops(links, bosses, encounterIDs) or {}
    local items = Session:GetItems()
    for i, entry in ipairs(batch) do
        local item = indices[i] and items[indices[i]]
        if item then entry.kill.items[entry.listID] = item.id end
    end
    local added = #indices
    if boesDue then
        added = added + AddBoEs(boeKill, boes)
        boeKill = nil
    end
    addon.Log:I("AutoStart", #indices, "boss drop(s) added",
        running and "to the open run" or "- starting a run")
    if not running and added > 0 then Session:Start() end


    for _, entry in ipairs(batch) do
        local drop = C_LootHistory.GetSortedInfoForDrop(entry.kill.id, entry.listID)
        if drop then Settle(entry.kill, entry.listID, drop) end
    end
end


local function Consider(kill, drop)

    local listID, link = drop.lootListKey or drop.lootListID, drop.itemHyperlink
    if not listID or type(link) ~= "string" then return end
    local taken = kill.taken[listID]
    if taken then
        Settle(kill, listID, drop)
        return
    end
    if taken == false then return end


    local winner = drop.winner
    if drop.allPassed == true or (winner ~= nil and winner.isSelf ~= true) then
        kill.taken[listID] = false
        return
    end

    if not C_Item.IsItemDataCachedByID(link) then
        if kill.loading[listID] then return end
        kill.loading[listID] = true
        Item:CreateFromItemLink(link):ContinueOnItemLoad(function()
            kill.loading[listID] = nil
            if FindKill(kill.id) ~= kill then return end
            local fresh = C_LootHistory.GetSortedInfoForDrop(kill.id, listID)
            if fresh then Consider(kill, fresh) end
        end)
        return
    end
    taken = addon.Loot:Collects(link)
    kill.taken[listID] = taken
    if not taken then return end
    queued[#queued + 1] = { kill = kill, listID = listID, link = link }
    FlushSoon()
end

local function Scan(kill)
    local drops = C_LootHistory.GetSortedDropsForEncounter(kill.id)
    if type(drops) ~= "table" then return end
    for _, drop in ipairs(drops) do Consider(kill, drop) end
end


local function WarnMissingHost()
    if not IsInRaid() or not addon.Comms.InHomeGroup() then return end
    if addon.PlayerIsMasterLooter() or addon.Loot.handling ~= nil
        or addon.Config:HasShared() then
        return
    end
    local master = addon.GetMasterLooter()
    if not master or addon.Version:Knows(master) then return end
    if warnedFor and addon.Player:IsSame(warnedFor, master) then return end
    warnedFor = master
    local leader = addon.GetGroupLeader()
    addon.Chat.Warn(addon.Locale.Format(leader and addon.Player:IsSame(leader, master)
        and T["no loot session can start: the raid leader, %s, does not have Simple Loot Council."]
        or T["no loot session can start: the Loot Master, %s, does not have Simple Loot Council."],
        Ambiguate(master, "short")))
end



local function TellNoWindow(code, reason)
    addon.Log:I("AutoStart", "kill opened no window -", code)
    addon.Chat.Warn(addon.Locale.Format(T["the council window did not open for this boss kill: %s"], reason))
end


local function WarnNotHost(entry)
    if not IsInRaid() or not addon.PlayerIsMasterLooter() then return end
    addon.Log:WLogOnly("AutoStart", "kill not followed - not the host", tostring(entry.name), tostring(entry.id),
        "handling", tostring(addon.Loot.handling))
end


local function OpenWindow()
    local MLFrame = addon.UI and addon.UI.MLFrame
    if not MLFrame then return end
    local ok, shown = pcall(MLFrame.OpenForKill, MLFrame)
    if not ok then
        addon.Log:Bug("AutoStart", "opening the window on a kill failed: " .. tostring(shown))
        TellNoWindow("error", T["it hit an error - /slc log has the details"])
    elseif not shown then
        TellNoWindow("unready", T["it was not ready yet - /slc queue opens it"])
    end
end



local function OnEncounterEnded(entry, heard)
    if type(entry) ~= "table" or not entry.success or not entry.id then return end
    if not IsHost() then
        pendingKill = { entry = entry, at = GetTime() }
        WarnNotHost(entry)
        WarnMissingHost()
        return
    end
    pendingKill = nil
    if not heard then OpenWindow() end
    if not Enabled() then return end
    local kill = FindKill(entry.id)
    if not kill then
        kill = { id = entry.id, name = entry.name, taken = {}, items = {}, loading = {} }
        kills[#kills + 1] = kill
        if #kills > MAX_KILLS then table.remove(kills, 1) end
        SyncEvents()
        addon.Log:I("AutoStart", "following the loot of", tostring(entry.name))
    end
    if not heard then
        boeKill = { id = entry.id, name = entry.name, due = GetTime() + BOE_WAIT - 0.5 }
        C_Timer.After(BOE_WAIT, function() FlushSoon() end)
    end
    Scan(kill)
end



local PULL_WINDOW = 15 * 60
local function RecentPull(encounterID, name)
    local log = addon.Encounter and addon.Encounter:GetLog() or {}
    local since = GetServerTime() - PULL_WINDOW
    for i = #log, 1, -1 do
        local pull = log[i]
        if (pull.endedAt or pull.startedAt or 0) < since then return nil end
        if pull.id == encounterID or (name ~= nil and pull.name == name) then return pull end
    end
    return nil
end



local triedHistory = {}
local function OnHistoryEncounter(encounterID)
    if not IsInRaid() or GetTime() - (triedHistory[encounterID] or -PULL_WINDOW) < PULL_WINDOW then return end
    triedHistory[encounterID] = GetTime()
    local info = C_LootHistory.GetInfoForEncounter(encounterID)
    local name = type(info) == "table" and type(info.encounterName) == "string"
        and not addon.IsSecret(info.encounterName) and info.encounterName or nil
    local pull = RecentPull(encounterID, name)

    if pull and pull.success == true and pull.id == encounterID then
        addon.Log:D("AutoStart", "loot history of a kill not followed", encounterID, tostring(name),
            "host", tostring(IsHost()), "enabled", tostring(Enabled()))
        return
    end

    addon.Log:WLogOnly("AutoStart", "loot history encounter not followed", encounterID, tostring(name),
        "pull", pull and tostring(pull.id) or "none", pull and (pull.success and "kill" or
        (pull.endedAt and "wipe" or "open")) or "-", "host", tostring(IsHost()))
    if not pull then return end
    OnEncounterEnded({ id = encounterID, name = pull.name or name, success = true }, pull.success == true)
end



local KILL_GRACE = 3
local function OnBossKill(encounterID, name)
    if not IsInRaid() or type(encounterID) ~= "number" then return end
    if type(name) ~= "string" or addon.IsSecret(name) then name = nil end
    C_Timer.After(KILL_GRACE, function()
        local pull = RecentPull(encounterID, nil)
        if FindKill(encounterID) or (pull and pull.success == true) then return end
        triedHistory[encounterID] = GetTime()
        addon.Log:WLogOnly("AutoStart", "boss kill without an encounter kill", encounterID, tostring(name),
            "pull", pull and (pull.endedAt and "wipe" or "open") or "none", "host", tostring(IsHost()))
        OnEncounterEnded({ id = encounterID, name = name or (pull and pull.name), success = true })
    end)
end


local function ReplayPending()
    local pending = pendingKill
    if not pending then return end
    if GetTime() - pending.at > 60 then
        pendingKill = nil
        return
    end
    if not IsHost() then return end
    pendingKill = nil
    OnEncounterEnded(pending.entry)
end

local function OnEvent(_, event, encounterID, lootListID)
    if event == "BOSS_KILL" then
        OnBossKill(encounterID, lootListID)
        return
    end
    if event == "LOOT_HISTORY_CLEAR_HISTORY" then
        Forget("loot history cleared")
        return
    end
    local kill = FindKill(encounterID)

    if not (kill and event == "LOOT_HISTORY_UPDATE_DROP") then
        addon.Log:D("AutoStart", event, tostring(encounterID), tostring(lootListID), kill and "followed" or "unfollowed")
    end
    if not kill then
        if event == "LOOT_HISTORY_UPDATE_ENCOUNTER" and encounterID then OnHistoryEncounter(encounterID) end
        return
    end
    if event == "LOOT_HISTORY_UPDATE_DROP" and lootListID then
        local drop = C_LootHistory.GetSortedInfoForDrop(encounterID, lootListID)
        if drop then Consider(kill, drop) end
        return
    end
    Scan(kill)
end


function AutoStart:Refresh()
    if not Enabled() then Forget("automatic start turned off") end
end

function AutoStart:Init()
    frame = CreateFrame("Frame")
    frame:SetScript("OnEvent", OnEvent)
    frame:RegisterEvent("LOOT_HISTORY_UPDATE_ENCOUNTER")
    frame:RegisterEvent("BOSS_KILL")
    addon.Callbacks:Register("EncounterEnded", OnEncounterEnded)
    local function HostCheck()
        if IsHost() then ReplayPending() else Forget("no longer running the loot") end
    end
    addon.Callbacks:Register("HandlingChanged", HostCheck)
    addon.Callbacks:Register("LootMasterChanged", HostCheck)
    addon.Callbacks:Register("RosterChanged", HostCheck)
    addon.Callbacks:Register("CouncilChanged", FlushSoon)
    addon.Restrictions:OnChange(function(isBlocked)
        if not isBlocked then FlushSoon() end
    end)
    addon.Log:I("AutoStart", "ready")
end
