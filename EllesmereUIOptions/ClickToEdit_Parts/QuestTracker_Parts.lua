if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/QuestTracker_Parts.lua
--  Click to Edit Anything: the elements and parts of the Quest Tracker
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  The pieces of the UI Builder's close-up (builder questtracker/pieces.js),
--  each with the settings row it opens.
--    EllesmereUI look (Blizzard's tracker, skinned; retail, and WoW Forever
--      with the EUI tracker off), on Blizzard's tracker's page: every section
--      header -> Header Text, its minimize button -> Header Text, its divider
--      -> Header Line, every quest title by its state -> Title Color (WoW
--      Forever: Title Difficulty Colors) or Quest Status Colors, every
--      objective line -> Objective Text Size (WoW Forever: Color Objectives
--      by Progress), a done quest's line -> Quest Status Colors, every
--      quest icon -> Show Quest Icons, every item button -> Quest Item
--      Hotkey, the master header -> Hide All Objectives; the background (a
--      frame of ours beside the tracker) -> Background, its top line ->
--      Header Line.
--    Blizzard Style / Classic WoW UI: the tracker -> its DISPLAY section, the
--      master header and the item buttons as above.
--    EUI Quest Tracker (WoW Forever), on its own page: "Quests" and its
--      minimize mark -> Header Text, the count -> Objective Text Size, zone
--      headers -> Group Quests by Zone, the titles and lines as above, focus
--      buttons -> Quest Focus, item buttons -> Quest Item Buttons, the
--      scrollbar -> Scrollbar, the header line -> Header Line.
--  Blizzard's frames are only read (fields read raw, no method of theirs but
--  the widget reads the engine makes); the two trackers that draw through
--  Blizzard's shared widget pool give their headers alone. A custom line
--  counts only while it lies wholly inside the scroll frame (it clips).
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIQuestTracker"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local IsSecret = EllesmereUI.IsSecret
local type, rawget, select, pairs, pcall = type, rawget, select, pairs, pcall

-- The options' pages: Blizzard's tracker (retail's one page, WoW Forever's
-- Blizzard Quest Tracker tab) and WoW Forever's EUI Quest Tracker.
local PAGE = "Quest Tracker"
local PAGE_EUI = "EUI Quest Tracker"
local FOREVER = EllesmereUI.IS_FOREVER == true
local BLOCKS = 30     -- quest blocks of Blizzard's tracker offered
local LINES = 90      -- objective lines of Blizzard's tracker offered
local CUSTOM_LINES = 90
local CUSTOM_ITEMS = 12

local function Nav(section, row) return { module = FOLDER, page = PAGE, section = section, highlight = row } end
local function NavEUI(section, row) return { module = FOLDER, page = PAGE_EUI, section = section, highlight = row } end
-- Blizzard's tracker's parts open its page.
local NAV = {
    bg       = Nav("DISPLAY", "Background"),
    display  = Nav("DISPLAY"),
    topLine  = Nav("DISPLAY", "Header Line"),
    master   = Nav("DISPLAY", "Hide All Objectives"),
    icons    = Nav("DISPLAY", "Show Quest Icons"),
    header   = Nav("DISPLAY", "Header Text"),
    line     = Nav("DISPLAY", "Header Line"),
    objSize  = Nav("QUEST TEXT", "Objective Text Size"),
    objColor = Nav("QUEST TEXT", "Color Objectives by Progress"),
    -- WoW Forever's title color is the inline swatch of Title Difficulty Colors.
    title    = Nav("QUEST TEXT", FOREVER and "Title Difficulty Colors" or "Title Color"),
    done     = Nav("QUEST TEXT", "Quest Status Colors"),
    focus    = Nav("QUEST TEXT", "Quest Status Colors"),
    hotkey   = Nav("EXTRAS", "Quest Item Hotkey"),
}
-- The EUI tracker's parts open its own page (WoW Forever).
local CNAV = {
    bg       = NavEUI("DISPLAY", "Background"),
    header   = NavEUI("DISPLAY", "Header Text"),
    topLine  = NavEUI("DISPLAY", "Header Line"),
    objSize  = NavEUI("QUEST TEXT", "Objective Text Size"),
    objColor = NavEUI("QUEST TEXT", "Color Objectives by Progress"),
    title    = NavEUI("QUEST TEXT", "Title Difficulty Colors"),
    done     = NavEUI("QUEST TEXT", "Quest Status Colors"),
    focus    = NavEUI("QUEST TEXT", "Quest Status Colors"),
    zone     = NavEUI("QUEST LIST", "Group Quests by Zone"),
    -- The focus buttons (always shown) take their size from the title's.
    qFocus   = NavEUI("QUEST TEXT", "Title Text Size"),
    qItems   = NavEUI("QUEST LIST", "Quest Item Buttons"),
    scroll   = NavEUI("LAYOUT", "Scrollbar"),
}
-- The objective lines: on WoW Forever Color Objectives by Progress paints them.
local function ObjNav()
    if FOREVER then return NAV.objColor end
    return NAV.objSize
