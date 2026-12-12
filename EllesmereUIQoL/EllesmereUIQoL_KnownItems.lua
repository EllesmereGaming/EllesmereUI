if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_KnownItems.lua
--  Opt-in tint for already-known items (recipes, mounts, toys, cosmetics, and
--  collected pets) in Blizzard's merchant, guild bank, and auction house
--  windows. Bags, bank, and skinned merchant views share the same toggle and
--  custom color via EllesmereUI_KnownItems.lua.
--
--  Zero cost while disabled: nothing is created, registered, or hooked until
--  first enable. Toggling off unregisters all events and restores colors
--  immediately without a reload. No fields are written onto Blizzard frames.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
if not EUI then return end

local PET_CAGE_ITEM_ID = 82800
local COLOR = EUI.KNOWN_ITEM_COLOR or {
    r = 0.05, g = 0.85, b = 0.65,
    dimR = 0.025, dimG = 0.425, dimB = 0.325,
}
local AH_HIGHLIGHT_ALPHA = 0.25

local WINDOW_EVENTS = {
    "ADDON_LOADED",
    "MERCHANT_SHOW",
    "MERCHANT_CLOSED",
    "GUILDBANKFRAME_OPENED",
    "GUILDBANKFRAME_CLOSED",
    "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED",
}

local enabled, built = false, false
local eventsFrame, itemWatcher
local watchingItems = false
local merchantSellHooked, merchantBuybackHooked = false, false
local guildHooked, auctionHooked = false, false

-- Weak tables keyed by Blizzard frames so we never write fields onto them.
local vendorTinted, guildTinted, ahTinted, ahHighlighted
local pendingVendorIDs, pendingGuildIDs, pendingAuctionIDs

local function ownedMarkerOn()
    local db = EllesmereUIDB
    return db and db.merchantMarkOwned == true and db.reskinMerchant ~= false or false
end

local function nativeMerchantParked()
    if EUI._Merchant_CustomGridPerPage and EUI._Merchant_CustomGridPerPage() then
        return true
    end
    local db = EllesmereUIDB
    return db and db.merchantShowAsList == true and db.reskinMerchant ~= false or false
end

local function isKnownHeirloom(itemID)
    return itemID and C_Heirloom and C_Heirloom.IsItemHeirloom
        and C_Heirloom.IsItemHeirloom(itemID)
        and C_Heirloom.PlayerHasHeirloom(itemID) or false
end

local function watchItem(bucket, itemID)
    if not (enabled and itemID and bucket) then return end
    bucket[itemID] = true
    if not watchingItems then
        watchingItems = true
        itemWatcher:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    end
end

local function stopWatchingIfEmpty()
    if not watchingItems then return end
    if not next(pendingVendorIDs) and not next(pendingGuildIDs) and not next(pendingAuctionIDs) then
        watchingItems = false
        itemWatcher:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
    end
end

function EUI._KnownItemsWatchMerchantID(itemID)
    if not enabled then return end
    watchItem(pendingVendorIDs, itemID)
end

-------------------------------------------------------------------------------
--  Merchant native page and buyback
-------------------------------------------------------------------------------
local function paintVendorSell()
    if not enabled or ownedMarkerOn() or nativeMerchantParked() then return end
    local f = _G.MerchantFrame
    if not f or not f:IsShown() or (f.selectedTab or 1) ~= 1 then return end
    local numItems = GetMerchantNumItems and GetMerchantNumItems() or 0
    local perPage = _G.MERCHANT_ITEMS_PER_PAGE or 10
    local page = f.page or 1
    for i = 1, perPage do
        local index = (page - 1) * perPage + i
        if index > numItems then break end
        local tile = _G["MerchantItem" .. i]
        local btn = (tile and tile.ItemButton) or _G["MerchantItem" .. i .. "ItemButton"]
        if btn and btn:IsVisible() and (not tile or tile:IsVisible()) then
            local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo(index)
            local usable = info and info.isUsable
            local available = info and info.numAvailable
            local link = GetMerchantItemLink and GetMerchantItemLink(index)
            local itemID = (GetMerchantItemID and GetMerchantItemID(index))
                or (link and C_Item.GetItemInfoInstant(link))
            if usable and itemID and not isKnownHeirloom(itemID) then
                if EUI.IsItemKnown(itemID, link) then
                    vendorTinted[btn] = index
                    if available == 0 then
                        SetItemButtonTextureVertexColor(btn, COLOR.dimR, COLOR.dimG, COLOR.dimB)
                    else
                        SetItemButtonTextureVertexColor(btn, COLOR.r, COLOR.g, COLOR.b)
                    end
                else
                    vendorTinted[btn] = nil
                    if not C_Item.IsItemDataCachedByID(itemID) then
                        watchItem(pendingVendorIDs, itemID)
                    end
                end
            else
                vendorTinted[btn] = nil
            end
        end
    end
