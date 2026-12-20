if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EllesmereUIBags_OfflineView.lua: the alt picker in the bag and bank window headers, and the switch between live and saved items.
local EUI = EllesmereUI
local ns = select(2, ...)
local Offline = ns.Offline
local Windows = ns.Windows
if not (Offline and Windows and Windows.bags and ns.OfflineSource) then return end

local Hex = Offline.ClassHex
local ALT_GREY = EUI.HexColor(0.6, 0.6, 0.6)
local I = ns._bagsInternals
local W
I.OnSetWindow(function(v) W = v end)

local TITLES = {
    bags = {
        plain = function() return EllesmereUI.L("Inventory") end,
        word = function(name) return EllesmereUI.Lf("%1$s's Inventory", name) end,
    },
    bank = {
        plain = function() return EllesmereUI.L("Bank") end,
        word = function(name) return EllesmereUI.Lf("%1$s's Bank", name) end,
    },
}

local function ShownKey(win)
    local src = win.source
    if not src:Live() and src.charKey then return src.charKey end
    return Offline.CurrentKey()
end

local function AltKey(win)
    local key = not win.source:Live() and win.source.charKey
    if key and key ~= Offline.CurrentKey() then return key end
end

local NO_CURRENCY = {}
-- the footer of the window being painted while it shows an alt: their saved currencies and gold
function ns.OfflineAltFooter()
    local key = W and AltKey(W)
    if not key then return nil end
    local c = Offline.Char(key)
    if not c then return nil end
    return type(c.currency) == "table" and c.currency or NO_CURRENCY, c.money
end

-- key nil: this character (live bags; the live bank at a banker, else its saved bank)
local function Show(win, key)
    local me = Offline.CurrentKey()
    local current = not key or key == me
    if win.key == "bags" then
        if current and win.source:Live() then return end
        win:SetSource(current and ns.BagsSource() or ns.OfflineSource(key, "bags"))
    elseif current and win.atBanker then
        if not win.source:Live() then ns.ShowLiveBank() end
    else
        win:SetSource(ns.OfflineSource(key or me, "bank"))
    end
end

local function AskForget(c)
    EUI:ShowConfirmPopup({
        title       = "Delete Saved Data",
        message     = EllesmereUI.Lf("Delete %1$s's saved data from Syndicator? It is saved again the next time you log in on that character.", c.name),
        confirmText = "Delete",
        cancelText  = "Cancel",
        onConfirm   = function()
            Offline.Forget(c.key)
            for _, win in pairs(Windows) do
                if not win.source:Live() and win.source.charKey == c.key then Show(win, nil) end
            end
        end,
    })
end

-- realm headers (only with more than one realm), each alt with an x to delete it
local function OpenPicker(win, owner)
    local items, realm = {}, nil
    local chars, realms = Offline.Characters(), {}
    for _, c in ipairs(chars) do realms[c.realm] = true end
    local manyRealms = next(realms) ~= nil and next(realms, next(realms)) ~= nil
    local function Off() return true end
    local shown = ShownKey(win)
    for _, c in ipairs(chars) do
        if manyRealms and c.realm ~= realm then
            realm = c.realm
            items[#items + 1] = { text = realm, noLoc = true, isDisabled = Off }
        end
        items[#items + 1] = { text = Hex(c.class) .. c.name .. "|r", noLoc = true, isActive = shown == c.key,
            onClick = function() Show(win, not c.current and c.key or nil) end,
            onRemove = not c.current and function() AskForget(c) end or nil,
            removeTip = EllesmereUI.L("Delete saved data") }
    end
    if #chars < 2 then
        items[#items + 1] = { text = EllesmereUI.L("No other characters saved yet."), noLoc = true, isDisabled = Off }
    end
    EUI.ShowContextMenu(owner, items, { below = true, fontKey = "bags" })
end

-- a small square icon button in the alt button's look (the customization button uses it too)
function ns.SmallIconButton(parent, icon, atlas, tip, onClick)
    local forever = ns.BagsForever()
    local scale = parent:GetParent()._foreverBagFrameScale or 1
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(20 * scale, 20 * scale)

    local bg
    if forever and C_Texture.GetAtlasInfo("common-button-tertiary-square-normal") then
        button:SetNormalAtlas("common-button-tertiary-square-normal")
        if C_Texture.GetAtlasInfo("common-button-tertiary-square-pressed") then
            button:SetPushedAtlas("common-button-tertiary-square-pressed")
        end
        if C_Texture.GetAtlasInfo("common-button-tertiary-square-hover") then
            button:SetHighlightAtlas("common-button-tertiary-square-hover")
        end
    else
        bg = button:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.06)
        EUI.MakeBorder(button, 1, 1, 1, 0.15, EUI.PP)
    end

    local tex = button:CreateTexture(nil, "OVERLAY")
    if forever and atlas and C_Texture.GetAtlasInfo(atlas) then
        tex:SetAtlas(atlas)
        tex:SetDesaturated(true)
        tex:SetSize(15 * scale, 13 * scale)
    else
        tex:SetTexture(icon)
        tex:SetSize(14 * scale, 14 * scale)
    end
    if forever then tex:SetVertexColor(1, 0.86, 0.63) end
    tex:SetPoint("CENTER")
    tex:SetAlpha(0.8)
    button.icon = tex

    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        tex:SetAlpha(1)
        if bg then bg:SetColorTexture(1, 1, 1, 0.14) end
        EUI.ShowWidgetTooltip(self, tip())
    end)
    button:SetScript("OnLeave", function()
        tex:SetAlpha(0.8)
        if bg then bg:SetColorTexture(1, 1, 1, 0.06) end
        EUI.HideWidgetTooltip()
    end)
    return button
