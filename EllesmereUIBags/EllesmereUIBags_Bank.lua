if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Bank.lua
--  Bank UI module - opens when interacting with a banker NPC
--  Visually matches the Bags module with sidebar, search, and sorting
--
--  The bank lays out through the bags' own code
--  (EllesmereUIBags_BankWindow.lua): this file keeps the frame, header,
--  footer, deposits, transfers, tab settings and WoW Forever's bank bag slots,
--  and hands that window what it reuses (ns._bank). RefreshBank is that
--  window's refresh.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local ns = select(2, ...)  -- helpers shared with EllesmereUIBags.lua and the EUI_Bags_*.lua files (loaded first)
-- Profile access helper (DB created in EUI_Bags_Options.lua, loaded first per TOC)
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

-- The bank has no MultiBank view, so both the OneBag and MultiBag default
-- types open the bank to its consolidated OneBank/OneWarbank view; only the
-- "all" default opens the categorized All-Tabs view. Resolver lives in the
-- main bags file (EUI._GetBagDefaultType) and honors the legacy boolean.
local function BankDefaultsToOne()
    if not EUI._GetBagDefaultType then return false end
    return EUI._GetBagDefaultType() ~= "all"
end

-------------------------------------------------------------------------------
--  Constants
-------------------------------------------------------------------------------
local SLOT_SIZE, SPACING = ns.SLOT_SIZE, ns.SPACING
ns.OnSlotMetrics(function(m) SLOT_SIZE, SPACING = m[1], m[2] end)
local FOOTER_H    = 32
local SIDEBAR_W   = 160
local SIDEBAR_W_COLLAPSED = 32
-- Grid columns and window height; the resize grip saves both
local function GetBankColumns() return BP().bankColumns or 14 end
local function GetBankHeight() return BP().bankHeight or 500 end
local SCROLLBAR_HIT_W = 16

-- Runtime state
local _selectedView = 0   -- 0 = All Bank Tabs, -1 = OneBank, -2 = All Warbank, -3 = OneWarbank, >0 = tab index
local _allTabs = {}        -- populated on bank open: { bagID, name, isWarband, numSlots, icon, depositFlags }
local _warbandOnly = false -- true when opened via portable warbank (AccountBanker interaction)

-- A still-refundable item loses its refund in the warbank, so every way in asks
-- first, with Blizzard's own texts. One popup: a later question replaces it.
local _refundAsk
local function LosesRefund(loc)
    return C_Item.CanBeRefunded(loc) and C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, loc)
end
-- Any item in the bags (reagent bag included), for the button that takes them all
local function AnyLosesRefund()
    for bag = 0, 5 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
            if C_Item.DoesItemExist(loc) and LosesRefund(loc) then return true end
        end
    end
    return false
end
local function AskRefund(message, onConfirm)
    _refundAsk = EUI:ShowConfirmPopup({
        title       = "Deposit to Warbank",
        message     = message,
        confirmText = OKAY,
        cancelText  = CANCEL,
        outsidePanel = true,
        onConfirm   = onConfirm,
    })
end

local function IsWarbandBag(bag)
    for _, tab in ipairs(_allTabs) do
        if tab.bagID == bag then return tab.isWarband end
    end
end
ns.IsWarbandBag = IsWarbandBag

-- The game does not tell how much of a stack is on the cursor: noted as a part is
-- split off, until the cursor is empty again. No warbank on WoW Forever.
local _split = {}
if not EUI.IS_FOREVER then
    local watch = CreateFrame("Frame")
    watch:SetScript("OnEvent", function(self)
        if CursorHasItem() then return end
        self:UnregisterAllEvents()
        wipe(_split)
    end)
    hooksecurefunc(C_Container, "SplitContainerItem", function(bag, slot, count)
        _split.bag, _split.slot, _split.count = bag, slot, count
        watch:RegisterEvent("CURSOR_CHANGED")
    end)
end

-- How many of the stack in a slot are on the cursor when that is a part of it, else nil
-- (a split of the full count takes the whole stack).
local function HeldPart(bag, slot)
    local info = _split.bag == bag and _split.slot == slot and C_Container.GetContainerItemInfo(bag, slot)
    return info and _split.count < info.stackCount and _split.count or nil
end

-- The item that loses its refund when the held one is placed on a slot: the held one
-- on a warbank slot, or the one lying there when an item from the warbank swaps with it.
local function RefundAtStake(held, srcBag, srcSlot, destBag, destSlot)
    if IsWarbandBag(destBag) then return LosesRefund(held) and held or nil end
    -- A part of a stack never swaps.
    if not IsWarbandBag(srcBag) or HeldPart(srcBag, srcSlot) then return nil end
    local there = ItemLocation:CreateFromBagAndSlot(destBag, destSlot)
    if not C_Item.DoesItemExist(there) or not LosesRefund(there) then return nil end
    -- The same item joins a stack that has room: nothing swaps.
    local from, to = C_Container.GetContainerItemInfo(srcBag, srcSlot), C_Container.GetContainerItemInfo(destBag, destSlot)
    if from and to and from.itemID == to.itemID
        and to.stackCount < (C_Item.GetItemMaxStackSizeByID(to.itemID) or 1) then return nil end
    return there
end

-- The cursor's item is about to be placed on a bag or bank slot. True when that has to
-- ask first: the item goes back to its slot and moves once accepted. testOnly asks nothing.
-- place: any free slot will do, so once accepted this places the item, on the cursor again.
function ns.AskRefundDrop(destBag, destSlot, testOnly, place)
    local held = C_Cursor.GetCursorItem()
    local srcBag, srcSlot
    if held then srcBag, srcSlot = held:GetBagAndSlot() end
    local stake = srcBag and RefundAtStake(held, srcBag, srcSlot, destBag, destSlot)
    if not stake then return false end
    if testOnly then return true end
    local stakeBag, stakeSlot = stake:GetBagAndSlot()
    local guid, stakeGUID = C_Item.GetItemGUID(held), C_Item.GetItemGUID(stake)
    local part = HeldPart(srcBag, srcSlot)
    ClearCursor()
    -- nil: nothing there
    local function GUIDAt(bag, slot)
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        return C_Item.DoesItemExist(loc) and C_Item.GetItemGUID(loc) or nil
    end
    local function Still(bag, slot, itemGUID)
        return GUIDAt(bag, slot) == itemGUID and not C_Item.IsLocked(ItemLocation:CreateFromBagAndSlot(bag, slot))
    end
    local there = GUIDAt(destBag, destSlot)
    AskRefund(END_REFUND, function()
        if not (Still(srcBag, srcSlot, guid) and Still(stakeBag, stakeSlot, stakeGUID)) then return end
        -- Another item on the slot by now would come out in its place
        if not place and GUIDAt(destBag, destSlot) ~= there then return end
        if part then
            C_Container.SplitContainerItem(srcBag, srcSlot, part)
        else
            C_Container.PickupContainerItem(srcBag, srcSlot)
        end
        if not CursorHasItem() then return end
        if place then place() else C_Container.PickupContainerItem(destBag, destSlot) end
    end)
    return true
end

local function GetBankSidebarWidth()
    local collapsed = BP().bankSidebarCollapsed
    return collapsed and SIDEBAR_W_COLLAPSED or SIDEBAR_W
end

local function GetFont() return EUI.GetFontPath("bags") end
local function SetBankFont(fs, size)
    EllesmereUI.PrimeFontShadow(fs, true)
    fs:SetFont(GetFont(), size, EUI.GetFontOutlineFlag("bags"))
end
local function GetAccentRGB()
    if EUI.GetAccentColor then return EUI.GetAccentColor() end
    return 0.05, 0.82, 0.62
end
local SetInsetBorderColor = ns.SetInsetBorderColor

-------------------------------------------------------------------------------
--  Bank Tab Discovery (Midnight 12.0+ uses CharacterBankTab / AccountBankTab enums)
-------------------------------------------------------------------------------
-- Fallback icons for tabs without a user-assigned icon
local FALLBACK_ICONS = {
    5524917, 133668, 4641307, 133659, 133656, 348524, 348520,
    133660, 4549238, 5931149, 4549226, 1379173, 348523, 2023244,
}
local _usedFallbackIdx = 0
local _tabIconCache = {}  -- bagID -> icon (persists for session)

