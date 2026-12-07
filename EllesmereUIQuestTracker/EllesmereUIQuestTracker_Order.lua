if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQuestTracker_Order.lua
--  Opt-in section ordering for Blizzard's ObjectiveTrackerFrame (off by
--  default). Uses Blizzard's ObjectiveTrackerManager:AssignModulesOrder and
--  SetModuleContainer APIs so sections higher in the list also receive
--  priority when tracker height is limited.
--
--  Zero cost while disabled: nothing is hooked, registered, or written until
--  customModuleOrder is first enabled. Combat updates defer via ns.CombatQueue.
-------------------------------------------------------------------------------
local _, ns = ...
local EQT = ns.EQT
local function Cfg(k) return EQT.Cfg(k) end

-- Matches Blizzard_ObjectiveTrackerManager.lua (ObjectiveTrackerManager:Init).
local DEFAULT_MODULES = {
    { key = "ScenarioObjectiveTracker",          global = "TRACKER_HEADER_SCENARIO",                 fallback = "Scenario" },
    { key = "UIWidgetObjectiveTracker",          fallback = "UI Widgets" },
    { key = "CampaignQuestObjectiveTracker",     global = "TRACKER_HEADER_CAMPAIGN_QUESTS",          fallback = "Campaign" },
    { key = "QuestObjectiveTracker",             global = "TRACKER_HEADER_QUESTS",                   fallback = "Quests" },
    { key = "AdventureObjectiveTracker",         global = "ADVENTURE_TRACKING_MODULE_HEADER_TEXT",   fallback = "Content Tracking" },
    { key = "AchievementObjectiveTracker",       global = "TRACKER_HEADER_ACHIEVEMENTS",             fallback = "Achievements" },
    { key = "MonthlyActivitiesObjectiveTracker", global = "TRACKER_HEADER_MONTHLY_ACTIVITIES",       fallback = "Traveler's Log" },
    { key = "InitiativeTasksObjectiveTracker",   global = "TRACKER_HEADER_INITIATIVE_TASKS",         fallback = "Initiative Tasks" },
    { key = "ProfessionsRecipeTracker",          global = "PROFESSIONS_TRACKER_HEADER_PROFESSION",   fallback = "Professions" },
    { key = "BonusObjectiveTracker",             global = "TRACKER_HEADER_BONUS_OBJECTIVES",         fallback = "Bonus Objectives" },
    { key = "WorldQuestObjectiveTracker",        global = "TRACKER_HEADER_WORLD_QUESTS",             fallback = "World Quests" },
}

local MODULE_INFO = {}
for i = 1, #DEFAULT_MODULES do
    MODULE_INFO[DEFAULT_MODULES[i].key] = DEFAULT_MODULES[i]
end

local function ModuleLabel(entry)
    if entry.global then
        local text = _G[entry.global]
        if type(text) == "string" and text ~= "" then return text end
    end
    return (EllesmereUI and EllesmereUI.L and EllesmereUI.L(entry.fallback)) or entry.fallback
end

-- Avoid triggering SetModuleContainer on the two modules that share Blizzard's
-- tooltip UI-widget pool (EllesmereUIQuestTracker_Skin.lua SharesWidgetPool).
local function IsWidgetModule(module)
    return module == _G.ScenarioObjectiveTracker or module == _G.UIWidgetObjectiveTracker
end

local function IsModuleVisible(module)
    if module.IsShown and not module:IsShown() then return false end
    if module.GetContentsHeight and module:GetContentsHeight() == 0 then return false end
    return true
end

-- Pick a non-widget module for SetModuleContainer so Blizzard re-sorts and
-- marks ObjectiveTrackerFrame dirty. Prefer a hidden/empty module so
-- ObjectiveTrackerModuleMixin:SetContainer()'s immediate SetPoint("TOPLEFT")
-- does not visually snap a visible section (and everything anchored below it)
-- upward for 1 frame before DirtiableMixin runs ObjectiveTrackerFrame:Update().
local function PickTriggerModule(ordered)
    local lastVisible
    for i = 1, #ordered do
        local m = ordered[i]
        if not IsWidgetModule(m) then
            if not IsModuleVisible(m) then
                return m, false
            end
            lastVisible = m
        end
    end
    return lastVisible, true
end

local function SnapshotPoints(frame)
    if not (frame.GetNumPoints and frame.GetPoint) then return nil end
    local n = frame:GetNumPoints()
    if not n or n == 0 then return nil end
    local pts = {}
    for i = 1, n do
        pts[i] = { frame:GetPoint(i) }
    end
    return pts
