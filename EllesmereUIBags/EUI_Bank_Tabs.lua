if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_Tabs.lua: the bank sidebar's view, tab and purchase rows, the Forever bank bag slots and base-tab prompt.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local GetFont = I.GetFont
local InCombatLockdown = InCombatLockdown

local Tabs = {}
ns.BankTabs = Tabs

local VIEW_SEL = { all = 0, multibag = -2, tab = -2 }
function Tabs.ViewSel(view)
    return VIEW_SEL[ns.BankViewLayout(view)]
end

-- A tab's used slots, counted once per refresh (ClearUsed)
function Tabs.Used(src, t)
    if not t.used then
        local n = 0
        for slot = 1, src:NumSlots(t.bagID) do
            if src:Info(t.bagID, slot) then n = n + 1 end
        end
        t.used = n
    end
    return t.used
end
local Used = Tabs.Used
function Tabs.ClearUsed(win)
    for _, src in pairs(win.sources) do
        for _, t in ipairs(src:Tabs()) do t.used = nil end
    end
end
local function CanBuy(bankType)
    return C_Bank and C_Bank.CanPurchaseBankTab and C_Bank.HasMaxBankTabs and bankType
        and C_Bank.CanPurchaseBankTab(bankType) and not C_Bank.HasMaxBankTabs(bankType)
end

-- Whether the window can show a bank: at a Warband-only banker only the warband one, offline only one with saved data
function Tabs.KindAvailable(win, kind)
    local src = win.sources[kind]
    if not src then return false end
    if not src:Live() then return src:Has() end
    if kind == "char" then return not win.warbandOnly end
    local locked = C_Bank and C_Bank.FetchBankLockedReason and Enum.BankType
        and C_Bank.FetchBankLockedReason(Enum.BankType.Account) ~= nil
    return not locked
end

-- A bank view row follows the bank's hidden views (both banks share them); All Items stays when All Bank Tabs hides
function Tabs.ViewRowShown(win, view)
    local layout = ns.BankViewLayout(view)
    if layout ~= "all" and layout ~= "multibag" then return true end
    return ns.WinViewShown(win, layout)
end
local ViewRowShown = Tabs.ViewRowShown

-- The view rows of the selected bank while it has tabs
function Tabs.SidebarViews(win, list)
    local kind = win.bankKind
    local src = win.sources[kind]
    local tabs = src:Tabs()
    if #tabs == 0 then return end
    local count = 0
    for _, t in ipairs(tabs) do count = count + Used(src, t) end
    for _, v in ipairs(ns.BankViews(kind)) do
        if ViewRowShown(win, v.id) then
            list[#list + 1] = {
                catIdx = Tabs.ViewSel(v.id), view = v.id, name = v.label,
                icon = v.icon, count = count, top = true,
            }
        end
    end
end

function Tabs.SidebarExtras(win, list)
    if win:Cfg("bankHideTabsInSidebar") == true then return end
    local kind = win.bankKind
    local src = win.sources[kind]
    for n, t in ipairs(src:Tabs()) do
        list[#list + 1] = {
            catIdx = -2, view = "tab:" .. t.bagID, tabBag = t.bagID, name = t.name,
            icon = t.icon or (kind == "warband" and 1542854 or 133652), count = Used(src, t),
            divAbove = n == 1,
        }
    end
    local bankType = ns.BankTypeOf(kind)
    if src:Live() and Tabs.KindAvailable(win, kind) and CanBuy(bankType) then
        list[#list + 1] = {
            catIdx = -100, purchase = bankType, icon = 133784,
            name = EllesmereUI.L(kind == "warband" and "Buy Warband Bank Tab" or "Buy Bank Tab"),
        }
    end
end

local purchaseBtns = {}
local function PurchaseButton(sidebar, bankType)
    local b = purchaseBtns[bankType]
    if b or InCombatLockdown() then return b end
    b = CreateFrame("Button", nil, sidebar, "BankPanelPurchaseButtonScriptTemplate")
    b:SetAttribute("overrideBankType", bankType)
    b:EnableMouse(true)
    b:SetAlpha(0)
    b:Hide()
    b:SetScript("OnEnter", function(self)
        if self._visualBtn then self._visualBtn._bg:SetColorTexture(1, 1, 1, 0.06) end
    end)
    b:SetScript("OnLeave", function(self)
        if self._visualBtn then self._visualBtn._bg:SetColorTexture(1, 1, 1, 0) end
    end)
    purchaseBtns[bankType] = b
    return b