local function GetFallbackIcon(bagID)
    if _tabIconCache[bagID] then return _tabIconCache[bagID] end
    _usedFallbackIdx = _usedFallbackIdx + 1
    local icon = FALLBACK_ICONS[((_usedFallbackIdx - 1) % #FALLBACK_ICONS) + 1]
    _tabIconCache[bagID] = icon
    return icon
end

ns.BankDefaultsToOne = BankDefaultsToOne  -- the offline view orders its sidebar the same way

-- a tab's icon, or a fallback if it has none (saved tabs use it too)
function ns.BankTabIcon(bagID, icon)
    if icon and icon ~= 134400 then return icon end
    return bagID and GetFallbackIcon(bagID) or 134400
end

local CHARACTER_BANK_BAGS = {}
local WARBAND_BANK_BAGS = {}
if Enum and Enum.BagIndex then
    -- Character bank: CharacterBankTab_1 through _6 (WoW Forever has up to _9:
    -- the base bank plus its bank bag slots). Missing enum keys are skipped.
    for i = 1, 9 do
        local key = "CharacterBankTab_" .. i
        if Enum.BagIndex[key] then
            CHARACTER_BANK_BAGS[#CHARACTER_BANK_BAGS + 1] = Enum.BagIndex[key]
        end
    end
    -- Warband bank: AccountBankTab_1 through _9 (Blizzard's own bank range);
    -- only the tabs C_Bank reports as bought, with slots, are shown.
    for i = 1, 9 do
        local key = "AccountBankTab_" .. i
        if Enum.BagIndex[key] then
            WARBAND_BANK_BAGS[#WARBAND_BANK_BAGS + 1] = Enum.BagIndex[key]
        end
    end
end

local function GetCharacterBankTabs()
    local tabs = {}
    -- Use C_Bank.FetchPurchasedBankTabData for tab metadata (name, icon)
    local tabData
    if C_Bank and C_Bank.FetchPurchasedBankTabData and Enum.BankType then
        tabData = C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character)
    end
    if tabData then
        for i, td in ipairs(tabData) do
            local bagID = CHARACTER_BANK_BAGS[i]
            if bagID then
                local numSlots = C_Container.GetContainerNumSlots(bagID)
                if numSlots > 0 then
                    local icon = td.icon
                    if not icon or icon == 134400 then icon = GetFallbackIcon(bagID) end
                    tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = td.name or EllesmereUI.Lf("Bank Tab %1$d", i), icon = icon, depositFlags = td.depositFlags or 0 }
                end
            end
        end
    else
        for i, bagID in ipairs(CHARACTER_BANK_BAGS) do
            local numSlots = C_Container.GetContainerNumSlots(bagID)
            if numSlots > 0 then
                tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EllesmereUI.Lf("Bank Tab %1$d", #tabs + 1), icon = GetFallbackIcon(bagID), depositFlags = 0 }
            end
        end
    end
    return tabs
end

local function GetWarbandBankTabs()
    local tabs = {}
    -- Check if warband bank is locked
    if C_Bank and C_Bank.FetchBankLockedReason and Enum.BankType then
        if C_Bank.FetchBankLockedReason(Enum.BankType.Account) ~= nil then
            return tabs
        end
    end
    local tabData
    if C_Bank and C_Bank.FetchPurchasedBankTabData and Enum.BankType then
        tabData = C_Bank.FetchPurchasedBankTabData(Enum.BankType.Account)
    end
    if tabData then
        for i, td in ipairs(tabData) do
            local bagID = WARBAND_BANK_BAGS[i]
            if bagID then
                local numSlots = C_Container.GetContainerNumSlots(bagID)
                if numSlots > 0 then
                    local name = td.name or EllesmereUI.Lf("Tab %1$d", i)
                    local icon = td.icon
                    if not icon or icon == 134400 then icon = GetFallbackIcon(bagID) end
                    tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EllesmereUI.L("Warbank") .. " " .. name, shortName = name, icon = icon, depositFlags = td.depositFlags or 0 }
                end
            end
        end
    else
        for i, bagID in ipairs(WARBAND_BANK_BAGS) do
            local numSlots = C_Container.GetContainerNumSlots(bagID)
            if numSlots > 0 then
                tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EllesmereUI.L("Warbank") .. " " .. EllesmereUI.Lf("Tab %1$d", #tabs + 1), icon = GetFallbackIcon(bagID), depositFlags = 0 }
            end
        end
    end
    return tabs
end

-------------------------------------------------------------------------------
--  Main Frame
-------------------------------------------------------------------------------
local EUI_Bank = CreateFrame("Frame", "EUI_BankFrame", UIParent)
EUI_Bank:SetToplevel(true)
do
    local strata = ns.BagFrameStrata()
    EUI_Bank:SetFrameStrata(strata)
    EUI_Bank:SetFrameLevel(strata == "HIGH" and 50 or 1)
end
EUI_Bank:EnableMouse(true)
EUI_Bank:SetMovable(true)
EUI_Bank:SetClampedToScreen(true)
EUI_Bank:Hide()

-- Background: atlas matching bags module (full alpha, covers entire window)
local bgAtlas = EUI_Bank:CreateTexture(nil, "BACKGROUND")
bgAtlas:SetAllPoints()
bgAtlas:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
local bgOverlay = EUI_Bank:CreateTexture(nil, "BACKGROUND", nil, 1)
bgOverlay:SetAllPoints()
bgOverlay:SetColorTexture(0, 0, 0, 0.25)
EUI_Bank._bg, EUI_Bank._bgOverlay = bgAtlas, bgOverlay  -- background color/opacity
EUI_Bank._flatBorder = EUI.MakeBorder(EUI_Bank, 1, 1, 1, 0.15, EUI.PP)._frame

-------------------------------------------------------------------------------
--  Header
-------------------------------------------------------------------------------
local header = CreateFrame("Frame", nil, EUI_Bank)
header:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", 0, 0)
header:SetPoint("TOPRIGHT", EUI_Bank, "TOPRIGHT", 0, 0)
header:SetHeight(35)
local hdrBg = header:CreateTexture(nil, "BACKGROUND", nil, 1)
hdrBg:SetAllPoints(); hdrBg:SetColorTexture(0, 0, 0, 0.5)

local title = header:CreateFontString(nil, "OVERLAY")
SetBankFont(title, 13)
title:SetPoint("LEFT", header, "LEFT", 8, 0)
title:SetTextColor(1, 1, 1)
title:SetText(EllesmereUI.L("Bank"))
EUI_Bank._headerTitle = title  -- the alt button sits next to this

local itemCount = header:CreateFontString(nil, "OVERLAY")
SetBankFont(itemCount, 11)
itemCount:SetPoint("LEFT", title, "RIGHT", 8, 0)
itemCount:SetTextColor(0.6, 0.6, 0.6)
EUI_Bank._headerItemCount = itemCount

-- Search box
local bankSearch = CreateFrame("EditBox", "EUI_BankSearchBox", header)
bankSearch:SetSize(160, 22)
bankSearch:SetPoint("RIGHT", header, "RIGHT", -35, 0)
bankSearch:SetFont(GetFont(), 12, "")
bankSearch:SetAutoFocus(false)
bankSearch:SetTextInsets(5, 26, 0, 0)
local searchBg = bankSearch:CreateTexture(nil, "BACKGROUND")
searchBg:SetAllPoints()
searchBg:SetColorTexture(0.02, 0.02, 0.02, 1)
if EUI and EUI.PanelPP then EUI.PanelPP.CreateBorder(bankSearch, 0.25, 0.25, 0.25, 1, 1, "OVERLAY", 7) end

local searchPlaceholder = bankSearch:CreateFontString(nil, "OVERLAY")
SetBankFont(searchPlaceholder, 11)
searchPlaceholder:SetPoint("LEFT", bankSearch, "LEFT", 5, 0)
searchPlaceholder:SetText(EllesmereUI.L("Search..."))
searchPlaceholder:SetTextColor(0.4, 0.4, 0.4)
EUI_Bank._searchBox = bankSearch

-- Search clear button
local searchClear = CreateFrame("Button", nil, bankSearch)
searchClear:SetSize(22, 22)
searchClear:SetPoint("RIGHT", bankSearch, "RIGHT", 0, 0)
searchClear.tex = searchClear:CreateFontString(nil, "OVERLAY")
SetBankFont(searchClear.tex, 14)
searchClear.tex:SetText("x")
searchClear.tex:SetPoint("CENTER", 0, 1)
searchClear.tex:SetTextColor(0.8, 0.8, 0.8)
searchClear:Hide()
searchClear:SetScript("OnClick", function()
    bankSearch:SetText("")
    bankSearch:ClearFocus()
    EUI_Bags.ClearSearch()
end)

bankSearch:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
end)
bankSearch:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
    EUI_Bags.ClearSearch()
end)
-- Both windows repaint when the game reports the search (EUI_Bags.SetSearchText).
local bankSearchChanged = EUI_Bags.WatchSearchBox(bankSearch, EUI_Bags.SetSearchText)
bankSearch:SetScript("OnTextChanged", function(self, userInput)
    local text = self:GetText()
    searchPlaceholder:SetShown(text == "")
    searchClear:SetShown(text ~= "")
    bankSearchChanged(userInput)
end)

-- Sort button
local sortBtn = CreateFrame("Button", nil, header)
sortBtn:SetSize(24, 24)
sortBtn:SetPoint("RIGHT", bankSearch, "LEFT", -13, 0)
sortBtn.icon = sortBtn:CreateTexture(nil, "OVERLAY")
sortBtn.icon:SetAllPoints()
sortBtn.icon:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\clean-up.png")
sortBtn.icon:SetAlpha(0.9)

local bankSortLocked = false
local function LockBankSort()
    bankSortLocked = true
    sortBtn:EnableMouse(false)
    sortBtn.icon:SetAlpha(0.2)
end
local function UnlockBankSort()
    if not bankSortLocked then return end
    bankSortLocked = false
    ns.Hold.EndSort("bank")
    sortBtn:EnableMouse(true)
    sortBtn.icon:SetAlpha(0.9)
end

sortBtn:SetScript("OnEnter", function(self)
    self.icon:SetAlpha(1)
    EUI.ShowWidgetTooltip(self, "Sort Items")
end)
sortBtn:SetScript("OnLeave", function(self)
    self.icon:SetAlpha(0.9)
    EUI.HideWidgetTooltip()
end)
sortBtn:SetScript("OnClick", function()
    if bankSortLocked then return end
    PlaySound(SOUNDKIT.UI_BAG_SORTING_01)
    LockBankSort()
    -- A held layout ends at once (no gaps); no hold until UnlockBankSort
    if ns.Hold.BeginSort("bank") then EUI_Bank:RefreshBank() end
    -- Bank cleanup is Blizzard's, and it reads the same fill-direction setting
    -- the bags module's MultiBag sort uses. Right-to-left starts at the first
    -- container (our top); clearing it packs items into the last slots instead.
    -- Written only while Sort to Bottom is on, so an untouched setup keeps the
    -- player's own cleanup direction.
    if BP().bagSortToBottom and C_Container.SetSortBagsRightToLeft then
        C_Container.SetSortBagsRightToLeft(false)
    end
    if EUI_Bank:IsWarbandView() then
        C_Container.SortBank(Enum.BankType.Account)
    else
        C_Container.SortBank(Enum.BankType.Character)
    end
    C_Timer.After(3, UnlockBankSort)
end)

-- Close button (created after search/sort so it renders on top)
local close = CreateFrame("Button", nil, header)
EUI_Bank._closeBtn = close  -- Junk Marker mode lets a click on it through
close:SetSize(12, 12)
close:SetPoint("RIGHT", header, "RIGHT", -9, 0)
close.icon = close:CreateTexture(nil, "OVERLAY")
close.icon:SetAllPoints()
close.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
close.icon:SetAlpha(0.7)
close:SetScript("OnEnter", function() close.icon:SetAlpha(0.9) end)
close:SetScript("OnLeave", function() close.icon:SetAlpha(0.7) end)
close:SetScript("OnClick", function()
    EUI_Bank:Hide()
end)

-- Header bottom-edge separator (1px physical pixel)
do
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local hdrSep = header:CreateTexture(nil, "ARTWORK")
    hdrSep:SetHeight(px)
    hdrSep:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    hdrSep:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    hdrSep:SetColorTexture(0.15, 0.15, 0.15, 1)
    header.separator = hdrSep
end

-------------------------------------------------------------------------------
--  Bank bag slots (WoW Forever)
--  Forever's character bank tabs are bag slots: a bought tab holds nothing
--  until a bag is placed in it (Blizzard's Camelot BankFrame bag buttons).
-------------------------------------------------------------------------------
local RefreshBankBags
local bankBagsWindow
if EUI.IS_FOREVER then
    local BANK_BAG_SLOTS = Enum.BagIndex.Characterbanktab

    local bagsWin = CreateFrame("Frame", nil, EUI_Bank)
    bankBagsWindow = bagsWin
    bagsWin:Hide()
    bagsWin:SetFrameLevel(EUI_Bank:GetFrameLevel() + 20)
    bagsWin:EnableMouse(true)
    bagsWin:SetClampedToScreen(true)
    local winBg = bagsWin:CreateTexture(nil, "BACKGROUND")
    winBg:SetAllPoints()
    winBg:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    EUI.PanelPP.CreateBorder(bagsWin, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)

    local bagsBtn = CreateFrame("Button", nil, header)
    EUI_Bank._bagsBtn = bagsBtn
    bagsBtn:SetSize(24, 24)
    bagsBtn:SetPoint("RIGHT", sortBtn, "LEFT", -6, 0)
    bagsBtn.icon = bagsBtn:CreateTexture(nil, "ARTWORK")
    bagsBtn.icon:SetAllPoints()
    bagsBtn.icon:SetAtlas("bag-main")
    bagsBtn.icon:SetAlpha(0.9)
    bagsWin:SetPoint("BOTTOMRIGHT", bagsBtn, "TOPRIGHT", 0, 2)

    bagsBtn:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        if not bagsWin:IsShown() then EUI.ShowWidgetTooltip(self, "Show Bags") end
    end)
    bagsBtn:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)
    bagsBtn:SetScript("OnClick", function()
        if bagsWin:IsShown() then
            bagsWin:Hide()
        else
            EUI.HideWidgetTooltip()
            bagsWin:Show()
        end
    end)

    local function PickupBag(self)
        if self.bought then C_Container.PickupContainerItem(BANK_BAG_SLOTS, self.bagSlot) end
    end

    local slots = {}
    local function GetOrCreateBagSlot(idx)
        if slots[idx] then return slots[idx] end
        local btn = CreateFrame("Button", nil, bagsWin)
        ns.SizeSlot(btn)
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn:RegisterForDrag("LeftButton")
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        btn.Count = btn:CreateFontString(nil, "OVERLAY")
        EllesmereUI.ApplyIconTextFont(btn.Count, GetFont(), BP().bagCountFontSize or 11, "bags")
        btn.Count:SetPoint("BOTTOMRIGHT", -2, 2)
        btn.Count:SetTextColor(1, 1, 1)
        ns.CreateInsetBorder(btn, true)
        btn:SetScript("OnClick", PickupBag)
        btn:SetScript("OnDragStart", PickupBag)
        btn:SetScript("OnReceiveDrag", PickupBag)
        btn:SetScript("OnEnter", function(self)
            SetInsetBorderColor(self, 1, 1, 1, 1)
            if self.hasBag then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetBagItem(BANK_BAG_SLOTS, self.bagSlot)
                GameTooltip:Show()
            else
                EUI.ShowWidgetTooltip(self, self.bought and BANK_BAG or BANK_BAG_PURCHASE)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            SetInsetBorderColor(self, self._bdrR, self._bdrG, self._bdrB, 1)
            GameTooltip:Hide()
            EUI.HideWidgetTooltip()
        end)
        slots[idx] = btn
        return btn
    end

    -- Buying a bag slot buys the next character tab, and PurchaseBankTab is
    -- protected: Blizzard's own purchase button, laid over the next slot, takes
    -- the click and its confirmation does the buying.
    local buyBtn
    -- The next slot's price, and whether the player can pay it.
    local function NextSlotCost()
        local data = C_Bank.CanPurchaseBankTab(Enum.BankType.Character)
            and C_Bank.FetchNextPurchasableBankTabData(Enum.BankType.Character)
        if not data then return nil end
        return data.tabCost, data.canAfford
    end
    local function PlaceBuyButton(slot)
        if not slot or not NextSlotCost() then
            if buyBtn then buyBtn:Hide() end
            return
        end
        if not buyBtn then
            buyBtn = CreateFrame("Button", nil, bagsWin, "BankPanelPurchaseButtonScriptTemplate")
            buyBtn:SetAttribute("overrideBankType", Enum.BankType.Character)
            buyBtn:SetScript("OnEnter", function(self)
                local s = self._slot
                if not s then return end
                SetInsetBorderColor(s, 1, 1, 1, 1)
                local cost, canAfford = NextSlotCost()
                local text = BANK_BAG_PURCHASE
                if cost then
                    -- Red when the player cannot pay it, as Blizzard's bank shows its cost.
                    local money = GetMoneyString(cost, true)
                    if canAfford == false then money = EUI.COLOR_CODES.BAD .. money .. "|r" end
                    text = text .. "\n" .. money
                end
                EUI.ShowWidgetTooltip(self, text)
            end)
            buyBtn:SetScript("OnLeave", function(self)
                local s = self._slot
                if s then SetInsetBorderColor(s, s._bdrR, s._bdrG, s._bdrB, 1) end
                EUI.HideWidgetTooltip()
            end)
        end
        buyBtn._slot = slot
        buyBtn:ClearAllPoints()
        buyBtn:SetAllPoints(slot)
        buyBtn:SetFrameLevel(slot:GetFrameLevel() + 5)
        buyBtn:Show()
    end

    RefreshBankBags = function()
        if not bagsWin:IsShown() then return end
        local maxBags = C_Bank.FetchMaxNumBankTabs(Enum.BankType.Character)
        local bought = C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character)
        local nextSlot
        local z = BP().bagItemIconZoom or 0.08
        local n = 0
        -- Slot 1 is the bank itself; bag slots start at 2.
        for bagSlot = 2, maxBags do
            n = n + 1
            local btn = GetOrCreateBagSlot(n)
            btn.bagSlot = bagSlot
            btn.bought = bought[bagSlot] ~= nil
            -- Tabs are bought in order: the first slot not bought is the next one.
            if not btn.bought and not nextSlot then nextSlot = btn end
            local info = btn.bought and C_Container.GetContainerItemInfo(BANK_BAG_SLOTS, bagSlot)
            btn.hasBag = info and true or false
            btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
            btn.icon:SetTexture(info and info.iconFileID or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
            btn.icon:SetDesaturated(not btn.bought)
            btn.icon:SetAlpha(btn.bought and 1 or 0.35)
            if info then
                btn.Count:SetText(C_Container.GetContainerNumFreeSlots(Enum.BagIndex.CharacterBankTab_1 + bagSlot - 1))
                btn.Count:Show()
            else
                btn.Count:Hide()
            end
            -- quality is nilable (item data not cached yet).
            local q = info and info.quality
            if q and q > 0 then
                btn._bdrR, btn._bdrG, btn._bdrB = ns.QualityBorderColor(q)
            else
                btn._bdrR, btn._bdrG, btn._bdrB = 0.25, 0.25, 0.25
            end
            SetInsetBorderColor(btn, btn._bdrR, btn._bdrG, btn._bdrB, 1)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", bagsWin, "TOPLEFT", 10 + (n - 1) * (SLOT_SIZE + SPACING), -10)
            btn:Show()
        end
        for i = n + 1, #slots do slots[i]:Hide() end
        -- Until the free base tab is opened, the next tab bought is that one.
        PlaceBuyButton(nextSlot and nextSlot.bagSlot == #bought + 1 and nextSlot or nil)
        bagsWin:SetSize(math.max(n, 1) * (SLOT_SIZE + SPACING) + 16, SLOT_SIZE + 20)
    end
    bagsWin:SetScript("OnShow", function(self)
        if not self._foreverStyled and ns.SkinForeverBagWindow(self, winBg) then
            self._foreverStyled = true
            EUI.PanelPP.HideBorder(self)
        end
        RefreshBankBags()
    end)
end

-------------------------------------------------------------------------------
--  Footer: Player Gold (left) + Warband Gold (right)
-------------------------------------------------------------------------------
do
    local footer = CreateFrame("Frame", nil, EUI_Bank)
    footer:SetPoint("BOTTOMLEFT", EUI_Bank, "BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", 0, 0)
    footer:SetHeight(FOOTER_H)
    local ftrBg = footer:CreateTexture(nil, "BACKGROUND", nil, 1)
    ftrBg:SetAllPoints(); ftrBg:SetColorTexture(0, 0, 0, 0.35)

    -- Top-edge separator
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local ftrSep = footer:CreateTexture(nil, "ARTWORK")
    ftrSep:SetHeight(px)
    ftrSep:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    ftrSep:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    ftrSep:SetColorTexture(0.15, 0.15, 0.15, 1)
    footer.bg, footer.separator = ftrBg, ftrSep
    EUI_Bank.Footer = footer

    -- Shared formatting
    local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:0:0|t"
    local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:0:0|t"
    local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:14:14:0:0|t"
    -- gold, plus silver and copper if there's any (the warbank takes both); in the
    -- game's colorblind mode with their letters instead of the coins
    local function FormatGold(copper)
        local g, s, c = GOLD_ICON, SILVER_ICON, COPPER_ICON
        if C_CVar.GetCVarBool("colorblindMode") then
            g, s, c = GOLD_AMOUNT_SYMBOL, SILVER_AMOUNT_SYMBOL, COPPER_AMOUNT_SYMBOL
        end
        if not copper or copper == 0 then return "0" .. g end
        local gold = math.floor(copper / 10000)
        local silver = math.floor(copper / 100) % 100
        local cop = copper % 100
        local parts = {}
        if gold > 0 then parts[#parts + 1] = BreakUpLargeNumbers(gold) .. g end
        if silver > 0 then parts[#parts + 1] = silver .. s end
        if cop > 0 then parts[#parts + 1] = cop .. c end
        return table.concat(parts, " ")
    end

    -- Layout: | [10px] [player gold] ... [withdraw] [deposit] [10px] [warband gold] [10px] |
    local playerGold = footer:CreateFontString(nil, "OVERLAY")
    SetBankFont(playerGold, 11)
    playerGold:SetPoint("LEFT", footer, "LEFT", 10, 0)
    playerGold:SetTextColor(1, 1, 1)
    footer.playerGold = playerGold

    local playerHitbox = CreateFrame("Frame", nil, footer)
    playerHitbox:SetPoint("TOPLEFT", playerGold, "TOPLEFT", -4, 4)
    playerHitbox:SetPoint("BOTTOMRIGHT", playerGold, "BOTTOMRIGHT", 4, -4)
    playerHitbox:SetFrameLevel(footer:GetFrameLevel() + 5)
    playerHitbox:EnableMouse(true)
    playerHitbox:SetScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, "Player Gold")
    end)
    playerHitbox:SetScript("OnLeave", function()
        EUI.HideWidgetTooltip()
    end)

    local warbandGold = footer:CreateFontString(nil, "OVERLAY")
    SetBankFont(warbandGold, 11)
    warbandGold:SetPoint("RIGHT", footer, "RIGHT", -10, 0)
    warbandGold:SetTextColor(1, 1, 1)
    -- The resize grip's inset moves it clear of the grip (_bankGripCfg)
    EUI_Bank._warbandGoldText = warbandGold

    local warbandHitbox = CreateFrame("Frame", nil, footer)
    warbandHitbox:SetPoint("TOPLEFT", warbandGold, "TOPLEFT", -4, 4)
    warbandHitbox:SetPoint("BOTTOMRIGHT", warbandGold, "BOTTOMRIGHT", 4, -4)
    warbandHitbox:SetFrameLevel(footer:GetFrameLevel() + 5)
    warbandHitbox:EnableMouse(true)
    warbandHitbox:SetScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, "Warband Gold")
    end)
    warbandHitbox:SetScript("OnLeave", function()
        EUI.HideWidgetTooltip()
    end)

    -- Withdraw / Deposit styled buttons (next to warband gold)
    local PP = EUI and EUI.PP
    local ar, ag, ab = GetAccentRGB()

    local GOLD_R, GOLD_G, GOLD_B = 0.855, 0.722, 0.259  -- #dab842

    local function MakeStyledFooterBtn(label, tooltipText)
        local btn = CreateFrame("Button", nil, footer)
        btn:SetSize(70, 18)
        btn:EnableMouse(true)
        btn:SetFrameLevel(footer:GetFrameLevel() + 2)

        if PP and PP.CreateBorder then
            PP.CreateBorder(btn, GOLD_R, GOLD_G, GOLD_B, 0.8, 1, "OVERLAY", 7)
        end

        local lbl = btn:CreateFontString(nil, "OVERLAY")
        SetBankFont(lbl, 9)
        lbl:SetPoint("CENTER", btn, "CENTER", 0, 0)
        lbl:SetText(EllesmereUI.L(label))
        lbl:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 0.8)
        btn._label = lbl

        btn:SetScript("OnEnter", function(self)
            self._label:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 1)
            if PP and PP.SetBorderColor then PP.SetBorderColor(self, GOLD_R, GOLD_G, GOLD_B, 1) end
            EUI.ShowWidgetTooltip(self, EllesmereUI.L(tooltipText))
        end)
        btn:SetScript("OnLeave", function(self)
            self._label:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 0.8)
            if PP and PP.SetBorderColor then PP.SetBorderColor(self, GOLD_R, GOLD_G, GOLD_B, 0.8) end
            EUI.HideWidgetTooltip()
        end)
        return btn
    end

    local depositMoneyBtn = MakeStyledFooterBtn("Deposit", "Deposit to Warbank")
    depositMoneyBtn:SetPoint("RIGHT", warbandGold, "LEFT", -14, 0)
    local withdrawMoneyBtn = MakeStyledFooterBtn("Withdraw", "Withdraw from Warbank")
    withdrawMoneyBtn:SetPoint("RIGHT", depositMoneyBtn, "LEFT", -8, 0)

    local function ShowMoneyPopup(title, onAccept)
        EUI:ShowInputPopup({
            title = EllesmereUI.L(title),
            message = EllesmereUI.L("Enter an amount:"),
            money = true,  -- gold/silver/copper boxes, onConfirm gets copper
            confirmText = ACCEPT,
            cancelText = CANCEL,
            modernBlizz = true,
            outsidePanel = true,
            onConfirm = function(copper)
                if copper and copper > 0 then onAccept(copper) end
            end,
        })
    end

    withdrawMoneyBtn:SetScript("OnClick", function()
        if not C_Bank.CanWithdrawMoney(Enum.BankType.Account) then return end
        ShowMoneyPopup("Withdraw from Warbank", function(copper)
            C_Bank.WithdrawMoney(Enum.BankType.Account, copper)
        end)
    end)
    depositMoneyBtn:SetScript("OnClick", function()
        if not C_Bank.CanDepositMoney(Enum.BankType.Account) then return end
        ShowMoneyPopup("Deposit to Warbank", function(copper)
            C_Bank.DepositMoney(Enum.BankType.Account, copper)
        end)
    end)

    -- Deposit Warbound Items / Deposit Reagents button, left of Withdraw so a long
    -- warband total pushes it along instead of overlapping it.
    local depositItemsBtn = CreateFrame("Button", nil, footer)
    depositItemsBtn:SetHeight(18)
    depositItemsBtn:SetPoint("RIGHT", withdrawMoneyBtn, "LEFT", -8, 0)
    depositItemsBtn:EnableMouse(true)

    local depositItemsLabel = depositItemsBtn:CreateFontString(nil, "OVERLAY")
    SetBankFont(depositItemsLabel, 10)
    depositItemsLabel:SetPoint("CENTER", depositItemsBtn, "CENTER", 0, 0)
    depositItemsLabel:SetTextColor(ar, ag, ab, 1)
    depositItemsBtn._label = depositItemsLabel

    depositItemsBtn:SetScript("OnEnter", function(self)
        self._label:SetTextColor(1, 1, 1, 1)
    end)
    depositItemsBtn:SetScript("OnLeave", function(self)
        local r, g, b = GetAccentRGB()
        self._label:SetTextColor(r, g, b, 1)
    end)
    depositItemsBtn:SetScript("OnClick", function(self)
        local bankType = self._bankType
        if bankType == Enum.BankType.Account and AnyLosesRefund() then
            AskRefund(ACCOUNT_BANK_DEPOSIT_ALL_NO_REFUND_CONFIRM, function()
                C_Bank.AutoDepositItemsIntoBank(bankType)
            end)
        elseif bankType then
            C_Bank.AutoDepositItemsIntoBank(bankType)
        end
    end)

    function EUI_Bank:UpdateFooterGold()
        local GL = EUI.GetGoldLedger()
        playerGold:SetText(FormatGold(GL.Money() or 0))
        warbandGold:SetText(FormatGold(GL.WarbandMoney() or 0))
    end

    -- The footer's right side for the view on screen. noTab: the bank has no tab
    -- yet, so there is nothing to deposit items into.
    function EUI_Bank:UpdateDepositButton(isWarband, noTab)
        if isWarband then
            depositItemsLabel:SetText(EllesmereUI.L("Deposit Warbound Items"))
            depositItemsBtn._bankType = Enum.BankType.Account
        else
            depositItemsLabel:SetText(EllesmereUI.L("Deposit Reagents"))
            depositItemsBtn._bankType = Enum.BankType.Character
        end
        local r, g, b = GetAccentRGB()
        depositItemsLabel:SetTextColor(r, g, b, 1)
        depositItemsBtn:SetWidth(depositItemsLabel:GetStringWidth() + 16)
        depositItemsBtn:SetShown(not noTab and not EUI_Bank._savedOnly and C_Bank.DoesBankTypeSupportAutoDeposit(depositItemsBtn._bankType))
        -- Warband gold and its buttons only where the client has a usable Warband bank
        -- (WoW Forever has none); without them the item button takes the right edge.
        -- Shown, hidden and re-anchored only when that answer changes.
        local acct = Enum.BankType.Account
        local moneyOk = (not EUI_Bank._savedOnly and C_Bank.CanViewBank(acct) and C_Bank.DoesBankTypeSupportMoneyTransfer(acct)) and true or false
        if moneyOk == footer._moneyOk then return end
        footer._moneyOk = moneyOk
        withdrawMoneyBtn:SetShown(moneyOk)
        depositMoneyBtn:SetShown(moneyOk)
        warbandGold:SetShown(moneyOk)
        warbandHitbox:SetShown(moneyOk)
        depositItemsBtn:ClearAllPoints()
        if moneyOk then
            depositItemsBtn:SetPoint("RIGHT", withdrawMoneyBtn, "LEFT", -8, 0)
        else
            depositItemsBtn:SetPoint("RIGHT", warbandGold, "RIGHT", 0, 0)
        end
    end