end

local function paintVendorBuyback()
    if not enabled or nativeMerchantParked() then return end
    local f = _G.MerchantFrame
    if not f or not f:IsShown() or f.selectedTab ~= 2 then return end
    local numItems = GetNumBuybackItems and GetNumBuybackItems() or 0
    local perPage = _G.BUYBACK_ITEMS_PER_PAGE or 12
    for index = 1, perPage do
        if index > numItems then break end
        local tile = _G["MerchantItem" .. index]
        local btn = (tile and tile.ItemButton) or _G["MerchantItem" .. index .. "ItemButton"]
        if btn and btn:IsVisible() and (not tile or tile:IsVisible()) then
            local _, _, _, _, _, usable = GetBuybackItemInfo(index)
            local link = GetBuybackItemLink and GetBuybackItemLink(index)
            if usable and link then
                local itemID = C_Item.GetItemInfoInstant(link)
                if not isKnownHeirloom(itemID) then
                    if EUI.IsItemKnown(itemID, link) then
                        vendorTinted[btn] = -index
                        SetItemButtonTextureVertexColor(btn, COLOR.r, COLOR.g, COLOR.b)
                    else
                        vendorTinted[btn] = nil
                        if itemID and not C_Item.IsItemDataCachedByID(itemID) then
                            watchItem(pendingVendorIDs, itemID)
                        end
                    end
                else
                    vendorTinted[btn] = nil
                end
            else
                vendorTinted[btn] = nil
            end
        end
    end
end

local function restoreVendor()
    if not vendorTinted then return end
    local f = _G.MerchantFrame
    local shown = f and f:IsShown()
    local buyback = shown and f.selectedTab == 2
    for btn in pairs(vendorTinted) do
        local r, g, b = 1, 1, 1
        if shown and btn:IsVisible() then
            local index = btn.GetID and btn:GetID()
            if index and index > 0 then
                if buyback then
                    local _, _, _, _, _, usable = GetBuybackItemInfo(index)
                    if usable == false then r, g, b = 0.9, 0, 0 end
                else
                    local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo(index)
                    if info then
                        local itemID = GetMerchantItemID and GetMerchantItemID(index)
                        local heirloom = itemID and C_Heirloom and C_Heirloom.IsItemHeirloom
                            and C_Heirloom.IsItemHeirloom(itemID)
                        local knownHeirloom = heirloom and C_Heirloom.PlayerHasHeirloom(itemID)
                        local tintRed = not info.isPurchasable or (not info.isUsable and not heirloom)
                        if info.numAvailable == 0 or knownHeirloom then
                            if tintRed then r, g, b = 0.5, 0, 0 else r, g, b = 0.5, 0.5, 0.5 end
                        elseif tintRed then
                            r, g, b = 0.9, 0, 0
                        end
                    end
                end
            end
        end
        SetItemButtonTextureVertexColor(btn, r, g, b)
        vendorTinted[btn] = nil
    end
end

local function ensureMerchantHooks()
    if not merchantSellHooked and type(_G.MerchantFrame_UpdateMerchantInfo) == "function" then
        merchantSellHooked = true
        hooksecurefunc("MerchantFrame_UpdateMerchantInfo", paintVendorSell)
    end
    if not merchantBuybackHooked and type(_G.MerchantFrame_UpdateBuybackInfo) == "function" then
        merchantBuybackHooked = true
        hooksecurefunc("MerchantFrame_UpdateBuybackInfo", paintVendorBuyback)
    end
end

-------------------------------------------------------------------------------
--  Guild bank
-------------------------------------------------------------------------------
local function paintGuildBank(self)
    if not enabled then return end
    local frame = self or _G.GuildBankFrame
    if not frame or not frame:IsShown() or not frame.Columns then return end
    if frame.mode and frame.mode ~= "bank" then return end
    if not (GetCurrentGuildBankTab and GetGuildBankItemInfo and GetGuildBankItemLink) then return end
    local tab = GetCurrentGuildBankTab()
    local maxSlots = _G.MAX_GUILDBANK_SLOTS_PER_TAB or 98
    local perGroup = _G.NUM_SLOTS_PER_GUILDBANK_GROUP or 14
    for i = 1, maxSlots do
        local index = i % perGroup
        if index == 0 then index = perGroup end
        local column = math.ceil((i - 0.5) / perGroup)
        local columnFrame = frame.Columns[column]
        local button = columnFrame and columnFrame.Buttons and columnFrame.Buttons[index]
        if button and button:IsShown() then
            local texture, _, locked = GetGuildBankItemInfo(tab, i)
            if texture and not locked then
                local link = GetGuildBankItemLink(tab, i)
                if link and EUI.IsItemKnown(nil, link, i) then
                    guildTinted[button] = true
                    SetItemButtonTextureVertexColor(button, COLOR.r, COLOR.g, COLOR.b)
                else
                    guildTinted[button] = nil
                    SetItemButtonTextureVertexColor(button, 1, 1, 1)
                    if link then
                        local itemID = C_Item.GetItemInfoInstant(link)
                        if itemID and not C_Item.IsItemDataCachedByID(itemID) then
                            watchItem(pendingGuildIDs, itemID)
                        end
                    end
                end
            else
                guildTinted[button] = nil
            end
        end
    end
