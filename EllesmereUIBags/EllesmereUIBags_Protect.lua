if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Protect.lua
--  Protected Items (both clients): an item you protect is never sold or
--  destroyed. Auto Sell Junk and Sell Junk leave it, WoW Forever's Junk Items window never lists
--  it (through EUI_Bags.IsItemProtected); while a merchant, the Auction House, the
--  Scrapper, the Item Interaction window (the Catalyst), a trade or the mail's
--  Send tab is open, or Disenchant awaits its target, a click on it in the bags
--  does nothing; deleting it is called off (DELETE_ITEM_CONFIRM: the cursor is
--  cleared, and Blizzard's dialog hides itself once the cursor is empty; under
--  the gamepad UI the dialog stays up and may delete by the item's GUID, so the
--  chat line says to choose No) and Quick Actions never offers to disenchant it. The game's own Sell All Junk button
--  (MerchantFrame) sells every grey on the server and cannot be changed
--  without taint: when its confirmation opens, the protected greys it would
--  sell are named in the chat (EventRegistry, while something is protected).
--  Protection goes by item ID (every copy), account-wide, in
--  EllesmereUIDB.bagProtectedItems. Item Protection (the Bags page's Features, off
--  by default) switches the whole feature, as Junk Marker does the Junk
--  Marker: off, the list is kept for later and nothing reads it. On, the icon
--  toggles a mode where a click protects or frees an item; Ctrl-right-click
--  does the same outside the mode, freeing only once confirmed. A protected
--  item carries a lock. A category's Protect Its Items (profile
--  bagCategoryProtect) protects what the slot's window files into it.
--
--  Taint: one plain button of our own goes over the hovered slot (in the
--  mode, while Ctrl is held, or on a protected item a click would lose) and
--  takes its clicks, out of combat only. Slots only get OnEnter / OnLeave
--  hooks; marks live on btn._textOverlay. The delete guard only reads the
--  cursor and calls ClearCursor.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local EUI_Bags
ns._bagsInternals.OnSetWindow(function(v) EUI_Bags = v.frame end)

local EUI = EllesmereUI
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

local FIRST_BAG, LAST_BAG = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag  -- not the bank
local POOR = Enum.ItemQuality.Poor
local DISENCHANT = 13262
-- The lock: WoW Forever's own locked bank slot padlock (atlas
-- bankslot-icon-lock-c60, Forever client build 1.60.1.71309) where the client
-- has it, else the quest-sharing padlock both clients' action buttons use.
-- MARK is the part of the Forever art an item shows: the padlock, widened to
-- the 15:17 of the item's quarter so it is not stretched. Resolved once.
local LOCK_W, LOCK_H, TIP = 15, 15, ":16:16"
local MARK_L, MARK_R, MARK_T, MARK_B = 0.123, 0.877, 0.056, 0.907
local lockAtlas, lockCrop
local function Lock()
    if not lockAtlas then
        if C_Texture.GetAtlasInfo("bankslot-icon-lock-c60") then
            lockAtlas, lockCrop = "bankslot-icon-lock-c60", true
        else
            lockAtlas, lockCrop = "QuestSharing-Padlock", false
        end
    end
    return lockAtlas, lockCrop
end

local enabled     -- the Protect Icon is on (true or nil)
local active      -- the mode is on (true or nil)
local painting    -- the painter is registered (true or nil)
local hovered     -- the bag slot under the mouse
local catcher     -- our click catcher, built on its first use
local events      -- Ctrl, targeting and combat watch, each registered only while needed
local delWatch    -- DELETE_ITEM_CONFIRM, registered while something is protected
local junkWatch   -- the Sell All Junk callback is registered (true or nil)
local hideHooked, tipHooked
local slots  = setmetatable({}, { __mode = "k" })  -- slot button -> { bag, slot }
local marks  = setmetatable({}, { __mode = "k" })  -- slot button -> lock texture
local hooked = setmetatable({}, { __mode = "k" })
local SetActive, StopHover, Place, SyncPainter  -- defined below

-- The whole feature is on (Protected Items on the Bags page).
local function On() return BP().bagShowProtectIcon == true end

-- The list, while the feature is on.
local function List()
    return On() and EllesmereUIDB and EllesmereUIDB.bagProtectedItems or nil
