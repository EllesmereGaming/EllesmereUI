if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_TabSettings.lua: the bank tab settings dialog (name, icon, deposit assignments) a tab row's right-click opens.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local SetBagFont, FOOTER_H, GetAccentRGB = I.SetBagFont, I.FOOTER_H, I.GetAccentRGB

local EUI_BankTabConfigFrame

local function EnsureBankTabConfigFrame()
    if EUI_BankTabConfigFrame and EUI_BankTabConfigFrame.OpenBankTabSettings then return end
    if not EUI_BankTabConfigFrame then
        EUI_BankTabConfigFrame = CreateFrame("Frame", "EUI_BankFrame_TabSettingsMenu", EUI_BankFrame)
        EUI_BankTabConfigFrame:SetWidth(240)
        EUI_BankTabConfigFrame:SetFrameStrata("DIALOG")
        EUI_BankTabConfigFrame:Hide()
    end
    if not EUI.BuildCheckboxControl then EUI:EnsureLoaded() end
    if not EUI.BuildCheckboxControl then return end
    local bgAtlasBTC = EUI_BankTabConfigFrame:CreateTexture(nil, "BACKGROUND")
    bgAtlasBTC:SetAllPoints()
    bgAtlasBTC:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    local bgOverlayBTC = EUI_BankTabConfigFrame:CreateTexture(nil, "BACKGROUND", nil, 1)
    bgOverlayBTC:SetAllPoints()
    bgOverlayBTC:SetColorTexture(0, 0, 0, 0.25)
    EUI.MakeBorder(EUI_BankTabConfigFrame, 1, 1, 1, 0.15, EUI.PP)

    local headerBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    headerBTC:SetPoint("TOPLEFT", EUI_BankTabConfigFrame, "TOPLEFT", 0, 0)
    headerBTC:SetPoint("TOPRIGHT", EUI_BankTabConfigFrame, "TOPRIGHT", 0, 0)
    headerBTC:SetHeight(35)
    local hdrBgBTC = headerBTC:CreateTexture(nil, "BACKGROUND", nil, 1)
    hdrBgBTC:SetAllPoints(); hdrBgBTC:SetColorTexture(0, 0, 0, 0.5)

    local titleBTC = headerBTC:CreateFontString(nil, "OVERLAY")
    SetBagFont(titleBTC, 13)
    titleBTC:SetPoint("LEFT", headerBTC, "LEFT", 8, 0)
    titleBTC:SetTextColor(1, 1, 1)
    titleBTC:SetText(EllesmereUI.L("Edit Tab Settings"))

    local footerBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    footerBTC:SetPoint("BOTTOMLEFT", EUI_BankTabConfigFrame, "BOTTOMLEFT", 0, 0)
    footerBTC:SetPoint("BOTTOMRIGHT", EUI_BankTabConfigFrame, "BOTTOMRIGHT", 0, 0)
    footerBTC:SetHeight(FOOTER_H)
    local ftrBgBTC = footerBTC:CreateTexture(nil, "BACKGROUND", nil, 1)
    ftrBgBTC:SetAllPoints(); ftrBgBTC:SetColorTexture(0, 0, 0, 0.35)

    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local ftrSepBTC = footerBTC:CreateTexture(nil, "ARTWORK")
    ftrSepBTC:SetHeight(px)
    ftrSepBTC:SetPoint("TOPLEFT", footerBTC, "TOPLEFT", 0, 0)
    ftrSepBTC:SetPoint("TOPRIGHT", footerBTC, "TOPRIGHT", 0, 0)
    ftrSepBTC:SetColorTexture(0.15, 0.15, 0.15, 1)

    local WIDGET_HEIGHT = 22
    local PADDING_X = 8
    local PADDING_Y = 8
    local ar, ag, ab = GetAccentRGB()

    local contentHeight = 0

    local bodyBTC = CreateFrame("Frame", nil, EUI_BankTabConfigFrame)
    bodyBTC:SetPoint("TOPLEFT", headerBTC, "BOTTOMLEFT", 0, 0)
    bodyBTC:SetPoint("BOTTOMRIGHT", footerBTC, "TOPRIGHT", 0, 0)
    bodyBTC:SetWidth(EUI_BankTabConfigFrame:GetWidth())

    local bankTabNameLabel = bodyBTC:CreateFontString(nil, "OVERLAY")
    SetBagFont(bankTabNameLabel, 10)
    bankTabNameLabel:SetPoint("TOPLEFT", bodyBTC, "TOPLEFT", PADDING_X, -PADDING_Y)
    bankTabNameLabel:SetTextColor(1, 1, 1, 1)
    bankTabNameLabel:SetText(CHARACTER_BANK_TAB_NAME_PROMPT)
    contentHeight = contentHeight + bankTabNameLabel:GetStringHeight() + PADDING_Y

    local bankTabNameEditBox = CreateFrame("EditBox", "EUI_BankFrame_TabSettingsMenu_NameBox", bodyBTC)
    bankTabNameEditBox:SetSize(170, WIDGET_HEIGHT)
    bankTabNameEditBox:SetPoint("TOPLEFT", bankTabNameLabel, "BOTTOMLEFT", 0, -PADDING_Y / 2)
    SetBagFont(bankTabNameEditBox, 10)
    bankTabNameEditBox:SetAutoFocus(false)
    bankTabNameEditBox:SetTextInsets(5, 5, 0, 0)
    local bankTabNameBg = bankTabNameEditBox:CreateTexture(nil, "BACKGROUND")
    bankTabNameBg:SetAllPoints()
    bankTabNameBg:SetColorTexture(0.02, 0.02, 0.02, 1)
    if EUI and EUI.PanelPP then EUI.PanelPP.CreateBorder(bankTabNameEditBox, 0.25, 0.25, 0.25, 1, 1, "OVERLAY", 7) end
    contentHeight = contentHeight + bankTabNameEditBox:GetHeight() + (PADDING_Y / 2)

    local iconBTCTexture = bodyBTC:CreateTexture(nil, "ARTWORK")
    iconBTCTexture:SetSize(32, 32)
    iconBTCTexture:SetPoint("TOPRIGHT", bodyBTC, "TOPRIGHT", -PADDING_X, select(5, bankTabNameLabel:GetPoint(1)) + select(5, bankTabNameEditBox:GetPoint(1)))

    local assignToTabLabel = bodyBTC:CreateFontString(nil, "OVERLAY")
    SetBagFont(assignToTabLabel, 10)
    assignToTabLabel:SetPoint("TOPLEFT", bankTabNameEditBox, "BOTTOMLEFT", 0, -PADDING_Y / 2)
    assignToTabLabel:SetTextColor(1, 1, 1, 1)
    assignToTabLabel:SetText(BAG_FILTER_ASSIGN_TO)
    contentHeight = contentHeight + assignToTabLabel:GetStringHeight() + (PADDING_Y / 2)

    local ASSIGN_TO_TAB_COLUMNS = 2
    local ASSIGN_TO_TAB_ROWS = 3
    local assignToTabCheckboxesCfg = {
        { text = BAG_FILTER_EQUIPMENT, value = Enum.BagSlotFlags.ClassEquipment, row = 1, column = 1 },
        { text = BAG_FILTER_CONSUMABLES, value = Enum.BagSlotFlags.ClassConsumables, row = 2, column = 1 },
        { text = BAG_FILTER_PROFESSION_GOODS, value = Enum.BagSlotFlags.ClassProfessionGoods, row = 3, column = 1 },
        { text = BAG_FILTER_REAGENTS, value = Enum.BagSlotFlags.ClassReagents, row = 1, column = 2 },
        { text = BAG_FILTER_JUNK, value = Enum.BagSlotFlags.ClassJunk, row = 2, column = 2 },
    }

    local assignToTabFrame = CreateFrame("Frame", nil, bodyBTC)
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
        SetBagFont(label, 10)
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

    bodyBTC:SetHeight(contentHeight + (PADDING_Y / 2))

    local saveBTCBtn = CreateFrame("Button", nil, footerBTC)
    saveBTCBtn:SetSize(100, WIDGET_HEIGHT)
    saveBTCBtn:SetPoint("RIGHT", footerBTC, "RIGHT", -10, 0)
    saveBTCBtn:EnableMouse(true)

    local saveBtnLabel = saveBTCBtn:CreateFontString(nil, "OVERLAY")
    SetBagFont(saveBtnLabel, 10)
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

    local cancelBTCBtn = CreateFrame("Button", nil, footerBTC)
    cancelBTCBtn:SetSize(100, WIDGET_HEIGHT)
    cancelBTCBtn:SetPoint("LEFT", footerBTC, "LEFT", 10, 0)
    cancelBTCBtn:EnableMouse(true)

    local cancelBtnLabel = cancelBTCBtn:CreateFontString(nil, "OVERLAY")
    SetBagFont(cancelBtnLabel, 10)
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
    if EUI.PadCP() then EUI_BankTabConfigFrame.CloseButton = cancelBTCBtn end

    function EUI_BankTabConfigFrame:OpenBankTabSettings(tabData, tabId)
        self:Hide()
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", EUI_BankFrame, "TOPRIGHT", PADDING_X, 0)

        self.bankType = tabData.isWarband and Enum.BankType.Account or Enum.BankType.Character
        self.tabId = tabId
        self.icon = tabData.icon
        self.depositFlags = tabData.depositFlags or 0

        local displayName = tabData.name
        if self.bankType == Enum.BankType.Account then
            local prefix = EllesmereUI.L("Warband Bank") .. " "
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

function ns.BankTabs.OpenSettings(win, bagID)
    local tab = win.sources.char:Tab(bagID) or win.sources.warband:Tab(bagID)
    if not tab or InCombatLockdown() then return end
    EnsureBankTabConfigFrame()
    if EUI_BankTabConfigFrame.OpenBankTabSettings then
        EUI_BankTabConfigFrame:OpenBankTabSettings(tab, bagID)
    end
end

I.broken = false
