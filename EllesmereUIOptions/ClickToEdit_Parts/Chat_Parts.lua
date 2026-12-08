if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/Chat_Parts.lua
--  Click to Edit Anything: the elements and parts of Chat (the engine:
--  EllesmereUIOptions/EUI_ClickToEdit.lua; the contract:
--  .tools/click-to-edit/PARTS_API.md). Only the def table is built at load;
--  every function in it runs while the mode is on, and reads only.
--
--  Elements: the main chat (ECHAT_MainChat, ChatFrame1's text area, linked
--  here), every shown window's panel (the text area and the input row, and
--  the band behind the tabs), each tab, and the sidebar (a holder while it
--  draws no background of its own). The panel and the main chat read the
--  same and open the same row, so the engine keeps one of them under the
--  cursor.
--
--  The lines of a window: our message frame's own lines (the module draws
--  every window's text on a ScrollingMessageFrame of its own, ns._chatWins;
--  Blizzard's text is at alpha 0). Each line part answers a piece of the line
--  under the cursor (span): the timestamp at its start (Blizzard's or the
--  module's own stamp, the Timestamps format), every channel name (a
--  |Hchannel: link, shortened or not), and every player name (a |Hplayer: or
--  |HBNplayer: link, and a group member's name the module colored inside a
--  Say / Yell / Party / Raid line). The rest of a line is the window's own:
--  no part boxes a whole line. The character under the cursor is
--  FontString:FindCharacterIndexAtCoordinate (a read; nothing for a secret
--  text), the piece's rect CalculateScreenAreaFromCharacterSpan (a new
--  table: asked only when the piece under the cursor changes, kept in AREA).
--  A secret line has no pieces.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIChat"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local ns = EUI._ModuleNS[FOLDER]
local IsSecret = EUI.IsSecret
local TextExtent = CTE.TextExtent
local type, pairs, rawget, select, pcall = type, pairs, rawget, select, pcall

-------------------------------------------------------------------------------
--  Settings and looks (the module's own queries)
-------------------------------------------------------------------------------
local function Cfg()
    local E = ns.ECHAT
    return E and E.DB and E.DB()
end
-- Both stock looks (Blizzard Style, Classic WoW UI, WoW Forever).
local function Stock() return ns.ChatStock ~= nil and ns.ChatStock() == true end
-- Blizzard's own art revealed: the stock looks but WoW Forever.
local function Plain() return ns.ChatStockArt ~= nil and ns.ChatStockArt() == true end
local function Textured(tex) return type(tex) == "string" and tex ~= "" and tex ~= "solid" end

-- The chat module's frame data of ChatFrame1 (the sidebar and its icons
-- live there, never on Blizzard's frame).
local function MainData()
    local cf1 = _G.ChatFrame1
    local CFD = EUI._chatCFD
    if not (cf1 and CFD) then return nil end
    return CFD(cf1)
end

-------------------------------------------------------------------------------
--  Elements
-------------------------------------------------------------------------------
-- Every shown window's panel (its message frame's parent), and the band
-- behind the tabs while it shows. Reused table; pairs makes nothing.
local PANELS = {}
local function Panels()
    local n = 0
    local wins = ns._chatWins
    if type(wins) == "table" then
        for _, win in pairs(wins) do
            local smf = type(win) == "table" and win.smf
            local bg = smf and smf:GetParent()
            if bg and n < 30 then
                n = n + 1
                PANELS[n] = bg
            end
        end
    end
    local band = ns._chatBgExt
    if band then
        n = n + 1
        PANELS[n] = band
    end
    for i = #PANELS, n + 1, -1 do PANELS[i] = nil end
    return PANELS
end

-- The window whose panel (or, for the main chat, whose chat frame) a frame
-- is, and its message frame.
local function WindowOf(frame, ctx)
    local wins = ns._chatWins
    if type(wins) ~= "table" then return nil end
    if ctx.key == "ECHAT_MainChat" then
        local w = wins[frame]
        return frame, type(w) == "table" and w.smf or nil
    end
    for cf, win in pairs(wins) do
        local smf = type(win) == "table" and win.smf
        if smf and smf:GetParent() == frame then return cf, smf end
    end
    return nil
