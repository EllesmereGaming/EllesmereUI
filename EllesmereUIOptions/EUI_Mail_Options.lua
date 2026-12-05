if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Options.lua -- the Mail module's options page: the window's look,
--  the inbox columns, and how mail is opened.
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIMail"]
if not ns then return end  -- module disabled: no options page

local PAGE_MAIL = "Mail"

local CreateFrame = EllesmereUI._Pool.CreateFrame

local function P() return ns.P() end
local function Look() return P().look end
local function Apply() ns.Apply() end


local function TintStart()
    local c = Look().color or ns.UI.DEFAULT_TINT
    return c.r, c.g, c.b, c.a
end

local function SetTint(r, g, b, a)
    Look().color = { r = r, g = g, b = b, a = a }
    Apply()
end

-- Background Color as the bags build it: a Gradient swatch (on/off,
-- direction, start = the tint, end color) beside the tint's own swatch
local function BackgroundColor()
    return { type = "multiSwatch", text = "Background Color",
        swatches = {
            { tooltip = "Gradient", hasAlpha = true,
              getValue = function()
                  -- an end opacity never picked is the tint's, as the window draws it
                  local _, _, _, sa = TintStart()
                  local gc = Look().gradientColor
                  if gc then return gc.r, gc.g, gc.b, gc.a or sa end
                  return 0.20, 0.20, 0.80, sa
              end,
              setValue = function(r, g, b, a)
                  Look().gradientColor = { r = r, g = g, b = b, a = a }
                  Apply()
              end,
              gradientPicker = EllesmereUI.GradientPickerKeys(Look, "gradient", "gradientDir", Apply, {
                  start = TintStart,
                  setStart = SetTint,
                  startHasAlpha = true,
                  snapshot = function()
                      return EllesmereUI.KeySnapshot(Look(), Apply, "gradient", "gradientDir", "gradientColor", "color")
                  end,
              }) },
            { tooltip = "Background Color", hasAlpha = true, getValue = TintStart, setValue = SetTint },
        } }
end