end

-- Protect Its Items: category key -> true, while the feature is on.
local function CatList()
    local m = On() and BP().bagCategoryProtect
    return m and next(m) ~= nil and m or nil
end

local function Any() return List() ~= nil or CatList() ~= nil end

local WIN_KEYS = { "bags", "bank" }

local setGearKey, setGearRev = nil, false
-- An equipment set's own category follows Item Set Gear's switch.
local function CatKey(cat)
    if not (cat and cat.isEquipSet) then return cat and cat._defaultName end
    local CM = EUI_CategoryManager
    if setGearRev ~= CM._rev then
        setGearKey, setGearRev = nil, CM._rev
        for _, c in ipairs(CM:GetCategories()) do
            if c.isSetGear and not c.isEquipSet then setGearKey = c._defaultName; break end
        end
    end
    return setGearKey
end

local function CatIndexProtects(m, ci)
    local CM = EUI_CategoryManager
    local key = ci and CatKey(CM:GetCategories()[ci])
    return key ~= nil and key ~= CM.JUNK_KEY and m[key] == true
end

-- A window's slot cache, while it is from a live refresh of today's category list
local function LivePools(win)
    return win and win.source and win.source:Live() and win.slotCatRev == EUI_CategoryManager._rev and win.pools or nil
end

local sweeping  -- inside ns.ProtectSweep: bag slots are classified live
local function LiveIndex(bag, slot, itemID)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not (info and info.itemID == itemID and info.hyperlink) then return nil end
    return EUI_CategoryManager:ClassifyItem(info.hyperlink, itemID, bag, slot, info.quality, nil, info)
end
local function ClassifyIn(win, bag, slot, itemID)
    local CM, idx = EUI_CategoryManager, nil
    ns.InWindow(win, CM.PassIn, CM, win, function() idx = LiveIndex(bag, slot, itemID) end)
    return idx
end

-- The window filed itemID before its data loaded and has not refiled it yet
local function FiledBlind(win, itemID)
    return (win.dataPending and win.dataPending[itemID]) or (win.dataRefile and win.dataAnswered and win.dataAnswered[itemID])
end

-- Where the slot's window files it: its fresh cache, else the live slot classified now.
local function SlotCategory(bag, slot, itemID)
    local isBag = bag >= FIRST_BAG and bag <= LAST_BAG
    if sweeping and isBag then return LiveIndex(bag, slot, itemID) end
    local k = bag * 1000 + slot
    for _, wk in ipairs(WIN_KEYS) do
        local win = ns.Windows[wk]
        local pools = LivePools(win)
        if pools and pools.slotItemIDs[k] == itemID and not FiledBlind(win, itemID) then return pools.slotCategories[k] end
    end
    local win = ns.Windows[isBag and "bags" or "bank"]
    return win and ClassifyIn(win, bag, slot, itemID)
end

-- Runs fn with one classify pass for its bag slot lookups, unless the open bags keep their cache current.
function ns.ClassifySweep(fn)
    local bags = ns.Windows.bags
    if sweeping or not bags or (bags.frame:IsVisible() and LivePools(bags)) then return fn() end
    local CM = EUI_CategoryManager
    ns.InWindow(bags, CM.PassIn, CM, bags, function()
        sweeping = true
        local ok, err = pcall(fn)
        sweeping = nil
        if not ok then error(err, 0) end
    end)
end

function ns.ProtectSweep(fn)
    if not CatList() then return fn() end
    return ns.ClassifySweep(fn)
end

-- The key of the category the bags file a bag slot's item in (an equipment set's: Item Set Gear's)
function ns.SlotCategoryKey(bag, slot, itemID)
    local ci = itemID and SlotCategory(bag, slot, itemID)
    return ci and CatKey(EUI_CategoryManager:GetCategories()[ci]) or nil
end

-- Without bag and slot only the item's own protection counts: the Junk sort must not see categories.
function ns.IsItemProtected(itemID, bag, slot)
    if itemID == nil then return false end
    local t = List()
    if t and t[itemID] == true then return true end
    local m = bag and slot and CatList()
    return m and CatIndexProtects(m, SlotCategory(bag, slot, itemID)) or false
end