end
local function IsMainWindow(frame, ctx)
    local cf = WindowOf(frame, ctx)
    return cf ~= nil and cf == _G.ChatFrame1
end

-- A window opens its background (the EllesmereUI look and WoW Forever) or,
-- where Blizzard's own background shows and its rows are hidden, its Font.
local function BackgroundNav()
    return FOLDER, "Chat", "DISPLAY", Plain() and "Font" or "Background Opacity"
end

local SIDEBAR = {}
local function Sidebar()
    local d = MainData()
    SIDEBAR[1] = d and d.sidebar or nil
    return SIDEBAR
end
-- The sidebar only holds its buttons while it draws no background: Hide
-- Sidebar Background, Classic WoW UI and WoW Forever (nothing behind the
-- column there), or a clear chat background on the EllesmereUI look.
local function SidebarHolder()
    local c = Cfg()
    if not c then return true end
    if c.hideSidebarBg == true then return true end
    if ns.ChatStyle and ns.ChatStyle() == "classic" then return true end
    if ns.ChatForever and ns.ChatForever() then return true end
    if not Stock() then
        local a = c.bgAlpha
        if type(a) == "number" and a <= 0 then return true end
    end
    return false
end

-- The tabs: the module's own ghost tabs (docked, and an undocked window's).
local TABS = {}
local function Tabs()
    local n = 0
    local docked, float = ns._chatTabGhosts, ns._chatFloatGhosts
    if type(docked) == "table" then
        for i = 1, #docked do
            local g = docked[i]
            if type(g) == "table" and g:IsShown() and n < 40 then
                n = n + 1
                TABS[n] = g
            end
        end
    end
    if type(float) == "table" then
        for _, g in pairs(float) do
            if type(g) == "table" and g:IsShown() and n < 40 then
                n = n + 1
                TABS[n] = g
            end
        end
    end
    for i = #TABS, n + 1, -1 do TABS[i] = nil end
    return TABS
end
-- The tabs open their height on the EllesmereUI look; the stock looks paint
-- them at Blizzard's geometry, with the Tabs page's typography.
local function TabsNav()
    if Stock() then return FOLDER, "Tabs", "TYPOGRAPHY", "Tab Font" end
    return FOLDER, "Tabs", "LAYOUT", "Tab Height"
end

-------------------------------------------------------------------------------
--  Chat lines: the line under the cursor and its pieces
-------------------------------------------------------------------------------
-- The line under the cursor of one hover test, shared by the three line
-- parts (the engine asks each once per test).
local HIT = { smf = false, x = false, y = false }
local function LineAt(smf, x, y)
    if HIT.smf == smf and HIT.x == x and HIT.y == y then return HIT.line, HIT.idx end
    HIT.smf, HIT.x, HIT.y, HIT.line, HIT.idx = smf, x, y, nil, nil
    local lines = rawget(smf, "visibleLines")
    if type(lines) ~= "table" then return nil end
    local count = #lines
    if count > 80 then count = 80 end
    for i = 1, count do
        local fs = lines[i]
        if type(fs) == "table" and fs:IsShown() then
            local l, b, w, h = fs:GetRect()
            if l ~= nil and not (IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h))
                and x >= l and x <= l + w and y >= b and y <= b + h then
                HIT.line = fs
                -- Nothing for a secret text: tainted code may not read it.
                local idx, inside = fs:FindCharacterIndexAtCoordinate(x, y)
                if idx ~= nil and not IsSecret(idx) and not IsSecret(inside) and inside == true
                    and type(idx) == "number" then
                    HIT.idx = idx
                end
                return fs, HIT.idx
            end
        end
    end
    return nil
end