end

-- Secure purchase buttons sit over their rows (created and moved out of combat only)
function Tabs.SidebarPainted(win, btns, n)
    if InCombatLockdown() then
        local wanted
        for i = 1, n do
            local bankType = btns[i]._purchase
            if bankType then
                wanted = wanted or {}
                wanted[bankType] = btns[i]
            end
        end
        -- An overlay stays only over the row it was anchored to; the deferred refresh moves the rest
        for bankType, b in pairs(purchaseBtns) do
            if not (wanted and wanted[bankType] == b._visualBtn) then b:Hide() end
        end
        if wanted then ns.CombatQueue.Defer("bankPurchaseRows", function() win.frame:RefreshBank() end) end
        return
    end
    local placed = {}
    for i = 1, n do
        local btn = btns[i]
        local bankType = btn._purchase
        if bankType then
            btn:SetAlpha(0.6)
            btn._count:Hide()
            local sec = PurchaseButton(btn:GetParent(), bankType)
            sec._visualBtn = btn
            sec:SetParent(btn:GetParent())
            sec:ClearAllPoints()
            sec:SetAllPoints(btn)
            sec:SetFrameLevel(btn:GetFrameLevel() + 20)
            sec:Show()
            placed[bankType] = true
        else
            btn:SetAlpha(1)
        end
    end
    for bankType, b in pairs(purchaseBtns) do
        if not placed[bankType] then b:Hide() end
    end
end

-- Forever: the base bank's free first tab, offered over the empty item area
local prompt
local function BaseTabFree(win)
    if win.warbandOnly or not C_Bank.CanPurchaseBankTab(Enum.BankType.Character) then return false end
    local data = C_Bank.FetchNextPurchasableBankTabData(Enum.BankType.Character)
    return data ~= nil and data.tabCost == 0
end
function Tabs.UpdateBaseTabPrompt(win, show)
    if not EUI.IS_FOREVER then return end
    if not (show and BaseTabFree(win)) then
        if prompt then prompt:Hide() end
        return
    end
    if not prompt then
        if InCombatLockdown() then return end
        local sf = win.frame._scrollFrame
        prompt = CreateFrame("Frame", nil, win.frame)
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
        local buy = CreateFrame("Button", nil, prompt, "BankPanelPurchaseButtonScriptTemplate")
        buy:SetAttribute("overrideBankType", Enum.BankType.Character)
        buy:SetAllPoints(visual)
        buy:SetFrameLevel(visual:GetFrameLevel() + 5)
        buy:SetScript("OnEnter", function() visual:GetScript("OnEnter")(visual) end)
        buy:SetScript("OnLeave", function() visual:GetScript("OnLeave")(visual) end)
    end
    prompt:Show()
end

local emptyLine
function Tabs.UpdateEmptyState(win, show)
    if not show then
        if emptyLine then emptyLine:Hide() end
        return
    end
    if not emptyLine then
        local sf = win.frame._scrollFrame
        emptyLine = CreateFrame("Frame", nil, win.frame)
        emptyLine:SetAllPoints(sf)
        emptyLine:SetFrameLevel(sf:GetFrameLevel() + 10)
        local msg = emptyLine:CreateFontString(nil, "OVERLAY")
        msg:SetFont(GetFont(), 13, "")
        msg:SetTextColor(1, 1, 1, 0.75)
        msg:SetWidth(300)
        msg:SetJustifyH("CENTER")
        msg:SetPoint("CENTER", emptyLine, "CENTER", 0, 0)
        msg:SetText(EllesmereUI.L("No bank data saved yet. Visit a banker on that character once."))
    end
    emptyLine:Show()
end

local function AtBanker(win) return win.atBanker and win.sources.char:Live() end

-- Forever: a bag on the cursor dropped on the live bank goes to an empty bank slot under it, else the first free one
function Tabs.BagDrop(win)
    if not EUI.IS_FOREVER then return end
    win.bagDropTargets = function()
        if AtBanker(win) then return win.sources.char:AllContainers() end
    end
    local function DropBag()
        local targets = win.bagDropTargets()
        if targets then ns.DropCursorBag(targets) end
    end
    win.dropBag = DropBag
    win.frame:HookScript("OnMouseUp", function(_, button) if button == "LeftButton" then DropBag() end end)
    win.frame:HookScript("OnReceiveDrag", DropBag)
end

