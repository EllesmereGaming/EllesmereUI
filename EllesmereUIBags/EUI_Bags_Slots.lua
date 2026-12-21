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
local W, EUI_Bags, itemSlots
I.OnSetWindow(function(v) W, EUI_Bags, itemSlots = v, v.frame, v.pools.slots end)

local GetItemInfo = C_Item.GetItemInfo
local EUI = EllesmereUI

local _bankRouted, BP, GetFont, IsGearItem = I._bankRouted, I.BP, I.GetFont, I.IsGearItem
local NormalizePinKey, PinnedItems, bagSlots = I.NormalizePinKey, I.PinnedItems, I.bagSlots
local CreateInsetBorder, SetInsetBorderColor = I.CreateInsetBorder, I.SetInsetBorderColor

-------------------------------------------------------------------------------
--  Drag-to-drop: template handles pickup, we handle drop on mouse release
-------------------------------------------------------------------------------
local _itemDragFrame = ns.CreateFrame("Frame")
_itemDragFrame:Hide()
_itemDragFrame:SetScript("OnUpdate", ns.WinScript(function(self)
    if IsMouseButtonDown("LeftButton") then return end
    self:Hide()
    -- Blizzard's OnReceiveDrag (bars/equipment) fires BEFORE OnUpdate in the same
    -- frame; if it consumed the item, GetCursorInfo returns nil.
    if GetCursorInfo() ~= "item" then return end
    -- Cursor into each button's OWN coordinate space: GetRect() is in effective-scale
    -- units, so divide by btn:GetEffectiveScale() (not UIParent's -- matches only at scale 1.0).
    local rawCx, rawCy = GetCursorPosition()
    for _, btn in pairs(W.source:Live() and itemSlots or {}) do
        if btn:IsShown() and btn:GetParent():IsShown() then
            local es = btn:GetEffectiveScale()
            local cx, cy = rawCx / es, rawCy / es
            local l, b, w, h = btn:GetRect()
            if l and b and cx >= l and cx <= l + w and cy >= b and cy <= b + h then
                local destBag = btn:GetParent():GetID()
                local destSlot = btn:GetID()
                if destSlot > 0 then
                    C_Container.PickupContainerItem(destBag, destSlot)
                end
                return
            end
        end
    end
    local bankFrame = _G.EUI_BankFrame
    local bankSlots = bankFrame and bankFrame._win.source:Live() and bankFrame._win.pools.slots
    if bankSlots and bankFrame:IsVisible() then
        for _, btn in pairs(bankSlots) do
            if btn:IsShown() and btn:GetParent():IsShown() then
                local es = btn:GetEffectiveScale()
                local cx, cy = rawCx / es, rawCy / es
                local l, b, w, h = btn:GetRect()
                if l and b and cx >= l and cx <= l + w and cy >= b and cy <= b + h then
                    local destBag = btn:GetParent():GetID()
                    local destSlot = btn:GetID()
                    if destSlot > 0 then
                        C_Container.PickupContainerItem(destBag, destSlot)
                    end
                    return
                end
            end
        end
    end
    -- Not over a bag/bank slot: leave item on cursor (bars/equipment already handled by OnReceiveDrag).
end))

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
    if EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
end
ns.SlotMiddleClick = SlotMiddleClick

-- Right-click deposit routing: with a bank tab selected, queue the transfer instead of
-- Blizzard's default first-free-slot routing (queue handles locked items/allocation so rapid
-- clicks don't collide). State lives in an EXTERNAL weak table, never on the frame: PreClick
-- custom keys taint the secure chain -> ADDON_ACTION_FORBIDDEN. Shared by grid slots and list rows.
function ns.BankRoutePreClick(self, button)
    if button ~= "RightButton" or W.key ~= "bags" then return end
    local bank = _G.EUI_BankFrame
    if not bank or not bank:IsVisible() or not bank._win.source:Live() then return end
    local srcBag = self:GetParent():GetID()
    local srcSlot = self:GetID()
    if not srcBag or not srcSlot or srcSlot == 0 then return end
    if not C_Container.GetContainerItemInfo(srcBag, srcSlot) then return end
    if bank:GetSelectedTabBagID() then
        bank:QueueTransfer(srcBag, srcSlot)
        _bankRouted[self] = true
    else
        _bankRouted[self] = bank:DepositInto(srcBag, srcSlot)
    end
end
function ns.BankRouteOnClick(self, button)
    local routed = button == "RightButton" and _bankRouted[self]
    if not routed then return end
    _bankRouted[self] = nil
    ClearCursor()
    if routed ~= true then C_Container.UseContainerItem(self:GetParent():GetID(), self:GetID(), nil, routed) end
end
function ns.WinSplitTargets(bag)
    local f = W.spec.splitTargets
    if f then return f(bag) end
    return ns.SplitTargetBags(bag)
end

local function DisplayLink(btn)
    return W.source:Link(btn:GetParent():GetID(), btn:GetID())
end
local function DisplayOnEnter(self)
    local link = DisplayLink(self)
    if not link then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(link)
    GameTooltip:Show()
end
local function DisplayOnClick(self)
    local link = DisplayLink(self)
    if link then HandleModifiedItemClick(link) end
end
local DISPLAY_METHODS = {
    SetItemButtonTexture = function(self, tex) self.icon:SetTexture(tex) end,
    SetItemButtonCount = function(self, n)
        local c = self.Count
        if n and n > 1 then c:SetText(n); c:Show() else c:SetText(""); c:Hide() end
    end,
    SetItemButtonDesaturated = function(self, v) self.icon:SetDesaturated(v) end,
    SetItemButtonQuality = function() end,
}
-- A plain item button for a source that is not live: tooltip and modified clicks, no container actions.
function ns.NewDisplayButton(parent)
    local btn = ns.CreateFrame("Button", nil, parent)
    btn._display = true
    btn.icon = btn:CreateTexture(nil, "BORDER")
    btn.icon:SetAllPoints()
    btn.Count = btn:CreateFontString(nil, "ARTWORK")
    I.SetBagFont(btn.Count, 11)
    btn.Count:Hide()
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    for k, fn in pairs(DISPLAY_METHODS) do btn[k] = fn end
    btn.UpdateTooltip = ns.WinScript(DisplayOnEnter)
    btn:RegisterForClicks("LeftButtonUp")
    btn:SetScript("OnEnter", btn.UpdateTooltip)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    btn:SetScript("OnClick", ns.WinScript(DisplayOnClick))
    return btn
end

-- Tops the slot pool up within msBudget ms; true once complete
function EUI_Bags:WarmSlotPool(msBudget)
    if not W.source:Live() then return true end
    local t0 = msBudget and debugprofilestop()
    local total = 0
    for _, bag in ipairs(W.source:Containers()) do
        total = total + (C_Container.GetContainerNumSlots(bag) or 0)
    end
    -- the keyring's slots while its category is on (wow forever)
    local keyring = Enum.BagIndex and Enum.BagIndex.Keyring
    if keyring and BP().bagShowKeyring == true then
        total = total + (C_Container.GetContainerNumSlots(keyring) or 0)
    end
    -- Only the pool for the latched display mode is built; mode unknown
    -- (profile not loaded yet) builds neither and retries at combat end.
    local listMode = EUI_Bags.IsListMode()
    if listMode == nil then
        EUI_Bags._poolShort = true
    elseif listMode then
        -- Pinned and Recent repeat their items as extra rows
        local pinned = PinnedItems()
        if pinned then for _ in pairs(pinned) do total = total + 1 end end
        if EUI_Bags._recentItems then
            for _ in pairs(EUI_Bags._recentItems) do total = total + 1 end
        end
        if not ns.WarmListRows(total, t0, msBudget) then return false end
    else
        for i = 1, total do
            if not itemSlots[i] then
                local b = ns.GetOrCreateSlot(i)
                if not b then EUI_Bags._poolShort = true; return false end
                b:GetParent():Hide()
                if t0 and debugprofilestop() - t0 > msBudget then
                    EUI_Bags._poolShort = true
                    return false
                end
            end
        end
    end
    return true
end

local function CursorItem()
    local cursorType, itemID = GetCursorInfo()
    if cursorType == "item" then return itemID end
end

-- The grey click hints under an equipped bag's slot tooltip
function ns.BagSlotHints()
    return "\n|cff999999" .. EllesmereUI.L("Right-click: Empty Bag or Unequip") .. "\n" .. EllesmereUI.L("Left-click or drag: pick up the bag") .. "|r"
end

function ns.CursorHoldsBag()
    local itemID = CursorItem()
    local equipLoc = itemID and select(4, C_Item.GetItemInfoInstant(itemID))
    return equipLoc == "INVTYPE_BAG" or equipLoc == "INVTYPE_QUIVER"
end

-- The container of the bag on the cursor (an equipped bag or a WoW Forever bank bag), else nil
function ns.CursorBagContainer()
    if not ns.CursorHoldsBag() then return nil end
    local loc = C_Cursor.GetCursorItem()
    if not loc then
        -- no cursor location: the equipped bag whose slot the pickup locked
        local id = CursorItem()
        for bag = 1, 5 do
            local inv = C_Container.ContainerIDToInventoryID(bag)
            if IsInventoryItemLocked(inv) and GetInventoryItemID("player", inv) == id then return bag end
        end
        return nil
    end
    if loc.IsEquipmentSlot and loc:IsEquipmentSlot() then
        local inv = loc:GetEquipmentSlot()
        for bag = 1, 5 do
            if C_Container.ContainerIDToInventoryID(bag) == inv then return bag end
        end
    elseif loc:IsBagAndSlot() then
        local b, s = loc:GetBagAndSlot()
        local tabs = Enum.BagIndex.Characterbanktab
        if tabs and b == tabs then return Enum.BagIndex.CharacterBankTab_1 + s - 1 end
    end
end

local BAG_TARGETS, BAG_UNEQUIP_TARGETS = { 0, 1, 2, 3, 4, 5 }, { 0, 1, 2, 3, 4 }
local function BagMenuContext(bagID)
    return {
        key = "bags", bag = bagID, targets = BAG_TARGETS, unequipTargets = BAG_UNEQUIP_TARGETS,
        pickupBag = function() PickupBagFromSlot(C_Container.ContainerIDToInventoryID(bagID)) end,
    }
end
for bag = 1, 5 do ns.Mover.SetBagContext(bag, function() return BagMenuContext(bag) end) end

-- The empty live slot under the cursor in win: bag, slot
local function UnderCursor(f)
    local rawCx, rawCy = GetCursorPosition()
    local es = f:GetEffectiveScale()
    local cx, cy = rawCx / es, rawCy / es
    local l, b, w, h = f:GetRect()
    return l and b and cx >= l and cx <= l + w and cy >= b and cy <= b + h
end

local function EmptySlotUnderCursor(win)
    for _, pool in ipairs({ win.pools.slots, win.pools.rows or {} }) do
        for _, btn in pairs(pool) do
            if not btn._display and btn:IsVisible() and UnderCursor(btn) then
                local bag, slot = btn:GetParent():GetID(), btn:GetID()
                if slot > 0 and not C_Container.GetContainerItemInfo(bag, slot) then return bag, slot end
                return nil
            end
        end
    end
end

-- the category of the assign "+" cell under the cursor in win, else nil
local function AssignCellUnderCursor(win)
    local pool = win.pools.assignOverlays
    for i = 1, pool and pool.used or 0 do
        local ov = pool[i]
        if ov and ov._assignCatKey and ov:IsVisible() and UnderCursor(ov) then return ov._assignCatKey end
    end
end

-- While a bag that can move is on the cursor, a layer over win's items takes the drop: on an empty slot, else the first free one
function ns.SyncBagDropLayer(win)
    local f = win.frame
    local sf = f and f._scrollFrame
    local on = sf and win.bagDropTargets and f:IsVisible() and win.source:Live() and ns.CursorBagContext() ~= nil
    local layer = f and f._bagDropLayer
    if not on then
        if layer then layer:Hide() end
        return
    end
    if not layer then
        layer = ns.CreateFrame("Frame", nil, f)
        layer:EnableMouse(true)
        layer:EnableMouseWheel(true)
        layer:SetScript("OnMouseWheel", function(_, delta)
            local wheel = sf:GetScript("OnMouseWheel")
            if wheel then wheel(sf, delta) end
        end)
        local function Drop()
            local targets = win.bagDropTargets()
            if not targets then return end
            local pin = f._pinOverlayBtn
            if pin and pin:IsVisible() and UnderCursor(pin) then ns.InWindow(win, ns.PinCursorItem); return end
            local catKey = AssignCellUnderCursor(win)
            if catKey then ns.InWindow(win, ns.AssignCursorItem, catKey); return end
            ns.DropCursorBag(targets, EmptySlotUnderCursor(win))
        end
        layer:SetScript("OnReceiveDrag", Drop)
        layer:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then Drop() end end)
        f._bagDropLayer = layer
    end
    layer:SetFrameLevel(f:GetFrameLevel() + 50)
    layer:ClearAllPoints()
    layer:SetAllPoints(sf)
    layer:Show()