-- The inbox columns as one checkbox dropdown on the left of a label row, as
-- the bags' Enabled Categories. The last column shown cannot be turned off.
local function ColumnDropdown(row)
    if EllesmereUI._prebuilding then return end
    local region = row._leftRegion
    -- the right-hand columns move (their order left to right); Type is pinned,
    -- as it always sits before the subject
    local labels, items = {}, {}
    for _, c in ipairs(ns.MailUI.COLUMNS) do labels[c.id] = c.label end
    local seen = { type = true }
    for _, id in ipairs(P().columnOrder or {}) do
        if labels[id] and not seen[id] then
            items[#items + 1] = { key = id, label = labels[id] }
            seen[id] = true
        end
    end
    -- a column the saved order does not list goes last, as the window places it
    for _, c in ipairs(ns.MailUI.COLUMNS) do
        if not seen[c.id] then items[#items + 1] = { key = c.id, label = c.label }; seen[c.id] = true end
    end
    items[#items + 1] = { key = "type", label = labels.type, fixed = true }
    local dd, refresh = EllesmereUI.BuildReorderCBDropdown(region, 210, region:GetFrameLevel() + 2, items,
        function(id) return P().columns[id] and true or false end,
        function(id, v)
            ns.MailUI.SetColumn(id, v)
            EllesmereUI:RefreshPage()
        end,
        { hint = "Drag to Reorder", grip = true,
          undoDeep = function() return P() end, undoAfter = Apply,
          setOrder = function(keys)
              local order = {}
              for i, k in ipairs(keys) do order[i] = k end
              P().columnOrder = order
              Apply()
          end,
          openOrder = function() return P().columnOrder end })
    EllesmereUI.PanelPP.Point(dd, "RIGHT", region, "RIGHT", -20, 0)
    region._control = dd
    region._lastInline = nil
    EllesmereUI.RegisterWidgetRefresh(refresh)
end

-- The Send page's name button rows: which show (ticked) and in what order
-- (dragged), on the left of a label row like the columns.
local NAME_ROWS = { alts = "Alts", recent = "Recent", friends = "Friends" }
local NAME_ROW_ORDER = { "alts", "recent", "friends" }
local NAME_ROW_DEFAULT = { alts = true, recent = true, friends = false }
local function RowShown(key)
    local v = P().nameRows[key]
    if v == nil then return NAME_ROW_DEFAULT[key] end
    return v
end
local function NameRowsDropdown(row)
    if EllesmereUI._prebuilding then return end
    local region = row._leftRegion
    local cfg = P().nameRows
    local items, seen = {}, {}
    for _, key in ipairs(cfg.order or {}) do
        if NAME_ROWS[key] and not seen[key] then
            items[#items + 1] = { key = key, label = NAME_ROWS[key] }
            seen[key] = true
        end
    end
    -- a row the saved order does not list yet goes last
    for _, key in ipairs(NAME_ROW_ORDER) do
        if not seen[key] then items[#items + 1] = { key = key, label = NAME_ROWS[key] } end
    end
    local dd, refresh = EllesmereUI.BuildReorderCBDropdown(region, 210, region:GetFrameLevel() + 2, items,
        function(key) return RowShown(key) and true or false end,
        function(key, v)
            P().nameRows[key] = v and true or false
            Apply()
        end,
        { hint = "Drag to Reorder", grip = true,
          undoDeep = function() return P().nameRows end, undoAfter = Apply,
          setOrder = function(keys)
              local order = {}
              for i, k in ipairs(keys) do order[i] = k end
              P().nameRows.order = order
              Apply()
          end,
          openOrder = function() return P().nameRows.order end })
    EllesmereUI.PanelPP.Point(dd, "RIGHT", region, "RIGHT", -20, 0)
    region._control = dd
    region._lastInline = nil
    EllesmereUI.RegisterWidgetRefresh(refresh)
end

local function BuildMailPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local row, h

    _, h = W:SectionHeader(parent, "WINDOW", y); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "slider", text = "Window Scale", min = 50, max = 150, step = 5,
          getValue = function() return math.floor((Look().scale or 1) * 100 + 0.5) end,
          setValue = function(v) Look().scale = v / 100 Apply() end },
        { type = "dropdown", text = "Frame Strata",
          tooltip = "Higher strata draw above other windows.",
          values = EllesmereUI.FRAME_STRATA_LABELS, order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
          getValue = function() return Look().strata or "HIGH" end,
          setValue = function(v) Look().strata = v Apply() end }); y = y - h
    _, h = W:DualRow(parent, y,
        BackgroundColor(),
        { type = "slider", text = "Background Opacity", min = 0, max = 100, step = 5,
          getValue = function() return Look().opacity or 100 end,
          setValue = function(v) Look().opacity = v Apply() end }); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Quick-Open Buttons",
          tooltip = "The Open All, Sales, Buys and other buttons under the mail list.",
          getValue = function() return P().showQuick and true or false end,
          setValue = function(v) P().showQuick = v and true or false Apply() end },
        EllesmereUI.BlankRowCfg()); y = y - h

    _, h = W:SectionHeader(parent, "INBOX", y); y = y - h
    row, h = W:DualRow(parent, y,
        { type = "label", text = "Columns" },
        { type = "dropdown", text = "Take Button",
          tooltip = "What the Take button on a mail row does. Take and Delete works like Blizzard's Shift-click: everything is taken and the mail is deleted. Take Only keeps the emptied mail.",
          values = { delete = "Take and Delete", take = "Take Only" }, order = { "delete", "take" },
          getValue = function() return P().takeAction == "take" and "take" or "delete" end,
          setValue = function(v) P().takeAction = v end }); y = y - h
    ColumnDropdown(row)
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Open Mail in a Popup",
          tooltip = "On: a clicked mail opens in a window beside the mailbox, like Blizzard's. Off: it opens over the mail list.",
          getValue = function() return P().popup ~= false end,
          setValue = function(v) P().popup = v and true or false Apply() end },
        { type = "slider", text = "Free Bag Slots to Keep", min = 0, max = 20, step = 1,
          tooltip = "Opening stops taking items while fewer bag slots than this are free (gold is still taken).",
          getValue = function() return P().keepFree or 0 end,
          setValue = function(v) P().keepFree = v end }); y = y - h

    _, h = W:SectionHeader(parent, "SEND", y); y = y - h
    row, h = W:DualRow(parent, y,
        { type = "label", text = "Quick Name Buttons",
          tooltip = "The rows of name buttons on the Send page: tick the ones to show, drag them into order. With none, names come from the address book and typing, and the page is shorter." },
        { type = "dropdown", text = "Address Book Sort",
          tooltip = "The order of alts, friends and guild members in the address book and of their name buttons. Recent recipients stay in the order you last mailed them.",
          values = { recent = "Last Played", level = "Level", name = "Name" }, order = { "recent", "level", "name" },
          getValue = function() return P().bookSort or "recent" end,
          setValue = function(v) P().bookSort = v Apply() end }); y = y - h
    NameRowsDropdown(row)

    return math.abs(y)
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    EllesmereUI:RegisterModule("EllesmereUIMail", {
        title       = "Mail",
        description = "A mailbox window in the EllesmereUI style: open mail by type, read mail in a popup, send with an address book.",
        pages       = { PAGE_MAIL },
        searchTerms = { "mail", "mailbox", "inbox", "send mail", "open all", "auction mail", "cod", "address book", "alts" },
        buildPage   = function(pageName, parent, yOffset)
            if pageName == PAGE_MAIL then return BuildMailPage(pageName, parent, yOffset) end
        end,
        onReset = function()
            if _G._EML_DB and _G._EML_DB.ResetProfile then _G._EML_DB:ResetProfile() end
            ns.MailUI.ResetWindow()
            Apply()
            EllesmereUI:InvalidatePageCache()
        end,
    })
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
