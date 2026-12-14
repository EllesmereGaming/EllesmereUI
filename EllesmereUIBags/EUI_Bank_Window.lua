if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_Window.lua: the bank window, the bag window on the bank source, and its events.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local BP = I.BP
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
    local view = ns.BankDefaultsToAll() and "all" or "tabs"
    if win.warbandOnly then view = "w:" .. view end
    return view
end

local function SelectView(w, view)
    local src = w.sources[ns.BankViewKind(view)]
    src.only = ns.BankViewTab(view)
    w.source, w.view = src, view
    w.sel, w.group = Tabs.ViewSel(view), nil
end

local BANK_ICON = "Interface\\Icons\\INV_Misc_Bag_10_Blue"
local function CountText(w)
    local list = {}
    local family = EllesmereUI.IS_FOREVER and w.source:Live()
    for _, kind in ipairs({ "char", "warband" }) do
        local src = w.sources[kind]
        if src and not (w.warbandOnly and kind == "char") then
            for _, t in ipairs(src:Tabs()) do
                local fam = family and select(2, C_Container.GetContainerNumFreeSlots(t.bagID))
                local e
                if fam and fam ~= 0 then
                    local icon, name = ns.EquippedBagLook(t.bagID)
                    e = ns.CapacityEntry(list, "family" .. fam, icon or ns.BAG_ICON, name or t.name)
                elseif kind == "char" then
                    e = ns.CapacityEntry(list, kind, BANK_ICON, EllesmereUI.L("Bank"))
                else
                    e = ns.CapacityEntry(list, kind, t.icon or BANK_ICON, EllesmereUI.L("Warband Bank"))
                end
                e.total = e.total + t.numSlots
                for slot = 1, t.numSlots do
                    if src:Info(t.bagID, slot) then e.used = e.used + 1 end
                end
            end
        end
    end
    return list
end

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
    key = "bank", frameName = "EUI_BankFrame", source = sources.char, views = ns.BankViews(),
    stateKeys = {
        position = "bankPosition", columns = "bankColumns", height = "bankHeight",
        listWidth = "bankListWidth", sidebarCollapsed = "bankSidebarCollapsed",
        locked = "bankWindowLocked", defaultView = "bankDefaultView",
    },
    cfg = ns.BankGet, setCfg = ns.BankSet,
    splitTargets = function(bag) return bank:GetSplitTargetBags(bag) end,
    defaultColumns = 14, fixedHeight = 500,
    -- A bank holds years of gear: its expansion ID wins over the bags' ilvl-180 Midnight rule.
    midnightByIlvl = false,
    foreverFit = false,
    defaultPoint = { "TOPLEFT", "TOPLEFT", 15, -100 },
    title = function() return EllesmereUI.L("Bank") end,
    sidebarTitle = function() return EllesmereUI.L("Tabs") end,
    searchName = "EUI_BankSearchBox",
    portrait = "Interface\\Icons\\INV_Misc_Coin_01",
    bagsWindow = function() return Tabs.BagsWindow(win) end,
    buildFooter = function(frame, footer) ns.BuildBankFooter(frame, footer) end,
    footerInset = function(px)
        local wg = bank._warbandGoldText
        if not wg then return end
        wg:ClearAllPoints()
        local footer = wg:GetParent()
        if footer._coinBox then wg:SetPoint("RIGHT", footer._coinBox, "RIGHT", -(5 + px), 0)
        else wg:SetPoint("RIGHT", footer, "RIGHT", -(8 + px), 0) end
    end,
    sidebarViews = Tabs.SidebarViews,
    sidebarExtras = Tabs.SidebarExtras,
    hideRows = { key = "bankHideTabsInSidebar", label = function() return EllesmereUI.L("Bank Tabs") end },
    sidebarPainted = Tabs.SidebarPainted,
    selectView = SelectView,
    tabMenu = function(w, bagID) if w.source:Live() then Tabs.OpenSettings(w, bagID) end end,
    openView = function(w) SelectView(w, DefaultView()) end,
    itemCount = CountText,
    sizeSource = function(w) return w.sources[w.warbandOnly and "warband" or "char"] end,
    beforeRefresh = function(w)
        SyncTSM()
        if not w.source:Live() then
            w.source:Discover()
            Tabs.UpdateBaseTabPrompt(w, false)
            Tabs.UpdateEmptyState(w, not w.source:Has())
            return false
        end
        Tabs.UpdateEmptyState(w, false)
        if #w.source:Discover() > 0 then
            Tabs.UpdateBaseTabPrompt(w, false)
            return false
        end
        Tabs.UpdateBaseTabPrompt(w, true)
        bank:UpdateDepositButton(false, true)
        return false
    end,
    afterRefresh = function(w)
        local live = w.source:Live()
        bank:UpdateDepositButton(w.source.bankKind == "warband", not live or #w.source:Tabs() == 0, not live)
        bank:UpdateFooterGold()
        if bank._poolShort or bank._refreshPendingCombat then
            bank._poolShort, bank._refreshPendingCombat = nil, nil
            ns.CombatQueue.Defer("bankRetry", RetryRefresh)
        end
    end,
    onSlotMetrics = function() Tabs.RefreshBankBags() end,
    setSource = function(w, src)
        if not src:Live() then Tabs.HideBankBags() end
        if src:Live() then
            w.sources = sources
        else
            w.sources = { char = src, warband = ns.OfflineSource(src.charKey, "warband") }
            w.warbandOnly = false
        end
        for _, s in pairs(w.sources) do s:Discover() end
        SelectView(w, DefaultView())
    end,
})
win.sources = sources
SelectView(win, "tabs")

