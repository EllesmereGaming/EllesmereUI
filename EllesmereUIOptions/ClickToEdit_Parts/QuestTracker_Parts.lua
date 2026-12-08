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
--    EUI Quest Tracker, on its own page: "Quests" and its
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

-- The options' pages: Blizzard's tracker (the Blizzard Quest Tracker tab)
-- and the EUI Quest Tracker.
local PAGE = "Quest Tracker"
local PAGE_EUI = "EUI Quest Tracker"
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
    -- A quest's title and its lines open their text sizes, whatever their
    -- state's color (owner 2026-11-30).
    titleSize = Nav("QUEST TEXT", "Title Text Size"),
    objSize  = Nav("QUEST TEXT", "Objective Text Size"),
    hotkey   = Nav("EXTRAS", "Quest Item Hotkey"),
}
-- The EUI tracker's parts open its own page.
local CNAV = {
    bg       = NavEUI("DISPLAY", "Background"),
    header   = NavEUI("DISPLAY", "Header Text"),
    topLine  = NavEUI("DISPLAY", "Header Line"),
    objSize  = NavEUI("QUEST TEXT", "Objective Text Size"),
    -- A recipe's title (Title Difficulty Colors' inline swatch colors it).
    title    = NavEUI("QUEST TEXT", "Title Difficulty Colors"),
    titleSize = NavEUI("QUEST TEXT", "Title Text Size"),
    zone     = NavEUI("QUEST LIST", "Group Quests by Zone"),
    -- The focus buttons draw the Quest Icons pick (owner 2026-11-30).
    qIcons   = NavEUI("QUEST LIST", "Quest Icons"),
    qItems   = NavEUI("QUEST LIST", "Quest Item Buttons"),
    scroll   = NavEUI("LAYOUT", "Scrollbar"),
}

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
local function Module(name) return rawget(_G, name) end
local function HeaderOf(name)
    local m = Module(name)
    return m and rawget(m, "Header")
end
local function MasterHeader(frame)
    return rawget(frame, "HeaderMenu") or rawget(frame, "Header")
end

-- The n-th block in use across the read sections.
local function NthBlock(n)
    for m = 1, #BLOCK_MODULES do
        local mod = Module(BLOCK_MODULES[m])
        local used = mod and rawget(mod, "usedBlocks")
        if type(used) == "table" then
            for _, byTemplate in pairs(used) do
                if type(byTemplate) == "table" then
                    for _, block in pairs(byTemplate) do
                        if type(block) == "table" then
                            n = n - 1
                            if n == 0 then return block end
                        end
                    end
                end
            end
        end
    end
    return nil
end
-- The n-th objective line across those blocks (one pass over the blocks).
local function NthLine(n)
    for m = 1, #BLOCK_MODULES do
        local mod = Module(BLOCK_MODULES[m])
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
                                    if n == 0 then return line end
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

-- Every block: its title (in any state), its quest icon (ours or Blizzard's
-- POI button) and its item button.
for i = 1, BLOCKS do
    local n = i
    Add({ id = "eqt.title" .. n, label = "Title Text Size", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local block = NthBlock(n)
              return block and TitleOf(block)
          end,
          nav = NAV.titleSize })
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
-- Every objective line, a done quest's turn-in line included.
for i = 1, LINES do
    local n = i
    Add({ id = "eqt.objective" .. n, label = "Objective Text Size", element = "EQT_Tracker",
          find = function()
              if not Skinned() then return nil end
              local line = NthLine(n)
              return line and rawget(line, "Text")
          end,
          nav = NAV.objSize })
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
--  The EUI Quest Tracker (EUI_CustomQuestTracker)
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
-- Line n of the list (the scroll child's rows, in pool order) when it is of
-- the kind wanted (the row's own kind: zone, recipe, quest, or obj, a quest's
-- objective or turn-in line; a table: any kind it names), shown and wholly
-- inside the scroll frame.
local function CustomLine(frame, n, want)
    local scroll = FirstOfType("ScrollFrame", frame:GetChildren())
    local child = scroll and scroll:GetScrollChild()
    local l = child and (select(n, child:GetChildren()))
    if not l or not l:IsShown() then return nil end
    local kind = rawget(l, "kind")
    if type(want) == "table" then
        if not want[kind] then return nil end
    elseif kind ~= want then
        return nil
    end
    local b, t = Span(l)
    local vb, vt = Span(scroll)
    if not b or not vb or b < vb - 1 or t > vt + 1 then return nil end
    return l
end

-- The custom tracker's parts find nothing while Blizzard's tracker is the one
-- in use.
local function CustomPart(id, label, find, nav, detached)
    if EllesmereUI.IS_FOREVER ~= true and ns.TRACKER_DEV ~= true then return end   -- RETAIL TRACKER GATE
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

-- A quest's title in any state and its every line open their text sizes; so
-- do the titles of retail's other tracked kinds (an achievement, a world
-- quest and the rest), which draw at the title size.
local TITLE_KINDS = { quest = true, collect = true, ach = true, activity = true, endeavor = true, bonus = true, wq = true }
-- kind (or kinds), label, row, then the part's id word where the kind is a table
local LINE_PARTS = {
    { "zone",      "Group Quests by Zone",  CNAV.zone },
    { TITLE_KINDS, "Title Text Size",       CNAV.titleSize, "quest" },
    { "recipe",    "Title Color",           CNAV.title },
    { "obj",       "Objective Text Size",   CNAV.objSize },
}
for i = 1, CUSTOM_LINES do
    local n = i
    for j = 1, #LINE_PARTS do
        local e = LINE_PARTS[j]
        local want = e[1]
        CustomPart("eqt.custom." .. (e[4] or want) .. n, e[2], function(frame)
            local l = CustomLine(frame, n, want)
            return l and rawget(l, "text")
        end, e[3])
    end
    -- A quest's icon, beside its title (its focus button).
    CustomPart("eqt.customFocus" .. n, "Quest Icons", function(frame)
        local l = CustomLine(frame, n, "quest")
        return l and rawget(l, "focus")
    end, CNAV.qIcons)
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
    -- The EUI tracker's own layer under UIParent (its secure quest overlay,
    -- which shows over a hovered quest, and its item buttons): the tracker's.
    layers = {
        { element = "EQT_Tracker", frame = function()
            local E = EQT()
            return E and E.CustomItemLayer
        end },
    },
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