end

-- The cursor item into bagID's first free slot; false when the cursor holds no item.
function ns.PutCursorItemInBag(bagID)
    if not CursorItem() then return false end
    local n = C_Container.GetContainerNumSlots(bagID)
    for slot = 1, n do
        if not C_Container.GetContainerItemInfo(bagID, slot) then
            C_Container.PickupContainerItem(bagID, slot)
            return true
        end
    end
    if n > 0 and UIErrorsFrame and ERR_BAG_FULL then UIErrorsFrame:AddMessage(ERR_BAG_FULL, 1, 0.1, 0.1) end
    return n > 0
end

local function GetOrCreateBagSlot(idx)
    if bagSlots[idx] then return bagSlots[idx] end
    local slotParent = ns.CreateFrame("Frame", nil, EUI_BagsWindow)
    ns.SizeSlot(slotParent)
    local btn = ns.CreateFrame("Button", nil, slotParent)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn.icon = btn:CreateTexture(nil, "ARTWORK")
    local z = 0.08
    btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    btn.icon:SetAllPoints(btn)
    btn.Count = btn:CreateFontString(nil, "OVERLAY")
    EllesmereUI.ApplyIconTextFont(btn.Count, GetFont(), W:Cfg("bagCountFontSize") or 11, "bags")
    btn.Count:SetPoint("BOTTOMRIGHT", -2, 2)
    btn.Count:SetTextColor(1, 1, 1)
    CreateInsetBorder(btn, true)
    SetInsetBorderColor(btn, 0.25, 0.25, 0.25, 1)

    local function TrySwapBag(self, button)
        if not W.source:Live() then return end
        local bagID = self:GetID()
        local equipped = bagID ~= 0 and C_Container.GetContainerNumSlots(bagID) > 0
        if button and equipped and not GetCursorInfo() then
            if button == "RightButton" then
                ns.OpenBagSlotMenu(self, BagMenuContext(bagID))
            elseif InCombatLockdown() then
                if UIErrorsFrame and ERR_NOT_IN_COMBAT then UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1) end
            else
                PickupBagFromSlot(C_Container.ContainerIDToInventoryID(bagID))
            end
            return
        end
        -- An empty bag slot leaves the item to the game, which says it does not go there
        if bagID ~= 0 and (ns.CursorHoldsBag() or (CursorItem() and C_Container.GetContainerNumSlots(bagID) == 0)) then
            if not InCombatLockdown() then
                PutItemInBag(C_Container.ContainerIDToInventoryID(bagID))
            elseif UIErrorsFrame and ERR_NOT_IN_COMBAT then
                UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
            end
            return
        end
        ns.PutCursorItemInBag(bagID)
    end
    btn:SetScript("OnReceiveDrag", ns.WinScript(function(self) TrySwapBag(self) end))
    btn:HookScript("OnClick", ns.WinScript(TrySwapBag))
    -- Drag an equipped bag out of its slot (drop it on another slot to swap)
    btn:SetScript("OnDragStart", ns.WinScript(function(self)
        if InCombatLockdown() then return end
        local bagID = self:GetID()
        if bagID == 0 then return end  -- the backpack can't be moved
        PickupBagFromSlot(C_Container.ContainerIDToInventoryID(bagID))
    end))

    -- Tooltip: bag name + used/total slots (computed live on hover)
    btn:SetScript("OnEnter", ns.WinScript(function(self)
        SetInsetBorderColor(self, 1, 1, 1, 1)
        local bagIdx = self:GetID()
        local bName
        if bagIdx == 0 then
            bName = EllesmereUI.L("Backpack")
        else
            local bLink = GetInventoryItemLink("player", C_Container.ContainerIDToInventoryID(bagIdx))
            bName = bLink and GetItemInfo(bLink) or EUI.Lf("Bag %1$d", bagIdx)
        end
        local bTotal = C_Container.GetContainerNumSlots(bagIdx)
        local bFree = C_Container.GetContainerNumFreeSlots(bagIdx)
        local tip = bName
        if bTotal > 0 then tip = tip .. "  (" .. (bTotal - bFree) .. "/" .. bTotal .. ")" end
        if bagIdx ~= 0 and bTotal > 0 and W.source:Live() then tip = tip .. ns.BagSlotHints() end
        EUI.ShowWidgetTooltip(self, tip)
    end))
    btn:SetScript("OnLeave", ns.WinScript(function(self)
        SetInsetBorderColor(self, self._bdrR, self._bdrG, self._bdrB, 1)
        EUI.HideWidgetTooltip()
    end))

    bagSlots[idx] = btn
    return btn