-- Forever: the bank bag slots window under Show Bank Bags, read only on a saved bank
local bagsWin
local function BuildBankBagsWindow(win)
    local bank = win.frame
    local BANK_BAG_SLOTS = Enum.BagIndex.Characterbanktab
    local SetInsetBorderColor = ns.SetInsetBorderColor
    bagsWin = CreateFrame("Frame", nil, bank)
    bagsWin:Hide()
    bagsWin:SetFrameLevel(bank:GetFrameLevel() + 20)
    bagsWin:EnableMouse(true)
    bagsWin:SetClampedToScreen(true)
    local winBg = bagsWin:CreateTexture(nil, "BACKGROUND")
    winBg:SetAllPoints()
    winBg:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    EUI.PanelPP.CreateBorder(bagsWin, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    bagsWin:SetPoint("BOTTOMRIGHT", bank._bagsBtn, "TOPRIGHT", 0, 2)

    local function PickupBag(self)
        if not (self.bought and win.sources.char:Live()) then return end
        local cursorType = GetCursorInfo()
        if cursorType and cursorType ~= "item" then return end
        local bag = Enum.BagIndex.CharacterBankTab_1 + self.bagSlot - 1
        if ns.CursorHoldsBag() or not ns.PutCursorItemInBag(bag) then
            if InCombatLockdown() then return end
            C_Container.PickupContainerItem(BANK_BAG_SLOTS, self.bagSlot)
        end
    end
    local function Live() return AtBanker(win) end
    local function BankBags()
        local out = {}
        for _, b in ipairs(win.sources.char:AllContainers()) do out[#out + 1] = b end
        return out
    end
    local function MenuContext(self)
        local bank = BankBags()
        local unequip = BankBags()
        for b = 0, 4 do unequip[#unequip + 1] = b end
        return {
            key = "bank", bag = Enum.BagIndex.CharacterBankTab_1 + self.bagSlot - 1, targets = bank, unequipTargets = unequip,
            pickupBag = function() C_Container.PickupContainerItem(BANK_BAG_SLOTS, self.bagSlot) end,
        }
    end
    local function OnClick(self, button)
        if button == "RightButton" and self.hasBag and self.bought and Live() and not GetCursorInfo() then
            ns.OpenBagSlotMenu(self, MenuContext(self))
            return
        end
        PickupBag(self)
    end
    local DropBag = win.dropBag or function() end
    bagsWin:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then DropBag() end end)
    bagsWin:SetScript("OnReceiveDrag", DropBag)
    local slots = {}
    local function BagSlot(idx)
        if slots[idx] then return slots[idx] end
        local btn = CreateFrame("Button", nil, bagsWin)
        ns.SizeSlot(btn)
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn:RegisterForDrag("LeftButton")
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        btn.Count = btn:CreateFontString(nil, "OVERLAY")
        EUI.ApplyIconTextFont(btn.Count, GetFont(), win:Cfg("bagCountFontSize") or 11, "bags")
        btn.Count:SetPoint("BOTTOMRIGHT", -2, 2)
        btn.Count:SetTextColor(1, 1, 1)
        ns.CreateInsetBorder(btn, true)
        btn:SetScript("OnClick", OnClick)
        btn:SetScript("OnDragStart", PickupBag)
        btn:SetScript("OnReceiveDrag", PickupBag)
        ns.Mover.SetBagContext(Enum.BagIndex.CharacterBankTab_1 + idx, function()
            if Live() then return MenuContext({ bagSlot = idx + 1 }) end
        end)
        btn:SetScript("OnEnter", function(self)
            SetInsetBorderColor(self, 1, 1, 1, 1)
            if self.hasBag and self.savedLink then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.savedLink)
                GameTooltip:Show()
            elseif self.hasBag then
                local bag = Enum.BagIndex.CharacterBankTab_1 + self.bagSlot - 1
                local link = C_Container.GetContainerItemLink(BANK_BAG_SLOTS, self.bagSlot)
                local total, free = C_Container.GetContainerNumSlots(bag), C_Container.GetContainerNumFreeSlots(bag)
                local tip = (link and C_Item.GetItemInfo(link) or BANK_BAG) .. "  (" .. (total - free) .. "/" .. total .. ")"
                if self.bought and Live() then tip = tip .. ns.BagSlotHints() end
                EUI.ShowWidgetTooltip(self, tip)
            elseif self.bought or win.sources.char:Live() then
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

    local buyBtn
    local function NextSlotCost()
        local data = C_Bank.CanPurchaseBankTab(Enum.BankType.Character)
            and C_Bank.FetchNextPurchasableBankTabData(Enum.BankType.Character)
        if not data then return nil end
        return data.tabCost, data.canAfford
    end
    local function PlaceBuyButton(slot)
        if not slot or not win.sources.char:Live() or not NextSlotCost() then
            if buyBtn then buyBtn:Hide() end
            return
        end
        if not buyBtn then
            if InCombatLockdown() then return end
            buyBtn = CreateFrame("Button", nil, bagsWin, "BankPanelPurchaseButtonScriptTemplate")
            buyBtn:SetAttribute("overrideBankType", Enum.BankType.Character)
            buyBtn:SetScript("OnEnter", function(self)
                local s = self._slot
                if not s then return end
                SetInsetBorderColor(s, 1, 1, 1, 1)
                local cost, canAfford = NextSlotCost()
                local text = BANK_BAG_PURCHASE
                if cost then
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
        if InCombatLockdown() then return end
        buyBtn._slot = slot
        buyBtn:ClearAllPoints()
        buyBtn:SetAllPoints(slot)
        buyBtn:SetFrameLevel(slot:GetFrameLevel() + 5)
        buyBtn:Show()
    end

    -- The saved bank: its bag in a slot and that bag's free slots, read only
    local function SavedBag(src, saved, bagSlot)
        local bag = saved[bagSlot]
        if not bag then return nil end
        return { iconFileID = bag.icon or (bag.id and C_Item.GetItemIconByID(bag.id)), quality = bag.quality },
            src:TabFree(bagSlot), ns.Offline.ItemString(bag.link)
    end

    function bagsWin:RefreshBags()
        if not self:IsShown() then return end
        local size, gap = win.slotSize, win.spacing
        local src = win.sources.char
        local live = src:Live()
        local saved = not live and src.BankBags and src:BankBags() or nil
        local maxBags = C_Bank.FetchMaxNumBankTabs(Enum.BankType.Character)
        local bought = live and C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character) or saved or {}
        local nextSlot
        local z = 0.08
        local n = 0
        for bagSlot = 2, maxBags do
            n = n + 1
            local btn = BagSlot(n)
            btn.bagSlot = bagSlot
            btn.bought = bought[bagSlot] ~= nil
            if not btn.bought and not nextSlot then nextSlot = btn end
            local info, free, link
            if live then
                info = btn.bought and C_Container.GetContainerItemInfo(BANK_BAG_SLOTS, bagSlot)
                free = info and C_Container.GetContainerNumFreeSlots(Enum.BagIndex.CharacterBankTab_1 + bagSlot - 1)
            elseif saved then
                info, free, link = SavedBag(src, saved, bagSlot)
            end
            btn.savedLink = link
            btn.hasBag = info and true or false
            btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
            btn.icon:SetTexture(info and info.iconFileID or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
            btn.icon:SetDesaturated(not btn.bought)
            btn.icon:SetAlpha(btn.bought and 1 or 0.35)
            if info and free then
                btn.Count:SetText(free)
                btn.Count:Show()
            else
                btn.Count:Hide()
            end
            local q = info and info.quality
            if q and q > 0 then
                btn._bdrR, btn._bdrG, btn._bdrB = ns.QualityBorderColor(q)
            else
                btn._bdrR, btn._bdrG, btn._bdrB = 0.25, 0.25, 0.25
            end
            SetInsetBorderColor(btn, btn._bdrR, btn._bdrG, btn._bdrB, 1)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", self, "TOPLEFT", 10 + (n - 1) * (size + gap), -10)
            btn:Show()
        end
        for i = n + 1, #slots do slots[i]:Hide() end
        PlaceBuyButton(nextSlot and nextSlot.bagSlot == #bought + 1 and nextSlot or nil)
        self:SetSize(math.max(n, 1) * (size + gap) + 16, size + 20)
    end
    bagsWin:SetScript("OnShow", function(self)
        if not self._foreverStyled and ns.SkinForeverBagWindow(self, winBg) then
            self._foreverStyled = true
            EUI.PanelPP.HideBorder(self)
        end
        self:RefreshBags()
    end)
end

function Tabs.BagsWindow(win)
    if not EUI.IS_FOREVER then return nil end
    if not bagsWin then BuildBankBagsWindow(win) end
    return bagsWin
end
function Tabs.RefreshBankBags()
    if bagsWin then bagsWin:RefreshBags() end
end

I.broken = false
