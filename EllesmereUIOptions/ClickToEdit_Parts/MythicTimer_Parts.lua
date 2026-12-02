if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/MythicTimer_Parts.lua
--  Click to Edit Anything: the elements and parts of Mythic+ Tools
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  The pieces of the UI Builder's close-up (builder mythic/pieces.js), each
--  with the settings row it opens:
--    Mythic+ Timer (EMT_MythicTimer): the window -> Background Opacity; the
--      title, affixes, clock (or the clock inside the bar), detail clock, key
--      level, deaths line, the three threshold texts, ticks, timer bar, forces
--      bar, current pull, forces label and percent, each boss line and its
--      time, PREVIEW.
--    Kick Tracker bars: each shown row an element (-> Bar Width), its icon,
--      name, timer and marker (Display Elements).
--    Cast Bars: each shown bar an element (-> Width), its icon, spell name,
--      target, timer, raid marker, icon divider and
--      Important Cast Glow. The rows and bars are elements of their own, read
--      from the pools' read-only exports (ns.KTB_Rows, ns.TSB_Bars): the
--      groups' frames are one bar tall or four rows tall, and a hover reaches
--      only what lies inside an element's frame.
--    Target / Focus Cast Bars: the bar, icon, texts, spark, kick tick and
--      mid-cast window, shield and interrupted flash (ns.TFB_Bars, the bars'
--      read-only export: their fields sit on tables no frame reaches).
--    Run Summary (a window of its own, registered here): the window, its
--      title and sub line, the run picker and every column's header and cells.
--  The Kick Tracker's nameplate icons live in the plate tree, which refuses
--  every measurement: they are never parts.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIMythicTimer"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local IsSecret = EllesmereUI.IsSecret
local select, rawget, type, pcall = select, rawget, type, pcall

local PAGE_TIMER, PAGE_TSB, PAGE_TFB, PAGE_KT, PAGE_RS =
    "Mythic+ Timer", "Targeted Spell Bars", "Target/Focus Bars", "Kick Tracker", "Run Summary"
local BOSSES = 8      -- boss lines (the objective row pool)
local PULLS = 4       -- current pull segments
local SEGS = 3        -- the Gaps style's timer segments
local TSB_BARS = 10   -- Cast Bars' Max Bars, at most 10
local KT_ROWS = 5     -- Kick Tracker rows (a party)
local RS_ROWS = 6     -- Run Summary rows: the column header and five members

local function Nav(page, section, row)
    return { module = FOLDER, page = page, section = section, highlight = row }
end

-- The module's profile (Lite DB), read at call time.
local function Profile()
    local db = _G._EMT_AceDB
    return db and db.profile
end
local function Sub(key)
    local p = Profile()
    return p and p[key]
end

