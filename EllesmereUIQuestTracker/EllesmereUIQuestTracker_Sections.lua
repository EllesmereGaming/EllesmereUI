if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Sections.lua
--
-- Retail's other tracked kinds in our own quest tracker, each a section laid
-- out as the Professions section is: Blizzard's auto quest pop-ups, then the
-- world quests lead the list, above every quest group whatever the sorting and
-- grouping; collections, achievements, Traveler's Log activities and endeavors
-- come before the recipes, the area's bonus objectives (a scenario's bonus
-- steps with them) after them (Blizzard's order for those). Each section lists
-- what Blizzard's own module would, read from the same plain lists and written
-- as that module writes it.
--
-- A world quest's or bonus objective's hover shows the tracker's quest card
-- (its rewards), and with Quest Item Buttons on its quest item gets a button.
-- Under Group Quests by Zone, campaign quests form a Campaign group ahead of
-- the zones (EQT.QuestGroup), as Blizzard's tracker lists them apart.
--
-- Read only. Tracking, untracking and opening a window stay Blizzard's: a
-- row's clicks go, out of combat, through the tracker's secure overlay to that
-- entry's block in Blizzard's muted tracker (EQT.KindHeader); a pop-up row's
-- click goes to Blizzard's own block placed over it (_Kept.lua). Nothing here
-- edits a watch list or calls a tracker, map or journal function.
--
-- Cost: the list-changed events while our tracker is in use; a kind's update
-- events only while it has an entry listed. The tracked lists are read again
-- only after one of those events; a render with nothing tracked reads the
-- area's tasks and the world quest watch count, nothing else. No timer of this
-- file but while a row shows a time left: one render every 30 s for a world
-- quest about to expire, and for a timed scenario bonus step a 1 s tick that
-- writes that row's text and bar alone while the tracker shows.
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER == true then return end
local EQT = ns.EQT
local R = EQT.CustomRows
local IsSecret = EllesmereUI.IsSecret

-- A row kind per section (its font size is the titles'); a row's kind and id
-- find its block in Blizzard's tracker. Bonus objectives have no entry: their
-- header click does nothing in Blizzard's own tracker either.
local KINDS = { "collect", "ach", "activity", "endeavor", "bonus", "wq", "popup" }
for i = 1, #KINDS do
    R.SizeKey[KINDS[i]] = "titleFontSize"
    R.SizeDef[KINDS[i]] = 12
end
local MODULE = {
    collect  = "AdventureObjectiveTracker",
    ach      = "AchievementObjectiveTracker",
    activity = "MonthlyActivitiesObjectiveTracker",
    endeavor = "InitiativeTasksObjectiveTracker",
    wq       = "WorldQuestObjectiveTracker",
}

function EQT.KindHeader(kind, id)
    local name = MODULE[kind]
    local module = name and _G[name]
    local block = module and module.GetExistingBlock and module:GetExistingBlock(id)
    return block and block.HeaderButton
end

-- A task has a quest behind it: its row's hover shows the quest card.
EQT.cardKinds.wq = true
EQT.cardKinds.bonus = true

-- Campaign quests, as Blizzard's Campaign module picks them.
local CAMPAIGN = Enum.QuestClassification and Enum.QuestClassification.Campaign
function EQT.QuestGroup(questID)
    if CAMPAIGN and C_QuestInfoSystem.GetQuestClassification(questID) == CAMPAIGN then
        return TRACKER_HEADER_CAMPAIGN_QUESTS
    end
end

-- Retail's reward kinds for Quest Details and the quest card: reputation with
-- a major faction, honor, and the spells the quest teaches (those the player
-- can still learn, as Blizzard's quest window filters them).
local HONOR_ICON = "Interface\\Icons\\Achievement_LegionPVPTier4"
local REPUTATION_ICON = "Interface\\Icons\\UI_MajorFaction_%s"   -- by the faction's texture kit, as the quest window draws it
function EQT.MoreRewards(questID, r)
    local list = r.rewards
    local reps = C_QuestLog.GetQuestLogMajorFactionReputationRewards(questID)
    if reps then
        for i = 1, #reps do
            local data = C_MajorFactions.GetMajorFactionData(reps[i].factionID)
            if data and data.name then
                list[#list + 1] = { name = QUEST_REPUTATION_REWARD_TITLE:format(data.name),
                    texture = data.textureKit and REPUTATION_ICON:format(data.textureKit) or nil,
                    count = reps[i].rewardAmount, type = "reward",
                    tip = QUEST_REPUTATION_REWARD_TOOLTIP:format(reps[i].rewardAmount, data.name) }
            end
        end
    end
    local honor = GetQuestLogRewardHonor(questID)
    if honor and honor > 0 then
        list[#list + 1] = { name = HONOR, texture = HONOR_ICON, count = honor, type = "reward", tip = HONOR }
    end
    local spells = C_QuestInfoSystem.GetQuestRewardSpells(questID)
    if spells then
        for i = 1, #spells do
            local spellID = spells[i]
            local info = spellID and spellID > 0 and C_QuestInfoSystem.GetQuestRewardSpellInfo(questID, spellID)
            if info and info.texture
               and not C_SpellBook.IsSpellInSpellBook(spellID, Enum.SpellBookSpellBank.Player, true)
               and (not info.isBoostSpell or IsCharacterNewlyBoosted())
               and (not info.garrFollowerID or not C_Garrison.IsFollowerCollected(info.garrFollowerID)) then
                list[#list + 1] = { name = info.name, texture = info.texture, type = "reward", spellID = spellID }
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------
local anyRows = false       -- a section placed a row in this render (or held its world quests back)
local listed = {}           -- kind -> true while it has an entry (its update events)
local state = {}            -- one line's progress, for the objective color
local FAILED = OBJECTIVE_TRACKER_COLOR and OBJECTIVE_TRACKER_COLOR.Failed or DIM_RED_FONT_COLOR
-- A timer bar's fill: gold, red under a third of the time left (the tracker's own timer colors).
local TIMER_FILL, TIMER_LOW = { 1, 0.82, 0.2 }, { 1, 0.3, 0.3 }

-- The tracked ids per kind, as the game last listed them; read again after a
-- list event (listStale). collect: pairs of a trackable's type and id.
local lists = { collect = {} }
local listStale = true
local function Lists()
    if not listStale then return lists end
    lists.ach = C_ContentTracking.GetTrackedIDs(Enum.ContentTrackingType.Achievement)
    lists.activity = C_PerksActivities.GetTrackedPerksActivities().trackedIDs
    lists.endeavor = C_NeighborhoodInitiative.GetTrackedInitiativeTasks().trackedIDs
    local c = wipe(lists.collect)
    if ContentTrackingUtil.IsContentTrackingEnabled() then
        for _, trackableType in ipairs(C_ContentTracking.GetCollectableSourceTypes()) do
            for _, trackableID in ipairs(C_ContentTracking.GetTrackedIDs(trackableType)) do
                c[#c + 1] = trackableType
                c[#c + 1] = trackableID
            end
        end
    end
    listStale = false
    return lists
end
local TIME_LEFT = OBJECTIVE_TRACKER_COLOR and OBJECTIVE_TRACKER_COLOR.TimeLeft or DIM_RED_FONT_COLOR

-- A section's header. One that opens the list starts where the first quest
-- would (the tracker's rise under its own header, handed to AddSections).
local topRise
local function Header(key, text, y, width, collapsed)
    return R.Header(key, text, y, width, collapsed, topRise)
end

-- An entry's title row: the next y and the row's index (for Close).
local function Open(kind, id, title, y, width, titleX)
    local l, ny, first = R.Title(kind, id, title or "", titleX, y, width)
    local r, g, b = EQT.GetTitleRGB()
    l.text:SetTextColor(r, g, b, 1)
    anyRows = true
    listed[kind] = true
    return ny, first
end

-- A line under the open entry: the next y and the row. finished / failed /
-- warn pick its color; every write passes its alpha (a pooled row keeps the
-- one it last had).
local function Line(id, text, y, width, objX, finished, failed, warn)
    local l
    l, y = R.Line(id, text, objX, y, width)
    if failed or warn then
        local c = failed and FAILED or TIME_LEFT
        l.text:SetTextColor(c.r, c.g, c.b, 1)
    else
        state.finished = finished and true or false
        l.text:SetTextColor(EQT.CustomObjectiveRGBA(state))
    end
    return y, l
end

local function Close(first, y, width, titleX)
    return R.Span(first, titleX, width, y)
end

-------------------------------------------------------------------------------
-- Collections (appearances, decor): Blizzard's Adventure module.
-------------------------------------------------------------------------------
local NAVIGABLE = {
    [Enum.ContentTrackingTargetType.Vendor] = true,
    [Enum.ContentTrackingTargetType.JournalEncounter] = true,
}

local function Collections(y, width, titleX, objX, collapsed)
    local list = Lists().collect
    local shut, header
    for n = 1, #list, 2 do
        do
            local trackableType, trackableID = list[n], list[n + 1]
            local targetType, targetID = C_ContentTracking.GetCurrentTrackingTarget(trackableType, trackableID)
            if targetType then
                if not header then
                    header = true
                    y, shut = Header("@collect", ADVENTURE_TRACKING_MODULE_HEADER_TEXT, y, width, collapsed)
                    anyRows = true
                    listed.collect = true
                end
                if shut then return y end
                local id = ContentTrackingUtil.MakeCombinedID(trackableType, trackableID)
                local first
                y, first = Open("collect", id, C_ContentTracking.GetTitle(trackableType, trackableID), y, width, titleX)
                local objective = C_ContentTracking.GetObjectiveText(targetType, targetID)
                if not objective then
                    y = Line(id, CONTENT_TRACKING_RETRIEVING_INFO, y, width, objX)
                else
                    y = Line(id, "- " .. objective, y, width, objX)
                    if NAVIGABLE[targetType] then
                        local result, uiMapID = C_ContentTracking.GetBestMapForTrackable(trackableType, trackableID, true)
                        if result ~= Enum.ContentTrackingResult.DataPending then
                            if result ~= Enum.ContentTrackingResult.Success or not uiMapID then
                                y = Line(id, CONTENT_TRACKING_LOCATION_UNAVAILABLE, y, width, objX)
                            else
                                local navResult, navigable = C_ContentTracking.IsNavigable(trackableType, trackableID)
                                if navResult == Enum.ContentTrackingResult.Failure
                                   or (navResult == Enum.ContentTrackingResult.Success and not navigable) then
                                    y = Line(id, CONTENT_TRACKING_ROUTE_UNAVAILABLE, y, width, objX)
                                else
                                    local superType, superID = C_SuperTrack.GetSuperTrackedContent()
                                    if superType == trackableType and superID == trackableID then
                                        local waypoint = C_ContentTracking.GetWaypointText(trackableType, trackableID)
                                        if waypoint then
                                            y = Line(id, "- " .. OPTIONAL_QUEST_OBJECTIVE_DESCRIPTION:format(waypoint), y, width, objX)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                y = Close(first, y, width, titleX)
            end
        end
    end
    return y
end

-------------------------------------------------------------------------------
-- Achievements: at most five open criteria, then "...", as Blizzard lists them.
-------------------------------------------------------------------------------
local MAX_CRITERIA = 5

local function Achievements(y, width, titleX, objX, collapsed)
    local ids = Lists().ach
    local shut, header
    for i = 1, #ids do
        local id = ids[i]
        local _, name, _, _, _, _, _, description, _, _, _, _, earnedByMe = GetAchievementInfo(id)
        if name and not earnedByMe then
            if not header then
                header = true
                y, shut = Header("@ach", TRACKER_HEADER_ACHIEVEMENTS, y, width, collapsed)
                anyRows = true
                listed.ach = true
            end
            if shut then return y end
            local first
            y, first = Open("ach", id, name, y, width, titleX)
            local numCriteria = GetAchievementNumCriteria(id)
            if numCriteria > 0 then
                local shown = 0
                for c = 1, numCriteria do
                    local text, criteriaType, done, _, _, _, flags, assetID, quantityString, _, eligible =
                        GetAchievementCriteriaInfo(id, c)
                    if done or shown > MAX_CRITERIA then
                        -- not listed
                    elseif shown == MAX_CRITERIA and numCriteria > MAX_CRITERIA + 1 then
                        y = Line(id, "...", y, width, objX)
                        shown = shown + 1
                    else
                        if description and bit.band(flags, EVALUATION_TREE_FLAG_PROGRESS_BAR) == EVALUATION_TREE_FLAG_PROGRESS_BAR then
                            if quantityString:lower():find("interface\\moneyframe", 1, true) then
                                text = quantityString .. "\n" .. description
                            else
                                text = quantityString:gsub(" / ", "/") .. " " .. description
                            end
                        elseif criteriaType == CRITERIA_TYPE_ACHIEVEMENT and assetID then
                            local _, metaName = GetAchievementInfo(assetID)
                            text = metaName or text
                        end
                        y = Line(id, "- " .. (text or ""), y, width, objX, false, not eligible)
                        shown = shown + 1
                    end
                end
            elseif description and description ~= "" then
                y = Line(id, "- " .. description, y, width, objX, false, not IsAchievementEligible(id))
            end
            y = Close(first, y, width, titleX)
        end
    end
    return y
end

-------------------------------------------------------------------------------
-- Traveler's Log activities and endeavors: the open requirements, no dash.
-------------------------------------------------------------------------------
local function Requirements(kind, id, name, requirements, y, width, titleX, objX)
    local first
    y, first = Open(kind, id, name, y, width, titleX)
    if type(requirements) == "table" then
        for _, requirement in ipairs(requirements) do
            if not requirement.completed and requirement.requirementText then
                y = Line(id, (requirement.requirementText:gsub(" / ", "/")), y, width, objX)
            end
        end
    end
    return Close(first, y, width, titleX)
end

local function Activities(y, width, titleX, objX, collapsed)
    local ids = Lists().activity
    local shut, header
    for i = 1, #ids do
        local info = C_PerksActivities.GetPerksActivityInfo(ids[i])
        if info and not info.completed then
            if not header then
                header = true
                y, shut = Header("@activity", TRACKER_HEADER_MONTHLY_ACTIVITIES, y, width, collapsed)
                anyRows = true
                listed.activity = true
            end
            if shut then return y end
            y = Requirements("activity", info.ID, info.activityName, info.requirementsList, y, width, titleX, objX)
        end
    end
    return y
end

local function Endeavors(y, width, titleX, objX, collapsed)
    local ids = Lists().endeavor
    local shut, header
    for i = 1, #ids do
        local info = C_NeighborhoodInitiative.GetInitiativeTaskInfo(ids[i])
        if info and not info.completed then
            if not header then
                header = true
                y, shut = Header("@endeavor", TRACKER_HEADER_INITIATIVE_TASKS, y, width, collapsed)
                anyRows = true
                listed.endeavor = true
            end
            if shut then return y end
            y = Requirements("endeavor", info.ID, info.taskName, info.requirementsList, y, width, titleX, objX)
        end
    end
    return y
end

-------------------------------------------------------------------------------
-- Tasks: the area's bonus objectives, and the world quests (those of the area
-- that are not watched first, then the watched ones: in the area, on the map,
-- by id), as Blizzard's two modules list them.
-------------------------------------------------------------------------------
-- Time left. A world quest about to expire is read again every 30 s, and a
-- render is due when a pin's clock shows (one pending render at most, the
-- soonest). A timed scenario step's row and bar are written
-- alone once a second while they show; a render follows only when a timer
-- ends or its text changes height.
local wqTick = false             -- this render listed a world quest's time left
local clockWait                  -- seconds until the first pin's clock shows (EDGE.Badge)
local renderTimer, renderAt, stepTimer
local timed, timedN = {}, 0      -- this render's timed step rows: { row, step, index }

local function RenderTick()
    renderTimer = nil
    R.Queue()
end

-- A timed criteria's time left and its share of the duration; nothing once it
-- has ended.
local function TimeLeft(info)
    local duration = info and info.duration
    -- A time the game hides: the step lists without its timer.
    if IsSecret(duration) or (duration and IsSecret(info.elapsed)) then return end
    if duration and duration > 0 and info.elapsed <= duration and not (info.failed or info.completed) then
        local left = duration - info.elapsed
        return left, left / duration
    end
end

local function StepTime(step, index)
    return TimeLeft(C_ScenarioInfo.GetCriteriaInfoByStep(step, index))
end

local function StepTick()
    stepTimer = nil
    for i = 1, timedN do
        local t = timed[i]
        -- Folded away or hidden: the next render arms the tick again.
        if not t.row:IsVisible() then return end
        local ok, left, pct = pcall(StepTime, t.step, t.index)
        if not (ok and left) or not R.Repaint(t.row, BONUS_OBJECTIVE_TIME_LEFT:format(SecondsToClock(left))) then
            R.Queue()
            return
        end
        local fill = pct > 0.33 and TIMER_FILL or TIMER_LOW
        t.row.bar:SetValue(pct)
        t.row.bar:SetStatusBarColor(fill[1], fill[2], fill[3])
    end
    if timedN > 0 then stepTimer = C_Timer.NewTimer(1, StepTick) end
end

-- One task's rows. tracked: a watched world quest lists outside its area too.
local function Task(kind, questID, tracked, y, width, titleX, objX)
    local inArea, _, numObjectives, taskName = GetTaskInfo(questID)
    if not numObjectives or not (tracked or inArea) then return y end
    local title = taskName or C_QuestLog.GetTitleForQuestID(questID) or TRACKER_HEADER_OBJECTIVE
    -- The title, narrower beside its quest item button (room, down to itemBottom).
    local l, first, room, itemBottom, wait
    l, y, first, room, itemBottom, wait = R.TaskTitle(kind, questID, title, titleX, y, width)
    if wait and not (clockWait and clockWait <= wait) then clockWait = wait end
    local tr, tg, tb = EQT.GetTitleRGB()
    l.text:SetTextColor(tr, tg, tb, 1)
    anyRows = true
    listed[kind] = true
    for i = 1, numObjectives do
        local text, objectiveType, finished = GetQuestObjectiveInfo(questID, i, false)
        if text and text ~= "" then
            -- A progress objective: its percent in the text (many of the
            -- game's texts carry it already), and a bar under it.
            local pct = objectiveType == "progressbar" and not finished and (GetQuestProgressBarPercent(questID) or 0)
            if pct and not text:find("%", 1, true) then text = text .. " (" .. math.floor(pct) .. "%)" end
            local row
            y, row = Line(questID, "- " .. text, y, y < itemBottom and width - room or width, objX, finished)
            if pct then
                local a = EllesmereUI.ELLESMERE_GREEN
                y = R.Bar(row, y, math.min(math.max(pct / 100, 0), 1), a.r, a.g, a.b)
            end
        end
    end
    -- A world quest about to expire names its time left (refreshed below).
    if kind == "wq" and QuestUtils_ShouldDisplayExpirationWarning(questID) then
        local minutes = C_TaskQuest.GetQuestTimeLeftMinutes(questID)
        if minutes and minutes > 0 and minutes < WORLD_QUESTS_TIME_CRITICAL_MINUTES then
            y = Line(questID, BONUS_OBJECTIVE_TIME_LEFT:format(SecondsToTime(minutes * 60)), y, width, objX, false, false, true)
            wqTick = true
        end
    end
    if y < itemBottom + 2 then y = itemBottom + 2 end
    return Close(first, y, width, titleX)
end

local areaTasks          -- GetTasksTable, read once per render (WorldQuests, then Steps and Bonus)
local bonusHead          -- this render's Bonus Objectives header: nil = not placed, else whether folded shut

-- The one header of a scenario's bonus steps and the area's bonus objectives,
-- before the first row of either. Its text is Blizzard's: "Objective" once a
-- listed task asks to be shown as one.
local function BonusHeader(y, width, collapsed)
    local text = TRACKER_HEADER_BONUS_OBJECTIVES
    local tasks = areaTasks
    for i = 1, #tasks do
        local questID = tasks[i]
        if not C_QuestLog.IsWorldQuest(questID) and not C_QuestLog.GetQuestWatchType(questID) then
            local inArea, _, numObjectives, _, asObjective = GetTaskInfo(questID)
            if inArea and numObjectives and asObjective then
                text = TRACKER_HEADER_OBJECTIVE
                break
            end
        end
    end
    anyRows = true
    y, bonusHead = Header("@bonus", text, y, width, collapsed)
    return y
end

-- The area's bonus objectives, after a scenario's bonus steps (Steps, below)
-- and under their header when they placed it.
local function Bonus(y, width, titleX, objX, collapsed)
    if bonusHead then return y end
    areaTasks = areaTasks or GetTasksTable()
    local tasks = areaTasks
    for i = 1, #tasks do
        local questID = tasks[i]
        if not C_QuestLog.IsWorldQuest(questID) and not C_QuestLog.GetQuestWatchType(questID) then
            local inArea, _, numObjectives = GetTaskInfo(questID)
            if inArea and numObjectives then
                if bonusHead == nil then
                    y = BonusHeader(y, width, collapsed)
                    if bonusHead then return y end
                end
                y = Task("bonus", questID, false, y, width, titleX, objX)
            end
        end
    end
    return y
end

-- A scenario's bonus steps, first under that header as in Blizzard's module:
-- the steps it lists (a step another one supersedes shows until it is
-- complete, the superseding one after), each under its own name with its
-- criteria as lines and the time left of a timed one. Blizzard's block for a
-- step has no header, so a row has no click.
local stepIn, stepHidden = {}, {}

local function StepDone(step)
    local _, _, numCriteria = C_Scenario.GetStepInfo(step)
    for c = 1, numCriteria or 0 do
        local info = C_ScenarioInfo.GetCriteriaInfoByStep(step, c)
        if info and not info.completed then return false end
    end
    return true
end

-- The steps to list, in the game's order: steps (the game's list) and
-- stepHidden (those a superseding pair holds back).
local function StepList()
    local inScenario = C_Scenario.IsInScenario()
    if IsSecret(inScenario) or not inScenario then return end
    local steps = C_Scenario.GetBonusSteps()
    if not steps[1] then return end
    wipe(stepIn)
    wipe(stepHidden)
    for i = 1, #steps do stepIn[steps[i]] = true end
    local supersedes = C_Scenario.GetSupersededObjectives()
    for i = 1, #supersedes do
        local by, step = supersedes[i][1], supersedes[i][2]
        if stepIn[step] then
            stepHidden[StepDone(step) and step or by] = true
        end
    end
    return steps
end

local function Steps(y, width, titleX, objX, collapsed)
    local steps = StepList()
    if not steps then return y end
    areaTasks = areaTasks or GetTasksTable()
    for i = 1, #steps do
        local step = steps[i]
        local name, _, numCriteria, _, _, _, show = C_Scenario.GetStepInfo(step)
        if show and not stepHidden[step] then
            if bonusHead == nil then
                y = BonusHeader(y, width, collapsed)
                if bonusHead then return y end
            end
            local first
            y, first = Open("bonus", -step, name, y, width, titleX)
            listed.step = true
            for c = 1, numCriteria or 0 do
                local info = C_ScenarioInfo.GetCriteriaInfoByStep(step, c)
                if info then
                    local text = info.description or ""
                    if not info.isWeightedProgress and not info.isFormatted then
                        text = string.format("%d/%d %s", info.quantity, info.totalQuantity, text)
                    end
                    y = Line(-step, "- " .. text, y, width, objX, info.completed, info.failed)
                    local left, pct = TimeLeft(info)
                    if left then
                        local row
                        y, row = Line(-step, BONUS_OBJECTIVE_TIME_LEFT:format(SecondsToClock(left)),
                            y, width, objX, false, false, true)
                        local fill = pct > 0.33 and TIMER_FILL or TIMER_LOW
                        y = R.Bar(row, y, pct, fill[1], fill[2], fill[3])
                        timedN = timedN + 1
                        local t = timed[timedN]
                        if not t then t = {}; timed[timedN] = t end
                        t.row, t.step, t.index = row, step, c
                    end
                end
            end
            y = Close(first, y, width, titleX)
        end
    end
    return y
end

local watchedWQ = {}
local function ByArea(a, b)
    local inA, onA = GetTaskInfo(a)
    local inB, onB = GetTaskInfo(b)
    if inA ~= inB then return inA and true or false end
    if onA ~= onB then return onA and true or false end
    return a < b
end

-- The section's header before its first row: the next y, and whether folded.
-- World quests count as quests (owner 2026-12-16): the tracker's header
-- folded, they fold with the quests, no header shown, and still keep the
-- tracker from counting as empty.
local function WorldQuestHeader(y, width, collapsed)
    anyRows = true
    listed.wq = true
    if collapsed.all then return y, true end
    return Header("@wq", TRACKER_HEADER_WORLD_QUESTS, y, width, collapsed)
end

local function WorldQuests(y, width, titleX, objX, collapsed)
    local shut, header
    -- The render's first section: the list is kept for Steps and Bonus.
    local tasks = GetTasksTable()
    areaTasks = tasks
    for i = 1, #tasks do
        local questID = tasks[i]
        if C_QuestLog.IsWorldQuest(questID) and not C_QuestLog.GetQuestWatchType(questID) then
            local inArea, _, numObjectives = GetTaskInfo(questID)
            if inArea and numObjectives then
                if not header then
                    header = true
                    y, shut = WorldQuestHeader(y, width, collapsed)
                end
                if shut then return y end
                y = Task("wq", questID, false, y, width, titleX, objX)
            end
        end
    end
    wipe(watchedWQ)
    for i = 1, C_QuestLog.GetNumWorldQuestWatches() do
        watchedWQ[#watchedWQ + 1] = C_QuestLog.GetQuestIDForWorldQuestWatchIndex(i)
    end
    if watchedWQ[2] then table.sort(watchedWQ, ByArea) end
    for i = 1, #watchedWQ do
        local questID = watchedWQ[i]
        local _, _, numObjectives = GetTaskInfo(questID)
        if numObjectives then
            if not header then
                header = true
                y, shut = WorldQuestHeader(y, width, collapsed)
            end
            if shut then return y end
            y = Task("wq", questID, true, y, width, titleX, objX)
        end
    end
    return y
end

-------------------------------------------------------------------------------
-- Auto quest pop-ups, first in the list. Rows take no click: Blizzard's invisible
-- block over each (_Kept.lua) does, since opening the quest from ours taints.
-------------------------------------------------------------------------------
local popRows = {}      -- questID -> its title row this render
local POP_RGB = NORMAL_FONT_COLOR
local POP_GAP = 6   -- icon to title, as the quests' focus buttons

function EQT.PopupRow(questID) return popRows[questID] end

local function NoClick(l)
    l.noClick = true
    l:SetMouseClickEnabled(false)
end

local function PopLine(questID, text, y, width, objX, gold)
    local l
    y, l = Line(questID, text, y, width, objX)
    if gold then l.text:SetTextColor(POP_RGB.r, POP_RGB.g, POP_RGB.b, 1) end
    NoClick(l)
    return y
end

-- The pop-ups Blizzard's quest and campaign modules list (their ShouldDisplayQuest).
local function Listed(questID)
    if C_QuestLog.IsQuestBounty(questID) or C_QuestLog.IsQuestDisabledForSession(questID) then return false end
    return not C_QuestLog.IsQuestTask(questID)
        or C_QuestInfoSystem.GetQuestClassification(questID) == Enum.QuestClassification.Campaign
end

-- The pop-up's mark: a gold band behind its rows and, in the focus buttons'
-- column, the quest's icon as Quest Icons draws one (none under None).
local function Mark(l, questID, complete)
    if not l.popBand then
        l.popBand = l:CreateTexture(nil, "BACKGROUND", nil, -8)
        l.popBand:SetColorTexture(POP_RGB.r, POP_RGB.g, POP_RGB.b, 0.14)
        l.popIcon = l:CreateTexture(nil, "ARTWORK")
    end
    local style = EQT.Cfg("customQuestIcons")
    local font = EQT.Cfg("titleFontSize") or 12
    local size = font + 6
    local rise = style ~= "none" and (size - font) / 2 or 0
    -- Type art only where quest rows draw it (Map Style has pins of its own).
    -- Each part is written only when what it shows changed (anchors are on the row).
    local icon, band = l.popIcon, l.popBand
    if style == "none" then
        icon:Hide()
    else
        if style == "map" or not R.TypeIcon(icon, questID, complete, size) then
            local atlas = complete and "QuestTurnin" or "QuestNormal"
            if icon.iconAtlas ~= atlas or icon.iconSize ~= size then
                icon.iconAtlas, icon.iconSize = atlas, size
                icon:SetTexCoord(0, 1, 0, 1)
                icon:SetAtlas(atlas)
                icon:SetSize(size, size)
            end
        end
        if icon.atSize ~= size or icon.atFont ~= font then
            icon.atSize, icon.atFont = size, font
            icon:ClearAllPoints()
            icon:SetPoint("CENTER", l, "TOPLEFT", -POP_GAP - size / 2, -font / 2)
        end
        icon:Show()
    end
    l.popX = style ~= "none" and size + POP_GAP or 0  -- Blizzard's block starts here (_Kept.lua)
    if band.atX ~= l.popX or band.atRise ~= rise or band.atW ~= l.spanW or band.atH ~= l.spanH then
        band.atX, band.atRise, band.atW, band.atH = l.popX, rise, l.spanW, l.spanH
        band:ClearAllPoints()
        band:SetPoint("TOPLEFT", l, "TOPLEFT", -l.popX - 3, rise + 2)
        band:SetSize(l.spanW + l.popX + 6, l.spanH + rise + 4)
    end
    band:Show()
end

local function Popups(y, width, titleX, objX)
    local had = EQT.popupsListed
    wipe(popRows)
    EQT.popupsListed = false
    -- Blizzard lists none while its splash screen shows.
    if not (SplashFrame and SplashFrame:IsShown()) then
        for i = 1, GetNumAutoQuestPopUps() do
            local questID, popUpType = GetAutoQuestPopUp(i)
            local title = questID and not popRows[questID] and Listed(questID)
                and C_QuestLog.GetTitleForQuestID(questID)
            if title and title ~= "" then
                if y == 0 then y = topRise end
                local l, first
                local complete = popUpType == "COMPLETE"
                l, y, first = R.Title("popup", questID, title, titleX, y, width)
                local r, g, b = EQT.GetTitleRGB()
                l.text:SetTextColor(r, g, b, 1)
                NoClick(l)
                if complete then
                    y = PopLine(questID, C_QuestLog.IsQuestTask(questID) and QUEST_WATCH_POPUP_CLICK_TO_COMPLETE_TASK
                        or QUEST_WATCH_POPUP_CLICK_TO_COMPLETE, y, width, objX, true)
                else
                    y = PopLine(questID, QUEST_WATCH_POPUP_QUEST_DISCOVERED, y, width, objX, true)
                    y = PopLine(questID, QUEST_WATCH_POPUP_CLICK_TO_VIEW, y, width, objX)
                end
                y = Close(first, y, width, titleX)
                Mark(l, questID, complete)
                popRows[questID] = l
                anyRows = true
                EQT.popupsListed = true
            end
        end
    end
    -- Blizzard's blocks follow the rows (placed, or muted with none left).
    if had or EQT.popupsListed then EQT.KeptDirty() end
    return y
end

-------------------------------------------------------------------------------
-- Events. The list-changed events always; a kind's own update events only
-- while it has an entry tracked (its data may arrive after the list did), a
-- scenario's criteria events only while a step is listed.
-------------------------------------------------------------------------------
local evt = CreateFrame("Frame")
-- A scenario's events change no tracked list.
local STEP_EVENT = { SCENARIO_UPDATE = true, SCENARIO_BONUS_VISIBILITY_UPDATE = true, SCENARIO_CRITERIA_UPDATE = true,
    CRITERIA_COMPLETE = true, SCENARIO_COMPLETED = true }
evt:SetScript("OnEvent", function(_, event)
    if not STEP_EVENT[event] then listStale = true end
    R.Queue()
end)

local UPDATES = {
    collect  = { "TRACKING_TARGET_INFO_UPDATE", "TRACKABLE_INFO_UPDATE", "TRANSMOG_COLLECTION_SOURCE_ADDED" },
    ach      = { "TRACKED_ACHIEVEMENT_UPDATE", "ACHIEVEMENT_EARNED" },
    activity = { "PERKS_ACTIVITIES_TRACKED_UPDATED", "PERKS_ACTIVITY_COMPLETED" },
    endeavor = { "INITIATIVE_TASKS_TRACKED_UPDATED", "NEIGHBORHOOD_INITIATIVE_UPDATED" },
    step     = { "SCENARIO_CRITERIA_UPDATE", "CRITERIA_COMPLETE", "SCENARIO_COMPLETED" },
}
local listening = {}

local function SyncEvents()
    for kind, events in pairs(UPDATES) do
        local l = lists[kind]
        local on = (listed[kind] or (l and l[1] ~= nil)) and true or false
        if on ~= (listening[kind] or false) then
            listening[kind] = on
            for i = 1, #events do
                if on then evt:RegisterEvent(events[i]) else evt:UnregisterEvent(events[i]) end
            end
        end
    end
end

-------------------------------------------------------------------------------
-- The tracker's render calls in three times: before its quests ("top": the
-- world quests), before its recipes and after them. A
-- section that fails (a value the game keeps secret inside an instance cannot
-- be compared or measured) leaves no row behind and the rest of the list
-- stands. Its first error of a session is named only under dev mode
-- (/euidev); in play the section is simply left out.
-------------------------------------------------------------------------------
local reported = {}
local function Run(fn, y, width, titleX, objX, collapsed)
    local mark, items = R.Mark()
    local rows, timers = anyRows, timedN
    local ok, result = pcall(fn, y, width, titleX, objX, collapsed)
    if ok then return result end
    R.Rewind(mark, items)
    anyRows, timedN = rows, timers
    if fn == Popups then
        -- Its rows went with the rewind: no Blizzard block may stay over the rows after it.
        wipe(popRows)
        EQT.popupsListed = false
        EQT.KeptDirty()
    end
    if not reported[fn] and EllesmereUI.IsDevModeActive() then
        reported[fn] = true
        geterrorhandler()(result)
    end
    return y
end

-- where: "top" (the render's first call), false (before the recipes), true
-- (after them).
function EQT.AddSections(y, width, titleX, objX, collapsed, where, rise)
    topRise = rise
    if where == "top" then
        anyRows = false
        wqTick, clockWait = false, nil
        timedN = 0
        wipe(listed)
        bonusHead, areaTasks = nil, nil
        y = Run(Popups, y, width, titleX, objX, collapsed)
        return Run(WorldQuests, y, width, titleX, objX, collapsed)
    end
    if not where then
        y = Run(Collections, y, width, titleX, objX, collapsed)
        y = Run(Achievements, y, width, titleX, objX, collapsed)
        y = Run(Activities, y, width, titleX, objX, collapsed)
        return Run(Endeavors, y, width, titleX, objX, collapsed)
    end
    local before = y
    y = Run(Steps, y, width, titleX, objX, collapsed)
    if y == before then bonusHead = nil end   -- nothing placed, or the section failed and left no row
    y = Run(Bonus, y, width, titleX, objX, collapsed)
    areaTasks = nil
    SyncEvents()
    local wait = clockWait and clockWait + 1
    if wqTick and not (wait and wait < 30) then wait = 30 end
    if wait then
        local at = GetTime() + wait
        if not renderTimer or renderAt > at then
            if renderTimer then renderTimer:Cancel() end
            renderTimer, renderAt = C_Timer.NewTimer(wait, RenderTick), at
        end
    elseif renderTimer then
        renderTimer:Cancel()
        renderTimer = nil
    end
    if timedN > 0 then
        if not stepTimer then stepTimer = C_Timer.NewTimer(1, StepTick) end
    elseif stepTimer then
        stepTimer:Cancel()
        stepTimer = nil
    end
    return y
end

-- Whether this render placed a section's row, or held back world quests
-- under the tracker's folded header (it folds the quests and the world
-- quests alone, web bug #785; every other section is placed).
function EQT.SectionsAny() return anyRows end

EQT.retailInits[#EQT.retailInits + 1] = function()
    for _, e in ipairs({ "CONTENT_TRACKING_UPDATE", "CONTENT_TRACKING_IS_ENABLED_UPDATE", "TRACKED_ACHIEVEMENT_LIST_CHANGED",
        "PERKS_ACTIVITIES_TRACKED_LIST_CHANGED", "INITIATIVE_TASKS_TRACKED_LIST_CHANGED", "PLAYER_ENTERING_WORLD",
        "SCENARIO_UPDATE", "SCENARIO_BONUS_VISIBILITY_UPDATE" }) do
        evt:RegisterEvent(e)
    end
    -- A pop-up comes and goes with no event: Blizzard's calls are heard.
    hooksecurefunc("AddAutoQuestPopUp", R.Queue)
    hooksecurefunc("RemoveAutoQuestPopUp", R.Queue)
end