-- By item ID alone: protected itself, or in any slot a protected category holds.
function ns.IsItemIDProtected(itemID)
    if ns.IsItemProtected(itemID) then return true end
    local m = itemID and CatList()
    if not m then return false end
    for _, wk in ipairs(WIN_KEYS) do
        local pools = LivePools(ns.Windows[wk])
        if pools then
            local cats = pools.slotCategories
            for k, id in pairs(pools.slotItemIDs) do
                if id == itemID and CatIndexProtects(m, cats[k]) then return true end
            end
        end
    end
    return false
end

local function Protected(itemID, bag, slot)
    if bag and slot then return ns.IsItemProtected(itemID, bag, slot) end
    return ns.IsItemIDProtected(itemID)
end
-- For WoW Forever's Junk Items window (EllesmereUIForeverEssentials).
EUI_Bags.IsItemProtected = Protected
EUI_Bags.ProtectSweep = ns.ProtectSweep

function ns.CanProtectCategory(cat)
    return On() and cat ~= nil and not (cat.isVirtual or cat.isPinned or cat.isRecent or cat.isEquipSet)
        and cat._defaultName ~= EUI_CategoryManager.JUNK_KEY
end

function ns.ProtectCategoryTip()
    return EllesmereUI.L("Every item in this category counts as protected: never sold, destroyed, traded or mailed. Greys stay in Junk, unprotected.")
end

function ns.CategoryProtects(key)
    local m = BP().bagCategoryProtect
    return key ~= nil and m ~= nil and m[key] == true
end

local function Shown(f) return f ~= nil and f:IsShown() end

-- What a plain click on a protected item would do to it here, or nil. Bags
-- tracks the merchant and the Auction House itself; their frames can show a
-- moment later.
local function Threat()
    local I = ns._bagsInternals
    local open = I and I._openItemPanels
    if (open and (open.merchant or open.auction)) or Shown(MerchantFrame) or Shown(AuctionHouseFrame) then
        return "sold"
    end
    if Shown(ScrappingMachineFrame) then return "scrapped" end
    -- Retail: a right-click puts the item into the Catalyst's slot.
    if Shown(ItemInteractionFrame) then return "converted" end
    if Shown(TradeFrame) then return "traded" end
    if Shown(SendMailFrame) then return "mailed" end
    if SpellIsTargeting() and C_Spell.IsCurrentSpell(DISENCHANT) then
        return "disenchanted"
    end
end

local function Say(msg)
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " .. msg)
end

-- A slot's quality: the container's, else the item's own (nil while neither
-- has loaded).
local function Quality(info)
    local q = info.quality
    if q == nil then q = C_Item.GetItemQualityByID(info.itemID) end
    return q
end