-- The first shown child (of the vararg list) that carries field.
local function NthWith(field, n, ...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and rawget(k, field) ~= nil then
            n = n - 1
            if n == 0 then return k end
        end
    end
    return nil
end
-- The n-th of the vararg list whose object type is otype.
local function NthOfType(otype, n, ...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and k:GetObjectType() == otype then
            n = n - 1
            if n == 0 then return k end
        end
    end
    return nil
end

local PARTS = {}
local function Add(p) PARTS[#PARTS + 1] = p end

-------------------------------------------------------------------------------
--  Mythic+ Timer
-------------------------------------------------------------------------------
local function InBar()
    return Sub("timerInBar") == true and Sub("showTimerBar") ~= false
end
local function Field(name) return function(frame) return rawget(frame, name) end end

local function TimerPart(id, label, find, section, row)
    Add({ id = id, label = label, element = "EMT_MythicTimer", find = find,
          nav = Nav(PAGE_TIMER, section, row) })
end

TimerPart("emt.title", "Title Size", Field("_titleFS"), "TITLE AND AFFIXES", "Title Size")
TimerPart("emt.affix", "Show Affix", Field("_affixFS"), "TITLE AND AFFIXES", "Show Affix")
-- Drawn at Timer Size beside the clock (the Show Title cog's row).
TimerPart("emt.keyLevel", "Show Key Level on Timer", Field("_keyLevelFS"), "TITLE AND AFFIXES", "Show Title")
-- The deaths line: no row of its own; Death Gap sits in Title/Affix
-- Position's cog.
TimerPart("emt.deaths", "Death Gap", Field("_deathFS"), "TITLE AND AFFIXES", "Title/Affix Position")
TimerPart("emt.clock", "Timer Size", function(frame)
    if InBar() then return nil end
    return rawget(frame, "_timerFS")
end, "TIMER", "Timer Size")
TimerPart("emt.clockInBar", "Move Timer Inside Bar", function(frame)
    if not InBar() then return nil end
    return rawget(frame, "_barTimerFS")
end, "TIMER BAR", "Move Timer Inside Bar")
TimerPart("emt.clockDetail", "Timer Format", Field("_timerDetailFS"), "TIMER", "Timer Format")
TimerPart("emt.preview", "Show/Hide Preview", Field("_previewFS"), "DISPLAY", "Enable Mythic+ Timer")

-- The timer bar: Timer Bar Height, or Move Timer Inside Bar while the clock
-- sits in it (the bar then takes In-Bar Height).
TimerPart("emt.bar", "Timer Bar Height", function(frame)
    if InBar() then return nil end
    return rawget(frame, "_barHost")
end, "TIMER BAR", "Timer Bar Height")
TimerPart("emt.barInBar", "Move Timer Inside Bar", function(frame)
    if not InBar() then return nil end
    return rawget(frame, "_barHost")
end, "TIMER BAR", "Move Timer Inside Bar")
for i = 1, SEGS do
    local n = i
    TimerPart("emt.barSeg" .. n, "Timer Bar Height", function(frame)
        local hosts = rawget(frame, "_timerSegHosts")
        return type(hosts) == "table" and hosts[n] or nil
    end, "TIMER BAR", "Timer Bar Height")
end
-- Ticks (the TICKS style; drawn on the tick layer).
TimerPart("emt.tick3", "Ticks / Gaps", Field("_seg3"), "THRESHOLDS", "Ticks / Gaps")
TimerPart("emt.tick2", "Ticks / Gaps", Field("_seg2"), "THRESHOLDS", "Ticks / Gaps")

-- The threshold texts: each its own Show row.
local function ThresholdPart(id, which, field)
    local row = "Show " .. which .. " Threshold Timer Text"
    TimerPart(id, row, Field(field), "THRESHOLDS", row)
end
ThresholdPart("emt.plusThree", "+3", "_threshFS")
ThresholdPart("emt.plusTwo", "+2", "_threshFS2")
ThresholdPart("emt.plusOne", "+1", "_threshRemFS")

-- Forces: the bar, the label (Enemy Text Format),
-- the percent in or beside the bar, the current pull segments.
TimerPart("emt.forcesBar", "Forces Bar Height", Field("_enemyBarHost"), "FORCES", "Forces Bar Height")
TimerPart("emt.forces", "Enemy Text Format", Field("_enemyFS"), "FORCES", "Enemy Text Format")
TimerPart("emt.forcesPct", "Percent Position", Field("_enemyBarText"), "FORCES", "Percent Position")
for i = 1, PULLS do
    local n = i
    TimerPart("emt.pull" .. n, "Show Current Pull in Bar", function(frame)
        local segs = rawget(frame, "_pullSegs")
        local seg = type(segs) == "table" and segs[n] or nil
        return seg and seg:GetStatusBarTexture()
    end, "FORCES", "Show Current Pull in Bar")
end

-- The boss lines (the module's objective row pool, ns.MT_ObjRows) and their
-- times.
local function BossRow(n)
    local rows = ns.MT_ObjRows
    return type(rows) == "table" and rows[n] or nil
end
for i = 1, BOSSES do
    local n = i
    TimerPart("emt.boss" .. n, "Objectives Size", function()
        local r = BossRow(n)
        return r and r.name
    end, "BOSS OBJECTIVES", "Objectives Size")
    TimerPart("emt.bossTime" .. n, "Show Objective Times", function()
        local r = BossRow(n)
        return r and r.time
    end, "BOSS OBJECTIVES", "Show Objective Times")
end

-------------------------------------------------------------------------------
--  Cast Bars (Targeted Spell Bars): each shown bar is an element of its own
--  (the group's container is one bar tall; the others hang outside it), its
--  parts read from the holder. Every bar shares one setting.
-------------------------------------------------------------------------------
-- The shown holders of the pool (ns.TSB_Bars, the read-only export).
local TSB_LIST = {}
local function TSBFrames()
    local pool = ns.TSB_Bars
    local c = 0
    if type(pool) == "table" then
        for i = 1, #pool do
            local b = pool[i]
            if c < TSB_BARS and type(b) == "table" and b:IsShown() then
                c = c + 1
                TSB_LIST[c] = b
            end
        end
    end
    for i = #TSB_LIST, c + 1, -1 do TSB_LIST[i] = nil end
    return TSB_LIST
end
-- The first bar sits exactly on the group's container (an Unlock Mode
-- element, which wins a hover of the same size): the container's parts are
-- its first bar's, the holder found by its corner (pcall, secret-gated).
local function Corner(f) return f:GetLeft(), f:GetTop() end
local function SlotOne(container)
    local ok, cl, ct = pcall(Corner, container)
    if not ok or cl == nil or ct == nil or IsSecret(cl) or IsSecret(ct) then return nil end
    local list = TSBFrames()
    for i = 1, #list do
        local ok2, l, t = pcall(Corner, list[i])
        if ok2 and l ~= nil and t ~= nil and not IsSecret(l) and not IsSecret(t)
           and l - cl < 1 and cl - l < 1 and t - ct < 1 and ct - t < 1 then
            return list[i]
        end
    end
    return nil
end
local TSB_KEYS = { "tsb.bar", "EMT_TargetedSpellBars" }
local function TSBPart(id, label, field, section, row)
    Add({ id = id, label = label, element = TSB_KEYS,
          find = function(frame, ctx)
              local holder = frame
              if ctx.key == "EMT_TargetedSpellBars" then holder = SlotOne(frame) end
              if not holder then return nil end
              -- The Important Cast Glow only while a cast glows.
              if field == "_glow" and not rawget(holder, "_glowActive") then return nil end
              return rawget(holder, field)
          end,
          -- On the container the region is its first bar's (a frame of its own).
          detached = true,
          nav = Nav(PAGE_TSB, section, row) })
end
TSBPart("tsb.icon", "Show Icon", "icon", "CAST BARS", "Show Icon")
TSBPart("tsb.name", "Show Spell Name", "name", "CAST BARS", "Show Spell Name")
TSBPart("tsb.target", "Show Spell Target", "target", "CAST BARS", "Show Spell Target")
TSBPart("tsb.timer", "Show Cast Timer", "timer", "CAST BARS", "Show Cast Timer")
-- The divider's one setting is its toggle, in Show Icon's cog.
TSBPart("tsb.divider", "Show Icon Divider", "iconDivider", "CAST BARS", "Show Icon")
TSBPart("tsb.marker", "Show Raid Target Marker", "marker", "INTERRUPT AND VISIBILITY", "Show Raid Target Marker")
TSBPart("tsb.glow", "Important Cast Glow", "_glow", "INTERRUPT AND VISIBILITY", "Important Cast Glow")

-------------------------------------------------------------------------------
--  Target / Focus Cast Bars (ns.TFB_Bars: target, focus)
-------------------------------------------------------------------------------
local TFB_KEYS = { "EMT_TargetCastBar", "EMT_FocusCastBar" }
local function TFBWhich(ctx) return ctx.key == "EMT_FocusCastBar" and "focus" or "target" end
local function TFBBar(ctx)
    local bars = ns.TFB_Bars
    return type(bars) == "table" and bars[TFBWhich(ctx)] or nil
end
local function TFBSection(ctx) return TFBWhich(ctx) == "focus" and "FOCUS CAST BAR" or "TARGET CAST BAR" end
-- A row of the bar's own section.
local function TFBOwnNav(row)
    return function(ctx) return FOLDER, PAGE_TFB, TFBSection(ctx), row end
end
local NAV_TFB_COLOR = Nav(PAGE_TFB, "CAST COLORS AND EFFECTS", "Cast Color")
local NAV_TFB_KICK = Nav(PAGE_TFB, "CAST COLORS AND EFFECTS", "Kick Ready Mid-Cast Hint")
local NAV_TFB_FLASH = Nav(PAGE_TFB, "CAST COLORS AND EFFECTS", "Show Interrupted Flash Effect")
local function TFBPart(id, label, field, nav)
    Add({ id = id, label = label, element = TFB_KEYS,
          find = function(_, ctx)
              local bar = TFBBar(ctx)
              return bar and bar[field]
          end,
          nav = nav })
end
TFBPart("tfb.icon", "Show Icon", "icon", TFBOwnNav("Show Icon"))
TFBPart("tfb.name", "Show Spell Name", "name", TFBOwnNav("Show Spell Name"))
TFBPart("tfb.target", "Show Spell Target", "target", TFBOwnNav("Show Spell Target"))
TFBPart("tfb.timer", "Show Cast Timer", "timer", TFBOwnNav("Show Cast Timer"))
-- Show Spark and Show Shield Icon sit in Cast Color's cog.
TFBPart("tfb.spark", "Show Spark", "spark", NAV_TFB_COLOR)
TFBPart("tfb.shield", "Show Shield Icon", "shield", NAV_TFB_COLOR)
TFBPart("tfb.tick", "Kick Ready Mid-Cast Hint", "kickTick", NAV_TFB_KICK)
TFBPart("tfb.midCast", "Kick Ready Mid-Cast Hint", "kickReadyFill", NAV_TFB_KICK)
TFBPart("tfb.flash", "Show Interrupted Flash Effect", "flash", NAV_TFB_FLASH)

-------------------------------------------------------------------------------
--  Kick Tracker bars: a row per member, each shown row an element of its own
--  (a fifth row runs past the group frame), its parts read from the holder.
-------------------------------------------------------------------------------
-- The shown holders of the row pool (ns.KTB_Rows, the read-only export).
local KT_LIST = {}
local function KTFrames()
    local pool = ns.KTB_Rows
    local c = 0
    if type(pool) == "table" then
        for i = 1, #pool do
            local r = pool[i]
            if c < KT_ROWS and type(r) == "table" and r:IsShown() then
                c = c + 1
                KT_LIST[c] = r
            end
        end
    end
    for i = #KT_LIST, c + 1, -1 do KT_LIST[i] = nil end
    return KT_LIST
end
local NAV_KT_ELEMENTS = Nav(PAGE_KT, "BARS", "Display Elements")
local NAV_KT_WIDTH = Nav(PAGE_KT, "BARS", "Bar Width")
-- Each of the four is one entry of Display Elements (the marker sits beside
-- the row, at the end away from the icon).
local KT_FIELDS = { { "icon", "Icon" }, { "name", "Name" }, { "timer", "Timer" }, { "marker", "Marker" } }
for i = 1, #KT_FIELDS do
    local field, label = KT_FIELDS[i][1], KT_FIELDS[i][2]
    Add({ id = "ktb." .. field, label = label, element = "ktb.row",
          find = function(frame) return rawget(frame, field) end,
          nav = NAV_KT_ELEMENTS })
end

-------------------------------------------------------------------------------
--  Run Summary: a window of its own (no Unlock Mode element)
-------------------------------------------------------------------------------
local RS_LIST = {}
local function RunSummaryFrames()
    RS_LIST[1] = rawget(_G, "EUIMythicRunSummaryFrame")
    return RS_LIST
end
local NAV_RS_ON = Nav(PAGE_RS, "RUN SUMMARY", "Enable Run Summary")
local function RSHeader(frame) return rawget(frame, "_header") end
-- The title and the sub line: the header's two font strings.
for i = 1, 2 do
    local n = i
    Add({ id = "rs.title" .. n, label = "Run Summary", element = "emt.runSummary",
          find = function(frame)
              local h = RSHeader(frame)
              return h and NthOfType("FontString", n, h:GetRegions())
          end,
          nav = NAV_RS_ON })
end
-- The run picker: the header's button that is not the close button.
Add({ id = "rs.picker", label = "History Size", element = "emt.runSummary",
      find = function(frame)
          local h = RSHeader(frame)
          if not h then return nil end
          for i = 1, select("#", h:GetChildren()) do
              local k = select(i, h:GetChildren())
              if type(k) == "table" and rawget(k, "icon") == nil and k:GetObjectType() == "Button" then return k end
          end
          return nil
      end,
      nav = Nav(PAGE_RS, "RUN SUMMARY", "History Size") })
-- The columns (the column header row first, then the members): each cell
-- opens its column's toggle; the Player column opens Text Size.
local RS_COLS = {
    { "spec",        "Show Spec Icons", "COLUMNS",     "showSpecIcons" },
    { "name",        "Text Size",       "RUN SUMMARY", nil },
    { "score",       "M+ Score",        "COLUMNS",     "colScore" },
    { "loot",        "Loot",            "COLUMNS",     "colLoot" },
    { "dps",         "DPS",             "COLUMNS",     "colDps" },
    { "damageTaken", "Damage Taken",    "COLUMNS",     "colDamageTaken" },
    { "interrupts",  "Interrupts",      "COLUMNS",     "colInterrupts" },
    { "deaths",      "Deaths",          "COLUMNS",     "colDeaths" },
}
-- Row n of the table: the window's n-th child that carries column cells.
local function RSRow(frame, n) return NthWith("icons", n, frame:GetChildren()) end
local function RSCell(frame, n, key, sub)
    local row = RSRow(frame, n)
    if not row then return nil end
    if sub then
        local t = rawget(row, "sub")
        return type(t) == "table" and t[key] or nil
    end
    local icons = rawget(row, "icons")
    local cell = type(icons) == "table" and icons[key] or nil
    if cell then return cell end
    local texts = rawget(row, "text")
    return type(texts) == "table" and texts[key] or nil
end
for c = 1, #RS_COLS do
    local col = RS_COLS[c]
    local key, label = col[1], col[2]
    local nav = Nav(PAGE_RS, col[3], label)
    for i = 1, RS_ROWS do
        local n = i
        Add({ id = "rs." .. key .. n, label = label, element = "emt.runSummary",
              find = function(frame) return RSCell(frame, n, key) end,
              nav = nav })
    end
end
-- The item level after a name, and the score's gain: their columns' second texts.
for i = 1, RS_ROWS do
    local n = i
    Add({ id = "rs.ilvl" .. n, label = "Item Level", element = "emt.runSummary",
          find = function(frame) return RSCell(frame, n, "name", true) end,
          nav = Nav(PAGE_RS, "COLUMNS", "Item Level") })
    Add({ id = "rs.scoreGain" .. n, label = "M+ Score", element = "emt.runSummary",
          find = function(frame) return RSCell(frame, n, "score", true) end,
          nav = Nav(PAGE_RS, "COLUMNS", "M+ Score") })
end

CTE.Register(FOLDER, {
    elements = {
        -- A cast bar: Width (its Width / Height row); it moves with its group.
        { id = "tsb.bar", label = "Cast Bars", frames = TSBFrames, nav = Nav(PAGE_TSB, "CAST BARS", "Width") },
        -- A Kick Tracker row: Bar Width (its Bar Width / Height rows).
        { id = "ktb.row", label = "Kick Tracker Bars", frames = KTFrames, nav = NAV_KT_WIDTH },
        { id = "emt.runSummary", label = "Run Summary", frames = RunSummaryFrames,
          nav = Nav(PAGE_RS, "RUN SUMMARY", "Panel Scale") },
    },
    parts = PARTS,
    links = {
        { key = "EMT_MythicTimer", nav = Nav(PAGE_TIMER, "DISPLAY", "Background Opacity") },
        -- The group's container is its first bar's spot: Width, as each bar.
        -- The groups' containers are boxes a bar or a row tall that stay shown with
        -- nothing in them: holders (their bars and rows are the elements).
        { key = "EMT_TargetedSpellBars", holder = true, nav = Nav(PAGE_TSB, "CAST BARS", "Width") },
        { key = "EMT_TargetCastBar", nav = Nav(PAGE_TFB, "TARGET CAST BAR", "Width") },
        { key = "EMT_FocusCastBar", nav = Nav(PAGE_TFB, "FOCUS CAST BAR", "Width") },
        { key = "EMT_KickBars", holder = true, nav = Nav(PAGE_KT, "BARS", "Show Bars") },
    },
})
