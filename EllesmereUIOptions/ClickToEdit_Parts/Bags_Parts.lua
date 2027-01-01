if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/Bags_Parts.lua
--  Click to Edit Anything: the parts of Bags (the engine:
--  EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is built at
--  load; every function in it runs while the mode is on.
--
--  The bag windows have no Unlock Mode element: the bag window, the reagent
--  bag window, the bank, the Show Bags popup and (WoW Forever) the keyring
--  popup are elements of their own while they show, each opening the row
--  that edits it (the UI Builder's bag window opens the Bags page's Layout).
--  Their pieces open their own rows: the slot count, the brush and the alt
--  button by the title, the top bar's icons, the sidebar, the footer's money,
--  currencies and free slots, the bank tabs' rows, the category titles, each item slot's texts
--  and badges and the slot itself, a list row's icon and text. What the
--  customization panel holds (the top bar icons, the views and categories,
--  the coins, the currencies, the free slots) opens that panel at its section
--  and row (open: the module's own ns.ShowCustomizationSection), else, when
--  the bags cannot open, the page's Bags Customization row (the nav).
--
--  The item slots and the titles are pooled per window (more of them than
--  the engine reads per element), so their parts are pieces (span) of the
--  window's item area: the slot under the cursor is found once per hover
--  test, first where it was last. Read only: no frame is written here.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIBags"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local type, rawget, pairs = type, rawget, pairs
local IsSecret = EllesmereUI.IsSecret
local TextExtent = CTE.TextExtent

-------------------------------------------------------------------------------
--  Settings (read inside the functions only)
-------------------------------------------------------------------------------
local function NS() return EllesmereUI._ModuleNS[FOLDER] end
local function Profile()
    local db = EllesmereUI._bagsDB
    return db and db.profile
end
-- The page builds DISPLAY (LIST) while the Bag Style is List, else DISPLAY
-- (GRID / COMPACT); their rows also apply to the bank.
local function BagsList()
    local p = Profile()
    return p ~= nil and p.bagDisplayMode == "list"
end

-------------------------------------------------------------------------------
--  Links
-------------------------------------------------------------------------------
local function Nav(section, row, page)
    return { module = FOLDER, page = page or "Bags", section = section, highlight = row }
end
local BAGS_NAV = Nav("LAYOUT", "Bag Style")
-- What the customization panel holds: its row on the page
local ICONS_NAV = Nav("EXTRAS", "Bags Customization")
local SLOT_NAV = Nav("LAYOUT", "Slot Size")
local SLOT_BG_NAV = Nav("LAYOUT", "Slot Background")
local OFFLINE_NAV = Nav("LAYOUT", "Offline (Alt) Bags & Bank")
local TITLE_NAV = Nav("CATEGORIES", "Category Title Size")
local COLLAPSED_NAV = Nav("CATEGORIES", "Hide Sidebar Icons When Collapsed")
local JUNK_NAV = Nav("EXTRAS", "Junk Item Visuals")
local BADGE_NAV = Nav("EXTRAS", "Reagent Bag Icon")
local BANK_TABS_NAV = Nav("LAYOUT", "Hide Bank Tabs in Sidebar", "Bank")
-- the bind text's row, by its name on this client
local BIND_TEXT = EllesmereUI.IS_FOREVER and "Show BoE Text" or "Show BoE / Warbound Text"
local WARBAND_NAV = Nav("WARBAND GOLD", "Auto Deposit/Withdraw", "Bank")

-- A row of a display section: offered only while the page builds it.
local function GridNav(row)
    local t = Nav("DISPLAY (GRID / COMPACT)", row)
    return function()
        if BagsList() then return nil end
        return t
    end
end
local function ListNav(row)
    local t = Nav("DISPLAY (LIST)", row)
    return function()
        if not BagsList() then return nil end
        return t
    end
end

-- A collapsed sidebar shows its icon strip; open, it lists the views and
-- categories the customization panel turns on (the bank's lists the same ones).
local function Collapsed(ctx)
    local p = Profile()
    return p ~= nil and p[ctx.key == "bags.bank" and "bankSidebarCollapsed" or "bagSidebarCollapsed"] or false
end
local function SidebarNav(ctx)
    if Collapsed(ctx) then return COLLAPSED_NAV end
    return ICONS_NAV
end

-- WARBAND GOLD is built only where the bank moves gold (retail).
local function WarbandNav()
    local ns = NS()
    if ns and ns.AutoGold then return WARBAND_NAV end
    return nil
end

-- A setting of the bag window's customization panel: the click opens the
-- panel at its section (a key of the panel's sections) and row (a label, a
-- currency's id, or a function answering one), true when it did.
local function Panel(section, row)
    return function()
        local ns = NS()
        if not (ns and ns.ShowCustomizationSection) then return false end
        local r = row
        if type(r) == "function" then r = r() end
        return ns.ShowCustomizationSection(section, r) == true
    end
end

-- The piece the footer's spans answered last (the one a click opens): the
-- currency's id and the bag type's label. Only these spans write them.
local shown = { currency = false, free = false }

-------------------------------------------------------------------------------
--  Frames
-------------------------------------------------------------------------------
-- One element per window: frames() hands back the window by its global
-- name (one reused table per element; empty while the window is not made).
local function Window(name)
    local list = {}
    return function()
        list[1] = _G[name]
        return list
    end
end

local function Bags() return _G.EUI_Bags end

-- A header icon of the bag window (EUI_Bags' own field), and its entry of
-- Top Bar Icons: { field, key, on while unset }.
local function HeaderIcon(field)
    return function()
        local b = Bags()
        return b and rawget(b, field)
    end
end

-- A field of a window's header or footer.
local function Header(field)
    return function(frame)
        local hdr = rawget(frame, "Header")
        return hdr and rawget(hdr, field)
    end
end
local function SlotLine(i)
    return function(frame)
        local hdr = rawget(frame, "Header")
        local lines = hdr and rawget(hdr, "slotLines")
        return lines and lines[i]
    end
end
local function FooterCount(frame)
    local footer = rawget(frame, "Footer")
    return footer and rawget(footer, "itemCount")
end

-- The brush and the alt buttons by the titles (built on first need)
local function Brush(frame)
    local ns = NS()
    return ns and ns.BuiltCustomizeButton and ns.BuiltCustomizeButton(frame)
end
local function AltButton(_, ctx)
    local ns = NS()
    if not (ns and ns.AltButtons) then return nil end
    local bags, bank = ns.AltButtons()
    if ctx.key == "bags.bank" then return bank end
    return bags
end

local function BankSidebar(frame)
    local sf = rawget(frame, "_sidebarSF")
    return sf and sf:GetParent()
end

-------------------------------------------------------------------------------
--  Pieces of the item area (spans)
-------------------------------------------------------------------------------
local function ScaleOf(o)
    if o.GetEffectiveScale then return o:GetEffectiveScale() end
    return o:GetParent():GetEffectiveScale()
end

-- Shown up its chain, its own alpha above 0 (the window's own alpha the
-- engine checked on the region the part hangs from).
local function Draws(r)
    if type(r) ~= "table" then return false end
    local v = r:IsVisible()
    if IsSecret(v) or not v then return false end
    local a = r:GetAlpha()
    return not IsSecret(a) and type(a) == "number" and a > 0
end

-- A piece's rect in the region's units (rs: the region's scale) while it
-- draws and holds the cursor (sx, sy: screen units); a text by its own
-- extent, nil while it shows none.
local function PieceAt(r, text, sx, sy, rs)
    if not Draws(r) then return nil end
    local l, b, w, h
    if text then l, b, w, h = TextExtent(r) else l, b, w, h = r:GetRect() end
    if l == nil or IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h) then return nil end
    local s = ScaleOf(r)
    l, b, w, h = l * s, b * s, w * s, h * s
    if sx < l or sx > l + w or sy < b or sy > b + h then return nil end
    return l / rs, b / rs, w / rs, h / rs
end

-- Whether a shown slot or row holds the screen point.
local function Holds(btn, sx, sy)
    if type(btn) ~= "table" or not btn:IsVisible() then return false end
    local l, b, w, h = btn:GetRect()
    if l == nil or IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h) then return false end
    local s = btn:GetEffectiveScale()
    l, b = l * s, b * s
    return sx >= l and sx <= l + w * s and sy >= b and sy <= b + h * s
end
local function Scan(pool, sx, sy)
    if type(pool) ~= "table" then return nil end
    for _, btn in pairs(pool) do
        if Holds(btn, sx, sy) then return btn end
    end
    return nil
end

-- A window's item area (the region every slot piece hangs from) and its two
-- pools: the grid's slots and the list's rows.
local function ItemArea(frame, ctx)
    if ctx.key == "bags.reagent" then return frame end
    return rawget(frame, "_scrollFrame")
end
local function Pools(ctx)
    if ctx.key == "bags.bank" then
        local bank = ctx.frame
        return rawget(bank, "_bankSlots"), rawget(bank, "_bankRows")
    end
    local ns = NS()
    if not ns then return nil, nil end
    if ctx.key == "bags.reagent" then
        local I = ns._bagsInternals
        return I and rawget(I, "reagentSlots"), nil
    end
    return ns.itemSlots, ns.ListRows
end

-- The slot under the cursor, found once per hover test (every piece of one
-- window asks with the same region and cursor) and first looked for where
-- it was last, so a cursor moving over one slot scans no pool.
local hit = { region = false, x = false, y = false, btn = false, sx = 0, sy = 0, rs = 1,
    last = false, lastRegion = false }
local function SlotUnder(region, ctx, x, y)
    if x == nil then return nil end
    if hit.region == region and hit.x == x and hit.y == y then
        return hit.btn, hit.sx, hit.sy, hit.rs
    end
    local rs = ScaleOf(region)
    local sx, sy = x * rs, y * rs
    local btn = hit.last
    if not (btn and hit.lastRegion == region and Holds(btn, sx, sy)) then
        local grid, rows = Pools(ctx)
        btn = Scan(grid, sx, sy) or Scan(rows, sx, sy) or false
    end
    hit.region, hit.x, hit.y, hit.btn, hit.sx, hit.sy, hit.rs = region, x, y, btn, sx, sy, rs
    if btn then hit.last, hit.lastRegion = btn, region end
    if not btn then return nil end
    return btn, sx, sy, rs
end

-- A piece of the slot under the cursor: pick(btn, sx, sy, rs) answers its
-- rect, or nil.
local function SlotSpan(pick)
    return function(region, ctx, x, y)
        local btn, sx, sy, rs = SlotUnder(region, ctx, x, y)
        if not btn then return nil end
        return pick(btn, sx, sy, rs)
    end
end

local function IsRow(btn) return rawget(btn, "_cells") ~= nil end

-- Show Gear Track Rank writes the rank into the Count text of a slot that
-- shows an item level.
local function RankShown(btn)
    local p = Profile()
    if not (p and p.bagShowTrackRank) then return false end
    local il = rawget(btn, "ItemLevelText")
    return Draws(il) and TextExtent(il) ~= nil
end

local function ItemLevelPiece(btn, sx, sy, rs)
    if IsRow(btn) then return nil end
    local l, b, w, h = PieceAt(rawget(btn, "ItemLevelText"), true, sx, sy, rs)
    if l then return l, b, w, h end
    if RankShown(btn) then return PieceAt(rawget(btn, "Count"), true, sx, sy, rs) end
    return nil
end

-- The stack count, and a keystone's level and dungeon (Item Count Text Size
-- sizes them too)
local function CountPiece(btn, sx, sy, rs)
    if IsRow(btn) then return nil end
    local l, b, w, h
    if not RankShown(btn) then
        l, b, w, h = PieceAt(rawget(btn, "Count"), true, sx, sy, rs)
        if l then return l, b, w, h end
    end
    l, b, w, h = PieceAt(rawget(btn, "KeystoneText"), true, sx, sy, rs)
    if l then return l, b, w, h end
    return PieceAt(rawget(btn, "KeystoneDungeonText"), true, sx, sy, rs)
end

local function TextPiece(field)
    return function(btn, sx, sy, rs)
        if IsRow(btn) then return nil end
        return PieceAt(rawget(btn, field), true, sx, sy, rs)
    end
end

-- The junk coin and the reagent bag badge (slots and rows alike)
local function BadgePiece(field)
    return function(btn, sx, sy, rs)
        return PieceAt(rawget(btn, field), false, sx, sy, rs)
    end
end

-- A grid slot: an item, or an empty slot's background
local function EmptySlot(btn)
    local bg = rawget(btn, "_emptyBg")
    return bg ~= nil and bg:IsShown()
end
local function SlotPiece(btn, sx, sy, rs)
    if IsRow(btn) or EmptySlot(btn) then return nil end
    return PieceAt(btn, false, sx, sy, rs)
end
local function EmptySlotPiece(btn, sx, sy, rs)
    if IsRow(btn) or not EmptySlot(btn) then return nil end
    return PieceAt(btn, false, sx, sy, rs)
end

-- A list row, its icon and its texts
local function RowPiece(btn, sx, sy, rs)
    if not IsRow(btn) then return nil end
    return PieceAt(btn, false, sx, sy, rs)
end
local function RowIconPiece(btn, sx, sy, rs)
    if not IsRow(btn) then return nil end
    return PieceAt(rawget(btn, "_lvIcon"), false, sx, sy, rs)
end
local function RowTextPiece(btn, sx, sy, rs)
    if not IsRow(btn) then return nil end
    for _, fs in pairs(btn._cells) do
        local l, b, w, h = PieceAt(fs, true, sx, sy, rs)
        if l then return l, b, w, h end
    end
    return nil
end

-- The category titles of a window's item area: the Grid display's
-- headers, the Compact display's labels and the List display's sections.
local function TitleIn(pool, sx, sy, rs)
    if type(pool) ~= "table" then return nil end
    for _, f in pairs(pool) do
        if type(f) == "table" and f:IsVisible() then
            local l, b, w, h = PieceAt(rawget(f, "_label"), true, sx, sy, rs)
            if l then return l, b, w, h end
            l, b, w, h = PieceAt(rawget(f, "_count"), true, sx, sy, rs)
            if l then return l, b, w, h end
        end
    end
    return nil
end
local function TitlePools(ctx)
    if ctx.key == "bags.bank" then
        local bank = ctx.frame
        return rawget(bank, "_catHeaders"), rawget(bank, "_compactLabels"), rawget(bank, "_listSections")
    end
    local ns = NS()
    if ns then return ns.catHeaders, ns.CompactBagLabels, ns.ListSections end
end
local function TitleSpan(region, ctx, x, y)
    if x == nil then return nil end
    local grid, compact, list = TitlePools(ctx)
    local rs = ScaleOf(region)
    local sx, sy = x * rs, y * rs
    local l, b, w, h = TitleIn(grid, sx, sy, rs)
    if l then return l, b, w, h end
    l, b, w, h = TitleIn(compact, sx, sy, rs)
    if l then return l, b, w, h end
    return TitleIn(list, sx, sy, rs)
end

-- The bank tabs' rows in the bank's sidebar (their index: -101 and down, the Buy
-- Tab rows from -200; EllesmereUIBags_BankWindow.lua)
local function BankTabsSpan(region, ctx, x, y)
    if x == nil then return nil end
    local rs = ScaleOf(region)
    local btn = Scan(rawget(ctx.frame, "_sidebarBtns"), x * rs, y * rs)
    local idx = btn and rawget(btn, "_catIdx")
    if not idx or idx >= -100 or idx <= -200 then return nil end
    return PieceAt(btn, false, x * rs, y * rs, rs)
end

-- The footer's texts: the tracked currencies, and the free slots by bag type
-- (both lines of the customization panel)
local function FooterTexts(pool, region, x, y)
    if x == nil or type(pool) ~= "table" then return nil end
    local rs = ScaleOf(region)
    local sx, sy = x * rs, y * rs
    for i, fs in pairs(pool) do
        local l, b, w, h = PieceAt(fs, true, sx, sy, rs)
        if l then return l, b, w, h, i, fs end
    end
    return nil
end
local function CurrencyPool()
    local b = Bags()
    return b and rawget(b, "_currencyPool")
end
-- a currency's text and its hover box share an index (its id on the box)
local function CurrencySpan(region, _, x, y)
    local pool = CurrencyPool()
    local l, b, w, h, i = FooterTexts(pool and pool.displays, region, x, y)
    if not l then return nil end
    local hb = pool.hitboxes and pool.hitboxes[i]
    shown.currency = (hb and rawget(hb, "_currencyID")) or false
    return l, b, w, h
end
-- a bag type's text keeps its hover box, which keeps the type's label
local function FreeSlotsSpan(region, _, x, y)
    local pool = CurrencyPool()
    local l, b, w, h, _, fs = FooterTexts(pool and pool.free, region, x, y)
    if not l then return nil end
    local hb = rawget(fs, "_hb")
    shown.free = (hb and rawget(hb, "_label")) or false
    return l, b, w, h
end
local function ShownCurrency() return shown.currency or nil end
local function ShownFree() return shown.free or nil end
-- the open sidebar lists the views and categories; collapsed, its icon strip
-- keeps its row on the page (the nav)
local CATS = Panel("cats")
local function SidebarOpen(ctx)
    if Collapsed(ctx) then return false end
    return CATS(ctx)
end
local function Footer(frame) return rawget(frame, "Footer") end

-------------------------------------------------------------------------------
--  The def table
-------------------------------------------------------------------------------
-- the slot count opens Free Slots at its Slot Count row
local FREE_COUNT = Panel("free", "Slot Count")
local SLOT_ELS = { "bags.main", "bags.bank", "bags.reagent" }
local ROW_ELS = { "bags.main", "bags.bank" }

CTE.Register(FOLDER, {
    elements = {
        { id = "bags.main", label = "Bags", frames = Window("EUI_MainBagFrame"), nav = BAGS_NAV },
        { id = "bags.reagent", label = "Reagent Bag", frames = Window("EUI_ReagentBagFrame"), nav = SLOT_NAV },
        { id = "bags.bagbar", label = "Show Bags", frames = Window("EUI_BagsWindowFrame"), nav = ICONS_NAV,
          open = Panel("topbar", "Bags Icon") },
        { id = "bags.keyring", label = "Keyring", frames = Window("EUI_BagsKeyringFrame"),
          nav = ICONS_NAV, open = Panel("topbar", "Keyring Icon") },
        { id = "bags.bank", label = "Bank", frames = Window("EUI_BankFrame"),
          nav = { module = FOLDER, page = "Bank", section = "DISPLAY", highlight = "Bank Display" } },
    },
    parts = {
        -- The top bar's icons
        { id = "bags.sortIcon", label = "Sort Icon", element = "bags.main",
          find = HeaderIcon("_sortBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Sort Icon") },
        { id = "bags.bagsIcon", label = "Bags Icon", element = "bags.main",
          find = HeaderIcon("_bagsBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Bags Icon") },
        { id = "bags.quickIcon", label = "Quick Actions Icon", element = "bags.main",
          find = HeaderIcon("_quickBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Quick Actions Icon") },
        { id = "bags.junkIcon", label = "Junk Icon", element = "bags.main",
          find = HeaderIcon("_junkBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Junk Icon") },
        { id = "bags.protectIcon", label = "Protect Icon", element = "bags.main",
          find = HeaderIcon("_protectBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Protected Items") },
        { id = "bags.sortLockIcon", label = "Lock Item Positions", element = "bags.main",
          find = HeaderIcon("_sortLockBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Lock Item Positions") },
        { id = "bags.keyringIcon", label = "Keyring Icon", element = "bags.main",
          find = HeaderIcon("_keyringBtn"), nav = ICONS_NAV,
          open = Panel("topbar", "Keyring Icon") },

        -- By the title: the brush, the alt button and the slot count (one
        -- line, or two with Separate Reagent Slots; in the footer with Show
        -- in Footer)
        { id = "bags.customize", label = "Customization", element = ROW_ELS,
          find = Brush, nav = ICONS_NAV, open = Panel() },
        { id = "bags.alt", label = "Offline (Alt) Bags & Bank", element = { "bags.main", "bags.bank" },
          find = AltButton, nav = OFFLINE_NAV },
        { id = "bags.count", label = "Free Slots", element = "bags.main",
          find = Header("itemCount"), span = TextExtent, nav = ICONS_NAV,
          open = FREE_COUNT },
        { id = "bags.count1", label = "Free Slots", element = "bags.main",
          find = SlotLine(1), span = TextExtent, nav = ICONS_NAV,
          open = FREE_COUNT },
        { id = "bags.count2", label = "Free Slots", element = "bags.main",
          find = SlotLine(2), span = TextExtent, nav = ICONS_NAV,
          open = FREE_COUNT },
        { id = "bags.footerCount", label = "Free Slots", element = "bags.main",
          find = FooterCount, span = TextExtent, nav = ICONS_NAV,
          open = FREE_COUNT },
        { id = "bags.bankCount", label = "Free Slots", element = "bags.bank",
          find = function(frame) return rawget(frame, "_headerItemCount") end, span = TextExtent, nav = ICONS_NAV,
          open = FREE_COUNT },

        -- The sidebars, and the bank tabs' rows
        { id = "bags.sidebar", label = "Sidebar", element = "bags.main",
          find = function(frame) return rawget(frame, "_sidebar") end, nav = SidebarNav, open = SidebarOpen },
        { id = "bags.bankSidebar", label = "Sidebar", element = "bags.bank",
          find = BankSidebar, nav = SidebarNav, open = SidebarOpen },
        { id = "bags.bankTabs", label = "Bank Tabs", element = "bags.bank",
          find = function(frame) return rawget(frame, "_sidebarSF") end, span = BankTabsSpan, nav = BANK_TABS_NAV },

        -- The footers: the money, the tracked currencies, the free slots by
        -- bag type, the warband's gold
        { id = "bags.money", label = "Money", element = "bags.main",
          find = function(frame) return rawget(frame, "Money") end, nav = ICONS_NAV, open = Panel("money") },
        { id = "bags.currencies", label = "Currencies", element = "bags.main",
          find = Footer, span = CurrencySpan, nav = ICONS_NAV, open = Panel("currencies", ShownCurrency) },
        { id = "bags.freeSlots", label = "Free Slots", element = "bags.main",
          find = Footer, span = FreeSlotsSpan, nav = ICONS_NAV, open = Panel("free", ShownFree) },
        { id = "bags.warbandGold", label = "Warband Gold", element = "bags.bank",
          find = function(frame) return rawget(frame, "_warbandGoldText") end, span = TextExtent,
          nav = WarbandNav },

        -- The category titles of the bag window and the bank
        { id = "bags.titles", label = "Category Title Size", element = ROW_ELS,
          find = ItemArea, span = TitleSpan, nav = TITLE_NAV },

        -- Each item slot (the bags, the bank, the reagent bag): its texts,
        -- its badges, the slot, an empty slot
        { id = "bags.itemLevel", label = "Item Level", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(ItemLevelPiece), nav = GridNav("Show Item Level") },
        { id = "bags.itemCount", label = "Item Count", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(CountPiece), nav = GridNav("Item Count Text Size") },
        { id = "bags.bindText", label = BIND_TEXT, element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(TextPiece("BindTypeText")), nav = GridNav(BIND_TEXT) },
        { id = "bags.setName", label = "Show Set Name on Gear", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(TextPiece("SetNameText")), nav = GridNav("Show Set Name on Gear") },
        { id = "bags.junkCoin", label = "Show Coin Icon", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(BadgePiece("_junkCoin")), nav = JUNK_NAV },
        { id = "bags.reagentBadge", label = "Reagent Bag Icon", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(BadgePiece("_reagentBadge")), nav = BADGE_NAV },
        { id = "bags.slot", label = "Slot", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(SlotPiece), nav = SLOT_NAV },
        { id = "bags.emptySlot", label = "Slot Background", element = SLOT_ELS,
          find = ItemArea, span = SlotSpan(EmptySlotPiece), nav = SLOT_BG_NAV },

        -- Each list row (the bags and the bank in the List display)
        { id = "bags.row", label = "Row Height", element = ROW_ELS,
          find = ItemArea, span = SlotSpan(RowPiece), nav = ListNav("Row Height") },
        { id = "bags.rowIcon", label = "Icon", element = ROW_ELS,
          find = ItemArea, span = SlotSpan(RowIconPiece), nav = ListNav("Round Icons") },
        { id = "bags.rowText", label = "Text Size", element = ROW_ELS,
          find = ItemArea, span = SlotSpan(RowTextPiece), nav = ListNav("Text Size") },
    },
})
