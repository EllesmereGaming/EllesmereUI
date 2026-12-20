if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_Window.lua: the bank window, the bag window on the bank source, and its events.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local Tabs = ns.BankTabs
local InCombatLockdown, InWindow = InCombatLockdown, ns.InWindow

local bank = CreateFrame("Frame", "EUI_BankFrame", UIParent)
bank:SetToplevel(true)
do
    local strata = ns.BagFrameStrata()
    bank:SetFrameStrata(strata)
    bank:SetFrameLevel(strata == "HIGH" and 50 or 1)
end
bank:Hide()

local sources = { char = ns.BankSource("char"), warband = ns.BankSource("warband") }
local win

local function DefaultView()
    return ns.OpenViewOf(win) == "multibag" and "tabs" or "all"
end

local function SelectView(w, view)
    local src = w.sources[w.bankKind]
    src.only = ns.BankViewTab(view)
    w.source, w.view = src, view
    w.sel, w.group = Tabs.ViewSel(view), nil
end

local BANK_ICON = "Interface\\Icons\\INV_Misc_Bag_10_Blue"
local function CountText(w)
    local list = {}
    local kind, src = w.bankKind, w.source
    local live = src:Live()
    local forever = EllesmereUI.IS_FOREVER
    for _, t in ipairs(src:Tabs()) do
        local fam, bag
        if forever and live then
            fam = select(2, C_Container.GetContainerNumFreeSlots(t.bagID))
        elseif forever and src.TabBag then
            bag = src:TabBag(t.bagID)
            fam = bag and bag.id and C_Item.GetItemFamily(bag.id)
        end
        local e
        if fam and fam ~= 0 then
            local icon, name
            if bag then icon, name = ns.BagItemLook(bag.id) else icon, name = ns.EquippedBagLook(t.bagID) end
            e = ns.CapacityEntry(list, "family" .. fam, icon or ns.BAG_ICON, name or t.name)
        elseif kind == "char" then
            e = ns.CapacityEntry(list, kind, BANK_ICON, EllesmereUI.L("Bank"))
        else
            e = ns.CapacityEntry(list, kind, t.icon or BANK_ICON, EllesmereUI.L("Warband Bank"))
        end
        e.total, e.used = e.total + t.numSlots, e.used + Tabs.Used(src, t)
    end
    return list
end

-- The bank the window opens on: the warband one where it is the only one shown
local function OpenKind(w)
    if not Tabs.KindAvailable(w, "char") and Tabs.KindAvailable(w, "warband") then return "warband" end
    return "char"
end

local SwitchBank, SyncSwitch, ActiveSearch

local function RetryRefresh()
    if bank:IsVisible() then ns.Hold.events.bank = true end
    bank:RefreshBank()
end

local function SyncTSM()
    local bankType = _G.Addon_GetBankType()
    if bankType ~= win.tsmBankType then
        win.tsmBankType = bankType
        _G.Addon_SetBankType(bankType)
    end
end

