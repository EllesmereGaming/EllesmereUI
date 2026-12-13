if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Probe.lua
--
-- Development probe for the retail build of our own quest tracker (/eqt
-- probe). It only reads: the restriction state, Blizzard's tracker frames and
-- blocks (protection, mouse, the secure click gate), the tracked counts
-- against the blocks Blizzard built, and whether the data a tracker row
-- needs is readable where the player stands. Two test controls: one secure
-- button that sends its clicks to a chosen Blizzard block (header or quest
-- icon), and the kept-frames switch of the muted tracker (EQT.SetKept).
-- The taint scan and its watch ask issecurevariable for every field of
-- Blizzard's tracker, map and quest log. Every line printed is also kept in
-- EllesmereUIQuestTrackerDB.probeLog, which a reload writes to disk.
-- Nothing is built, registered or running until a command is typed.
-------------------------------------------------------------------------------
local _, ns = ...
-- A development tool: loaded behind the dev switch on either client.
if ns.TRACKER_DEV ~= true then return end   -- RETAIL TRACKER GATE
local EQT = ns.EQT
local IsSecret = EllesmereUI.IsSecret

local MODULES = {
    { "scenario",   "ScenarioObjectiveTracker" },
    { "widget",     "UIWidgetObjectiveTracker" },
    { "campaign",   "CampaignQuestObjectiveTracker" },
    { "quest",      "QuestObjectiveTracker" },
    { "adventure",  "AdventureObjectiveTracker" },
    { "ach",        "AchievementObjectiveTracker" },
    { "monthly",    "MonthlyActivitiesObjectiveTracker" },
    { "initiative", "InitiativeTasksObjectiveTracker" },
    { "recipe",     "ProfessionsRecipeTracker" },
    { "bonus",      "BonusObjectiveTracker" },
    { "wq",         "WorldQuestObjectiveTracker" },
}

-- A value as text; a secret one is named, never read.
local function S(v)
    if IsSecret(v) then return "<secret>" end
    return tostring(v)
end

