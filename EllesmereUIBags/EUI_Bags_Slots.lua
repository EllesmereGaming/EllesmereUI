if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Slots.lua
--
--  Drag-to-drop, the slot factory, the fast font and icon-zoom updates,
--  bind text, border color and the item overlay icons.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local GetItemInfo = C_Item.GetItemInfo
local EUI = EllesmereUI

local _bankRouted, BP, GetFont, IsGearItem = I._bankRouted, I.BP, I.GetFont, I.IsGearItem
local NormalizePinKey, PinnedItems, bagSlots = I.NormalizePinKey, I.PinnedItems, I.bagSlots
local itemSlots, reagentSlots = I.itemSlots, I.reagentSlots
local CreateInsetBorder, SetInsetBorderColor = I.CreateInsetBorder, I.SetInsetBorderColor

-------------------------------------------------------------------------------
--  Drag-to-drop: template handles pickup, we handle drop on mouse release
-------------------------------------------------------------------------------
local _itemDragFrame = CreateFrame("Frame")
_itemDragFrame:Hide()
_itemDragFrame:SetScript("OnUpdate", function(self)
    if IsMouseButtonDown("LeftButton") then return end
    self:Hide()
    -- Blizzard's OnReceiveDrag (bars/equipment) fires BEFORE OnUpdate in the same
    -- frame; if it consumed the item, GetCursorInfo returns nil.
    if GetCursorInfo() ~= "item" then return end
    -- Cursor into each button's OWN coordinate space: GetRect() is in effective-scale
    -- units, so divide by btn:GetEffectiveScale() (not UIParent's -- matches only at scale 1.0).
    local rawCx, rawCy = GetCursorPosition()
    -- Only over the scroll frame: rows scrolled out of view stay shown and keep
    -- their rects under the header, the footer or outside the window.
    local sf = EUI_Bags._scrollFrame
    local overBags = sf:IsVisible() and sf:IsMouseOver()
    for _, btn in pairs(itemSlots) do
        if overBags and btn:IsShown() and btn:GetParent():IsShown() then
            local es = btn:GetEffectiveScale()
            local cx, cy = rawCx / es, rawCy / es
            local l, b, w, h = btn:GetRect()
            if l and b and cx >= l and cx <= l + w and cy >= b and cy <= b + h then
                local destBag = btn:GetParent():GetID()
                local destSlot = btn:GetID()
                if destSlot > 0 and not ns.AskRefundDrop(destBag, destSlot) then
                    C_Container.PickupContainerItem(destBag, destSlot)
                end
                return
            end
        end
    end
    local bankFrame = _G.EUI_BankFrame
    local bankSlots = bankFrame and bankFrame._bankSlots
    -- An alt's bank covers the live slots, which keep their rects under it: no drop there.
    if bankSlots and bankFrame:IsVisible() and bankFrame._scrollFrame and bankFrame._scrollFrame:IsMouseOver()
        and not (ns.BankOfflineUp and ns.BankOfflineUp()) then
        for _, btn in pairs(bankSlots) do
            if btn:IsShown() and btn:GetParent():IsShown() then
                local es = btn:GetEffectiveScale()
                local cx, cy = rawCx / es, rawCy / es
                local l, b, w, h = btn:GetRect()
                if l and b and cx >= l and cx <= l + w and cy >= b and cy <= b + h then
                    local destBag = btn:GetParent():GetID()
                    local destSlot = btn:GetID()
                    if destSlot > 0 and not ns.AskRefundDrop(destBag, destSlot) then
                        C_Container.PickupContainerItem(destBag, destSlot)
                    end
                    return
                end
            end
        end
    end
    -- Not over a bag/bank slot: leave item on cursor (bars/equipment already handled by OnReceiveDrag).
end)

-------------------------------------------------------------------------------
--  Slot Factory
-------------------------------------------------------------------------------
-- Middle-click: unassign an assigned item, else toggle its pin. Shared by the
-- grid slots and the list rows (ns.SlotMiddleClick).
local function SlotMiddleClick(self, button)
    if button ~= "MiddleButton" then return end
    local bagID = self:GetParent():GetID()
    local slotID = self:GetID()
    if not bagID or not slotID or slotID == 0 then return end
    local info = C_Container.GetContainerItemInfo(bagID, slotID)
    if not info or not info.itemID then return end
    -- If this item has a custom category assignment, middle-click unassigns it
    if EUI_CategoryManager:GetAssignment(info.itemID) then
        EUI_CategoryManager:UnassignItem(info.itemID)
        if EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
        return
    end
    local pinned = PinnedItems(true)
    if not pinned then return end
    local itemLink = C_Container.GetContainerItemLink(bagID, slotID)
    local isGear = IsGearItem(itemLink)
    -- Pin key is the normalized itemID+bonusIDs identity (distinguishes
    -- upgrade tracks -- see NormalizePinKey in EllesmereUIBags.lua); pinKey == info.itemID
    -- when no link is available. A legacy itemID-keyed pin (written before
    -- this fix, conflating every track) is adopted into `cur` once and
    -- then always cleared here, regardless of which specific track was
    -- clicked -- there's no way to know which track a legacy entry
    -- originally meant, so the honest self-heal is "this interaction
    -- resolves the ambiguity," not "this interaction guesses which track
    -- it was." Re-pin afterward to set a precise, track-specific entry.
    local pinKey = NormalizePinKey(itemLink, info.itemID)
    local legacyCur = pinned[info.itemID] or 0
    local cur = pinned[pinKey] or 0
    if legacyCur > 0 and cur == 0 then cur = legacyCur end
    pinned[info.itemID] = nil
    if isGear then
        -- Gear: per-stack count toggle
        if cur > 0 then
            cur = cur - 1
            pinned[pinKey] = cur > 0 and cur or nil
        else
            pinned[pinKey] = cur + 1
        end
    else
        -- Non-gear: pin/unpin all stacks at once
        if cur > 0 then
            pinned[pinKey] = nil
        else
            pinned[pinKey] = 999
        end
    end
    EUI_CategoryManager:OnJunkChanged()
    if EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
end
ns.SlotMiddleClick = SlotMiddleClick

-- Right-click deposit routing: with a bank tab selected, queue the transfer instead of
-- Blizzard's default first-free-slot routing (queue handles locked items/allocation so rapid
-- clicks don't collide). State lives in an EXTERNAL weak table, never on the frame: PreClick
-- custom keys taint the secure chain -> ADDON_ACTION_FORBIDDEN. Shared by grid slots and list rows.
function ns.BankRoutePreClick(self, button)
    if button ~= "RightButton" then return end
    local bank = _G.EUI_BankFrame
    if not bank or not bank:IsVisible() then return end
    local warband = bank:IsWarbandView()
    if not warband and not bank:GetSelectedTabBagID() then return end
    local srcBag = self:GetParent():GetID()
    local srcSlot = self:GetID()
    if not srcBag or not srcSlot or srcSlot == 0 then return end
    local info = C_Container.GetContainerItemInfo(srcBag, srcSlot)
    if not info then return end
    -- As Blizzard's click judges it: a modified click deposits nothing (Shift opens the
    -- split dialog), but on a lootable item the auto loot key leaves it a plain one.
    if IsModifiedClick() and not (info.hasLoot and IsModifiedClick("AUTOLOOTTOGGLE")) then return end
    local stays = bank:QueueTransfer(srcBag, srcSlot)
    -- No room in the warbank view, or the refund question is up: the item stays in
    -- the bags. Blizzard's own click comes next and would put it into the character
    -- bank, so it finds the item held on the cursor (locked) until BankRouteOnClick
    -- lets it go.
    if warband and stays then
        if stays == "full" then
            local text = bank:GetSelectedTabBagID() and ERR_BAG_FULL or ERR_BANK_FULL
            if text then EUI.PrintError(text) end
        end
        ClearCursor()
        C_Container.PickupContainerItem(srcBag, srcSlot)
    end
    _bankRouted[self] = true