end

local function CreatePickerButton(win, header)
    return ns.SmallIconButton(header, "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-person.png",
        "socialqueuing-icon-group", function() return EllesmereUI.L("Choose an alt") end,
        function(self) OpenPicker(win, self) end)
end

-- the customization button and the picker lead, then "Name's Inventory" (or "Name's Bank") for whoever shows
local function SyncTitle(win, title, count)
    local on = Offline.Enabled()
    local words = TITLES[win.key]
    if on and not win.pick then
        win.pick = { btn = CreatePickerButton(win, title:GetParent()) }
    end
    local p = win.pick
    if p then p.btn:SetShown(on) end
    local hdr = title:GetParent()
    local cog = ns.CustomizeButton and ns.CustomizeButton(hdr, win)
    local lead = win.lead
    if not lead then lead = {}; win.lead = lead end
    lead[1], lead[2] = nil, nil
    if cog then lead[1] = cog end
    if on then lead[#lead + 1] = p.btn end
    if win.bankKind == "warband" then
        title:SetText(EllesmereUI.L("Warband Bank"))
    elseif on then
        -- this character's name from the game: reading it from Syndicator would rebuild its lists
        local key = AltKey(win)
        local c = key and Offline.Char(key)
        local name = (c and c.name) or UnitName("player") or ""
        local class = (c and c.class) or select(2, UnitClass("player"))
        local text = words.word(Hex(class) .. name .. "|r")
        if c then text = ALT_GREY .. EllesmereUI.L("(Alt)") .. "|r " .. text end
        title:SetText(text)
    else
        title:SetText(words.plain())
    end
    if hdr._foreverTitleY then
        local x = 55
        for _, btn in ipairs(lead) do
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", hdr, "TOPLEFT", x, hdr._foreverControlsY)
            x = x + 28
        end
        title:SetPoint("LEFT", hdr, "TOPLEFT", x, hdr._foreverTitleY)
        return
    end

    count:ClearAllPoints()
    -- the buttons take the title's spot (bags shift it for the sidebar arrow), the title goes after
    local pt, rel, relPt, x, y = title:GetPoint(1)
    if rel ~= cog and not (p and rel == p.btn) then win.titleBase = { pt, rel, relPt, x, y } end
    local base = win.titleBase
    if not lead[1] then
        if base then
            title:ClearAllPoints()
            title:SetPoint(unpack(base))
        end
        count:SetPoint("LEFT", title, "RIGHT", 8, 0)
        return
    end
    local prev
    for _, btn in ipairs(lead) do
        btn:ClearAllPoints()
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else
            btn:SetPoint("LEFT", base[2], base[3], base[4], base[5])
        end
        prev = btn
    end
    title:ClearAllPoints()
    title:SetPoint("LEFT", prev, "RIGHT", 8, 0)
    count:SetPoint("LEFT", title, "RIGHT", 8, 0)
end

-- Click to Edit Anything reads the alt buttons (nil until built): the bags' and the bank's
function ns.AltButtons()
    local bags, bank = ns.Windows.bags, ns.Windows.bank
    return bags and bags.pick and bags.pick.btn, bank and bank.pick and bank.pick.btn
end

-- runs at the end of every window refresh
function ns.SyncOfflineHeader(win)
    local hdr = win.frame and win.frame.Header
    if not (hdr and hdr.title and hdr.itemCount) then return end
    SyncTitle(win, hdr.title, hdr.itemCount)
end

local function Repaint(win)
    win.offlineRepaint = false
    if win.frame:IsVisible() and not win.source:Live() then win.frame:RefreshInventory() end
end
-- key: the character whose data changed, "warband", or nil for any
local function RepaintShowing(key)
    for _, win in pairs(Windows) do
        local src = win.source
        if not src:Live() and win.frame and win.frame:IsVisible() and not win.offlineRepaint
            and (not key or key == src.charKey or (key == "warband" and win.key == "bank")) then
            win.offlineRepaint = true
            if not win.offlineRepaintFn then win.offlineRepaintFn = function() Repaint(win) end end
            C_Timer.After(0.2, win.offlineRepaintFn)
        end
    end
end

Offline.OnChange(function(what, key)
    if what == "forget" then
        for _, win in pairs(Windows) do
            local src = win.source
            if not src:Live() and src.charKey ~= Offline.CurrentKey() and not Offline.Char(src.charKey) then
                Show(win, nil)
            end
        end
        return
    end
    RepaintShowing(what == "items" and key or nil)
end)

-- closing the bags goes back to this character
Windows.bags.frame:HookScript("OnHide", function(self)
    if self:IsShown() then return end
    local win = Windows.bags
    if not win.source:Live() then win:SetSource(ns.BagsSource()) end
end)

-- option toggled: off takes both windows back to live items
function Offline.SyncButton()
    local on = Offline.Enabled()
    for _, win in pairs(Windows) do
        local f = win.frame
        if not on and not win.source:Live() then
            if win.key == "bags" then
                win:SetSource(ns.BagsSource())
            elseif win.atBanker then
                ns.ShowLiveBank()
            elseif f then
                f:Hide()
            end
        elseif f and f:IsVisible() then
            f:RefreshInventory()
        end
    end
    local bags = Windows.bags.frame
    if bags._bankBtn then bags:SyncHeaderIcons() end
end
