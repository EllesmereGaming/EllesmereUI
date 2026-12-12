if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/ForeverEssentials_Parts.lua
--  Click to Edit Anything: the elements and parts of Forever Essentials
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  WoW Forever only: the module loads there alone (its _Camelot TOC and the
--  camelot game type), so off WoW Forever the module test below returns and
--  nothing registers. Every Unlock Mode element gets a link of its own
--  (links). The Loot Feed's mover is a box Max Rows tall that draws nothing
--  itself, so it is never offered: its rows (and the Gold per Hour tracker)
--  are elements of their own, each linked to its source's switch. The Threat
--  Meter's bars are elements too (their texts reach past the window's rows).
--  The world map's own parts (map marker pins, the zone level and fishing
--  lines) hang from the map's scroll frame, an element only for them.
--  The flight time and the early exit button sit outside the bar's box, so
--  each is an element of its own. Read through one read-only export each:
--  module.FT_Bar, module.LF_Parts, module.MT_Pins, module.ZL_Texts.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIForeverEssentials"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded (every client but WoW Forever)
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local ns = EUI._ModuleNS[FOLDER]
local rawget, type, select, pcall = rawget, type, select, pcall
local IsSecret = EUI.IsSecret

local function Nav(page, section, highlight)
    return { module = FOLDER, page = page, section = section, highlight = highlight }
end

-- The first region of an object type of frame itself.
local function RegionIn(otype, ...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and r:GetObjectType() == otype then return r end
    end
    return nil
end
local function OwnRegion(frame, otype) return RegionIn(otype, frame:GetRegions()) end

-------------------------------------------------------------------------------
--  Flight Timer (its bar through module.FT_Bar)
-------------------------------------------------------------------------------
local P_TRAVEL = "Travel"
-- The time sits left of the bar and the early exit button right of it,
-- outside the bar's box: each is an element of its own (module.FT_Bar).
local timeFrames, exitFrames = {}, {}
local function BarPiece(out, name)
    local fn = ns.FT_Bar
    local b = type(fn) == "function" and fn() or nil
    local r = b and b:IsShown() and rawget(b, name)
    if r and r:IsShown() then out[1] = r else out[1] = nil end
    return out
end
local function TimeFrames() return BarPiece(timeFrames, "time") end
local function ExitFrames() return BarPiece(exitFrames, "exit") end
local function Self(frame) return frame end

local NAMES_NAV = Nav(P_TRAVEL, "DISPLAY", "Show Names")

local function Mark(frame, list, i)
    local t = rawget(frame, list)
    return type(t) == "table" and t[i] or nil
end
-- A stop scrolls through a clipping strip: counted only while its centre is
-- inside the clip (a stop outside it is not drawn).
local function RectOf(r) return r:GetRect() end
local function InClip(frame, region)
    local clip = rawget(frame, "clip")
    if not clip or not region then return nil end
    local ok, l, b, w, h = pcall(RectOf, clip)
    local ok2, rl, rb, rw, rh = pcall(RectOf, region)
    if not (ok and ok2) or l == nil or rl == nil then return nil end
    if IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h)
       or IsSecret(rl) or IsSecret(rb) or IsSecret(rw) or IsSecret(rh) then return nil end
    local cx, cy = rl + rw / 2, rb + rh / 2
    if cx < l or cx > l + w or cy < b or cy > b + h then return nil end
    return region
end
local function StopPart(k, what, label, nav)
    return {
        id = "fe.flightStop" .. what .. k, label = label, element = "EUI_FlightTimer",
        find = function(frame)
            local m = Mark(frame, "stops", k)
            return m and InClip(frame, m[what])
        end,
        nav = nav,
    }
end
local function EndPart(i, what, label, nav)
    return {
        id = "fe.flightEnd" .. what .. i, label = label, element = "EUI_FlightTimer",
        find = function(frame)
            local m = Mark(frame, "ends", i)
            return m and m[what]
        end,
        nav = nav,
    }
end
local STOPS = 12

