if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Footer.lua
--
--  Gold tracking and its tooltip, and the footer with the tracked currencies.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true
local W, EUI_Bags
ns._bagsInternals.OnSetWindow(function(v) W = v; EUI_Bags = v.frame end)

local EUI = EllesmereUI
-- the free slots tooltip's soft grey, made once
local SOFT_GREY = EUI.HexColor(0.7, 0.7, 0.7)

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
-- the middle of the footer's bottom row: the money and the currencies are
-- centred on it
local ROW_MID = FOOTER_H / 2
I.FOOTER_MID = ROW_MID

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
-- Colorblind mode's money frame writes its coins as text (Blizzard's MoneyFrame_Update)
local function GoldText(v)
    local money = EUI_Bags.Money
    return FormatNumberWithCommas(v) .. (money and money.colorblind and (GOLD_AMOUNT_SYMBOL or "g") or "")
end
local function WriteGold(txt, v)
    goldShown = v
    EUI.WriteCountText(txt, GoldText(v))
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
            EUI.HoldCountText(txt, GoldText(gold), GoldText(start))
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

-- MoneyFrame_SetType turns the coin buttons' mouse on: the hitbox over them
-- takes it (CreateFooter), so each type change turns it off again
local function QuietCoins(money)
    for _, child in pairs({ money:GetChildren() }) do
        child:EnableMouse(false)
    end
end