end

local function RestorePoints(frame, pts)
    if not (pts and frame.ClearAllPoints and frame.SetPoint) then return end
    frame:ClearAllPoints()
    for i = 1, #pts do
        local p = pts[i]
        frame:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
end

local initHooked = false
local applied = false

local function EnsureInitHook()
    if initHooked then return end
    local mgr = _G.ObjectiveTrackerManager
    if not (mgr and type(mgr.Init) == "function") then return end
    initHooked = true
    hooksecurefunc(mgr, "Init", function()
        if Cfg("customModuleOrder") == true then
            EQT.ApplyModuleOrder()
        end
    end)
end

-- Returns an ordered list of { key = ..., label = ... } for the options UI,
-- merging saved keys with any built-in modules not yet in the saved list.
function EQT.GetModuleOrderItems()
    local saved = Cfg("moduleOrder")
    local items, seen = {}, {}
    if type(saved) == "table" then
        for i = 1, #saved do
            local key = saved[i]
            local info = MODULE_INFO[key]
            if info and not seen[key] and _G[key] then
                seen[key] = true
                items[#items + 1] = { key = key, label = ModuleLabel(info) }
            end
        end
    end
    for i = 1, #DEFAULT_MODULES do
        local info = DEFAULT_MODULES[i]
        if not seen[info.key] and _G[info.key] then
            seen[info.key] = true
            items[#items + 1] = { key = info.key, label = ModuleLabel(info) }
        end
    end
    return items
end

-- Builds the ordered array of live Blizzard module frames currently attached to
-- ObjectiveTrackerFrame. Unknown/third-party modules stay at the end in order.
local function BuildLiveOrder(otf, useCustom)
    local live = {}
    local attached = otf.modules
    if type(attached) ~= "table" or #attached == 0 then return nil end
    for i = 1, #attached do
        live[attached[i]] = true
    end

    local ordered, seen = {}, {}
    local function addKey(key)
        local mod = _G[key]
        if mod and live[mod] and not seen[mod] then
            seen[mod] = true
            ordered[#ordered + 1] = mod
        end
    end

    if useCustom then
        local saved = Cfg("moduleOrder")
        if type(saved) == "table" then
            for i = 1, #saved do addKey(saved[i]) end
        end
    end
    for i = 1, #DEFAULT_MODULES do
        addKey(DEFAULT_MODULES[i].key)
    end
    for i = 1, #attached do
        local mod = attached[i]
        if not seen[mod] then
            seen[mod] = true
            ordered[#ordered + 1] = mod
        end
    end
    return ordered
end

local function AlreadyOrdered(otf, ordered)
    local attached = otf.modules
    if type(attached) ~= "table" or #attached ~= #ordered then return false end
    for i = 1, #ordered do
        if attached[i] ~= ordered[i] or ordered[i].uiOrder ~= i then
            return false
        end
    end
    return true
end

function EQT.ApplyModuleOrder()
    if ns.UseCustomTracker and ns.UseCustomTracker() then return end

    local on = Cfg("customModuleOrder") == true
    if not on and not applied then return end

    if on then EnsureInitHook() end

    if InCombatLockdown() then
        ns.CombatQueue.Defer("EQT_ModuleOrder", EQT.ApplyModuleOrder)
        return
    end

    local mgr = _G.ObjectiveTrackerManager
    local otf = _G.ObjectiveTrackerFrame
    if not (mgr and otf and otf.HasAnyModules and otf:HasAnyModules()) then return end

    local ordered = BuildLiveOrder(otf, on)
    if not ordered or #ordered == 0 then return end

    if AlreadyOrdered(otf, ordered) then
        applied = on
        return
    end

    mgr:AssignModulesOrder(ordered)
    local trigger, triggerVisible = PickTriggerModule(ordered)
    if trigger and mgr.SetModuleContainer then
        local savedPts = triggerVisible and SnapshotPoints(trigger) or nil
        mgr:SetModuleContainer(trigger, otf)
        if savedPts then RestorePoints(trigger, savedPts) end
    elseif otf.MarkDirty then
        otf:MarkDirty()
    end

    applied = on
    if EQT.QueueResize then EQT.QueueResize() end
end

function EQT.InitModuleOrder()
    if Cfg("customModuleOrder") == true then
        EQT.ApplyModuleOrder()
    end
end
