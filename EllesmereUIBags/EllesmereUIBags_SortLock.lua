if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_SortLock.lua
--  Lock Item Positions (both clients; an entry of Bag Top Bar Icons, off by
--  default, which switches the whole feature as the Protect Icon does): an
--  item locked in its bag slot stays there when you sort. A sort that moves
--  items (OneBag, MultiBag, a category view's stack merge and bag routing)
--  never moves an item from or onto a locked slot: the run sorts around it.
--  Blizzard's MultiBag sort cannot leave a slot alone, so while a lock holds
--  MultiBag runs EUI's own sort, which then also leaves the bags marked
--  Ignore Clean Up alone, as Blizzard's does.
--  The header icon (an anchor) toggles a mode where a click on an item locks
--  or frees it; Shift + middle-click does the same outside the mode. A locked
--  item carries an accent-colored wedge in its icon's top-right corner.
--  Locks are per character (EllesmereUI.CharData "bagSortLocks",
--  bag * 1000 + slot -> itemID). A lock holds while its slot holds that item,
--  and through a gear swap (an equipment set, Loadout Manager on a talent
--  change): while its item is worn the slot stays locked, and the gear the
--  swap left in it stands in for it, mark and all. Locked gear that is out of
--  its slot (its own item, taken off into another slot; the stand-in, moved
--  by hand) is moved back once a swap has settled, and before a sort. A lock
--  whose item has left any other way is dropped when a sort starts. Off, the
--  locks are kept for later and nothing reads them.
--
--  Taint: as Protected Items, one plain button of our own goes over the
--  hovered slot while the mode is on and takes its clicks, out of combat
--  only. Slots only get OnEnter / OnLeave hooks; marks live on
--  btn._textOverlay. Shift + middle-click is the slots' existing OnMouseUp
--  hook (ns.SlotMiddleClick): the middle button is not one the secure item
--  button is registered for.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end

local EUI = EllesmereUI
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

local FIRST_BAG, LAST_BAG = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag  -- not the bank
local ICON = "Interface\\AddOns\\EllesmereUIBags\\Media\\sort-lock.png"
ns.SORT_LOCK_ICON = ICON  -- the Top Bar Icons row

local active      -- the mode is on (true or nil)
local painting    -- the painter is registered (true or nil)
local hovered     -- the bag slot under the mouse, while the mode is on
local catcher     -- our click catcher, built on its first use
local events      -- the combat watch, registered only while the mode is on
local hideHooked
local slots  = setmetatable({}, { __mode = "k" })  -- slot button -> { bag, slot }
local marks  = setmetatable({}, { __mode = "k" })  -- slot button -> wedge texture
local hooked = setmetatable({}, { __mode = "k" })
local SetActive, StopHover  -- defined below

-- The whole feature is on (the Lock Item Positions entry of Top Bar Icons).
local function On() return BP().bagShowSortLockIcon == true end

-- This character's locks, or nil. create: a lock is about to be written; nil
-- then means the character's identity is not readable yet.
local function Locks(create)
    return EllesmereUI.CharData("bagSortLocks", create)
end

-- Worn: a gear swap has the item out of the bags.
local Worn = C_Item.IsEquippedItem

-- Slot key (bag * 1000 + slot) -> the gear a swap left in the slot while its
-- lock's item is worn: its stand-in. Not saved: it is noted again whenever
-- it is seen in the slot.
local standIn = {}

-- What the lock at key wants in its slot: its own item or, while that is
-- worn, its stand-in. here: the item now in the slot, noted as the stand-in
-- if it is gear. Nil: nothing stands in.
local function Wants(t, key, here)
    local id = t[key]
    if here == id or not Worn(id) then return id end
    if here and C_Item.IsEquippableItem(here) then standIn[key] = here end
    return standIn[key]
end

-- The lock on slot key covers item id sitting in it: it is what the lock
-- wants there.
local function Covers(t, key, id)
    return t[key] ~= nil and Wants(t, key, id) == id
end

-- Gear the lock at key wants (want) that sits in another slot: its bag, slot
-- and whether a move in flight holds it, or nil. Its own item came off there
-- (a gear swap does not always trade places); a stand-in was moved by hand.
-- Gear only: any other item out of its slot was moved by hand and its lock
-- ends. A copy its own lock holds in place is not it, nor one in a slot of
-- skip.
local function Stray(t, key, want, skip)
    if key % 1000 > C_Container.GetContainerNumSlots(math.floor(key / 1000))
       or not C_Item.IsEquippableItem(want) then
        return nil
    end
    for bag = FIRST_BAG, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local at = bag * 1000 + slot
            if t[at] ~= want and not (skip and skip[at]) then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID == want then return bag, slot, info.isLocked end
            end
        end
    end
end

-- The lock at key holds: its item id is in its slot, worn, or on its way
-- back to it (SortLockReturn).
local function Holds(t, key, id)
    local info = C_Container.GetContainerItemInfo(math.floor(key / 1000), key % 1000)
    return (info and info.itemID == id) or Worn(id) or Stray(t, key, id) ~= nil
end

-- The slots a sort leaves alone (bag * 1000 + slot -> true), or nil: the
-- feature off, or no lock that holds. prune: a sort is starting, so the locks
-- that do not hold are dropped.
function ns.SortLockedSlots(prune)
    if not On() then return nil end
    local t = Locks()
    if not t then return nil end
    local held
    for key, id in pairs(t) do
        if Holds(t, key, id) then
            held = held or {}
            held[key] = true
        elseif prune then
            t[key] = nil  -- clearing a field during pairs is allowed
        end
    end
    return held
end

-- Sends locked gear that is out of its slot back to it (each lock's own
-- item, or its stand-in while that is worn), trading places with whatever
-- sits there. Out of combat, with nothing on the cursor and no spell waiting
-- for a target (a pickup would cast it on the item). Returns how many moves
-- went out; one that has to wait (its slot is part of another move) goes out
-- on a later call.
function ns.SortLockReturn()
    if not On() or InCombatLockdown() or GetCursorInfo() or SpellIsTargeting() then return 0 end
    local t = Locks()
    if not t then return 0 end
    local used, moves = nil, 0
    for key in pairs(t) do
        local bag, slot = math.floor(key / 1000), key % 1000
        local here = C_Container.GetContainerItemInfo(bag, slot)
        local want = Wants(t, key, here and here.itemID)
        local away = want and not (here and (here.itemID == want or here.isLocked))
        if away and not (used and used[key]) then
            local fromBag, fromSlot, inFlight = Stray(t, key, want, used)
            if fromBag and not inFlight then
                C_Container.PickupContainerItem(fromBag, fromSlot)
                C_Container.PickupContainerItem(bag, slot)
                if CursorHasItem() then
                    ClearCursor()  -- refused: it goes back where it was
                else
                    used = used or {}
                    used[key], used[fromBag * 1000 + fromSlot] = true, true
                    moves = moves + 1
                end
            end
        end
    end
    return moves
end

-- MultiBag's own sort: every slot of a bag marked Ignore Clean Up joins held,
-- empty ones too (Blizzard's sort leaves those bags whole). Returns held.
function ns.SortLockAddIgnoredBags(held)
    for bag = FIRST_BAG, LAST_BAG do
        local ignored
        if bag == FIRST_BAG then
            ignored = C_Container.GetBackpackAutosortDisabled()
        else
            ignored = C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
        end
        if ignored then
            held = held or {}
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                held[bag * 1000 + slot] = true
            end
        end
    end
    return held
end

local function Refresh()
    if EUI_Bags:IsShown() then EUI_Bags:RefreshInventory() end
end

-- Locks or frees the item in bag, slot: a click in the mode, or Shift +
-- middle-click (ns.SlotMiddleClick). Returns true when it took the click (the
-- feature on, an item of the bags); false leaves a middle-click to pins and
-- assignments.
local function Toggle(bag, slot)
    if not On() or not bag or not slot or bag < FIRST_BAG or bag > LAST_BAG then return false end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or not info.itemID then return false end
    local t = Locks(true)
    if not t then return true end
    local key = bag * 1000 + slot
    if Covers(t, key, info.itemID) then
        t[key] = nil
    else
        t[key], standIn[key] = info.itemID, nil
        -- An older lock the item has left (moved by hand, locked again here)
        -- ends now: with the item worn it would hold its old slot again.
        for at, id in pairs(t) do
            if id == info.itemID and not Holds(t, at, id) then t[at] = nil end
        end
    end
    Refresh()
    return true
end
ns.ToggleSortLock = Toggle

-------------------------------------------------------------------------------
--  The click catcher
-------------------------------------------------------------------------------
local function IsLocked(s)
    local t = Locks()
    if not (t and s) then return false end
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    return info ~= nil and Covers(t, s.bag * 1000 + s.slot, info.itemID)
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
    local r, g, b = EUI.GetAccentColor()
    GameTooltip:AddLine(IsLocked(s) and EllesmereUI.L("Click: unlock its position.")
        or EllesmereUI.L("Click: lock it in this slot."), r, g, b)
    GameTooltip:Show()
end

local function CatcherOnLeave()
    GameTooltip:Hide()
    HideCatcher()
    if hovered and not hovered:IsMouseOver() then StopHover() end
end

local function CatcherOnClick(self)
    local s = self.owner and slots[self.owner]
    if not (s and Toggle(s.bag, s.slot)) then return HideCatcher() end
    if self.owner and self:IsMouseOver() then CatcherOnEnter(self) end
end

local function BuildCatcher()
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- Above the bag window: at the slot's own strata the slot keeps the mouse.
    catcher:SetFrameStrata("TOOLTIP")
    local hl = catcher:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    catcher:SetScript("OnEnter", CatcherOnEnter)
    catcher:SetScript("OnLeave", CatcherOnLeave)
    catcher:SetScript("OnClick", CatcherOnClick)
    catcher:Hide()
end

local function Place(btn)
    if not (active and slots[btn]) or InCombatLockdown() then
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
--  Hover and combat
-------------------------------------------------------------------------------
-- PLAYER_REGEN_DISABLED fires before the lockdown: the mode ends with combat.
local function OnCombat()
    SetActive(false)
end

local function SyncEvents()
    if not events then
        if not active then return end
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", OnCombat)
    end
    if active then
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
    else
        events:UnregisterEvent("PLAYER_REGEN_DISABLED")
    end
end

function StopHover()
    hovered = nil
end

local function OnSlotEnter(btn)
    if not active or not slots[btn] or InCombatLockdown() then return end
    hovered = btn
    Place(btn)
end

local function OnSlotLeave(btn)
    -- The catcher over the slot takes the mouse: still on it.
    if hovered == btn and not (catcher and catcher.owner == btn) then StopHover() end
end

-------------------------------------------------------------------------------
--  Gear swaps, watched while the feature is on. A swap is a burst of
--  equipment changes; once they have been quiet for SWAP_SETTLE seconds,
--  locked gear that came off into another slot goes back to its own
--  (ns.SortLockReturn). Combat puts that off to its end (ns.CombatQueue).
-------------------------------------------------------------------------------
local SWAP_SETTLE = 0.6
local SWAP_ROUNDS = 3   -- one piece can sit in another's slot: look again
local swapWatch         -- the event frame, made when the feature first comes on
local swapAt            -- GetTime() of the last equipment change
local swapWaiting       -- a look is due: one timer or combat deferral at a time
local swapRounds        -- looks since the last equipment change

local function AfterSwap()
    local wait = swapAt + SWAP_SETTLE - GetTime()
    if wait > 0 then
        C_Timer.After(wait, AfterSwap)  -- a later change: the quiet starts over
    elseif InCombatLockdown() then
        ns.CombatQueue.Defer("sortLockReturn", AfterSwap)
    else
        swapRounds = swapRounds + 1
        if ns.SortLockReturn() > 0 and swapRounds < SWAP_ROUNDS then
            swapAt = GetTime()
            C_Timer.After(SWAP_SETTLE, AfterSwap)
        else
            swapWaiting = nil
        end
    end
end

local function OnSwapEvent()
    local t = Locks()
    if not (t and next(t)) then return end  -- no lock: nothing to bring back
    swapAt, swapRounds = GetTime(), 0
    if not swapWaiting then
        swapWaiting = true
        C_Timer.After(SWAP_SETTLE, AfterSwap)
    end
end

local function SyncSwapWatch(on)
    if on then
        if not swapWatch then
            swapWatch = CreateFrame("Frame")
            swapWatch:SetScript("OnEvent", OnSwapEvent)
        end
        swapWatch:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    elseif swapWatch then
        swapWatch:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED")
    end
end

-------------------------------------------------------------------------------
--  The painter (EUI_Bags.RunItemOverlays), registered while the feature is on
-------------------------------------------------------------------------------
local function Paint(btn, data)
    local bag, slot, info = data.bag, data.slot, data.info
    local id = info and info.itemID
    local inBags = id and bag and slot and bag >= FIRST_BAG and bag <= LAST_BAG
    if inBags then
        local s = slots[btn] or {}
        s.bag, s.slot = bag, slot
        slots[btn] = s
        if not hooked[btn] then
            hooked[btn] = true
            btn:HookScript("OnEnter", OnSlotEnter)
            btn:HookScript("OnLeave", OnSlotLeave)
        end
    else
        slots[btn] = nil
    end
    local t = inBags and Locks()
    local m = marks[btn]
    local host = btn._textOverlay
    if t and host and Covers(t, bag * 1000 + slot, id) then
        if not m then
            m = host:CreateTexture(nil, "OVERLAY", nil, 7)
            m:SetColorTexture(1, 1, 1, 1)
            marks[btn] = m
        end
        -- A wedge over the icon's top-right corner: a square whose lower-left
        -- corner is lifted onto its upper-left one. Sized to the icon, so it
        -- shrinks with a List row's.
        local size = math.floor((host:GetHeight() or 0) * 0.3 + 0.5)
        if size < 6 then size = 8 end
        m:ClearAllPoints()
        m:SetPoint("TOPRIGHT", host, "TOPRIGHT", -1, -1)
        m:SetSize(size, size)
        m:SetVertexOffset(LOWER_LEFT_VERTEX, 0, size)
        m:SetVertexColor(EUI.GetAccentColor())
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

local function SyncPainter()
    local want = On()
    if want == (painting or false) then return end
    painting = want or nil
    SyncSwapWatch(want)
    if want then
        if not hideHooked then
            hideHooked = true
            EUI_Bags:HookScript("OnHide", function() SetActive(false) end)
        end
        EUI_Bags.RegisterItemOverlayIcon("EUI_SortLocks", Paint)
    else
        EUI_Bags.UnregisterItemOverlayIcon("EUI_SortLocks")
        for _, m in pairs(marks) do m:Hide() end
        wipe(slots)
    end
    Refresh()
end

-------------------------------------------------------------------------------
--  The mode and its header icon
-------------------------------------------------------------------------------
local function SyncIconLook()
    local b = EUI_Bags._sortLockBtn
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
    -- One mode at a time: Protected Items' and Quick Actions' catchers would
    -- cover the same slots.
    if on then
        if ns.ProtectModeOff then ns.ProtectModeOff() end
        if ns.QuickActionsModeOff then ns.QuickActionsModeOff() end
    end
    HideCatcher()
    StopHover()
    SyncEvents()
    SyncIconLook()
end

local function BuildIcon()
    local b = CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(22, 22)
    b:SetAlpha(0.9)
    -- The Protect Icon's medallion (EllesmereUIBags_Protect.lua): the anchor on
    -- a dark disc inside the bag slots' gold rim (bag-border), centred on the
    -- ring, which sits 1 px up and left of its art's centre.
    local disc = b:CreateTexture(nil, "BACKGROUND")
    disc:SetColorTexture(0.26, 0.23, 0.2)
    disc:SetSize(18, 18)
    disc:SetPoint("CENTER", -1, 1)
    local mask = b:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(disc)
    disc:AddMaskTexture(mask)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(ICON)
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("CENTER", -1, 1)
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetAtlas("bag-border")
    rim:SetSize(24, 24)
    rim:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        EUI.ShowWidgetTooltip(self, active and EllesmereUI.L("Leave Lock Item Positions.")
            or EllesmereUI.L("Keeps items in their bag slots when you sort: click items while this mode is on, or Shift + middle-click them."))
    end)
    b:SetScript("OnLeave", function(self)
        self:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)
    b:SetScript("OnClick", function()
        EUI.HideWidgetTooltip()
        SetActive(not active)
    end)
    -- A double-click is one press.
    b:SetScript("OnDoubleClick", function() end)
    EUI_Bags._sortLockBtn = b
end

-- Ends the mode (Protected Items or Quick Actions turning its own on).
function ns.SortLockModeOff() SetActive(false) end

-- Called by EUI_Bags:SyncHeaderIcons: places the icon left of prev while the
-- feature is on, and returns it then.
function ns.SyncSortLockIcon(prev, gap)
    local on = On()
    if not on then SetActive(false) end
    SyncPainter()
    if on and not EUI_Bags._sortLockBtn then BuildIcon() end
    local b = EUI_Bags._sortLockBtn
    if not b then return nil end
    b:ClearAllPoints()
    b:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
    b:SetShown(on)
    return on and b or nil
end