-- The timestamp format the lines carry (Use Blizzard Setting reads the
-- game's own), nil while lines carry none.
local function StampFormat(c)
    local f = c.timestampFormat
    if f == nil then f = "%I:%M " end
    if f == "__blizzard" then
        f = C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("showTimestamps")
    end
    if IsSecret(f) or type(f) ~= "string" or f == "" or f == "none" then return nil end
    return f
end

-- The event a line came from (our message frame stores it with the line).
local function LineEvent(fs)
    local mi = rawget(fs, "messageInfo")
    local ed = type(mi) == "table" and rawget(mi, "extraData")
    local ev = type(ed) == "table" and rawget(ed, 3)
    if ev == nil or IsSecret(ev) or type(ev) ~= "string" then return nil end
    return ev
end

-- A group member's name the module colored inside a line: the class color's
-- own code (RAID_CLASS_COLORS colorStr) at at.
local function ClassColorAt(text, at)
    local colors = _G.RAID_CLASS_COLORS
    if type(colors) ~= "table" then return false end
    for _, c in pairs(colors) do
        local cs = type(c) == "table" and c.colorStr
        if type(cs) == "string" and #cs == 8 and text:find(cs, at, true) == at then return true end
    end
    return false
end

-- The pieces of one line's raw text, parsed once per line, text and settings
-- into reused lists: kind ("ts", "ch", "nm"), the first and last byte of the
-- drawn label (a link's brackets included), and the links' own spans.
local PARSE = { n = 0, kind = {}, from = {}, to = {}, nl = 0, ls = {}, le = {} }
local function AddPiece(kind, from, to)
    if to < from then return end
    local n = PARSE.n + 1
    PARSE.n = n
    PARSE.kind[n], PARSE.from[n], PARSE.to[n] = kind, from, to
end
local function Parse(fs, text)
    local c = Cfg() or {}
    local fmt = StampFormat(c)
    local ccn = c.classColorNames == true
    if PARSE.line == fs and PARSE.text == text and PARSE.fmt == fmt and PARSE.ccn == ccn then return end
    PARSE.line, PARSE.text, PARSE.fmt, PARSE.ccn = fs, text, fmt, ccn
    PARSE.n, PARSE.nl = 0, 0
    -- The timestamp at the start: Blizzard's (TimeUtil.BetterDate) or the
    -- module's own (Timestamp All Messages), both from the Timestamps format.
    if fmt then
        local s, e = text:find("^%d%d?:%d%d")
        if s then
            local _, e2 = text:find("^:%d%d", e + 1)
            if e2 then e = e2 end
            if fmt:find("%p", 1, true) then
                local _, e3 = text:find("^ ?[^%s|%[%]]+", e + 1)
                if e3 then e = e3 end
            end
            AddPiece("ts", 1, e)
        end
    end
    -- Links: a channel name, a player name (its label between the |h marks).
    local pos = 1
    while true do
        local p = text:find("|H", pos, true)
        if not p then break end
        local h1 = text:find("|h", p + 2, true)
        local h2 = h1 and text:find("|h", h1 + 2, true)
        if not h2 then break end
        local nl = PARSE.nl + 1
        PARSE.nl = nl
        PARSE.ls[nl], PARSE.le[nl] = p, h2 + 1
        local at = p + 2
        if text:find("^channel:", at) then
            AddPiece("ch", h1 + 2, h2 - 1)
        elseif text:find("^player:", at) or text:find("^BNplayer:", at) or text:find("^playerCommunity:", at)
            or text:find("^BNplayerCommunity:", at) or text:find("^playerGM:", at) then
            AddPiece("nm", h1 + 2, h2 - 1)
        end
        pos = h2 + 2
    end
    -- Names in Messages: a group member's name the module wrapped in its
    -- class color inside a Say / Yell / Party / Raid line, outside every link.
    local events = ns._chatCCNEvents
    local ev = ccn and type(events) == "table" and LineEvent(fs)
    if ev and events[ev] then
        local q = 1
        while true do
            local cpos = text:find("|c", q, true)
            if not cpos then break end
            q = cpos + 2
            local inLink = false
            for i = 1, PARSE.nl do
                if cpos >= PARSE.ls[i] and cpos <= PARSE.le[i] then
                    inLink = true
                    break
                end
            end
            if not inLink and ClassColorAt(text, cpos + 2) then
                local r = text:find("|", cpos + 10, true)
                if r and r > cpos + 10 and text:find("^|r", r) then
                    AddPiece("nm", cpos + 10, r - 1)
                    q = r + 2
                end
            end
        end
    end
end

local function PieceAt(kind, idx)
    for i = 1, PARSE.n do
        -- The character index may name the boundary after the last character.
        if PARSE.kind[i] == kind and idx >= PARSE.from[i] and idx <= PARSE.to[i] + 1 then
            return PARSE.from[i], PARSE.to[i]
        end
    end
    return nil
end
local function FirstPiece(kind)
    for i = 1, PARSE.n do
        if PARSE.kind[i] == kind then return PARSE.from[i], PARSE.to[i] end
    end
    return nil
end

-- The rect of a span of a line, in the line's units: the drawn area holding
-- the cursor (a piece that wraps has one per row), or the first without one.
-- The areas are measured from the line's bottom-left corner. One memo per
-- part: the table the game returns is kept until another piece is asked.
local function Areas(fs, from, to)
    return fs:CalculateScreenAreaFromCharacterSpan(from, to + 1)
end
local function AreaRect(memo, fs, text, from, to, x, y)
    if memo.line ~= fs or memo.text ~= text or memo.from ~= from or memo.to ~= to then
        memo.line, memo.text, memo.from, memo.to = fs, text, from, to
        local ok, areas = pcall(Areas, fs, from, to)
        memo.areas = (ok and type(areas) == "table" and not IsSecret(areas)) and areas or nil
    end
    local areas = memo.areas
    if not areas then return nil end
    local l0, b0 = fs:GetRect()
    if l0 == nil or IsSecret(l0) or IsSecret(b0) then return nil end
    local count = #areas
    if count > 20 then count = 20 end
    for i = 1, count do
        local a = areas[i]
        local al, ab, aw, ah = a.left, a.bottom, a.width, a.height
        if type(al) == "number" and type(ab) == "number" and type(aw) == "number" and type(ah) == "number"
            and not (IsSecret(al) or IsSecret(ab) or IsSecret(aw) or IsSecret(ah)) and aw > 0 and ah > 0 then
            local l, b = l0 + al, b0 + ab
            if x == nil or (x >= l and x <= l + aw and y >= b and y <= b + ah) then return l, b, aw, ah end
        end
    end
    return nil
end

-- The span of a line part: kind "ts" / "ch" / "nm", a piece of the line.
-- Without a cursor (Show, Audit) the newest line that has one.
local function LineSpan(kind)
    local memo = {}
    return function(smf, ctx, x, y)
        if x == nil then
            local lines = rawget(smf, "visibleLines")
            if type(lines) ~= "table" then return nil end
            for i = 1, #lines do
                if i > 80 then break end
                local fs = lines[i]
                if type(fs) == "table" and fs:IsShown() then
                    local text = fs:GetText()
                    if not IsSecret(text) and type(text) == "string" and text ~= "" then
                        Parse(fs, text)
                        local from, to = FirstPiece(kind)
                        if from then return AreaRect(memo, fs, text, from, to) end
                    end
                end
            end
            return nil
        end
        local fs, idx = LineAt(smf, x, y)
        if not fs then return nil end
        local text = fs:GetText()
        if IsSecret(text) or not idx or type(text) ~= "string" or text == "" then return nil end
        Parse(fs, text)
        local from, to = PieceAt(kind, idx)
        if not from then return nil end
        return AreaRect(memo, fs, text, from, to, x, y)
    end
end

-- A window's message frame, while it shows (the combat log keeps Blizzard's).
local function LineRegion(frame, ctx)
    local _, smf = WindowOf(frame, ctx)
    if smf and smf:IsShown() then return smf end
    return nil
end

local function LinePart(id, label, kind, section, row)
    return { id = id, label = label, element = { "ECHAT_MainChat", "chat.panel" }, detached = true,
        find = LineRegion, span = LineSpan(kind),
        nav = { module = FOLDER, page = "Chat", section = section, highlight = row } }
end

-------------------------------------------------------------------------------
--  Borders: a textured border's drawn art (the backdrop frame the border
--  engine hangs off the border's host, and its edge pieces)
-------------------------------------------------------------------------------
local EDGES = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }
local function EdgeSpan(bd, ctx, x, y)
    for i = 1, #EDGES do
        local t = rawget(bd, EDGES[i])
        if type(t) == "table" and t:IsShown() then
            local l, b, w, h = t:GetRect()
            if l ~= nil and not (IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h)) and w > 0 and h > 0
                and (x == nil or (x >= l and x <= l + w and y >= b and y <= b + h)) then
                return l, b, w, h
            end
        end
    end
    return nil
