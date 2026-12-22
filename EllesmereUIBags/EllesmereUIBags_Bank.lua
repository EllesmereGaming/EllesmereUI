if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Bank.lua
--  Bank UI module - opens when interacting with a banker NPC
--  Visually matches the Bags module with sidebar, search, and sorting
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local ns = select(2, ...)  -- helpers shared with EllesmereUIBags.lua and the EUI_Bags_*.lua files (loaded first)
local GetItemInfo = C_Item.GetItemInfo
local GetItemInfoInstant = C_Item.GetItemInfoInstant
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
local HEADER_H    = 35
local FOOTER_H    = 32
local SIDEBAR_W   = 160
local SIDEBAR_W_COLLAPSED = 32
local SIDEBAR_BTN_H   = 26
local SIDEBAR_ICON_SIZE = 18
local SIDEBAR_PAD = 2
-- Grid columns and window height; the resize grip saves both
local function GetBankColumns() return BP().bankColumns or 14 end
local function GetBankHeight() return BP().bankHeight or 500 end
local SCROLLBAR_HIT_W = 16

-- Runtime state
local _selectedView = 0   -- 0 = All Bank Tabs, -1 = OneBank, -2 = All Warbank, -3 = OneWarbank, >0 = tab index
local _allTabs = {}        -- populated on bank open: { bagID, name, isWarband, numSlots, icon, depositFlags }
local _warbandOnly = false -- true when opened via portable warbank (AccountBanker interaction)
-- Category sidebar selection. nil = a normal view/tab is showing; otherwise
-- { group = "<group name>" } or { key = "<category _defaultName>", detail = "<bucket label>" }.
-- Keyed by _defaultName rather than list index so a drag-reorder in the bags
-- sidebar cannot silently repoint the bank selection at another category.
local _catSel = nil
local _catIndex = nil      -- rebuilt every refresh; see BuildBankCategoryIndex
-- { view, cat } the player had before a portable warbank forced a warband view;
-- the next normal bank open puts it back.
local _viewBeforeWarband = nil

-- The view or tab the bank acts on (deposits, sorting, the footer, the bags'
-- dimming). An open category covers both banks, so none is current and it reads as
-- All Bank Tabs; a portable warbank has no other bank and keeps its view.
local function CurrentView()
    if _catSel and not _warbandOnly then return 0 end
    return _selectedView
end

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
function ns.AskRefundDrop(destBag, destSlot, testOnly)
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
    local function Still(bag, slot, itemGUID)
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        return C_Item.DoesItemExist(loc) and C_Item.GetItemGUID(loc) == itemGUID and not C_Item.IsLocked(loc)
    end
    AskRefund(END_REFUND, function()
        if not (Still(srcBag, srcSlot, guid) and Still(stakeBag, stakeSlot, stakeGUID)) then return end
        if part then
            C_Container.SplitContainerItem(srcBag, srcSlot, part)
        else
            C_Container.PickupContainerItem(srcBag, srcSlot)
        end
        if CursorHasItem() then C_Container.PickupContainerItem(destBag, destSlot) end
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
local GetUpgradeTrack = EUI.GetUpgradeTrack
local ITEM_CLASS_WEAPON = Enum.ItemClass.Weapon
local ITEM_CLASS_ARMOR  = Enum.ItemClass.Armor
local function IsGearItem(itemLink)
    if not itemLink then return false end
    local _, _, _, _, _, classID = GetItemInfoInstant(itemLink)
    return classID == ITEM_CLASS_WEAPON or classID == ITEM_CLASS_ARMOR
end
local function GetItemLevelAtLocation(loc, itemLink)
    if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
        local level = C_Item.GetCurrentItemLevel(loc)
        if level and level > 0 then return level end
    end
    return itemLink and C_Item.GetDetailedItemLevelInfo(itemLink) or nil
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
                    tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = td.name or EUI.Lf("Bank Tab %1$d", i), icon = icon, depositFlags = td.depositFlags or 0 }
                end
            end
        end
    else
        for i, bagID in ipairs(CHARACTER_BANK_BAGS) do
            local numSlots = C_Container.GetContainerNumSlots(bagID)
            if numSlots > 0 then
                tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EUI.Lf("Bank Tab %1$d", #tabs + 1), icon = GetFallbackIcon(bagID), depositFlags = 0 }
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
                    local name = td.name or EUI.Lf("Tab %1$d", i)
                    local icon = td.icon
                    if not icon or icon == 134400 then icon = GetFallbackIcon(bagID) end
                    tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EUI.L("Warbank") .. " " .. name, shortName = name, icon = icon, depositFlags = td.depositFlags or 0 }
                end
            end
        end
    else
        for i, bagID in ipairs(WARBAND_BANK_BAGS) do
            local numSlots = C_Container.GetContainerNumSlots(bagID)
            if numSlots > 0 then
                tabs[#tabs + 1] = { bagID = bagID, numSlots = numSlots, name = EUI.L("Warbank") .. " " .. EUI.Lf("Tab %1$d", #tabs + 1), icon = GetFallbackIcon(bagID), depositFlags = 0 }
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
header:SetHeight(HEADER_H)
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
    -- gold, plus silver and copper if there's any (the warbank takes both)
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
        depositItemsBtn:SetShown(not noTab and C_Bank.DoesBankTypeSupportAutoDeposit(depositItemsBtn._bankType))
        -- Warband gold and its buttons only where the client has a usable Warband bank
        -- (WoW Forever has none); without them the item button takes the right edge.
        -- Shown, hidden and re-anchored only when that answer changes.
        local acct = Enum.BankType.Account
        local moneyOk = (C_Bank.CanViewBank(acct) and C_Bank.DoesBankTypeSupportMoneyTransfer(acct)) and true or false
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
    if button == "LeftButton" and not BP().bankWindowLocked then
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
                newName = parent.fallbackName or EUI.Lf("Tab %1$d", parent.tabId)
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
            local prefix = EUI.L("Warbank") .. " "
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

-------------------------------------------------------------------------------
--  Sidebar
-------------------------------------------------------------------------------
local sidebar = CreateFrame("Frame", nil, EUI_Bank)
sidebar._leftInset = 0
local function GetBankSidebarContentWidth()
    return GetBankSidebarWidth() - sidebar._leftInset
end
sidebar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
sidebar:SetPoint("BOTTOMLEFT", EUI_Bank, "BOTTOMLEFT", 0, FOOTER_H)
sidebar:SetWidth(GetBankSidebarContentWidth())
local sidebarBg = sidebar:CreateTexture(nil, "BACKGROUND", nil, 2)
sidebarBg:SetAllPoints(); sidebarBg:SetColorTexture(0, 0, 0, 0.25)

-- Right-edge separator
do
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local sidebarSep = sidebar:CreateTexture(nil, "ARTWORK")
    sidebarSep:SetWidth(px)
    sidebarSep:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", 0, 0)
    sidebarSep:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", 0, 0)
    sidebarSep:SetColorTexture(0.15, 0.15, 0.15, 1)
    sidebar.separator = sidebarSep
end

-- Secure purchase buttons: inherit BankPanelPurchaseButtonScriptTemplate so
-- PurchaseBankTab() runs in Blizzard's secure context, not ours.
local _purchaseBtnChar, _purchaseBtnWarband
do
    local function MakeSecurePurchaseBtn(bankType)
        local b = CreateFrame("Button", nil, sidebar, "BankPanelPurchaseButtonScriptTemplate")
        b:SetAttribute("overrideBankType", bankType)
        b:SetFrameStrata(sidebar:GetFrameStrata())
        b:SetFrameLevel(sidebar:GetFrameLevel() + 20)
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
    _purchaseBtnChar:SetFrameLevel(sidebar:GetFrameLevel() + 20)
    _purchaseBtnWarband:SetFrameLevel(sidebar:GetFrameLevel() + 20)
    self:RepinIconLevels()
end

-- As EUI_Bags:RepinIconLevels, for the bank's own buttons
function EUI_Bank:RepinIconLevels()
    ns.PinItemPool(self._bankSlots, self, "_slotPinLevel")
    ns.ResyncListRowLevels()
end

-- Sidebar header: "Tabs" label + collapse arrow
local sidebarHdr, collapseBtn, UpdateBankCollapseArrow = ns.CreateSidebarHeader(sidebar, EllesmereUI.L("Tabs"), "bankSidebarCollapsed")

-- With Anchor to Corner a window keeps the edges of the corner it holds by
-- its anchor (a right corner: its right edge). Without it, a window right of
-- the screen's middle is shifted by what its right edge moved (nothing when
-- its own anchor held it).
collapseBtn:SetScript("OnClick", function()
    local oldRight
    if not ns.WindowCornerOn() then
        local center = EUI_Bank:GetCenter()
        local screenW = UIParent:GetWidth()
        if center and screenW and center > screenW / 2 then oldRight = EUI_Bank:GetRight() end
    end

    BP().bankSidebarCollapsed = not BP().bankSidebarCollapsed
    UpdateBankCollapseArrow()
    sidebar:SetWidth(GetBankSidebarContentWidth())
    EUI_Bank:RefreshBank()

    local newRight = oldRight and EUI_Bank:GetRight()
    if newRight and math.abs(oldRight - newRight) > 0.5 then
        local shift = oldRight - newRight
        local point, rel, relPoint, x, y = EUI_Bank:GetPoint()
        EUI_Bank:ClearAllPoints()
        EUI_Bank:SetPoint(point, rel, relPoint, x + shift, y)
        ns.StoreSpot(EUI_Bank, "bankPosition", { point = point, relativePoint = relPoint, x = x + shift, y = y })
    end
end)

-- Sidebar scroll frame (below header, fills rest of sidebar)
local sidebarSF = CreateFrame("ScrollFrame", nil, sidebar)
EUI_Bank._sidebarSF = sidebarSF  -- an alt's tabs get drawn over this
sidebarSF:SetPoint("TOPLEFT", sidebarHdr, "BOTTOMLEFT", 0, 0)
sidebarSF:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", 0, 0)
sidebarSF:EnableMouseWheel(true)
local sidebarChild = CreateFrame("Frame", nil, sidebarSF)
sidebarChild:SetSize(GetBankSidebarContentWidth(), 1)
sidebarSF:SetScrollChild(sidebarChild)

local SIDEBAR_SCROLL_STEP = 28
sidebarSF:SetScript("OnMouseWheel", function(self, delta)
    local maxScroll = sidebarChild:GetHeight() - self:GetHeight()
    if maxScroll <= 0 then return end
    local cur = self:GetVerticalScroll()
    local newVal = math.max(0, math.min(maxScroll, cur - delta * SIDEBAR_SCROLL_STEP))
    self:SetVerticalScroll(newVal)
end)

local _sidebarBtns = {}
-- _selectedView and _allTabs moved to top of file for scope access

-------------------------------------------------------------------------------
--  Scroll Frame + Scrollbar
-------------------------------------------------------------------------------
local sf = CreateFrame("ScrollFrame", nil, EUI_Bank)
sf:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", GetBankSidebarWidth(), -HEADER_H)
sf:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", -1, FOOTER_H)
sf:EnableMouseWheel(true)
local child = CreateFrame("Frame", nil, sf)
child:SetWidth(1); child:SetHeight(1)
child:EnableMouse(false)
sf:SetScrollChild(child)

-- Track (always visible when content scrolls)
local track, thumb, UpdateThumb = ns.AttachGridScrollbar(EUI_Bank, sf, false, true)
track:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -1, -1)
track:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", -1, FOOTER_H)

EUI_Bank._scrollFrame = sf
EUI_Bank._scrollChild = child
EUI_Bank._scrollTrack = track
EUI_Bank._scrollThumb = thumb
EUI_Bank._updateThumb = UpdateThumb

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
        prompt:SetPoint("TOPLEFT", sf, "TOPLEFT", 0, 0)
        prompt:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, 0)
        prompt:SetFrameLevel(sf:GetFrameLevel() + 10)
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

-------------------------------------------------------------------------------
--  Button Pool
-------------------------------------------------------------------------------
local _bankSlots = {}
local _bankSlotIdx = 0
EUI_Bank._bankSlots = _bankSlots

--- Returns the bagID of the currently selected bank tab, or nil if viewing
--- "All Tabs" / "OneBank" or a category (in which case default Blizzard routing applies).
--- For aggregate warband views (-2, -3), returns the first warband tab
--- with an empty slot so right-click deposits go to warband, not character bank.
function EUI_Bank:GetSelectedTabBagID()
    local view = CurrentView()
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