end
function ns.BankRouteOnClick(self, button)
    if button == "RightButton" and _bankRouted[self] then
        _bankRouted[self] = nil
        ClearCursor()
    end
end

-- A warbank item placed on a bag item swaps with it and so deposits that one. Where it
-- would lose its refund, a catch frame over the slot takes the drop or the click and asks
-- (AskRefundDrop): the button under it runs Blizzard's code, which asks only in Blizzard's
-- own bank window. Up only while a warbank item is on the cursor.
do
    local catches = {}
    local function Place(self)
        if not CursorHasItem() then return end
        local bag, slot = self._slot:GetParent():GetID(), self._slot:GetID()
        if not ns.AskRefundDrop(bag, slot) then C_Container.PickupContainerItem(bag, slot) end
    end
    local function OnMouseUp(self, button)
        if button == "LeftButton" then Place(self) end
    end
    local function Cover(pool, used)
        for _, btn in pairs(pool) do
            local holder = btn:GetParent()
            if btn:IsVisible() and btn:GetID() > 0 and ns.AskRefundDrop(holder:GetID(), btn:GetID(), true) then
                used = used + 1
                local c = catches[used]
                if not c then
                    c = CreateFrame("Frame")
                    c:EnableMouse(true)
                    c:SetScript("OnReceiveDrag", Place)
                    c:SetScript("OnMouseUp", OnMouseUp)
                    catches[used] = c
                end
                c._slot = btn
                c:SetParent(holder)
                c:SetAllPoints(btn)
                c:SetFrameLevel(btn:GetFrameLevel() + 30)
                c:Show()
            end
        end
        return used
    end
    function ns.SyncRefundCatch()
        local held = EUI_Bags:IsVisible() and C_Cursor.GetCursorItem()
        local srcBag = held and held:GetBagAndSlot()
        local used = 0
        if srcBag and ns.IsWarbandBag(srcBag) then
            used = Cover(ns.ListRows, Cover(reagentSlots, Cover(itemSlots, 0)))
        end
        for i = used + 1, #catches do catches[i]:Hide() end
    end