end
local function BackdropOf(...)
    for i = 1, select("#", ...) do
        local c = select(i, ...)
        if type(c) == "table" and rawget(c, "TopEdge") then return c end
    end
    return nil
end

-- The panel border's art: a textured style at a size (the EllesmereUI look).
local function PanelBorderArt()
    if Stock() then return nil end
    local c = Cfg()
    if not c or not Textured(c.panelBorderTexture) or (c.panelBorderThickness or "none") == "none" then return nil end
    local border = ns._chatPanelBorder
    if not border then return nil end
    return BackdropOf(border:GetChildren())
end
-- A tab's own border art: tabs outside the panel, Sync Border with Chat
-- Panel off, a textured style at a size.
local function TabBorderArt(frame)
    if Stock() then return nil end
    local c = Cfg()
    if not c or c.extendBgBehindTabs == true or c.syncTabBorder ~= false then return nil end
    if not Textured(c.tabBorderTexture) or (c.tabBorderThickness or "none") == "none" then return nil end
    local host = rawget(frame, "_borderHost")
    if not host then return nil end
    return BackdropOf(host:GetChildren())
end

-------------------------------------------------------------------------------
--  The input row and the sidebar buttons
-------------------------------------------------------------------------------
local function EditBoxOf(frame, ctx)
    local cf = WindowOf(frame, ctx)
    return cf and rawget(cf, "editBox") or nil
