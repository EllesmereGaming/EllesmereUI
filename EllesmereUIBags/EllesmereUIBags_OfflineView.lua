if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EllesmereUIBags_OfflineView.lua: the alt picker in the bag and bank window headers, and the switch between live and saved items.
local EUI = EllesmereUI
local ns = select(2, ...)
local Offline = ns.Offline
local Windows = ns.Windows
if not (Offline and Windows and Windows.bags and ns.OfflineSource) then return end

local Hex = Offline.ClassHex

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

local function CreatePickerButton(win, header)
    local forever = ns.BagsForever()
    local scale = header:GetParent()._foreverBagFrameScale or 1
    local button = CreateFrame("Button", nil, header)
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

    local icon = button:CreateTexture(nil, "OVERLAY")
    if forever and C_Texture.GetAtlasInfo("socialqueuing-icon-group") then
        icon:SetAtlas("socialqueuing-icon-group")
        icon:SetDesaturated(true)
        icon:SetSize(15 * scale, 13 * scale)
    else
        icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-person.png")
        icon:SetSize(14 * scale, 14 * scale)
    end
    if forever then icon:SetVertexColor(1, 0.86, 0.63) end
    icon:SetPoint("CENTER")
    icon:SetAlpha(0.8)

    button:SetScript("OnClick", function(self) OpenPicker(win, self) end)
    button:SetScript("OnEnter", function(self)
        icon:SetAlpha(1)
        if bg then bg:SetColorTexture(1, 1, 1, 0.14) end
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Choose an alt"))
    end)
    button:SetScript("OnLeave", function()
        icon:SetAlpha(0.8)
        if bg then bg:SetColorTexture(1, 1, 1, 0.06) end
        EUI.HideWidgetTooltip()
    end)
    return button
end

-- the picker, then "Name's Inventory" (or "Name's Bank") for whoever shows
local function SyncTitle(win, title, count)
    local on = Offline.Enabled()
    local words = TITLES[win.key]
    if on and not win.pick then
        win.pick = { btn = CreatePickerButton(win, title:GetParent()) }
    end
    local p = win.pick
    if p then p.btn:SetShown(on) end
    if on then
        -- this character's name from the game: reading it from Syndicator would rebuild its lists
        local key = not win.source:Live() and win.source.charKey
        local c = key and key ~= Offline.CurrentKey() and Offline.Char(key)
        local name = (c and c.name) or UnitName("player") or ""
        local class = (c and c.class) or select(2, UnitClass("player"))
        title:SetText(words.word(Hex(class) .. name .. "|r"))
    else
        title:SetText(words.plain())
    end
    local hdr = title:GetParent()
    if hdr._foreverTitleY then
        if on then p.btn:SetPoint("LEFT", hdr, "TOPLEFT", 55, hdr._foreverControlsY) end
        title:SetPoint("LEFT", hdr, "TOPLEFT", on and 83 or 55, hdr._foreverTitleY)
        return
    end

    count:ClearAllPoints()
    -- the button takes the title's spot (bags shift it for the sidebar arrow), the title goes after
    local pt, rel, relPt, x, y = title:GetPoint(1)
    if p and rel ~= p.btn then p.base = { pt, rel, relPt, x, y } end
    if not on then
        if p and p.base then
            title:ClearAllPoints()
            title:SetPoint(unpack(p.base))
        end
        count:SetPoint("LEFT", title, "RIGHT", 8, 0)
        return
    end
    p.btn:ClearAllPoints()
    p.btn:SetPoint("LEFT", p.base[2], p.base[3], p.base[4], p.base[5])
    title:ClearAllPoints()
    title:SetPoint("LEFT", p.btn, "RIGHT", 8, 0)
    count:SetPoint("LEFT", title, "RIGHT", 8, 0)
end

-- runs at the end of every window refresh
function ns.SyncOfflineHeader(win)
    local hdr = win.frame and win.frame.Header
    if not (hdr and hdr.title and hdr.itemCount) then return end
    if not (win.pick or Offline.Enabled()) then return end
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