end

-- The bags' own clicks on a new item button, grid slot or list row (each
-- window hooks its own: win.HookSlot): a right click deposits into the open
-- bank's tab, a middle click pins, and a shift-click on a stack opens the split
-- dialog (always in the All Items and category views, which draw no empty
-- slots for Blizzard's cursor split to land in; the Stack Splitter setting
-- extends it to the rest)
function EUI_Bags.HookSlot(btn)
    btn:HookScript("PreClick", ns.BankRoutePreClick)
    btn:HookScript("OnClick", ns.BankRouteOnClick)
    btn:HookScript("OnMouseUp", SlotMiddleClick)
    btn:HookScript("PostClick", function(self)
        EUI_Bags.ShowStackSplitter(self, ns.SplitTargetBags(self:GetParent():GetID()), EUI_Bags)
    end)
end

local function GetOrCreateReagentSlot(idx)
    if reagentSlots[idx] then return reagentSlots[idx] end
    -- Never create a secure button during combat (taint). See GetOrCreateSlot.
    if InCombatLockdown() then EUI_Bags._poolShort = true; return nil end

    local slotParent = CreateFrame("Frame", nil, EUI_BagsReagent)
    ns.SizeSlot(slotParent)
    local btn = CreateFrame("ItemButton", nil, slotParent, "ContainerFrameItemButtonTemplate")
    ns.PinItemButton(btn, EUI_BagsReagent)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    -- Methods only: writing properties onto Blizzard template sub-objects taints
    if btn.NewItemTexture then btn.NewItemTexture:Hide(); btn.NewItemTexture:SetAlpha(0) end
    if btn.BattlepayItemTexture then btn.BattlepayItemTexture:Hide(); btn.BattlepayItemTexture:SetAlpha(0) end
    if btn.flash then btn.flash:Hide(); btn.flash:SetAlpha(0) end
    if btn.newitemglowAnim then btn.newitemglowAnim:Stop() end

    ns.SizeSlot(btn)
    if btn.icon then
        local z = BP().bagItemIconZoom or 0.08
        btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
        btn.icon:ClearAllPoints()
        btn.icon:SetAllPoints(btn)
    end

    local ht = btn:GetHighlightTexture()
    if ht then ht:ClearAllPoints(); ht:SetAllPoints(btn) end
    local pt = btn:GetPushedTexture()
    if pt then
        pt:SetAtlas(nil)
        pt:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\highlight-3.png")
        pt:SetTexCoord(0, 1, 0, 1)
        pt:ClearAllPoints(); pt:SetAllPoints(btn)
        pt:SetVertexColor(0.973, 0.839, 0.604, 1)
    end

    if btn.NormalTexture then btn.NormalTexture:SetAlpha(0) end
    if btn.IconBorder then btn.IconBorder:SetAlpha(0) end

    if btn.icon and btn.IconMask then
        btn.icon:RemoveMaskTexture(btn.IconMask)
        btn.IconMask:Hide()
        btn.IconMask:SetTexture(nil)
        btn.IconMask:ClearAllPoints()
        btn.IconMask:SetSize(0.001, 0.001)
    end
    ns.UnmaskItemButton(btn)

    if btn.Cooldown then
        local cdText = btn.Cooldown:GetRegions()
        if cdText and cdText.SetFont then
            EllesmereUI.ApplyIconTextFont(cdText, GetFont(), 11, "bags")
        end
    end

    CreateInsetBorder(btn, true)
    SetInsetBorderColor(btn, 0.25, 0.25, 0.25, 1)

    -- Text overlay: above the cooldown swipe, so counts and item levels stay visible
    local textOverlay = CreateFrame("Frame", nil, btn)
    textOverlay:SetAllPoints()
    textOverlay:SetFrameLevel(btn:GetFrameLevel() + 3)
    btn._textOverlay = textOverlay

    local countFS = btn.Count
    if countFS then
        countFS:SetParent(textOverlay)
        EllesmereUI.ApplyIconTextFont(countFS, GetFont(), BP().bagCountFontSize or 11, "bags")
        countFS:ClearAllPoints()
        countFS:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    end

    if not btn.ItemLevelText then
        btn.ItemLevelText = textOverlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.ItemLevelText:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        btn.ItemLevelText:SetTextColor(1, 1, 1, 1)
    end
    local fontSize = BP().itemlevelFontSize or 12
    btn.ItemLevelText:SetFont(STANDARD_TEXT_FONT, fontSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
    btn.ItemLevelText:SetText("")

    btn:HookScript("PostClick", function(self)
        EUI_Bags.ShowStackSplitter(self, ns.SplitTargetBags(5), EUI_BagsReagent)
    end)

    reagentSlots[idx] = btn
    return btn
end

-- Recent Items' limit (RECENT_MAX in EUI_Bags_Start.lua), and the pins to come:
-- the first open pins two items itself, later ones are for pins made in a fight
local RECENT_LIMIT, NEW_PINS = 15, 2

-- The most item buttons (List: rows) a view of these bags draws, loot of the
-- next fight included. slots: the bags' slots, the keyring's too when it counts.
-- OneBag and MultiBag draw every slot, All Items every item; both repeat the
-- pinned and recent items, and the Grid display adds "+" cells: Pinned's, and
-- in All Items one per category that takes items. Every other view draws less.
local function MostButtons(slots, keyring)
    local pinned, recent = PinnedItems(), EUI_Bags._recentItems
    if pinned and not next(pinned) then pinned = nil end
    local items, pins, recents = 0, NEW_PINS, 0
    for b = 0, keyring and 6 or 5 do
        local bag = b == 6 and keyring or b
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id then
                items = items + 1
                if pinned and ns.IsItemPinned(pinned, C_Container.GetContainerItemLink(bag, slot), id) then pins = pins + 1 end
                if recent and recent[id] then recents = recents + 1 end
            end
        end
    end
    recents = BP().bagShowRecentItems ~= false and math.max(recents, RECENT_LIMIT) or 0
    local plus = 0
    if not (EUI_Bags.IsListMode() or EUI_Bags.IsCompactMode()) then
        plus = 1
        for i = 1, #EUI_CategoryManager:GetCategories() do
            if EUI_CategoryManager:CanAssignToCategory(i) then plus = plus + 1 end
        end
    end
    return pins + math.max(slots + math.min(plus, 1) + (BP().bagRecentInOneBag == true and recents or 0),
        items + math.min(slots - items, RECENT_LIMIT) + recents + plus)
end

-- Builds the item buttons a window lacks up to total (the grid's, or the List
-- display's rows), hidden. False when combat stopped it or msBudget ms from t0
-- ran out, with win._poolShort set
function ns.WarmButtons(win, total, t0, msBudget)
    if win.IsListMode() then return ns.WarmListRows(win, total, t0, msBudget) end
    local slots = win._itemSlots
    for i = 1, total do
        if not slots[i] then
            local b = ns.GetOrCreateSlot(i, win)
            if not b then return false end  -- combat: it set _poolShort
            b:GetParent():Hide()
            if t0 and debugprofilestop() - t0 > msBudget then
                win._poolShort = true
                return false
            end
        end
    end
    return true
end

-- Builds the secure item-button pools (main pool = what the views can draw of bags 0-5,
-- reagent pool = bag 5), creating only the slots that do not exist yet and hiding only
-- those. Stops at the first slot the combat guard refuses, or once msBudget (ms, optional)
-- is spent; either way EUI_Bags._poolShort stays set so combat end tops the pool up.
-- slotsOnly: one button per bag slot, no more (the login pass; QueuePoolWarm adds the rest).
-- Returns true when both pools are complete. Callers: the loading-screen pass on a
-- /reload in combat, StartAddon, QueuePoolWarm and PLAYER_REGEN_ENABLED.
function EUI_Bags:WarmSlotPool(msBudget, slotsOnly)
    local t0 = msBudget and debugprofilestop()
    local total = 0
    for bag = 0, 5 do
        total = total + (C_Container.GetContainerNumSlots(bag) or 0)
    end
    -- the keyring's slots while its category is on (wow forever)
    local keyring = BP().bagShowKeyring == true and Enum.BagIndex and Enum.BagIndex.Keyring or nil
    if keyring then
        total = total + (C_Container.GetContainerNumSlots(keyring) or 0)
    end
    -- Only the pool for the latched display mode is built; mode unknown
    -- (profile not loaded yet) builds neither and retries at combat end.
    local listMode = EUI_Bags.IsListMode()
    if listMode ~= nil and not slotsOnly then total = MostButtons(total, keyring) end
    if listMode == nil then EUI_Bags._poolShort = true end
    if listMode ~= nil and not ns.WarmButtons(EUI_Bags, total, t0, msBudget) then return false end
    for i = 1, (C_Container.GetContainerNumSlots(5) or 0) do
        if not reagentSlots[i] then
            local b = GetOrCreateReagentSlot(i)
            if not b then EUI_Bags._poolShort = true; return false end
            b:GetParent():Hide()
            if t0 and debugprofilestop() - t0 > msBudget then
                EUI_Bags._poolShort = true
                return false
            end
        end
    end
    return true
end

-- Tops the pools up on the next frames, a few ms each, after something that can
-- raise what the views draw (a refresh, a bag change while the bags are closed).
-- In combat it only leaves the note for combat end.
local WARM_SLICE_MS = 4
local warmQueued = false
local function WarmSlice()
    warmQueued = false
    if InCombatLockdown() then EUI_Bags._poolShort = true; return end
    EUI_Bags._poolShort = nil
    if not EUI_Bags:WarmSlotPool(WARM_SLICE_MS) then EUI_Bags:QueuePoolWarm() end
end
function EUI_Bags:QueuePoolWarm()
    if InCombatLockdown() then EUI_Bags._poolShort = true; return end
    if warmQueued then return end
    warmQueued = true
    C_Timer.After(0, WarmSlice)
end

local function GetOrCreateBagSlot(idx)
    if bagSlots[idx] then return bagSlots[idx] end
    local slotParent = CreateFrame("Frame", nil, EUI_BagsWindow)
    ns.SizeSlot(slotParent)
    local btn = CreateFrame("Button", nil, slotParent)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    local z = BP().bagItemIconZoom or 0.08
    btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    btn.icon:SetAllPoints(btn)
    btn.Count = btn:CreateFontString(nil, "OVERLAY")
    EllesmereUI.ApplyIconTextFont(btn.Count, GetFont(), BP().bagCountFontSize or 11, "bags")
    btn.Count:SetPoint("BOTTOMRIGHT", -2, 2)
    btn.Count:SetTextColor(1, 1, 1)
    CreateInsetBorder(btn, true)
    SetInsetBorderColor(btn, 0.25, 0.25, 0.25, 1)

    -- Drag-and-drop: equip a bag into this slot, or swap it with the
    -- equipped bag on the cursor
    local function TrySwapBag(self)
        if InCombatLockdown() then return end
        if not CursorHasItem() then return end
        local bagID = self:GetID()
        if bagID == 0 then return end  -- can't replace backpack
        PutItemInBag(C_Container.ContainerIDToInventoryID(bagID))
    end
    btn:SetScript("OnReceiveDrag", TrySwapBag)
    btn:HookScript("OnClick", TrySwapBag)
    -- Drag an equipped bag out of its slot (drop it on another slot to swap)
    btn:SetScript("OnDragStart", function(self)
        if InCombatLockdown() then return end
        local bagID = self:GetID()
        if bagID == 0 then return end  -- the backpack can't be moved
        PickupBagFromSlot(C_Container.ContainerIDToInventoryID(bagID))
    end)

    -- Tooltip: bag name + used/total slots (computed live on hover)
    btn:SetScript("OnEnter", function(self)
        SetInsetBorderColor(self, 1, 1, 1, 1)
        local bagIdx = self:GetID()
        local bName
        if bagIdx == 0 then
            bName = "Backpack"
        else
            local bLink = GetInventoryItemLink("player", C_Container.ContainerIDToInventoryID(bagIdx))
            bName = bLink and GetItemInfo(bLink) or EUI.Lf("Bag %1$d", bagIdx)
        end
        local bTotal = C_Container.GetContainerNumSlots(bagIdx)
        local bFree = C_Container.GetContainerNumFreeSlots(bagIdx)
        local tip = bName
        if bTotal > 0 then tip = tip .. "  (" .. (bTotal - bFree) .. "/" .. bTotal .. ")" end
        EUI.ShowWidgetTooltip(self, tip)
    end)
    btn:SetScript("OnLeave", function(self)
        SetInsetBorderColor(self, self._bdrR, self._bdrG, self._bdrB, 1)
        EUI.HideWidgetTooltip()
    end)

    bagSlots[idx] = btn
    return btn
end

-------------------------------------------------------------------------------
--  Fast font size update (options sliders): no full RefreshInventory
-------------------------------------------------------------------------------
local function RefreshTextSizes()
    local fontPath = GetFont()
    local countSize = BP().bagCountFontSize or 11
    local ilvlSize = BP().itemlevelFontSize or 12
    local bindTypeSize = BP().bagBindTypeFontSize or 11
    for _, btn in pairs(itemSlots) do
        if btn.Count then EllesmereUI.ApplyIconTextFont(btn.Count, fontPath, countSize, "bags") end
        if btn.ItemLevelText then btn.ItemLevelText:SetFont(fontPath, ilvlSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.KeystoneText then btn.KeystoneText:SetFont(fontPath, countSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.KeystoneDungeonText then btn.KeystoneDungeonText:SetFont(fontPath, math.max(countSize - 2, 7), (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.BindTypeText then btn.BindTypeText:SetFont(fontPath, bindTypeSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.SetNameText then btn.SetNameText:SetFont(fontPath, BP().bagSetNameFontSize or 9, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
    end
    for _, btn in pairs(reagentSlots) do
        if btn.Count then EllesmereUI.ApplyIconTextFont(btn.Count, fontPath, countSize, "bags") end
        if btn.ItemLevelText then btn.ItemLevelText:SetFont(STANDARD_TEXT_FONT, ilvlSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
    end
end
EUI_Bags.RefreshTextSizes = RefreshTextSizes

-------------------------------------------------------------------------------
--  Fast icon-zoom update (options zoom cog): no full RefreshInventory
-------------------------------------------------------------------------------
local function RefreshIconZoom()
    local z = BP().bagItemIconZoom or 0.08
    for _, btn in pairs(itemSlots) do
        if btn.icon then btn.icon:SetTexCoord(z, 1 - z, z, 1 - z) end
    end
    for _, btn in pairs(reagentSlots) do
        if btn.icon then btn.icon:SetTexCoord(z, 1 - z, z, 1 - z) end
    end
    for _, btn in pairs(bagSlots) do
        if btn.icon then btn.icon:SetTexCoord(z, 1 - z, z, 1 - z) end
    end
end
EUI_Bags.RefreshIconZoom = RefreshIconZoom

-------------------------------------------------------------------------------
--  Bind type text (shared by bags and bank render paths)
-------------------------------------------------------------------------------
-- WuE items report bindType == OnEquip (no dedicated enum): check WuE first.
function EUI_Bags.SetBindTypeText(fs, isWuE, bindType, quality)
    local c
    if isWuE then
        c = ITEM_QUALITY_COLORS[7] -- Heirloom color (no quality enum for WuE)
        fs:SetText(EllesmereUI.L("WuE"))
    elseif bindType == Enum.ItemBind.OnEquip then
        c = ITEM_QUALITY_COLORS[quality]
        fs:SetText(EllesmereUI.L("BoE"))
    else
        fs:SetText("")
        return
    end
    if c then fs:SetTextColor(c.r, c.g, c.b) else fs:SetTextColor(1, 1, 1) end
end

-------------------------------------------------------------------------------
--  Bind keyword search (shared by bags and bank): typing BoP / BoE / WuE / BoA /
--  Soulbound / Warbound (any case), optionally with an item level (bop=300,
--  wue 290-300, boe>=280), filters by bind type instead of the native tooltip
--  search.
-------------------------------------------------------------------------------
-- In a block so the main chunk's local count (close to the 200 cap) stays put.
do
    local BIND_KEYWORDS = { bop = true, boe = true, wue = true, boa = true, soulbound = true,
                           warbound = true }

    -- Bind expressions: terms joined with and / or / not (also & | !) and
    -- parentheses, not > and > or; terms side by side mean and. A term is a
    -- keyword with an optional item level: "<keyword>", "<keyword> <op><ilvl>"
    -- (op: = == > >= < <=; a bare number means =) or "<keyword> <ilvl>-<ilvl>",
    -- e.g. "bop=300", "wue 290-300", "boe and not wue", "(bop or boe) and
    -- soulbound". Anything else parses to nil and goes to the native search
    -- untouched.
    local OPS = { ["="] = "=", ["=="] = "=", [">"] = ">", [">="] = ">=",
                  ["<"] = "<", ["<="] = "<=" }
    local MAX_DEPTH = 12

    local function Tokenize(s)
        local toks, i, n = {}, 1, #s
        while i <= n do
            local c = s:sub(i, i)
            if c:find("^%s") then
                i = i + 1
            elseif c == "(" then toks[#toks + 1] = { k = "lp" }; i = i + 1
            elseif c == ")" then toks[#toks + 1] = { k = "rp" }; i = i + 1
            elseif c == "!" then toks[#toks + 1] = { k = "not" }; i = i + 1
            elseif c == "&" then toks[#toks + 1] = { k = "and" }; i = i + #s:match("^&&?", i)
            elseif c == "|" then toks[#toks + 1] = { k = "or" }; i = i + #s:match("^||?", i)
            elseif c:find("^[<>=]") then
                local op = s:match("^[<>=]=?", i)
                if not OPS[op] then return nil end
                toks[#toks + 1] = { k = "op", v = OPS[op] }; i = i + #op
            elseif c:find("^%d") then
                local a, b, e = s:match("^(%d+)%s*%-%s*(%d+)()", i)
                if a then
                    toks[#toks + 1] = { k = "range", lo = tonumber(a), hi = tonumber(b) }; i = e
                else
                    local d = s:match("^%d+", i)
                    toks[#toks + 1] = { k = "num", v = tonumber(d) }; i = i + #d
                end
            elseif c:find("^%a") then
                local w = s:match("^%a+", i)
                i = i + #w
                if w == "and" or w == "or" or w == "not" then toks[#toks + 1] = { k = w }
                elseif BIND_KEYWORDS[w] then toks[#toks + 1] = { k = "kw", v = w }
                else return nil end
            else
                return nil
            end
        end
        return toks
    end

    local function ParseBindQuery(text)
        local toks = Tokenize(strtrim(text or ""):lower())
        if not toks or #toks == 0 then return nil end
        local p = 1
        local ParseOr

        local function ParsePrimary(depth)
            local t = toks[p]
            if not t then return nil end
            if t.k == "lp" then
                if depth >= MAX_DEPTH then return nil end
                p = p + 1
                local e = ParseOr(depth + 1)
                if not e or not toks[p] or toks[p].k ~= "rp" then return nil end
                p = p + 1
                return e
            end
            if t.k ~= "kw" then return nil end
            p = p + 1
            local node = { t = "term", kw = t.v }
            local nx = toks[p]
            if nx and nx.k == "op" then
                local num = toks[p + 1]
                if not num or num.k ~= "num" then return nil end
                node.op, node.lo = nx.v, num.v
                p = p + 2
            elseif nx and nx.k == "range" then
                node.op, node.lo, node.hi = "-", math.min(nx.lo, nx.hi), math.max(nx.lo, nx.hi)
                p = p + 1
            elseif nx and nx.k == "num" then
                node.op, node.lo = "=", nx.v
                p = p + 1
            end
            return node
        end

        local function ParseNot(depth)
            local t = toks[p]
            if t and t.k == "not" then
                if depth >= MAX_DEPTH then return nil end
                p = p + 1
                local a = ParseNot(depth + 1)
                return a and { t = "not", a = a }
            end
            return ParsePrimary(depth)
        end

        local function ParseAnd(depth)
            local l = ParseNot(depth)
            -- Terms side by side ("wue290-300 not warbound") mean and.
            while l and toks[p] and (toks[p].k == "and" or toks[p].k == "kw"
                or toks[p].k == "not" or toks[p].k == "lp") do
                if toks[p].k == "and" then p = p + 1 end
                local r = ParseNot(depth)
                l = r and { t = "and", a = l, b = r }
            end
            return l
        end

        ParseOr = function(depth)
            local l = ParseAnd(depth)
            while l and toks[p] and toks[p].k == "or" do
                p = p + 1
                local r = ParseAnd(depth)
                l = r and { t = "or", a = l, b = r }
            end
            return l
        end

        local root = ParseOr(0)
        if root and p == #toks + 1 then return root end
        return nil
    end

    -- Facts about the item being tested, set by ApplyBindKeyword before each
    -- Eval; the item level and the WuE check are read only when a term asks.
    local curLink, curBound, curBindType, curIsAccount, curWue, curIlvl
    -- One location reused for every slot: a keyword pass visits every item on
    -- each refresh, and CreateFromBagAndSlot builds a new mixin table per call.
    local loc = ItemLocation:CreateEmpty()
    local GetItemLevelAtLocation = I.GetItemLevelAtLocation

    -- The level the slot shows: the item's current level at its location.
    local function ItemLevelMatches(q)
        if curIlvl == nil then
            curIlvl = GetItemLevelAtLocation(loc, curLink) or false
        end
        local ilvl = curIlvl
        if not ilvl then return false end
        local op, lo = q.op, q.lo
        if op == "=" then return ilvl == lo end
        if op == ">" then return ilvl > lo end
        if op == ">=" then return ilvl >= lo end
        if op == "<" then return ilvl < lo end
        if op == "<=" then return ilvl <= lo end
        return ilvl >= lo and ilvl <= q.hi
    end

    local function TermMatches(q)
        local k = q.kw
        local match = false
        if k == "bop" then
            match = curBindType == Enum.ItemBind.OnAcquire
        elseif k == "boa" then
            match = curBindType == Enum.ItemBind.ToWoWAccount
        elseif k == "soulbound" then
            -- Account-bound items are bound too, but are not soulbound.
            match = curBound and not curIsAccount
        elseif k == "warbound" then
            -- Either account bind type (Bind to Account, Binds to Warband) once
            -- bound.
            match = curBound and curIsAccount
        elseif not curBound then
            -- BoE and WuE both mean "not bound yet". WuE reads as OnEquip from
            -- GetItemInfo, so the account check tells the two apart.
            if curWue == nil then
                curWue = C_Item.IsBoundToAccountUntilEquip(loc) and true or false
            end
            if k == "wue" then
                match = curWue
            else
                match = not curWue and curBindType == Enum.ItemBind.OnEquip
            end
        end
        if match and q.op then match = ItemLevelMatches(q) end
        return match and true or false
    end

    local function Eval(n)
        local t = n.t
        if t == "term" then return TermMatches(n) end
        if t == "not" then return not Eval(n.a) end
        if t == "and" then return Eval(n.a) and Eval(n.b) end
        return Eval(n.a) or Eval(n.b)
    end

    -- The game applies a search after SetItemSearch returns and reports the
    -- result with INVENTORY_SEARCH_UPDATE, the event Blizzard's own bags repaint
    -- on, so the open windows repaint there, never at once (they would still
    -- show the previous search). Listened to from a search change until the
    -- search is clear again or no window shows (the next open reads the
    -- settled result).
    local searchWatch
    -- The search the layout hold last saw: a new one releases both windows
    local holdSearch = ""
    local function OnSearchUpdate(self)
        local bank = _G.EUI_BankFrame
        if EUI_Bags._appliedSearch == "" or not (EUI_Bags:IsVisible() or (bank and bank:IsVisible())) then
            self:UnregisterEvent("INVENTORY_SEARCH_UPDATE")
        end
        if EUI_Bags._appliedSearch ~= holdSearch then
            holdSearch = EUI_Bags._appliedSearch
            ns.Hold.Release("bags")
            ns.Hold.Release("bank")
        end
        if EUI_Bags:IsVisible() then ns.Hold.events.bags = true; EUI_Bags:RefreshInventory() end
        if BP().detachReagentBag and EUI_BagsReagent:IsVisible() then EUI_BagsReagent:RefreshInventory() end
        if bank and bank:IsVisible() then ns.Hold.events.bank = true end
        ns.RefreshOpenBank()
    end

    -- The game's item search is client-wide and has no getter, so this is its
    -- one writer and keeps the text it last applied: a search box asking for
    -- that same text has nothing to change or repaint.
    function EUI_Bags.SetSearchText(text)
        EUI_Bags._bindKeyword = ParseBindQuery(text)
        EUI_Bags._appliedSearch = text
        if not searchWatch then
            searchWatch = CreateFrame("Frame")
            searchWatch:SetScript("OnEvent", OnSearchUpdate)
        end
        searchWatch:RegisterEvent("INVENTORY_SEARCH_UPDATE")
        C_Container.SetItemSearch(text)
    end

    -- Text changes of a search box (the bags and the bank each have one):
    -- typing applies SEARCH_DEBOUNCE seconds after the last keystroke, so a
    -- burst of keystrokes repaints once; any other change (the clear button,
    -- Escape, a window opening or closing) applies at once. A text the game's
    -- search already holds does nothing. apply(text) writes the search (the
    -- windows repaint when the game reports it, see SetSearchText). Returns
    -- the box's change handler.
    local SEARCH_DEBOUNCE = 0.1
    function EUI_Bags.WatchSearchBox(box, apply)
        local armed, lastKeyAt = false, 0
        local function flush()
            local wait = lastKeyAt + SEARCH_DEBOUNCE - GetTime()
            if wait > 0 then
                C_Timer.After(wait, flush)
                return
            end
            armed = false
            local text = box:GetText()
            if text ~= EUI_Bags._appliedSearch then apply(text) end
        end
        return function(userInput)
            if userInput then
                lastKeyAt = GetTime()
                if not armed then
                    armed = true
                    C_Timer.After(SEARCH_DEBOUNCE, flush)
                end
                return
            end
            local text = box:GetText()
            if text ~= EUI_Bags._appliedSearch then apply(text) end
        end
    end

    -- Clears the game's search unless it is already clear (the clear buttons,
    -- Escape and the bank's open and close, after emptying their box).
    function EUI_Bags.ClearSearch()
        if EUI_Bags._appliedSearch ~= "" then EUI_Bags.SetSearchText("") end
    end

    -- Overrides info.isFiltered for the active expression; no-op when none is active.
    function EUI_Bags.ApplyBindKeyword(info, bag, slot)
        local q = EUI_Bags._bindKeyword
        if not q or not info then return end
        local match = false
        loc:SetBagAndSlot(bag, slot)
        if C_Item.DoesItemExist(loc) then
            curLink, curBound = info.hyperlink, info.isBound
            curBindType = curLink and select(14, GetItemInfo(curLink))
            -- Some warbound items report OnAcquire and carry an account-bind flag instead.
            curIsAccount = curBindType == Enum.ItemBind.ToWoWAccount or curBindType == Enum.ItemBind.ToBnetAccount
                or (curBindType == Enum.ItemBind.OnAcquire and C_Item.IsItemBindToAccount(curLink))
            curWue, curIlvl = nil, nil
            match = Eval(q)
        end
        info.isFiltered = not match
    end
end

-------------------------------------------------------------------------------
--  Item border color (shared by bags and bank render paths)
-------------------------------------------------------------------------------
-- Quality Item Border: the item's quality color while the option is on (every
-- display), else the neutral grey an unknown quality gets.
function ns.QualityBorderColor(quality)
    local c
    if BP().bagQualityBorder ~= false then
        if ns.BagsForever() and ColorManager and ColorManager.GetColorDataForBagItemQuality then
            c = ColorManager.GetColorDataForBagItemQuality(quality)
        else
            c = ITEM_QUALITY_COLORS[quality]
        end
    end
    if c then return c.r, c.g, c.b end
    return 0.25, 0.25, 0.25
end

-------------------------------------------------------------------------------
--  Third-party item overlay icons (opt-in extension point for compatibility bridges with addons like CanIMogIt)
-------------------------------------------------------------------------------
-- Public API (other addons call it): updateFn(btn, data) runs for every
-- painted slot in the bags, the reagent bag and the bank, grid slots and List
-- view rows alike. btn is our secure container item button: keep state off it
-- (parent frames to btn._textOverlay, which covers the item icon, and track
-- them in your own table), never touch it from a click handler.
-- data = { bag, slot, info, itemLink }, valid during the call only (the bank
-- reuses one table); placeholder slots pass bag 0 / slot 0 and no item. A
-- painter error is reported and never stops our render.
EUI_Bags.itemOverlayIcons = EUI_Bags.itemOverlayIcons or {}

function EUI_Bags.RegisterItemOverlayIcon(name, updateFn)
    EUI_Bags.itemOverlayIcons[name] = updateFn
end

function EUI_Bags.UnregisterItemOverlayIcon(name)
    EUI_Bags.itemOverlayIcons[name] = nil
end

function EUI_Bags.RunItemOverlays(btn, data)
    local fns = EUI_Bags.itemOverlayIcons
    if next(fns) == nil then return end
    for _, fn in pairs(fns) do
        securecallfunction(fn, btn, data)
    end
end

I._itemDragFrame, I.GetOrCreateBagSlot = _itemDragFrame, GetOrCreateBagSlot
I.GetOrCreateReagentSlot = GetOrCreateReagentSlot
I.broken = false