-- The protected greys in the bags, one link per item.
local function ProtectedJunk()
    local links, seen = {}, {}
    ns.ProtectSweep(function()
        for bag = FIRST_BAG, LAST_BAG do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local id = info and info.itemID
                if id and not seen[id] and Quality(info) == POOR and ns.IsItemProtected(id, bag, slot) then
                    seen[id] = true
                    links[#links + 1] = info.hyperlink
                end
            end
        end
    end)
    return links
end

-- For Auto Sell Junk (EllesmereUIQoL): Blizzard's sweep sells every grey, a
-- protected one too, so it asks first. A protected item whose quality has not
-- loaded counts too: the sweep would sell it if it is grey. So does an item on
-- Junk's Blacklist (the customization panel), which the bags keep too.
function EUI_Bags:HasProtectedJunk()
    local CM = _G.EUI_CategoryManager
    local blk = BP().bagCategoryBlock
    blk = blk and CM and blk[CM.JUNK_KEY]
    local any = Any()
    if not (any or blk) then return false end
    local found = false
    ns.ProtectSweep(function()
        for bag = FIRST_BAG, LAST_BAG do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local id = info and info.itemID
                local q = id and Quality(info)
                if id and (q == nil or q == POOR) and (blk and blk[id] or any and ns.IsItemProtected(id, bag, slot)) then
                    found = true
                    return
                end
            end
        end
    end)
    return found
end

-- The game's Sell All Junk button: its confirmation is open.
local function OnSellAllJunkClicked()
    if not Any() then return end
    local links = ProtectedJunk()
    if #links == 0 then return end
    Say(EllesmereUI.Lf("%1$s also sells your protected items: %2$s. Cancel to keep them.",
        SELL_ALL_JUNK_ITEMS, table.concat(links, ", ")))
end

local function Refresh()
    local bags = ns.Windows.bags.frame
    if bags:IsShown() then bags:RefreshInventory() end
    ns.RefreshOpenBank()
    -- A protected grey is no longer junk: WoW Forever's Junk Items window too.
    EUI_CategoryManager:OnJunkChanged()
end

local function SetProtected(itemID, on)
    local db = EllesmereUIDB
    if on then
        db.bagProtectedItems = db.bagProtectedItems or {}
        db.bagProtectedItems[itemID] = true
    elseif db.bagProtectedItems then
        db.bagProtectedItems[itemID] = nil
        if not next(db.bagProtectedItems) then db.bagProtectedItems = nil end
    end
    SyncPainter()
    Refresh()
end

function ns.SetCategoryProtects(key, on)
    local p = BP()
    if key == nil or p == _emptyP then return end
    local m = p.bagCategoryProtect
    if on then
        if not m then m = {}; p.bagCategoryProtect = m end
        m[key] = true
    elseif m then
        m[key] = nil
        if next(m) == nil then p.bagCategoryProtect = nil end
    end
    SyncPainter()
    Refresh()
end

local function ConfirmFree(itemID, link)
    EUI:ShowConfirmPopup({
        title       = "Item Protection",
        message     = EllesmereUI.Lf("Stop protecting %s? It can be sold or destroyed again.", link or ""),
        confirmText = "Stop Protecting",
        cancelText  = "Cancel",
        onConfirm   = ns.WinLater(function() SetProtected(itemID, false) end),
    })
end

-------------------------------------------------------------------------------
--  The tooltip line
-------------------------------------------------------------------------------
local function OnItemTooltip(tooltip, data)
    if not Any() then return end  -- nothing protected: this permanent hook costs nothing
    local id = data.id
    if not id or EUI.IsSecret(id) then return end
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if owner and owner == catcher then owner = catcher.owner end
    local s = owner and slots[owner]
    if not Protected(id, s and s.bag, s and s.slot) then return end
    local r, g, b = EUI.GetAccentColor()
    tooltip:AddLine("|A:" .. (Lock()) .. TIP .. "|a " .. EllesmereUI.L("Protected: never sold, destroyed, traded or mailed"), r, g, b)
end

-------------------------------------------------------------------------------
--  The click catcher
-------------------------------------------------------------------------------
local function ItemAt(btn)
    local s = btn and slots[btn]
    return s and C_Container.GetContainerItemInfo(s.bag, s.slot)
end

local function HideCatcher()
    if catcher and catcher.owner then
        if GameTooltip:IsOwned(catcher) then GameTooltip:Hide() end
        catcher:Hide()
        catcher:ClearAllPoints()
        catcher.owner = nil
    end
end

local function CatcherOnEnter(self)
    local s = self.owner and slots[self.owner]
    if not s then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetBagItem(s.bag, s.slot)
    local info = ItemAt(self.owner)
    local prot = info and ns.IsItemProtected(info.itemID)
    local hint
    if active then
        hint = prot and EllesmereUI.L("Click: stop protecting it.") or EllesmereUI.L("Click: protect it.")
    elseif enabled and IsControlKeyDown() then
        hint = prot and EllesmereUI.L("Ctrl-right-click: stop protecting it.") or EllesmereUI.L("Ctrl-right-click: protect it.")
    end
    if hint then
        local r, g, b = EUI.GetAccentColor()
        GameTooltip:AddLine(hint, r, g, b)
    end
    GameTooltip:Show()
end

local function CatcherOnLeave()
    GameTooltip:Hide()
    HideCatcher()
    if hovered and not hovered:IsMouseOver() then StopHover() end
end

local function CatcherOnClick(self, button)
    local info = ItemAt(self.owner)
    if not (info and info.itemID) then return HideCatcher() end
    local id, prot = info.itemID, ns.IsItemProtected(info.itemID)
    local ctrl = not active and enabled and IsControlKeyDown()
    local s = slots[self.owner]
    if ctrl and button ~= "RightButton" then
        -- Ctrl-click's own action (the Dressing Room)
        HandleModifiedItemClick(info.hyperlink, s and ItemLocation:CreateFromBagAndSlot(s.bag, s.slot))
    elseif active then
        SetProtected(id, not prot)
    elseif ctrl then
        if prot then
            ConfirmFree(id, info.hyperlink)
        else
            SetProtected(id, true)
        end
    elseif prot or (s and ns.IsItemProtected(id, s.bag, s.slot)) then
        local threat, link = Threat(), info.hyperlink or ""
        if threat == "disenchanted" then
            Say(EllesmereUI.Lf("%s is protected: it is not disenchanted.", link))
        elseif threat == "scrapped" then
            Say(EllesmereUI.Lf("%s is protected: it is not scrapped.", link))
        elseif threat == "converted" then
            Say(EllesmereUI.Lf("%s is protected: it is not converted.", link))
        elseif threat == "traded" then
            Say(EllesmereUI.Lf("%s is protected: it is not traded.", link))
        elseif threat == "mailed" then
            Say(EllesmereUI.Lf("%s is protected: it is not mailed.", link))
        else
            Say(EllesmereUI.Lf("%s is protected: it is not sold.", link))
        end
    end
    if self.owner and self:IsMouseOver() then CatcherOnEnter(self) end
end

local function BuildCatcher()
    catcher = ns.CreateFrame("Button", nil, UIParent)
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- Above the bag window: at the slot's own strata the slot keeps the mouse.
    catcher:SetFrameStrata("TOOLTIP")
    local hl = catcher:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    catcher:SetScript("OnEnter", ns.WinScript(CatcherOnEnter))
    catcher:SetScript("OnLeave", ns.WinScript(CatcherOnLeave))
    catcher:SetScript("OnClick", ns.WinScript(CatcherOnClick))
    catcher:Hide()
end

-- Whether the catcher belongs over this slot now.
local function Wants(btn)
    if not slots[btn] or InCombatLockdown() then return false end
    if active or (enabled and IsControlKeyDown()) then return true end
    if not Threat() then return false end
    local info, s = ItemAt(btn), slots[btn]
    return info ~= nil and ns.IsItemProtected(info.itemID, s.bag, s.slot)
end

function Place(btn)
    if not Wants(btn) then
        if catcher and catcher.owner == btn then HideCatcher() end
        return
    end
    if not catcher then BuildCatcher() end
    if catcher.owner ~= btn then
        catcher:ClearAllPoints()
        catcher:SetAllPoints(btn)
        catcher.owner = btn
    end
    catcher:Show()
    if catcher:IsMouseOver() then CatcherOnEnter(catcher) end
end

-------------------------------------------------------------------------------
--  Hover, Ctrl and combat
-------------------------------------------------------------------------------
local function OnEvent(_, event)
    if event == "MODIFIER_STATE_CHANGED" or event == "CURRENT_SPELL_CAST_CHANGED" then
        if not hovered then return end
        if hovered:IsMouseOver() or (catcher and catcher.owner == hovered) then
            Place(hovered)
        else
            StopHover()
        end
    else  -- PLAYER_REGEN_DISABLED fires before the lockdown
        SetActive(false)
        HideCatcher()
        StopHover()
    end
end

-- Combat is watched while the mode is on or a slot is hovered; Ctrl and
-- targeting (Disenchant cast with the mouse on a slot) only then.
local function SyncEvents()
    if not events then
        if not (active or hovered) then return end
        events = ns.CreateFrame("Frame")
        events:SetScript("OnEvent", ns.WinScript(OnEvent))
    end
    if active or hovered then
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
    else
        events:UnregisterEvent("PLAYER_REGEN_DISABLED")
    end
    if hovered and enabled then
        events:RegisterEvent("MODIFIER_STATE_CHANGED")
    else
        events:UnregisterEvent("MODIFIER_STATE_CHANGED")
    end
    if hovered and Any() then
        events:RegisterEvent("CURRENT_SPELL_CAST_CHANGED")
    else
        events:UnregisterEvent("CURRENT_SPELL_CAST_CHANGED")
    end
end

function StopHover()
    if not hovered then return end
    hovered = nil
    SyncEvents()
end

local function OnSlotEnter(btn)
    if not slots[btn] or InCombatLockdown() then return end
    hovered = btn
    SyncEvents()
    Place(btn)
end

local function OnSlotLeave(btn)
    -- The catcher over the slot takes the mouse: still on it.
    if hovered == btn and not (catcher and catcher.owner == btn) then StopHover() end
end

-------------------------------------------------------------------------------
--  The delete guard
-------------------------------------------------------------------------------
local function OnDeleteConfirm()
    local cursorType, id, link = GetCursorInfo()
    if cursorType ~= "item" then return end
    local loc, bag, slot = C_Cursor and C_Cursor.GetCursorItem and C_Cursor.GetCursorItem()
    if loc and loc.IsBagAndSlot and loc:IsBagAndSlot() then bag, slot = loc:GetBagAndSlot() end
    if not Protected(id, bag, slot) then return end
    -- Blizzard's dialog hides itself on its next update once the cursor is empty.
    ClearCursor()
    if InputUtil.IsGamepadUIEnabled() then
        -- The gamepad UI keeps the dialog up, and its Yes may delete by the
        -- item's GUID whatever the cursor holds: only its No keeps the item.
        Say(EllesmereUI.Lf("%1$s is protected: choose %2$s to keep it.", link, NO))
        return
    end
    Say(EllesmereUI.Lf("%s is protected: it is not destroyed.", link))
end

local function SyncDeleteWatch()
    local want = Any()
    if want and not delWatch then
        delWatch = ns.CreateFrame("Frame")
        delWatch:SetScript("OnEvent", ns.WinScript(OnDeleteConfirm))
    end
    if not delWatch then return end
    if want then
        delWatch:RegisterEvent("DELETE_ITEM_CONFIRM")
    else
        delWatch:UnregisterEvent("DELETE_ITEM_CONFIRM")
    end
    if want == (junkWatch or false) then return end
    junkWatch = want or nil
    if want then
        EventRegistry:RegisterCallback("MerchantFrame.SellAllJunkButtonClicked", ns.InBags(OnSellAllJunkClicked), delWatch)
    else
        EventRegistry:UnregisterCallback("MerchantFrame.SellAllJunkButtonClicked", delWatch)
    end
end

-------------------------------------------------------------------------------
--  The painter (EUI_Bags.RunItemOverlays), registered while the icon is on or
--  something is protected
-------------------------------------------------------------------------------
local function Paint(btn, data)
    local bag, info = data.bag, data.info
    local id = info and info.itemID
    if id and bag and bag >= FIRST_BAG and bag <= LAST_BAG then
        local s = slots[btn] or {}
        s.bag, s.slot = bag, data.slot
        slots[btn] = s
        if not hooked[btn] then
            hooked[btn] = true
            btn:HookScript("OnEnter", ns.WinScript(OnSlotEnter))
            btn:HookScript("OnLeave", ns.WinScript(OnSlotLeave))
        end
    else
        slots[btn] = nil
    end
    local m = marks[btn]
    local cats = id and CatList()
    if ns.IsItemProtected(id) or (cats and CatIndexProtects(cats, data.categoryIndex)) then
        if not m then
            local host = btn._textOverlay
            m = host:CreateTexture(nil, "OVERLAY", nil, 7)
            local atlas, crop = Lock()
            m:SetAtlas(atlas)
            if crop then
                local l, t, _, _, _, _, r, b = m:GetTexCoord()
                m:SetTexCoord(l + (r - l) * MARK_L, l + (r - l) * MARK_R,
                    t + (b - t) * MARK_T, t + (b - t) * MARK_B)
            end
            -- The item's bottom-left quarter, so it shrinks with a List row's icon.
            m:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 1, 1)
            m:SetPoint("TOPRIGHT", host, "CENTER", -2, 0)
            marks[btn] = m
        end
        m:Show()
    elseif m then
        m:Hide()
    end
    -- The item under the catcher changed: look again.
    if catcher and catcher.owner == btn and not InCombatLockdown() then
        HideCatcher()
        if btn:IsMouseOver() then OnSlotEnter(btn) end
    end