--- Bags an Auto Split from srcBag may fill: the source tab first, then the
--- other tabs of the same bank type. Character and warband slots never mix.
function EUI_Bank:GetSplitTargetBags(srcBag)
    local targets = { srcBag }
    local isWarband = false
    for _, tab in ipairs(_allTabs) do
        if tab.bagID == srcBag then isWarband = tab.isWarband end
    end
    for _, tab in ipairs(_allTabs) do
        if tab.bagID ~= srcBag and tab.isWarband == isWarband then
            targets[#targets + 1] = tab.bagID
        end
    end
    return targets
end

--- Returns true if the current view is any warband view (all warbank,
--- onewarbank, or an individual warband tab).
function EUI_Bank:IsWarbandView()
    local view = CurrentView()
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
        if EUI_Bank:IsVisible() then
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
--  the next deposit picks a different slot.  Items that are still locked from
--  a prior move get queued and re-processed on the next BAG_UPDATE.
-------------------------------------------------------------------------------
local _transferQueue = {}       -- { {bag, slot}, ... }
local _allocatedSlots = {}      -- [bagID*1000+slot] = true
local _transferEventFrame

local function WipeTransferState()
    wipe(_transferQueue)
    wipe(_allocatedSlots)
    if _transferEventFrame then
        _transferEventFrame:UnregisterAllEvents()
    end
end

local function IsSlotAllocated(bagID, slot)
    return _allocatedSlots[bagID * 1000 + slot]
end

local function AllocateSlot(bagID, slot)
    _allocatedSlots[bagID * 1000 + slot] = true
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
    local view = CurrentView()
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
        -- Pass 2: first empty slot in any warband tab
        if not targetSlot then
            for _, tab in ipairs(_allTabs) do
                if tab.isWarband then
                    local numSlots = C_Container.GetContainerNumSlots(tab.bagID)
                    for slot = 1, numSlots do
                        if not IsSlotAllocated(tab.bagID, slot) then
                            if not C_Container.GetContainerItemInfo(tab.bagID, slot) then
                                targetBag, targetSlot = tab.bagID, slot
                                break
                            end
                        end
                    end
                    if targetSlot then break end
                end
            end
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
        AllocateSlot(targetBag, targetSlot)
    end
    C_Container.PickupContainerItem(srcBag, srcSlot)
    C_Container.PickupContainerItem(targetBag, targetSlot)
    return true
end

local function DrainQueue()
    -- Clear allocations for slots that now have items (transfer completed)
    for key in pairs(_allocatedSlots) do
        local bagID = math.floor(key / 1000)
        local slot = key % 1000
        if C_Container.GetContainerItemInfo(bagID, slot) then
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

-- A slot or row skipped in combat is filled by one refresh at combat end
-- (RefreshBank returns while the bank is closed).
local function RetryBankRefresh()
    -- the skipped slots' items: an item-event pass, it may hold
    if EUI_Bank:IsVisible() then ns.Hold.events.bank = true end
    EUI_Bank:RefreshBank()
end
local function QueueBankRetry()
    ns.CombatQueue.Defer("bankRetry", RetryBankRefresh)
end

-- The cursor's item placed on a bank slot or row, by a drag or by a click. A click
-- goes on to Blizzard's handler after the refund question took the item off the
-- cursor, so whatever that handler picked up from the slot goes back.
local HookBankDrops
do
    local askedSlot
    local function OnReceiveDrag(self)
        local bagID, slotID = self:GetParent():GetID(), self:GetID()
        if not ns.AskRefundDrop(bagID, slotID) then C_Container.PickupContainerItem(bagID, slotID) end
    end
    local function PreClick(self, button)
        if button == "LeftButton" and not IsModifiedClick()
            and ns.AskRefundDrop(self:GetParent():GetID(), self:GetID()) then
            askedSlot = self
        end
    end
    local function OnClick(self)
        if askedSlot == self then
            askedSlot = nil
            ClearCursor()
        end
    end
    function HookBankDrops(btn)
        btn:SetScript("OnReceiveDrag", OnReceiveDrag)
        btn:HookScript("PreClick", PreClick)
        btn:HookScript("OnClick", OnClick)
    end
end

-- Never created in combat (tainted secure button); the slot is skipped instead.
local function GetOrCreateBankSlot(idx)
    if _bankSlots[idx] then return _bankSlots[idx] end
    if InCombatLockdown() then QueueBankRetry(); return nil end
    local slotParent = CreateFrame("Frame", nil, EUI_Bank)
    ns.SizeSlot(slotParent)
    local btn = CreateFrame("ItemButton", nil, slotParent, "ContainerFrameItemButtonTemplate")
    ns.PinItemButton(btn, EUI_Bank)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    btn:HookScript("PostClick", function(self)
        EUI_Bags.ShowStackSplitter(self, EUI_Bank:GetSplitTargetBags(self:GetParent():GetID()), EUI_Bank)
    end)

    HookBankDrops(btn)

    ns.SkinItemButton(btn, { flatHighlight = true })

    -- Empty bg
    ns.GetBagSlotBackground(btn)

    _bankSlots[idx] = btn
    return btn
end

-------------------------------------------------------------------------------
--  List view (bankListView): rows from EllesmereUIBags_List.lua
-------------------------------------------------------------------------------
local _bankRows = {}
EUI_Bank._bankRows = _bankRows  -- mark mode hit-tests the bank's rows too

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

-- Never created in combat (tainted secure button); the row is skipped instead.
local function GetOrCreateBankRow(idx)
    if _bankRows[idx] then return _bankRows[idx] end
    if InCombatLockdown() then QueueBankRetry(); return nil end
    local btn = ns.CreateListRow(EUI_Bank)
    btn:HookScript("PostClick", function(self)
        EUI_Bags.ShowStackSplitter(self, EUI_Bank:GetSplitTargetBags(self:GetParent():GetID()), EUI_Bank)
    end)
    HookBankDrops(btn)
    _bankRows[idx] = btn
    return btn
end

-- Rebuilds a grid layout as list rows: empty slots dropped, each run of items
-- sorted by the list column sort, headers with no rows under them dropped.
-- Rows start at listX; headers keep their indent from startX.
-- Returns the new layout and its bottom y.
local function ToListLayout(layout, startX, listX)
    local ROW_H = ns.ListRowH()
    local forever = ns.BagsForever()
    ns.ListSortSetup()
    -- Upgrade tracks only while the Track column shows or sorts the list
    local wantTrack = GetUpgradeTrack and ns.ListUsesColumn("track")
    local out, run = {}, {}
    local function Flush()
        table.sort(run, ns.ListCompare)
        for i, d in ipairs(run) do
            out[#out + 1] = { isRow = true, data = d, stripe = i % 2 == 0 }
        end
        wipe(run)
    end
    for _, e in ipairs(layout) do
        local info = e._cachedInfo
        if e.isHeader then
            Flush()
            out[#out + 1] = e
        elseif info and info.hyperlink then
            local link = info.hyperlink
            local d = { bag = e.bagID, slot = e.slot, info = info, itemLink = link }
            if forever then
                d._isQuest, d._isQuestStarter = ns.GetSlotQuestFlags(e.bagID, e.slot)
            end
            d._isGear = IsGearItem(link)
            if d._isGear then
                d._giIlvl = GetItemLevelAtLocation(ItemLocation:CreateFromBagAndSlot(e.bagID, e.slot), link)
                -- Track column, same rule as the bags scan
                if wantTrack then
                    local rankText, trackColor = GetUpgradeTrack(link)
                    if rankText ~= "" then
                        d._giTrackRank, d._giTrackColor = rankText, trackColor
                    else
                        d._giTrackColor = EUI.GetCraftedTrackColor(link)
                    end
                end
            end
            local cdS, cdD, cdE = C_Container.GetContainerItemCooldown(e.bagID, e.slot)
            if cdE and cdE ~= 0 and cdS > 0 and cdD > 0 then d._cdStart, d._cdDuration = cdS, cdD end
            ns.StampListItem(d)
            run[#run + 1] = d
        end
    end
    Flush()

    local placed, y = {}, -6
    for i, e in ipairs(out) do
        if e.isRow then
            e.x, e.y = listX, y
            y = y - ROW_H
            placed[#placed + 1] = e
        else
            local depth = e.depth or 0
            local keep = false
            for j = i + 1, #out do
                local n = out[j]
                if n.isRow then keep = true; break end
                if (n.depth or 0) <= depth then break end
            end
            if keep then
                if placed[#placed] and placed[#placed].isRow then y = y - 6 end
                e.x, e.y = e.x - startX + listX, y
                y = y - (depth == 0 and 22 or 18)
                placed[#placed + 1] = e
            end
        end
    end
    return placed, y
end

-------------------------------------------------------------------------------
--  Compact view (bankCompactView): groups laid out by EllesmereUIBags_Compact.lua
-------------------------------------------------------------------------------
-- Rebuilds a grid layout as the Compact display: the same entries, each group
-- a block in bands (EllesmereUIBags_Compact.lua), its label in the band above
-- its first column. Returns the layout, its bottom y, and the px width it
-- gives the grid (nil for the grid's own; see CompactPack's out.contentW).
-- Filled in further down (RefreshBank's hold helpers); ToCompactLayout reads its keys
local BankHold = {}
local ToCompactLayout
do
    local size, labelW, labelText, labelEntry = {}, {}, {}, {}
    local planW  -- the planner's label widths while the hold is on, made on first use
    local out
    -- One label entry per pooled label, built once with every field and reused:
    -- it takes its group's header entry's place in the layout, so the header
    -- tables the view builders make per refresh never grow
    local labelEntries = {}
    -- Label size of the bank's top-level headers
    local LABEL_SIZE = 11
    ToCompactLayout = function(layout, startX, columns)
        if not out then out = ns.CompactNewOut() end
        local pool = EUI_Bank._compactLabels
        if not pool then pool = {}; EUI_Bank._compactLabels = pool end
        ns.CompactHideLabels(pool, 1)
        local n = ns.CompactSegmentLayout(layout, size, labelText, labelEntry)
        local bandH = ns.CompactBandHeight(LABEL_SIZE)
        local holdKeys = BankHold.on and BankHold.keys
        if holdKeys and not planW then planW = {} end
        local k = 0
        for g = 1, n do
            local text = labelText[g]
            if text then
                k = k + 1
                labelW[g] = ns.CompactMeasureLabel(ns.CompactLabel(pool, k, EUI_Bank), text, LABEL_SIZE)
                if holdKeys then
                    -- labelEntry[g] is still the group's header here
                    local key, Hold = holdKeys[labelEntry[g].headerIdx], ns.Hold
                    -- "Empty Slots (N)" grows while held: room for the view's slot count, plus a digit
                    planW[g] = key and Hold.PlanW("bank", key, labelW[g], text, LABEL_SIZE,
                        key == Hold.EMPTY and BankHold.digits + 1 or nil) or labelW[g]
                end
                local le = labelEntries[k]
                if not le then
                    le = { isHeader = true, compact = true, headerIdx = k,
                           label = text, textW = 0, x = 0, y = 0, w = 0, h = bandH, bw = 0 }
                    labelEntries[k] = le
                end
                labelEntry[g] = le
            else
                labelW[g] = 0
                if holdKeys then planW[g] = 0 end
            end
        end
        local _, _, bottomY = ns.CompactPack(size, holdKeys and planW or labelW, n, columns, bandH, -6, out)
        local cellX, cellY = out.cellX, out.cellY
        local li, ci = 0, 0
        for g = 1, n do
            local le = labelEntry[g]
            if le then
                li = li + 1
                layout[li] = le
                le.label = labelText[g]
                le.textW = labelW[g]
                le.x = startX + out.groupX[g]
                le.y = out.groupY[g]
                le.w = out.labelRoom[g]
                le.h = bandH
                le.bw = out.groupW[g]  -- the divider runs to the block's right edge
            end
            for _ = 1, size[g] do
                li, ci = li + 1, ci + 1
                local e = layout[li]
                e.x = startX + cellX[ci]
                e.y = cellY[ci]
            end
        end
        return layout, bottomY, out.contentW
    end
end

-------------------------------------------------------------------------------
--  Expansion nesting (OneBank / OneWarbank)
--  Bucket logic follows EUI_Bags_Data.lua, with one deliberate difference: the
--  bags side forces every item of ilvl >= 180 into the current expansion
--  before reading the real expansion ID. A bank holds years of gear, so that
--  misfiles most of it --
--  here the expansion ID from C_Item.GetItemInfo always wins.
-------------------------------------------------------------------------------
-- the keystone files under the expansion the game runs (its dungeons rotate
-- with each season), on retail and WoW Forever alike
local EXPANSION_ID_OVERRIDES = {
    [180653] = "current",
}

local function GetItemExpansionIDFromLink(itemLink)
    if not itemLink then return nil end
    local itemID = tonumber(itemLink:match("item:(%d+)")) or tonumber(itemLink:match("keystone:(%d+)"))
    local over = itemID and EXPANSION_ID_OVERRIDES[itemID]
    if over then
        return over == "current" and ns.CurrentExpansion() or over
    end
    if C_Item and C_Item.GetItemInfo then
        local _, _, _, _, _, _, _, _, _, _, _, _, _, _, expID = C_Item.GetItemInfo(itemLink)
        return expID
    end
    return select(15, GetItemInfo(itemLink))
end

-- sortKey: higher = newer expansion, shown first. Unknown / uncached last.
local EXP_KEY_UNKNOWN = -999
local EXP_KEY_EMPTY   = -1000

local function GetExpansionBucketKeyAndLabel(itemLink)
    local expID = GetItemExpansionIDFromLink(itemLink)
    if expID == nil then
        return EXP_KEY_UNKNOWN, (UNKNOWN or EllesmereUI.L("Unknown"))
    end
    local id = tonumber(expID)
    if id == nil then
        return EXP_KEY_UNKNOWN, (UNKNOWN or EllesmereUI.L("Unknown"))
    end
    -- Classic-era sentinel from some clients / items
    if id == 254 or id == 255 then
        local name = _G["EXPANSION_NAME0"] or EllesmereUI.L("Classic")
        return 0, name
    end
    local name = _G["EXPANSION_NAME" .. id]
    if name and name ~= "" then
        return id, name
    end
    if id == 11 then return id, "Midnight" end
    return id, EllesmereUI.Lf("Expansion %1$d", id)
end

-- Sub-bucket by item subclass: Recipe/Profession subclasses are the professions
-- themselves (Herbalism, Mining, ...), Tradegoods subclasses are the material
-- families (Herb, Cloth, Metal & Stone), Consumable subclasses are Potion /
-- Flask / Food. GetItemInfoInstant reads the local client DB, so unlike
-- GetItemInfo it answers on the first bank open.
local function GetSubTypeBucket(link)
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(link)
    if classID == nil then return "__other__", EllesmereUI.L("Other"), true end
    local name
    if C_Item and C_Item.GetItemSubClassInfo then
        name = C_Item.GetItemSubClassInfo(classID, subclassID or 0)
    end
    if (not name or name == "") and _G.GetItemSubClassInfo then
        name = _G.GetItemSubClassInfo(classID, subclassID or 0)
    end
    if not name or name == "" then
        name = select(7, GetItemInfo(link))
    end
    if not name or name == "" then
        return "__other__", EllesmereUI.L("Other"), true
    end
    return name, name, false
end

-- Sub-bucket by equipment slot. Condensed port of GetArmorySlotBucket in
-- EUI_Bags_Data.lua so gear sorts head-to-feet, then weapons, in both windows.
local ARMORY_SLOT_KEYS = {
    INVTYPE_HEAD     = { 10,  "INVTYPE_HEAD" },
    INVTYPE_NECK     = { 20,  "INVTYPE_NECK" },
    INVTYPE_SHOULDER = { 30,  "INVTYPE_SHOULDER" },
    INVTYPE_CLOAK    = { 40,  "INVTYPE_CLOAK" },
    INVTYPE_CHEST    = { 50,  "INVTYPE_CHEST" },
    INVTYPE_ROBE     = { 50,  "INVTYPE_CHEST" },
    INVTYPE_BODY     = { 60,  "INVTYPE_BODY" },
    INVTYPE_TABARD   = { 70,  "INVTYPE_TABARD" },
    INVTYPE_WRIST    = { 80,  "INVTYPE_WRIST" },
    INVTYPE_HAND     = { 90,  "INVTYPE_HAND" },
    INVTYPE_WAIST    = { 100, "INVTYPE_WAIST" },
    INVTYPE_LEGS     = { 110, "INVTYPE_LEGS" },
    INVTYPE_FEET     = { 120, "INVTYPE_FEET" },
    INVTYPE_FINGER   = { 140, "INVTYPE_FINGER" },
    INVTYPE_TRINKET  = { 150, "INVTYPE_TRINKET" },
}
local ARM_WAND     = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Wand) or 19
local ARM_BOW      = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Bows) or 2
local ARM_GUN      = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Guns) or 3
local ARM_CROSSBOW = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Crossbow) or 18
local ARM_COSMETIC = Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cosmetic

local function GetSlotBucket(link)
    local _, _, _, equipSlot, _, classID, subclassID = GetItemInfoInstant(link)
    if classID == Enum.ItemClass.Armor and ARM_COSMETIC and subclassID == ARM_COSMETIC then
        return 130, EllesmereUI.L("Cosmetic"), false
    end
    equipSlot = equipSlot or ""
    if equipSlot == "INVTYPE_WEAPONOFFHAND" or equipSlot == "INVTYPE_HOLDABLE" or equipSlot == "INVTYPE_SHIELD" then
        return 180, EllesmereUI.L("OH"), false
    end
    if classID == Enum.ItemClass.Weapon then
        if subclassID == ARM_WAND then return 170, EllesmereUI.L("1H"), false end
        if subclassID == ARM_BOW or subclassID == ARM_GUN or subclassID == ARM_CROSSBOW then
            return 190, _G["INVTYPE_RANGED"] or EllesmereUI.L("Ranged"), false
        end
        if equipSlot == "INVTYPE_2HWEAPON" then return 160, EllesmereUI.L("2H"), false end
        if equipSlot == "INVTYPE_RANGED" or equipSlot == "INVTYPE_RANGEDRIGHT" then
            return 190, _G["INVTYPE_RANGED"] or EllesmereUI.L("Ranged"), false
        end
        if equipSlot == "INVTYPE_WEAPON" or equipSlot == "INVTYPE_WEAPONMAINHAND" then
            return 170, EllesmereUI.L("1H"), false
        end
    end
    local entry = ARMORY_SLOT_KEYS[equipSlot]
    if entry then return entry[1], _G[entry[2]] or equipSlot, false end
    return 999, EllesmereUI.L("Other"), true
end

-- slotList entries are { bagID, slot, _cachedInfo }. mode is "expansion",
-- "type" or "slot". Empty slots have no _cachedInfo and always collect into a
-- single trailing bucket rather than landing under Unknown / Other.
local function BuildBankBuckets(slotList, mode)
    local byKey, list = {}, {}
    local setCats = mode == "set" and _G.EUI_CategoryManager:GetCategories()
    for _, s in ipairs(slotList) do
        local link = s._cachedInfo and s._cachedInfo.hyperlink
        local k, label, isOther, icon
        if not link then
            k, label, isOther = EXP_KEY_EMPTY, EllesmereUI.L("Empty Slots"), false
        elseif setCats then
            -- Nested set gear: one bucket per set, stamped by BuildCategoryBuckets
            local sc = s._setIdx and setCats[s._setIdx]
            if sc then
                k, label, isOther, icon = s._setIdx, sc.name, false, sc.icon
            else
                k, label, isOther = "__other__", EllesmereUI.L("Other"), true
            end
        elseif mode == "type" then
            k, label, isOther = GetSubTypeBucket(link)
        elseif mode == "slot" then
            k, label, isOther = GetSlotBucket(link)
        else
            k, label = GetExpansionBucketKeyAndLabel(link)
            isOther = (k == EXP_KEY_UNKNOWN)
        end
        local b = byKey[k]
        if not b then
            b = { key = k, label = label, isOther = isOther, icon = icon,
                  isEmpty = (link == nil), slots = {} }
            byKey[k] = b
            list[#list + 1] = b
        end
        b.slots[#b.slots + 1] = s
    end
    -- Empty slots last, then unknown/other, then per-mode order. Keys can be
    -- numbers or strings depending on mode, so never compare across buckets
    -- until those two flags have been settled.
    table.sort(list, function(a, b)
        if a.isEmpty ~= b.isEmpty then return b.isEmpty end
        if a.isOther ~= b.isOther then return b.isOther end
        if a.isEmpty or a.isOther then return a.label < b.label end
        if mode == "type" then return a.label < b.label end
        if mode == "slot" or mode == "set" then return a.key < b.key end
        return a.key > b.key   -- expansion: newest first
    end)
    return list
end

-- The deepest level, applied inside a category once expansion and category
-- headers are already placed. Gear splits by equipment slot, crafting and
-- consumables by item subclass (which is what separates Herbalism from Mining,
-- or Potions from Flasks). Categories absent from this table are not split --
-- expansion is its own top level now, so re-splitting on it would be circular.
local CATEGORY_DETAIL_MODE = {
    ["Armor"]              = "slot",
    ["Weapons / Trinkets"] = "slot",
    ["Item Set Gear"]      = "slot",
    ["Professions"]        = "type",
    ["Trade Goods"]        = "type",
    ["Gear Enhancements"]  = "type",
    ["Consumables"]        = "type",
    ["Miscellaneous"]      = "type",
}

local function DetailModeForCategory(cat)
    -- Nested set gear splits by set, the way the bags nest them
    if cat and cat.isSetGear and not cat.isEquipSet and _G.EUI_CategoryManager:FoldSetChildren(true) then
        return "set"
    end
    return CATEGORY_DETAIL_MODE[cat and cat._defaultName or ""]
end

-- Category buckets in CategoryManager order. Returns nil when that module is
-- unavailable so callers can fall back. Slots with no item are never passed in.
local function BuildCategoryBuckets(slotList)
    local CM = _G.EUI_CategoryManager
    if not CM or not CM.ClassifyAll or not CM.GetCategories then return nil end
    local items = {}
    for _, sl in ipairs(slotList) do
        local info = sl._cachedInfo
        items[#items + 1] = {
            info = info, itemLink = info.hyperlink,
            bag = sl.bagID, slot = sl.slot, _slotRef = sl,
        }
    end
    CM:ClassifyAll(items)
    local cats = CM:GetCategories()
    -- Nested set gear: set items go to Item Set Gear, each stamped with its set
    local anchorIdx
    if CM:FoldSetChildren(true) then
        for i, c in ipairs(cats) do
            if c.isSetGear and not c.isEquipSet then anchorIdx = i; break end
        end
    end
    local byCat = {}
    for _, d in ipairs(items) do
        local ci = d.categoryIndex
        d._slotRef._setIdx = nil
        if anchorIdx and ci and cats[ci] and cats[ci].isEquipSet then
            d._slotRef._setIdx = ci
            ci = anchorIdx
        end
        if ci then
            local t = byCat[ci]
            if not t then t = {}; byCat[ci] = t end
            t[#t + 1] = d._slotRef
        end
    end
    local out = {}
    for ci, cat in ipairs(cats) do
        local list = byCat[ci]
        if list and #list > 0 then
            out[#out + 1] = { cat = cat, label = cat.name or "?", slots = list }
        end
    end
    return out
end

-- Mark each slot with the bucket it landed in, so a later split by expansion can
-- regroup the same slots instead of classifying them again. ClassifyAll rebuilds
-- the equipment-set lookup every call, which is a fixed cost per call rather than
-- per item -- paying it once per expansion bucket is what this avoids.
local function ClassifyOnce(slotList)
    local cbs = BuildCategoryBuckets(slotList)
    if not cbs then return nil end
    for ci, cb in ipairs(cbs) do
        for _, sl in ipairs(cb.slots) do sl._catBucket = ci end
    end
    return cbs
end

-- The categories present in one subset of an already-classified list, kept in the
-- order ClassifyOnce produced.
local function RegroupByCategory(cbs, slotList)
    local byIdx = {}
    for _, sl in ipairs(slotList) do
        local ci = sl._catBucket
        if ci then
            local t = byIdx[ci]
            if not t then t = {}; byIdx[ci] = t end
            t[#t + 1] = sl
        end
    end
    local out = {}
    for ci, cb in ipairs(cbs) do
        local list = byIdx[ci]
        if list and #list > 0 then
            out[#out + 1] = { cat = cb.cat, label = cb.label, slots = list }
        end
    end
    return out
end

-- One classification pass per refresh, shared by the sidebar (entry counts) and
-- the grid (filtered slot lists) so the two can never disagree. Returns nil if
-- the CategoryManager is unavailable, which makes every caller fall back.
local function BuildBankCategoryIndex(tabs, passes)
    local slots = {}
    for _, tab in ipairs(tabs) do
        for slot = 1, tab.numSlots do
            local info = C_Container.GetContainerItemInfo(tab.bagID, slot)
            if info and info.hyperlink and (not passes or passes(tab.bagID, slot)) then
                slots[#slots + 1] = { bagID = tab.bagID, slot = slot, _cachedInfo = info }
            end
        end
    end
    local cbs = ClassifyOnce(slots)
    if not cbs then return nil end
    local idx = { list = cbs, byKey = {}, detailByKey = {} }
    for _, cb in ipairs(cbs) do
        local key = cb.cat._defaultName
        if key then
            idx.byKey[key] = cb
            local mode = DetailModeForCategory(cb.cat)
            if mode then
                local bs = BuildBankBuckets(cb.slots, mode)
                -- A single bucket is the whole category; no point offering it,
                -- except a set, which the bags list even when it is the only one.
                if #bs > 1 or mode == "set" then idx.detailByKey[key] = bs end
            end
        end
    end
    return idx
end

-- Slots behind the current sidebar selection.
local function GetSelectionSlots()
    if not _catSel or not _catIndex then return nil end
    if _catSel.group then
        local out = {}
        for _, cb in ipairs(_catIndex.list) do
            if cb.cat.groupName == _catSel.group then
                for _, sl in ipairs(cb.slots) do out[#out + 1] = sl end
            end
        end
        return out
    end
    local cb = _catIndex.byKey[_catSel.key]
    if not cb then return {} end
    if _catSel.detail then
        local bs = _catIndex.detailByKey[_catSel.key]
        if bs then
            for _, b in ipairs(bs) do
                if b.label == _catSel.detail then return b.slots end
            end
        end
        return {}
    end
    return cb.slots
end

-------------------------------------------------------------------------------
--  Category Headers
-------------------------------------------------------------------------------
local _bankHeaders = {}
local function GetOrCreateBankHeader(idx)
    if _bankHeaders[idx] then return _bankHeaders[idx] end
    local f = CreateFrame("Frame", nil, EUI_Bank)
    f:SetHeight(20)
    f._label = f:CreateFontString(nil, "OVERLAY")
    SetBankFont(f._label, 11)
    f._label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f._label:SetTextColor(0.7, 0.7, 0.7)
    f._label:SetJustifyH("LEFT")
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    f._line = f:CreateTexture(nil, "ARTWORK")
    f._line:SetHeight(px)
    f._line:SetPoint("LEFT", f._label, "RIGHT", 6, 0)
    f._line:SetPoint("RIGHT", f, "RIGHT", -SPACING, 0)
    f._line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
    _bankHeaders[idx] = f
    return f
end

local function DiscoverBankTabs()
    _allTabs = {}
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

-- Fast font size update for bank slots (mirrors bags RefreshTextSizes)
local function RefreshBankTextSizes()
    local countSize = BP().bagCountFontSize or 11
    local ilvlSize = BP().itemlevelFontSize or 12
    local bindTypeSize = BP().bagBindTypeFontSize or 11
    for _, btn in pairs(_bankSlots) do
        if btn.Count then EllesmereUI.ApplyIconTextFont(btn.Count, GetFont(), countSize, "bags") end
        if btn.ItemLevelText then btn.ItemLevelText:SetFont(GetFont(), ilvlSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.BindTypeText then btn.BindTypeText:SetFont(GetFont(), bindTypeSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.SetNameText then btn.SetNameText:SetFont(GetFont(), BP().bagSetNameFontSize or 9, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
    end
end
EUI_Bank.RefreshTextSizes = RefreshBankTextSizes

-- Fast icon-zoom update for bank slots (mirrors bags RefreshIconZoom)
local function RefreshBankIconZoom()
    local z = BP().bagItemIconZoom or 0.08
    for _, btn in pairs(_bankSlots) do
        if btn.icon then btn.icon:SetTexCoord(z, 1 - z, z, 1 - z) end
    end
end
EUI_Bank.RefreshIconZoom = RefreshBankIconZoom

local function CountUsedSlots(bagID, numSlots)
    local used = 0
    for slot = 1, numSlots do
        if C_Container.GetContainerItemInfo(bagID, slot) then used = used + 1 end
    end
    return used
end

-------------------------------------------------------------------------------
--  Refresh
-------------------------------------------------------------------------------
local _bankGripCfg = {
    step = SLOT_SIZE + SPACING, minCols = 8, minH = 300,
    getCols = GetBankColumns,
    getHeight = GetBankHeight,
    save = function(cols, h)
        BP().bankColumns, BP().bankHeight = cols, h
        UpdateThumb()
    end,
    finish = function() EUI_Bank:RefreshBank() end,
    posKey = "bankPosition",
    reset = function()
        local p = BP()
        p.bankColumns, p.bankHeight, p.bankListWidth = nil, nil, nil
        EUI_Bank:RefreshBank()
    end,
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

-- List View: free width in pixels (rows have no cell grid). It keeps the
-- default slot pitch: the slot sliders are for Grid and Compact
local LIST_PITCH = 38
local _bankListGripCfg = setmetatable({
    step = 1, relayoutStep = LIST_PITCH, minCols = 300,
    getCols = function() return BP().bankListWidth or GetBankColumns() * LIST_PITCH end,
    save = function(w, h)
        BP().bankListWidth, BP().bankHeight = w, h
        UpdateThumb()
    end,
}, { __index = _bankGripCfg })
-- a new slot size: grow-only widths start over, header lines take the new
-- inset and the bag bar lays out again
ns.OnSlotMetrics(function(m)
    _bankGripCfg.step = m[1] + m[2]
    _bankGripCfg.minCols = math.max(1, math.ceil(8 * 38 / (m[1] + m[2])))
    EUI_Bank._compactCols, EUI_Bank._compactW = nil, nil
    for _, f in pairs(_bankHeaders) do
        f._line:ClearAllPoints()
        f._line:SetPoint("LEFT", f._label, "RIGHT", 6, 0)
        f._line:SetPoint("RIGHT", f, "RIGHT", -m[2], 0)
    end
    if RefreshBankBags then RefreshBankBags() end
end)

-- Keep Layout While Taking Items Out in OneBank / OneWarbank (EUI_Bags_Hold.lua): held groups are
-- padded with real empty slots, so planner and renderer see ordinary slots; too few release the hold
do
    BankHold.on = false             -- this pass records or holds
    BankHold.held = false           -- this pass holds
    BankHold.short = false          -- a held group found too few empty slots
    BankHold.digits = 1             -- digits of the view's slot count
    local totals                    -- this pass's item totals
    local levelBuckets, levelKeys   -- depth -> that level's buckets in held order; their group keys
    local pads, padN, used, groupOut, restOut  -- pad candidates, how many handed out, which; outputs

    -- tabs: the OneBank / OneWarbank view's tabs, else nil. Off without grouping and
    -- with a search or sidebar selection (filled slots only: nothing to pad with)
    function BankHold.Pass(tabs, hasSearch)
        local hold = ns.Hold
        BankHold.on, BankHold.held = false, false
        if not hold.On("bank") then hold.BeginPass("bank"); return end
        local p = BP()
        if not tabs or hasSearch or _catSel or not (p.bankNestByExpansion or p.bankGroupByCategory) then
            hold.Release("bank")
            return
        end
        if not totals then
            totals = {}
            pads, used, groupOut, restOut = {}, {}, {}, {}
            levelBuckets, levelKeys = { [0] = {}, {}, {} }, { [0] = {}, {}, {} }
            BankHold.keys = {}  -- headerIdx -> group key, this pass
        end
        BankHold.on = true
    end

    -- Start of the grouped layout; returns the root key. slotList: every slot of the view
    function BankHold.Begin(slotList, empties)
        wipe(totals)
        for _, sl in ipairs(slotList) do
            local info = sl._cachedInfo
            local id = info and info.itemID
            if id then totals[id] = (totals[id] or 0) + (info.stackCount or 1) end
        end
        BankHold.held = ns.Hold.BeginPass("bank", totals)
        BankHold.short = false
        local digits, n = 1, #slotList
        while n >= 10 do digits, n = digits + 1, n / 10 end
        BankHold.digits = digits
        wipe(BankHold.keys); wipe(pads); wipe(used)
        -- pads: slots with no item info at all (a slot without a link is drawn
        -- from its info, so it cannot stand in for a gap)
        padN = 0
        for _, sl in ipairs(empties) do
            if sl._cachedInfo == nil then pads[#pads + 1] = sl end
        end
        return ""
    end

    -- One level's buckets in held order and their keys, in the arrays of depth (0-2, kept while
    -- inner levels run). list: read only, nil for a held split without buckets; cats: categories
    function BankHold.Level(pk, list, depth, cats)
        local out, keys = ns.Hold.Buckets("bank", pk, list or ns.Hold.NONE, levelBuckets[depth], "slots",
            cats and "cat" or "key", cats and "_defaultName")
        local outKeys = levelKeys[depth]
        for i = #keys + 1, #outKeys do outKeys[i] = nil end
        for i, key in ipairs(keys) do outKeys[i] = key end
        return out, outKeys
    end

    -- One group's slots: its items, then empty slots up to its held cells
    function BankHold.Group(key, list)
        local n = #list
        local cells = ns.Hold.Cells("bank", key, n)
        if cells <= n then return list end
        local out = groupOut
        wipe(out)
        for i = 1, n do out[i] = list[i] end
        for i = n + 1, cells do
            padN = padN + 1
            local sl = pads[padN]
            -- too few: RefreshBank releases the hold and lays out again
            if not sl then BankHold.short = true; break end
            out[i], used[sl] = sl, true
        end
        return out
    end

    -- The empty slots no group took, in slot order, at "Empty Slots"' held size
    function BankHold.Rest(empties)
        local out = restOut
        wipe(out)
        for _, sl in ipairs(empties) do
            if not used[sl] then out[#out + 1] = sl end
        end
        if ns.Hold.Cells("bank", ns.Hold.EMPTY, #out) > #out then BankHold.short = true end
        return out
    end
end

local BuildBankSidebar  -- defined further down
function EUI_Bank:RefreshBank()
    if not EUI_Bank:IsVisible() then return end
    local forever = ns.BagsForever()
    ns.ApplyWindowBackground(bgAtlas, bgOverlay)
    NotifyBankTypeForTSM()
    ns.ApplySlotMetrics()

    -- Re-discover tabs if empty (data may not be ready on the same frame as
    -- BANKFRAME_OPENED; BAG_UPDATE fires shortly after with real slot counts).
    if #_allTabs == 0 then
        DiscoverBankTabs()
        if #_allTabs == 0 then
            -- Still build sidebar so purchase buttons are visible
            BuildBankSidebar()
            if UpdateBaseTabPrompt then UpdateBaseTabPrompt(true) end
            EUI_Bank:UpdateDepositButton(false, true)
            return
        end
    end
    if UpdateBaseTabPrompt then UpdateBaseTabPrompt(false) end


    -- Search filter
    local searchQuery = ""
    if EUI_Bank._searchBox then
        searchQuery = EUI_Bank._searchBox:GetText() or ""
    end
    local hasSearch = searchQuery ~= ""

    -- Don't hide slots upfront: the batch renderer overwrites them in place.
    -- Excess slots are hidden after all batches complete (prevents blink).
    for _, hdr in pairs(_bankHeaders) do hdr:Hide() end

    -- Update sidebar and scroll frame widths
    local sidebarW = GetBankSidebarWidth()
    sidebar:SetWidth(GetBankSidebarContentWidth())
    local rightInset = forever and 7 or 1
    sf:ClearAllPoints()
    sf:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", sidebarW, -HEADER_H)
    sf:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", -rightInset, FOOTER_H)

    local gridPadX = 10
    local COLUMNS = GetBankColumns()
    local gridW = COLUMNS * (SLOT_SIZE + SPACING)
    -- List rows take the grip-set width, by default the default pitch's
    if EUI_Bank.IsListMode() then gridW = BP().bankListWidth or COLUMNS * LIST_PITCH end
    local startX = gridPadX + 5
    local contentPad = gridPadX * 2 + SCROLLBAR_HIT_W + 1 - rightInset

    -- Set frame size BEFORE rendering so scroll frame has non-zero bounds
    local totalW = sidebarW + gridW + gridPadX * 2 + SCROLLBAR_HIT_W + 2
    EUI_Bank:SetWidth(totalW)
    EUI_Bank:SetHeight(GetBankHeight())
    child:SetWidth(gridW + contentPad)

    -- Helper: check if a slot passes the search filter
    local function PassesSearch(bagID, slot)
        if not hasSearch then return true end
        local info = C_Container.GetContainerItemInfo(bagID, slot)
        if not info then return false end
        EUI_Bags.ApplyBindKeyword(info, bagID, slot)
        return not info.isFiltered
    end

    -- Phase 1: Build flat layout list (no button creation, just positions).
    -- Each entry = { bagID, slot, x, y } for items, or "header" entries.
    local _layout = {}
    local curY = -6
    local headerIdx = 0

    -- Helper: build flat slot list for a set of tabs
    local function BuildOneView(tabs)
        local collected = {}
        local filled = 0
        for _, tab in ipairs(tabs) do
            for slot = 1, tab.numSlots do
                if PassesSearch(tab.bagID, slot) then
                    local info = C_Container.GetContainerItemInfo(tab.bagID, slot)
                    collected[#collected + 1] = { bagID = tab.bagID, slot = slot, _cachedInfo = info }
                    if info then filled = filled + 1 end
                end
            end
        end
        return collected, filled
    end

    local function LayoutFlatSlots(slotList, headerLabel)
        if #slotList > 0 or not hasSearch then
            headerIdx = headerIdx + 1
            _layout[#_layout + 1] = {
                isHeader = true, headerIdx = headerIdx,
                label = headerLabel, x = startX, y = curY, w = gridW,
            }
            curY = curY - 22
            for vi, s in ipairs(slotList) do
                local col = (vi - 1) % COLUMNS
                local row = math.floor((vi - 1) / COLUMNS)
                _layout[#_layout + 1] = {
                    bagID = s.bagID, slot = s.slot, _cachedInfo = s._cachedInfo,
                    x = startX + (col * (SLOT_SIZE + SPACING)),
                    y = curY - (row * (SLOT_SIZE + SPACING)),
                }
            end
            local rows = math.ceil(math.max(#slotList, 1) / COLUMNS)
            curY = curY - (rows * (SLOT_SIZE + SPACING)) - 6
        end
    end

    -- Header depth: 0 = expansion (or the outermost level in use), 1 = category,
    -- 2 = the detail split inside a category. key: the group's hold key; count: items, never pads.
    local function EmitHeader(label, count, depth, key)
        headerIdx = headerIdx + 1
        local indent = depth * 12
        _layout[#_layout + 1] = {
            isHeader = true, depth = depth, headerIdx = headerIdx,
            label = label .. " (" .. count .. ")", name = label,
            x = startX + indent, y = curY, w = gridW - indent,
        }
        if key then BankHold.keys[headerIdx] = key end
        curY = curY - (depth == 0 and 22 or 18)
    end

    local function EmitSlots(list, key)
        if key then list = BankHold.Group(key, list) end
        for vi, sl in ipairs(list) do
            local col = (vi - 1) % COLUMNS
            local row = math.floor((vi - 1) / COLUMNS)
            _layout[#_layout + 1] = {
                bagID = sl.bagID, slot = sl.slot, _cachedInfo = sl._cachedInfo,
                x = startX + (col * (SLOT_SIZE + SPACING)),
                y = curY - (row * (SLOT_SIZE + SPACING)),
            }
        end
        local rows = math.ceil(math.max(#list, 1) / COLUMNS)
        curY = curY - (rows * (SLOT_SIZE + SPACING)) - 6
    end

    -- One category, plus its detail split when it has one. A split that yields a
    -- single bucket is collapsed -- "Armor (1) > Chest (1)" is a header for
    -- nothing, and at three levels deep that noise adds up fast.
    -- key: the category's group key while held; a held split keeps its buckets
    local function LayoutCategoryBucket(cb, depth, key)
        EmitHeader(cb.label, #cb.slots, depth, key)
        local mode = DetailModeForCategory(cb.cat)
        if key then
            local buckets = mode and BuildBankBuckets(cb.slots, mode)
            local split = buckets ~= nil and #buckets >= 2
            if ns.Hold.Mode("bank", key, split) or split then
                local list, keys = BankHold.Level(key, buckets, depth + 1)
                for i, b in ipairs(list) do
                    EmitHeader(b.label, #b.slots, depth + 1, keys[i])
                    EmitSlots(b.slots, keys[i])
                end
            else
                EmitSlots(cb.slots, key)
            end
            return
        end
        if not mode then
            EmitSlots(cb.slots)
            return
        end
        local buckets = BuildBankBuckets(cb.slots, mode)
        if #buckets < 2 then
            EmitSlots(cb.slots)
            return
        end
        for _, b in ipairs(buckets) do
            EmitHeader(b.label, #b.slots, depth + 1)
            EmitSlots(b.slots)
        end
    end

    -- classified: an already-stamped list to regroup, when the caller has one.
    local function LayoutCategoryRun(slotList, depth, classified, pk)
        local cbs
        if classified then
            cbs = RegroupByCategory(classified, slotList)
        else
            cbs = BuildCategoryBuckets(slotList)
        end
        if not cbs then
            EmitSlots(slotList, pk)
            return
        end
        local keys
        if pk then cbs, keys = BankHold.Level(pk, cbs, depth, true) end
        for i, cb in ipairs(cbs) do LayoutCategoryBucket(cb, depth, keys and keys[i]) end
    end

    -- Grouped layout for OneBank / OneWarbank. Expansion is the outer level when
    -- Nest by Expansion is on, category nests inside it, and the per-category
    -- detail split sits inside that. Either toggle works on its own.
    local function LayoutGroupedSlots(slotList, headerLabel)
        local byExp = BP().bankNestByExpansion
        local byCat = BP().bankGroupByCategory
        if not byExp and not byCat then
            return LayoutFlatSlots(slotList, headerLabel)
        end
        if #slotList == 0 and hasSearch then return end

        -- Empty slots cannot be classified and always trail the whole view.
        local filled, empties = {}, {}
        for _, sl in ipairs(slotList) do
            local info = sl._cachedInfo
            if info and info.hyperlink then
                filled[#filled + 1] = sl
            else
                empties[#empties + 1] = sl
            end
        end

        local hk = BankHold.on and BankHold.Begin(slotList, empties)
        if byExp then
            local classified = byCat and ClassifyOnce(filled) or nil
            local ebs, eks = BuildBankBuckets(filled, "expansion"), nil
            if hk then ebs, eks = BankHold.Level(hk, ebs, 0) end
            for i, eb in ipairs(ebs) do
                local ek = eks and eks[i]
                EmitHeader(eb.label, #eb.slots, 0, ek)
                if byCat then
                    LayoutCategoryRun(eb.slots, 1, classified, ek)
                else
                    EmitSlots(eb.slots, ek)
                end
            end
        else
            LayoutCategoryRun(filled, 0, nil, hk)
        end

        if #empties > 0 and not BP().bankHideEmptyWhenNested then
            -- held: the groups' pads may take every empty slot
            local rest = hk and BankHold.Rest(empties) or empties
            if #rest > 0 then
                EmitHeader(EllesmereUI.L("Empty Slots"), #empties, 0, hk and ns.Hold.EMPTY)
                EmitSlots(rest)
            end
        end
    end

    -- Grid for a category-sidebar selection. Expansion stays the outer level when
    -- Nest by Expansion is on; the level below it depends on what was picked --
    -- a group lists its categories, a category its detail split, a detail split
    -- entry just its items.
    local function LayoutSelectionSlots(slotList)
        if #slotList == 0 then
            EmitHeader(EllesmereUI.L("No Items"), 0, 0)
            return
        end
        -- A group selection splits by category, and _catIndex.list already carries
        -- that classification for these very slots.
        local classified = _catSel.group and _catIndex and _catIndex.list or nil
        local function Inner(list, depth)
            if _catSel.group then
                LayoutCategoryRun(list, depth, classified)
                return
            end
            if _catSel.detail then
                EmitSlots(list)
                return
            end
            local cb = _catIndex and _catIndex.byKey[_catSel.key]
            local mode = cb and DetailModeForCategory(cb.cat)
            if mode then
                local bs = BuildBankBuckets(list, mode)
                if #bs > 1 then
                    for _, b in ipairs(bs) do
                        EmitHeader(b.label, #b.slots, depth)
                        EmitSlots(b.slots)
                    end
                    return
                end
            end
            EmitSlots(list)
        end
        if BP().bankNestByExpansion then
            for _, eb in ipairs(BuildBankBuckets(slotList, "expansion")) do
                EmitHeader(eb.label, #eb.slots, 0)
                Inner(eb.slots, 1)
            end
        else
            -- Without expansion headers a detail selection would render as a
            -- bare grid, so name what is on screen.
            if _catSel.detail or _catSel.group then
                EmitHeader(_catSel.detail or _G.EUI_CategoryManager:GroupDisplayName(_catSel.group), #slotList, 0)
                if _catSel.detail then
                    EmitSlots(slotList)
                else
                    LayoutCategoryRun(slotList, 1, classified)
                end
            else
                Inner(slotList, 0)
            end
        end
    end

    -- Helper: build per-tab header layout for a set of tabs
    local function LayoutTabHeaders(tabs)
        for _, tab in ipairs(tabs) do
            if tab.numSlots > 0 then
                local visibleSlots = {}
                local used = 0
                for slot = 1, tab.numSlots do
                    local info = C_Container.GetContainerItemInfo(tab.bagID, slot)
                    if info then used = used + 1 end
                    EUI_Bags.ApplyBindKeyword(info, tab.bagID, slot)
                    -- use native search filter so type keywords work too
                    if not hasSearch or (info and not info.isFiltered) then
                        visibleSlots[#visibleSlots + 1] = { slot = slot, _cachedInfo = info }
                    end
                end
                if not hasSearch or #visibleSlots > 0 then
                    headerIdx = headerIdx + 1
                    _layout[#_layout + 1] = {
                        isHeader = true, headerIdx = headerIdx,
                        label = tab.name .. " (" .. used .. ")", name = tab.name,
                        x = startX, y = curY, w = gridW,
                    }
                    curY = curY - 22
                    local count = hasSearch and #visibleSlots or tab.numSlots
                    for vi = 1, count do
                        local slot, cachedInfo
                        if hasSearch then
                            slot = visibleSlots[vi].slot
                            cachedInfo = visibleSlots[vi]._cachedInfo
                        else
                            slot = vi
                            cachedInfo = visibleSlots[vi] and visibleSlots[vi]._cachedInfo
                        end
                        local col = (vi - 1) % COLUMNS
                        local row = math.floor((vi - 1) / COLUMNS)
                        _layout[#_layout + 1] = {
                            bagID = tab.bagID, slot = slot, _cachedInfo = cachedInfo,
                            x = startX + (col * (SLOT_SIZE + SPACING)),
                            y = curY - (row * (SLOT_SIZE + SPACING)),
                        }
                    end
                    local rows = math.ceil(count / COLUMNS)
                    curY = curY - (rows * (SLOT_SIZE + SPACING)) - 6
                end
            end
        end
    end

    -- Split tabs into char and warband
    local charTabs, warbTabs = {}, {}
    for _, tab in ipairs(_allTabs) do
        if tab.isWarband then warbTabs[#warbTabs + 1] = tab
        else charTabs[#charTabs + 1] = tab end
    end

    local LayoutOneView = LayoutGroupedSlots

    -- Category index spans whatever the sidebar can browse: warband only for
    -- a portable warbank, otherwise both banks together.
    if BP().bankCategorySidebar then
        _catIndex = BuildBankCategoryIndex(_warbandOnly and warbTabs or _allTabs, PassesSearch)
    else
        _catIndex = nil
    end
    local hadCat = _catSel
    if _catSel and not _catIndex then _catSel = nil end
    -- A category that is gone (Delete) or turned off, or a group with no member
    -- that is on, shows nowhere
    if _catSel then
        local CM = _G.EUI_CategoryManager
        local dc = BP().bagDisabledCategories
        if _catSel.group then
            if not CM:FirstOnMember(_catSel.group, dc) then _catSel = nil end
        else
            local found
            for _, c in ipairs(CM:GetCategories()) do
                if c._defaultName == _catSel.key then found = c; break end
            end
            if not found or CM:IsCategoryOff(found, dc) then _catSel = nil
            elseif found.isEquipSet and CM:FoldSetChildren(true) then _catSel = nil end
        end
    end
    -- That uncovers a warbank view: the bags dim for it again
    if hadCat and not _catSel and EUI_Bank:IsWarbandView() then
        NotifyBankTypeForTSM()
        if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    end

    -- The hold: OneBank and OneWarbank only; an off pass after an on pass ends it
    if BankHold.on or BP().bankHoldLayout == true then
        BankHold.Pass(_selectedView == -1 and charTabs or _selectedView == -3 and warbTabs or nil, hasSearch)
    end

    if _catSel then
        LayoutSelectionSlots(GetSelectionSlots() or {})

    elseif _selectedView == -1 then
        -- OneBank: character bank only, flat with "Bank" header
        local slots, filled = BuildOneView(charTabs)
        LayoutOneView(slots, EllesmereUI.Lf("Bank (%1$d / %2$d)", filled, #slots))

    elseif _selectedView == -3 then
        -- OneWarbank: warband bank only, flat with "Warband Bank" header
        local slots, filled = BuildOneView(warbTabs)
        LayoutOneView(slots, EllesmereUI.Lf("Warband Bank (%1$d / %2$d)", filled, #slots))

    elseif _selectedView == -2 then
        -- All Warbank Tabs: per-tab headers for warband only
        LayoutTabHeaders(warbTabs)

    elseif _selectedView == 0 then
        -- All Bank Tabs: per-tab headers for character only
        LayoutTabHeaders(charTabs)
    else
        local tab = _allTabs[_selectedView]
        if tab then
            local allSlots = {}
            local used = 0
            for slot = 1, tab.numSlots do
                local info = C_Container.GetContainerItemInfo(tab.bagID, slot)
                if info then used = used + 1 end
                EUI_Bags.ApplyBindKeyword(info, tab.bagID, slot)
                allSlots[#allSlots + 1] = { slot = slot, _cachedInfo = info }
            end
            local visibleSlots = allSlots
            if hasSearch then
                -- use native search filter so type keywords work too
                local filtered = {}
                for _, vs in ipairs(allSlots) do
                    if vs._cachedInfo and not vs._cachedInfo.isFiltered then
                        filtered[#filtered + 1] = vs
                    end
                end
                visibleSlots = filtered
            end
            headerIdx = headerIdx + 1
            _layout[#_layout + 1] = {
                isHeader = true, headerIdx = headerIdx,
                label = tab.name .. " (" .. used .. ")", name = tab.name,
                x = startX, y = curY, w = gridW,
            }
            curY = curY - 22
            local count = #visibleSlots
            for vi = 1, count do
                local vs = visibleSlots[vi]
                local col = (vi - 1) % COLUMNS
                local row = math.floor((vi - 1) / COLUMNS)
                _layout[#_layout + 1] = {
                    bagID = tab.bagID, slot = vs.slot, _cachedInfo = vs._cachedInfo,
                    x = startX + (col * (SLOT_SIZE + SPACING)),
                    y = curY - (row * (SLOT_SIZE + SPACING)),
                }
            end
            local rows = math.ceil(count / COLUMNS)
            curY = curY - (rows * (SLOT_SIZE + SPACING))
        end
    end

    local listCols, listRowW
    if EUI_Bank.IsListMode() then
        -- Left / Right Gap: space between the list area edges and the rows
        local listX = BP().bagListGapL or 15
        listRowW = math.max(100, gridW + contentPad - listX - (BP().bagListGapR or 23))
        _layout, curY = ToListLayout(_layout, startX, listX)
        listCols = ns.ListLayoutColumns(listRowW)
        local hdrH = ns.UpdateListHeaderBar(EUI_Bank, listCols, sidebarW, -HEADER_H, listX)
        sf:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", sidebarW, -(HEADER_H + hdrH))
    elseif EUI_Bank.IsCompactMode() then
        -- Compact: the same entries as blocks, each under a thin label band.
        -- The window drops the remainder its widest band leaves short of the
        -- columns, less than a cell; while open it only grows back, and a new
        -- column count, or a close, starts over (as the bag window does).
        local contentW
        _layout, curY, contentW = ToCompactLayout(_layout, startX, COLUMNS)
        if contentW and contentW < gridW then
            if EUI_Bank._compactCols ~= COLUMNS then
                EUI_Bank._compactCols, EUI_Bank._compactW = COLUMNS, contentW
            elseif contentW > (EUI_Bank._compactW or 0) then
                EUI_Bank._compactW = contentW
            end
            gridW = EUI_Bank._compactW
        else
            EUI_Bank._compactCols, EUI_Bank._compactW = COLUMNS, gridW
        end
        EUI_Bank:SetWidth(sidebarW + gridW + gridPadX * 2 + SCROLLBAR_HIT_W + 2)
        child:SetWidth(gridW + contentPad)
    end

    -- Update deposit button based on current view
    EUI_Bank:UpdateDepositButton(EUI_Bank:IsWarbandView())

    -- Set scroll child height from layout
    child:SetHeight(math.abs(curY) + 10)

    -- Phase 2: render the layout, 100 entries per frame (all at once while the resize grip is dragged).
    EUI_Bank._layout = _layout
    EUI_Bank._layoutStartX = startX
    EUI_Bank._layoutGridW = gridW

    -- Shared slot render: updates a single button with item or empty state
    -- One reused data table for third-party overlay painters (EUI_Bags.RunItemOverlays).
    local overlayData = {}
    -- Junk Item Visuals' Desaturate greys grey items and Junk Marker junk here
    -- as on the bank's list rows (read once per refresh)
    local junkOn = _G.EUI_CategoryManager:IsJunkMarkerEnabled()
    local desatJunk = BP().bagDesaturateJunkItems == true
    -- Show Set Name on Gear, as on the bag buttons (the slot buttons only:
    -- List rows show none, so List builds no lookup for it)
    local setNames = not EUI_Bank.IsListMode() and _G.EUI_CategoryManager:PrepareSetNames()
    local PaintSetName = ns.PaintSetName
    local function RenderSlotContent(btn, bagID, slot, cachedInfo)
        if btn.ProfessionQualityOverlay then btn.ProfessionQualityOverlay:SetAlpha(0) end
        if btn.IconOverlay then btn.IconOverlay:SetAlpha(0); btn.IconOverlay:Hide() end
        if btn.IconOverlay2 then btn.IconOverlay2:SetAlpha(0); btn.IconOverlay2:Hide() end
        local info = cachedInfo or C_Container.GetContainerItemInfo(bagID, slot)
        if not info then
            btn:SetItemButtonTexture(nil)
            btn:SetItemButtonCount(0)
            SetItemButtonDesaturated(btn, false)
            if btn._junkCoin then btn._junkCoin:Hide() end
            if btn.icon then btn.icon:Hide() end
            btn._emptyBg:Show(); ns.PaintSlotBackground(btn._emptyBg, 0.35)
            btn:EnableMouse(true)
            SetInsetBorderColor(btn, 0, 0, 0, 0.3)
            if btn._fvSlotBorder then ns.SetForeverSlotQuestBorder(btn, false)
            else ns.SetInsetBorderThickness(btn, (EUI.PP and EUI.PP.mult) or 1) end
            if btn.Cooldown then btn.Cooldown:Clear() end
            if btn.ItemLevelText then btn.ItemLevelText:SetText("") end
            if btn.BindTypeText then btn.BindTypeText:SetText("") end
            if btn.SetNameText then btn.SetNameText:SetText("") end
            if btn.IconBorder then btn.IconBorder:Hide() end
            if btn.NormalTexture then btn.NormalTexture:SetAlpha(0) end
        else
            btn:EnableMouse(true)
            btn._emptyBg:Hide()
            if btn.icon then btn.icon:Show() end
            ns.SetSlotIcon(btn, info.iconFileID)
            btn:SetItemButtonCount(info.stackCount)
            local quality = info.quality or 1
            -- The mark is read only where it is drawn: Desaturate, or mark mode's coin
            local marking = EUI_Bags._junkMode
            local isJunk = (desatJunk or marking) and junkOn and _G.EUI_CategoryManager:IsJunk(info.itemID, quality) or false
            SetItemButtonDesaturated(btn, info.isLocked or (desatJunk and (quality == 0 or isJunk)) or false)
            if marking or btn._junkCoin then ns.PaintJunkCoin(btn, marking and isJunk or false) end
            local itemLink = C_Container.GetContainerItemLink(bagID, slot)
            if itemLink then btn:SetItemButtonQuality(quality, itemLink, false, false) end
            if btn.ProfessionQualityOverlay and btn.ProfessionQualityOverlay:IsShown() and btn._textOverlay then
                btn.ProfessionQualityOverlay:SetAlpha(1)
                btn.ProfessionQualityOverlay:SetParent(btn._textOverlay)
            end
            if btn.IconOverlay then
                if btn.IconOverlay:IsShown() then
                    btn.IconOverlay:SetAlpha(1)
                    if btn._textOverlay then btn.IconOverlay:SetParent(btn._textOverlay) end
                else btn.IconOverlay:SetAlpha(0) end
            end
            if btn.icon and info and info.itemID then
                local link = itemLink or info.hyperlink
                local unusable = EUI._BagsItemUnusable
                    and EUI._BagsItemUnusable(bagID, slot, link, info.itemID)
                if unusable then
                    btn.icon:SetVertexColor(1, 0.1, 0.1)
                elseif EUI._IsItemKnown(info.itemID, link) then
                    local kc = EUI._KNOWN_ITEM_COLOR
                    btn.icon:SetVertexColor(kc.r, kc.g, kc.b)
                else
                    btn.icon:SetVertexColor(1, 1, 1)
                end
            end
            if btn.IconOverlay2 then
                if btn.IconOverlay2:IsShown() then
                    btn.IconOverlay2:SetAlpha(1)
                    if btn._textOverlay then btn.IconOverlay2:SetParent(btn._textOverlay) end
                else btn.IconOverlay2:SetAlpha(0) end
            end
            if btn.IconBorder then btn.IconBorder:Hide() end
            if btn.NormalTexture then btn.NormalTexture:SetAlpha(0) end
            -- Quest items: gold border as in the bags, whatever Quality Item Border says
            local isQuest, isStarter = ns.GetSlotQuestFlags(bagID, slot)
            local qr, qg, qb = ns.QualityBorderColor(quality)
            if btn._fvSlotBorder then
                SetInsetBorderColor(btn, qr, qg, qb, 1)
                ns.SetForeverSlotQuestBorder(btn, isQuest, isStarter)
            else
                local bpx = (EUI.PP and EUI.PP.mult) or 1
                local qc = ns.QUEST_BORDER_COLOR
                ns.SetInsetBorderThickness(btn, isQuest and bpx * 2 or bpx)
                if isQuest then qr, qg, qb = qc.r, qc.g, qc.b end
                SetInsetBorderColor(btn, qr, qg, qb, 1)
            end

            -- One gear check + one GetItemInfo fetch shared by the bind-type
            -- and item-level texts
            local isGear = itemLink and IsGearItem(itemLink)
            local showBindType = isGear and not info.isBound and BP().bagDisplayBindType
            local showIlvl = isGear and BP().showItemlevelInBags ~= false
            local giIlvl, giBindType
            local loc
            if showBindType or showIlvl then
                local _, _, _, _, _, _, _, _, _, _, _, _, _, b14 = GetItemInfo(itemLink)
                loc = ItemLocation:CreateFromBagAndSlot(bagID, slot)
                giIlvl = showIlvl and GetItemLevelAtLocation(loc, itemLink) or nil
                giBindType = b14
            end

            -- Bind Type : BoE / WuE bottom-left (gear only)
            if btn.BindTypeText then
                if showBindType then
                    local isWuE = false
                    if loc and C_Item.DoesItemExist(loc) then
                        isWuE = C_Item.IsBoundToAccountUntilEquip(loc)
                    end
                    EUI_Bags.SetBindTypeText(btn.BindTypeText, isWuE, giBindType, quality)
                else
                    btn.BindTypeText:SetText("")
                end
            end

            -- Item level (gear only)
            if btn.ItemLevelText then
                if showIlvl then
                    btn.ItemLevelText:SetText(giIlvl or "")
                    btn.ItemLevelText:SetTextColor(ns.ItemLevelColor(itemLink, quality))
                else
                    btn.ItemLevelText:SetText("")
                end
            end
            if setNames or btn.SetNameText then
                PaintSetName(btn, setNames and _G.EUI_CategoryManager:GetSetNameAt(bagID, slot) or nil)
            end
            if btn.Cooldown then
                local cdS, cdD, cdE = C_Container.GetContainerItemCooldown(bagID, slot)
                if cdE and cdE ~= 0 and cdS > 0 and cdD > 0 then
                    btn.Cooldown:SetDrawEdge(true); btn.Cooldown:SetCooldown(cdS, cdD)
                else btn.Cooldown:Clear() end
            end
        end
        if next(EUI_Bags.itemOverlayIcons) ~= nil then
            overlayData.bag, overlayData.slot, overlayData.info = bagID, slot, info
            overlayData.itemLink = info and C_Container.GetContainerItemLink(bagID, slot) or nil
            EUI_Bags.RunItemOverlays(btn, overlayData)
        end
    end

    -- Render in batches of 100 per frame via OnUpdate. While the resize grip
    -- is dragged, render everything this frame so headers never blink.
    local BATCH_SIZE = EUI_Bank._resizing and math.huge or 100
    local rendered = 0
    local slotIdx, rowIdx = 0, 0

    local function RenderBatch()
        local batchEnd = math.min(rendered + BATCH_SIZE, #_layout)
        -- Junk Marker's hover may sit on a slot this batch refills (List rows take no hover border)
        local hoverCatcher = EUI_Bags._junkMode and EUI_Bags._assignCatcher
        for li = rendered + 1, batchEnd do
            local entry = _layout[li]
            if entry.isHeader then
                if entry.compact then
                    -- Compact group label (font and text set by ToCompactLayout)
                    local lf = ns.CompactLabel(EUI_Bank._compactLabels, entry.headerIdx, EUI_Bank)
                    ns.CompactShowLabel(lf, child, entry.x, entry.y, entry.w, entry.h, entry.label, entry.textW, nil, 0, entry.bw)
                else
                local hdr = GetOrCreateBankHeader(entry.headerIdx)
                hdr:SetParent(child)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", child, "TOPLEFT", entry.x, entry.y)
                hdr:SetWidth(entry.w)
                -- Headers are pooled and reused across refreshes, so every
                -- depth must set every property rather than rely on defaults.
                local d = entry.depth or 0
                if d >= 2 then
                    SetBankFont(hdr._label, 10)
                    hdr._label:SetTextColor(0.45, 0.45, 0.45)
                    hdr._line:SetColorTexture(0.7, 0.7, 0.7, 0.06)
                elseif d == 1 then
                    SetBankFont(hdr._label, 10)
                    hdr._label:SetTextColor(0.55, 0.55, 0.55)
                    hdr._line:SetColorTexture(0.7, 0.7, 0.7, 0.10)
                else
                    SetBankFont(hdr._label, 11)
                    hdr._label:SetTextColor(0.7, 0.7, 0.7)
                    hdr._line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
                end
                if forever then ns.SetForeverBagSectionColors(hdr._label, hdr._line, d) end
                hdr._label:SetText(entry.label)
                hdr:Show()
                end -- compact label vs grid header
            elseif entry.isRow then
                local btn = GetOrCreateBankRow(rowIdx + 1)
                if btn then
                    rowIdx = rowIdx + 1
                    btn:GetParent():SetParent(child)
                    ns.RenderListRow(btn, entry.data, listCols, listRowW, entry.x, entry.y, entry.stripe)
                end
            else
                slotIdx = slotIdx + 1
                -- nil in combat: the cell stays empty until the combat-end refresh
                local btn = GetOrCreateBankSlot(slotIdx)
                if btn then
                btn:GetParent():SetParent(child)
                local parent = btn:GetParent()
                parent:ClearAllPoints()
                parent:SetPoint("TOPLEFT", entry.x, entry.y)
                parent:Show()
                btn:Show()
                btn:SetID(entry.slot)
                parent:SetID(entry.bagID)

                if hoverCatcher then hoverCatcher._releaseHover(btn) end
                RenderSlotContent(btn, entry.bagID, entry.slot, entry._cachedInfo)
                end -- slot built
            end
        end
        rendered = batchEnd
    end

    -- Hide pooled slots and rows this refresh did not use
    local function HideUnused()
        for si = slotIdx + 1, #_bankSlots do
            if _bankSlots[si] then _bankSlots[si]:GetParent():Hide() end
        end
        for ri = rowIdx + 1, #_bankRows do _bankRows[ri]:GetParent():Hide() end
    end

    -- Render first batch immediately (same frame) so item moves don't blink.
    -- Remaining batches deferred via OnUpdate for large refreshes (tab open).
    RenderBatch()
    if not EUI_Bank._batchFrame then
        EUI_Bank._batchFrame = CreateFrame("Frame")
    end
    if rendered >= #_layout then
        EUI_Bank._batchFrame:SetScript("OnUpdate", nil)
        HideUnused()
    else
        EUI_Bank._batchFrame:SetScript("OnUpdate", function(self)
            if rendered >= #_layout or not EUI_Bank:IsVisible() then
                self:SetScript("OnUpdate", nil)
                HideUnused()
                return
            end
            RenderBatch()
            if rendered >= #_layout then
                self:SetScript("OnUpdate", nil)
                HideUnused()
            end
        end)
    end

    sf:SetVerticalScroll(math.min(sf:GetVerticalScroll(), sf:GetVerticalScrollRange()))
    UpdateThumb()

    -- Build sidebar
    BuildBankSidebar()
    ns.UpdateResizeGrip(EUI_Bank, EUI_Bank.IsListMode() and _bankListGripCfg or _bankGripCfg)

    -- A held group outgrew its cells or found too few empty slots: lay out once more without the hold
    if BankHold.held and ns.Hold.ReleaseOutgrown("bank", BankHold.short) then EUI_Bank:RefreshBank() end
end

-------------------------------------------------------------------------------
--  Sidebar Build
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
--  drag to reorder categories: top-level rows move among themselves, group
--  members only inside their group. same order the bags use.
-------------------------------------------------------------------------------
-- every tab divider the sidebar can show; a build hides them all first
local SIDEBAR_DIVIDERS = { "_bankTabDivider", "_warbandDivider", "_warbandTabDivider", "_warbandViewDivider", "_buyDivider" }

local _drag  -- { btn, scope, id, startY, live } while a drag is going
-- moves at each drag start and each sidebar build: a row's block is worked out
-- once per value (nothing reorders until the drop)
local _dragGen = 0

-- a row's selection, nil for the buy rows
local function RowSel(btn) return not btn._isPurchaseTab and btn._catSel or nil end

-- a selection's block id + category indices in this scope ("top" or "group:<name>"), nil if it's not in it
local function DragBlock(sel, scope)
    local CM = _G.EUI_CategoryManager
    if not (sel and CM) then return nil end
    local cats = CM:GetCategories()
    local group, i = sel.group, nil
    if not group then
        for ci, c in ipairs(cats) do if c._defaultName == sel.key then i = ci; break end end
        if not i or cats[i].isJunk or cats[i].isEquipSet or cats[i].isVirtual then return nil end
        group = cats[i].groupName
    end
    if scope == "top" then
        if group then return "g:" .. group, CM:GetGroupMembers(group) end
        -- item set gear drags its set categories with it
        local block = { i }
        if cats[i].isSetGear then
            for ci, c in ipairs(cats) do if c.isEquipSet then block[#block + 1] = ci end end
        end
        return "k:" .. sel.key, block
    end
    if i and group and scope == "group:" .. group then return "k:" .. sel.key, { i } end
end

-- what pressing this row would drag (detail rows and junk don't move)
local function DragScope(btn)
    local sel = btn._catSel
    if not sel or sel.detail then return nil end
    if sel.group then return "top" end
    local CM = _G.EUI_CategoryManager
    for _, c in ipairs(CM and CM:GetCategories() or {}) do
        if c._defaultName == sel.key then
            if c.isJunk or c.isEquipSet or c.noMove then return nil end
            return c.groupName and ("group:" .. c.groupName) or "top"
        end
    end
end

local dragFrame = CreateFrame("Frame")
dragFrame:Hide()
local dragGhost, dragLine

local function DragVisuals(btn)
    if not dragGhost then
        dragGhost = CreateFrame("Frame", nil, UIParent)
        dragGhost:SetFrameStrata("TOOLTIP")
        dragGhost:SetSize(150, SIDEBAR_BTN_H)
        dragGhost:SetAlpha(0.7)
        local bg = dragGhost:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.6)
        dragGhost._icon = dragGhost:CreateTexture(nil, "ARTWORK")
        dragGhost._icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
        dragGhost._label = dragGhost:CreateFontString(nil, "OVERLAY")
        SetBankFont(dragGhost._label, 11)
        dragGhost._label:SetPoint("LEFT", dragGhost._icon, "RIGHT", 6, 0)
        dragLine = sidebarChild:CreateTexture(nil, "OVERLAY")
        dragLine:SetHeight(2)
    end
    dragGhost._icon:SetTexture(btn._icon:GetTexture())
    dragGhost._icon:SetTexCoord(btn._icon:GetTexCoord())
    dragGhost._label:SetText(btn._entryName or "")
    local collapsed = BP().bankSidebarCollapsed and ns.BagsForever()
    ns.AnchorBagSidebarIcon(dragGhost._icon, collapsed, 6)
    dragGhost._label:SetShown(not collapsed)
    dragGhost:SetWidth(collapsed and btn:GetWidth()
        or math.max(dragGhost._label:GetStringWidth() + SIDEBAR_ICON_SIZE + 24, 80))
    local r, g, b = GetAccentRGB()
    dragLine:SetColorTexture(r, g, b, 1)
end

-- a row's block id + indices in the drag's scope, kept on the row for this _dragGen
local function RowBlock(b)
    if b._dragGen ~= _dragGen then
        b._dragGen = _dragGen
        b._dragId, b._dragBlock = DragBlock(RowSel(b), _drag.scope)
    end
    return b._dragId, b._dragBlock
end

-- where the drop lands: the block under the cursor, before or after it
local function DragTarget()
    local over
    for _, b in pairs(_sidebarBtns) do
        if b:IsShown() and b:IsMouseOver() then over = b; break end
    end
    if not over then return nil end
    local id, block = RowBlock(over)
    if not id or id == _drag.id then return nil end
    -- all of the block's rows (a group's header, members, details)
    local top, bottom
    for _, b in pairs(_sidebarBtns) do
        if b:IsShown() and RowBlock(b) == id then
            if not top or b:GetTop() > top:GetTop() then top = b end
            if not bottom or b:GetBottom() < bottom:GetBottom() then bottom = b end
        end
    end
    local _, cy = GetCursorPosition()
    cy = cy / sidebarChild:GetEffectiveScale()
    local after = cy < (top:GetTop() + bottom:GetBottom()) / 2
    return block, after, after and bottom or top
end

local function FinishDrag(apply)
    local d = _drag
    _drag = nil
    dragFrame:Hide()
    if dragGhost then dragGhost:Hide(); dragLine:Hide() end
    if not (d and d.live) then return end
    d.btn:SetAlpha(1)
    local target = apply and d.target
    if not target then return end
    local CM = _G.EUI_CategoryManager
    local cats = CM:GetCategories()
    -- from the row's selection at press time: a refresh mid-drag can hand the pooled row to another category
    local _, block = DragBlock(d.sel, d.scope)
    if not block then return end
    local insertAt = d.after and (math.max(unpack(target)) + 1) or math.min(unpack(target))
    table.sort(block)
    if insertAt >= block[1] and insertAt <= block[#block] + 1 then return end
    -- equip sets follow item set gear on their own (SaveState), so the rest
    -- moves one ReorderCategory at a time (its junk / set rules apply), each
    -- dropped in just above the target row; found by reference every step
    local moving, sets = {}, false
    for _, i in ipairs(block) do
        if cats[i].isEquipSet then sets = true else moving[#moving + 1] = cats[i] end
    end
    local before = cats[insertAt]  -- nil: the end of the list
    -- keep the bags' selection on the same category, not the same index
    local selIdx, selGroup = ns.GetSelection()
    local selKey = selIdx and selIdx > 0 and cats[selIdx] and cats[selIdx]._defaultName
    local function IndexOf(c) for i, x in ipairs(cats) do if x == c then return i end end end
    for _, c in ipairs(moving) do
        local from = IndexOf(c)
        if from then CM:ReorderCategory(from, before and IndexOf(before) or #cats + 1) end
    end
    -- the sets catch up with their anchor on a rebuild from the saved order
    if sets then CM:OnEquipmentSetsChanged() end
    if selKey then
        for ci, c in ipairs(CM:GetCategories()) do
            if c._defaultName == selKey then ns.SetSelection(ci, selGroup); break end
        end
    end
    EUI_Bank:RefreshBank()
    if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
end

dragFrame:SetScript("OnUpdate", function()
    local d = _drag
    if not d then dragFrame:Hide(); return end
    local x, y = GetCursorPosition()
    if not IsMouseButtonDown("LeftButton") then FinishDrag(true); return end
    if not d.live then
        -- only counts as a drag after a few pixels
        if math.abs(y - d.startY) <= 4 then return end
        d.live = true
        d.btn._didDrag = true
        d.btn:SetAlpha(0.4)
        DragVisuals(d.btn)
        dragGhost:Show()
    end
    local sc = UIParent:GetEffectiveScale()
    dragGhost:ClearAllPoints()
    dragGhost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x / sc + 12, y / sc)
    local block, after, row = DragTarget()
    d.target, d.after = block, after
    if row then
        dragLine:ClearAllPoints()
        local inset = math.floor(sidebarChild:GetWidth() * 0.05)
        local edge = after and "BOTTOM" or "TOP"
        dragLine:SetPoint("LEFT", row, edge .. "LEFT", inset, 0)
        dragLine:SetPoint("RIGHT", row, edge .. "RIGHT", -inset, 0)
        dragLine:Show()
    else
        dragLine:Hide()
    end
end)

local function BeginDrag(btn)
    local scope = DragScope(btn)
    if not scope then return end
    local _, y = GetCursorPosition()
    local sel = RowSel(btn)
    _dragGen = _dragGen + 1
    _drag = { btn = btn, sel = sel, scope = scope, id = DragBlock(sel, scope), startY = y }
    dragFrame:Show()
end
-- closing the bank mid-drag hides the rows, so the drop just goes nowhere

function BuildBankSidebar()
    local collapsed = BP().bankSidebarCollapsed
    local sidebarW = GetBankSidebarContentWidth()
    local y = 0
    local ar, ag, ab = GetAccentRGB()
    sidebarChild:SetWidth(sidebarW)
    local btnIdx = 0
    -- While a category is selected no view or tab entry is current.
    local selView = _catSel and -99 or _selectedView

    -- Update sidebar header label visibility
    if collapsed then sidebarHdr._label:Hide()
    else sidebarHdr._label:Show() end

    local function MakeSidebarBtn(idx)
        if _sidebarBtns[idx] then return _sidebarBtns[idx] end
        local btn = CreateFrame("Button", nil, sidebarChild)
        btn:SetHeight(SIDEBAR_BTN_H)
        btn._indicator = btn:CreateTexture(nil, "OVERLAY")
        local PP = EUI and EUI.PP
        local px = (PP and PP.mult) or 1
        btn._indicator:SetWidth(px * 2)
        btn._indicator:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
        btn._indicator:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
        btn._bg = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
        btn._bg:SetAllPoints(); btn._bg:SetColorTexture(1, 1, 1, 0)
        btn._icon = btn:CreateTexture(nil, "ARTWORK")
        btn._icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
        btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn._label = btn:CreateFontString(nil, "OVERLAY")
        SetBankFont(btn._label, 11)
        btn._label:SetJustifyH("LEFT"); btn._label:SetWordWrap(false)
        btn._label:SetPoint("LEFT", btn._icon, "RIGHT", 6, 0)
        btn._label:SetPoint("RIGHT", btn, "RIGHT", -30, 0)
        btn._count = btn:CreateFontString(nil, "OVERLAY")
        SetBankFont(btn._count, 10)
        btn._count:SetJustifyH("RIGHT")
        btn._count:SetTextColor(0.5, 0.5, 0.5)
        btn._count:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        btn:SetScript("OnEnter", function(self)
            local showEditableTabTooltip = EUI.ShowWidgetTooltip and not self._isPurchaseTab and self._viewIdx and self._viewIdx > 0

            if not self._isSelected then self._bg:SetColorTexture(1, 1, 1, 0.06) end
            if (BP().bankSidebarCollapsed) and EUI.ShowWidgetTooltip then
                EUI.ShowWidgetTooltip(self, (self._entryName or "?") .. " (" .. (self._entryCount or 0) .. ")" .. (showEditableTabTooltip and ("\n|cffdab842" .. BANK_TAB_TOOLTIP_CLICK_INSTRUCTION .. "|r") or ""))
            end
            if not (BP().bankSidebarCollapsed) and showEditableTabTooltip then
                EUI.ShowWidgetTooltip(self, "|cffdab842" .. BANK_TAB_TOOLTIP_CLICK_INSTRUCTION .. "|r")
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if not self._isSelected then self._bg:SetColorTexture(1, 1, 1, 0) end
            EUI.HideWidgetTooltip()
        end)
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn:SetScript("OnMouseDown", function(self, button)
            -- a drop over another row never clicks this one, so clear it here
            self._didDrag = false
            if button == "LeftButton" and not self._isPurchaseTab then BeginDrag(self) end
        end)
        btn:SetScript("OnClick", function(self, button)
            if self._isPurchaseTab then return end
            -- letting go of a drag isn't a click
            if self._didDrag then self._didDrag = false; return end

            if button == "RightButton" and self._viewIdx and self._viewIdx > 0 then
                local tabData = _allTabs[self._viewIdx]
                if tabData then
                    -- The bagID is the tab ID UpdateBankTabSettings expects:
                    -- Enum.BagIndex.CharacterBankTab_* / AccountBankTab_*
                    EnsureBankTabConfigFrame()
                    if EUI_BankTabConfigFrame.OpenBankTabSettings then
                        EUI_BankTabConfigFrame:OpenBankTabSettings(tabData, tabData.bagID)
                    end
                    return
                end
            end

            if button == "LeftButton" then
                if self._catSel then
                    -- Re-clicking a selected category steps back out of it.
                    if self._isSelected then
                        _catSel = nil
                    else
                        _catSel = self._catSel
                    end
                else
                    _catSel = nil
                    _selectedView = self._viewIdx
                end
                if EUI_Bank._scrollFrame then EUI_Bank._scrollFrame:SetVerticalScroll(0) end
                EUI_Bank:RefreshBank()
                -- Refresh bags so warbank dim overlay updates immediately
                if _G.EUI_Bags and _G.EUI_Bags:IsVisible() and _G.EUI_Bags.RefreshInventory then
                    _G.EUI_Bags:RefreshInventory()
                end
            end
        end)
        _sidebarBtns[idx] = btn
        return btn
    end

    local function RenderPurchaseEntry(bankType, label)
        btnIdx = btnIdx + 1
        local btn = MakeSidebarBtn(btnIdx)
        local locLabel = EllesmereUI.L(label)
        btn._viewIdx = nil
        btn._catSel = nil
        btn._isPurchaseTab = true
        btn._purchaseBankType = bankType
        btn._isSelected = false
        -- Store the localized label so the collapsed-sidebar hover tooltip (which
        -- reads _entryName) matches the expanded label on non-English clients.
        btn._entryName = locLabel
        btn._entryCount = 0
        btn._indicator:Hide()
        btn._bg:SetColorTexture(1, 1, 1, 0)
        btn:SetParent(sidebarChild)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", sidebarChild, "TOPLEFT", 0, y)
        btn:SetWidth(sidebarW)
        ns.AnchorBagSidebarIcon(btn._icon, collapsed, 8)
        btn._icon:SetTexture(133784)
        btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn._icon:SetDesaturated(false)
        btn._icon:SetAlpha(0.6)
        if collapsed then
            btn._label:Hide()
            btn._count:Hide()
        else
            btn._label:Show()
            btn._label:SetText(locLabel)
            btn._label:SetTextColor(1, 1, 1, 0.6)
            btn._count:Hide()
        end
        btn:SetAlpha(0.6)
        btn:Show()
        -- Overlay the secure purchase button on top of this visual entry
        local secBtn = (bankType == Enum.BankType.Character) and _purchaseBtnChar or _purchaseBtnWarband
        secBtn._visualBtn = btn
        secBtn:SetParent(sidebarChild)
        secBtn:ClearAllPoints()
        secBtn:SetAllPoints(btn)
        secBtn:SetFrameLevel(btn:GetFrameLevel() + 20)
        secBtn:Show()
        y = y - SIDEBAR_BTN_H - SIDEBAR_PAD
    end

    local function RenderSidebarEntry(viewIdx, name, icon, count, isSelected, indent, catSel, isAtlas)
        btnIdx = btnIdx + 1
        local btn = MakeSidebarBtn(btnIdx)
        btn._viewIdx = viewIdx
        btn._catSel = catSel
        btn._isPurchaseTab = false
        btn._isSelected = isSelected
        btn._entryName = name
        btn._entryCount = count
        btn:SetAlpha(1)
        btn:SetParent(sidebarChild)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", sidebarChild, "TOPLEFT", 0, y)
        btn:SetWidth(sidebarW)
        ns.AnchorBagSidebarIcon(btn._icon, collapsed, 8 + (indent or 0) * 10)
        if isAtlas and btn._icon.SetAtlas then
            btn._icon:SetAtlas(icon)
        else
            -- Through the client icon map, like the bag window's sidebar: a
            -- default the Forever client cannot draw takes its stand-in there.
            -- Cropped on every paint (a pooled row may last have drawn an atlas).
            btn._icon:SetTexture(EllesmereUI.ClientIcon(icon))
            btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        btn._icon:SetAlpha(isSelected and 1 or 0.75)

        if collapsed then
            btn._label:Hide()
            btn._count:Hide()
        else
            btn._label:Show()
            btn._label:SetText(name)
            btn._label:SetTextColor(1, 1, 1, isSelected and 1 or 0.75)
            btn._count:Show()
            btn._count:SetText(tostring(count))
        end

        if isSelected then
            btn._indicator:SetColorTexture(ar, ag, ab, 1); btn._indicator:Show()
            btn._bg:SetColorTexture(ar, ag, ab, 0.1)
        else
            btn._indicator:Hide()
            btn._bg:SetColorTexture(1, 1, 1, 0)
        end
        btn:Show()
        y = y - SIDEBAR_BTN_H - SIDEBAR_PAD
    end

    -- Hide all sidebar buttons + secure purchase overlays
    for _, btn in pairs(_sidebarBtns) do btn:Hide() end
    _purchaseBtnChar:Hide()
    _purchaseBtnWarband:Hide()

    -- Count used slots per tab, split by bank/warbank
    local charUsed, charTotal = 0, 0
    local warbUsed, warbTotal = 0, 0
    for _, tab in ipairs(_allTabs) do
        tab._usedSlots = CountUsedSlots(tab.bagID, tab.numSlots)
        if tab.isWarband then
            warbUsed = warbUsed + tab._usedSlots
            warbTotal = warbTotal + tab.numSlots
        else
            charUsed = charUsed + tab._usedSlots
            charTotal = charTotal + tab.numSlots
        end
    end

    -- Update header item count
    if EUI_Bank._headerItemCount then
        if _warbandOnly then
            EUI_Bank._headerItemCount:SetText(EllesmereUI.Lf("%d / %d Slots", warbUsed, warbTotal))
        else
            EUI_Bank._headerItemCount:SetText(EllesmereUI.Lf("%d / %d Slots", charUsed + warbUsed, charTotal + warbTotal))
        end
    end

    -- View indices: 0 = All Bank Tabs, -1 = OneBank, -2 = All Warbank Tabs, -3 = OneWarbank
    -- >0 = individual tab index in _allTabs

    -- Divider
    local function ShowDivider(key)
        if not sidebarChild[key] then
            local PP = EUI and EUI.PP
            local px = (PP and PP.mult) or 1
            local div = sidebarChild:CreateTexture(nil, "ARTWORK")
            div:SetHeight(px)
            div:SetColorTexture(0.2, 0.2, 0.2, 1)
            sidebarChild[key] = div
        end
        y = y - 4
        local div = sidebarChild[key]
        div:ClearAllPoints()
        local inset = math.floor(sidebarW * 0.08)
        div:SetPoint("TOPLEFT", sidebarChild, "TOPLEFT", inset, y)
        div:SetPoint("TOPRIGHT", sidebarChild, "TOPRIGHT", -inset, y)
        div:Show()
        y = y - (div:GetHeight() or 1) - 4
    end

    -- Physical tabs can be hidden once the category list is doing the
    -- navigating, but only when it is actually on -- otherwise the sidebar
    -- would have nothing left to click.
    local showTabs = not (BP().bankHideTabsInSidebar and BP().bankCategorySidebar and _catIndex)

    -- offline bank on: tabs nest under their all entry, a divider splits the
    -- bank and warbank views and the buy entries go last (an alt's bank draws
    -- the same way). off: the usual layout
    local nested = ns.Offline and ns.Offline.Enabled()
    for _, k in ipairs(SIDEBAR_DIVIDERS) do
        if sidebarChild[k] then sidebarChild[k]:Hide() end
    end
    -- the rows may be handed to other entries: a drag works their blocks out again
    _dragGen = _dragGen + 1

    local defaultOneBag = BankDefaultsToOne()
    local hasWarband = false
    for _, tab in ipairs(_allTabs) do
        if tab.isWarband then hasWarband = true; break end
    end
    if nested then
        -- tabs nested under their all entry
        local function NestTabs(warband)
            if not showTabs then return end
            for ti, tab in ipairs(_allTabs) do
                if (tab.isWarband == true) == warband then
                    RenderSidebarEntry(ti, tab.shortName or tab.name, tab.icon or (warband and 1542854 or 133652),
                        tab._usedSlots, selView == ti, 1)
                end
            end
        end
        if not _warbandOnly then
            local function All()
                RenderSidebarEntry(0, EllesmereUI.L("All Bank Tabs"), 413587, charUsed, selView == 0)
                NestTabs(false)
            end
            local function One() RenderSidebarEntry(-1, EllesmereUI.L("OneBank"), 1542860, charUsed, selView == -1) end
            if defaultOneBag then One(); All() else All(); One() end
        end
        if hasWarband then
            -- keeps the bank and warbank views apart
            if not _warbandOnly then ShowDivider("_warbandViewDivider") end
            local function All()
                RenderSidebarEntry(-2, EllesmereUI.L("All Warbank Tabs"), 1542854, warbUsed, selView == -2)
                NestTabs(true)
            end
            local function One() RenderSidebarEntry(-3, EllesmereUI.L("OneWarbank"), 1542854, warbUsed, selView == -3) end
            if defaultOneBag then One(); All() else All(); One() end
        end
    else
        if not _warbandOnly then
            if defaultOneBag then
                RenderSidebarEntry(-1, EllesmereUI.L("OneBank"), 1542860, charUsed, selView == -1)
                RenderSidebarEntry(0, EllesmereUI.L("All Bank Tabs"), 413587, charUsed, selView == 0)
            else
                RenderSidebarEntry(0, EllesmereUI.L("All Bank Tabs"), 413587, charUsed, selView == 0)
                RenderSidebarEntry(-1, EllesmereUI.L("OneBank"), 1542860, charUsed, selView == -1)
            end
        end

        -- Warband "All" and "One" entries
        if hasWarband then
            if defaultOneBag then
                RenderSidebarEntry(-3, EllesmereUI.L("OneWarbank"), 1542854, warbUsed, selView == -3)
                RenderSidebarEntry(-2, EllesmereUI.L("All Warbank Tabs"), 1542854, warbUsed, selView == -2)
            else
                RenderSidebarEntry(-2, EllesmereUI.L("All Warbank Tabs"), 1542854, warbUsed, selView == -2)
                RenderSidebarEntry(-3, EllesmereUI.L("OneWarbank"), 1542854, warbUsed, selView == -3)
            end
        end
    end

    -- Category entries, mirroring the bags sidebar: group header, then its
    -- members indented under it, then the per-category detail split as a third
    -- level -- shown only for the selected branch, or the sidebar would run to
    -- fifty-odd entries on a full bank.
    if _catIndex and BP().bankCategorySidebar then
        local CM = _G.EUI_CategoryManager
        local cats = (CM and CM:GetCategories()) or {}

        local function CountFor(cat)
            local cb = cat._defaultName and _catIndex.byKey[cat._defaultName]
            return cb and #cb.slots or 0
        end

        local function EmitDetail(cat, indent)
            local key = cat._defaultName
            local bs = key and _catIndex.detailByKey[key]
            if not bs or collapsed then return end
            -- Expand only under the selected category, or under a selected group
            -- that this category belongs to. Nested sets always show, as in the bags.
            local open = _catSel and (_catSel.key == key
                or (_catSel.group and _catSel.group == cat.groupName))
            if not open and DetailModeForCategory(cat) ~= "set" then return end
            for _, b in ipairs(bs) do
                RenderSidebarEntry(nil, b.label, b.icon or cat.icon or 134400, #b.slots,
                    _catSel and _catSel.key == key and _catSel.detail == b.label,
                    indent, { key = key, detail = b.label }, cat.isAtlas)
            end
        end

        local anyCat = false
        local renderedGroups = {}
        -- A turned-off category holds nothing here (its items are the catch-all's)
        -- and lends its group no icon
        local dc = BP().bagDisabledCategories
        for _, cat in ipairs(cats) do
            -- Pinned / Recent / Reagent Bag / Special Bags / Keyring are bag-side concepts with
            -- no bank equivalent; ClassifyItem never routes bank items to them anyway.
            if not (cat.isPinned or cat.isRecent or cat.isReagentBag or cat.isSpecialBag or cat.isKeyring) then
                if cat.groupName then
                    if not renderedGroups[cat.groupName] then
                        renderedGroups[cat.groupName] = true
                        local members = (CM and CM:GetGroupMembers(cat.groupName)) or {}
                        local total, firstCat = 0, nil
                        for _, mi in ipairs(members) do
                            local mc = cats[mi]
                            if mc and not CM:IsCategoryOff(mc, dc) then
                                total = total + CountFor(mc)
                                if not firstCat then firstCat = mc end
                            end
                        end
                        if total > 0 then
                            if not anyCat then anyCat = true; ShowDivider("_catDivider") end
                            RenderSidebarEntry(nil, CM:GroupDisplayName(cat.groupName),
                                (firstCat and firstCat.icon) or 134400, total,
                                _catSel and _catSel.group == cat.groupName,
                                0, { group = cat.groupName },
                                firstCat and firstCat.isAtlas)
                            for _, mi in ipairs(members) do
                                local mc = cats[mi]
                                local n = mc and CountFor(mc) or 0
                                if mc and n > 0 then
                                    RenderSidebarEntry(nil, mc.name, mc.icon or 134400, n,
                                        _catSel and _catSel.key == mc._defaultName and not _catSel.detail,
                                        1, { key = mc._defaultName }, mc.isAtlas)
                                    EmitDetail(mc, 2)
                                end
                            end
                        end
                    end
                else
                    local n = CountFor(cat)
                    if n > 0 then
                        if not anyCat then anyCat = true; ShowDivider("_catDivider") end
                        RenderSidebarEntry(nil, cat.name, cat.icon or 134400, n,
                            _catSel and _catSel.key == cat._defaultName and not _catSel.detail,
                            0, { key = cat._defaultName }, cat.isAtlas)
                        EmitDetail(cat, 1)
                    end
                end
            end
        end
        if not anyCat and sidebarChild._catDivider then sidebarChild._catDivider:Hide() end
    elseif sidebarChild._catDivider then
        sidebarChild._catDivider:Hide()
    end

    if nested then
        -- buy entries go at the bottom
        local canBuyChar = not _warbandOnly and C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs
            and C_Bank.CanPurchaseBankTab(Enum.BankType.Character)
            and not C_Bank.HasMaxBankTabs(Enum.BankType.Character)
        local canBuyWarband = C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs
            and C_Bank.CanPurchaseBankTab(Enum.BankType.Account)
            and not C_Bank.HasMaxBankTabs(Enum.BankType.Account)
        if canBuyChar or canBuyWarband then ShowDivider("_buyDivider") end
        if canBuyChar then RenderPurchaseEntry(Enum.BankType.Character, "Buy Bank Tab") end
        if canBuyWarband then RenderPurchaseEntry(Enum.BankType.Account, "Buy Warbank Tab") end
    else
        if not _warbandOnly and showTabs then
            ShowDivider("_bankTabDivider")

            -- Character bank tabs
            for ti, tab in ipairs(_allTabs) do
                if not tab.isWarband then
                    RenderSidebarEntry(ti, tab.name, tab.icon or 133652, tab._usedSlots, selView == ti)
                end
            end
        else
            if sidebarChild._bankTabDivider then sidebarChild._bankTabDivider:Hide() end
        end

        -- Purchase character bank tab, outside the tab list: hiding the tabs must not
        -- remove the only way to buy one. Matches the warband entry below.
        if not _warbandOnly and C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs
            and C_Bank.CanPurchaseBankTab(Enum.BankType.Character)
            and not C_Bank.HasMaxBankTabs(Enum.BankType.Character) then
            if not showTabs then ShowDivider("_bankTabDivider") end
            RenderPurchaseEntry(Enum.BankType.Character, "Buy Bank Tab")
        end

        -- Warband individual tabs
        if hasWarband and showTabs then
            ShowDivider("_warbandDivider")

            for ti, tab in ipairs(_allTabs) do
                if tab.isWarband then
                    RenderSidebarEntry(ti, tab.name, tab.icon or 1542854, tab._usedSlots, selView == ti)
                end
            end
        else
            if sidebarChild._warbandDivider then sidebarChild._warbandDivider:Hide() end
            if sidebarChild._warbandTabDivider then sidebarChild._warbandTabDivider:Hide() end
        end
        -- Purchase warband bank tab
        if C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs
            and C_Bank.CanPurchaseBankTab(Enum.BankType.Account)
            and not C_Bank.HasMaxBankTabs(Enum.BankType.Account) then
            if not hasWarband then
                ShowDivider("_warbandDivider")
            end
            RenderPurchaseEntry(Enum.BankType.Account, "Buy Warbank Tab")
        end
    end

    -- Set scroll child height so scrolling works when content overflows
    sidebarChild:SetHeight(math.abs(y) + 4)
end

-------------------------------------------------------------------------------
--  Events: Open/Close Bank
-------------------------------------------------------------------------------
-- Debounced refresh (many BAG_UPDATE/PLAYERBANKSLOTS_CHANGED fire rapidly): 0.1 s
-- after the first event. While a bank sort runs, its stream of moves would repaint
-- ten times a second for the whole sort: after the first paint, a window in which
-- events kept landing re-arms on the trailing edge instead (at most four 0.1 s
-- deferrals), as the bags' refresh does in a burst, so the sort still shows its
-- progress about twice a second and is painted once more when it settles.
local bankRefreshPending, bankRefreshAgain, bankRefreshDefers, bankRefreshBurst = false, false, 0, false
local function FireBankRefresh()
    if bankSortLocked and bankRefreshBurst and bankRefreshAgain and bankRefreshDefers < 4 then
        bankRefreshAgain = false
        bankRefreshDefers = bankRefreshDefers + 1
        C_Timer.After(0.1, FireBankRefresh)
        return
    end
    bankRefreshBurst = bankRefreshAgain and bankSortLocked
    bankRefreshPending, bankRefreshAgain, bankRefreshDefers = false, false, 0
    if EUI_Bank:IsVisible() then
        -- an item-event pass: it may hold
        ns.Hold.events.bank = true
        EUI_Bank:RefreshBank()
        if RefreshBankBags then RefreshBankBags() end
    end
end
local function ScheduleBankRefresh()
    if bankRefreshPending then bankRefreshAgain = true; return end
    bankRefreshPending, bankRefreshAgain, bankRefreshDefers = true, false, 0
    C_Timer.After(0.1, FireBankRefresh)
end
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
        -- Detect portable warbank (AccountBanker = warband only, no character bank)
        _warbandOnly = C_PlayerInteractionManager
            and C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.AccountBanker)
            or false
        if _warbandOnly then
            _viewBeforeWarband = _viewBeforeWarband or { view = _selectedView, cat = _catSel }
            local defaultOneBag = BankDefaultsToOne()
            _selectedView = defaultOneBag and -3 or -2
        elseif _viewBeforeWarband then
            _selectedView, _catSel = _viewBeforeWarband.view, _viewBeforeWarband.cat
            _viewBeforeWarband = nil
        end
        -- Position
        EUI_Bank:ClearAllPoints()
        if BP().bankPosition then
            local pos = BP().bankPosition
            EUI_Bank:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
        else
            EUI_Bank:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 15, -100)
        end
        -- Clear search on open
        if EUI_Bank._searchBox then
            EUI_Bank._searchBox:SetText("")
            EUI_Bank._searchBox:ClearFocus()
        end
        EUI_Bags.ClearSearch()
        local bankScale = BP().bagScale or 1
        EUI_Bank:SetScale(bankScale)
        EUI_Bank:Show()
        EUI_Bank:Raise()
        EUI_Bank:RepinIconLevels()
        ns.SettleWindowPos(EUI_Bank, "bankPosition")
        -- Controller cursor: scroll step buttons and a visible scrollbar,
        -- built only once a controller is in use.
        if EUI_Bank._padBuilt or EUI.PadInUse() then
            EUI_Bank._padBuilt = true
            local on = EUI.PadInUse()
            track.PadSync(on)
            ns.PadSidebarSync(sidebarHdr, sidebarSF, sidebarChild, "bankSidebarCollapsed", on)
        end
        -- Auto-open bags alongside bank if not already visible
        if EUI_Bags and not EUI_Bags:IsVisible() and ns.BagAutoWindowOn("bagAutoOpenWindows", "bank") then
            ns.ScaleBagsForOpen()  -- Window Scale, as the bag key's open path
            EUI_Bags:Show()
            if EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
            EUI_Bank._autoOpenedBags = true
        else
            EUI_Bank._autoOpenedBags = false
            -- Refresh bags so warbank dim overlay applies immediately
            if EUI_Bags and EUI_Bags:IsVisible() and EUI_Bags.RefreshInventory then
                EUI_Bags:RefreshInventory()
            end
        end
        -- Set initial size so frame is visible immediately
        local gridW = GetBankColumns() * (SLOT_SIZE + SPACING)
        EUI_Bank:SetWidth(GetBankSidebarWidth() + gridW + 10 * 2 + SCROLLBAR_HIT_W + 2)
        EUI_Bank:SetHeight(GetBankHeight())
        -- Bank item data loads asynchronously after BANKFRAME_OPENED.
        -- Defer discovery + refresh to next frame via OnUpdate.
        if not EUI_Bank._openPoller then
            EUI_Bank._openPoller = CreateFrame("Frame")
        end
        EUI_Bank._openPoller:SetScript("OnUpdate", function(self)
            self:SetScript("OnUpdate", nil)
            if not EUI_Bank:IsVisible() then return end
            DiscoverBankTabs()
            EUI_Bank:RefreshBank()
            if RefreshBankBags then RefreshBankBags() end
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
        -- removes that tab.
        if EUI_Bank:IsVisible() then
            local selTab = _selectedView > 0 and _allTabs[_selectedView]
            DiscoverBankTabs()
            if selTab then
                _selectedView = BankDefaultsToOne() and -1 or 0
                for i, tab in ipairs(_allTabs) do
                    if tab.bagID == selTab.bagID then _selectedView = i; break end
                end
            end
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
    -- The Compact display's grow-only width (RefreshBank)
    EUI_Bank._compactCols, EUI_Bank._compactW = nil, nil
    -- A close ends the layout hold; every hide (Alt-Z too) closes the bank below
    ns.Hold.Release("bank")
    if EUI_BankTabConfigFrame then
        EUI_BankTabConfigFrame:Hide()
    end
    if C_Bank then C_Bank.CloseBankFrame() end
    -- Clear warbank dim overlays on bags
    if _G.EUI_Bags and _G.EUI_Bags:IsVisible() and _G.EUI_Bags.RefreshInventory then
        _G.EUI_Bags:RefreshInventory()
    end
end)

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
        HEADER_H = header:GetHeight() + 1
        local inset = ns.ForeverBagSidebarInset(EUI_Bank)
        sidebar._leftInset = inset
        sidebar:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", inset, -header:GetHeight())
        sidebar:SetPoint("BOTTOMLEFT", EUI_Bank, "BOTTOMLEFT", inset, FOOTER_H)
        sidebar:SetWidth(GetBankSidebarContentWidth())
        sidebarChild:SetWidth(GetBankSidebarContentWidth())
        sf:SetPoint("TOPLEFT", EUI_Bank, "TOPLEFT", GetBankSidebarWidth(), -HEADER_H)
        sf:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", -7, FOOTER_H)
        track:SetPoint("TOPRIGHT", EUI_Bank, "TOPRIGHT", -7, -HEADER_H)
        track:SetPoint("BOTTOMRIGHT", EUI_Bank, "BOTTOMRIGHT", -7, FOOTER_H)
        hdrBg:Hide()
        header.separator:Hide()
        sidebarBg:SetColorTexture(0.10, 0.065, 0.035, 0.45)
        sidebar.separator:SetColorTexture(0.45, 0.33, 0.21, 0.85)

        ns.SkinForeverBagTitle(title, itemCount)
        ns.AddForeverBagPortrait(header, "Interface\\Icons\\INV_Misc_Coin_01")
        ns.PositionForeverBagClose(close)

        sortBtn:ClearAllPoints()
        sortBtn:SetPoint("RIGHT", header, "TOPRIGHT", -9, header._foreverToolsY)
        bankSearch:ClearAllPoints()
        bankSearch:SetPoint("LEFT", header, "TOPLEFT", 45, header._foreverToolsY)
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
    -- Apply default view based on setting
    if BankDefaultsToOne() then
        _selectedView = -1
    end
    -- Register for Escape close (arrive: Relaxed Animations fades the bank in
    -- as it opens, no code writes its alpha; closeAtOnce: every close hides
    -- it at once, Escape too)
    if EUI and EUI.RegisterEscapeClose then
        EUI.RegisterEscapeClose(EUI_Bank, { arrive = true, closeAtOnce = true })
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
