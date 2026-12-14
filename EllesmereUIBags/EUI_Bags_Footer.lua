if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Footer.lua
--
--  Gold tracking and its tooltip, the footer with the tracked currencies
--  and the reagent bag window.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true
local W, EUI_Bags
ns._bagsInternals.windowSetters[#ns._bagsInternals.windowSetters + 1] = function(v) W = v; EUI_Bags = v.frame end

local EUI = EllesmereUI

local BP, CurrencyOrder, SetBagFont, FOOTER_H = I.BP, I.CurrencyOrder, I.SetBagFont, I.FOOTER_H

-------------------------------------------------------------------------------
--  Gold tracking + Footer
-------------------------------------------------------------------------------
local GoldLedger = EllesmereUI.GetGoldLedger()

local function FormatNumberWithCommas(num)
    local str = tostring(math.floor(num))
    local result = ""
    local count = 0
    for i = #str, 1, -1 do
        if count > 0 and count % 3 == 0 then result = "," .. result end
        result = str:sub(i, i) .. result
        count = count + 1
    end
    return result
end

local WARBANK_GOLD_R, WARBANK_GOLD_G, WARBANK_GOLD_B = 1, 0.8, 0.5

-- Relaxed Animations: the footer's gold counts up or down to a change heard
-- as PLAYER_MONEY (a sale or a purchase), from the gold on the text, and lands
-- at once on anything else (a first paint, the bags hidden, another
-- on-period, Counting Numbers off). A repaint while a count heads for the
-- gold shown lets it go on (the bag refresh after a vendor sale), writing the
-- count's own value back over the money frame's.
-- goldShown: the value on the text; goldTo: the gold it shows or heads for.
-- While it counts the text is held (EllesmereUI.HoldCountText: the box of the
-- widest text the count shows, its leading digits still), and the write of
-- goldTo ends the hold: the count's last write and every plain paint.
local goldShown, goldTo, goldEra
local function WriteGold(txt, v)
    goldShown = v
    EUI.WriteCountText(txt, FormatNumberWithCommas(v))
    if v == goldTo then EUI.ReleaseCountText(txt) end
end
local function PaintGold(M, txt, gold, live)
    local era = ns._motionEra
    local counting = M.Counting(txt)
    if counting and gold == goldTo then
        WriteGold(txt, goldShown)
        return
    end
    if live and goldEra == era and goldShown ~= nil then
        local start = goldShown
        if M.Count(txt, goldShown, gold, WriteGold) then
            EUI.HoldCountText(txt, FormatNumberWithCommas(gold), FormatNumberWithCommas(start))
            goldTo = gold
            WriteGold(txt, start)
            return
        end
    elseif counting then
        -- Not a live change: the count ends on its own value before the new one lands
        M.Settle(txt)
    end
    goldEra, goldTo = era, gold
    WriteGold(txt, gold)
end

-- event: the ledger's event when a money change repaints (nil for a refresh)
local function UpdateBagMoneyDisplay(event)
    local money = EUI_Bags.Money
    if not money then return end
    local offline = not W.source:Live()
    if offline ~= (money._offline or false) then
        money._offline = offline
        MoneyFrame_SetType(money, offline and "STATIC" or "PLAYER")
    end
    local copper
    if offline then
        copper = W.source:Money() or 0
        MoneyFrame_Update(money, copper)
    else
        copper = GoldLedger.Money() or 0
        MoneyFrame_UpdateMoney(money)
    end
    local goldBtn = _G["EUI_BagMoneyFrameGoldButton"]
    if goldBtn then
        local txt = goldBtn:GetFontString()
        if txt then
            local M = ns._motion
            if M then
                PaintGold(M, txt, math.floor(copper / 10000), not offline and event == "PLAYER_MONEY")
            else
                txt:SetText(FormatNumberWithCommas(math.floor(copper / 10000)))
            end
        end
    end
end

local function ResetAllGoldData()
    GoldLedger.Reset()
    GoldLedger.RecordCharacter()
    GoldLedger.RecordWarband()
end

-- Ledger callback: repaint the money readouts after every recorded change.
local function OnGoldChanged(event)
    UpdateBagMoneyDisplay(event)
    local bank = _G.EUI_BankFrame
    if bank and bank.UpdateFooterGold and bank:IsVisible() then bank:UpdateFooterGold() end
end

-------------------------------------------------------------------------------
--  Gold tooltip (custom multi-column, matches vault tooltip pattern)
-------------------------------------------------------------------------------
local _goldTT
local _goldTTRows = {}
local GOLD_COL_GAP = 20
local GOLD_ROW_H = 14
local GOLD_PAD = 8
-- Show Coins (the profile's bagGoldCoins): the summary's coin columns, gold alone, gold and
-- silver, or gold, silver and copper. A row's texts are [0] its name and [1..3] its coins;
-- the silver and copper texts are made the first time their column shows.
local COIN_COLS = { gold = 1, silver = 2, copper = 3 }
local COIN_GAP = 6
local COIN_ICON = {
    "|TInterface\\MoneyFrame\\UI-GoldIcon:14|t",
    "|TInterface\\MoneyFrame\\UI-SilverIcon:14|t",
    "|TInterface\\MoneyFrame\\UI-CopperIcon:14|t",
}
-- The widest text of each coin column of the summary being laid out
local _coinW = { 0, 0, 0 }

local function GetGoldTooltip()
    if _goldTT then return _goldTT end
    local f = ns.CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("TOOLTIP")
    f:Hide()
    -- The tooltip look (the game tooltip's while Blizzard Skins+ reskins it);
    -- shown and hidden through the parent's tooltip helpers, which fade it
    -- with Relaxed Animations on and otherwise show and hide it at once.
    EllesmereUI.MakeTooltipLook(f)

    local title = f:CreateFontString(nil, "OVERLAY")
    title:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
    title:SetTextColor(0.80, 0.80, 0.80, 1)
    title:SetPoint("TOP", f, "TOP", 0, -GOLD_PAD)
    title:SetText(EllesmereUI.L("Gold Summary"))
    f._title = title

    local hint = f:CreateFontString(nil, "OVERLAY")
    hint:SetFont("Fonts\\FRIZQT__.TTF", 10, "")
    hint:SetTextColor(1, 0.4, 0.4, 1)
    hint:SetText(EllesmereUI.L("Ctrl + Right-Click: Reset all data"))
    f._hint = hint

    _goldTT = f
    return f
end

-- Rows 1..count with their name text and their first `cols` coin texts, in the Bags font.
local function EnsureGoldRows(count, cols)
    local fontPath = (EllesmereUI.GetFontPath("bags")) or "Fonts\\FRIZQT__.TTF"
    local fontFlags = (EllesmereUI.GetFontOutlineFlag("bags")) or ""
    local tt = GetGoldTooltip()
    tt._title:SetFont(fontPath, 11, fontFlags)
    tt._hint:SetFont(fontPath, 10, fontFlags)
    for i = 1, count do
        local row = _goldTTRows[i]
        if not row then
            row = {}
            _goldTTRows[i] = row
        end
        for col = 0, cols do
            local fs = row[col]
            if fs then
                fs:SetFont(fontPath, 11, fontFlags)
            else
                fs = tt:CreateFontString(nil, "OVERLAY")
                fs:SetFont(fontPath, 11, fontFlags)
                fs:SetJustifyH(col == 0 and "LEFT" or "RIGHT")
                row[col] = fs
            end
        end
    end
end

local function StripRealm(name)
    if not name then return "Unknown" end
    if Ambiguate then return Ambiguate(name, "short") or name end
    return name
end

-- One row of the summary: its name, and its money in the shown coin columns in one color.
-- Returns the name's width; each coin column's widest text collects in _coinW.
local function FillGoldRow(row, name, money, cols, r, g, b)
    local nameFS = row[0]
    nameFS:SetText(name)
    nameFS:Show()
    for col = 1, cols do
        local fs = row[col]
        local amount
        if col == 1 then
            amount = FormatNumberWithCommas(money / 10000)
        elseif col == 2 then
            amount = math.floor(money % 10000 / 100)
        else
            amount = math.floor(money % 100)
        end
        fs:SetText(amount .. COIN_ICON[col])
        fs:SetTextColor(r, g, b, 1)
        fs:Show()
        local w = fs:GetStringWidth() or 0
        if w > _coinW[col] then _coinW[col] = w end
    end
    for col = cols + 1, 3 do
        if row[col] then row[col]:Hide() end
    end
    return nameFS:GetStringWidth() or 0
end

local function ShowGoldTooltip(anchor)
    if not GoldLedger.IsTracking() then return end

    local totalGold = 0
    local charList = {}
    for charID, data in pairs(GoldLedger.FactionChars(GoldLedger.Chars())) do
        charList[#charList + 1] = { id = charID, data = data }
        totalGold = totalGold + data.money
    end
    table.sort(charList, function(a, b) return (a.data.name or a.id) < (b.data.name or b.id) end)

    local warbandGold = GoldLedger.WarbandMoney()
    -- An empty warband bank gets no row, as on the Data Bars Gold block.
    if warbandGold and warbandGold <= 0 then warbandGold = nil end
    if warbandGold then
        totalGold = totalGold + warbandGold
    end
    if #charList == 0 and not warbandGold then return end

    local rowCount = #charList + 1
    if warbandGold then rowCount = rowCount + 1 end
    local cols = COIN_COLS[BP().bagGoldCoins] or 1
    EnsureGoldRows(rowCount, cols)
    local tt = GetGoldTooltip()

    local nameW = 0
    _coinW[1], _coinW[2], _coinW[3] = 0, 0, 0
    for r, entry in ipairs(charList) do
        local cc = RAID_CLASS_COLORS[entry.data.class] or { r = 1, g = 1, b = 1 }
        local hex = string.format("%02x%02x%02x", cc.r * 255, cc.g * 255, cc.b * 255)
        local w = FillGoldRow(_goldTTRows[r], "|cff" .. hex .. StripRealm(entry.data.name or entry.id) .. "|r",
            entry.data.money, cols, 1, 1, 1)
        if w > nameW then nameW = w end
    end

    local totalRow = #charList + 1
    if warbandGold then
        local w = FillGoldRow(_goldTTRows[totalRow], "|cffffcc80" .. EllesmereUI.L("Warbank") .. "|r",
            warbandGold, cols, WARBANK_GOLD_R, WARBANK_GOLD_G, WARBANK_GOLD_B)
        if w > nameW then nameW = w end
        totalRow = totalRow + 1
    end

    local totalNameW = FillGoldRow(_goldTTRows[totalRow], "|cffffcc80" .. EllesmereUI.L("Total") .. "|r",
        totalGold, cols, 1, 1, 0.5)
    if totalNameW > nameW then nameW = totalNameW end

    for i = totalRow + 1, #_goldTTRows do
        local row = _goldTTRows[i]
        for col = 0, 3 do
            if row[col] then row[col]:Hide() end
        end
    end

    -- The coin columns end at the summary's right edge, each as wide as its widest text.
    local moneyW = (cols - 1) * COIN_GAP
    for col = 1, cols do moneyW = moneyW + _coinW[col] end

    local titleTop = GOLD_PAD + (tt._title:GetStringHeight() or 14) + 6
    local totalW = GOLD_PAD + nameW + GOLD_COL_GAP + moneyW + GOLD_PAD

    for r = 1, rowCount do
        local y = -(titleTop + (r - 1) * GOLD_ROW_H)
        -- Add gap before total row
        if r == totalRow then y = y - 4 end
        local row = _goldTTRows[r]
        row[0]:ClearAllPoints()
        row[0]:SetPoint("TOPLEFT", tt, "TOPLEFT", GOLD_PAD, y)
        local right = -GOLD_PAD
        for col = cols, 1, -1 do
            row[col]:ClearAllPoints()
            row[col]:SetPoint("TOPRIGHT", tt, "TOPRIGHT", right, y)
            right = right - _coinW[col] - COIN_GAP
        end
    end

    local lastRowY = titleTop + (rowCount - 1) * GOLD_ROW_H + 4 + GOLD_ROW_H + 6
    tt._hint:ClearAllPoints()
    tt._hint:SetPoint("TOPLEFT", tt, "TOPLEFT", GOLD_PAD, -lastRowY)
    local hintW = (tt._hint:GetStringWidth() or 0) + GOLD_PAD * 2
    if hintW > totalW then totalW = hintW end
    local totalH = lastRowY + (tt._hint:GetStringHeight() or 10) + GOLD_PAD

    tt:SetSize(totalW, totalH)
    -- The game tooltip's Font Size Scale, as the whole summary's scale.
    tt:SetScale(EllesmereUI.TooltipFontScale())
    tt:ClearAllPoints()
    tt:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 4)
    EllesmereUI.ShowTooltipFrame(tt)
end

local function HideGoldTooltip()
    EllesmereUI.HideTooltipFrame(_goldTT)
end

local function PositionBagMoney(inset)
    local footer, money = EUI_Bags.Footer, EUI_Bags.Money
    if not money then return end
    money:ClearAllPoints()
    if footer._coinBox then
        money:SetPoint("RIGHT", footer._coinBox, "RIGHT", -inset, 0)
    else
        money:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -inset, 7)
    end
end

local CAP_ENTRY, CAP_GAP = "|T%s:14:14:0:0:64:64:5:59:5:59|t %s", "   "
function ns.CapacityCount(used, total, format)
    if format == "free" then return tostring(total - used) end
    if format == "free_total" then return (total - used) .. " / " .. total end
    return used .. " / " .. total
end

local function CapOnEnter(hb)
    local e = hb._entry
    if not e or hb._fs:GetAlpha() == 0 then return end
    EllesmereUI.ShowWidgetTooltip(hb, e.name .. "\n" .. EllesmereUI.Lf("%d / %d Slots", e.used, e.total)
        .. "\n" .. EllesmereUI.Lf("%d Slots free", e.total - e.used))
end
local function CapOnLeave() EllesmereUI.HideWidgetTooltip() end

-- one hover box over each entry's icon and count in fs
local function SyncCapacityHits(self, fs, entries)
    local hits = self._capHits
    if not hits then hits = {}; self._capHits = hits end
    local n = entries and #entries or 0
    if n > 0 then
        local m = self._capMeasure
        if not m then m = self.Header:CreateFontString(nil, "OVERLAY"); m:Hide(); self._capMeasure = m end
        local font, size, flags = fs:GetFont()
        if font then m:SetFont(font, size, flags) end
        local prefix = ""
        for i = 1, n do
            local e = entries[i]
            local hb = hits[i]
            if not hb then
                hb = ns.CreateFrame("Frame", nil, fs:GetParent())
                hb:EnableMouse(true)
                hb:SetMouseClickEnabled(false)
                hb:SetScript("OnEnter", CapOnEnter)
                hb:SetScript("OnLeave", CapOnLeave)
                hits[i] = hb
            end
            local lead = i > 1 and prefix .. CAP_GAP or ""
            m:SetText(lead)
            local x = i > 1 and m:GetUnboundedStringWidth() or 0
            prefix = lead .. e.label
            m:SetText(prefix)
            hb._entry, hb._fs = e, fs
            hb:SetParent(fs:GetParent())
            hb:ClearAllPoints()
            hb:SetPoint("LEFT", fs, "LEFT", x, 0)
            hb:SetSize(math.max(1, m:GetUnboundedStringWidth() - x), 16)
            hb:Show()
        end
    end
    for i = n + 1, #hits do hits[i]:Hide(); hits[i]._entry = nil end
end

-- content: a text, or the capacity entries { icon, name, used, total }, one per kind of slot
function EUI_Bags:SetItemCount(content)
    local header, footer = self.Header, self.Footer
    local text, entries = content, nil
    if type(content) == "table" then
        entries = content
        local format, parts = self._win:Cfg("bagSlotCountFormat"), {}
        for i, e in ipairs(entries) do
            e.label = CAP_ENTRY:format(tostring(e.icon), ns.CapacityCount(e.used, e.total, format))
            parts[i] = e.label
        end
        text = table.concat(parts, CAP_GAP)
    end
    local fs
    if self._win:Cfg("bagSlotCountInFooter") == true then
        if not footer.itemCount then
            local count = footer:CreateFontString(nil, "OVERLAY")
            SetBagFont(count, 11)
            count:SetTextColor(header.itemCount:GetTextColor())
            count:SetJustifyH("LEFT")
            count:SetWordWrap(false)
            footer.itemCount = count
        end
        footer.itemCount:SetText(text)
        footer.itemCount:Show()
        header.itemCount:SetText("")
        fs = footer.itemCount
    else
        if footer.itemCount then footer.itemCount:Hide() end
        header.itemCount:SetText(text)
        fs = header.itemCount
    end
    SyncCapacityHits(self, fs, entries)
end

local function CreateFooter()
    if EUI_Bags.Footer then return end
    local footer = ns.CreateFrame("Frame", nil, EUI_Bags)
    footer:SetPoint("BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", 0, 0)
    footer:SetHeight(FOOTER_H)
    footer.bg = footer:CreateTexture(nil, "BACKGROUND", nil, 1)
    footer.bg:SetAllPoints()
    footer.bg:SetColorTexture(0, 0, 0, 0.35)

    -- Currency displays are created dynamically from Blizzard's tracked currencies
    local money
    if not W.spec.buildFooter then
    if not EUI_Bags._currencyPool then
        EUI_Bags._currencyPool = { displays = {}, hitboxes = {} }
    end

    money = ns.CreateFrame("Frame", "EUI_BagMoneyFrame", footer, "SmallMoneyFrameTemplate")
    MoneyFrame_SetType(money, "PLAYER")

    for _, suffix in ipairs({"GoldButton", "SilverButton", "CopperButton"}) do
        local btn = _G["EUI_BagMoneyFrame" .. suffix]
        if btn then
            local txt = btn:GetFontString()
            if txt then SetBagFont(txt, 11) end
        end
    end

    -- Disable mouse on all SmallMoneyFrameTemplate children so our hitbox catches events
    for _, child in pairs({ money:GetChildren() }) do
        child:EnableMouse(false)
    end
    local moneyHitbox = ns.CreateFrame("Frame", nil, footer)
    moneyHitbox:SetPoint("BOTTOMRIGHT", money, "BOTTOMRIGHT", 5, -5)
    moneyHitbox:SetPoint("TOPLEFT", money, "TOPLEFT", -5, 5)
    moneyHitbox:SetFrameLevel(money:GetFrameLevel() + 10)
    moneyHitbox:EnableMouse(true)

    moneyHitbox:SetScript("OnEnter", ns.WinScript(function(self) ShowGoldTooltip(self) end))
    moneyHitbox:SetScript("OnLeave", ns.WinScript(function() HideGoldTooltip() end))
    moneyHitbox:SetScript("OnMouseDown", ns.WinScript(function(self, button)
        if not GoldLedger.IsTracking() then return end
        if button == "RightButton" and IsControlKeyDown() then
            ResetAllGoldData(); HideGoldTooltip(); return
        end
    end))
    end

    -- Top-edge separator (1px physical pixel)
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local ftrSep = footer:CreateTexture(nil, "ARTWORK")
    ftrSep:SetHeight(px)
    ftrSep:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    ftrSep:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    ftrSep:SetColorTexture(0.15, 0.15, 0.15, 1)
    footer.separator = ftrSep
    if ns.BagsForever() then
        ns.SkinForeverBagFooter(footer, footer.bg, ftrSep)
        if money then money:SetHeight(16) end
    end

    EUI_Bags.Footer, EUI_Bags.Money = footer, money
    if W.spec.buildFooter then W.spec.buildFooter(EUI_Bags, footer) else PositionBagMoney(0) end
end

-- Relaxed Animations: a tracked currency's amount counts up or down when it
-- changes (CURRENCY_DISPLAY_UPDATE, the same currency on the same text in the
-- same on-period) and lands at once on anything else. A repaint while a count
-- heads for the amount shown lets it go on. The final text is set first, so
-- the layout measures the width the count ends on; the count then writes its
-- own value back. Fields on our own font strings: _mC the currency, _mQ the
-- amount shown or headed for, _mV the count's value, _mPre the icon text,
-- _mE the on-period. Returns the final text's width.
local function WriteCurrency(fs, v)
    fs._mV = v
    local to = fs._mQ
    fs:SetText(fs._mPre .. ((to and v == to) and to or math.floor(v)))
end
local function PaintCurrency(M, fs, icon, quantity, cID, live)
    local era = ns._motionEra
    local plain = type(quantity) == "number" and not EllesmereUI.IsSecret(quantity)
    local same = plain and fs._mC == cID and fs._mE == era and fs._mQ ~= nil
    local counting = M.Counting(fs)
    local keep = counting and same and fs._mQ == quantity
    -- Another currency, a rebuild or a secret amount ends a count on its own value
    if counting and not keep and not (same and live) then M.Settle(fs) end
    local pre = "|T" .. tostring(icon) .. ":17:17:0:0:64:64:5:59:5:59|t "
    fs:SetText(pre .. quantity)
    local w = fs:GetStringWidth()
    fs._mPre = pre
    if keep then
        WriteCurrency(fs, fs._mV)
        return w
    end
    if same and live then
        local start = counting and fs._mV or fs._mQ
        -- A count needs a shown text: the layout hides every text first and
        -- shows this one below, in this same call
        fs:Show()
        if M.Count(fs, fs._mQ, quantity, WriteCurrency) then
            fs._mQ = quantity
            WriteCurrency(fs, start)
            return w
        end
    end
    fs._mC, fs._mE, fs._mQ = cID, era, plain and quantity or nil
    return w
end

-- live: a currency update (CURRENCY_DISPLAY_UPDATE), where a gain may count up
local function UpdateCurrencyDisplays(footerWidth, live)
    local pool = EUI_Bags._currencyPool
    if not pool or not EUI_Bags.Footer then return FOOTER_H end
    local footer = EUI_Bags.Footer
    local M = ns._motion

    for _, d in ipairs(pool.displays) do d:Hide() end
    for _, h in ipairs(pool.hitboxes) do h:Hide() end

    -- Build tracked list from internal order table (decoupled from Blizzard)
    local tracked = {}
    local orderDB = CurrencyOrder()
    if orderDB and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and W.source:Live() then
        for cID, order in pairs(orderDB) do
            if type(order) == "number" then
                tracked[#tracked + 1] = { currencyTypesID = cID, order = order }
            end
        end
        table.sort(tracked, function(a, b) return a.order < b.order end)
    end

    for i = #pool.displays + 1, #tracked do
        local display = footer:CreateFontString(nil, "OVERLAY")
        SetBagFont(display, 11)
        display:SetTextColor(1, 1, 1)
        pool.displays[i] = display

        local hb = ns.CreateFrame("Frame", nil, footer)
        hb:SetFrameLevel(footer:GetFrameLevel() + 5)
        hb:EnableMouse(true)
        hb:SetScript("OnEnter", ns.WinScript(function(self)
            if self._currencyID and GameTooltip.SetCurrencyByID then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetCurrencyByID(self._currencyID)
            end
        end))
        hb:SetScript("OnLeave", ns.WinScript(function()
            GameTooltip:Hide()
        end))
        pool.hitboxes[i] = hb
    end

    local padding = 5
    local rowHeight = 14
    local rowGap = 8
    local bottomPad = 7
    local topPad = 7
    local coinBox = footer._coinBox
    local leftOffset = coinBox and 5 or 10
    local rightMargin = 180
    footerWidth = footerWidth or footer:GetWidth() or EUI_Bags:GetWidth() or 0
    if footerWidth <= 0 then footerWidth = EUI_Bags:GetWidth() or 400 end
    local availableWidth = math.max(40, footerWidth - leftOffset - rightMargin)
    local count = footer.itemCount
    local countHeight, currencyOffset = 0, 0
    if count and count:IsShown() then
        local countX = leftOffset
        local place = EUI_Bags._padPlaceBtn
        if place and place:IsShown() then countX = math.max(countX, place:GetWidth() + 16) end
        count:SetWidth(math.max(1, footerWidth - countX - rightMargin))
        count:ClearAllPoints()
        if coinBox then
            count:SetPoint("BOTTOMLEFT", coinBox, "LEFT", countX, -rowHeight / 2)
        else
            count:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", countX, bottomPad)
        end
        countHeight = math.max(rowHeight, count:GetStringHeight())
        currencyOffset = countHeight + rowGap
    end
    local currentRow = 0
    local currentX = leftOffset
    local currencyLayout = {}

    for i, info in ipairs(tracked) do
        local display = pool.displays[i]
        local fullInfo = C_CurrencyInfo.GetCurrencyInfo(info.currencyTypesID)
        local icon = fullInfo and fullInfo.iconFileID or info.iconFileID
        local quantity = fullInfo and fullInfo.quantity or 0
        local discovered = fullInfo and fullInfo.discovered
        local name = fullInfo and fullInfo.name or ""
        if icon and (discovered ~= false) then
            local itemWidth
            if M then
                itemWidth = PaintCurrency(M, display, icon, quantity, info.currencyTypesID, live) + padding
            else
                display:SetText("|T" .. tostring(icon) .. ":17:17:0:0:64:64:5:59:5:59|t " .. quantity)
                itemWidth = display:GetStringWidth() + padding
            end
            if currentX + itemWidth > leftOffset + availableWidth and currentX > leftOffset then
                currentRow = currentRow + 1
                currentX = leftOffset
            end
            currencyLayout[#currencyLayout + 1] = {
                idx = i, row = currentRow, x = currentX, currencyID = info.currencyTypesID,
            }
            currentX = currentX + itemWidth
        end
    end

    local numRows = math.max(1, currentRow + 1)
    if countHeight > 0 and #currencyLayout == 0 then numRows = 0 end
    local footerHeight = math.max(
        FOOTER_H,
        bottomPad + topPad + numRows * rowHeight + math.max(0, numRows - 1) * rowGap
            + countHeight + (countHeight > 0 and numRows > 0 and rowGap or 0)
    )

    for _, layout in ipairs(currencyLayout) do
        local display = pool.displays[layout.idx]
        display:ClearAllPoints()
        local rowFromBottom = numRows - 1 - layout.row
        local yPos = rowFromBottom * (rowHeight + rowGap) + currencyOffset
        if coinBox then
            display:SetPoint("LEFT", coinBox, "LEFT", layout.x, yPos)
        else
            display:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", layout.x, bottomPad + yPos)
        end
        display:Show()

        local hb = pool.hitboxes[layout.idx]
        hb:ClearAllPoints()
        hb:SetPoint("TOPLEFT", display, "TOPLEFT", 0, 2)
        hb:SetPoint("BOTTOMRIGHT", display, "BOTTOMRIGHT", 0, -2)
        hb._currencyID = layout.currencyID
        hb:Show()
    end

    footer:SetHeight(footerHeight)
    EUI_Bags._footerH = footerHeight
    return footerHeight
end

-- Re-lay-out the currency footer and grow/shrink the bag frame by the height delta (a running max under Auto-Size, unless its Shrink is on, and on WoW Forever); reads the previous height BEFORE UpdateCurrencyDisplays stamps the new one.
-- live: a currency update (UpdateCurrencyDisplays)
local function SyncBagFrameToFooter(live)
    local prev = EUI_Bags._footerH or FOOTER_H
    local footerH = UpdateCurrencyDisplays(nil, live) or FOOTER_H
    if footerH == prev then return end
    if not EUI_Bags:IsVisible() then return end
    local delta = footerH - prev
    local autoSize = EUI_Bags.AutoSizeOn()
    if autoSize or (EUI.IS_FOREVER and not W:State("height")) then
        local newH = EUI_Bags.AutoSizeNext(EUI_Bags:GetHeight() + delta, EUI_Bags._asMaxH or EUI_Bags:GetHeight())
        -- Auto-Size's Max Height holds here too (the content area absorbs the rest)
        local capH, userCap = EUI_Bags.AutoSizeMaxH(not autoSize)
        if userCap then newH = math.min(newH, capH) end
        EUI_Bags._asMaxH = newH
        EUI_Bags:SetHeight(newH)
    elseif W:State("height") then
        -- Grip-set height is the whole window; the content area absorbs it
        return
    else
        EUI_Bags:SetHeight(EUI_Bags:GetHeight() + delta)
    end
end

-------------------------------------------------------------------------------
--  Reagent Bag UI
-------------------------------------------------------------------------------
local function CreateReagentBagUI()
    if EUI_BagsReagent.Header then return end
    local header = ns.CreateFrame("Frame", nil, EUI_BagsReagent)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(35)
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints()
    header.bg:SetColorTexture(0, 0, 0, 0.5)
    header.title = header:CreateFontString(nil, "OVERLAY")
    SetBagFont(header.title, 13)
    header.title:SetPoint("LEFT", 15, 0)
    header.title:SetText(EllesmereUI.L("REAGENTS"))
    header.title:SetTextColor(1, 1, 1)
    local close = ns.CreateFrame("Button", nil, header)
    close:SetSize(20, 20)
    close:SetPoint("RIGHT", -5, 0)
    close.icon = close:CreateTexture(nil, "OVERLAY")
    close.icon:SetAllPoints()
    close.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
    close.icon:SetAlpha(0.7)
    close:SetScript("OnEnter", ns.WinScript(function() close.icon:SetAlpha(0.9) end))
    close:SetScript("OnLeave", ns.WinScript(function() close.icon:SetAlpha(0.7) end))
    close:SetScript("OnClick", ns.WinScript(function() EUI_BagsReagent:Hide() end))
    if ns.BagsForever() then
        ns.LayoutForeverBagHeader(header, 35)
        header.bg:Hide()
        ns.AddForeverBagPortrait(header, EUI.ClientIcon(3622222))
        ns.SkinForeverBagTitle(header.title)
        ns.PositionForeverBagClose(close)
    end
    -- Controller cursor: Cancel finds the close button.
    if EUI.PadCP() then EUI_BagsReagent.CloseButton = close end
    EUI_BagsReagent.Header = header
    local footer = ns.CreateFrame("Frame", nil, EUI_BagsReagent)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(FOOTER_H)
    EUI_BagsReagent.Footer = footer
end

I.CreateFooter, I.CreateReagentBagUI = CreateFooter, CreateReagentBagUI
I.GoldLedger, I.OnGoldChanged = GoldLedger, OnGoldChanged
I.SyncBagFrameToFooter, I.UpdateBagMoneyDisplay = SyncBagFrameToFooter, UpdateBagMoneyDisplay
I.UpdateCurrencyDisplays = UpdateCurrencyDisplays
I.PositionBagMoney = PositionBagMoney
I.broken = false