-- Every probe line is also kept in the module's own saved variable (the DB
-- helper empties that table at each load), so a reload writes the session's
-- output to disk, each line with its time and a C while in combat.
local function Keep(text)
    local db = EllesmereUIQuestTrackerDB
    if type(db) ~= "table" then return end
    local log = db.probeLog
    if not log then log = {}; db.probeLog = log end
    if #log < 3000 then
        log[#log + 1] = date("%H:%M:%S") .. (InCombatLockdown() and " C " or "   ") .. text
    end
end

local outParts = {}
local function Out(...)
    local n = select("#", ...)
    for i = 1, n do outParts[i] = S((select(i, ...))) end
    for i = n + 1, #outParts do outParts[i] = nil end
    local text = table.concat(outParts, " ")
    Keep(text)
    print("|cff0cd29fEQT probe|r " .. text)
end

-- Runs one report section; a failing read is named and the rest goes on.
local function Section(name, fn)
    local ok, err = pcall(fn)
    if not ok then Out(name .. ": FAILED", S(err)) end
end

local function Module(kind)
    for i = 1, #MODULES do
        if MODULES[i][1] == kind then return _G[MODULES[i][2]] end
    end
end

-- Blizzard's own test of a secure click target (SECURE_ACTIONS.click).
local function GateOpen(button)
    if not (button and button.HasAccessConstraints and button.HasAnyForbiddenAspects) then return "n/a" end
    local constrained = button:HasAccessConstraints()
    local forbidden = button:HasAnyForbiddenAspects(Enum.ForbiddenAspect.ScriptedInput)
    if IsSecret(constrained) or IsSecret(forbidden) then return "<secret>" end
    return (not constrained and not forbidden) and "open" or "CLOSED"
end

local function MouseLive(f)
    return f and f.IsMouseEnabled and f:IsMouseEnabled() and true or false
end

local function Protected(f)
    if not (f and f.IsProtected) then return false end
    local p = f:IsProtected()
    return p and true or false
end

-- The frames of one block our mute switches off by name.
local function BlockFrames(block, fn)
    fn(block, "block")
    fn(block.HeaderButton, "header")
    fn(block.ItemButton, "item")
    fn(block.poiButton, "icon")
    local regions = block.addedRegions
    if type(regions) == "table" then
        for region in pairs(regions) do
            if type(region) == "table" then
                fn(region, "region")
                fn(region.Bar, "bar")
            end
        end
    end
end

local function EachBlock(module, fn)
    local used = module and module.usedBlocks
    if type(used) ~= "table" then return end
    for template, byID in pairs(used) do
        if type(byID) == "table" then
            for id, block in pairs(byID) do
                if type(block) == "table" then fn(block, id, template) end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- The report
-------------------------------------------------------------------------------
local function ReportClient()
    local version, build, _, toc = GetBuildInfo()
    Out("client", version, build, toc, "forever=" .. S(EllesmereUI.IS_FOREVER == true),
        "ownTracker=" .. S(ns.UseCustomTracker()), "combat=" .. S(InCombatLockdown()),
        "taintLog=" .. S(GetCVar("taintLog")))
    local inInstance, instanceType = IsInInstance()
    Out("where", "instance=" .. S(inInstance), S(instanceType), "map=" .. S(C_Map.GetBestMapForUnit("player")))
end

local function ReportRestrictions()
    local types = Enum.AddOnRestrictionType
    if not (C_RestrictedActions and types) then Out("restrictions: no API"); return end
    local names = {}
    for name in pairs(types) do names[#names + 1] = name end
    table.sort(names)
    local parts = {}
    for i = 1, #names do
        local v = types[names[i]]
        parts[#parts + 1] = names[i] .. "=" .. S(C_RestrictedActions.GetAddOnRestrictionState(v))
            .. (C_RestrictedActions.IsAddOnRestrictionActive(v) and "*" or "")
    end
    Out("restrictions (state, * = active)", table.concat(parts, " "))
    if C_Secrets then
        Out("secrets", "any=" .. S(C_Secrets.HasSecretRestrictions and C_Secrets.HasSecretRestrictions()),
            "auras=" .. S(C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret()),
            "cooldowns=" .. S(C_Secrets.ShouldCooldownsBeSecret and C_Secrets.ShouldCooldownsBeSecret()))
    end
end

local function ReportRules()
    local rules = Enum.GameRule
    local function Rule(name)
        local id = rules and rules[name]
        if id == nil then return name .. "=no enum" end
        return name .. "=" .. S(C_GameRules.IsGameRuleActive(id))
    end
    Out("game rules", Rule("SecuredQuests"), Rule("ObjectiveTrackerDisabled"))
end

local function ReportTracker()
    local otf = _G.ObjectiveTrackerFrame
    if not otf then Out("tracker: no ObjectiveTrackerFrame"); return end
    Out("tracker", "shown=" .. S(otf:IsShown()), "alpha=" .. S(otf:GetAlpha()), "protected=" .. S(Protected(otf)),
        "strata=" .. S(otf:GetFrameStrata()), "level=" .. S(otf:GetFrameLevel()), "height=" .. S(otf:GetHeight()))
    local ours = _G.EUI_CustomQuestTracker
    if ours then
        Out("our list", "shown=" .. S(ours:IsShown()), "strata=" .. S(ours:GetFrameStrata()),
            "level=" .. S(ours:GetFrameLevel()))
    end
end

local live = {}
local function ReportModules()
    for i = 1, #MODULES do
        local kind, module = MODULES[i][1], _G[MODULES[i][2]]
        if module then
            local blocks, headers, closed, mouse, prot = 0, 0, 0, 0, 0
            wipe(live)
            EachBlock(module, function(block, id)
                blocks = blocks + 1
                local header = block.HeaderButton
                if header then
                    headers = headers + 1
                    if GateOpen(header) ~= "open" then closed = closed + 1 end
                end
                BlockFrames(block, function(f, what)
                    if MouseLive(f) then
                        mouse = mouse + 1
                        if #live < 4 then live[#live + 1] = S(id) .. ":" .. what end
                    end
                    if Protected(f) then prot = prot + 1 end
                end)
            end)
            local ignores = module.IsIgnoringParentAlpha and module:IsIgnoringParentAlpha()
            Out(kind, "shown=" .. S(module:IsShown()), "alpha=" .. S(module:GetAlpha()),
                "ignoresParentAlpha=" .. S(ignores), "protected=" .. S(Protected(module)),
                "height=" .. S(module:GetHeight()), "blocks=" .. blocks, "headers=" .. headers,
                "gateClosed=" .. closed, "protectedFrames=" .. prot, "mouseLive=" .. mouse,
                (#live > 0) and table.concat(live, ",") or "")
        else
            Out(kind, "no module")
        end
    end
end

local function Count(t) return type(t) == "table" and #t or 0 end

local function ReportCapacity()
    local watched, built = C_QuestLog.GetNumQuestWatches(), 0
    local quest, campaign = _G.QuestObjectiveTracker, _G.CampaignQuestObjectiveTracker
    for i = 1, watched do
        local id = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        if id and ((quest and quest:GetExistingBlock(id)) or (campaign and campaign:GetExistingBlock(id))) then
            built = built + 1
        end
    end
    Out("quests", "watched=" .. watched, "withBlizzardBlock=" .. built,
        "worldQuestWatches=" .. S(C_QuestLog.GetNumWorldQuestWatches()))
    -- Our own list: where it stands, and how far the kept frames moved it down.
    local ours = _G.EUI_CustomQuestTracker
    if ours then
        Out("ours", "shown=" .. S(ours:IsShown()), "top=" .. S(ours:GetTop()), "height=" .. S(ours:GetHeight()),
            "keptPush=" .. S(ours.keptPush), "inScenario=" .. S(C_Scenario.IsInScenario()),
            "popups=" .. S(GetNumAutoQuestPopUps()))
    end
    local parts = {}
    local types = Enum.ContentTrackingType
    if C_ContentTracking and types then
        for name, id in pairs(types) do
            parts[#parts + 1] = name .. "=" .. Count(C_ContentTracking.GetTrackedIDs(id))
        end
    end
    parts[#parts + 1] = "recipes=" .. (Count(C_TradeSkillUI.GetRecipesTracked(false)) + Count(C_TradeSkillUI.GetRecipesTracked(true)))
    if C_PerksActivities and C_PerksActivities.GetTrackedPerksActivities then
        local t = C_PerksActivities.GetTrackedPerksActivities()
        parts[#parts + 1] = "monthly=" .. Count(t and t.trackedIDs)
    end
    if C_NeighborhoodInitiative and C_NeighborhoodInitiative.GetTrackedInitiativeTasks then
        local t = C_NeighborhoodInitiative.GetTrackedInitiativeTasks()
        parts[#parts + 1] = "endeavors=" .. Count(t and t.trackedIDs)
    end
    Out("tracked", table.concat(parts, " "))
end

local function FontLine(name)
    local font = _G[name]
    if not font then return name .. "=missing" end
    local _, size = font:GetFont()
    local parent = font.GetFontObject and font:GetFontObject()
    local parentName = parent and parent.GetName and parent:GetName()
    return name .. " size=" .. S(size) .. " parent=" .. S(parentName)
end

local function ReportFonts()
    Out("fonts", FontLine("ObjectiveTrackerLineFont"), "|", FontLine("ObjectiveTrackerHeaderFont"))
    local parts = {}
    for size = 12, 16 do
        local family = _G["ObjectiveTrackerFont" .. size]
        local shown = "nil"
        if family and family.GetFont then
            local _, s = family:GetFont()
            shown = S(s)
        end
        parts[#parts + 1] = size .. "=" .. shown
    end
    Out("font families (global, own size)", table.concat(parts, " "))
end

local function ReportPopups()
    if not GetNumAutoQuestPopUps then Out("pop-ups: no API"); return end
    local n = GetNumAutoQuestPopUps()
    local parts = {}
    for i = 1, n do
        local questID, kind = GetAutoQuestPopUp(i)
        parts[#parts + 1] = S(questID) .. ":" .. S(kind)
    end
    Out("pop-ups", n, table.concat(parts, " "))
end

local function ReportTimers()
    local timers = C_QuestLog.GetQuestTimers and C_QuestLog.GetQuestTimers()
    local parts = {}
    for i = 1, C_QuestLog.GetNumQuestWatches() do
        local id = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        if id then
            local total, elapsed = C_QuestLog.GetTimeAllowed(id)
            if total then parts[#parts + 1] = id .. ":" .. S(total) .. "/" .. S(elapsed) end
        end
    end
    Out("timers", "GetQuestTimers=" .. Count(timers), "GetTimeAllowed", (#parts > 0) and table.concat(parts, " ") or "none")
end

local function ReportScenario()
    local inScenario = C_Scenario.IsInScenario()
    local name, stage, stages, _, _, _, _, _, _, scenarioType = C_Scenario.GetInfo()
    Out("scenario", "in=" .. S(inScenario), "name=" .. S(name), "stage=" .. S(stage) .. "/" .. S(stages),
        "type=" .. S(scenarioType))
    if not inScenario then return end
    local stageName, _, numCriteria = C_Scenario.GetStepInfo()
    Out("scenario step", "name=" .. S(stageName), "criteria=" .. S(numCriteria))
    if not IsSecret(numCriteria) and (numCriteria or 0) > 0 then
        local c = C_ScenarioInfo.GetCriteriaInfo(1)
        if c then
            Out("criteria 1", "text=" .. S(c.description), "quantity=" .. S(c.quantity) .. "/" .. S(c.totalQuantity),
                "completed=" .. S(c.completed))
        end
    end
    local bonus = C_Scenario.GetBonusSteps()
    Out("scenario bonus steps", Count(bonus))
    local setID = C_UIWidgetManager.GetObjectiveTrackerWidgetSetID()
    Out("zone widget set", S(setID))
end

local function ReportTasks()
    if not GetTasksTable then Out("tasks: no GetTasksTable"); return end
    local tasks = GetTasksTable()
    Out("tasks in area", Count(tasks))
    local id = type(tasks) == "table" and tasks[1]
    if not id then return end
    local isInArea, isOnMap, numObjectives, taskName = GetTaskInfo(id)
    Out("task 1", "id=" .. S(id), "inArea=" .. S(isInArea), "onMap=" .. S(isOnMap),
        "objectives=" .. S(numObjectives), "name=" .. S(taskName))
    local text, objectiveType, finished = GetQuestObjectiveInfo(id, 1, false)
    Out("task 1 objective 1", "text=" .. S(text), "type=" .. S(objectiveType), "finished=" .. S(finished))
end

local function ReportAchievements()
    local types = Enum.ContentTrackingType
    if not (C_ContentTracking and types and types.Achievement ~= nil) then return end
    local ids = C_ContentTracking.GetTrackedIDs(types.Achievement)
    local id = type(ids) == "table" and ids[1]
    if not id then Out("achievements: none tracked"); return end
    local _, name = GetAchievementInfo(id)
    local n = GetAchievementNumCriteria(id)
    Out("achievement 1", "id=" .. S(id), "name=" .. S(name), "criteria=" .. S(n))
    if not IsSecret(n) and (n or 0) > 0 then
        local text, _, completed, quantity, required = GetAchievementCriteriaInfo(id, 1)
        Out("achievement 1 criteria 1", "text=" .. S(text), "completed=" .. S(completed),
            "quantity=" .. S(quantity) .. "/" .. S(required))
    end
end

local seen = {}
local function ReportLog()
    local entries = C_QuestLog.GetNumQuestLogEntries()
    local headers, collapsed = 0, 0
    wipe(seen)
    for i = 1, entries do
        local info = C_QuestLog.GetInfo(i)
        if info then
            if info.isHeader then
                headers = headers + 1
                if info.isCollapsed then collapsed = collapsed + 1 end
            elseif info.questID then
                seen[info.questID] = true
            end
        end
    end
    local missing, noIndex = 0, 0
    for i = 1, C_QuestLog.GetNumQuestWatches() do
        local id = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        if id then
            if not seen[id] then missing = missing + 1 end
            if not C_QuestLog.GetLogIndexForQuestID(id) then noIndex = noIndex + 1 end
        end
    end
    Out("quest log", "entries=" .. S(entries), "headers=" .. headers, "collapsed=" .. collapsed,
        "watchedNotInWalk=" .. missing, "watchedWithoutIndex=" .. noIndex)
end

local function Report()
    Section("client", ReportClient)
    Section("restrictions", ReportRestrictions)
    Section("game rules", ReportRules)
    Section("tracker", ReportTracker)
    Section("modules", ReportModules)
    Section("capacity", ReportCapacity)
    Section("fonts", ReportFonts)
    Section("pop-ups", ReportPopups)
    Section("timers", ReportTimers)
    Section("scenario", ReportScenario)
    Section("tasks", ReportTasks)
    Section("achievements", ReportAchievements)
    Section("quest log", ReportLog)
end

-- What the cursor is over (run from a key binding or macro while hovering).
local function ReportMouse()
    local foci = GetMouseFoci and GetMouseFoci()
    local f = foci and foci[1]
    if not f then Out("mouse: nothing"); return end
    if f.IsForbidden and f:IsForbidden() then Out("mouse: a forbidden frame"); return end
    local otf, under, p = _G.ObjectiveTrackerFrame, false, f
    for _ = 1, 16 do
        if not p then break end
        if p == otf then under = true; break end
        p = p.GetParent and p:GetParent()
    end
    Out("mouse", S(f.GetDebugName and f:GetDebugName()), "strata=" .. S(f:GetFrameStrata()),
        "level=" .. S(f:GetFrameLevel()), "alpha=" .. S(f:GetEffectiveAlpha()),
        "underBlizzardTracker=" .. S(under))
end

-------------------------------------------------------------------------------
-- The test button: its clicks go to one Blizzard block (header or quest icon)
-- through Blizzard's own secure click action, as the tracker's overlay does.
-------------------------------------------------------------------------------
local testButton
local PREFIXES = { "", "shift-", "ctrl-", "alt-" }

local function TestButton()
    if testButton then return testButton end
    local b = CreateFrame("Button", "EUI_QuestTrackerProbeButton", UIParent, "SecureActionButtonTemplate")
    b:SetSize(260, 30)
    b:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
    b:SetFrameStrata("DIALOG")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetAttribute("useOnKeyDown", false)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.9)
    local text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    b.text = text
    b:SetScript("PostClick", function(self, button)
        Out("test click", button, "prefix='" .. SecureButton_GetModifierPrefix(self) .. "'", "->", self.label,
            "gate=" .. GateOpen(self.target), "combat=" .. S(InCombatLockdown()))
    end)
    testButton = b
    return b
end

-- Arms the test button on a block's header, or on its quest icon.
local function Arm(kind, id, icon)
    if InCombatLockdown() then Out("out of combat only"); return end
    local module = Module(kind)
    if not module then Out("unknown kind: quest campaign wq bonus ach monthly adventure initiative recipe"); return end
    local block
    if id then
        block = module.GetExistingBlock and module:GetExistingBlock(id)
    else
        EachBlock(module, function(candidate, blockID)
            if not block and candidate.HeaderButton then block, id = candidate, blockID end
        end)
    end
    local target = block and (icon and block.poiButton or (not icon and block.HeaderButton))
    if not target then
        Out("no Blizzard " .. (icon and "quest icon" or "header") .. " for", kind, S(id))
        return
    end
    local b = TestButton()
    for i = 1, #PREFIXES do
        b:SetAttribute(PREFIXES[i] .. "type1", "click")
        b:SetAttribute(PREFIXES[i] .. "clickbutton1", target)
    end
    b:SetAttribute("type2", "click")
    b:SetAttribute("clickbutton2", target)
    b.target = target
    b.label = kind .. " " .. S(id) .. (icon and " icon" or " header")
    b.text:SetText("Probe: " .. b.label)
    b:Show()
    Out("armed", b.label, "gate=" .. GateOpen(target), "(left, right and modified left clicks are forwarded)")
end

local function Disarm()
    if not testButton then return end
    if InCombatLockdown() then Out("out of combat only"); return end
    testButton:Hide()
end

-------------------------------------------------------------------------------
-- Taint scan. Every string key of Blizzard's tracker, its modules and their
-- blocks, the world map, its pins and the quest log is asked through
-- issecurevariable: a field written while the code ran tainted names the
-- addon whose taint it ran under. Read only: nothing is written or called on
-- those frames beyond pairs and the pin pools' own enumerator.
-------------------------------------------------------------------------------
local scanChecked = 0
local scanHit            -- function(label, key, by), set by the caller

local function ScanTable(t, label)
    if type(t) ~= "table" then return end
    for k in pairs(t) do
        if type(k) == "string" then
            scanChecked = scanChecked + 1
            local ok, by = issecurevariable(t, k)
            if not ok then
                scanHit(label, k, (by == nil or by == "") and "(unnamed)" or by)
            end
        end
    end
end

local scanKind, scanBlocks
local function ScanBlock(block, id)
    scanBlocks = scanBlocks + 1
    if scanBlocks <= 80 then ScanTable(block, scanKind .. "[" .. tostring(id) .. "]") end
end

local function ScanTracker()
    local otf = ObjectiveTrackerFrame
    ScanTable(otf, "tracker")
    ScanTable(otf and otf.Header, "tracker.Header")
    ScanTable(ObjectiveTrackerManager, "manager")
    scanBlocks = 0
    for i = 1, #MODULES do
        local m = _G[MODULES[i][2]]
        if m then
            scanKind = MODULES[i][1]
            ScanTable(m, scanKind)
            ScanTable(m.Header, scanKind .. ".Header")
            EachBlock(m, ScanBlock)
        end
    end
end

-- The windows a block's click opens (each only once it is loaded).
local WINDOWS = { "AchievementFrame", "AchievementFrameAchievements", "EncounterJournal", "CollectionsJournal",
    "MountJournal", "WardrobeCollectionFrame", "ProfessionsFrame", "HousingDashboardFrame", "QuestFrame" }

local function ScanMap()
    for i = 1, #WINDOWS do ScanTable(_G[WINDOWS[i]], WINDOWS[i]) end
    local map = WorldMapFrame
    if not map then return end
    ScanTable(map, "map")
    ScanTable(QuestMapFrame, "questMap")
    ScanTable(QuestScrollFrame, "questScroll")
    local n = 0
    if type(map.dataProviders) == "table" then
        for provider in pairs(map.dataProviders) do
            n = n + 1
            if n <= 120 then ScanTable(provider, "mapProvider" .. n) end
        end
    end
    local pools = map.pinPools
    if type(pools) == "table" and map:IsShown() then
        ScanTable(pools, "map.pinPools")
        local pins = 0
        for template, pool in pairs(pools) do
            if type(pool) == "table" and pool.EnumerateActive then
                for pin in pool:EnumerateActive() do
                    pins = pins + 1
                    if pins > 400 then break end
                    ScanTable(pin, "pin:" .. tostring(template))
                end
            end
        end
    end
end

-- One report: owners with their field counts; the fields of an EllesmereUI
-- owner in full, of any other owner the first eight (all with "full").
local found = {}
local function FoundHit(label, k, by)
    local list = found[by]
    if not list then list = { n = 0 }; found[by] = list end
    list.n = list.n + 1
    if list.n <= 200 then list[list.n] = label .. "." .. k end
end

local function ReportTaint(full)
    wipe(found)
    scanChecked = 0
    scanHit = FoundHit
    Section("taint scan (tracker)", ScanTracker)
    Section("taint scan (map)", ScanMap)
    local total = 0
    for _, list in pairs(found) do total = total + list.n end
    Out("taint scan:", scanChecked, "fields checked,", total == 0 and "ALL SECURE" or (total .. " TAINTED"),
        "| map shown=" .. S(WorldMapFrame and WorldMapFrame:IsShown()), "combat=" .. S(InCombatLockdown()))
    for by, list in pairs(found) do
        Out("  tainted by " .. by .. ": " .. list.n .. " field(s)")
        local show = (full or by:find("EllesmereUI", 1, true)) and #list or math.min(#list, 8)
        local i = 1
        while i <= show do
            Out("    " .. table.concat(list, ", ", i, math.min(i + 4, show)))
            i = i + 5
        end
        if show < list.n then Out("    ... and " .. (list.n - show) .. " more") end
    end
end

-- The watch: the same scan on a timer, naming each tainted field the first
-- time it is seen (the first pass is the baseline, given as counts). The
-- tracker five times a second, the map once a second while it shows.
local watchTicker, watchSeen, watchBase, watchTick, watchNew
local function WatchHit(label, k, by)
    local name = label .. "." .. k .. " <- " .. by
    if watchSeen[name] then return end
    watchSeen[name] = true
    if watchBase then
        watchBase[by] = (watchBase[by] or 0) + 1
        return
    end
    watchNew = watchNew + 1
    if watchNew <= 6 then
        Out("WATCH new taint:", name)
    else
        Keep("WATCH new taint: " .. name)
    end
end

local function WatchPass()
    watchTick = watchTick + 1
    watchNew = 0
    scanHit = WatchHit
    local ok, err = pcall(ScanTracker)
    if ok and watchTick % 5 == 1 then ok, err = pcall(ScanMap) end
    if not ok then Out("WATCH failed:", err) end
    if watchNew > 6 then Out("WATCH ... and " .. (watchNew - 6) .. " more new (all in the saved output)") end
    if watchBase then
        local any
        for by, n in pairs(watchBase) do
            any = true
            Out("WATCH baseline: " .. n .. " field(s) already tainted by " .. by)
        end
        if not any then Out("WATCH baseline: all secure") end
        watchBase = nil
    end
end

-- While the watch runs, every action the game blocks or forbids is named too.
local blockedFrame
local BLOCKED_EVENTS = { "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "MACRO_ACTION_BLOCKED", "MACRO_ACTION_FORBIDDEN" }
local function WatchBlocked(on)
    if not blockedFrame then
        if not on then return end
        blockedFrame = CreateFrame("Frame")
        blockedFrame:SetScript("OnEvent", function(_, event, a, b)
            Out("BLOCKED:", event, a, b)
        end)
    end
    for i = 1, #BLOCKED_EVENTS do
        if on then
            pcall(blockedFrame.RegisterEvent, blockedFrame, BLOCKED_EVENTS[i])
        else
            pcall(blockedFrame.UnregisterEvent, blockedFrame, BLOCKED_EVENTS[i])
        end
    end
end

local function Watch(on)
    if watchTicker then watchTicker:Cancel(); watchTicker = nil end
    WatchBlocked(on)
    if not on then Out("watch off"); return end
    watchSeen, watchBase, watchTick = {}, {}, 0
    Out("watch on")
    watchTicker = C_Timer.NewTicker(0.2, WatchPass)
    WatchPass()
end

-------------------------------------------------------------------------------
-- /eqt probe [taint [full] | watch on|off | mark <text> | mouse | keep on|off
--             | click <kind> [id] | icon <kind> [id] | off]
-------------------------------------------------------------------------------
function EQT.Probe(msg)
    local cmd, a, b = (msg or ""):match("^(%S*)%s*(%S*)%s*(%S*)")
    if cmd == "" then
        Report()
    elseif cmd == "taint" then
        ReportTaint(a == "full")
    elseif cmd == "watch" then
        Watch(a == "on")
    elseif cmd == "mark" then
        Out("==== " .. ((msg or ""):match("^mark%s+(.*)") or ""))
    elseif cmd == "mouse" then
        ReportMouse()
    elseif cmd == "keep" then
        if InCombatLockdown() then Out("out of combat only"); return end
        -- Through the switch's owner, so its next flush keeps the state.
        EQT.KeptVisible(a == "on")
        Out("kept frames", a == "on" and "on" or "off")
    elseif cmd == "click" or cmd == "icon" then
        Arm(a, tonumber(b), cmd == "icon")
    elseif cmd == "off" then
        Disarm()
    else
        Out("/eqt probe | taint [full] | watch on|off | mark <text> | mouse | keep on|off | click <kind> [id] | icon <kind> [id] | off")
    end
end
