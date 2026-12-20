if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_Money.lua: the bank footer (warband gold, warband withdraw / deposit, item deposit).
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local SetBagFont, GetAccentRGB, BP = I.SetBagFont, I.GetAccentRGB, I.BP

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:14:14:0:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:14:14:0:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:14:14:0:0|t"
local GOLD_R, GOLD_G, GOLD_B = 0.855, 0.722, 0.259

-- colorblind mode writes coins as letters, like Blizzard's money frames; the coins the Money section hides stay out
local function FormatGold(copper)
    local cb = C_CVar and C_CVar.GetCVarBool("colorblindMode")
    local g = cb and (GOLD_AMOUNT_SYMBOL or "g") or GOLD_ICON
    local s = cb and (SILVER_AMOUNT_SYMBOL or "s") or SILVER_ICON
    local c = cb and (COPPER_AMOUNT_SYMBOL or "c") or COPPER_ICON
    local hide = BP().bagHideCoins
    if type(hide) ~= "table" then hide = {} end
    copper = copper or 0
    local gold = math.floor(copper / 10000)
    local silver = math.floor(copper / 100) % 100
    local cop = copper % 100
    local parts = {}
    if gold > 0 and not hide.gold then parts[#parts + 1] = BreakUpLargeNumbers(gold) .. g end
    if silver > 0 and not hide.silver then parts[#parts + 1] = silver .. s end
    if cop > 0 and not hide.copper then parts[#parts + 1] = cop .. c end
    if #parts == 0 then return "0" .. ((not hide.gold and g) or (not hide.silver and s) or c) end
    return table.concat(parts, " ")
end

local function GoldText(footer, tip, point, x)
    local fs = footer:CreateFontString(nil, "OVERLAY")
    SetBagFont(fs, 11)
    fs:SetPoint(point, footer, point, x, 0)
    fs:SetTextColor(1, 1, 1)
    local hit = CreateFrame("Frame", nil, footer)
    hit:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 4)
    hit:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -4)
    hit:SetFrameLevel(footer:GetFrameLevel() + 5)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, tip) end)
    hit:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    return fs, hit
end

local function MoneyButton(footer, label, tip)
    local PP = EUI.PP
    local btn = CreateFrame("Button", nil, footer)
    btn:SetSize(70, 18)
    btn:EnableMouse(true)
    btn:SetFrameLevel(footer:GetFrameLevel() + 2)
    if PP and PP.CreateBorder then PP.CreateBorder(btn, GOLD_R, GOLD_G, GOLD_B, 0.8, 1, "OVERLAY", 7) end
    local lbl = btn:CreateFontString(nil, "OVERLAY")
    SetBagFont(lbl, 9)
    lbl:SetPoint("CENTER", btn, "CENTER", 0, 0)
    lbl:SetText(EllesmereUI.L(label))
    lbl:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 0.8)
    btn:SetScript("OnEnter", function(self)
        lbl:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 1)
        if PP and PP.SetBorderColor then PP.SetBorderColor(self, GOLD_R, GOLD_G, GOLD_B, 1) end
        EUI.ShowWidgetTooltip(self, EllesmereUI.L(tip))
    end)
    btn:SetScript("OnLeave", function(self)
        lbl:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 0.8)
        if PP and PP.SetBorderColor then PP.SetBorderColor(self, GOLD_R, GOLD_G, GOLD_B, 0.8) end
        EUI.HideWidgetTooltip()
    end)
    return btn
end

local function ShowMoneyPopup(title, onAccept)
    EUI:ShowInputPopup({
        title = EllesmereUI.L(title), message = EllesmereUI.L("Enter an amount:"),
        money = true, confirmText = ACCEPT, cancelText = CANCEL, modernBlizz = true,
        onConfirm = function(copper)
            if copper and copper > 0 then onAccept(copper) end
        end,
    })
end

function ns.BankFooterInset(bank, px)
    local wg = bank._warbandGoldText
    if not wg then return end
    wg:ClearAllPoints()
    local footer = wg:GetParent()
    if footer._coinBox then wg:SetPoint("RIGHT", footer._coinBox, "RIGHT", -(5 + px), 0)
    else wg:SetPoint("RIGHT", footer, "RIGHT", -(8 + px), 0) end
end