end

local function restoreGuildBank()
    if not guildTinted then return end
    for button in pairs(guildTinted) do
        SetItemButtonTextureVertexColor(button, 1, 1, 1)
        guildTinted[button] = nil
    end
end

local function hookGuildBank()
    if guildHooked then return end
    local frame = _G.GuildBankFrame
    if not frame or type(frame.Update) ~= "function" then return end
    guildHooked = true
    hooksecurefunc(frame, "Update", paintGuildBank)
end

-------------------------------------------------------------------------------
--  Auction house browse results
-------------------------------------------------------------------------------
local function clearAuctionRow(child)
    local cells = child and child.cells
    local button = cells and cells[2]
    local icon = button and (button.Icon or button.icon)
    local border = button and button.IconBorder
    local highlight = child and child.SelectedHighlight
    if highlight then
        highlight:SetVertexColor(1, 1, 1)
        if ahHighlighted[child] then
            ahHighlighted[child] = nil
            highlight:Hide()
            highlight:SetAlpha(1)
        end
    end
    if icon and icon.SetVertexColor then
        icon:SetVertexColor(1, 1, 1)
    end
    if border and border.SetVertexColor then
        border:SetVertexColor(1, 1, 1)
    end
    ahTinted[child] = nil
end

local function paintAuctionRow(child)
    local cells = child and child.cells
    local button = cells and cells[2]
    local key = button and button.rowData and button.rowData.itemKey
    if not (key and key.itemID) then return end

    local icon = button.Icon or button.icon
    local border = button.IconBorder
    local highlight = child.SelectedHighlight

    local known
    if key.itemID == PET_CAGE_ITEM_ID and key.battlePetSpeciesID then
        known = EUI.IsItemKnown(nil, "battlepet:" .. key.battlePetSpeciesID)
    else
        known = EUI.IsItemKnown(key.itemID)
        if not known and not C_Item.IsItemDataCachedByID(key.itemID) then
            watchItem(pendingAuctionIDs, key.itemID)
        end
    end

    if known then
        ahTinted[child] = true
        if highlight then
            ahHighlighted[child] = true
            highlight:Show()
            highlight:SetVertexColor(COLOR.r, COLOR.g, COLOR.b)
            highlight:SetAlpha(AH_HIGHLIGHT_ALPHA)
        end
        if icon and icon.SetVertexColor then
            icon:SetVertexColor(COLOR.r, COLOR.g, COLOR.b)
        end
        if border and border.SetVertexColor then
            border:SetVertexColor(COLOR.r, COLOR.g, COLOR.b)
        end
    else
        clearAuctionRow(child)
    end
end

local function paintAuctionBox(box)
    if not (enabled and box and box.ForEachFrame) then return end
    if box.HasView and not box:HasView() then return end
    box:ForEachFrame(paintAuctionRow)
end

local function restoreAuctionHouse()
    if not ahTinted then return end
    for child in pairs(ahTinted) do
        clearAuctionRow(child)
    end
    for child in pairs(ahHighlighted) do
        clearAuctionRow(child)
    end
end

local function getAuctionBrowseBox()
    local frame = _G.AuctionHouseFrame
    local list = frame and frame.BrowseResultsFrame and frame.BrowseResultsFrame.ItemList
    return list and list.ScrollBox
end

local function hookAuctionHouse()
    if auctionHooked then return end
    local box = getAuctionBrowseBox()
    if not (box and type(box.Update) == "function") then return end
    auctionHooked = true
    hooksecurefunc(box, "Update", paintAuctionBox)
end

-------------------------------------------------------------------------------
--  Repaint and lazy lifecycle
-------------------------------------------------------------------------------
local function repaintVendor()
    if EUI._Merchant_RefreshKnown then EUI._Merchant_RefreshKnown() end
    if not enabled then return end
    local f = _G.MerchantFrame
    if not f or not f:IsShown() then return end
    if f.selectedTab == 2 then
        paintVendorBuyback()
    else
        paintVendorSell()
    end
end