end

function SyncPainter()
    SyncDeleteWatch()
    local want = enabled or List() ~= nil
    if want and not tipHooked then
        tipHooked = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ns.InBags(OnItemTooltip))
    end
    if want == (painting or false) then return end
    painting = want or nil
    if want then
        if not hideHooked then
            hideHooked = true
            EUI_Bags:HookScript("OnHide", ns.WinScript(function()
                SetActive(false)
                HideCatcher()
                StopHover()
            end))
        end
        EUI_Bags.RegisterItemOverlayIcon("EUI_ProtectedItems", Paint)
        if EUI_Bags:IsShown() then EUI_Bags:RefreshInventory() end
    else
        EUI_Bags.UnregisterItemOverlayIcon("EUI_ProtectedItems")
        for btn in pairs(marks) do marks[btn]:Hide() end
        HideCatcher()
        StopHover()
        wipe(slots)
    end
end

-------------------------------------------------------------------------------
--  The mode and its header icon
-------------------------------------------------------------------------------
local function SyncIconLook()
    local b = EUI_Bags._protectBtn
    if not b then return end
    if active then
        b.icon:SetVertexColor(EUI.GetAccentColor())
    else
        b.icon:SetVertexColor(1, 1, 1)
    end
end

function SetActive(on)
    on = on and true or false
    if on == (active or false) or (on and InCombatLockdown()) then return end
    active = on or nil
    -- One mode at a time: Quick Actions' catcher would cover the same slots.
    if on and ns.QuickActionsModeOff then ns.QuickActionsModeOff() end
    HideCatcher()
    SyncEvents()
    SyncIconLook()