-------------------------------------------------------------------------------
--  Threat Meter (its style groups read through ns.GetStyleValue). Its
--  window is EllesmereUIThreatMeterFrame; the bars are its .rows.
-------------------------------------------------------------------------------
local P_THREAT = "Threat"
local threatRows = {}
local function ThreatRows()
    local n = 0
    local f = rawget(_G, "EllesmereUIThreatMeterFrame")
    local rows = f and f:IsShown() and rawget(f, "rows")
    if type(rows) == "table" then
        for i = 1, #rows do
            local r = rows[i]
            if r and r:IsShown() then
                n = n + 1
                threatRows[n] = r
            end
        end
    end
    for i = #threatRows, n + 1, -1 do threatRows[i] = nil end
    return threatRows
end
local function IsPull(row) return rawget(row, "_key") == "pull" end
local function RowRegion(name)
    return function(row) return rawget(row, name) end
end

-------------------------------------------------------------------------------
--  Loot Feed (EllesmereUI._LootFeed; rows and the tracker row through
--  module.LF_Parts): each row is linked to the switch of its source.
-------------------------------------------------------------------------------
local P_LOOT = "Loot"
local SOURCE_ROW = {
    { "item:", "Items" }, { "money", "Money" }, { "rep:", "Reputation" },
    { "currency:", "Currencies" }, { "skill:", "Skill Ups" }, { "roll:", "Loot Rolls" },
}
local lootRows = {}
local function LootRows()
    local n = 0
    local fn = ns.LF_Parts
    local feed, summary
    if type(fn) == "function" then feed, summary = fn() end
    local list = feed and feed.rows
    if type(list) == "table" then
        for i = 1, #list do
            local r = list[i]
            if r and r:IsShown() then
                n = n + 1
                lootRows[n] = r
            end
        end
    end
    if summary and summary:IsShown() then
        n = n + 1
        lootRows[n] = summary
    end
    for i = #lootRows, n + 1, -1 do lootRows[i] = nil end
    return lootRows