function ns.BuildBankFooter(bank, footer)
    local warbandGold, warbandHit = GoldText(footer, EllesmereUI.L("Warband Gold") .. "\n" .. EllesmereUI.L("Coins follow the bags' Footer settings."), "RIGHT", -10)
    bank._warbandGoldText = warbandGold

    local acct = Enum.BankType and Enum.BankType.Account
    local deposit = MoneyButton(footer, "Deposit", "Deposit to Warband Bank")
    deposit:SetPoint("RIGHT", warbandGold, "LEFT", -14, 0)
    local withdraw = MoneyButton(footer, "Withdraw", "Withdraw from Warband Bank")
    withdraw:SetPoint("RIGHT", deposit, "LEFT", -8, 0)
    withdraw:SetScript("OnClick", function()
        if not C_Bank.CanWithdrawMoney(acct) then return end
        ShowMoneyPopup("Withdraw from Warband Bank", function(copper) C_Bank.WithdrawMoney(acct, copper) end)
    end)
    deposit:SetScript("OnClick", function()
        if not C_Bank.CanDepositMoney(acct) then return end
        ShowMoneyPopup("Deposit to Warband Bank", function(copper) C_Bank.DepositMoney(acct, copper) end)
    end)

    local items = CreateFrame("Button", nil, footer)
    items:SetHeight(18)
    items:SetPoint("RIGHT", withdraw, "LEFT", -8, 0)
    items:EnableMouse(true)
    local itemsLabel = items:CreateFontString(nil, "OVERLAY")
    SetBagFont(itemsLabel, 10)
    itemsLabel:SetPoint("CENTER", items, "CENTER", 0, 0)
    itemsLabel:SetTextColor(GetAccentRGB())
    items:SetScript("OnEnter", function() itemsLabel:SetTextColor(1, 1, 1, 1) end)
    items:SetScript("OnLeave", function() itemsLabel:SetTextColor(GetAccentRGB()) end)
    items:SetScript("OnClick", function(self)
        if self._bankType then C_Bank.AutoDepositItemsIntoBank(self._bankType) end
    end)

    -- The footer width its controls take from the right edge
    function bank:FooterReserve()
        local px = 0
        if warbandGold:IsShown() then px = warbandGold:GetStringWidth() + 10 end
        if deposit:IsShown() then px = px + 14 + deposit:GetWidth() + 8 + withdraw:GetWidth() end
        if items:IsShown() then px = px + 8 + items:GetWidth() end
        return math.max(px, 10) + 10 + (bank._gripInset or 0)
    end
    function bank:UpdateFooterGold()
        local src = bank._win and bank._win.source
        if src and not src:Live() then
            warbandGold:SetText(FormatGold(src:WarbandMoney() or 0))
            return
        end
        warbandGold:SetText(FormatGold(EUI.GetGoldLedger().WarbandMoney() or 0))
    end
    function bank:UpdateDepositButton(isWarband, noTab, offline)
        if isWarband then
            itemsLabel:SetText(EllesmereUI.L("Deposit Warbound Items"))
            items._bankType = acct
        else
            itemsLabel:SetText(EllesmereUI.L("Deposit Reagents"))
            items._bankType = Enum.BankType.Character
        end
        itemsLabel:SetTextColor(GetAccentRGB())
        items:SetWidth(itemsLabel:GetStringWidth() + 16)
        items:SetShown(not offline and not noTab and C_Bank.DoesBankTypeSupportAutoDeposit(items._bankType))
        local warbandOk = acct ~= nil and ns.Offline.HasWarband()
        local showGold = warbandOk
        if not offline then
            showGold = (C_Bank.CanViewBank(acct) and C_Bank.DoesBankTypeSupportMoneyTransfer(acct)) and true or false
        end
        local transfer = showGold and not offline
        if showGold == footer._moneyOk and transfer == footer._transfer then return end
        footer._moneyOk, footer._transfer = showGold, transfer
        withdraw:SetShown(transfer)
        deposit:SetShown(transfer)
        warbandGold:SetShown(showGold)
        warbandHit:SetShown(showGold)
        items:ClearAllPoints()
        if transfer then items:SetPoint("RIGHT", withdraw, "LEFT", -8, 0)
        else items:SetPoint("RIGHT", warbandGold, "RIGHT", 0, 0) end
    end
end

I.broken = false
