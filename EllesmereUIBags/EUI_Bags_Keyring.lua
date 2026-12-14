if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Keyring.lua
--  WoW Forever's Keyring Icon (Top Bar Icons, on by default): a popup in
--  the Show Bags window's style, hanging from the icon, with the keyring's
--  slots (bag -1, which has no place in the bag window). Built on its first
--  open; its events are registered only while it shows.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
if not (ns and ns.GetSelection and I) then return end
local EUI = EllesmereUI
if not EUI.IS_FOREVER then return end
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring
if not KEYRING then return end
local W, EUI_Bags
I.windowSetters[#I.windowSetters + 1] = function(v) W = v; EUI_Bags = v.frame end

local SetInsetBorderColor = I.SetInsetBorderColor

local COLUMNS = 4  -- the keyring grows four slots at a time
local win, events
-- Windows whose OnHide closes the popup they opened
local hooked = {}
local slots = {}

-- The keyring reports all its slots; like Blizzard's keyring window, show the
-- highest filled one rounded up to the next multiple of four (a filled
-- fourth slot opens the next row), within what it has.
local function ShownSlots()
    local total = C_Container.GetContainerNumSlots(KEYRING) or 0
    if GetKeyRingSize then return math.min(GetKeyRingSize() or total, total) end
    local last = 0
    for slot = total, 1, -1 do
        if C_Container.GetContainerItemInfo(KEYRING, slot) then last = slot; break end
    end
    return math.min(last - last % 4 + 4, total)
end

local function GetOrCreateSlot(idx)
    if slots[idx] then return slots[idx] end
    -- Never create a secure button during combat (taint).
    if InCombatLockdown() then return nil end
    local slotParent = ns.CreateFrame("Frame", nil, win)
    ns.SizeSlot(slotParent)
    slotParent:SetID(KEYRING)
    local btn = ns.CreateFrame("ItemButton", nil, slotParent, "ContainerFrameItemButtonTemplate")
    ns.PinItemButton(btn, win)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    ns.SkinItemButton(btn)
    ns.GetBagSlotBackground(btn)
    slots[idx] = btn
    return btn
end

local Refresh
local function RefreshAfterCombat() if win and win:IsShown() then Refresh() end end

function Refresh()
    ns.PinItemPool(slots, win, "_pinLevel")
    for _, btn in pairs(slots) do btn:GetParent():Hide() end
    local numSlots = ShownSlots()
    local startX, startY = 10, -10
    local short = false
    for slot = 1, numSlots do
        local btn = GetOrCreateSlot(slot)
        if not btn then
            short = true
        else
            local parent = btn:GetParent()
            btn:SetID(slot)
            local info = C_Container.GetContainerItemInfo(KEYRING, slot)
            btn:Show()
            if info then
                btn._emptyBg:Hide()
                btn.icon:Show()
                ns.SetSlotIcon(btn, info.iconFileID)
                btn:SetItemButtonCount(info.stackCount)
                SetItemButtonDesaturated(btn, info.isLocked)
                local r, g, b = ns.QualityBorderColor(info.quality or 1)
                SetInsetBorderColor(btn, r, g, b, 1)
            else
                btn._emptyBg:Show()
                ns.PaintSlotBackground(btn._emptyBg, 0.35)
                btn:SetItemButtonTexture(nil)
                btn:SetItemButtonCount(0)
                SetItemButtonDesaturated(btn, false)
                btn.icon:Hide()
                SetInsetBorderColor(btn, 0, 0, 0, 0.3)
            end
            if btn._fvSlotBorder then
                if info then
                    ns.SetForeverSlotQuestBorder(btn, ns.GetSlotQuestFlags(KEYRING, slot))
                else
                    ns.SetForeverSlotQuestBorder(btn, false)
                end
            end
            if GameTooltip:IsOwned(btn) then
                if info and btn.UpdateTooltip then btn:UpdateTooltip() else GameTooltip:Hide() end
            end
            local col = (slot - 1) % COLUMNS
            local row = math.floor((slot - 1) / COLUMNS)
            parent:ClearAllPoints()
            parent:SetPoint("TOPLEFT", win, "TOPLEFT",
                startX + col * (W.slotSize + W.spacing), startY - row * (W.slotSize + W.spacing))
            parent:Show()
        end
    end
    if short then ns.CombatQueue.Defer("bagsKeyring", RefreshAfterCombat) end
    local cols = math.max(math.min(numSlots, COLUMNS), 1)
    local rows = math.max(math.ceil(numSlots / COLUMNS), 1)
    win:SetSize(cols * (W.slotSize + W.spacing) + 15, rows * (W.slotSize + W.spacing) - W.spacing + 20)
end

local function Build()
    win = ns.CreateFrame("Frame", "EUI_BagsKeyringFrame", UIParent)
    win:Hide()
    win:SetToplevel(true)
    win:EnableMouse(true)
    win.bg = win:CreateTexture(nil, "BACKGROUND")
    win.bg:SetAllPoints()
    win.bg:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    if not ns.SkinForeverBagWindow(win, win.bg) and EUI.PanelPP then
        EUI.PanelPP.CreateBorder(win, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    end
    EllesmereUI.RegisterEscapeClose(win)

    events = ns.CreateFrame("Frame")
    events:SetScript("OnEvent", ns.WinScript(function(_, _, bag)
        if bag == KEYRING then Refresh() end
    end))
    win:SetScript("OnShow", ns.WinScript(function(self)
        EUI_BagsWindow:Hide()  -- one header popup at a time
        self:SetScale(EUI_Bags:GetScale())  -- Window Scale, as the bag window's other popups
        self:SetFrameStrata(EUI_Bags:GetFrameStrata())
        self:Raise()
        events:RegisterEvent("BAG_UPDATE")
        events:RegisterEvent("ITEM_LOCK_CHANGED")
        Refresh()
    end))
    win:SetScript("OnHide", ns.WinScript(function()
        events:UnregisterAllEvents()
    end))
    EUI_BagsWindow:HookScript("OnShow", ns.WinScript(function() win:Hide() end))
    -- Window Scale and the icon switch reach it from either window
    for _, w in pairs(ns.Windows) do w.frame._keyringWin = win end
end

-- The header icon's click: open or close the popup above anchor.
function ns.ToggleKeyringWindow(anchor)
    if not win then Build() end
    if win:IsShown() then win:Hide(); return end
    -- The popup and its watch run in the window that opened it
    win._win, events._win = W, W
    if not hooked[W.key] then
        hooked[W.key] = true
        -- Closes with the window it hangs from (Alt-Z leaves IsShown true)
        EUI_Bags:HookScript("OnHide", ns.WinScript(function(self)
            if win._win == W and not self:IsShown() then win:Hide() end
        end))
    end
    win:ClearAllPoints()
    win:SetPoint("BOTTOMRIGHT", anchor, "TOPLEFT", 0, 2)
    win:Show()
end