-- event: the ledger's event when a money change repaints (nil for a refresh)
local function UpdateBagMoneyDisplay(event)
    local money = EUI_Bags.Money
    if not money then return end
    -- an alt's bags show their saved gold (static until this character's comes back)
    local altQty, altGold
    if ns.OfflineAltFooter then altQty, altGold = ns.OfflineAltFooter() end
    local alt = altQty ~= nil
    if alt then
        if not money._static then money._static = true; MoneyFrame_SetType(money, "STATIC"); QuietCoins(money) end
        MoneyFrame_Update(money, altGold or 0)
    else
        if money._static then money._static = nil; MoneyFrame_SetType(money, "PLAYER"); QuietCoins(money) end
        MoneyFrame_UpdateMoney(money)
    end
    local goldBtn = _G["EUI_BagMoneyFrameGoldButton"]
    if goldBtn then
        local txt = goldBtn:GetFontString()
        if txt then
            local amount = GoldLedger.Money() or 0
            if alt then amount = altGold end
            local M = ns._motion
            if M and not alt then
                PaintGold(M, txt, math.floor(amount / 10000), event == "PLAYER_MONEY")
            else
                -- an alt's gold: a count of this character's still running ends
                -- first, and its hold with it; the next paint of our own lands plain
                if M and M.Counting(txt) then M.Settle(txt) end
                EUI.ReleaseCountText(txt)
                goldShown = nil
                EUI.WriteCountText(txt, amount and GoldText(math.floor(amount / 10000)) or "?")
            end
        end
    end
    if ns.ApplyCoins then ns.ApplyCoins("EUI_BagMoneyFrame") end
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
-- Gold Summary Coins (the customization panel's Money section; the profile's bagGoldCoins): the summary's coin columns, gold alone, gold and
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
    hint:SetText(EllesmereUI.L("Ctrl + Right-Click: Reset gold history"))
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
        local w = FillGoldRow(_goldTTRows[totalRow], "|cffffcc80" .. EllesmereUI.L("Warband Bank") .. "|r",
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
        money:SetPoint("RIGHT", footer, "BOTTOMRIGHT", -inset, ROW_MID)
    end
end

function ns.FreeSlotsOn()
    return BP().bagFreeSlots ~= false
end

local function CapacityCount(used, total, format)
    if format == "free" then return tostring(total - used) end
    if format == "free_total" then return (total - used) .. " / " .. total end
    return used .. " / " .. total
end

local CAP_ENTRY, CAP_ENTRY_FOOTER, CAP_GAP = "|T%s:14:14:0:0:64:64:5:59:5:59|t %s", "|T%s:17:17:0:1:64:64:5:59:5:59|t %s", "   "
local CAP_GAP_FOOTER = "  "
local function CapOnEnter(hb)
    local e = hb._entry
    if not e or hb._fs:GetAlpha() == 0 then return end
    EUI.ShowWidgetTooltip(hb, e.name .. "\n" .. SOFT_GREY
        .. EllesmereUI.Lf("%1$d of %2$d slots free", e.total - e.used, e.total) .. "|r")
end
local function CapOnLeave() EUI.HideWidgetTooltip() end

-- One hover box over each entry's icon and count in fs
local function SyncCapacityHits(self, fs, entries, gap)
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
            local lead = i > 1 and prefix .. gap or ""
            m:SetText(lead)
            local x = i > 1 and m:GetUnboundedStringWidth() or 0
            prefix = lead .. e.label
            m:SetText(prefix)
            hb._entry, hb._fs, hb._x, hb._w = e, fs, x, math.max(1, m:GetUnboundedStringWidth() - x)
            hb:SetParent(fs:GetParent())
            hb:ClearAllPoints()
            hb:SetPoint("LEFT", fs, "LEFT", x, 0)
            hb:SetSize(hb._w, 16)
            hb:Show()
        end
    end
    for i = n + 1, #hits do hits[i]:Hide(); hits[i]._entry = nil end
end

-- The hover boxes stop where a width-capped fs cuts its text off
local function ClipCapacityHits(self, fs)
    local w = fs:GetWidth()
    for _, hb in ipairs(self._capHits or {}) do
        if hb._entry and hb._fs == fs then
            local room = w - hb._x
            hb:SetShown(room >= 8)
            hb:SetWidth(math.max(1, math.min(hb._w, room)))
        end
    end
end

-- content: a text, or the capacity entries { key, icon, name, used, total }, one per kind of slot
function EUI_Bags:SetItemCount(content)
    local header, footer = self.Header, self.Footer
    local text, entries = content, nil
    local inFooter = self._win:Cfg("bagSlotCountInFooter") == true
    local hideMain = self._win.key == "bags" and BP().bagHideSlotCount == true
    if type(content) == "table" and self._win.key == "bags" and not ns.FreeSlotsOn() then
        text = ""
    elseif type(content) == "table" then
        entries = content
        if hideMain then
            entries = {}
            for _, e in ipairs(content) do
                if e.key ~= "bags" then entries[#entries + 1] = e end
            end
        end
        local format, parts = self._win:Cfg("bagSlotCountFormat"), {}
        for i, e in ipairs(entries) do
            e.label = (inFooter and CAP_ENTRY_FOOTER or CAP_ENTRY):format(tostring(e.icon), CapacityCount(e.used, e.total, format))
            parts[i] = e.label
        end
        text = table.concat(parts, inFooter and CAP_GAP_FOOTER or CAP_GAP)
    elseif hideMain then
        text = ""
    end
    local fs
    if inFooter then
        if not footer.itemCount then
            local count = footer:CreateFontString(nil, "OVERLAY")
            SetBagFont(count, 11)
            count:SetTextColor(1, 1, 1)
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
    SyncCapacityHits(self, fs, entries, inFooter and CAP_GAP_FOOTER or CAP_GAP)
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
    QuietCoins(money)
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
    local pre = "|T" .. tostring(icon) .. ":17:17:0:1:64:64:5:59:5:59|t "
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
-- A window with its own footer (the bank) has no currency pool: only the slot count lays out
local NO_POOL = { displays = {}, hitboxes = {} }
local function UpdateCurrencyDisplays(footerWidth, live)
    if not EUI_Bags.Footer then return FOOTER_H end
    local pool = EUI_Bags._currencyPool or NO_POOL
    local footer = EUI_Bags.Footer
    local M = ns._motion

    for _, d in ipairs(pool.displays) do d:Hide() end
    for _, h in ipairs(pool.hitboxes) do h:Hide() end

    -- Build tracked list from internal order table (decoupled from Blizzard)
    local tracked = {}
    local orderDB = pool ~= NO_POOL and CurrencyOrder()
    -- an alt's bags: the same currencies, with that alt's saved amounts
    local altQty = ns.OfflineAltFooter and ns.OfflineAltFooter()
    if orderDB and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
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
            local id = self._currencyID
            if id and id < 0 then
                -- a custom currency: an item
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(-id)
            elseif id and GameTooltip.SetCurrencyByID then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetCurrencyByID(id)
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
    if ns.SyncVisibilityButton then ns.SyncVisibilityButton() end
    local rightMargin = W.spec.footerReserve and W.spec.footerReserve() or 180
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
        ClipCapacityHits(EUI_Bags, count)
        countHeight = math.max(rowHeight, count:GetStringHeight())
        currencyOffset = countHeight + rowGap
    end
    local currentRow = 0
    local currentX = leftOffset
    local currencyLayout = {}

    for i, info in ipairs(tracked) do
        local display = pool.displays[i]
        local cID = info.currencyTypesID
        -- a negative id is a custom currency: an item, counted in the bags and bank
        local fullInfo = cID < 0 and { iconFileID = C_Item.GetItemIconByID(-cID),
            quantity = C_Item.GetItemCount(-cID, true), discovered = true }
            or C_CurrencyInfo.GetCurrencyInfo(cID)
        local icon = fullInfo and fullInfo.iconFileID or info.iconFileID
        local quantity = fullInfo and fullInfo.quantity or 0
        local discovered = fullInfo and fullInfo.discovered
        if altQty then
            -- an amount the alt never saved shows as "?"
            quantity = altQty[info.currencyTypesID] or "?"
            discovered = nil
        end
        local name = fullInfo and fullInfo.name or ""
        if icon and (discovered ~= false) then
            local itemWidth
            if M then
                itemWidth = PaintCurrency(M, display, icon, quantity, info.currencyTypesID, live) + padding
            else
                -- the icon up a pixel, level with the numbers
                display:SetText("|T" .. tostring(icon) .. ":17:17:0:1:64:64:5:59:5:59|t " .. quantity)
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
            -- a pixel down: the font's line box sits its glyphs above its middle
            display:SetPoint("LEFT", footer, "BOTTOMLEFT", layout.x, ROW_MID - 1 + yPos)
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

-- Re-lay-out the currency footer and grow/shrink the bag frame by the height delta (a running max under Auto-Size and on WoW Forever); reads the previous height BEFORE UpdateCurrencyDisplays stamps the new one.
-- live: a currency update (UpdateCurrencyDisplays)
local function SyncBagFrameToFooter(live)
    local prev = EUI_Bags._footerH or FOOTER_H
    local footerH = UpdateCurrencyDisplays(nil, live) or FOOTER_H
    if footerH == prev then return end
    if not EUI_Bags:IsVisible() then return end
    local delta = footerH - prev
    local autoSize = EUI_Bags.AutoSizeOn()
    if autoSize or (EUI.IS_FOREVER and not W:Height()) then
        local newH = EUI_Bags.AutoSizeNext(EUI_Bags:GetHeight() + delta, EUI_Bags._asMaxH or EUI_Bags:GetHeight())
        EUI_Bags._asMaxH = newH
        EUI_Bags:SetHeight(newH)
    elseif W:Height() then
        -- Grip-set height is the whole window; the content area absorbs it
        return
    else
        EUI_Bags:SetHeight(EUI_Bags:GetHeight() + delta)
    end
end

I.CreateFooter = CreateFooter
I.GoldLedger, I.OnGoldChanged = GoldLedger, OnGoldChanged
I.SyncBagFrameToFooter, I.UpdateBagMoneyDisplay = SyncBagFrameToFooter, UpdateBagMoneyDisplay
I.UpdateCurrencyDisplays = UpdateCurrencyDisplays
I.PositionBagMoney = PositionBagMoney
I.broken = false