end

-------------------------------------------------------------------------------
--  Fast font size update (options sliders): no full RefreshInventory
-------------------------------------------------------------------------------
local function RefreshTextSizes()
    local fontPath = GetFont()
    local countSize = W:Cfg("bagCountFontSize") or 11
    local ilvlSize = W:Cfg("itemlevelFontSize") or 12
    local bindTypeSize = W:Cfg("bagBindTypeFontSize") or 11
    for _, btn in pairs(itemSlots) do
        if btn.Count then EllesmereUI.ApplyIconTextFont(btn.Count, fontPath, countSize, "bags") end
        if btn.ItemLevelText then btn.ItemLevelText:SetFont(fontPath, ilvlSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.KeystoneText then btn.KeystoneText:SetFont(fontPath, countSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.KeystoneDungeonText then btn.KeystoneDungeonText:SetFont(fontPath, math.max(countSize - 2, 7), (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.BindTypeText then btn.BindTypeText:SetFont(fontPath, bindTypeSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
        if btn.SetNameText then btn.SetNameText:SetFont(fontPath, W:Cfg("bagSetNameFontSize") or 9, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG") end
    end
end
EUI_Bags.RefreshTextSizes = RefreshTextSizes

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
    local Rules = ns.Rules
    local searchRule, searchRuleFor, searchCtx = nil, false, {}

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
            ns.Hold.ReleaseAll()
        end
        if EUI_Bags:IsVisible() then ns.Hold.events.bags = true; EUI_Bags:RefreshInventory() end
        if bank and bank:IsVisible() then ns.Hold.events.bank = true end
        ns.RefreshOpenBank()
    end

    -- Plain searches stay the game's: only field syntax, once a rule category exists
    local function CompileSearch(text)
        local CM = _G.EUI_CategoryManager
        if not (CM and CM._hasRuleCats and text and text:find("[:<>]")) then return nil end
        local ok, rule = pcall(Rules.Compile, text)
        return ok and rule or nil
    end

    local repaintQueued = false
    local function QueueSearchRepaint()
        if repaintQueued then return end
        repaintQueued = true
        C_Timer.After(0, function()
            repaintQueued = false
            if searchWatch then OnSearchUpdate(searchWatch) end
        end)
    end

    -- Recompiled when the first rule category appears or the last one goes
    local function CurrentSearchRule()
        local CM = _G.EUI_CategoryManager
        local has = CM ~= nil and CM._hasRuleCats == true
        if has ~= searchRuleFor then
            searchRuleFor = has
            local before = searchRule
            searchRule = not EUI_Bags._bindKeyword and CompileSearch(EUI_Bags._appliedSearch) or nil
            if searchRule ~= before then
                holdSearch = nil
                QueueSearchRepaint()
            end
        end
        return searchRule
    end

    -- The game's item search is client-wide and has no getter, so this is its
    -- one writer and keeps the text it last applied: a search box asking for
    -- that same text has nothing to change or repaint.
    function EUI_Bags.SetSearchText(text)
        EUI_Bags._bindKeyword = ParseBindQuery(text)
        local CM = _G.EUI_CategoryManager
        searchRuleFor = CM ~= nil and CM._hasRuleCats == true
        searchRule = not EUI_Bags._bindKeyword and CompileSearch(text) or nil
        EUI_Bags._appliedSearch = text
        if not searchWatch then
            searchWatch = ns.CreateFrame("Frame")
            -- OnSearchUpdate repaints both windows from the bags' side, whichever window searched first
            searchWatch._win = ns.Windows.bags
            searchWatch:SetScript("OnEvent", ns.WinScript(OnSearchUpdate))
        end
        searchWatch:RegisterEvent("INVENTORY_SEARCH_UPDATE")
        C_Container.SetItemSearch(text)
    end

    -- The rule a search box text compiles to, when it is not a bind expression
    ns.SearchRule = CurrentSearchRule
    ns.OnRuleCatsToggled = CurrentSearchRule

    Rules.OnChanged(function(reason)
        if not (CurrentSearchRule() and ns.RulesRepaintWanted(reason)) then return end
        if InCombatLockdown() then
            ns.CombatQueue.Defer("bagsSearchRepaint", QueueSearchRepaint)
        else
            QueueSearchRepaint()
        end
    end)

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
                C_Timer.After(wait, ns.WinLater(flush))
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
                    C_Timer.After(SEARCH_DEBOUNCE, ns.WinLater(flush))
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
        local q = W.spec.bindKeyword
        if q then q = q() else q = EUI_Bags._bindKeyword end
        if not info then return end
        if not q then
            local rule = info.isFiltered and CurrentSearchRule()
            if rule then
                Rules.Context(searchCtx, info.hyperlink, info.itemID, bag, slot, info.quality, nil, info)
                info.isFiltered = Rules.SearchFiltered(rule, searchCtx, true)
            end
            return
        end
        local match = false
        loc:SetBagAndSlot(bag, slot)
        if C_Item.DoesItemExist(loc) then
            curLink, curBound = info.hyperlink, info.isBound
            curBindType = curLink and select(14, GetItemInfo(curLink))
            curIsAccount = curBindType == Enum.ItemBind.ToWoWAccount or curBindType == Enum.ItemBind.ToBnetAccount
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
    if W:Cfg("bagQualityBorder") ~= false then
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
-- painted slot in the bags and the bank, grid slots and List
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
    -- painters may act on data.bag/slot, which on a display button are another character's
    if btn._display then return end
    local fns = _G.EUI_Bags.itemOverlayIcons
    if next(fns) == nil then return end
    for _, fn in pairs(fns) do
        securecallfunction(fn, btn, data)
    end
end

I._itemDragFrame, I.GetOrCreateBagSlot = _itemDragFrame, GetOrCreateBagSlot
I.broken = false