end

-- One part per sidebar button, all named as the row that lists them
-- (Sidebar Icons); each hides and shows by its own entry of that list.
local function IconPart(key, btn)
    return {
        id = "chat." .. btn, label = "Sidebar Icons", element = "chat.sidebar",
        find = function()
            local d = MainData()
            return d and d[btn]
        end,
        nav = { module = FOLDER, page = "Sidebar", section = "ICONS", highlight = "Sidebar Icons" },
    }
end

-- Scroll to Bottom: on the sidebar, or on the main chat's panel (Scroll
-- Button on Chat Panel); it hides and shows by its Sidebar Icons entry.
local SCROLL_NAV = { module = FOLDER, page = "Sidebar", section = "ICONS", highlight = "Scroll Button on Chat Panel" }
local function ScrollButton(onChat)
    local c = Cfg()
    if not c or (c.scrollButtonOnChat == true) ~= onChat then return nil end
    local d = MainData()
    return d and d.scrollBtn
end

-------------------------------------------------------------------------------
--  Registration
-------------------------------------------------------------------------------
CTE.Register(FOLDER, {
    elements = {
        { id = "chat.panel", label = "Chat", frames = Panels, nav = BackgroundNav },
        { id = "chat.tabs", label = "Tabs", frames = Tabs, nav = TabsNav },
        { id = "chat.sidebar", label = "Sidebar", frames = Sidebar, holder = SidebarHolder,
          nav = { module = FOLDER, page = "Sidebar", section = "SIDEBAR", highlight = "Sidebar Visibility" } },
    },
    links = {
        { key = "ECHAT_MainChat", nav = BackgroundNav },
    },
    parts = {
        -- The lines of a window.
        LinePart("chat.timestamp", "Timestamps", "ts", "EXTRAS", "Timestamps"),
        LinePart("chat.channel", "Shortened Channel Names", "ch", "EXTRAS", "Shortened Channel Names"),
        LinePart("chat.name", "Class Colored Names", "nm", "EXTRAS", "Class Colored Names"),
        -- The input row (Blizzard's edit box, read only): its height on the
        -- EllesmereUI look and WoW Forever's, Blizzard's own box elsewhere;
        -- its prompt text.
        { id = "chat.editBox", label = "Edit Box Height", element = "chat.panel", detached = true,
          find = function(frame, ctx) if Plain() then return nil end return EditBoxOf(frame, ctx) end,
          nav = { module = FOLDER, page = "Chat", section = "INPUT FIELD", highlight = "Edit Box Height" } },
        { id = "chat.editBoxPlain", label = "Edit Box Font", element = "chat.panel", detached = true,
          find = function(frame, ctx) if not Plain() then return nil end return EditBoxOf(frame, ctx) end,
          nav = { module = FOLDER, page = "Chat", section = "INPUT FIELD", highlight = "Edit Box Font" } },
        { id = "chat.editBoxText", label = "Edit Box Font Size", element = "chat.panel", detached = true,
          find = function(frame, ctx)
              local eb = EditBoxOf(frame, ctx)
              return eb and rawget(eb, "header") or nil
          end,
          span = TextExtent,
          nav = { module = FOLDER, page = "Chat", section = "INPUT FIELD", highlight = "Edit Box Font Size" } },
        -- The panel border's textured art (it frames the panel, the band and
        -- the sidebar).
        { id = "chat.border", label = "Border", element = { "ECHAT_MainChat", "chat.panel", "chat.sidebar", "chat.tabs" },
          detached = true, find = PanelBorderArt, span = EdgeSpan,
          nav = { module = FOLDER, page = "Chat", section = "DISPLAY", highlight = "Border Style" } },
        -- A tab's label and its own textured border.
        { id = "chat.tabText", label = "Tab Font Size", element = "chat.tabs",
          find = function(frame) return rawget(frame, "_fs") end, span = TextExtent,
          nav = { module = FOLDER, page = "Tabs", section = "TYPOGRAPHY", highlight = "Tab Font Size" } },
        { id = "chat.tabBorder", label = "Border", element = "chat.tabs",
          find = TabBorderArt, span = EdgeSpan,
          nav = { module = FOLDER, page = "Tabs", section = "BORDER", highlight = "Border Style" } },
        -- The sidebar buttons.
        IconPart("showFriends", "friendsBtn"),
        IconPart("showGuild", "guildBtn"),
        IconPart("showCommunities", "communitiesBtn"),
        IconPart("showDurability", "durabilityBtn"),
        IconPart("showCopy", "copyBtn"),
        IconPart("showPortals", "portalBtn"),
        IconPart("showVoice", "voiceBtn"),
        IconPart("showChatMenu", "chatMenuBtn"),
        IconPart("showSettings", "settingsBtn"),
        { id = "chat.scroll", label = "Scroll to Bottom", element = "chat.sidebar",
          find = function() return ScrollButton(false) end, nav = SCROLL_NAV },
        { id = "chat.scrollOnChat", label = "Scroll to Bottom", element = { "ECHAT_MainChat", "chat.panel" },
          detached = true, nav = SCROLL_NAV,
          find = function(frame, ctx)
              if not IsMainWindow(frame, ctx) then return nil end
              return ScrollButton(true)
          end },
    },
})