local function repaintAllVisible()
    if not enabled then return end
    repaintVendor()
    if _G.GuildBankFrame and _G.GuildBankFrame:IsShown() then
        paintGuildBank(_G.GuildBankFrame)
    end
    local box = getAuctionBrowseBox()
    if box and box:IsVisible() then
        paintAuctionBox(box)
    end
end

local function onItemInfoReceived(_, _, itemID, success)
    if not (enabled and itemID) then return end
    local hitVendor = pendingVendorIDs[itemID]
    local hitGuild = pendingGuildIDs[itemID]
    local hitAuction = pendingAuctionIDs[itemID]
    if not (hitVendor or hitGuild or hitAuction) then return end

    pendingVendorIDs[itemID] = nil
    pendingGuildIDs[itemID] = nil
    pendingAuctionIDs[itemID] = nil
    stopWatchingIfEmpty()

    if not success then return end
    if hitVendor then repaintVendor() end
    if hitGuild and _G.GuildBankFrame and _G.GuildBankFrame:IsShown() then
        paintGuildBank(_G.GuildBankFrame)
    end
    if hitAuction then
        local box = getAuctionBrowseBox()
        if box and box:IsVisible() then paintAuctionBox(box) end
    end
end

local function onWindowEvent(_, event, addon)
    if not enabled then return end
    if event == "MERCHANT_SHOW" or addon == "Blizzard_MerchantFrame" then
        ensureMerchantHooks()
        if event == "MERCHANT_SHOW" then repaintVendor() end
    elseif event == "MERCHANT_CLOSED" then
        wipe(pendingVendorIDs)
        stopWatchingIfEmpty()
    elseif event == "GUILDBANKFRAME_OPENED" or addon == "Blizzard_GuildBankUI" then
        hookGuildBank()
        if event == "GUILDBANKFRAME_OPENED" then paintGuildBank(_G.GuildBankFrame) end
    elseif event == "GUILDBANKFRAME_CLOSED" then
        wipe(pendingGuildIDs)
        stopWatchingIfEmpty()
    elseif event == "AUCTION_HOUSE_SHOW" or addon == "Blizzard_AuctionHouseUI" then
        hookAuctionHouse()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        wipe(pendingAuctionIDs)
        stopWatchingIfEmpty()
    end
end

local function Build()
    built = true
    vendorTinted = setmetatable({}, { __mode = "k" })
    guildTinted = setmetatable({}, { __mode = "k" })
    ahTinted = setmetatable({}, { __mode = "k" })
    ahHighlighted = setmetatable({}, { __mode = "k" })
    pendingVendorIDs = {}
    pendingGuildIDs = {}
    pendingAuctionIDs = {}

    itemWatcher = CreateFrame("Frame")
    itemWatcher:SetScript("OnEvent", onItemInfoReceived)

    eventsFrame = CreateFrame("Frame")
    eventsFrame:SetScript("OnEvent", onWindowEvent)

    if EUI.RegisterKnownItemsChanged then
        EUI.RegisterKnownItemsChanged(repaintAllVisible)
    end
end

function EUI._applyTintKnownItemsColor()
    if EUI.NotifyKnownItemsColorChanged then
        EUI.NotifyKnownItemsColorChanged()
    end
end

-- Shared entry point for login (when saved on), the options toggle, and reset.
function EUI._applyTintKnownItems()
    local on = (EllesmereUIDB and EllesmereUIDB.tintKnownItems) == true
    if EUI.SyncKnownItemsColor then EUI.SyncKnownItemsColor() end
    if on == enabled then
        if enabled then repaintAllVisible() end
        return
    end
    if on and not built then Build() end
    enabled = on
    if on then
        for i = 1, #WINDOW_EVENTS do
            eventsFrame:RegisterEvent(WINDOW_EVENTS[i])
        end
        ensureMerchantHooks()
        hookGuildBank()
        hookAuctionHouse()
        if EUI.SetKnownItemsActive then
            EUI.SetKnownItemsActive(true)
        else
            repaintAllVisible()
        end
    else
        if eventsFrame then
            for i = 1, #WINDOW_EVENTS do
                eventsFrame:UnregisterEvent(WINDOW_EVENTS[i])
            end
        end
        if watchingItems and itemWatcher then
            watchingItems = false
            itemWatcher:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
        end
        if pendingVendorIDs then wipe(pendingVendorIDs) end
        if pendingGuildIDs then wipe(pendingGuildIDs) end
        if pendingAuctionIDs then wipe(pendingAuctionIDs) end
        if EUI.SetKnownItemsActive then EUI.SetKnownItemsActive(false) end
        restoreVendor()
        restoreGuildBank()
        restoreAuctionHouse()
        if EUI._Merchant_RefreshKnown then EUI._Merchant_RefreshKnown() end
    end
end