end

-------------------------------------------------------------------------------
--  Drag to Move (not while the footer's lock icon is locked)
-------------------------------------------------------------------------------
EUI_Bank:SetScript("OnMouseDown", function(self, button)
    self:Raise()
    self:RepinIconLevels()
    -- With something on the cursor it stays put: a click on its empty space deposits
    -- an item (ns.AddDropArea)
    if button == "LeftButton" and not BP().bankWindowLocked and not GetCursorInfo() then
        self:StartMoving()
        self._moving = true
    end
end)
EUI_Bank:SetScript("OnMouseUp", function(self, button)
    if self._moving then
        self:StopMovingOrSizing()
        self._moving = nil
        if ns.WindowCornerOn() then
            ns.SaveWindowCorner(self, "bankPosition")
        else
            -- The point the game left the window on
            local point, _, relPoint, x, y = self:GetPoint(1)
            if point then
                ns.StoreSpot(self, "bankPosition", { point = point, relativePoint = relPoint, x = x, y = y })
            end
        end
    end
end)

-------------------------------------------------------------------------------
-- Bank Tab Settings Dialog
-------------------------------------------------------------------------------
local EUI_BankTabConfigFrame = CreateFrame("Frame", "EUI_BankFrame_TabSettingsMenu", EUI_Bank)
EUI_BankTabConfigFrame:SetWidth(240) -- Height is automatically determined by content
EUI_BankTabConfigFrame:SetFrameStrata("DIALOG")
EUI_BankTabConfigFrame:Hide()

-- Built lazily on the first right-click of a bank tab.
local function EnsureBankTabConfigFrame()
    if EUI_BankTabConfigFrame.OpenBankTabSettings then return end
    -- Options surface is LoadOnDemand; load it so EUI.BuildCheckboxControl exists.
    if not EUI.BuildCheckboxControl then EUI:EnsureLoaded() end
    if not EUI.BuildCheckboxControl then return end
    local bgAtlasBTC = EUI_BankTabConfigFrame:CreateTexture(nil, "BACKGROUND")
    bgAtlasBTC:SetAllPoints()
    bgAtlasBTC:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    local bgOverlayBTC = EUI_BankTabConfigFrame:CreateTexture(nil, "BACKGROUND", nil, 1)
    bgOverlayBTC:SetAllPoints()
    bgOverlayBTC:SetColorTexture(0, 0, 0, 0.25)
    EUI.MakeBorder(EUI_BankTabConfigFrame, 1, 1, 1, 0.15, EUI.PP)

    -- Header
    local headerBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    headerBTC:SetPoint("TOPLEFT", EUI_BankTabConfigFrame, "TOPLEFT", 0, 0)
    headerBTC:SetPoint("TOPRIGHT", EUI_BankTabConfigFrame, "TOPRIGHT", 0, 0)
    headerBTC:SetHeight(35)
    local hdrBgBTC = headerBTC:CreateTexture(nil, "BACKGROUND", nil, 1)
    hdrBgBTC:SetAllPoints(); hdrBgBTC:SetColorTexture(0, 0, 0, 0.5)

    local titleBTC = headerBTC:CreateFontString(nil, "OVERLAY")
    SetBankFont(titleBTC, 13)
    titleBTC:SetPoint("LEFT", headerBTC, "LEFT", 8, 0)
    titleBTC:SetTextColor(1, 1, 1)
    titleBTC:SetText(EllesmereUI.L("Edit Tab Settings"))

    -- Footer
    local footerBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    footerBTC:SetPoint("BOTTOMLEFT", EUI_BankTabConfigFrame, "BOTTOMLEFT", 0, 0)
    footerBTC:SetPoint("BOTTOMRIGHT", EUI_BankTabConfigFrame, "BOTTOMRIGHT", 0, 0)
    footerBTC:SetHeight(FOOTER_H)
    local ftrBgBTC = footerBTC:CreateTexture(nil, "BACKGROUND", nil, 1)
    ftrBgBTC:SetAllPoints(); ftrBgBTC:SetColorTexture(0, 0, 0, 0.35)

    -- Top-edge separator
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local ftrSepBTC = footerBTC:CreateTexture(nil, "ARTWORK")
    ftrSepBTC:SetHeight(px)
    ftrSepBTC:SetPoint("TOPLEFT", footerBTC, "TOPLEFT", 0, 0)
    ftrSepBTC:SetPoint("TOPRIGHT", footerBTC, "TOPRIGHT", 0, 0)
    ftrSepBTC:SetColorTexture(0.15, 0.15, 0.15, 1)

    -------------------------------------------------------------------------------
    -- Content for Bank Tab Settings Frame
    -------------------------------------------------------------------------------
    local WIDGET_HEIGHT = 22
    local PADDING_X = 8
    local PADDING_Y = 8
    local ar, ag, ab = GetAccentRGB()

    local contentHeight = 0

    local bodyBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    bodyBTC:SetPoint("TOPLEFT", headerBTC, "BOTTOMLEFT", 0, 0)
    bodyBTC:SetPoint("BOTTOMRIGHT", footerBTC, "TOPRIGHT", 0, 0)
    bodyBTC:SetWidth(EUI_BankTabConfigFrame:GetWidth())  -- Height is automatically determined by content

    -- Bank Tab Name Label
    local bankTabNameLabel = bodyBTC:CreateFontString(nil, "OVERLAY")
    SetBankFont(bankTabNameLabel, 10)
    bankTabNameLabel:SetPoint("TOPLEFT", bodyBTC, "TOPLEFT", PADDING_X, -PADDING_Y)
    bankTabNameLabel:SetTextColor(1, 1, 1, 1)
    bankTabNameLabel:SetText(CHARACTER_BANK_TAB_NAME_PROMPT)
    contentHeight = contentHeight + bankTabNameLabel:GetStringHeight() + PADDING_Y

    -- Bank Tab Name EditBox
    local bankTabNameEditBox = CreateFrame("EditBox", "EUI_BankFrame_TabSettingsMenu_NameBox", bodyBTC)
    bankTabNameEditBox:SetSize(170, WIDGET_HEIGHT)
    bankTabNameEditBox:SetPoint("TOPLEFT", bankTabNameLabel, "BOTTOMLEFT", 0, -PADDING_Y / 2)
    SetBankFont(bankTabNameEditBox, 10)
    bankTabNameEditBox:SetAutoFocus(false)
    bankTabNameEditBox:SetTextInsets(5, 5, 0, 0)
    local bankTabNameBg = bankTabNameEditBox:CreateTexture(nil, "BACKGROUND")
    bankTabNameBg:SetAllPoints()
    bankTabNameBg:SetColorTexture(0.02, 0.02, 0.02, 1)
    if EUI and EUI.PanelPP then EUI.PanelPP.CreateBorder(bankTabNameEditBox, 0.25, 0.25, 0.25, 1, 1, "OVERLAY", 7) end
    contentHeight = contentHeight + bankTabNameEditBox:GetHeight() + (PADDING_Y / 2)

    -- Tab Icon Preview Visual
    local iconBTCTexture = bodyBTC:CreateTexture(nil, "ARTWORK")
    iconBTCTexture:SetSize(32, 32)
    iconBTCTexture:SetPoint("TOPRIGHT", bodyBTC, "TOPRIGHT", -PADDING_X, select(5, bankTabNameLabel:GetPoint(1)) + select(5, bankTabNameEditBox:GetPoint(1))) -- Align with the edit box

    -- Assign To Tab Label
    local assignToTabLabel = bodyBTC:CreateFontString(nil, "OVERLAY")
    SetBankFont(assignToTabLabel, 10)
    assignToTabLabel:SetPoint("TOPLEFT", bankTabNameEditBox, "BOTTOMLEFT", 0, -PADDING_Y / 2)
    assignToTabLabel:SetTextColor(1, 1, 1, 1)
    assignToTabLabel:SetText(BAG_FILTER_ASSIGN_TO)
    contentHeight = contentHeight + assignToTabLabel:GetStringHeight() + (PADDING_Y / 2)

    -- Assign To Tab Checkboxes (2 columns, 3 rows)
    local ASSIGN_TO_TAB_COLUMNS = 2
    local ASSIGN_TO_TAB_ROWS = 3
    local assignToTabCheckboxesCfg = {
        { text = BAG_FILTER_EQUIPMENT, value = Enum.BagSlotFlags.ClassEquipment, row = 1, column = 1 },
        { text = BAG_FILTER_CONSUMABLES, value = Enum.BagSlotFlags.ClassConsumables, row = 2, column = 1 },
        { text = BAG_FILTER_PROFESSION_GOODS, value = Enum.BagSlotFlags.ClassProfessionGoods, row = 3, column = 1 },
        { text = BAG_FILTER_REAGENTS, value = Enum.BagSlotFlags.ClassReagents, row = 1, column = 2 },
        { text = BAG_FILTER_JUNK, value = Enum.BagSlotFlags.ClassJunk, row = 2, column = 2 },
    }

    local assignToTabFrame = CreateFrame("Frame", nil, bodyBTC) -- Switched to standard Frame context
    assignToTabFrame:SetSize(bodyBTC:GetWidth(), WIDGET_HEIGHT * ASSIGN_TO_TAB_ROWS)
    assignToTabFrame:SetPoint("TOPLEFT", assignToTabLabel, "BOTTOMLEFT", 0, -PADDING_Y / 2)
    contentHeight = contentHeight + assignToTabFrame:GetHeight() + (PADDING_Y / 2)

    local function makeAssignToTabBtn(option)
        local btn = CreateFrame("Button", nil, assignToTabFrame)
        btn:SetSize(assignToTabFrame:GetWidth() / ASSIGN_TO_TAB_COLUMNS, WIDGET_HEIGHT)

        local xOffset = (option.column - 1) * (assignToTabFrame:GetWidth() / ASSIGN_TO_TAB_COLUMNS)
        local yOffset = -(option.row - 1) * WIDGET_HEIGHT
        btn:SetPoint("TOPLEFT", assignToTabFrame, "TOPLEFT", xOffset, yOffset)
        btn:SetFrameLevel(assignToTabFrame:GetFrameLevel() + 2)

        local box, _, _, cbApply = EUI.BuildCheckboxControl(btn, assignToTabFrame:GetFrameLevel() + 2, EUI.PP)
        PP.Point(box, "LEFT", btn, "LEFT", 0, 0)

        local label = EUI.MakeFont(btn, 14, nil, EUI.TEXT_WHITE.r, EUI.TEXT_WHITE.g, EUI.TEXT_WHITE.b)
        SetBankFont(label, 10)
        label:SetPoint("LEFT", box, "RIGHT", 8, 0)
        label:SetText(option.text)

        local isHovering = false

        local getValue = function()
            if not EUI_BankTabConfigFrame.depositFlags then return false end
            return bit.band(EUI_BankTabConfigFrame.depositFlags, option.value) ~= 0
        end
        local setValue = function(v)
            EUI_BankTabConfigFrame.depositFlags = EUI_BankTabConfigFrame.depositFlags or 0
            if v then
                EUI_BankTabConfigFrame.depositFlags = bit.bor(EUI_BankTabConfigFrame.depositFlags, option.value)
            else
                EUI_BankTabConfigFrame.depositFlags = bit.band(EUI_BankTabConfigFrame.depositFlags, bit.bnot(option.value))
            end
        end

        local function ApplyVisual()
            local on = getValue()
            cbApply(on, isHovering)
            if on then
                label:SetTextColor(EUI.TEXT_WHITE.r, EUI.TEXT_WHITE.g, EUI.TEXT_WHITE.b, 1)
            else
                local a = isHovering and 1 or 0.8
                label:SetTextColor(EUI.TEXT_WHITE.r * a, EUI.TEXT_WHITE.g * a, EUI.TEXT_WHITE.b * a, a)
            end
        end
        ApplyVisual()

        btn:SetScript("OnClick", function()
            local v = not getValue()
            setValue(v)
            ApplyVisual()
        end)
        btn:SetScript("OnEnter", function()
            isHovering = true
            ApplyVisual()
        end)
        btn:SetScript("OnLeave", function()
            isHovering = false
            ApplyVisual()
        end)

        btn.Refresh = function()
            ApplyVisual()
        end

        return btn
    end

    local assignToTabCheckboxesFrames = {}
    for _, option in ipairs(assignToTabCheckboxesCfg) do
        table.insert(assignToTabCheckboxesFrames, makeAssignToTabBtn(option))
    end

    bodyBTC:SetHeight(contentHeight + (PADDING_Y / 2)) -- Adjusted height to accommodate three rows with padding

    -- Save Button
    local saveBTCBtn = CreateFrame("Button", nil, footerBTC)
    saveBTCBtn:SetSize(100, WIDGET_HEIGHT)
    saveBTCBtn:SetPoint("RIGHT", footerBTC, "RIGHT", -10, 0)
    saveBTCBtn:EnableMouse(true)

    local saveBtnLabel = saveBTCBtn:CreateFontString(nil, "OVERLAY")
    SetBankFont(saveBtnLabel, 10)
    saveBtnLabel:SetPoint("CENTER", saveBTCBtn, "CENTER", 0, 0)
    saveBtnLabel:SetTextColor(ar, ag, ab, 0.9)
    saveBTCBtn._label = saveBtnLabel

    saveBTCBtn:SetScript("OnEnter", function(self)
        local r, g, b = GetAccentRGB()
        self._label:SetTextColor(r, g, b, 1)
        self._border:SetColor(r, g, b, 1)
    end)
    saveBTCBtn:SetScript("OnLeave", function(self)
        local r, g, b = GetAccentRGB()
        self._label:SetTextColor(r, g, b, 0.9)
        self._border:SetColor(r, g, b, 0.9)
    end)
    saveBTCBtn._label:SetText(EllesmereUI.L("Save"))
    if EUI.MakeBorder then saveBTCBtn._border = EUI.MakeBorder(saveBTCBtn, ar, ag, ab, 0.9, EUI.PP) end

    saveBTCBtn:SetScript("OnClick", function()
        local parent = EUI_BankTabConfigFrame
        if parent.bankType and parent.tabId then
            local newName = bankTabNameEditBox:GetText()
            if not newName or newName == "" then
                newName = parent.fallbackName or EllesmereUI.Lf("Tab %1$d", parent.tabId)
            end

            C_Bank.UpdateBankTabSettings(parent.bankType, parent.tabId, newName, parent.icon, parent.depositFlags or 0)
        end
        EUI_BankTabConfigFrame:Hide()
    end)

    -- Cancel Button
    local cancelBTCBtn = CreateFrame("Button", nil, footerBTC)
    cancelBTCBtn:SetSize(100, WIDGET_HEIGHT)
    cancelBTCBtn:SetPoint("LEFT", footerBTC, "LEFT", 10, 0)
    cancelBTCBtn:EnableMouse(true)

    local cancelBtnLabel = cancelBTCBtn:CreateFontString(nil, "OVERLAY")
    SetBankFont(cancelBtnLabel, 10)
    cancelBtnLabel:SetPoint("CENTER", cancelBTCBtn, "CENTER", 0, 0)
    cancelBtnLabel:SetTextColor(1, 1, 1, 0.7)
    cancelBTCBtn._label = cancelBtnLabel

    cancelBTCBtn:SetScript("OnEnter", function(self)
        self._label:SetTextColor(1, 1, 1, 0.9)
        self._border:SetColor(1, 1, 1, 0.6)
    end)
    cancelBTCBtn:SetScript("OnLeave", function(self)
        self._label:SetTextColor(1, 1, 1, 0.7)
        self._border:SetColor(1, 1, 1, 0.5)
    end)
    cancelBTCBtn._label:SetText(EllesmereUI.L("Cancel"))
    cancelBTCBtn:SetScript("OnClick", function() EUI_BankTabConfigFrame:Hide() end)
    if EUI.MakeBorder then cancelBTCBtn._border = EUI.MakeBorder(cancelBTCBtn, 1, 1, 1, 0.5, EUI.PP) end
    -- Controller cursor: Cancel finds this dialog's Cancel button.
    if EUI.PadCP() then EUI_BankTabConfigFrame.CloseButton = cancelBTCBtn end

    function EUI_BankTabConfigFrame:OpenBankTabSettings(tabData, tabId)
        self:Hide()
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", EUI_Bank, "TOPRIGHT", PADDING_X, 0)

        -- Save datas for use in Save button logic
        self.bankType = tabData.isWarband and Enum.BankType.Account or Enum.BankType.Character
        self.tabId = tabId
        self.icon = tabData.icon
        self.depositFlags = tabData.depositFlags or 0

        -- Setup widgets
        local displayName = tabData.name
        if self.bankType == Enum.BankType.Account then
            -- Remove "Warbank " prefix as this is a prefix added by EUI and not the real tab name. This is necessary to edit the tab
            local prefix = EllesmereUI.L("Warbank") .. " "
            local prefix_len = #prefix
            if strsub(tabData.name, 1, prefix_len) == prefix then
                displayName = strsub(tabData.name, prefix_len + 1)
            end
        end
        self.fallbackName = displayName
        bankTabNameEditBox:SetText(displayName or "")
        iconBTCTexture:SetTexture(tabData.icon)
        if assignToTabCheckboxesFrames then
            for _, btn in ipairs(assignToTabCheckboxesFrames) do
                if btn.Refresh then
                    btn:Refresh()
                end
            end
        end

        self:Show()
    end

    EUI_BankTabConfigFrame:SetHeight(headerBTC:GetHeight() + bodyBTC:GetHeight() + footerBTC:GetHeight())
end

-- Secure purchase buttons: inherit BankPanelPurchaseButtonScriptTemplate so
-- PurchaseBankTab() runs in Blizzard's secure context, not ours.
local _purchaseBtnChar, _purchaseBtnWarband
do
    local function MakeSecurePurchaseBtn(bankType)
        -- on the window until the bank window places it over its Buy Tab row
        local b = CreateFrame("Button", nil, EUI_Bank, "BankPanelPurchaseButtonScriptTemplate")
        b:SetAttribute("overrideBankType", bankType)
        b:SetFrameLevel(EUI_Bank:GetFrameLevel() + 20)
        b:EnableMouse(true)
        b:SetAlpha(0)
        b:Hide()
        -- Hover: brighten the visual entry underneath
        b:SetScript("OnEnter", function(self)
            if self._visualBtn then self._visualBtn._bg:SetColorTexture(1, 1, 1, 0.06) end
        end)
        b:SetScript("OnLeave", function(self)
            if self._visualBtn then self._visualBtn._bg:SetColorTexture(1, 1, 1, 0) end
        end)
        return b
    end
    _purchaseBtnChar = MakeSecurePurchaseBtn(Enum.BankType.Character)
    _purchaseBtnWarband = MakeSecurePurchaseBtn(Enum.BankType.Account)
end

function EUI_Bank:ApplyWindowLayering()
    local strata = ns.BagFrameStrata()
    self:SetFrameStrata(strata)
    -- High starts above that layer's other windows (see EUI_Bags:ApplyWindowLayering)
    self:SetFrameLevel(strata == "HIGH" and 50 or 1)
    if bankBagsWindow then
        bankBagsWindow:SetFrameLevel(self:GetFrameLevel() + 20)
    end
    _purchaseBtnChar:SetFrameStrata(strata)
    _purchaseBtnWarband:SetFrameStrata(strata)
    local side = self._sidebar or self
    _purchaseBtnChar:SetFrameLevel(side:GetFrameLevel() + 20)
    _purchaseBtnWarband:SetFrameLevel(side:GetFrameLevel() + 20)
    self:RepinIconLevels()
end

-- As EUI_Bags:RepinIconLevels, for the bank's own buttons
function EUI_Bank:RepinIconLevels()
    ns.PinItemPool(self._bankSlots, self, "_slotPinLevel")
    ns.ResyncListRowLevels()
end

-------------------------------------------------------------------------------
--  Base bank slots (WoW Forever)
--  Forever's base bank slots are the first character bank tab, which costs
--  nothing and which Blizzard's own bank buys the first time it opens. Ours
--  replaces that frame and PurchaseBankTab is protected, so while the next
--  character tab is free and no tab shows, the empty bank offers it through
--  Blizzard's own purchase button (its confirmation does the buying).
-------------------------------------------------------------------------------
local UpdateBaseTabPrompt
if EUI.IS_FOREVER then
    local prompt

    local function BaseTabFree()
        if _warbandOnly or not C_Bank.CanPurchaseBankTab(Enum.BankType.Character) then return false end
        local data = C_Bank.FetchNextPurchasableBankTabData(Enum.BankType.Character)
        return data ~= nil and data.tabCost == 0
    end

    local function BuildPrompt()
        prompt = CreateFrame("Frame", nil, EUI_Bank)
        -- over the item area (built by the bank's first refresh, before the first prompt)
        local area = EUI_Bank._scrollFrame
        prompt:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
        prompt:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
        prompt:SetFrameLevel(area:GetFrameLevel() + 10)
        local msg = prompt:CreateFontString(nil, "OVERLAY")
        msg:SetFont(GetFont(), 13, "")
        msg:SetTextColor(1, 1, 1, 0.75)
        msg:SetWidth(300)
        msg:SetJustifyH("CENTER")
        msg:SetPoint("BOTTOM", prompt, "CENTER", 0, 14)
        msg:SetText(EllesmereUI.L("Your base bank slots come with a free bank tab. Open it once to start using your bank."))
        local g = EUI.ELLESMERE_GREEN
        local visual = EUI.MakeActionButton(prompt, GetFont(), EllesmereUI.L("Open Bank Slots"), g.r, g.g, g.b, { w = 200, square = true })
        visual:SetPoint("TOP", prompt, "CENTER", 0, -6)
        visual:EnableMouse(false)
        -- The click goes to Blizzard's purchase button laid over the visual one.
        local buy = CreateFrame("Button", nil, prompt, "BankPanelPurchaseButtonScriptTemplate")
        buy:SetAttribute("overrideBankType", Enum.BankType.Character)
        buy:SetAllPoints(visual)
        buy:SetFrameLevel(visual:GetFrameLevel() + 5)
        buy:SetScript("OnEnter", function() visual:GetScript("OnEnter")(visual) end)
        buy:SetScript("OnLeave", function() visual:GetScript("OnLeave")(visual) end)
    end

    -- show: true while the bank has no tab to show.
    UpdateBaseTabPrompt = function(show)
        if show and BaseTabFree() then
            if not prompt then BuildPrompt() end
            prompt:Show()
        elseif prompt then
            prompt:Hide()
        end
    end
end

-- WoW Forever: the bag family of a bag in a bank bag slot. Not 0: it takes one kind of
-- item alone (a quiver, a soul, herb or enchanting bag). Retail's tabs take everything.
local function BagFamily(bag)
    if not EUI.IS_FOREVER then return 0 end
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    return family or 0
end

--- Returns the bagID of the currently selected bank tab, or nil if viewing
--- "All Tabs" / "OneBank" (in which case default Blizzard routing applies).
--- For aggregate warband views (-2, -3), returns the first warband tab
--- with an empty slot so right-click deposits go to warband, not character bank.
function EUI_Bank:GetSelectedTabBagID()
    local view = _selectedView
    if view == -2 or view == -3 then
        -- Aggregate warband view: find first warband tab with space
        for _, tab in ipairs(_allTabs) do
            if tab.isWarband then
                local numSlots = C_Container.GetContainerNumSlots(tab.bagID)
                for slot = 1, numSlots do
                    if not C_Container.GetContainerItemInfo(tab.bagID, slot) then
                        return tab.bagID
                    end
                end
            end
        end
        return nil
    end
    if view <= 0 then return nil end
    local tab = _allTabs[view]
    return tab and tab.bagID or nil
end

--- Bags a split from srcBag may fill: the source tab first, then the other
--- tabs of the same bank type. Character and warband slots never mix, and no other
--- bag's stack goes into a WoW Forever bag of one kind (a quiver, a herb bag).
function EUI_Bank:GetSplitTargetBags(srcBag)
    local targets = { srcBag }
    local isWarband = false
    for _, tab in ipairs(_allTabs) do
        if tab.bagID == srcBag then isWarband = tab.isWarband end
    end
    for _, tab in ipairs(_allTabs) do
        if tab.bagID ~= srcBag and tab.isWarband == isWarband and BagFamily(tab.bagID) == 0 then
            targets[#targets + 1] = tab.bagID
        end
    end
    return targets
end

--- Returns true if the current view is any warband view (all warbank,
--- onewarbank, or an individual warband tab).
function EUI_Bank:IsWarbandView()
    local view = _selectedView
    if view == -2 or view == -3 then return true end
    if view > 0 and _allTabs[view] then
        return _allTabs[view].isWarband
    end
    return false
end

-------------------------------------------------------------------------------
--  TradeSkillMaster compatibility
-------------------------------------------------------------------------------
-- TSM decides whether its Banking UI targets the character bank or the warband bank by
-- watching Blizzard's BankPanel, which EUI reparents to a hidden frame, so TSM never
-- sees bank/warbank switches made in the EUI sidebar. TSM supports addon-provided bank
-- frames through two globals (TSM Core/Service/Banking/Core.lua): it calls
-- Addon_GetBankType() to read the active bank type, and hooksecurefunc's
-- Addon_SetBankType at init so it can re-check whenever the view changes. Both globals
-- must exist before TSM initializes; EUI loads first alphabetically. Cost when TSM is
-- absent is one comparison per RefreshBank. Guarded so another bag addon that already
-- implements the contract wins.

local _lastTSMBankType = nil

if not _G.Addon_GetBankType then
    _G.Addon_GetBankType = function()
        if EUI_Bank:IsVisible() and not EUI_Bank._savedOnly then
            return EUI_Bank:IsWarbandView() and Enum.BankType.Account
                or Enum.BankType.Character
        end
        if BankFrame and BankFrame.GetActiveBankType then
            return BankFrame:GetActiveBankType()
        end
        return Enum.BankType.Character
    end
end

if not _G.Addon_SetBankType then
    -- Intentionally empty: TSM reacts to the call itself via hooksecurefunc.
    _G.Addon_SetBankType = function() end
end

local function NotifyBankTypeForTSM()
    local bankType = _G.Addon_GetBankType()
    if bankType ~= _lastTSMBankType then
        _lastTSMBankType = bankType
        -- Dynamic lookup so the call goes through TSM's hooked wrapper.
        _G.Addon_SetBankType(bankType)
    end
end

-------------------------------------------------------------------------------
--  Transfer Queue: queues rapid right-click deposits so they don't collide
--
--  allocatedSlots tracks target bank slots that have a pending transfer so
--  the next deposit picks a different slot, each with the item's own place:
--  a refused item lies there unlocked again.  Items that are still locked from
--  a prior move get queued and re-processed on the next BAG_UPDATE.
-------------------------------------------------------------------------------
local _transferQueue = {}       -- { {bag, slot}, ... }
local _allocatedSlots = {}      -- [bagID*1000+slot] = the item's location (true: not one the game names)
local _transferEventFrame

local function WipeTransferState()
    wipe(_transferQueue)
    wipe(_allocatedSlots)
    if _transferEventFrame then
        _transferEventFrame:UnregisterAllEvents()
    end
end

-- The game keeps an item locked from its pick-up until the server has answered. Unlocked in
-- its place, or on the cursor again, it was refused and the slot is free. A place that is
-- empty already says nothing: the item may be about to show in the slot.
local function IsSlotAllocated(bagID, slot)
    local from = _allocatedSlots[bagID * 1000 + slot]
    if not from then return false end
    if from == true or not C_Item.DoesItemExist(from) then return true end
    local held = C_Cursor.GetCursorItem()
    return C_Item.IsLocked(from) and not (held and held:IsEqualTo(from))
end

-- An item is on its way to one slot at a time.
local function AllocateSlot(bagID, slot, from)
    for key, loc in pairs(_allocatedSlots) do
        if from and loc ~= true and from:IsEqualTo(loc) then _allocatedSlots[key] = nil end
    end
    _allocatedSlots[bagID * 1000 + slot] = from or true
end

--- Find target in a specific bank bag, skipping allocated slots.
--- Tries partial stacks first, then empty slots.
local function FindTargetSlot(targetBag, srcItemID)
    local numSlots = C_Container.GetContainerNumSlots(targetBag)
    if numSlots == 0 then return nil end
    local maxStack = C_Item.GetItemMaxStackSizeByID(srcItemID) or 1
    -- Partial stack first
    if maxStack > 1 then
        for slot = 1, numSlots do
            if not IsSlotAllocated(targetBag, slot) then
                local info = C_Container.GetContainerItemInfo(targetBag, slot)
                if info and info.itemID == srcItemID and info.stackCount < maxStack then
                    return slot
                end
            end
        end
    end
    -- Empty slot
    for slot = 1, numSlots do
        if not IsSlotAllocated(targetBag, slot) then
            if not C_Container.GetContainerItemInfo(targetBag, slot) then
                return slot
            end
        end
    end
    return nil
end

-- Bank containers in the order an item takes their free slots: first the tabs whose "Assign
-- to" names it (its kind and its expansion), then those that name nothing, then the others,
-- so an assignment never leaves an item without room.
local InAssignOrder
do
    local F, C = Enum.BagSlotFlags, Enum.ItemClass
    local KINDS = F.ClassEquipment + F.ClassConsumables + F.ClassProfessionGoods + F.ClassReagents + F.ClassJunk
    local EXPANSIONS = F.ExpansionCurrent + F.ExpansionLegacy
    local KIND = {
        [C.Weapon] = F.ClassEquipment, [C.Armor] = F.ClassEquipment, [C.Profession] = F.ClassEquipment,
        [C.Consumable] = F.ClassConsumables, [C.ItemEnhancement] = F.ClassConsumables + F.ClassProfessionGoods,
        [C.Tradegoods] = F.ClassProfessionGoods, [C.Recipe] = F.ClassProfessionGoods,
        [C.Gem] = F.ClassProfessionGoods, [C.Reagent] = F.ClassReagents,
    }
    -- kind: the item's own; also: a second one it goes under (a crafting reagent's class)
    local function Rank(flags, kind, also, expansion)
        local kinds, exps = bit.band(flags, KINDS), bit.band(flags, EXPANSIONS)
        if kinds == 0 and exps == 0 then return 3 end
        if exps ~= 0 and bit.band(exps, expansion) == 0 then return 4 end
        if kinds == 0 or bit.band(kinds, kind) ~= 0 then return 1 end
        return bit.band(kinds, also) ~= 0 and 2 or 4
    end
    function InAssignOrder(bags, itemID, link)
        local flags, any = {}, 0
        for _, tab in ipairs(_allTabs) do
            local f = tab.depositFlags or 0
            flags[tab.bagID] = f
            any = any + bit.band(f, KINDS + EXPANSIONS)
        end
        if any == 0 then return bags end
        local _, _, quality, _, _, _, _, _, _, _, _, _, _, _, _, _, reagent = C_Item.GetItemInfo(link or itemID)
        local kind = KIND[select(6, C_Item.GetItemInfoInstant(itemID))] or 0
        local also, expansion = 0, 0
        if EUI_CategoryManager:IsJunk(itemID, quality, nil, link)
            or (quality == 0 and not EUI_CategoryManager:IsJunkMarkerEnabled() and EUI_CategoryManager:IsGreyJunk(itemID, nil, link)) then
            kind = F.ClassJunk
        elseif reagent then
            kind, also = F.ClassReagents, kind
        end
        local expID = ns.ItemExpansion(link or "item:" .. itemID, true)
        if expID then expansion = expID >= ns.CurrentExpansion() and F.ExpansionCurrent or F.ExpansionLegacy end
        local out = {}
        for rank = 1, 4 do
            for _, bag in ipairs(bags) do
                if Rank(flags[bag] or 0, kind, also, expansion) == rank then out[#out + 1] = bag end
            end
        end
        return out
    end
end

-- Whether a bank container takes an item. A bag of one kind never takes a bag, whose own
-- family says what it holds.
local function BagTakes(bag, itemID)
    local family = BagFamily(bag)
    if family == 0 then return true end
    local classID = select(6, C_Item.GetItemInfoInstant(itemID))
    return classID ~= Enum.ItemClass.Container and classID ~= Enum.ItemClass.Quiver
        and bit.band(C_Item.GetItemFamily(itemID) or 0, family) ~= 0
end

-- The first free slot for an item in the given bank containers; nil: none.
local function FreeSlot(bags, itemID, link)
    for _, bag in ipairs(InAssignOrder(bags, itemID, link)) do
        if BagTakes(bag, itemID) then
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                if not IsSlotAllocated(bag, slot) and not C_Container.GetContainerItemInfo(bag, slot) then
                    return bag, slot
                end
            end
        end
    end
end

-- Returns false while the item is locked (try again later). A second return says
-- why the item stays: "full" (no room for it) or "ask" (its refund question is up;
-- accepting sends it again with the item's GUID as refundOK).
local function ProcessTransfer(srcBag, srcSlot, refundOK)
    local loc = ItemLocation:CreateFromBagAndSlot(srcBag, srcSlot)
    if not C_Item.DoesItemExist(loc) then return true end -- slot emptied, discard
    if refundOK and C_Item.GetItemGUID(loc) ~= refundOK then return true end -- another item by now
    if C_Item.IsLocked(loc) then
        return false -- still locked, needs re-queue
    end
    local bank = _G.EUI_BankFrame
    if not bank or not bank:IsVisible() then return true end -- bank closed, discard
    local info = C_Container.GetContainerItemInfo(srcBag, srcSlot)
    if not info or not info.itemID then return true end

    local targetBag, targetSlot
    local view = _selectedView
    -- Aggregate warband views: search ALL warband tabs for stacking, then empty
    if view == -2 or view == -3 then
        local maxStack = C_Item.GetItemMaxStackSizeByID(info.itemID) or 1
        -- Pass 1: partial stack in any warband tab
        if maxStack > 1 then
            for _, tab in ipairs(_allTabs) do
                if tab.isWarband then
                    local numSlots = C_Container.GetContainerNumSlots(tab.bagID)
                    for slot = 1, numSlots do
                        if not IsSlotAllocated(tab.bagID, slot) then
                            local si = C_Container.GetContainerItemInfo(tab.bagID, slot)
                            if si and si.itemID == info.itemID and si.stackCount < maxStack then
                                targetBag, targetSlot = tab.bagID, slot
                                break
                            end
                        end
                    end
                    if targetSlot then break end
                end
            end
        end
        -- Pass 2: an empty slot, by what the warband tabs are assigned to
        if not targetSlot then
            local bags = {}
            for _, tab in ipairs(_allTabs) do
                if tab.isWarband then bags[#bags + 1] = tab.bagID end
            end
            targetBag, targetSlot = FreeSlot(bags, info.itemID, info.hyperlink)
        end
    else
        targetBag = bank:GetSelectedTabBagID()
        if not targetBag then return true end
        targetSlot = FindTargetSlot(targetBag, info.itemID)
    end

    if not targetBag or not targetSlot then return true, "full" end -- no space, discard
    if not refundOK and bank:IsWarbandView() and LosesRefund(loc) then
        local guid = C_Item.GetItemGUID(loc)
        AskRefund(END_REFUND, function() bank:QueueTransfer(srcBag, srcSlot, guid) end)
        return true, "ask"
    end
    -- An item the warbank refuses never lands: its slot stays free for the next one.
    if not bank:IsWarbandView() or C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, loc) then
        AllocateSlot(targetBag, targetSlot, loc)
    end
    -- With another item held (this one lies in its slot, unlocked), the pick-up would swap the two.
    ClearCursor()
    C_Container.PickupContainerItem(srcBag, srcSlot)
    C_Container.PickupContainerItem(targetBag, targetSlot)
    return true
end

local function DrainQueue()
    -- Clear allocations for slots that now have items (transfer completed) or never will
    for key in pairs(_allocatedSlots) do
        local bagID = math.floor(key / 1000)
        local slot = key % 1000
        if C_Container.GetContainerItemInfo(bagID, slot) or not IsSlotAllocated(bagID, slot) then
            _allocatedSlots[key] = nil
        end
    end
    -- Process queued items
    local remaining = {}
    for _, entry in ipairs(_transferQueue) do
        if not ProcessTransfer(entry[1], entry[2], entry[3]) then
            remaining[#remaining + 1] = entry
        end
    end
    wipe(_transferQueue)
    for _, entry in ipairs(remaining) do
        _transferQueue[#_transferQueue + 1] = entry
    end
    -- Unregister when idle
    if #_transferQueue == 0 and not next(_allocatedSlots) then
        if _transferEventFrame then _transferEventFrame:UnregisterAllEvents() end
    end
end

local function EnsureTransferEventFrame()
    if _transferEventFrame then return end
    _transferEventFrame = CreateFrame("Frame")
    _transferEventFrame:SetScript("OnEvent", function() DrainQueue() end)
end

--- No room for an item in the shown bank, or in the one tab shown: the game's own words.
function EUI_Bank:SayFull()
    local text = _selectedView > 0 and ERR_BAG_FULL or ERR_BANK_FULL
    if text then EUI.PrintError(text) end
end

--- The cursor's item into the first free slot of the given bank containers (InAssignOrder), a refund
--- asked about first. With no room, or where the game refuses it, it stays on the cursor.
--- placed (optional): runs once it is sent. refundOK: the question has its yes.
function EUI_Bank:DepositHeld(bags, placed, refundOK)
    local _, itemID, link = GetCursorInfo()
    local bag, slot = FreeSlot(bags, itemID, link)
    if not bag then return self:SayFull() end
    if not refundOK and ns.AskRefundDrop(bag, slot, nil, function() self:DepositHeld(bags, placed, true) end) then return end
    local held = C_Cursor.GetCursorItem()
    local allowed = not (held and IsWarbandBag(bag)) or C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, held)
    C_Container.PickupContainerItem(bag, slot)
    if CursorHasItem() or not allowed then return end
    -- The slot reads empty until the item lands: the next one takes another.
    EnsureTransferEventFrame()
    _transferEventFrame:RegisterEvent("BAG_UPDATE")
    AllocateSlot(bag, slot, held)
    if placed then placed() end
end

--- Public: queue a bag item for transfer to the selected bank tab.
--- Called from the bag button PreClick hook. Returns why the item stays, if it does (ProcessTransfer).
function EUI_Bank:QueueTransfer(srcBag, srcSlot, refundOK)
    EnsureTransferEventFrame()
    _transferEventFrame:RegisterEvent("BAG_UPDATE")
    local done, stays = ProcessTransfer(srcBag, srcSlot, refundOK)
    if not done then
        _transferQueue[#_transferQueue + 1] = { srcBag, srcSlot, refundOK }
    end
    return stays
end

-------------------------------------------------------------------------------
--  List view (bankListView): rows from EllesmereUIBags_List.lua
-------------------------------------------------------------------------------
-- Latched on the first read after the profile loads, like EUI_Bags.IsListMode:
-- switching needs a reload, so only one bank display builds per session.
-- "grid" | "list" | "compact", from ns.BankDisplayMode (EllesmereUIBags_Compact.lua).
local _bankMode
function EUI_Bank.IsListMode()
    if _bankMode == nil then
        if not EUI.Lite.IsDBReady() then return nil end
        _bankMode = ns.BankDisplayMode(BP())
    end
    return _bankMode == "list"
end
-- Compact display: the grid's entries packed into full rows (same latch)
function EUI_Bank.IsCompactMode()
    if EUI_Bank.IsListMode() == nil then return nil end
    return _bankMode == "compact"
end

local function DiscoverBankTabs()
    _allTabs = {}
    EUI_Bank._allTabs = _allTabs
    if EUI_Bank._savedOnly then return end
    local charTabs = GetCharacterBankTabs()
    for _, t in ipairs(charTabs) do
        t.isWarband = false
        _allTabs[#_allTabs + 1] = t
    end
    local warbandTabs = GetWarbandBankTabs()
    for _, t in ipairs(warbandTabs) do
        t.isWarband = true
        _allTabs[#_allTabs + 1] = t
    end
    EUI_Bank._allTabs = _allTabs
end

function EUI_Bank.RefreshTextSizes() ns.SizeSlotText(EUI_Bank._bankSlots or _emptyP) end
function EUI_Bank.RefreshIconZoom() ns.ZoomSlotIcons(EUI_Bank._bankSlots or _emptyP) end

-------------------------------------------------------------------------------
--  Refresh
-------------------------------------------------------------------------------
-- the grip's fixed parts; BankWindow's adds the size it reads and saves
local _bankGripCfg = {
    step = SLOT_SIZE + SPACING, minCols = 8, minH = 300,
    posKey = "bankPosition",
    -- The warband gold text sits at the footer's right edge
    inset = function(px)
        local wg = EUI_Bank._warbandGoldText
        if not wg then return end
        wg:ClearAllPoints()
        local footer = wg:GetParent()
        if footer._coinBox then
            wg:SetPoint("RIGHT", footer._coinBox, "RIGHT", -(5 + px), 0)
        else
            wg:SetPoint("RIGHT", footer, "RIGHT", -(8 + px), 0)
        end
    end,
    isLocked = function() return BP().bankWindowLocked == true end,
    setLocked = function(v) BP().bankWindowLocked = v and true or false end,
}

-- a new slot size: the grip's step follows and the bag bar lays out again
ns.OnSlotMetrics(function(m)
    EUI_Bank._compactCols, EUI_Bank._compactW = nil, nil  -- (a width of slots of another size)
    _bankGripCfg.step = m[1] + m[2]
    _bankGripCfg.minCols = math.max(1, math.ceil(8 * 38 / (m[1] + m[2])))
    if RefreshBankBags then RefreshBankBags() end
end)

-- The bank lays out through the bags' code (EllesmereUIBags_BankWindow.lua)
function EUI_Bank:RefreshBank()
    return EUI_Bank:RefreshInventory()
end

-------------------------------------------------------------------------------
--  Events: Open/Close Bank
-------------------------------------------------------------------------------
-- Debounced refresh (many BAG_UPDATE/PLAYERBANKSLOTS_CHANGED fire rapidly)
local ScheduleBankRefresh = ns.RefreshTimer(function()
    if EUI_Bank:IsVisible() then
        -- an item-event pass: it may hold. While item buttons still build, the pass
        -- at their end shows this change too.
        if not EUI_Bank.Building() then
            ns.Hold.events.bank = true
            EUI_Bank:RefreshBank()
        end
        if RefreshBankBags then RefreshBankBags() end
    end
end)
-- The debounced refresh for other files (the bags' EQUIPMENT_SETS_CHANGED), shown only.
EUI_Bank.ScheduleRefresh = function()
    if EUI_Bank:IsVisible() then ScheduleBankRefresh() end
end
-- A watched tooltip finished loading and changed an item's red tint: repaint.
EUI_Bank._tintRetry = function()
    if EUI_Bank:IsVisible() then ScheduleBankRefresh() end
end

-- Bags closed by hand: a later open is the player's, so it outlives the bank.
-- Alt-Z also fires OnHide but leaves IsShown true.
EUI_Bags:HookScript("OnHide", function(self)
    if not self:IsShown() then EUI_Bank._autoOpenedBags = false end
end)

local function PlaceAndShow()
    EUI_Bank:ClearAllPoints()
    if BP().bankPosition then
        local pos = BP().bankPosition
        EUI_Bank:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
    else
        EUI_Bank:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -100)
    end
    local bankScale = BP().bagScale or 1
    EUI_Bank:SetScale(bankScale)
    EUI_Bank:Show()
    EUI_Bank:Raise()
    EUI_Bank:RepinIconLevels()
    ns.SettleWindowPos(EUI_Bank, "bankPosition")
end
-- Set initial size so frame is visible immediately
local function SizeForOpen()
    local gridW = GetBankColumns() * (SLOT_SIZE + SPACING)
    EUI_Bank:SetWidth(GetBankSidebarWidth() + gridW
        + (EUI_Bank.IsListMode() and 10 * 2 + SCROLLBAR_HIT_W + 2 or 15 * 2 - SPACING))
    EUI_Bank:SetHeight(GetBankHeight())
end

-- What only works at a banker, hidden while the window shows saved banks alone
local function SyncBankerButtons()
    local live = not EUI_Bank._savedOnly
    sortBtn:SetShown(live)
    if EUI_Bank._bagsBtn then EUI_Bank._bagsBtn:SetShown(live) end
    if bankBagsWindow and not live then bankBagsWindow:Hide() end
end

-- The bank window away from a banker, on the saved banks (_savedOnly): opens
-- it, or closes it again. At a banker the live one stays
function ns.ToggleSavedBank()
    if EUI_Bank:IsShown() then
        if EUI_Bank._savedOnly then EUI_Bank:Hide() else EUI_Bank:Raise() end
        return
    end
    EUI_Bank._savedOnly = true
    DiscoverBankTabs()
    SyncBankerButtons()
    PlaceAndShow()
    SizeForOpen()
    EUI_Bank:RefreshBank()
    EUI_Bank:UpdateFooterGold()
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("BANKFRAME_OPENED")
eventFrame:RegisterEvent("BANKFRAME_CLOSED")
eventFrame:RegisterEvent("BAG_UPDATE")
eventFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
eventFrame:RegisterEvent("BANK_TABS_CHANGED")
eventFrame:RegisterEvent("BANK_TAB_SETTINGS_UPDATED")
eventFrame:RegisterEvent("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED")
-- A skill rank change can flip an item's unusable tint, which the bank draws too.
eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
if EUI.IS_FOREVER then eventFrame:RegisterEvent("BAG_CONTAINER_UPDATE") end
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "BANKFRAME_OPENED" then
        -- WoW Forever's Gamepad interface style at login: Blizzard's bank
        -- (left in place) carries the D-pad navigation; ours stays closed.
        if ns.PadUIStandDown() then return end
        if EUI_Bank._savedOnly then EUI_Bank:Hide() end
        -- Detect portable warbank (AccountBanker = warband only, no character bank)
        _warbandOnly = C_PlayerInteractionManager
            and C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.AccountBanker)
            or false
        -- Clear search on open
        if EUI_Bank._searchBox then
            EUI_Bank._searchBox:SetText("")
            EUI_Bank._searchBox:ClearFocus()
        end
        EUI_Bags.ClearSearch()
        PlaceAndShow()
        -- Auto-open bags alongside bank if not already visible
        if EUI_Bags and not EUI_Bags:IsVisible() and ns.BagAutoWindowOn("bagAutoOpenWindows", "bank") then
            ns.ScaleBagsForOpen()  -- Window Scale, as the bag key's open path
            EUI_Bags:Show()
            if EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
            EUI_Bank._autoOpenedBags = true
        else
            EUI_Bank._autoOpenedBags = false
            -- The bags dim at once for a bank opening on its Warband's side
            if EUI_Bags:IsVisible() and ns.WarbandShown() then EUI_Bags:RefreshInventory() end
        end
        SizeForOpen()
        -- Bank item data loads asynchronously after BANKFRAME_OPENED.
        -- Defer discovery + refresh to next frame via OnUpdate.
        if not EUI_Bank._openPoller then
            EUI_Bank._openPoller = CreateFrame("Frame")
        end
        EUI_Bank._openPoller:SetScript("OnUpdate", function(self)
            self:SetScript("OnUpdate", nil)
            if not EUI_Bank:IsVisible() then return end
            DiscoverBankTabs()
            EUI_Bank.StartView()
            EUI_Bank:RefreshBank()
            if RefreshBankBags then RefreshBankBags() end
            -- Controller cursor: scroll step buttons and a visible scrollbar,
            -- built only once a controller is in use (on the frames the
            -- refresh above built)
            if EUI_Bank._padBuilt or EUI.PadInUse() then
                EUI_Bank._padBuilt = true
                local on = EUI.PadInUse()
                if EUI_Bank._scrollTrack then EUI_Bank._scrollTrack.PadSync(on) end
                ns.PadSidebarSync(EUI_Bank._sidebarHdr, EUI_Bank._sidebarSF, EUI_Bank._sidebarChild,
                    "bankSidebarCollapsed", on)
            end
            EUI_Bank:UpdateFooterGold()
            -- Money data is ready once the tabs are: the open event can land before it.
            EUI.GetGoldLedger().RecordWarband()
        end)

    elseif event == "BANKFRAME_CLOSED" then
        if ns.PadUIStandDown() then return end  -- Forever Gamepad style: ours never opened
        _warbandOnly = false
        _lastTSMBankType = nil
        WipeTransferState()
        EUI:CloseConfirmPopup(_refundAsk)
        -- Clear search on close
        if EUI_Bank._searchBox then
            EUI_Bank._searchBox:SetText("")
            EUI_Bank._searchBox:ClearFocus()
        end
        EUI_Bags.ClearSearch()
        EUI_Bank:Hide()
        -- Auto-close bags if we auto-opened them
        if EUI_Bank._autoOpenedBags and EUI_Bags and EUI_Bags:IsVisible()
            and ns.BagAutoWindowOn("bagAutoCloseWindows", "bank") then
            EUI_Bags:Hide()
        end
        EUI_Bank._autoOpenedBags = false

    elseif event == "BANK_TABS_CHANGED" or event == "BANK_TAB_SETTINGS_UPDATED" then
        if EUI_Bank:IsVisible() then
            local prevCount = #_allTabs
            DiscoverBankTabs()
            ScheduleBankRefresh()
            -- Server may not have slot data ready yet for a newly purchased tab.
            -- Poll until tab count changes or we give up after 300 frames. Only a
            -- purchase changes the count, and one reused frame serves every poll.
            if event == "BANK_TABS_CHANGED" and #_allTabs == prevCount then
                local poller = EUI_Bank._tabPoller
                if not poller then
                    -- Hidden while idle: a poll request arms its fields and shows it,
                    -- and it hides itself when the poll ends.
                    poller = CreateFrame("Frame")
                    poller:Hide()
                    poller:SetScript("OnUpdate", function(self)
                        self.attempts = self.attempts + 1
                        if self.attempts % 6 ~= 0 then return end -- ~0.1s per check
                        if not EUI_Bank:IsVisible() or self.attempts > 300 then
                            self:Hide()
                            return
                        end
                        DiscoverBankTabs()
                        if #_allTabs ~= self.prevCount then
                            self:Hide()
                            EUI_Bank:RefreshBank()
                        end
                    end)
                    EUI_Bank._tabPoller = poller
                end
                poller.attempts = 0
                poller.prevCount = prevCount
                poller:Show()
            end
        end

    elseif event == "BAG_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED"
        or event == "PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED" or event == "SKILL_LINES_CHANGED" then
        -- The bank shows only its own containers: a change in the player's
        -- bags (0-5: a bag sort, loot) is not the bank's. A deposit or a
        -- withdrawal also updates the bank container it touches.
        if event == "BAG_UPDATE" and type(arg1) == "number" and arg1 >= 0 and arg1 <= 5 then return end
        if EUI_Bank:IsVisible() then
            ScheduleBankRefresh()
        end

    elseif event == "BAG_CONTAINER_UPDATE" then
        -- Forever: a bag went into or came out of a bank bag slot, which adds or
        -- removes that tab (the bank window leaves a tab that went)
        if EUI_Bank:IsVisible() then
            DiscoverBankTabs()
            ScheduleBankRefresh()
        end

    end
end)

-- Kill Blizzard bank frame: reparent to hidden frame only. Do NOT call BankFrame:Hide()
-- -- that fires BANKFRAME_CLOSED and kills the bank interaction. Reparenting is
-- invisible to the event system. Do NOT use SetScript on BankFrame -- that taints it
-- and breaks PurchaseBankTab() and other secure bank operations.
do
    local hiddenParent = CreateFrame("Frame")
    hiddenParent:Hide()
    if BankFrame then
        BankFrame:SetParent(hiddenParent)
    end
end

-- Close bank when pressing Escape
EUI_Bank:SetScript("OnHide", function()
    -- The Compact display's grow-only width (the bank window's refresh) starts over
    EUI_Bank._compactCols, EUI_Bank._compactW = nil, nil
    -- A close ends the layout hold; every hide (Alt-Z too) closes the bank below
    ns.Hold.Release("bank")
    if EUI_BankTabConfigFrame then
        EUI_BankTabConfigFrame:Hide()
    end
    if EUI_Bank._savedOnly then
        -- Alt-Z hides it too, and brings it back
        if EUI_Bank:IsShown() then return end
        EUI_Bank._savedOnly = nil
        SyncBankerButtons()
        if bankSearch:GetText() ~= "" then
            bankSearch:SetText("")
            bankSearch:ClearFocus()
            EUI_Bags.ClearSearch()
        end
        return
    end
    if C_Bank then C_Bank.CloseBankFrame() end
    -- Clear warbank dim overlays on bags
    if EUI_Bags:IsVisible() and EUI_Bank:IsWarbandView() then EUI_Bags:RefreshInventory() end
end)

-- What the bank's layout (EllesmereUIBags_BankWindow.lua) takes from this
-- file: its tabs, frames, grip, deposit routing view and tab settings
ns._bank = {
    Tabs = function() return _allTabs end,
    WarbandOnly = function() return _warbandOnly end,
    Discover = DiscoverBankTabs,
    SetView = function(v) _selectedView = v end,
    NotifyTSM = NotifyBankTypeForTSM,
    TabConfig = EnsureBankTabConfigFrame,
    header = header, title = title, itemCount = itemCount,
    purchaseChar = _purchaseBtnChar, purchaseWarband = _purchaseBtnWarband,
    gripCfg = _bankGripCfg,
    -- WoW Forever's free base tab prompt (show: the bank has no tab yet)
    BaseTabPrompt = function(show) if UpdateBaseTabPrompt then UpdateBaseTabPrompt(show) end end,
}

-------------------------------------------------------------------------------
--  Loader (deferred init)
-------------------------------------------------------------------------------
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if ns.SkinForeverBagWindow(EUI_Bank, bgAtlas, bgOverlay, true, true) then
        EUI_Bank._flatBorder:Hide()
        header:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", 1, -1)
        header:SetPoint("TOPRIGHT", EUI_Bank, "TOPRIGHT", -1, -1)
        ns.LayoutForeverBagHeader(header)
        hdrBg:Hide()
        header.separator:Hide()

        ns.SkinForeverBagTitle(title, itemCount)
        ns.AddForeverBagPortrait(header, "Interface\\Icons\\INV_Misc_Coin_01")
        ns.PositionForeverBagClose(close)

        sortBtn:ClearAllPoints()
        sortBtn:SetPoint("RIGHT", header, "TOPRIGHT", -9, header._foreverToolsY)
        bankSearch:ClearAllPoints()
        bankSearch:SetPoint("LEFT", header, "TOPLEFT", header._foreverSearchX, header._foreverToolsY)
        bankSearch:SetPoint("RIGHT", EUI_Bank._bagsBtn or sortBtn, "LEFT", -6, 0)
        bankSearch:SetFont(GetFont(), 12, EUI.GetFontOutlineFlag("bags"))
        EUI.PanelPP.HideBorder(bankSearch)
        ns.SkinForeverBagSearch(bankSearch, searchBg, searchPlaceholder, searchClear)
        local footer = EUI_Bank.Footer
        ns.SkinForeverBagFooter(footer, footer.bg, footer.separator)
        footer.playerGold:ClearAllPoints()
        footer.playerGold:SetPoint("LEFT", footer._coinBox, "LEFT", 5, 0)
        _bankGripCfg.inset(EUI_Bank._gripInset or 0)
    end
    -- WoW Forever with the Gamepad interface style at login: Blizzard's bank
    -- keeps the D-pad navigation, so it goes back under its own parent.
    if EUI.IS_FOREVER and BankFrame and ns.PadUIStandDown() then
        BankFrame:SetParent(UIParent)
    end
    -- Register for Escape close (arrive: Relaxed Animations fades the bank in
    -- as it opens, no code writes its alpha; closeAtOnce: every close hides
    -- it at once, Escape too)
    if EUI and EUI.RegisterEscapeClose then
        EUI.RegisterEscapeClose(EUI_Bank, { arrive = true, closeAtOnce = true, itemFirst = true })
    end
    -- Controller cursor: Cancel finds the bank's close button.
    if EUI.PadCP() then EUI_Bank.CloseButton = close end

    -- Auto-shift DressUpFrame to the right of the bank when both are open
    local dressUp = _G.DressUpFrame
    if dressUp then
        local _duIgnoreSP = false
        local function ShiftDressUp()
            if not EUI_Bank:IsVisible() or InCombatLockdown() then return end
            _duIgnoreSP = true
            dressUp:ClearAllPoints()
            dressUp:SetPoint("TOPLEFT", EUI_Bank, "TOPRIGHT", 4, 0)
            _duIgnoreSP = false
        end
        dressUp:HookScript("OnShow", ShiftDressUp)
        hooksecurefunc(dressUp, "SetPoint", function()
            if _duIgnoreSP then return end
            ShiftDressUp()
        end)
        EUI_Bank:HookScript("OnShow", function()
            if dressUp:IsVisible() then ShiftDressUp() end
        end)
    end

end)