end
local function LootRowNav(ctx)
    local r = ctx.frame
    if rawget(r, "pinned") then return Nav(P_LOOT, "SOURCES", "Gold per Hour Tracker") end
    local key = rawget(r, "key")
    if type(key) == "string" then
        for i = 1, #SOURCE_ROW do
            local p = SOURCE_ROW[i][1]
            if key:sub(1, #p) == p then return Nav(P_LOOT, "SOURCES", SOURCE_ROW[i][2]) end
        end
    end
    return Nav(P_LOOT, "LOOT FEED", "Enable Loot Feed")
end
local function LFStyle()
    local T = EUI._LootFeed
    return T and T.Get("style")
end
local TEXT_NAV = Nav(P_LOOT, "LAYOUT", "Text Size")
local function LootText(name)
    return {
        id = "fe.loot." .. name, label = "Text Size", element = "fe.lootRow",
        find = function(frame) return rawget(frame, name) end,
        nav = TEXT_NAV,
    }
end
-- A money amount is drawn as coin columns (a frame of numbers and coins sized
-- to them): the row's and the Icon Tray name row's, and the tracker's two lines
-- (the text before each line's coins, then the coins).
local function Shown(c) if c and c:IsShown() then return c end return nil end
local function LootCoins(id, get)
    return {
        id = "fe.loot." .. id, label = "Text Size", element = "fe.lootRow",
        find = function(frame) return Shown(get(frame)) end,
        nav = TEXT_NAV,
    }
end
local function LootLine(field, i)
    return function(frame)
        local t = rawget(frame, field)
        return type(t) == "table" and t[i] or nil
    end
end

-------------------------------------------------------------------------------
--  Junk Items (EllesmereUI._JunkItems): the title, then each cell's icon and
--  price (the cells are the window's child buttons, in order).
-------------------------------------------------------------------------------
local P_GENERAL = "General"
local function Cell(frame, k, ...)
    for i = 1, select("#", ...) do
        local c = select(i, ...)
        if type(c) == "table" and rawget(c, "_icon") then
            k = k - 1
            if k == 0 then return c end
        end
    end
    return nil
end
local function CellPart(k, field, label, highlight)
    return {
        id = "fe.junk" .. field .. k, label = label, element = "EUI_JunkList",
        find = function(frame)
            local c = Cell(frame, k, frame:GetChildren())
            return c and c:IsShown() and rawget(c, field) or nil
        end,
        nav = Nav(P_GENERAL, "JUNK ITEMS", highlight),
    }
end
local JUNK_CELLS = 6

-- Active Stance: the first row is named for the class.
-- The Fishing row a player sees: a key set before Fishing Mode keeps its "Fishing
-- Key" row; otherwise the toggle's row holds the Bobber Indicator and the
-- Fishing Keybind row the key the indicator shows.
local function FishingNav(modeRow)
    return function()
        local fi = EUI._Fishing
        local row = (fi and fi.Legacy()) and "Fishing Key" or modeRow
        return FOLDER, P_GENERAL, "FISHING", row
    end
end

local function StanceLabel()
    local _, cls = UnitClass("player")
    if IsSecret(cls) then cls = nil end
    if cls == "WARRIOR" then return "Show Current Stance" end
    if cls == "DRUID" then return "Show Current Form" end
    if cls == "PALADIN" then return "Show Current Aura" end
    if cls == "HUNTER" then return "Show Current Aspect" end
    return "Show Current Stance / Form"
end
local STANCE_SECTION = "ACTIVE STANCE, FORM, ASPECT & AURA"

-------------------------------------------------------------------------------
--  The world map's parts: the map's scroll frame is their element (never an
--  item itself); its own pins and lines are Blizzard's and have no part.
-------------------------------------------------------------------------------
local mapFrames = {}
local function MapFrames()
    local n = 0
    local wm = rawget(_G, "WorldMapFrame")
    local sc = wm and wm:IsShown() and rawget(wm, "ScrollContainer")
    if sc then
        local zl, mt = EUI._ZoneLevels, EUI._MapTravel
        if (zl and (zl.Get("enabled") or zl.Get("fishing"))) or (mt and mt.Get("enabled")) then
            n = 1
            mapFrames[1] = sc
        end
    end
    for i = #mapFrames, n + 1, -1 do mapFrames[i] = nil end
    return mapFrames
end
local MARKERS_NAV = Nav(P_GENERAL, "WORLD MAP", "Show Map Markers")
local function PinPart(i)
    return {
        id = "fe.mapPin" .. i, label = "Show Map Markers", element = "fe.worldmap",
        find = function()
            local pins = ns.MT_Pins
            local p = type(pins) == "table" and pins[i]
            return p and p:IsShown() and p or nil
        end,
        nav = MARKERS_NAV,
    }
end
local PINS = 80

local parts = {
    -- Flight Timer
    { id = "fe.flightTrack", label = "Bar", element = "EUI_FlightTimer",
      find = function(frame) return rawget(frame, "track") end,
      nav = Nav(P_TRAVEL, "LAYOUT", "Width") },
    { id = "fe.flightTime", label = "Show Time", element = "fe.flightTime", find = Self,
      nav = Nav(P_TRAVEL, "DISPLAY", "Show Time") },
    EndPart(1, "label", "Show Names", NAMES_NAV),
    EndPart(2, "label", "Show Names", NAMES_NAV),
    EndPart(1, "icon", "Show End Caps", Nav(P_TRAVEL, "DISPLAY", "Show End Caps")),
    EndPart(2, "icon", "Show End Caps", Nav(P_TRAVEL, "DISPLAY", "Show End Caps")),
    { id = "fe.flightYou", label = "You", element = "EUI_FlightTimer",
      find = function(frame)
          local m = rawget(frame, "you")
          return m and m.label
      end,
      nav = NAMES_NAV },
    { id = "fe.flightSeparator", label = "Show Separator", element = "EUI_FlightTimer",
      find = function(frame)
          local m = rawget(frame, "you")
          return m and m.icon
      end,
      nav = Nav(P_TRAVEL, "DISPLAY", "Show Separator") },
    { id = "fe.flightSpark", label = "Show Spark", element = "EUI_FlightTimer",
      find = function(frame) return rawget(frame, "spark") end,
      nav = Nav(P_TRAVEL, "DISPLAY", "Show Spark") },
    { id = "fe.flightExit", label = "Early Exit Button", element = "fe.flightExit", find = Self,
      nav = Nav(P_TRAVEL, "DISPLAY", "Early Exit Button") },

    -- Threat Meter: the window
    { id = "fe.threatBg", label = "Background", element = "EUI_ThreatMeter",
      find = function(frame)
          local a = ns.GetStyleValue and ns.GetStyleValue("colors", "bgAlpha")
          if type(a) ~= "number" or IsSecret(a) or a <= 0 then return nil end
          return rawget(frame, "bg")
      end,
      nav = Nav(P_THREAT, "WINDOW & BORDERS", "Background") },
    { id = "fe.threatHeader", label = "Header Height", element = "EUI_ThreatMeter",
      find = function(frame) return rawget(frame, "header") end,
      nav = Nav(P_THREAT, "HEADER", "Header Height") },
    { id = "fe.threatTitle", label = "Header Text Size", element = "EUI_ThreatMeter",
      find = function(frame) return rawget(frame, "title") end,
      nav = Nav(P_THREAT, "HEADER", "Header Text Size") },
    { id = "fe.threatFocus", label = "Enable Focus Tracking", element = "EUI_ThreatMeter",
      find = function(frame) return rawget(frame, "sourceBtn") end,
      nav = Nav(P_THREAT, "THREAT METER", "Enable Focus Tracking") },
    -- Threat Meter: each bar
    { id = "fe.threatBar", label = "Bar Height", element = "fe.threatRow",
      find = function(frame) if not IsPull(frame) then return rawget(frame, "fill") end end,
      nav = Nav(P_THREAT, "BARS", "Bar Height") },
    { id = "fe.threatPull", label = "Pull Aggro Bar", element = "fe.threatRow",
      find = function(frame) if IsPull(frame) then return rawget(frame, "fill") end end,
      nav = Nav(P_THREAT, "BARS", "Pull Aggro Bar") },
    { id = "fe.threatClassIcon", label = "Icon Style", element = "fe.threatRow",
      find = RowRegion("classIcon"), nav = Nav(P_THREAT, "BARS", "Icon Style") },
    { id = "fe.threatPetIcon", label = "Icon Style", element = "fe.threatRow",
      find = RowRegion("petIcon"), nav = Nav(P_THREAT, "BARS", "Icon Style") },
    { id = "fe.threatMarker", label = "Show Player Marker", element = "fe.threatRow",
      find = RowRegion("self"), nav = Nav(P_THREAT, "COLORS", "Custom Player Color") },
    { id = "fe.threatName", label = "Class-Colored Names", element = "fe.threatRow",
      find = RowRegion("label"), nav = Nav(P_THREAT, "BAR TEXT", "Class-Colored Names") },
    { id = "fe.threatValue", label = "Displayed Value", element = "fe.threatRow",
      find = RowRegion("value"), nav = Nav(P_THREAT, "BAR TEXT", "Displayed Value") },

    -- Loot Feed: each row (and the tracker row)
    { id = "fe.lootIcon", label = "Quality Borders", element = "fe.lootRow",
      find = function(frame)
          if LFStyle() == "TRAY" then return nil end
          return rawget(frame, "icon")
      end,
      nav = Nav(P_LOOT, "DISPLAY", "Quality Borders") },
    { id = "fe.lootAccent", label = "Accent Bar Width", element = "fe.lootRow",
      find = function(frame) return rawget(frame, "bar") end,
      nav = Nav(P_LOOT, "LOOT FEED", "Accent Bar Width") },
    LootText("name"), LootText("sub"), LootText("value"), LootText("badge"),
    LootCoins("coins", function(frame) return rawget(frame, "coins") end),
    LootCoins("calloutCoins", function(frame)
        local fn = ns.LF_Parts
        local feed = type(fn) == "function" and fn() or nil
        local c = feed and feed.callout
        if not (c and c:GetParent() == frame and c:IsShown()) then return nil end
        return rawget(c, "coins")
    end),
    { id = "fe.loot.pre1", label = "Text Size", element = "fe.lootRow", find = LootLine("pre", 1), nav = TEXT_NAV },
    { id = "fe.loot.pre2", label = "Text Size", element = "fe.lootRow", find = LootLine("pre", 2), nav = TEXT_NAV },
    LootCoins("coins2a", LootLine("coins2", 1)), LootCoins("coins2b", LootLine("coins2", 2)),
    { id = "fe.lootCallout", label = "Style", element = "fe.lootRow",
      find = function(frame)
          local fn = ns.LF_Parts
          local feed = type(fn) == "function" and fn() or nil
          local c = feed and feed.callout
          if c and c:GetParent() == frame and c:IsShown() then return c end
          return nil
      end,
      nav = Nav(P_LOOT, "LOOT FEED", "Style") },

    -- Junk Items
    { id = "fe.junkTitle", label = "Show Empty Bag Slots", element = "EUI_JunkList",
      find = function(frame) return OwnRegion(frame, "FontString") end,
      nav = Nav(P_GENERAL, "JUNK ITEMS", "Show Empty Bag Slots") },

    -- Active Stance, the Bobber Indicator
    { id = "fe.stanceIcon", label = "Icon Size", element = "EUI_ActiveForm",
      find = function(frame) return OwnRegion(frame, "Texture") end,
      nav = Nav(P_GENERAL, STANCE_SECTION, "Icon Size") },
    { id = "fe.bobberIcon", label = "Bobber Indicator", element = "EUI_FishingBobber",
      find = function(frame) return rawget(frame, "icon") end,
      nav = FishingNav("Toggle Fishing Mode") },
    { id = "fe.bobberKey", label = "Fishing Key", element = "EUI_FishingBobber",
      find = function(frame) return rawget(frame, "key") end,
      nav = FishingNav("Fishing Keybind") },

    -- The world map: the zone level and fishing lines
    { id = "fe.zoneLevel", label = "Show Zone Levels", element = "fe.worldmap",
      find = function()
          local fn = ns.ZL_Texts
          if type(fn) ~= "function" then return nil end
          return (fn())
      end,
      nav = Nav(P_GENERAL, "WORLD MAP", "Show Zone Levels") },
    { id = "fe.fishingSkill", label = "Show Fishing Skill", element = "fe.worldmap",
      find = function()
          local fn = ns.ZL_Texts
          if type(fn) ~= "function" then return nil end
          local _, fish = fn()
          return fish
      end,
      nav = Nav(P_GENERAL, "WORLD MAP", "Show Fishing Skill") },
}
for k = 1, STOPS do
    parts[#parts + 1] = StopPart(k, "label", "Stop Names", NAMES_NAV)
    parts[#parts + 1] = StopPart(k, "icon", "Flight Points", NAMES_NAV)
end
for k = 1, JUNK_CELLS do
    parts[#parts + 1] = CellPart(k, "_icon", "Icon Size", "Icon Size")
    parts[#parts + 1] = CellPart(k, "_price", "Price Position", "Price Position")
end
for i = 1, PINS do parts[#parts + 1] = PinPart(i) end

CTE.Register(FOLDER, {
    links = {
        { key = "EUI_FlightTimer", nav = Nav(P_TRAVEL, "FLIGHT TIMER", "Enable Flight Timer") },
        { key = "EUI_ThreatMeter", nav = Nav(P_THREAT, "THREAT METER", "Enable Threat Meter") },
        -- The mover is Max Rows tall and draws nothing itself: its rows are the items.
        { key = "EUI_LootFeed", nav = Nav(P_LOOT) },
        { key = "EUI_JunkList", nav = Nav(P_GENERAL, "JUNK ITEMS", "Enable Junk Items Window") },
        { key = "EUI_ActiveForm", nav = function()
            return FOLDER, P_GENERAL, STANCE_SECTION, StanceLabel()
        end },
        { key = "EUI_FishingBobber", nav = FishingNav("Toggle Fishing Mode") },
    },
    elements = {
        -- The piece is the item: these two are holders.
        { id = "fe.flightTime", label = "Flight Timer", frames = TimeFrames, holder = true,
          nav = Nav(P_TRAVEL, "DISPLAY", "Show Time") },
        { id = "fe.flightExit", label = "Flight Timer", frames = ExitFrames, holder = true,
          nav = Nav(P_TRAVEL, "DISPLAY", "Early Exit Button") },
        { id = "fe.lootRow", label = "Loot Feed", frames = LootRows, nav = LootRowNav },
        -- A bar is its fill, a holder: the fill and its texts are the items.
        { id = "fe.threatRow", label = "Threat Meter", frames = ThreatRows, holder = true,
          nav = Nav(P_THREAT, "BARS", "Bar Height") },
        { id = "fe.worldmap", label = "World Map", frames = MapFrames, holder = true,
          nav = Nav(P_GENERAL, "WORLD MAP", "Show Map Markers") },
    },
    parts = parts,
})