win = ns.NewWindow({
    key = "bank", frameName = "EUI_BankFrame", source = sources.char,
    stateKeys = {
        position = "bankPosition", columns = "bankColumns", height = "bankHeight",
        listWidth = "bankListWidth", sidebarCollapsed = "bankSidebarCollapsed",
        locked = "bankWindowLocked", defaultView = "bankOpenView", hiddenViews = "bankHiddenViews",
    },
    cfg = ns.BankGet, setCfg = ns.BankSet,
    splitTargets = function(bag) return bank:GetSplitTargetBags(bag) end,
    columnsFrom = function() local bags = ns.Windows.bags; return bags and bags:Columns() end,
    heightFrom = function()
        local bags = ns.Windows.bags
        -- Auto-Size ignores the bags' grip height (List display has no Auto-Size)
        if bags and (bags:Cfg("bagAutoSize") ~= true or bags:Cfg("bagDisplayMode") == "list") then return bags:Height() end
    end,
    -- A bank holds years of gear: its expansion ID wins over the bags' ilvl-180 Midnight rule.
    midnightByIlvl = false,
    defaultPoint = { "TOPLEFT", "TOPLEFT", 15, -100 },
    title = function() return EllesmereUI.L("Bank") end,
    sidebarTitle = function() return EllesmereUI.L("Categories") end,
    searchName = "EUI_BankSearchBox",
    portrait = "Interface\\Icons\\INV_Misc_Coin_01",
    bagsWindow = function() return Tabs.BagsWindow(win) end,
    buildFooter = function(frame, footer) ns.BuildBankFooter(frame, footer) end,
    footerInset = function(px) ns.BankFooterInset(bank, px) end,
    footerReserve = function() return bank:FooterReserve() end,
    sidebarViews = Tabs.SidebarViews,
    sidebarExtras = Tabs.SidebarExtras,
    sidebarPainted = Tabs.SidebarPainted,
    selectView = SelectView,
    tabMenu = not EUI.IS_FOREVER and function(w, bagID) if w.source:Live() then Tabs.OpenSettings(w, bagID) end end or nil,
    openView = function(w) SelectView(w, DefaultView()) end,
    itemCount = CountText,
    searchText = function() return (ActiveSearch()) end,
    bindKeyword = function() return select(2, ActiveSearch()) end,
    headerSwitch = function(w, header, edge) return SyncSwitch(w, header, edge) end,
    sizeSource = function(w) return w.sources[w.bankKind] end,
    beforeRefresh = function(w)
        Tabs.ClearUsed(w)
        SyncTSM()
        local live = w.source:Live()
        if not live then
            w.source:Discover()
            Tabs.UpdateBaseTabPrompt(w, false)
            Tabs.UpdateEmptyState(w, not w.source:Has())
        else
            Tabs.UpdateEmptyState(w, false)
            Tabs.UpdateBaseTabPrompt(w, #w.source:Discover() == 0)
        end
        -- Before the footer lays out: its reserve measures these buttons
        bank:UpdateDepositButton(w.source.bankKind == "warband", not live or #w.source:Tabs() == 0, not live)
        bank:UpdateFooterGold()
    end,
    afterRefresh = function(w)
        SyncSwitch(w)
        if bank._poolShort or bank._refreshPendingCombat then
            bank._poolShort, bank._refreshPendingCombat = nil, nil
            ns.CombatQueue.Defer("bankRetry", RetryRefresh)
        end
    end,
    onSlotMetrics = function() Tabs.RefreshBankBags() end,
    setSource = function(w, src)
        if src:Live() then
            w.sources = sources
        else
            w.sources = { char = src, warband = ns.OfflineSource(src.charKey, "warband") }
            w.warbandOnly = false
        end
        for _, s in pairs(w.sources) do s.only = nil; s:Discover() end
        if not (w.bankKind and Tabs.KindAvailable(w, w.bankKind)) then w.bankKind = OpenKind(w) end
        SelectView(w, DefaultView())
        Tabs.RefreshBankBags()
    end,
})
win.sources = sources
win.bankKind = "char"
SelectView(win, "tabs")

-- Only methods on the bags frame by now are shared; one added later (StartAddon) runs in the current window
ns.ShareWindowMethods(ns.Windows.bags, win)
-- Hooks go on RefreshBank, so RefreshInventory reaches them through it
bank.RefreshBank = bank.RefreshInventory
bank.RefreshInventory = function(...) return bank.RefreshBank(...) end

function bank:IsWarbandView() return win.bankKind == "warband" end
function bank:GetSplitTargetBags(srcBag)
    local targets = { srcBag }
    for _, src in pairs(sources) do
        if src:Tab(srcBag) then
            for _, t in ipairs(src:Tabs()) do
                if t.bagID ~= srcBag then targets[#targets + 1] = t.bagID end
            end
        end
    end
    return targets
end

-- Shows the other bank: its own views, tabs, categories and size
function SwitchBank(w, kind)
    if kind == w.bankKind or not Tabs.KindAvailable(w, kind) then return end
    local view = w.view
    w.sources[w.bankKind].only = nil
    w.bankKind = kind
    if ns.BankViewTab(view) then view = DefaultView() end
    SelectView(w, view)
    bank:ResetLayoutWidths()
    if bank._scrollFrame then bank._scrollFrame:SetVerticalScroll(0) end
    bank:RefreshBank()
    local bags = ns.Windows.bags.frame
    if bags:IsVisible() then bags:RefreshInventory() end
end

-- The search the bank shows: its own box's, else the bags' (the game's item search is client-wide), with that box's bind keyword
function ActiveSearch()
    local text = bank._appliedSearch
    if text and text ~= "" then return text, bank._bindKeyword end
    local bags = ns.Windows.bags.frame
    return bags._appliedSearch or "", bags._bindKeyword
end

-- The stacks of a bank's every tab that match the search
local function SearchMatches(src, text)
    local live = src:Live()
    if not live then src:SetQuery(text) end
    local n = 0
    for _, t in ipairs(src:Tabs()) do
        local bag = t.bagID
        for slot = 1, src:NumSlots(bag) do
            local info = src:Info(bag, slot)
            if info then
                if live then bank.ApplyBindKeyword(info, bag, slot) end
                if not info.isFiltered then n = n + 1 end
            end
        end
    end
    return n
end

local KINDS = { "char", "warband" }
local SWITCH_LABELS = { char = function() return EllesmereUI.L("Bank") end, warband = function() return EllesmereUI.L("Warband") end }
local SWITCH_H, SWITCH_PAD = 20, 8

local function PaintSwitchButton(b)
    local on, hover = b._selected, b._hover and b._enabled
    b.bg:SetColorTexture(1, 1, 1, on and 0.14 or (hover and 0.08 or 0.03))
    if not b._enabled then b.label:SetTextColor(0.4, 0.4, 0.4)
    elseif on or hover then b.label:SetTextColor(1, 1, 1)
    else b.label:SetTextColor(0.65, 0.65, 0.65) end
end

local function SwitchTip(b)
    local w = b._win
    if not b._enabled then
        if b.kind == "char" and w.warbandOnly then return EllesmereUI.L("This banker opens only the Warband Bank.") end
        if w.sources[b.kind]:Live() then
            local reason = C_Bank.FetchBankLockedReason and C_Bank.FetchBankLockedReason(ns.BankTypeOf(b.kind))
            local why = Enum.BankLockedReason
            local msg = reason and why and ((reason == why.BankConversionFailed and BANK_LOCKED_REASON_BANK_CONVERSION_FAILED)
                or (reason == why.BankDisabled and BANK_LOCKED_REASON_BANK_DISABLED)
                or (reason == why.NoAccountInventoryLock and BANK_LOCKED_REASON_NO_ACCOUNT_INVENTORY_LOCK))
            if msg then return msg end
        end
        return EllesmereUI.L("No saved data for this bank.")
    end
    if b._matches then return EllesmereUI.Lf("%1$d matching items", b._matches) end
end

local function BuildSwitch(w, header)
    local sw = ns.CreateFrame("Frame", nil, header)
    sw:SetHeight(SWITCH_H)
    EUI.MakeBorder(sw, 1, 1, 1, 0.15, EUI.PP)
    sw.buttons = {}
    local prev
    for _, kind in ipairs(KINDS) do
        local b = ns.CreateFrame("Button", nil, sw)
        b.kind, b._win = kind, w
        b:SetHeight(SWITCH_H)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        b.label = b:CreateFontString(nil, "OVERLAY")
        b.label:SetFont(I.GetFont(), 11, EUI.GetFontOutlineFlag("bags"))
        b.label:SetPoint("LEFT", b, "LEFT", SWITCH_PAD, 0)
        b.label:SetText(SWITCH_LABELS[kind]())
        b.badge = b:CreateFontString(nil, "OVERLAY")
        b.badge:SetFont(I.GetFont(), 10, EUI.GetFontOutlineFlag("bags"))
        b.badge:SetPoint("LEFT", b.label, "RIGHT", 4, 0)
        local g = EUI.ELLESMERE_GREEN
        b.badge:SetTextColor(g.r, g.g, g.b)
        b.badge:Hide()
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 0, 0) else b:SetPoint("LEFT", sw, "LEFT", 0, 0) end
        b:SetScript("OnEnter", function(self)
            self._hover = true
            PaintSwitchButton(self)
            local tip = SwitchTip(self)
            if tip then EUI.ShowWidgetTooltip(self, tip) end
        end)
        b:SetScript("OnLeave", function(self)
            self._hover = false
            PaintSwitchButton(self)
            EUI.HideWidgetTooltip()
        end)
        b:SetScript("OnClick", function(self)
            if self._enabled then SwitchBank(self._win, self.kind) end
        end)
        sw.buttons[#sw.buttons + 1] = b
        prev = b
    end
    return sw
end

-- The Bank | Warband switch (retail only); returns it while it shows
function SyncSwitch(w, header, edge)
    if EUI.IS_FOREVER then return nil end
    local sw = w.bankSwitch
    if header then
        if not sw then
            sw = BuildSwitch(w, header)
            w.bankSwitch = sw
        end
        sw:ClearAllPoints()
        sw:SetPoint("RIGHT", edge, "LEFT", -10, 0)
        sw:Show()
    end
    if not sw then return nil end
    local search = ActiveSearch()
    local width = 0
    for _, b in ipairs(sw.buttons) do
        b._selected = b.kind == w.bankKind
        b._enabled = Tabs.KindAvailable(w, b.kind)
        local n = (search ~= "" and not b._selected and b._enabled) and SearchMatches(w.sources[b.kind], search) or 0
        b._matches = n > 0 and n or nil
        b.badge:SetText(n > 0 and tostring(n) or "")
        b.badge:SetShown(n > 0)
        local bw = b.label:GetStringWidth() + SWITCH_PAD * 2
        if n > 0 then bw = bw + b.badge:GetStringWidth() + 4 end
        b:SetWidth(bw)
        width = width + bw
        PaintSwitchButton(b)
    end
    if width ~= sw._width then
        sw._width = width
        sw:SetWidth(width)
        if not header and bank._hdrEdge == sw then bank:FitHeaderText() end
    end
    return sw
end

if not _G.Addon_GetBankType then
    _G.Addon_GetBankType = function()
        if bank:IsVisible() then
            return bank:IsWarbandView() and Enum.BankType.Account or Enum.BankType.Character
        end
        if BankFrame and BankFrame.GetActiveBankType then return BankFrame:GetActiveBankType() end
        return Enum.BankType.Character
    end
end
if not _G.Addon_SetBankType then _G.Addon_SetBankType = function() end end

-- Right-click deposits from the bags: into the selected tab, else the game's deposit into the selected bank
local queue, allocated, transferFrame = {}, {}, nil
local function WipeTransferState()
    wipe(queue)
    wipe(allocated)
    if transferFrame then transferFrame:UnregisterAllEvents() end
end
local function FindSlot(bags, itemID, stackOnly)
    local maxStack = C_Item.GetItemMaxStackSizeByID(itemID) or 1
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if not allocated[bag * 1000 + slot] then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if stackOnly then
                    if maxStack > 1 and info and info.itemID == itemID and info.stackCount < maxStack then return bag, slot end
                elseif not info then
                    return bag, slot
                end
            end
        end
    end
end
local function TransferTargets()
    local tab = ns.BankViewTab(win.view)
    return tab and { tab } or nil
end
function bank:GetSelectedTabBagID()
    return ns.BankViewTab(win.view)
end
function bank:DepositBankType()
    if EUI.IS_FOREVER or ns.BankViewTab(win.view) or not win.source:Live() then return nil end
    return ns.BankTypeOf(win.bankKind)
end
StaticPopupDialogs.EUI_BANK_DEPOSIT_NO_REFUND = {
    text = END_REFUND, button1 = OKAY, button2 = CANCEL,
    OnAccept = function(_, data)
        if data and bank:IsVisible() and C_Bank.CanUseBank(data.bankType) then
            C_Container.UseContainerItem(data.bag, data.slot, nil, data.bankType)
        end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true,
}
-- Holds the item on the cursor so Blizzard's click finds it locked; returns the bank type to deposit into at the click's end, or true for none
function bank:DepositInto(bag, slot)
    local bankType = self:DepositBankType()
    if not bankType then return end
    -- Blizzard's own click deposits into the bank its hidden frame has open
    if BankFrame and BankFrame.GetActiveBankType and BankFrame:GetActiveBankType() == bankType then return end
    -- A held spell, coin or item would leave Blizzard's click depositing into its own bank
    if GetCursorInfo() then ClearCursor() end
    C_Container.PickupContainerItem(bag, slot)
    if InCombatLockdown() then
        if UIErrorsFrame then UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.3, 0.3, 1.0) end
        return true
    end
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if bankType == Enum.BankType.Account and C_Item.CanBeRefunded and C_Item.CanBeRefunded(loc) then
        StaticPopup_Show("EUI_BANK_DEPOSIT_NO_REFUND", nil, nil, { bag = bag, slot = slot, bankType = bankType })
        return true
    end
    return bankType
end
local function ProcessTransfer(srcBag, srcSlot)
    local loc = ItemLocation:CreateFromBagAndSlot(srcBag, srcSlot)
    if not C_Item.DoesItemExist(loc) then return true end
    if C_Item.IsLocked(loc) then return false end
    if not bank:IsVisible() or not win.source:Live() then return true end
    local info = C_Container.GetContainerItemInfo(srcBag, srcSlot)
    local targets = info and info.itemID and TransferTargets()
    if not targets then return true end
    local bag, slot = FindSlot(targets, info.itemID, true)
    if not bag then bag, slot = FindSlot(targets, info.itemID, false) end
    if not bag then return true end
    allocated[bag * 1000 + slot] = true
    C_Container.PickupContainerItem(srcBag, srcSlot)
    C_Container.PickupContainerItem(bag, slot)
    return true
end
local function DrainQueue()
    for key in pairs(allocated) do
        if C_Container.GetContainerItemInfo(math.floor(key / 1000), key % 1000) then allocated[key] = nil end
    end
    local remaining = {}
    for _, entry in ipairs(queue) do
        if not ProcessTransfer(entry[1], entry[2]) then remaining[#remaining + 1] = entry end
    end
    wipe(queue)
    for i, entry in ipairs(remaining) do queue[i] = entry end
    if #queue == 0 and not next(allocated) and transferFrame then transferFrame:UnregisterAllEvents() end
end
function bank:QueueTransfer(srcBag, srcSlot)
    if not transferFrame then
        transferFrame = CreateFrame("Frame")
        transferFrame:SetScript("OnEvent", DrainQueue)
    end
    transferFrame:RegisterEvent("BAG_UPDATE")
    if not ProcessTransfer(srcBag, srcSlot) then queue[#queue + 1] = { srcBag, srcSlot } end
end

local built = false
local builtHooks = {}
function ns.OnBankBuilt(fn)
    if built then fn() else builtHooks[#builtHooks + 1] = fn end
end
local function Build()
    if built then return end
    built = true
    InWindow(win, ns.BuildWindow)
    for _, fn in ipairs(builtHooks) do fn() end
end

-- While a sort runs, a window in which events kept landing re-arms (at most four times): about two paints a second
local refreshPending, refreshAgain, refreshDefers, refreshBurst = false, false, 0, false
local function FireRefresh()
    if ns.BankSorting() and refreshBurst and refreshAgain and refreshDefers < 4 then
        refreshAgain, refreshDefers = false, refreshDefers + 1
        C_Timer.After(0.1, FireRefresh)
        return
    end
    refreshBurst = refreshAgain and ns.BankSorting()
    refreshPending, refreshAgain, refreshDefers = false, false, 0
    if bank:IsVisible() then
        ns.Hold.events.bank = true
        bank:RefreshBank()
        Tabs.RefreshBankBags()
    end
end
local function ScheduleRefresh()
    if refreshPending then refreshAgain = true; return end
    refreshPending, refreshAgain, refreshDefers = true, false, 0
    C_Timer.After(0.1, FireRefresh)
end
bank.ScheduleRefresh = function() if bank:IsVisible() then ScheduleRefresh() end end
bank._refreshSoon = bank.ScheduleRefresh

local function ClearSearch()
    for _, f in ipairs({ bank, ns.Windows.bags.frame }) do
        local box = f._searchBox
        if box then
            box:SetText("")
            box:ClearFocus()
        end
    end
    ns.Windows.bags.frame.ClearSearch()
end

local function ShowWindow()
    win:ApplySpot()
    ClearSearch()
    bank:SetScale(win:Cfg("bagScale") or 1)
    bank:Show()
    bank:Raise()
    bank:RepinIconLevels()
    ns.SettleWindowPos(bank, win.spec.stateKeys.position)
    if bank._padBuilt or EUI.PadInUse() then
        local on = EUI.PadInUse()
        bank._padBuilt = true
        if bank._scrollTrack then bank._scrollTrack.PadSync(on) end
        ns.PadSidebarSync(bank._sidebarHdr, bank._sidebarSF, bank._sidebarChild, win.spec.stateKeys.sidebarCollapsed, on)
    end
end

-- Shows the bank window on a character's saved bank, away from a banker too.
function ns.ShowOfflineBank(charKey)
    Build()
    win:SetSource(ns.OfflineSource(charKey or ns.Offline.CurrentKey(), "bank"))
    if not bank:IsShown() then ShowWindow() end
    bank:RefreshBank()
end

-- The bank's open view lost its row: it shows the view it opens on
function ns.BankViewsChanged()
    if win and not ns.BankViewTab(win.view) and not Tabs.ViewRowShown(win, win.view) then
        SelectView(win, DefaultView())
    end
end

function ns.BankIconAvailable()
    local offline = ns.Offline
    return win.atBanker == true or (offline.Enabled() and offline.CurrentKey() ~= nil)
end

local function SyncBankIcon()
    local bags = ns.Windows.bags.frame
    if bags._bankBtn then bags:SyncHeaderIcons() end
end

-- Bank contents can arrive a frame after BANKFRAME_OPENED: discover and paint again then.
local function AfterOpen(self)
    self:SetScript("OnUpdate", nil)
    if not bank:IsVisible() then return end
    for _, src in pairs(sources) do src:Discover() end
    bank:RefreshBank()
    Tabs.RefreshBankBags()
    bank:UpdateFooterGold()
    EUI.GetGoldLedger().RecordWarband()
end

local OpenBank
local function DeferredOpen()
    if win.openPending then OpenBank() end
end
function OpenBank()
    -- In combat only a switch from saved data waits: SetSource cannot go live there
    if InCombatLockdown() and not win.source:Live() then
        win.openPending = true
        local key = (bank:IsShown() and not win.source:Live()) and "bags_bank_live" or "bankOpen"
        ns.CombatQueue.Defer(key, DeferredOpen)
        return
    end
    win.openPending = false
    Build()
    if not win.source:Live() then
        win:SetSource(sources.char)
        win.opened = false
    end
    win.warbandOnly = C_PlayerInteractionManager
        and C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.AccountBanker) or false
    for _, src in pairs(sources) do src:Discover() end
    local kind = OpenKind(win)
    if kind ~= win.bankKind or not win.opened then
        win.opened = true
        win.bankKind = kind
        sources.char.only, sources.warband.only = nil, nil
        SelectView(win, DefaultView())
    end
    ShowWindow()
    local bags = ns.Windows.bags.frame
    if not bags:IsVisible() and ns.BagAutoWindowOn("bagAutoOpenWindows", "bank") then
        I.ApplyBagScale()
        bags:Show()
        bags:RefreshInventory()
        win.autoOpenedBags = true
    else
        win.autoOpenedBags = false
        if bags:IsVisible() then bags:RefreshInventory() end
    end
    if EUI.RaiseEscapeClose then EUI.RaiseEscapeClose(bank, bags) end
    bank:RefreshBank()
    if not win.openPoller then win.openPoller = CreateFrame("Frame") end
    win.openPoller:SetScript("OnUpdate", AfterOpen)
end

function ns.ShowLiveBank() OpenBank() end

function ns.ToggleBankWindow()
    if bank:IsShown() then
        bank:Hide()
    elseif not win.atBanker and ns.BankIconAvailable() then
        ns.ShowOfflineBank()
    end
end

-- The bank window again after its sync changed: oldScale rescales it, else it keeps its spot
function ns.ApplyBankWindow(oldScale)
    if oldScale then ns.RescaleBank(oldScale) else ns.ReapplyBankSpot() end
    ns.ApplyWindowBackground(bank.bg, bank.bgOverlay, win)
    if bank.SyncHeaderIcons then bank:SyncHeaderIcons() end
    ns.WindowCornerChanged()
    ns.RefreshOpenBank()
    if ns.RepaintVisibility then ns.RepaintVisibility() end
end

function ns.SetBankSectionSynced(section, on)
    local oldScale = ns.BankScale()
    ns.SetBankSynced(section, on)
    ns.AllowShrink(win)
    ns.ApplyBankWindow(oldScale)
end

local function CloseBank()
    win.openPending = false
    win.warbandOnly = false
    win.tsmBankType = nil
    WipeTransferState()
    if not built then return end
    ClearSearch()
    bank:Hide()
    local bags = ns.Windows.bags.frame
    if win.autoOpenedBags and bags:IsVisible() and ns.BagAutoWindowOn("bagAutoCloseWindows", "bank") then
        bags:Hide()
    end
    win.autoOpenedBags = false
end

local function DiscoverAll()
    local n = 0
    for _, src in pairs(win.sources) do n = n + #src:Discover() end
    return n
end

local tabPoller
local function PollTabs(prevCount)
    if not tabPoller then
        tabPoller = CreateFrame("Frame")
        tabPoller:Hide()
        tabPoller:SetScript("OnUpdate", function(self)
            self.attempts = self.attempts + 1
            if self.attempts % 6 ~= 0 then return end
            if not bank:IsVisible() or self.attempts > 300 then self:Hide(); return end
            if DiscoverAll() ~= self.prevCount then
                self:Hide()
                bank:RefreshBank()
            end
        end)
    end
    tabPoller.attempts, tabPoller.prevCount = 0, prevCount
    tabPoller:Show()
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED",
    "BANK_TABS_CHANGED", "BANK_TAB_SETTINGS_UPDATED", "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", "SKILL_LINES_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
if EUI.IS_FOREVER then events:RegisterEvent("BAG_CONTAINER_UPDATE") end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "BANKFRAME_OPENED" then
        if ns.PadUIStandDown() then return end
        win.atBanker = true
        OpenBank()
        SyncBankIcon()
    elseif event == "BANKFRAME_CLOSED" then
        if ns.PadUIStandDown() then return end
        win.atBanker = false
        CloseBank()
        SyncBankIcon()
    elseif not bank:IsVisible() then
        return
    elseif event == "BANK_TABS_CHANGED" or event == "BANK_TAB_SETTINGS_UPDATED" then
        local prev = 0
        for _, src in pairs(win.sources) do prev = prev + #src:Tabs() end
        local now = DiscoverAll()
        ScheduleRefresh()
        if event == "BANK_TABS_CHANGED" and now == prev then PollTabs(prev) end
    elseif event == "BAG_CONTAINER_UPDATE" then
        local tab = ns.BankViewTab(win.view)
        win.source:Discover()
        if tab and not win.source:Tab(tab) then SelectView(win, DefaultView()) end
        ScheduleRefresh()
    else
        if event == "BAG_UPDATE" and type(arg1) == "number" and arg1 >= 0 and arg1 <= 5 then return end
        ScheduleRefresh()
    end
end)

ns.Windows.bags.frame:HookScript("OnHide", function(self)
    if not self:IsShown() then win.autoOpenedBags = false end
end)

do
    local hiddenParent = CreateFrame("Frame")
    hiddenParent:Hide()
    if BankFrame then BankFrame:SetParent(hiddenParent) end
end

bank:SetScript("OnHide", function()
    bank._compactCols, bank._compactW = nil, nil
    -- A hidden UI (Alt-Z) is not a close: the size stays
    if not bank:IsShown() then
        bank:ResetLayoutWidths()
        win.autoColumns = nil
    end
    ns.Hold.Release("bank")
    local dlg = _G.EUI_BankFrame_TabSettingsMenu
    if dlg then dlg:Hide() end
    if C_Bank and win.atBanker then C_Bank.CloseBankFrame() end
    -- Back on live data while hidden: a live open in combat could not switch from saved data
    if not bank:IsShown() and not win.source:Live() then
        win:SetSource(sources.char)
        win.opened = false
    end
    local bags = ns.Windows.bags.frame
    if bags:IsVisible() then bags:RefreshInventory() end
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if EUI.IS_FOREVER and BankFrame and ns.PadUIStandDown() then BankFrame:SetParent(UIParent) end
    if EUI.RegisterEscapeClose then EUI.RegisterEscapeClose(bank, { arrive = true, closeAtOnce = true, cursorFirst = true }) end
    Tabs.BagDrop(win)
    -- Of the bags and bank, Escape closes the one opened or clicked last first
    if EUI.RaiseEscapeClose then
        local bagsF = ns.Windows.bags.frame
        local function Raise(f) EUI.RaiseEscapeClose(f, f == bank and bagsF or bank) end
        local function Clicked()
            local onBank, onBags = bank:IsMouseOver(), bagsF:IsShown() and bagsF:IsMouseOver()
            if not (onBank and onBags) then return onBank and bank or onBags and bagsF or nil end
            local foci = GetMouseFoci and GetMouseFoci()
            local o = foci and foci[1]
            while o do
                if o == bank or o == bagsF then return o end
                o = o.GetParent and o:GetParent()
            end
            return bagsF:GetFrameLevel() > bank:GetFrameLevel() and bagsF or bank
        end
        local clicks = CreateFrame("Frame")
        clicks:SetScript("OnEvent", function()
            local f = Clicked()
            if f then Raise(f) end
        end)
        -- A hide while still IsShown is UIParent hiding (Alt-Z); its show back is not an open.
        local parentHid = {}
        local function Shown(f)
            if parentHid[f] then parentHid[f] = nil; return end
            Raise(f)
        end
        local function Hidden(f) parentHid[f] = f:IsShown() or nil end
        -- A window closed while the UI was hidden never showed back: its flag goes once the UI is back
        UIParent:HookScript("OnShow", function()
            C_Timer.After(0, function()
                wipe(parentHid)
                if not bank:IsShown() then clicks:UnregisterAllEvents() end
            end)
        end)
        bagsF:HookScript("OnShow", Shown)
        bagsF:HookScript("OnHide", Hidden)
        bank:HookScript("OnShow", function(f)
            Shown(f)
            pcall(clicks.RegisterEvent, clicks, "GLOBAL_MOUSE_DOWN")
        end)
        bank:HookScript("OnHide", function(f)
            Hidden(f)
            if not f:IsShown() then clicks:UnregisterAllEvents() end
        end)
    end

    local dressUp = _G.DressUpFrame
    if dressUp then
        local moving = false
        local function ShiftDressUp()
            if not bank:IsVisible() or InCombatLockdown() then return end
            moving = true
            dressUp:ClearAllPoints()
            dressUp:SetPoint("TOPLEFT", bank, "TOPRIGHT", 4, 0)
            moving = false
        end
        dressUp:HookScript("OnShow", ShiftDressUp)
        hooksecurefunc(dressUp, "SetPoint", function() if not moving then ShiftDressUp() end end)
        bank:HookScript("OnShow", function() if dressUp:IsVisible() then ShiftDressUp() end end)
    end
end)

I.broken = false
