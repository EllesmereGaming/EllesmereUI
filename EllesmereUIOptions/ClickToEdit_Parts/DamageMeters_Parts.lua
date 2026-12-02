if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/DamageMeters_Parts.lua
--  Click to Edit Anything: the elements and parts of Damage Meters
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  The pieces of the UI Builder's close-up (builder damagemeters/pieces.js),
--  each with the settings row it opens:
--    a meter window (EDM_Win<i>): the window -> Background Opacity, its header
--      -> Header Height, the header buttons as one part -> Icon Size, the
--      title and its fight clock as one part (Header Text: they share Text
--      Size and the Title Position cog) -> Text Size; every shown row, the
--      pinned own row too: its bar -> Bar Height, its class or spec icon ->
--      Icon Style, its rank -> Hide Rank Numbers, its name -> Left Text Size,
--      its value -> Right Text Size; the textured window, bar and icon
--      borders -> their Border Style rows. Every setting is shared by all the
--      windows, so the page has no window to pick.
--    the Combat Timer: its clock -> Font Size (Standalone Combat Timer's cog);
--    Icon History: each icon -> Icon Size; Bar History (a window of its own,
--      registered here): the window -> Background Opacity, its top bar -> Hide
--      Top Bar, each row -> Bar Height, its texts -> Text Size.
--  A row counts only while it is shown, wholly inside the window's viewport
--  (the scroll frame clips the rest) and clear of the pinned own row, so a row
--  scrolled under the header or under the pinned row is never offered.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIDamageMeters"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local IsSecret = EllesmereUI.IsSecret
local type, rawget, select, pcall, tonumber = type, rawget, select, pcall, tonumber

local PAGE, PAGE_SH = "Damage Meters", "Spell History"
local ROWS = 40          -- a window's row pool (BAR_POOL_SIZE)
local SH_ROWS = 10       -- Bar History rows (Max Bars, at most 10)
local SH_ICONS = 10      -- Icon History icons (Max Icons, at most 10)
-- The meter windows' Unlock keys (MAX_WINDOWS = 5).
local WIN_KEYS = { "EDM_Win1", "EDM_Win2", "EDM_Win3", "EDM_Win4", "EDM_Win5" }
local CLOSE_KEYS = { "EDM_Win2", "EDM_Win3", "EDM_Win4", "EDM_Win5" }

local function Nav(section, row, page)
    return { module = FOLDER, page = page or PAGE, section = section, highlight = row }
end
local NAV = {
    bg       = Nav("DISPLAY", "Background Opacity"),
    winBorder = Nav("DISPLAY", "Border Style"),
    hdrH     = Nav("HEADER", "Header Height"),
    icons    = Nav("HEADER", "Icon Size"),
    title    = Nav("HEADER", "Text Size"),
    barH     = Nav("BARS", "Bar Height"),
    iconStyle = Nav("BARS", "Icon Style"),
    barBorder = Nav("BARS", "Border Style"),
    iconBorder = Nav("BARS", "Icon Border Style"),
    rank     = Nav("BAR TEXT", "Hide Rank Numbers"),
    left     = Nav("BAR TEXT", "Left Text Size"),
    right    = Nav("BAR TEXT", "Right Text Size"),
    timer    = Nav("STANDALONE COMBAT TIMER", "Standalone Combat Timer"),
    shIcon   = Nav("ICON HISTORY", "Icon Size", PAGE_SH),
    shIconOn = Nav("ICON HISTORY", "Enable Icon History", PAGE_SH),
    shBg     = Nav("BAR HISTORY", "Background Opacity", PAGE_SH),
    shTop    = Nav("BAR HISTORY", "Hide Top Bar", PAGE_SH),
    shBarH   = Nav("BAR HISTORY", "Bar Height", PAGE_SH),
    shText   = Nav("BAR HISTORY", "Text Size", PAGE_SH),
}

-- Every setting here is shared by all the windows (d.profile.dm).
local function DM()
    local d = _G._EDM_DB
    return d and d.profile and d.profile.dm
end
local function Textured(v) return type(v) == "string" and v ~= "" and v ~= "solid" end

-- The window table behind a meter's Unlock key (ns._windows, by index).
local function Win(ctx)
    local wins = ns._windows
    local idx = tonumber(ctx.sub) or tonumber(type(ctx.key) == "string" and ctx.key:match("^EDM_Win(%d+)$"))
    return type(wins) == "table" and idx and wins[idx] or nil
end

-- A frame's bottom and top, nil while unread or secret.
local function Edges(f) return f:GetBottom(), f:GetTop() end
local function Span(f)
    if not f then return nil end
    local ok, b, t = pcall(Edges, f)
    if not ok or b == nil or t == nil or IsSecret(b) or IsSecret(t) then return nil end
    return b, t
end

-- Row i of a window (0: the pinned own row): shown, inside the viewport and
-- clear of the pinned row, else nil.
local function RowBar(ctx, i)
    local W = Win(ctx)
    if not W then return nil end
    local bar
    if i == 0 then
        bar = W.stickyPlayer
    else
        local pool = W.rowPool
        bar = type(pool) == "table" and pool[i] or nil
    end
    local row = bar and bar.row
    if not row or not row:IsShown() then return nil end
    if i == 0 then return bar end
    local b, t = Span(row)
    local vb, vt = Span(W.viewport)
    if not b or not vb or b < vb - 1 or t > vt + 1 then return nil end
    local st = W.stickyPlayer and W.stickyPlayer.row
    if st and st:IsShown() then
        local sb, stt = Span(st)
        if not sb or (b < stt and t > sb) then return nil end
    end
    return bar
end

-- The drawn fill of a row: the thin line's while a Thin Line texture is on.
local function FillTex(bar)
    local fill = bar and bar.fill
    if not fill then return nil end
    if rawget(fill, "_thinLineActive") then
        local tl = rawget(fill, "_thinLine")
        return tl and tl:GetStatusBarTexture()
    end
    return fill:GetStatusBarTexture()
end

local PARTS = {}
local function Add(p) PARTS[#PARTS + 1] = p end

-------------------------------------------------------------------------------
--  A meter window: header, buttons, title, borders
-------------------------------------------------------------------------------
Add({ id = "dm.header", label = "Header Height", element = WIN_KEYS,
      find = function(_, ctx)
          local W = Win(ctx)
          local c = DM()
          local a = c and c.hdrBgAlpha
          if a == nil then a = 1 end
          if a <= 0 then return nil end
          return W and W.header and rawget(W.header, "_hdrBg")
      end,
      nav = NAV.hdrH })

-- The header buttons: one piece (they share Icon Size; the UI Builder's
-- Header Icons), named by that row.
local function ButtonPart(id, label, field, element)
    Add({ id = id, label = label, element = element,
          find = function(_, ctx)
              local W = Win(ctx)
              local btn = W and W[field]
              return btn and rawget(btn, "_hdrIcon")
          end,
          nav = NAV.icons })
end
ButtonPart("dm.btnSettings", "Icon Size", "settingsBtn", WIN_KEYS)
ButtonPart("dm.btnSegment", "Icon Size", "segmentBtn", WIN_KEYS)
ButtonPart("dm.btnMode", "Icon Size", "modeBtn", WIN_KEYS)
ButtonPart("dm.btnReset", "Icon Size", "resetBtn", WIN_KEYS)
ButtonPart("dm.btnNew", "Icon Size", "winActionBtn", "EDM_Win1")
ButtonPart("dm.btnClose", "Icon Size", "winActionBtn", CLOSE_KEYS)

-- The title and its fight clock (hung right after it): one part, one box
-- round both (Text Size and Title Position place both). Its region is the
-- header; the span is the two drawn texts together.
local TextExtent = CTE.TextExtent
local function DrawnText(fs)
    if not fs then return nil end
    local vis, a = fs:IsVisible(), fs:GetAlpha()
    if IsSecret(vis) or not vis or IsSecret(a) or a <= 0 then return nil end
    local t = fs:GetText()
    if not IsSecret(t) and (type(t) ~= "string" or t == "") then return nil end
    if TextExtent then return TextExtent(fs) end
    return fs:GetRect()
end
local function HeaderTextSpan(_, ctx)
    local W = Win(ctx)
    if not W then return nil end
    local l, b, w, h = DrawnText(W.titleText)
    local cl, cb, cw, ch = DrawnText(W.timerText)
    if not l then return cl, cb, cw, ch end
    if not cl then return l, b, w, h end
    local r, t = l + w, b + h
    if cl < l then l = cl end
    if cb < b then b = cb end
    if cl + cw > r then r = cl + cw end
    if cb + ch > t then t = cb + ch end
    return l, b, r - l, t - b
end
Add({ id = "dm.headerText", label = "Header Text", element = WIN_KEYS,
      find = function(_, ctx) local W = Win(ctx); return W and W.header end,
      span = HeaderTextSpan, nav = NAV.title })

-- A textured window border (a solid line is the window's own edge).
Add({ id = "dm.winBorder", label = "Window Border", element = WIN_KEYS,
      find = function(_, ctx)
          local c = DM()
          if not c or not Textured(c.windowBorderTexture) or (tonumber(c.windowBorderSize) or 0) <= 0 then return nil end
          if ns.DMBlizz and ns.DMBlizz() then return nil end
          local W = Win(ctx)
          return W and W.windowBorderTarget
      end,
      nav = NAV.winBorder })

-------------------------------------------------------------------------------
--  The rows (0 = the pinned own row, 1..40 = the row pool)
-------------------------------------------------------------------------------
for i = 0, ROWS do
    local n = i
    local sfx = (n == 0) and "Pinned" or n
    Add({ id = "dm.bar" .. sfx, label = "Bar Height", element = WIN_KEYS,
          find = function(_, ctx) return FillTex(RowBar(ctx, n)) end,
          nav = NAV.barH })
    Add({ id = "dm.icon" .. sfx, label = "Icon Style", element = WIN_KEYS,
          find = function(_, ctx)
              local bar = RowBar(ctx, n)
              return bar and bar.classIcon
          end,
          nav = NAV.iconStyle })
    Add({ id = "dm.rank" .. sfx, label = "Hide Rank Numbers", element = WIN_KEYS,
          find = function(_, ctx)
              local bar = RowBar(ctx, n)
              return bar and bar.pos
          end,
          nav = NAV.rank })
    Add({ id = "dm.name" .. sfx, label = "Left Text Size", element = WIN_KEYS,
          find = function(_, ctx)
              local bar = RowBar(ctx, n)
              return bar and bar.label
          end,
          nav = NAV.left })
    Add({ id = "dm.value" .. sfx, label = "Right Text Size", element = WIN_KEYS,
          find = function(_, ctx)
              local bar = RowBar(ctx, n)
              return bar and bar.amount
          end,
          nav = NAV.right })
    -- Textured row and icon borders (Border Follows Bar draws four plain
    -- strips: not a part).
    Add({ id = "dm.rowBorder" .. sfx, label = "Bar Border", element = WIN_KEYS,
          find = function(_, ctx)
              local c = DM()
              if not c or not Textured(c.borderTexture) then return nil end
              local bar = RowBar(ctx, n)
              return bar and rawget(bar, "_borderFrame")
          end,
          nav = NAV.barBorder })
    Add({ id = "dm.iconBorder" .. sfx, label = "Icon Border", element = WIN_KEYS,
          find = function(_, ctx)
              local c = DM()
              if not c or c.customIconBorder ~= true or not Textured(c.iconBorderTexture) then return nil end
              local bar = RowBar(ctx, n)
              return bar and rawget(bar, "_iconBorderFrame")
          end,
          nav = NAV.iconBorder })
end

-------------------------------------------------------------------------------
--  Combat Timer, Icon History, Bar History
-------------------------------------------------------------------------------
-- The first child (or region) of the vararg list whose object type is otype.
local function FirstOfType(otype, ...)
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and k:GetObjectType() == otype then return k end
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

-- The standalone timer's clock: its frame's one font string.
Add({ id = "dm.timerText", label = "Font Size", element = "EDM_CombatTimer",
      find = function(frame) return FirstOfType("FontString", frame:GetRegions()) end,
      nav = NAV.timer })

-- Icon History: the strip's icons, in pool order.
for i = 1, SH_ICONS do
    local n = i
    Add({ id = "dm.shIcon" .. n, label = "Icon Size", element = "EDM_IconHistory",
          find = function()
              local strip = rawget(_G, "EllesmereUIDMIconStrip")
              return strip and (select(n, strip:GetChildren()))
          end,
          nav = NAV.shIcon })
end

-- Bar History: a window of its own (no Unlock Mode element).
local SH_LIST = {}
local function BarHistoryFrames()
    SH_LIST[1] = rawget(_G, "EllesmereUIDMBarHistory")
    return SH_LIST
end
local function SHContent(frame) return frame and rawget(frame, "_content") end
-- Row n's frame (the content's children, in pool order).
local function SHRow(frame, n)
    local content = SHContent(frame)
    return content and (select(n, content:GetChildren()))
end
-- Row n's text: 1 the spell name, 2 the cast time and target.
local function SHText(frame, n, which)
    local row = SHRow(frame, n)
    local fill = row and FirstOfType("StatusBar", row:GetChildren())
    local tf = fill and (fill:GetChildren())
    return tf and NthOfType("FontString", which, tf:GetRegions())
end

Add({ id = "dm.shTop", label = "Hide Top Bar", element = "dm.barHistory",
      find = function(frame)
          local c = DM()
          local a = c and c.hdrBgAlpha
          if a == nil then a = 1 end
          if a <= 0 then return nil end
          return rawget(frame, "_hdrBg")
      end,
      nav = NAV.shTop })
for i = 1, SH_ROWS do
    local n = i
    Add({ id = "dm.shBar" .. n, label = "Bar Height", element = "dm.barHistory",
          find = function(frame) return SHRow(frame, n) end,
          nav = NAV.shBarH })
    Add({ id = "dm.shName" .. n, label = "Text Size", element = "dm.barHistory",
          find = function(frame) return SHText(frame, n, 1) end,
          nav = NAV.shText })
    Add({ id = "dm.shRight" .. n, label = "Text Size", element = "dm.barHistory",
          find = function(frame) return SHText(frame, n, 2) end,
          nav = NAV.shText })
end

CTE.Register(FOLDER, {
    elements = {
        { id = "dm.barHistory", label = "Bar History", frames = BarHistoryFrames, nav = NAV.shBg },
    },
    parts = PARTS,
    -- Every meter window: Background Opacity (the settings are every
    -- window's, so there is no window to pick); the timer and the strip.
    links = {
        { prefix = "EDM_Win", nav = NAV.bg },
        { key = "EDM_CombatTimer", nav = NAV.timer },
        { key = "EDM_IconHistory", nav = NAV.shIconOn },
    },
})