end

local function BuildIcon()
    local b = ns.CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(22, 22)
    b:SetAlpha(0.9)
    -- A round medallion like the coin and the brush beside it, built as the
    -- Keyring Icon is: the lock on a dark disc inside the bag slots' gold rim
    -- (bag-border), drawn 24 px as the coin is. The rim's ring sits 1 px up and
    -- left of its art's centre (a drop shadow fills the bottom right), so the
    -- disc and the lock are centred on the ring, not on the button.
    local disc = b:CreateTexture(nil, "BACKGROUND")
    disc:SetColorTexture(0.26, 0.23, 0.2)
    disc:SetSize(18, 18)
    disc:SetPoint("CENTER", -1, 1)
    local mask = b:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(disc)
    disc:AddMaskTexture(mask)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAtlas((Lock()))
    b.icon:SetSize(LOCK_W, LOCK_H)
    b.icon:SetPoint("CENTER", -1, 1)
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetAtlas("bag-border")
    rim:SetSize(24, 24)
    rim:SetPoint("CENTER")
    b:SetScript("OnEnter", ns.WinScript(function(self)
        self:SetAlpha(1)
        EUI.ShowWidgetTooltip(self, active and EllesmereUI.L("Leave Item Protection.")
            or EllesmereUI.L("Protects items from being sold, destroyed, traded or mailed by mistake: click items while this mode is on, or Ctrl-right-click them."))
    end))
    b:SetScript("OnLeave", ns.WinScript(function(self)
        self:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end))
    b:SetScript("OnClick", ns.WinScript(function()
        EUI.HideWidgetTooltip()
        -- An item on the cursor: protect or free that one.
        local cursorType, itemID = GetCursorInfo()
        if cursorType == "item" and itemID and not InCombatLockdown() then
            SetProtected(itemID, not ns.IsItemProtected(itemID))
            ClearCursor()
            return
        end
        SetActive(not active)
    end))
    -- A double-click is one press.
    b:SetScript("OnDoubleClick", ns.WinScript(function() end))
    EUI_Bags._protectBtn = b
end

-- Ends the mode (Quick Actions turning its own on).
function ns.ProtectModeOff() SetActive(false) end

-- Called by EUI_Bags:SyncHeaderIcons: places the icon left of prev while the
-- Protect Icon is on, and returns it then.
function ns.SyncProtectIcon(prev, gap)
    local on = On()
    if on ~= (enabled or false) then
        enabled = on or nil
        if not on then
            SetActive(false)
            HideCatcher()
        end
        SyncEvents()
    end
    SyncPainter()
    if on and not EUI_Bags._protectBtn then BuildIcon() end
    local b = EUI_Bags._protectBtn
    if not b then return nil end
    b:ClearAllPoints()
    b:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
    b:SetShown(on)
    return on and b or nil
end