ns.ShareWindowMethods(ns.Windows.bags, win)
local refresh = bank.RefreshInventory
bank.RefreshBank = refresh
bank.RefreshInventory = function(...) return bank.RefreshBank(...) end

function ns.GetSelectedTabBagID()
    return ns.BankViewTab(win.view)
end
function bank:GetSelectedTabBagID() return ns.BankViewTab(win.view) end
function bank:IsWarbandView() return ns.BankViewKind(win.view) == "warband" end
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

-- Right-click deposits from the bags: into the selected tab, or any warband tab in a warband view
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
    if tab then return { tab } end
    if ns.BankViewKind(win.view) ~= "warband" then return nil end
    local ids = {}
    for i, t in ipairs(sources.warband:Tabs()) do ids[i] = t.bagID end
    return ids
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

local refreshPending = false
local function FireRefresh()
    refreshPending = false
    if bank:IsVisible() then
        ns.Hold.events.bank = true
        bank:RefreshBank()
        Tabs.RefreshBankBags()
    end
end
local function ScheduleRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.1, FireRefresh)
end
bank.ScheduleRefresh = function() if bank:IsVisible() then ScheduleRefresh() end end
bank._refreshSoon = bank.ScheduleRefresh

local function ClearSearch()
    local box = bank._searchBox
    if box then
        box:SetText("")
        box:ClearFocus()
    end
    ns.Windows.bags.frame.ClearSearch()
end

local function ShowWindow()
    bank:ClearAllPoints()
    local pos = BP().bankPosition
    if pos then bank:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
    else bank:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -100) end
    ClearSearch()
    bank:SetScale(win:Cfg("bagScale") or 1)
    bank:Show()
    bank:Raise()
    bank:RepinIconLevels()
    ns.SettleWindowPos(bank, "bankPosition")
    if bank._padBuilt or EUI.PadInUse() then
        local on = EUI.PadInUse()
        bank._padBuilt = true
        if bank._scrollTrack then bank._scrollTrack.PadSync(on) end
        ns.PadSidebarSync(bank._sidebarHdr, bank._sidebarSF, bank._sidebarChild, win.spec.stateKeys.sidebarCollapsed, on)
    end
end

-- Shows the bank window on a character's saved bank, away from a banker too.
function ns.ShowOfflineBank(charKey)
    if InCombatLockdown() then
        ns.CombatQueue.Defer("bankOfflineShow", function() ns.ShowOfflineBank(charKey) end)
        return
    end
    Build()
    win:SetSource(ns.OfflineSource(charKey or ns.Offline.CurrentKey(), "bank"))
    if not bank:IsShown() then ShowWindow() end
    bank:RefreshBank()
end

function ns.BankIconAvailable()
    local offline = ns.Offline
    return win.atBanker == true or (offline.Enabled() and offline.CurrentKey() ~= nil)
end

local function SyncBankIcon()
    local bags = ns.Windows.bags.frame
    if bags._bankBtn then bags:SyncHeaderIcons() end
end

local OpenBank
local function DeferredOpen()
    if win.openPending then OpenBank() end
end
function OpenBank()
    if InCombatLockdown() then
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
    if win.warbandOnly or not win.opened then
        win.opened = true
        SelectView(win, DefaultView())
    end
    ShowWindow()
    local bags = ns.Windows.bags.frame
    if not bags:IsVisible() and ns.BagAutoWindowOn("bagAutoOpenWindows", "bank") then
        bags:Show()
        bags:RefreshInventory()
        win.autoOpenedBags = true
    else
        win.autoOpenedBags = false
        if bags:IsVisible() then bags:RefreshInventory() end
    end
    bank:RefreshBank()
    -- Bank contents can arrive a frame after BANKFRAME_OPENED: discover and paint again then.
    if not win.openPoller then win.openPoller = CreateFrame("Frame") end
    win.openPoller:SetScript("OnUpdate", function(self)
        self:SetScript("OnUpdate", nil)
        if not bank:IsVisible() then return end
        for _, src in pairs(sources) do src:Discover() end
        bank:RefreshBank()
        Tabs.RefreshBankBags()
        bank:UpdateFooterGold()
        EUI.GetGoldLedger().RecordWarband()
    end)
end

function ns.ShowLiveBank() OpenBank() end

function ns.ToggleBankWindow()
    if bank:IsShown() then
        bank:Hide()
    elseif not win.atBanker and ns.BankIconAvailable() then
        ns.ShowOfflineBank()
    end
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

local tabPoller
local function PollTabs(prevCount)
    if not tabPoller then
        tabPoller = CreateFrame("Frame")
        tabPoller:Hide()
        tabPoller:SetScript("OnUpdate", function(self)
            self.attempts = self.attempts + 1
            if self.attempts % 6 ~= 0 then return end
            if not bank:IsVisible() or self.attempts > 300 then self:Hide(); return end
            if #win.source:Discover() ~= self.prevCount then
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
        local prev = #win.source:Tabs()
        win.source:Discover()
        ScheduleRefresh()
        if event == "BANK_TABS_CHANGED" and #win.source:Tabs() == prev then PollTabs(prev) end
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
    ns.Hold.Release("bank")
    local dlg = _G.EUI_BankFrame_TabSettingsMenu
    if dlg then dlg:Hide() end
    if C_Bank then C_Bank.CloseBankFrame() end
    local bags = ns.Windows.bags.frame
    if bags:IsVisible() then bags:RefreshInventory() end
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if EUI.IS_FOREVER and BankFrame and ns.PadUIStandDown() then BankFrame:SetParent(UIParent) end
    if EUI.RegisterEscapeClose then EUI.RegisterEscapeClose(bank, { arrive = true, closeAtOnce = true }) end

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
