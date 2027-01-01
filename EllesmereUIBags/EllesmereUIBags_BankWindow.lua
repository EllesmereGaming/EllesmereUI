if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_BankWindow.lua
--
--  The bank as a second window on the bags' layout code: the same
--  sidebar, categories, grid, Compact and List displays, with the bank's own
--  containers (its tabs) and views. Each bank (the character's and the
--  Warband's) has three views: All Items (by category), One (its tabs as one
--  block) and All Tabs (a section per tab). The categories and everything set
--  on them are the bags' own, one state for both windows.
--
--  The bank's frame, header, footer, deposit routing and tab settings stay in
--  EllesmereUIBags_Bank.lua (ns._bank). WoW Forever has no Warband bank, so
--  its views are the character bank's three; its bank bag slots (the Bags
--  button) and the free base tab's prompt stay in that file.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EUI = EllesmereUI
local I, B = ns._bagsInternals, ns._bank
if not I or I.broken or not B then return end

local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

local W = _G.EUI_BankFrame
W.key = "bank"
-- one of the windows a shared change keeps its selection in (a category
-- drag, a group's rename or disband)
ns.Windows[#ns.Windows + 1] = W
W.prefs = {
    sidebarCollapsed = "bankSidebarCollapsed", position = "bankPosition",
    columns = "bankColumns", height = "bankHeight", listWidth = "bankListWidth",
    hold = "bankHoldLayout",
}
W.defaultColumns, W.defaultHeight = 14, 500
W.Header, W.Footer = B.header, W.Footer
B.header.title, B.header.itemCount = B.title, B.itemCount
W.bg, W.bgOverlay = W._bg, W._bgOverlay
-- the layout pools (Grid, Compact, List, sidebar). _bankSlots and _bankRows: the slots
-- and rows for the mark modes, the icon levels and the settings that repaint them
W._itemSlots, W._catHeaders, W._expSubHeaders, W._emptyPads = {}, {}, {}, {}
W._compactLabels, W._listRows, W._listSections, W._sidebarBtns = {}, {}, {}, {}
W._bankSlots, W._bankRows = W._itemSlots, W._listRows

-- the sidebar and item area come with the first refresh (CreateSidebar,
-- CreateBagScrollFrame)

function W:SetItemCount(text) B.itemCount:SetText(text) end

-- No Auto-Size: the bank keeps its grip-set columns and height
function W.AutoSizeOn() return false end
function W.AutoSizeNext(v) return v end
function W.AutoSizeMaxH() return UIParent:GetHeight() * 0.95, false end

-- the footer keeps its height (the gold lines sit in it)
function W.LayoutFooter() return W.Footer:GetHeight() end

-- The resize grip: this window's columns and height; its step, lock and gold inset
-- are the bank file's (B.gripCfg)
W.gripCfg = setmetatable({
    getCols = function() return BP().bankColumns or W.defaultColumns end,
    getHeight = function() return math.floor(W:GetHeight() + 0.5) end,
    save = function(cols, h)
        local p = BP()
        if cols then p.bankColumns = cols end
        if h then p.bankHeight = h end
        if W._updateThumb then W._updateThumb() end
    end,
    finish = function() W:RefreshInventory() end,
    reset = function()
        local p = BP()
        p.bankColumns, p.bankHeight, p.bankListWidth = nil, nil, nil
        W:RefreshInventory()
    end,
}, { __index = B.gripCfg })
local LIST_PITCH = 38
W.listGripCfg = setmetatable({
    step = 1, relayoutStep = LIST_PITCH, minCols = 300,
    getCols = function() return BP().bankListWidth or (BP().bankColumns or W.defaultColumns) * LIST_PITCH end,
    save = function(w, h)
        local p = BP()
        if w then p.bankListWidth = w end
        if h then p.bankHeight = h end
        if W._updateThumb then W._updateThumb() end
    end,
}, { __index = W.gripCfg })

-------------------------------------------------------------------------------
--  Selection: a view (0 All Items, -1 One, -2 All Tabs) or a category, the
--  bank it shows (account: the Warband's) and, for one tab's view, the tab.
--  Sidebar rows carry the rest in their index: the Warband's views 10 under
--  the view (-10, -11, -12), a tab 100 under its place in the tab list, a
--  Buy Tab row BUY_ROW (the character's) or BUY_ROW - 1 (the Warband's), the
--  gray row of a Warband bank that is locked LOCKED_ROW.
-------------------------------------------------------------------------------
local WARBAND_ROW, TAB_ROW, BUY_ROW, LOCKED_ROW = -10, -100, -200, -202
local sel = { idx = 0, group = nil, account = false, tab = nil }
-- the Warband view a pass had to leave because the game holds no Warband tab (yet): it
-- shows again once they are there, unless another view was picked meanwhile
local wish

local function TabIndex(bag)
    for i, tab in ipairs(B.Tabs()) do
        if tab.bagID == bag then return i, tab end
    end
end

-- the view as one number for the bank file (B.SetView): its deposit routing, split
-- targets and the bank type it reports go by it (0 All Bank Tabs, -1 OneBank,
-- -2 All Warbank Tabs, -3 OneWarbank, above 0 a tab)
local function SyncBankView()
    local ti = sel.tab and TabIndex(sel.tab)
    if ti then
        B.SetView(ti)
    elseif sel.account then
        B.SetView(sel.idx == -1 and -3 or -2)
    else
        B.SetView(sel.idx == -1 and -1 or 0)
    end
end

local function HasWarband()
    for _, tab in ipairs(B.Tabs()) do
        if tab.isWarband then return true end
    end
    return false
end

function W.GetSelection() return sel.idx, sel.group end

-- The bags dim what the shown bank cannot take (Grid's warbank dim): they
-- paint again when the bank switches between its character and Warband sides
local function SyncBagsDim(wasAccount)
    if sel.account ~= wasAccount and EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
end

function W.SetSelection(idx, group)
    local wasAccount = sel.account
    if not group and idx <= BUY_ROW then return end  -- a Buy Tab row buys, through its overlay
    if not group and idx <= TAB_ROW then
        local tab = B.Tabs()[TAB_ROW - idx]
        if not tab then return end
        sel.idx, sel.group, sel.account, sel.tab, wish = -1, nil, tab.isWarband == true, tab.bagID, nil
        SyncBankView()
        SyncBagsDim(wasAccount)
        return
    end
    if not group and idx <= WARBAND_ROW then
        sel.account, idx = true, idx - WARBAND_ROW
    elseif not group and idx <= 0 then
        sel.account = false
    end
    sel.idx, sel.group, sel.tab, wish = idx, group, nil, nil
    SyncBankView()
    SyncBagsDim(wasAccount)
end

-- the rows' own index for the current view
function W.RowSelection()
    if sel.group or sel.idx > 0 then return sel.idx, sel.group end
    local ti = sel.tab and TabIndex(sel.tab)
    if ti then return TAB_ROW - ti, nil end
    if sel.account then return sel.idx + WARBAND_ROW, nil end
    return sel.idx, nil
end

-------------------------------------------------------------------------------
--  Bank Views: which of the six view rows show, and their order (the
--  Customization panel's Bank Views section). One of each bank's three always
--  stays shown. bankViewOrder: the keys in order; bankHiddenViews: key -> true
-------------------------------------------------------------------------------
local VIEW_KEYS = { "bank:all", "bank:one", "bank:tabs", "bank:wall", "bank:wone", "bank:wtabs" }
local VIEWS = {
    ["bank:all"]   = { row = 0, icon = 413587 },
    ["bank:one"]   = { row = -1, icon = 1542860 },
    ["bank:tabs"]  = { row = -2, icon = 413587 },
    ["bank:wall"]  = { row = WARBAND_ROW, icon = 1542854, warband = true },
    ["bank:wone"]  = { row = WARBAND_ROW - 1, icon = 1542854, warband = true },
    ["bank:wtabs"] = { row = WARBAND_ROW - 2, icon = 1542854, warband = true },
}
-- the names, translated where they are drawn
local VIEW_LABELS = {
    ["bank:all"] = function() return EllesmereUI.L("Bank") end,
    ["bank:one"] = function() return EllesmereUI.L("OneBank") end,
    ["bank:tabs"] = function() return EllesmereUI.L("All Bank Tabs") end,
    ["bank:wall"] = function() return EllesmereUI.L("Warband") end,
    ["bank:wone"] = function() return EllesmereUI.L("OneWarbank") end,
    ["bank:wtabs"] = function() return EllesmereUI.L("All Warbank Tabs") end,
}

-- Until the player orders the views (Bank Views), a profile whose bank was grouped by
-- category or by expansion (bankGroupBy...) opens it on the view with categories
local function WasGrouped(p)
    return p.bankGroupByCategory or p.bankNestByExpansion or p.bankGroupBy == "category" or p.bankGroupBy == "expansion"
end

local function ViewOrder()
    local list, seen = {}, {}
    local p = BP()
    local saved = p.bankViewOrder
    if type(saved) == "table" then
        for _, k in ipairs(saved) do
            if VIEWS[k] and not seen[k] then seen[k] = true; list[#list + 1] = k end
        end
    elseif ns.BankDefaultsToOne() and not WasGrouped(p) then
        list = { "bank:one", "bank:all", "bank:tabs", "bank:wone", "bank:wall", "bank:wtabs" }
        for _, k in ipairs(list) do seen[k] = true end
    end
    for _, k in ipairs(VIEW_KEYS) do
        if not seen[k] then list[#list + 1] = k end
    end
    return list
end

local function ViewShown(key)
    local hidden = BP().bankHiddenViews
    return not (type(hidden) == "table" and hidden[key])
end

-- whether another view of the same bank shows (this one may then turn off)
local function OtherShown(key)
    local warband = VIEWS[key].warband
    for _, k in ipairs(VIEW_KEYS) do
        if k ~= key and VIEWS[k].warband == warband and ViewShown(k) then return true end
    end
    return false
end

local function ToggleView(key)
    local p = BP()
    if ViewShown(key) then
        if not OtherShown(key) then return end
        if type(p.bankHiddenViews) ~= "table" then p.bankHiddenViews = {} end
        p.bankHiddenViews[key] = true
    elseif type(p.bankHiddenViews) == "table" then
        p.bankHiddenViews[key] = nil
        if next(p.bankHiddenViews) == nil then p.bankHiddenViews = nil end
    end
    W:RefreshInventory()
end

-- the panel's rows: { key, label, icon, on, enabled, toggle }, in order
function ns.BankViewToggles()
    local list = {}
    for _, k in ipairs(ViewOrder()) do
        local v = VIEWS[k]
        -- WoW Forever: no Warband bank, so no Warband views to show or hide
        if not (v.warband and EUI.IS_FOREVER) then
            list[#list + 1] = { key = k, label = VIEW_LABELS[k](), icon = v.icon, on = ViewShown(k),
                enabled = not ViewShown(k) or OtherShown(k), toggle = function() ToggleView(k) end }
        end
    end
    return list
end

-- The views a saved bank's list shows (EllesmereUIBags_OfflineView.lua): the shown
-- ones in order, { key, warband, name, icon, tabs }; tabs: the bank's tabs stand
-- under this one, as in the sidebar
function ns.SavedBankViews(hasWarband)
    local list, last = {}, {}
    for _, k in ipairs(ViewOrder()) do
        local v = VIEWS[k]
        if ViewShown(k) and (hasWarband or not v.warband) then
            local e = { key = k, warband = v.warband == true, name = VIEW_LABELS[k](), icon = v.icon }
            list[#list + 1] = e
            local at = last[e.warband]
            if not (at and at.key:find("tabs", 1, true)) then last[e.warband] = e end
        end
    end
    for _, e in pairs(last) do e.tabs = true end
    return list
end

function ns.SetBankViewOrder(keys)
    BP().bankViewOrder = keys
    W:RefreshInventory()
end

-- the view the bank opens on: the first shown of the bank's own, in order
local function FirstShown(warband)
    for _, k in ipairs(ViewOrder()) do
        local v = VIEWS[k]
        if (v.warband == true) == warband and ViewShown(k) then return v.row end
    end
    return warband and WARBAND_ROW or 0
end

function W.OpenViewIndex()
    return FirstShown(sel.account)
end

-- What an opening bank shows: a portable warbank its Warband's first view, the
-- bank itself its first view the first time, then what it last showed itself
-- (before: that view while portable warbanks opened in between; a category by
-- its key, since indexes move)
local opened, before = false, nil
function W.StartView()
    if B.WarbandOnly() then
        if opened and not before then
            local cat = sel.idx > 0 and EUI_CategoryManager:GetCategories()[sel.idx]
            before = { idx = sel.idx, key = cat and cat._defaultName, group = sel.group, account = sel.account, tab = sel.tab }
        end
        W.SetSelection(FirstShown(true), nil)
    elseif not opened then
        opened = true
        W.SetSelection(FirstShown(false), nil)
    elseif before then
        local was, wasAccount = before, sel.account
        before = nil
        local idx = was.idx
        if was.key then
            idx = nil
            for i, cat in ipairs(EUI_CategoryManager:GetCategories()) do
                if cat._defaultName == was.key then idx = i; break end
            end
        end
        sel.account, sel.group, sel.tab = was.account, was.group, was.tab
        if idx or was.group then
            sel.idx = idx or 0
            SyncBankView()
            SyncBagsDim(wasAccount)
        else
            W.SetSelection(FirstShown(was.account), nil)
        end
    end
end

-- the view showing has turned off (Bank Views): the bank's first shown one
local function LeaveHiddenView()
    if sel.group or sel.idx > 0 or sel.tab then return end
    local row = sel.account and sel.idx + WARBAND_ROW or sel.idx
    for k, v in pairs(VIEWS) do
        if v.row == row then
            if not ViewShown(k) then W.SetSelection(FirstShown(sel.account), nil) end
            return
        end
    end
end

-------------------------------------------------------------------------------
--  Containers: the shown bank's tabs (one tab while its view shows), each a
--  section of All Tabs
-------------------------------------------------------------------------------
local _containers = {}
function W.Containers()
    local n = 0
    for _, tab in ipairs(B.Tabs()) do
        if (sel.tab and tab.bagID == sel.tab) or (not sel.tab and (tab.isWarband == true) == sel.account) then
            n = n + 1
            local c = _containers[n] or {}
            _containers[n] = c
            c.bag, c.kind = tab.bagID, "bag"
        end
    end
    for i = n + 1, #_containers do _containers[i] = nil end
    return _containers
end

local function TabName(tab) return tab.shortName or tab.name end

-- One: the bank's tabs (or the one tab) as one section; All Tabs: a section per tab
function W.SlotSection(bag, isMulti)
    return isMulti and bag or "main"
end
function W.SlotSectionName(key)
    if key == "main" then
        local _, tab = TabIndex(sel.tab)
        if tab then return TabName(tab) end
        return sel.account and EllesmereUI.L("Warband") or EllesmereUI.L("Bank")
    end
    local _, tab = TabIndex(key)
    return tab and TabName(tab) or "?"
end
function W.SlotSectionLabel(key, filled, total)
    return W.SlotSectionName(key) .. " (" .. filled .. " / " .. total .. ")"
end

-------------------------------------------------------------------------------
--  Sidebar: the shown views over the categories; each bank's tabs under its
--  All Tabs row (or its last shown view), then its Buy Tab row
-------------------------------------------------------------------------------
local function UsedSlots(tab)
    return tab.numSlots - (C_Container.GetContainerNumFreeSlots(tab.bagID) or 0)
end

local function CanBuy(bankType)
    if W._savedOnly then return false end
    return C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs
        and C_Bank.CanPurchaseBankTab(bankType) and not C_Bank.HasMaxBankTabs(bankType) or false
end

-- Hide Bank Tabs in Sidebar counts only with bankCategorySidebar on, which the option
-- saves with it: a profile with that off keeps its tabs
local function TabsShown()
    return not (BP().bankHideTabsInSidebar and BP().bankCategorySidebar)
end

-- The stacks in a bank's tabs that match the search
local function SearchMatches(warband)
    local n = 0
    for _, tab in ipairs(B.Tabs()) do
        if (tab.isWarband == true) == warband then
            for slot = 1, tab.numSlots do
                local info = C_Container.GetContainerItemInfo(tab.bagID, slot)
                if info then
                    EUI_Bags.ApplyBindKeyword(info, tab.bagID, slot)
                    if not info.isFiltered then n = n + 1 end
                end
            end
        end
    end
    return n
end

-- Why the game keeps the Warband bank locked, in its own words: nil while it is
-- open, and where the game's bank shows no Warband bank either (WoW Forever)
local function WarbandLock()
    if not (C_Bank and C_Bank.FetchBankLockedReason and C_Bank.CanViewBank) then return nil end
    local why = C_Bank.FetchBankLockedReason(Enum.BankType.Account)
    if why == nil or not C_Bank.CanViewBank(Enum.BankType.Account) then return nil end
    local reasons = Enum.BankLockedReason
    if why == reasons.NoAccountInventoryLock then return BANK_LOCKED_REASON_NO_ACCOUNT_INVENTORY_LOCK end
    if why == reasons.BankDisabled then return BANK_LOCKED_REASON_BANK_DISABLED end
    if why == reasons.BankConversionFailed then return BANK_LOCKED_REASON_BANK_CONVERSION_FAILED end
end

-- a tab row's hover text: its right click opens the tab's settings
local TAB_TIP = "|cffdab842" .. BANK_TAB_TOOLTIP_CLICK_INSTRUCTION .. "|r"

function W.SidebarTop(displayList)
    local warbandOnly, hasWarband = B.WarbandOnly(), HasWarband()
    local used = { [false] = 0, [true] = 0 }
    for _, tab in ipairs(B.Tabs()) do
        local w = tab.isWarband == true
        used[w] = used[w] + UsedSlots(tab)
    end
    -- while something is typed, the bank not shown counts its matches instead
    local other, matches
    if hasWarband and not warbandOnly and (EUI_Bags._appliedSearch or "") ~= "" then
        other = not sel.account
        matches = SearchMatches(other)
    end
    local function Row(catIdx, name, icon, count, indent, tip)
        local entry = { catIdx = catIdx, name = name, icon = icon, count = count,
            top = true, noMove = true, indent = indent, tip = tip }
        displayList[#displayList + 1] = entry
        return entry
    end
    -- each bank's rows: its shown views in order; the tabs follow its All Tabs
    -- row, or its last shown view while that is off
    local order, last = {}, {}
    for _, k in ipairs(ViewOrder()) do
        local w = VIEWS[k].warband == true
        if ViewShown(k) and (w and hasWarband or not w and not warbandOnly) then
            order[#order + 1] = k
            last[w] = k
        end
    end
    local function Tabs(warband)
        if TabsShown() then
            for ti, tab in ipairs(B.Tabs()) do
                if (tab.isWarband == true) == warband then
                    Row(TAB_ROW - ti, TabName(tab), tab.icon or (warband and 1542854 or 133652), UsedSlots(tab), 1, TAB_TIP)
                end
            end
        end
        local bankType = warband and Enum.BankType.Account or Enum.BankType.Character
        if CanBuy(bankType) then
            Row(warband and BUY_ROW - 1 or BUY_ROW, warband and EllesmereUI.L("Buy Warbank Tab") or EllesmereUI.L("Buy Bank Tab"), 133784, nil, 1)
        end
    end
    for _, k in ipairs(order) do
        local v, w = VIEWS[k], VIEWS[k].warband == true
        if w == other then
            Row(v.row, VIEW_LABELS[k](), v.icon, matches, nil, EllesmereUI.Lf("Matching items: %d", matches)).hot = matches > 0
        else
            Row(v.row, VIEW_LABELS[k](), v.icon, used[w])
        end
        local anchor = ViewShown(w and "bank:wtabs" or "bank:tabs") and (w and "bank:wtabs" or "bank:tabs") or last[w]
        if k == anchor then Tabs(w) end
    end
    -- the Warband bank with no tab: why it is locked, or its first one to buy (none on
    -- WoW Forever)
    if not hasWarband and not EUI.IS_FOREVER then
        local why = WarbandLock()
        if why then
            Row(LOCKED_ROW, EllesmereUI.L("Warband"), 1542854, nil, nil, why).off = true
        elseif CanBuy(Enum.BankType.Account) then
            Row(BUY_ROW - 1, EllesmereUI.L("Buy Warbank Tab"), 133784)
        end
    end
end

-- Blizzard's secure purchase buttons over the Buy Tab rows (PurchaseBankTab
-- is protected: their own click asks and buys). The buttons themselves are not
-- protected, so they follow their rows in combat too.
local function PlaceBuyButtons()
    local overlays = { [BUY_ROW] = B.purchaseChar, [BUY_ROW - 1] = B.purchaseWarband }
    for row, secBtn in pairs(overlays) do
        local at
        for _, btn in ipairs(W._sidebarBtns) do
            if btn:IsShown() and btn._catIdx == row then at = btn; break end
        end
        if at then
            secBtn._visualBtn = at
            secBtn:SetParent(W._sidebarChild)
            secBtn:ClearAllPoints()
            secBtn:SetAllPoints(at)
            secBtn:SetFrameLevel(at:GetFrameLevel() + 20)
            secBtn:Show()
        else
            secBtn:Hide()
        end
    end
end

-- A tab row's right click: its settings (name, icon, deposit filters)
function W.RowMenu(btn, idx)
    if idx > TAB_ROW or idx <= BUY_ROW then return end
    local tab = B.Tabs()[TAB_ROW - idx]
    if not tab then return end
    B.TabConfig()
    local frame = _G.EUI_BankFrame_TabSettingsMenu
    -- The bagID is the tab ID UpdateBankTabSettings expects:
    -- Enum.BagIndex.CharacterBankTab_* / AccountBankTab_*
    if frame and frame.OpenBankTabSettings then frame:OpenBankTabSettings(tab, tab.bagID) end
end

-------------------------------------------------------------------------------
--  Item buttons, grid slots and list rows: the bank's own clicks (a
--  shift-click split fills the tab's bank, an item let go on one lands there)
-------------------------------------------------------------------------------
local function SplitStack(self)
    EUI_Bags.ShowStackSplitter(self, W:GetSplitTargetBags(self:GetParent():GetID()), W)
end
do
    -- The cursor's item placed on a slot, by a drag or by a click: where that ends a
    -- refund it asks first. A click goes on to Blizzard's handler after the question
    -- took the item off the cursor, so what that handler picked up from the slot goes back.
    local askedSlot
    local function ReceiveDrag(self)
        local bag, slot = self:GetParent():GetID(), self:GetID()
        if not ns.AskRefundDrop(bag, slot) then C_Container.PickupContainerItem(bag, slot) end
    end
    local function AskOnClick(self, button)
        if button == "LeftButton" and not IsModifiedClick()
            and ns.AskRefundDrop(self:GetParent():GetID(), self:GetID()) then
            askedSlot = self
        end
    end
    local function PutBack(self)
        if askedSlot ~= self then return end
        askedSlot = nil
        ClearCursor()
    end
    function W.HookSlot(btn)
        btn:HookScript("PreClick", AskOnClick)
        btn:HookScript("OnClick", PutBack)
        btn:HookScript("PostClick", SplitStack)
        btn:SetScript("OnReceiveDrag", ReceiveDrag)
    end
end

-------------------------------------------------------------------------------
--  Drop area (ns.AddDropArea): an item from outside the containers shown (the
--  bags, a worn slot, the other bank, another tab while one tab shows) let go on
--  the window's empty space goes into the first free slot of theirs
-------------------------------------------------------------------------------
local function HeldFromOutside()
    if GetCursorInfo() ~= "item" then return false end
    if ns.BankOfflineUp and ns.BankOfflineUp() then return false end  -- an alt's bank covers it
    local shown = W.Containers()
    local loc = C_Cursor.GetCursorItem()
    if loc and loc:IsBagAndSlot() then
        local bag = loc:GetBagAndSlot()
        for _, c in ipairs(shown) do
            if c.bag == bag then return false end
        end
    end
    return #shown > 0
end
-- Returns whether the item was from outside; placed: runs once it is sent
function W.PlaceHeldItem(placed)
    if not HeldFromOutside() then return false end
    local bags = {}
    for i, c in ipairs(W.Containers()) do bags[i] = c.bag end
    W:DepositHeld(bags, placed)
    return true
end
-- (with the bags open their own drop area keeps the "+" cells of both windows)
ns.AddDropArea(W, HeldFromOutside, W.PlaceHeldItem, function(cursor)
    if cursor and BP().bagPlusCells == "drag" and not EUI_Bags:IsVisible() then ns.SyncPlusCells() end
end)
W:HookScript("OnShow", function() ns.WatchPlusKey() end)
W:HookScript("OnHide", function()
    ns.WatchPlusKey(W)
    -- Assign mode started here ends here: with the bags closed nothing else would
    -- take its screen-wide click catcher away
    if EUI_Bags._assignSelectMode and not EUI_Bags:IsShown() then I.ExitAssignSelectMode() end
end)

-------------------------------------------------------------------------------
--  Refresh
-------------------------------------------------------------------------------
-- A pass in combat that found too few buttons tops up when it ends
local function CombatTopUp()
    W._poolShort = nil
    if not W:IsVisible() then return end
    ns.Hold.events.bank = true  -- not the player's change: it may hold
    W:RefreshInventory()
end

-- A view that needs more item buttons than there are (the first opening, a bigger
-- view): its pass lays everything out and fills the first cells, the missing buttons
-- follow frame by frame (ns.MayBuild), and one more pass fills the rest. Meanwhile
-- the item events' own passes wait for that one (W.Building).
local builder = CreateFrame("Frame")
builder:Hide()
builder:SetScript("OnUpdate", function(self)
    if self.since == GetTime() then return end  -- the pass's own frame built its share
    if not InCombatLockdown() then
        W._buildMs = nil
        if not ns.WarmButtons(W, self.want, debugprofilestop(), ns.BUILD_MS) then return end
    end
    -- all there, or a fight began: none can be made in it, that pass tops up after
    self:Hide()
    CombatTopUp()
end)
W:HookScript("OnHide", function() builder:Hide() end)
function W.Building() return builder:IsShown() end

function W:RefreshInventory()
    if not self:IsVisible() then return end
    local steps = not InCombatLockdown()
    if steps then self._poolShort = nil end
    local wasAccount = sel.account
    if #B.Tabs() == 0 then B.Discover() end
    local noTab = #B.Tabs() == 0
    if not self._sidebar then
        I.CreateSidebar(self)
        I.CreateBagScrollFrame(self)
    end
    -- WoW Forever: a bank with no tab yet offers its free base tab
    B.BaseTabPrompt(noTab and not self._savedOnly)
    -- the portable warbank holds no character tabs; a locked warbank none of its own
    local left
    if B.WarbandOnly() then
        sel.account = true
    elseif sel.account and not HasWarband() then
        left = { idx = sel.idx, group = sel.group, tab = sel.tab }
        sel.account = false
    elseif wish and HasWarband() then
        sel.idx, sel.group, sel.account, sel.tab, wish = wish.idx, wish.group, true, wish.tab, nil
    end
    -- a selected tab gone (sold, or a reload of the list): the bank's view
    if sel.tab and not self._savedOnly and not TabIndex(sel.tab) then sel.tab = nil end
    LeaveHiddenView()
    if left then wish = left end
    SyncBankView()
    SyncBagsDim(wasAccount)
    if not self._savedOnly then B.NotifyTSM() end
    self._buildMs, self._poolMiss = steps and 0 or nil, 0
    I.RefreshWindow(self)
    self._buildMs = nil
    if self._poolMiss > 0 then
        builder.want = #(self.IsListMode() and self._listRows or self._itemSlots) + self._poolMiss
        builder.since = GetTime()
        builder:Show()
    elseif steps then
        builder:Hide()
    end
    PlaceBuyButtons()
    self:UpdateDepositButton(sel.account, noTab)
    if self._poolShort or self._refreshPendingCombat then
        self._refreshPendingCombat = nil
        ns.CombatQueue.Defer("bankWindow", CombatTopUp)
    end
end