end
-- A done quest's line: named by the game's own string for it (the builder's
-- label; the client's translation, which L() hands back as it is).
local TURN_IN = rawget(_G, "QUEST_WATCH_QUEST_READY") or "Ready for turn-in"

local function EQT() return ns.EQT end
local function Custom() return ns.UseCustomTracker and ns.UseCustomTracker() == true end
local function Stock()
    local E = EQT()
    return E and E.Blizz and E.Blizz() == true
end
-- The EllesmereUI look on Blizzard's tracker.
local function Skinned() return not Custom() and not Stock() end
local PARTS = {}
local function Add(p) PARTS[#PARTS + 1] = p end

-------------------------------------------------------------------------------
--  Blizzard's tracker (read only)
-------------------------------------------------------------------------------
-- Every section with a header, in the skin's order.
local HEADER_MODULES = {
    "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker", "CampaignQuestObjectiveTracker",
    "QuestObjectiveTracker", "AdventureObjectiveTracker", "AchievementObjectiveTracker",
    "MonthlyActivitiesObjectiveTracker", "ProfessionsRecipeTracker", "BonusObjectiveTracker",
    "WorldQuestObjectiveTracker", "InitiativeTasksObjectiveTracker",
}
-- The sections whose blocks are read: never the two that draw through
-- Blizzard's shared widget pool (a call on their blocks taints it).
local BLOCK_MODULES = {
    "CampaignQuestObjectiveTracker", "QuestObjectiveTracker", "AdventureObjectiveTracker",
    "AchievementObjectiveTracker", "MonthlyActivitiesObjectiveTracker", "ProfessionsRecipeTracker",
    "BonusObjectiveTracker", "WorldQuestObjectiveTracker", "InitiativeTasksObjectiveTracker",
}
-- The sections whose block ids are quest ids (a title's state is read).
local QUEST_MODULES = {
    CampaignQuestObjectiveTracker = true, QuestObjectiveTracker = true,
    BonusObjectiveTracker = true, WorldQuestObjectiveTracker = true,
}

local function Module(name) return rawget(_G, name) end
local function HeaderOf(name)
    local m = Module(name)
    return m and rawget(m, "Header")
end
local function MasterHeader(frame)
    return rawget(frame, "HeaderMenu") or rawget(frame, "Header")
end

-- The n-th block in use across the read sections, and its section's name.
local function NthBlock(n)
    for m = 1, #BLOCK_MODULES do
        local name = BLOCK_MODULES[m]
        local mod = Module(name)
        local used = mod and rawget(mod, "usedBlocks")
        if type(used) == "table" then
            for _, byTemplate in pairs(used) do
                if type(byTemplate) == "table" then
                    for _, block in pairs(byTemplate) do
                        if type(block) == "table" then
                            n = n - 1
                            if n == 0 then return block, name end
                        end
                    end
                end
            end
        end
    end
    return nil
end
-- The n-th objective line across those blocks, and its block and section
-- (one pass over the blocks).
local function NthLine(n)
    for m = 1, #BLOCK_MODULES do
        local name = BLOCK_MODULES[m]
        local mod = Module(name)
        local used = mod and rawget(mod, "usedBlocks")
        if type(used) == "table" then
            for _, byTemplate in pairs(used) do
                if type(byTemplate) == "table" then
                    for _, block in pairs(byTemplate) do
                        local lines = type(block) == "table" and rawget(block, "usedLines")
                        if type(lines) == "table" then
                            for _, line in pairs(lines) do
                                if type(line) == "table" then
                                    n = n - 1
                                    if n == 0 then return line, block, name end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- A quest's state for its title: "focus", "done" or "quest".
local function QuestState(id)
    if type(id) ~= "number" or IsSecret(id) then return "quest" end
    local st = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    if st ~= nil and not IsSecret(st) and st == id then return "focus" end
    local done = C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
    if done == true then return "done" end
    return "quest"
end
local function BlockState(block, name)
    if not QUEST_MODULES[name] then return "quest" end
    return QuestState(rawget(block, "id"))
end
-- The first of the vararg list whose object type is otype (one list read).
local function FirstOfType(otype, ...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and k:GetObjectType() == otype then return k end
    end
    return nil
end
-- The first of the vararg list that carries both fields.
local function FirstWith(a, b, ...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and rawget(k, a) ~= nil and (b == nil or rawget(k, b) ~= nil) then return k end
    end
    return nil
end
-- A block's title: its title string, else its first font string (the skin
-- reads it the same way).
local function TitleOf(block)
    local title = rawget(block, "HeaderText")
    if title then return title end
    return FirstOfType("FontString", block:GetRegions())
end

-- The master header and its collapse-all button (every look).
Add({ id = "eqt.master", label = "Hide All Objectives", element = "EQT_Tracker",
      find = function(frame)
          if Custom() then return nil end
          local h = MasterHeader(frame)
          return h and rawget(h, "Text")
      end,
      nav = NAV.master })
Add({ id = "eqt.masterButton", label = "Hide All Objectives", element = "EQT_Tracker",
      find = function(frame)
          if Custom() then return nil end
          local h = MasterHeader(frame)
          return h and rawget(h, "MinimizeButton")
      end,
      nav = NAV.master })

-- Every section header, its minimize button and its divider (EllesmereUI look).
for i = 1, #HEADER_MODULES do
    local name = HEADER_MODULES[i]
    Add({ id = "eqt.header." .. name, label = "Header Text", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local h = HeaderOf(name)
              return h and rawget(h, "Text")
          end,
          nav = NAV.header })
    Add({ id = "eqt.minimize." .. name, label = "Minimize Button", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local h = HeaderOf(name)
              return h and rawget(h, "MinimizeButton")
          end,
          nav = NAV.header })
    -- Our divider, a texture of the tracker frame (EQT.HeaderDividers).
    Add({ id = "eqt.divider." .. name, label = "Header Line", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local E, h = EQT(), HeaderOf(name)
              local list = E and E.HeaderDividers
              return h and type(list) == "table" and list[h] or nil
          end,
          nav = NAV.line })
end
Add({ id = "eqt.divider.master", label = "Header Line", element = "EQT_Tracker",
      find = function(frame)
          if not Skinned() then return nil end
          local E, h = EQT(), MasterHeader(frame)
          local list = E and E.HeaderDividers
          return h and type(list) == "table" and list[h] or nil
      end,
      nav = NAV.line })

-- Every block: its title by state, its quest icon (ours or Blizzard's POI
-- button) and its item button.
local function TitlePart(id, label, nav, state, n)
    Add({ id = id .. n, label = label, element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local block, name = NthBlock(n)
              if not block or BlockState(block, name) ~= state then return nil end
              return TitleOf(block)
          end,
          nav = nav })
end
for i = 1, BLOCKS do
    local n = i
    TitlePart("eqt.title", "Title Color", NAV.title, "quest", n)
    TitlePart("eqt.titleDone", "Quest Status Colors", NAV.done, "done", n)
    TitlePart("eqt.titleFocus", "Quest Status Colors", NAV.focus, "focus", n)
    Add({ id = "eqt.questIcon" .. n, label = "Show Quest Icons", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local block = NthBlock(n)
              if not block then return nil end
              local E = EQT()
              local ours = E and E.BlockIcons
              local ico = type(ours) == "table" and ours[block] or nil
              if ico and ico:IsShown() then return ico end
              return rawget(block, "poiButton")
          end,
          nav = NAV.icons })
    Add({ id = "eqt.item" .. n, label = "Quest Item Hotkey", element = "EQT_Tracker",
          find = function()
              if Custom() then return nil end
              local block = NthBlock(n)
              return block and (rawget(block, "ItemButton") or rawget(block, "itemButton"))
          end,
          nav = NAV.hotkey })
end
-- Every objective line: a done quest's line is its turn-in line.
for i = 1, LINES do
    local n = i
    Add({ id = "eqt.objective" .. n, label = "Objective Text Size", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local line, block, name = NthLine(n)
              if not line or BlockState(block, name) == "done" then return nil end
              return rawget(line, "Text")
          end,
          nav = ObjNav })
    Add({ id = "eqt.turnIn" .. n, label = TURN_IN, element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local line, block, name = NthLine(n)
              if not line or BlockState(block, name) ~= "done" then return nil end
              return rawget(line, "Text")
          end,
          nav = NAV.done })
end

-- The background of the EllesmereUI look and its top line: a frame of ours
-- beside the tracker (never its child, so detached). Not an element of its
-- own: a background a little smaller than the tracker's frame would win
-- every hover and hide the tracker's parts.
local function BackgroundRegion(field)
    if not Skinned() then return nil end
    local bg = rawget(_G, "EllesmereUIQTBackground")
    return bg and rawget(bg, field)
end
-- Background's opacity is its color's alpha (the texture's own stays 1): at
-- 0 it draws nothing and is never offered.
local function BackgroundDrawn()
    local E = EQT()
    local c = E and E.DB and E.DB()
    local a = c and c.bgAlpha
    if a == nil then a = 0.5 end
    return type(a) == "number" and a > 0
end
Add({ id = "eqt.background", label = "Background", element = "EQT_Tracker",
      find = function()
          if not BackgroundDrawn() then return nil end
          return BackgroundRegion("_tex")
      end,
      nav = NAV.bg, detached = true })
Add({ id = "eqt.topLine", label = "Header Line", element = "EQT_Tracker",
      find = function() return BackgroundRegion("_divider") end,
      nav = NAV.topLine, detached = true })

-------------------------------------------------------------------------------
--  The Custom Quest Tracker (WoW Forever: EUI_CustomQuestTracker)
-------------------------------------------------------------------------------
-- A frame's bottom and top, nil while unread or secret.
local function Edges(f) return f:GetBottom(), f:GetTop() end
local function Span(f)
    if not f then return nil end
    local ok, b, t = pcall(Edges, f)
    if not ok or b == nil or t == nil or IsSecret(b) or IsSecret(t) then return nil end
    return b, t
end
-- The header: the frame's child that carries the minimize mark and the count.
local function CustomHeader(frame) return FirstWith("toggle", "count", frame:GetChildren()) end
-- The scrollbar track: the frame's plain child that carries the track's art.
local function TrackOf(...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and rawget(k, "bg") and rawget(k, "toggle") == nil and k:GetObjectType() == "Frame" then return k end
    end
    return nil
end
local function CustomTrack(frame) return TrackOf(frame:GetChildren()) end
-- A custom line's part kind: zone, recipe, the quest title's state (quest,
-- done, focus), or an objective (obj, or turnIn: a done quest's line). The
-- row's own kind is matched first, so the quest log is asked only for its
-- own rows.
local RAW_KIND = { zone = "zone", recipe = "recipe", quest = "quest", done = "quest", focus = "quest",
    obj = "obj", turnIn = "obj", questRow = "quest" }
local function LineIs(l, want)
    local kind = rawget(l, "kind")
    if kind == nil or kind ~= RAW_KIND[want] then return false end
    if want == "questRow" then return true end   -- a quest row in any state
    if kind == "quest" then return QuestState(rawget(l, "id")) == want end
    if kind == "obj" then
        local id = rawget(l, "id")
        local done = type(id) == "number" and not IsSecret(id) and id > 0 and C_QuestLog and C_QuestLog.IsComplete
            and C_QuestLog.IsComplete(id) == true
        return (want == "turnIn") == (done == true)
    end
    return true
end
-- Line n of the list (the scroll child's rows, in pool order) when it is of
-- the kind wanted, shown and wholly inside the scroll frame.
local function CustomLine(frame, n, want)
    local scroll = FirstOfType("ScrollFrame", frame:GetChildren())
    local child = scroll and scroll:GetScrollChild()
    local l = child and (select(n, child:GetChildren()))
    if not l or not LineIs(l, want) or not l:IsShown() then return nil end
    local b, t = Span(l)
    local vb, vt = Span(scroll)
    if not b or not vb or b < vb - 1 or t > vt + 1 then return nil end
    return l
end

-- WoW Forever alone has the custom tracker: nothing of it is built elsewhere.
local function CustomPart(id, label, find, nav, detached)
    if EllesmereUI.IS_FOREVER ~= true then return end
    Add({ id = id, label = label, element = "EQT_Tracker",
          find = function(frame)
              if not Custom() then return nil end
              return find(frame)
          end,
          nav = nav, detached = detached })
end
CustomPart("eqt.customHeader", "Header Text", function(frame)
    local h = CustomHeader(frame)
    return h and rawget(h, "text")
end, CNAV.header)
CustomPart("eqt.customMinimize", "Minimize Button", function(frame)
    local h = CustomHeader(frame)
    return h and rawget(h, "toggle")
end, CNAV.header)
CustomPart("eqt.customCount", "Quest Count", function(frame)
    local h = CustomHeader(frame)
    return h and rawget(h, "count")
end, CNAV.objSize)
CustomPart("eqt.customTopLine", "Header Line", function(frame)
    return rawget(frame, "topLine")
end, CNAV.topLine)
CustomPart("eqt.customScrollbar", "Scrollbar", CustomTrack, CNAV.scroll)

local LINE_PARTS = {
    { "zone",   "Group Quests by Zone",  CNAV.zone },
    { "quest",  "Title Color",           CNAV.title },
    { "recipe", "Title Color",           CNAV.title },
    { "done",   "Quest Status Colors", CNAV.done },
    { "focus",  "Quest Status Colors", CNAV.focus },
    { "obj",    "Objective Text Size",   CNAV.objColor },
    { "turnIn", TURN_IN,                 CNAV.done },
}
for i = 1, CUSTOM_LINES do
    local n = i
    for j = 1, #LINE_PARTS do
        local e = LINE_PARTS[j]
        local want = e[1]
        CustomPart("eqt.custom." .. want .. n, e[2], function(frame)
            local l = CustomLine(frame, n, want)
            return l and rawget(l, "text")
        end, e[3])
    end
    -- A quest's focus button, beside its title.
    CustomPart("eqt.customFocus" .. n, "Title Text Size", function(frame)
        local l = CustomLine(frame, n, "questRow")
        return l and rawget(l, "focus")
    end, CNAV.qFocus)
end
-- The item buttons: secure buttons on a layer of their own (EQT.CustomItemButtons).
for i = 1, CUSTOM_ITEMS do
    local n = i
    CustomPart("eqt.customItem" .. n, "Quest Item Buttons", function()
        local E = EQT()
        local list = E and E.CustomItemButtons
        return type(list) == "table" and list[n] or nil
    end, CNAV.qItems, true)
end

CTE.Register(FOLDER, {
    parts = PARTS,
    -- The tracker: its Background row, on the page of the tracker in use
    -- (Blizzard's under a stock look: its DISPLAY section, since only the
    -- EllesmereUI look has settings for its parts).
    links = {
        { key = "EQT_Tracker", nav = function()
            if Custom() then return CNAV.bg end
            if Stock() then return NAV.display end
            return NAV.bg
        end },
    },
})
