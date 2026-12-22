if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Start.lua
--
--  StartAddon, the loader and what EllesmereUIBags_Grid.lua, _List, _Compact
--  and _Bank read from ns.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI

local ApplyBagScale, BagsItemUnusable, BP = I.ApplyBagScale, I.BagsItemUnusable, I.BP
local CurrencyOrder, GetAccentRGB = I.CurrencyOrder, I.GetAccentRGB
local GetCatTitleSize = I.GetCatTitleSize
local BagViewIndexShown = I.BagViewIndexShown
local GetFont, SetBagFont, SLOT_SIZE, SPACING = I.GetFont, I.SetBagFont, I.SLOT_SIZE, I.SPACING
local ApplySavedOrder = I.ApplySavedOrder
local ArmorySlotGroupingEnabled = I.ArmorySlotGroupingEnabled
local BuildExpansionBuckets, BuildSlotBuckets = I.BuildExpansionBuckets, I.BuildSlotBuckets
local GetArmorySlotBucket, IsArmoryGearCategory = I.GetArmorySlotBucket, I.IsArmoryGearCategory
local IsGearOnlyGroup, itemSlots = I.IsGearOnlyGroup, I.itemSlots
local MergeDuplicates, PreCacheSortFields = I.MergeDuplicates, I.PreCacheSortFields
local RegisterPawnIntegration, SetItemPanelOpen = I.RegisterPawnIntegration, I.SetItemPanelOpen
local _openItemPanels = I._openItemPanels

-- New Items Only: a trade's items can land just after its window closes, and
-- the game ties no event to that delivery. So a rise within this many seconds
-- of a trade window's close still counts as a trade arrival. The stamp is set
-- at TRADE_CLOSED while New Items Only or Show Picked-Up Amount is on and runs
-- out by itself (a cancelled trade's too).
local TRADE_GRACE = 2
local tradeClosedAt
local function TradeJustClosed()
    return tradeClosedAt ~= nil and GetTime() - tradeClosedAt <= TRADE_GRACE
end
local UpdatePawnArrow, VisualSortCompare = I.UpdatePawnArrow, I.VisualSortCompare
local CreateHeader, CreateFooter = I.CreateHeader, I.CreateFooter
local CreateReagentBagUI, GoldLedger = I.CreateReagentBagUI, I.GoldLedger
local OnGoldChanged, SyncBagFrameToFooter = I.OnGoldChanged, I.SyncBagFrameToFooter
local CreateInsetBorder, QUEST_BORDER_COLOR = I.CreateInsetBorder, I.QUEST_BORDER_COLOR
local SetInsetBorderColor = I.SetInsetBorderColor
local SetInsetBorderThickness, _itemDragFrame = I.SetInsetBorderThickness, I._itemDragFrame
local ExitAssignSelectMode, ExitPinSelectMode = I.ExitAssignSelectMode, I.ExitPinSelectMode
local GetOrCreateAssignOverlay = I.GetOrCreateAssignOverlay
local GetOrCreatePinOverlay = I.GetOrCreatePinOverlay
local ResetAssignOverlays, CreateSidebar = I.ResetAssignOverlays, I.CreateSidebar
local _catHeaders, _expSubHeaders = I._catHeaders, I._expSubHeaders
local CreateBagScrollFrame = I.CreateBagScrollFrame
local GetOrCreateCatHeader = I.GetOrCreateCatHeader
local GetOrCreateExpSubHeader = I.GetOrCreateExpSubHeader
local ShowRecentClearButton = I.ShowRecentClearButton
local SetSelectedCategoryIndex = I.SetSelectedCategoryIndex
local SetSelectedGroupName = I.SetSelectedGroupName

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._bagsInternals, which hands the value to every copy.
local selectedCategoryIndex = I.selectedCategoryIndex
I.categoryIndexSetters[#I.categoryIndexSetters + 1] = function(v) selectedCategoryIndex = v end
local selectedGroupName
I.groupNameSetters[#I.groupNameSetters + 1] = function(v) selectedGroupName = v end
local _anyItemPanelOpen = I._anyItemPanelOpen
I.anyItemPanelOpenSetters[#I.anyItemPanelOpenSetters + 1] = function(v) _anyItemPanelOpen = v end

-- Unmerge state the CURRENT painted layout was built with; the bags OnShow
-- compares against it so a flip while hidden still repaints (closing a
-- mailbox hides both). Written by the earlier files through
-- SetPaintedPanelOpen, read here only.
local _paintedPanelOpen = false
I.paintedPanelOpenSetters[#I.paintedPanelOpenSetters + 1] = function(v) _paintedPanelOpen = v end

-------------------------------------------------------------------------------
--  StartAddon
-------------------------------------------------------------------------------
local function StartAddon()
    RegisterPawnIntegration()

    -- The view the bags open on (DB now available): the Default Selected Bag
    -- while its sidebar row shows (GetDefaultBagType)
    SetSelectedCategoryIndex(ns.OpenBagViewIndex())

    GoldLedger.Register("bags", OnGoldChanged)

    -- Position: default 50px from the bottom-right corner; a saved spot overrides it
    local function PlaceBagWindow()
        EUI_Bags:ClearAllPoints()
        local pos = BP().bagsPosition
        if pos then
            EUI_Bags:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
        else
            EUI_Bags:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -50, 50)
        end
    end
    PlaceBagWindow()

    EUI_Bags:SetClampedToScreen(true)
    EUI_Bags:ApplyWindowLayering()
    EUI_Bags:EnableMouse(true)
    EUI_Bags:SetMovable(true)

    -- Bag frame drag: left-drag while unlocked, OnMouseDown/OnUpdate pattern (no RegisterForDrag)
    local _bagDragging = false
    local _bagDragStartCX, _bagDragStartCY = 0, 0
    local _bagDragStartLeft, _bagDragStartTop = 0, 0
    local _bagDragFrame = CreateFrame("Frame")
    _bagDragFrame:Hide()
    _bagDragFrame:SetScript("OnUpdate", function(self)
        if not _bagDragging then self:Hide(); return end
        if not IsMouseButtonDown("LeftButton") then
            _bagDragging = false
            self:Hide()
            ns.SaveWindowPos(EUI_Bags, "bagsPosition")
            ns.BagsReleased()
            return
        end
        local cx, cy = GetCursorPosition()
        local es = EUI_Bags:GetEffectiveScale()
        local newLeft = _bagDragStartLeft + (cx / es - _bagDragStartCX)
        local newTop = _bagDragStartTop + (cy / es - _bagDragStartCY)
        EUI_Bags:ClearAllPoints()
        EUI_Bags:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, newTop)
    end)
    EUI_Bags:SetScript("OnMouseDown", function(self, button)
        self:Raise()
        self:RepinIconLevels()
        -- Locked (the footer's lock icon): the window stays put. Nor does it move
        -- while something is on the cursor: a click on its empty space drops an
        -- item from outside the bags (the OnMouseUp hook below).
        if button ~= "LeftButton" or BP().bagWindowLocked or GetCursorInfo() then return end
        local cx, cy = GetCursorPosition()
        local es = self:GetEffectiveScale()
        _bagDragStartCX = cx / es
        _bagDragStartCY = cy / es
        _bagDragStartLeft = self:GetLeft()
        _bagDragStartTop = self:GetTop()
        if not _bagDragStartLeft or not _bagDragStartTop then return end
        _bagDragging = true
        _bagDragFrame:Show()
    end)
    EUI_Bags:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and _bagDragging then
            _bagDragging = false
            _bagDragFrame:Hide()
            ns.SaveWindowPos(EUI_Bags, "bagsPosition")
            ns.BagsReleased()
        end
    end)

    -- Profile switch: the window goes to the new profile's spot, in its Window
    -- Scale (the offsets are in the window's own scale). In combat it waits for
    -- the end; a window being dragged or resized stays with the cursor and is
    -- placed once released (a drag's drop saves the spot first).
    -- refreshes: the caller refreshes the bags after this.
    local placeOwed = false
    function ns.PlaceBagsForProfile(refreshes)
        placeOwed = true
        if InCombatLockdown() then
            ns.CombatQueue.Defer("bagsProfileSpot", ns.PlaceBagsForProfile)
            return
        end
        if _bagDragging or EUI_Bags._resizing then return end
        placeOwed = false
        local before = EUI_Bags:GetScale()
        ApplyBagScale()
        PlaceBagWindow()
        if math.abs(EUI_Bags:GetScale() - before) > 0.001 then
            -- Auto-Size held its columns and height for the old scale
            EUI_Bags:ResetLayoutWidths()
            if not refreshes and EUI_Bags:IsShown() then EUI_Bags:RefreshInventory() end
        end
    end
    function ns.BagsReleased()
        if placeOwed then ns.PlaceBagsForProfile() end
    end
    -- Before the bags open: the Window Scale in force. A window still in another
    -- profile's, or still owed its placement (a switch in this fight), goes to the
    -- saved spot with it.
    function ns.ScaleBagsForOpen()
        local before = EUI_Bags:GetScale()
        ApplyBagScale()
        if placeOwed or math.abs(EUI_Bags:GetScale() - before) > 0.001 then PlaceBagWindow() end
    end

    EUI_Bags.bg = EUI_Bags:CreateTexture(nil, "BACKGROUND", nil, 0)
    EUI_Bags.bg:SetAllPoints()
    EUI_Bags.bg:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    EUI_Bags.bg:SetTexCoord(0, 1, 0, 1)

    -- Dark overlay on top of the atlas (25% black)
    EUI_Bags.bgOverlay = EUI_Bags:CreateTexture(nil, "BACKGROUND", nil, 1)
    EUI_Bags.bgOverlay:SetAllPoints()
    EUI_Bags.bgOverlay:SetColorTexture(0, 0, 0, 0.25)

    if not ns.SkinForeverBagWindow(EUI_Bags, EUI_Bags.bg, EUI_Bags.bgOverlay, true, true) and EUI.PanelPP then
        EUI.PanelPP.CreateBorder(EUI_Bags, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    end

    local PadBagsShown  -- controller cursor show edge (defined below)

    -- Blizzard's backpack open/close sounds, played on the frame's show/hide
    -- transitions as Blizzard's container frames do: a Show on an already open
    -- bag fires no OnShow, and the login pre-build never shows the frame.
    EUI_Bags:HookScript("OnShow", function(self)
        -- Relaxed Animations: a layout in this frame fades the slots in as a
        -- wave (EUI_Bags_Refresh.lua, WaveSlots)
        if ns._motion then self._waveAt = GetTime() end
        self:Raise()
        self:RepinIconLevels()
        ns.SettleWindowPos(self, "bagsPosition")
        PlaySound(SOUNDKIT.IG_BACKPACK_OPEN)
        -- The open view's sidebar row was hidden meanwhile (another profile):
        -- the bags show the view they open on (the refresh after the show paints it)
        if not selectedGroupName and BP().bagHiddenViews and not BagViewIndexShown(selectedCategoryIndex) then
            SetSelectedCategoryIndex(ns.OpenBagViewIndex())
            if self._scrollFrame then self._scrollFrame:SetVerticalScroll(0) end
        end
        -- Repaint if the unmerge state changed while hidden: the flag-flip refresh is gated on
        -- IsVisible, and closing a mailbox hides bags in the same breath so that repaint is thrown away (costs one boolean compare when already matching).
        -- Same for session unmerge marks: the close that hid the bags wiped
        -- them, so a layout painted with marks must merge again on show.
        if _paintedPanelOpen ~= _anyItemPanelOpen or EUI_Bags._paintedUnmerged then
            EUI_Bags:RefreshInventory()
        end
        -- Controller cursor: scroll aids and the carried-item drop button,
        -- built only once a controller is in use.
        if EUI_Bags._padBuilt or EUI.PadInUse() then PadBagsShown() end
        -- The one-time "categories can be dragged" tip, until its Okay
        if not EllesmereUIDB.bagCategoryTipSeen then ns.ShowCategoryTip() end
    end)

    EUI_Bags:HookScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE)
        EUI_Bags._closeSoundAt = GetTime()
        -- A tip left up without Okay must not come back with the window (in combat too).
        -- It goes at full alpha with no fade of its own left running: with Relaxed
        -- Animations its alpha at the window's next fade start is the one it keeps
        -- once that fade ends (ns.ShowCategoryTip).
        local catTip = EUI_Bags._catTip
        if catTip then
            catTip:Hide()
            catTip:SetScript("OnUpdate", nil)
            catTip:SetAlpha(1)
        end
        if EUI_Bags._searchBox then
            EUI_Bags._searchBox:SetText("")
            EUI_Bags._searchBox:ClearFocus()
        end
    end)

    -- An item on the cursor that is not from the player's bags (bank withdrawals, mail, etc.).
    local function CursorItemIsExternal()
        if GetCursorInfo() ~= "item" then return false end
        -- The cursor item's own location is its pickup source: a slot of the
        -- player's bags (bag 0-5, reagent bag included) when it came from them.
        local loc = C_Cursor.GetCursorItem()
        if loc and loc:IsBagAndSlot() then
            local bag = loc:GetBagAndSlot()
            if bag >= 0 and bag <= 5 then return false end
        end
        return true
    end
    -- External item: place in first empty bag slot (same as looting), never in
    -- a WoW Forever special bag.
    local function PlaceExternalCursorItem()
        if not CursorItemIsExternal() then return end
        local special = ns.SpecialBags()
        for bag = 0, 4 do
            local numSlots = (special and special[bag]) and 0 or C_Container.GetContainerNumSlots(bag)
            for slot = 1, numSlots do
                if not C_Container.GetContainerItemInfo(bag, slot) then
                    C_Container.PickupContainerItem(bag, slot)
                    return
                end
            end
        end
    end
    -- Click or drag release on empty bag window space with an item from
    -- outside the bags (bank, mail, ...) on the cursor: it goes to the first
    -- empty bag slot. An item picked up from the bags stays on the cursor.
    EUI_Bags:HookScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then PlaceExternalCursorItem() end
    end)
    EUI_Bags:SetScript("OnReceiveDrag", PlaceExternalCursorItem)

    -- Drop target: while an item from outside the bags is on the cursor, a
    -- catch layer over the item area's empty space takes the same drop and the
    -- window lights its border. The layer sits UNDER the slots, so a drop on a
    -- slot always reaches the slot (stack merges, gear swaps). Whether the
    -- cursor item is from outside is read from its location, cached until the
    -- cursor or an item lock changes; the Compact display's drop zones read the same cache
    -- and follow the same watch. The events are registered only while the
    -- bags are open; everything is built on first use.
    local dropBorder, dropCatch
    local hoverFrame, hoverCatch = false, false
    local extCache, extDirty = false, true
    function ns.CursorItemExternalCached()
        if extDirty then
            extCache = CursorItemIsExternal()
            extDirty = false
        end
        return extCache
    end
    local function SyncDropBorder()
        local layer = ns.CursorItemExternalCached() and EUI_Bags:IsVisible()
        if layer and not dropCatch then
            dropCatch = CreateFrame("Frame", nil, EUI_Bags)
            dropCatch:Hide()
            dropCatch:EnableMouse(true)
            dropCatch:EnableMouseWheel(true)
            dropCatch:SetScript("OnMouseWheel", function(_, delta)
                local sf = EUI_Bags._scrollFrame
                local wheel = sf and sf:GetScript("OnMouseWheel")
                if wheel then wheel(sf, delta) end
            end)
            dropCatch:SetScript("OnMouseUp", function(_, button)
                if button == "LeftButton" then PlaceExternalCursorItem() end
            end)
            dropCatch:SetScript("OnReceiveDrag", PlaceExternalCursorItem)
            dropCatch:SetScript("OnEnter", function() hoverCatch = true; SyncDropBorder() end)
            dropCatch:SetScript("OnLeave", function() hoverCatch = false; SyncDropBorder() end)
            dropCatch:SetScript("OnHide", function() hoverCatch = false end)
        end
        if dropCatch then
            if layer and not dropCatch:IsShown() then
                -- Just above the window, under the slots.
                dropCatch:SetFrameLevel(EUI_Bags:GetFrameLevel() + 1)
                dropCatch:ClearAllPoints()
                dropCatch:SetAllPoints(EUI_Bags._scrollFrame)
            end
            dropCatch:SetShown(layer and true or false)
        end
        local on = layer and (hoverFrame or hoverCatch)
        if on and not dropBorder then
            dropBorder = CreateFrame("Frame", nil, EUI_Bags)
            dropBorder:SetAllPoints()
            dropBorder:SetFrameLevel(EUI_Bags:GetFrameLevel() + 60)
            dropBorder:EnableMouse(false)
            CreateInsetBorder(dropBorder)
        end
        if not dropBorder then return end
        if on then
            local r, g, bl = GetAccentRGB()
            SetInsetBorderColor(dropBorder, r, g, bl, 1)
        end
        dropBorder:SetShown(on and true or false)
    end
    local function SyncDropTargets()
        SyncDropBorder()
        ns.SyncRefundCatch()
    end
    EUI_Bags._syncDropTarget = SyncDropTargets
    EUI_Bags:HookScript("OnEnter", function() hoverFrame = true; SyncDropBorder() end)
    EUI_Bags:HookScript("OnLeave", function() hoverFrame = false; SyncDropBorder() end)
    local cursorWatch = CreateFrame("Frame")
    cursorWatch:SetScript("OnEvent", function(_, event)
        extDirty = true
        -- A lock change only matters with an item on the cursor (the pickup's
        -- source slot locks); sorts lock and unlock slots constantly.
        if event == "CURSOR_CHANGED" or GetCursorInfo() == "item" then
            SyncDropTargets()
            -- The Compact display's drop zones (EllesmereUIBags_Compact.lua)
            ns.CompactZonesSync()
        end
    end)
    EUI_Bags:HookScript("OnShow", function()
        cursorWatch:RegisterEvent("CURSOR_CHANGED")
        cursorWatch:RegisterEvent("ITEM_LOCK_CHANGED")
        extDirty = true
    end)
    EUI_Bags:HookScript("OnHide", function()
        cursorWatch:UnregisterEvent("CURSOR_CHANGED")
        cursorWatch:UnregisterEvent("ITEM_LOCK_CHANGED")
        hoverFrame = false
        extDirty = true
        SyncDropTargets()
    end)

    -- Controller cursor: empty slots take no presses in the All Items and
    -- category views, so an item carried in from the bank or mail gets a
    -- "Place in Bags" footer button. The cursor watch is registered only
    -- while the bags are open with a controller in use.
    -- The footer slot count sits right of the button, so the footer lays out
    -- again only when the button comes or goes (the watch fires on every
    -- cursor and lock change), and only while that count shows.
    local function PadPlaceSync()
        local b = EUI_Bags._padPlaceBtn
        local was = b:IsShown()
        b:SetShown(CursorItemIsExternal())
        if b:IsShown() ~= was and BP().bagSlotCountInFooter == true and BP().bagHideSlotCount ~= true then
            SyncBagFrameToFooter()
        end
    end
    local function PadPlaceButton()
        local footer = EUI_Bags.Footer
        local b = CreateFrame("Button", nil, footer)
        b:SetHeight(22)
        b:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", 8, 5)
        b:SetFrameLevel(footer:GetFrameLevel() + 20)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.15, 0.15, 0.15, 1)
        local PP = EUI and EUI.PP
        if PP and PP.CreateBorder then PP.CreateBorder(b, 0.25, 0.25, 0.25, 1) end
        local fs = b:CreateFontString(nil, "OVERLAY")
        SetBagFont(fs, 11)
        fs:SetPoint("CENTER", 0, 0)
        fs:SetTextColor(1, 1, 1, 0.9)
        fs:SetText(EllesmereUI.L("Place in Bags"))
        b:SetWidth(fs:GetStringWidth() + 20)
        b:SetScript("OnEnter", function() bg:SetColorTexture(0.2, 0.2, 0.2, 1) end)
        b:SetScript("OnLeave", function() bg:SetColorTexture(0.15, 0.15, 0.15, 1) end)
        b:SetScript("OnClick", function() PlaceExternalCursorItem() end)
        b:Hide()
        EUI_Bags._padPlaceBtn = b
        local watch = CreateFrame("Frame")
        watch:SetScript("OnEvent", PadPlaceSync)
        EUI_Bags._padCursorWatch = watch
    end
    -- Show edge (gated at the call): scroll aids, sidebar steps, drop button.
    PadBagsShown = function()
        local on = EUI.PadInUse()
        EUI_Bags._padBuilt = true
        if EUI_Bags._scrollTrack then EUI_Bags._scrollTrack.PadSync(on) end
        ns.PadSidebarSync(EUI_Bags._sidebarHdr, EUI_Bags._sidebarSF, EUI_Bags._sidebarChild, "bagSidebarCollapsed", on)
        local watch = EUI_Bags._padCursorWatch
        if on then
            if not watch then PadPlaceButton(); watch = EUI_Bags._padCursorWatch end
            watch:RegisterEvent("CURSOR_CHANGED")
            watch:RegisterEvent("ITEM_LOCK_CHANGED")
            PadPlaceSync()
        elseif watch then
            watch:UnregisterAllEvents()
            local b = EUI_Bags._padPlaceBtn
            local was = b:IsShown()
            b:Hide()
            if was and BP().bagSlotCountInFooter == true and BP().bagHideSlotCount ~= true then SyncBagFrameToFooter() end
        end
    end

    CreateHeader()
    CreateFooter()
    CreateSidebar()
    CreateBagScrollFrame()
    CreateReagentBagUI()

    -- Bag overview window
    EUI_BagsWindow:SetSize(280, 80)
    EUI_BagsWindow:SetPoint("BOTTOMRIGHT", EUI_Bags._bagsBtn, "TOPRIGHT", 0, 2)
    EUI_BagsWindow:SetFrameStrata(EUI_Bags:GetFrameStrata())
    EUI_BagsWindow:SetToplevel(true)
    -- Toplevel only raises on a click: opening it brings it forward too, over
    -- a panel (Auction House, bank) raised after the bags.
    EUI_BagsWindow:HookScript("OnShow", EUI_BagsWindow.Raise)
    EUI_BagsWindow:EnableMouse(true)
    EUI_BagsWindow.bg = EUI_BagsWindow:CreateTexture(nil, "BACKGROUND")
    EUI_BagsWindow.bg:SetAllPoints()
    EUI_BagsWindow.bg:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    if not ns.SkinForeverBagWindow(EUI_BagsWindow, EUI_BagsWindow.bg) and EUI.PanelPP then
        EUI.PanelPP.CreateBorder(EUI_BagsWindow, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    end
    -- arrive: Relaxed Animations fades the window in as it opens (no code
    -- writes the alpha of the bag windows); closeAtOnce: every close hides it
    -- at once, Escape too
    EllesmereUI.RegisterEscapeClose(EUI_BagsWindow, { arrive = true, closeAtOnce = true })

    EUI_BagsReagent:SetSize(320, 300)
    EUI_BagsReagent:SetPoint("BOTTOMRIGHT", EUI_Bags, "BOTTOMLEFT", -10, 0)
    EUI_BagsReagent:SetFrameStrata(EUI_Bags:GetFrameStrata())
    EUI_BagsReagent:SetToplevel(true)
    EUI_BagsReagent:HookScript("OnShow", function(self)
        -- Relaxed Animations: its layout in this frame waves its slots in
        if ns._motion then self._waveAt = GetTime() end
        self:Raise()
        -- Re-pins the reagent pool too
        EUI_Bags:RepinIconLevels()
    end)
    EUI_BagsReagent:EnableMouse(true)
    EUI_BagsReagent.bg = EUI_BagsReagent:CreateTexture(nil, "BACKGROUND")
    EUI_BagsReagent.bg:SetAllPoints()
    EUI_BagsReagent.bg:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    if not ns.SkinForeverBagWindow(EUI_BagsReagent, EUI_BagsReagent.bg, nil, true, true) and EUI.PanelPP then
        EUI.PanelPP.CreateBorder(EUI_BagsReagent, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    end

    -- The detached window shows only the reagent bag (bag 5): it repaints for a
    -- change there, once a frame. A sort or a loot burst fires BAG_UPDATE for
    -- every bag it touches, an answer at a time. (The bags' own debounced
    -- refresh repaints it too, lock changes included.)
    local reagentQueued = false
    local function ReagentRepaint()
        reagentQueued = false
        if (BP().detachReagentBag or false) and EUI_BagsReagent:IsVisible() then EUI_BagsReagent:RefreshInventory() end
    end
    EUI_BagsReagent:RegisterEvent("BAG_UPDATE")
    EUI_BagsReagent:SetScript("OnEvent", function(self, event, bag)
        if event == "BAG_UPDATE" and bag == 5 and not reagentQueued
           and (BP().detachReagentBag or false) and EUI_BagsReagent:IsVisible() then
            reagentQueued = true
            C_Timer.After(0, ReagentRepaint)
        end
    end)
    EllesmereUI.RegisterEscapeClose(EUI_BagsReagent, { arrive = true, closeAtOnce = true })
    -- The detached reagent bag closed on its own plays the backpack close
    -- sound. Silent when the main bag closed in the same frame (it already
    -- played) or when only its parent hid (its own shown flag is still set).
    EUI_BagsReagent:HookScript("OnHide", function(self)
        if not self:IsShown() and EUI_Bags._closeSoundAt ~= GetTime() then
            PlaySound(SOUNDKIT.IG_BACKPACK_CLOSE)
        end
    end)

    local OriginalToggleAllBags = ToggleAllBags
    local function CloseBags()
        EUI_Bags:Hide()
        EUI_BagsReagent:Hide()
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.bagsVisible = false
        -- Controller cursor: keep Blizzard's hidden bag frames closed too.
        if EUI.PadInUse() then ns.PadReleaseBlizzBags() end
    end
    local function ToggleEUI()
        if EUI_Bags:IsVisible() then
            CloseBags()
        else
            -- Controller cursor: gamepad pointer on at this user-requested
            -- open, as Blizzard's own bag toggle does (one C call when no
            -- gamepad is active).
            if EUI.PadNative() then
                EUI.RaiseGamePadCursor()
                -- WoW Forever: the Gamepad interface style was switched on
                -- since login. Its D-pad cannot reach our bags, so they stay
                -- closed until a reload.
                if EUI.IS_FOREVER and EUI.PadGamepadUI() then
                    ns.PadStyleChanged()
                    return
                end
            end
            if not EllesmereUIDB then EllesmereUIDB = {} end
            -- Seed default pinned items on the first open, before it draws
            if not EllesmereUIDB.bagPinsSeeded then
                EllesmereUIDB.bagPinsSeeded = true
                if not EllesmereUIDB.bagPinnedItems then EllesmereUIDB.bagPinnedItems = {} end
                EllesmereUIDB.bagPinnedItems[6948] = 1    -- Hearthstone
                EllesmereUIDB.bagPinnedItems[180653] = 1  -- Nomi Snacks
            end
            ns.ScaleBagsForOpen()
            EUI_Bags:Show()
            EUI_Bags:RefreshInventory()
            -- Auto-sort on first ever open
            if not EllesmereUIDB.bagInitialSortDone and EUI_Bags._doVisualSort then
                EllesmereUIDB.bagInitialSortDone = true
                EUI_Bags._doVisualSort()
            end
            EllesmereUIDB.bagsVisible = true
            local detach = BP().detachReagentBag or false
            if detach then
                EUI_BagsReagent:Show()
                EUI_BagsReagent:RefreshInventory()
            end
        end
    end

    local characterBagHooksInstalled = false
    function ns.ToggleBagsWithCharacterFrame()
        if not BP().bagOpenWithCharacter then return end
        -- WoW Forever's Gamepad interface style: no hooks on Blizzard windows (see the stand-down below).
        if ns.PadUIStandDown() then return end
        local frame = _G.CharacterFrame
        if not frame then return end
        if not characterBagHooksInstalled then
            characterBagHooksInstalled = true
            frame:HookScript("OnShow", function()
                if BP().bagOpenWithCharacter and not EUI_Bags:IsVisible() then
                    ToggleEUI()
                end
            end)
            frame:HookScript("OnHide", function()
                if BP().bagOpenWithCharacter and EUI_Bags:IsVisible() then
                    ToggleEUI()
                end
            end)
        end
    end
    ns.ToggleBagsWithCharacterFrame()

    local _lastToggleTime = 0
    local _visibleBeforeToggle = false
    local function SmartToggleBags()
        -- Debounce: Blizzard keybinds can fire both ToggleAllBags and C_Container.ToggleAllBags in the same frame, causing a double-toggle.
        if GetTime() == _lastToggleTime then return end
        _lastToggleTime = GetTime()
        _visibleBeforeToggle = EUI_Bags:IsVisible()
        local enhancedEnabled = BP().enhancedBags ~= false
        if enhancedEnabled then
            ToggleEUI()
            if ns.Shards and not _visibleBeforeToggle then ns.Shards.OnToggleOpen() end
        else if OriginalToggleAllBags then OriginalToggleAllBags() end end
    end

    -- WoW Forever with the Gamepad interface style at login: Blizzard's own
    -- bags keep the D-pad navigation, so none of the takeover below runs
    -- (false on retail and for every other Forever player).
    if ns.PadUIStandDown() then
        ns.PadStandDownNotice()
        -- A switch back to another style: the takeover follows a reload.
        local function StyleCheck()
            if not EUI.PadGamepadUI() then ns.PadStyleChanged() end
        end
        hooksecurefunc("ToggleAllBags", StyleCheck)
        hooksecurefunc("ToggleBackpack", StyleCheck)
    else
    ToggleAllBags = SmartToggleBags
    -- Hook ToggleBackpack/ToggleBag via hooksecurefunc (avoids tainting the global)
    hooksecurefunc("ToggleBackpack", SmartToggleBags)

    -- Hide Blizzard bag frames by reparenting to a hidden container (never write .Show/.Hide onto Blizzard frames -- causes taint).
    local _blizzBagHidden = CreateFrame("Frame")
    _blizzBagHidden:Hide()
    -- The same rect as Blizzard's ContainerFrameContainer (all of UIParent):
    -- UpdateContainerFrameAnchors pins the first open bag to its parent, and a
    -- bag that opens while parented here (the keyring below) keeps that pin
    -- after it is let out, so a rectless container left it with no position.
    _blizzBagHidden:SetAllPoints(UIParent)
    -- And that container's strata and frame level, so a bag frame keeps the
    -- level it was made at when it is parked here and when it is let out. A
    -- parentless frame sits at level 0, under Blizzard's container: a bag frame
    -- parked there would sit below the level it was made at, and its background
    -- (a child Blizzard declares at level 0, the lowest there is) cannot follow
    -- it down (seen as the keyring window's background over its own slots).
    do
        local home = ContainerFrameContainer or UIParent
        _blizzBagHidden:SetFrameStrata(home:GetFrameStrata())
        _blizzBagHidden:SetFrameLevel(home:GetFrameLevel())
    end

    -- WoW Forever's keyring (bag -1) has no place in our bag window, so its
    -- button keeps opening Blizzard's own keyring window: the one bag frame
    -- let back out of the hidden container while it shows.
    local KEYRING = EUI.IS_FOREVER and Enum.BagIndex and Enum.BagIndex.Keyring or nil
    local function IsKeyringFrame(f)
        return KEYRING ~= nil and f:IsShown() and f.MatchesBagID ~= nil and f:MatchesBagID(KEYRING)
    end

    local function KillBlizzard()
        for i = 1, 13 do
            local f = _G["ContainerFrame"..i]
            if f and not IsKeyringFrame(f) then f:SetParent(_blizzBagHidden) end
        end
        if ContainerFrameCombinedBags then
            ContainerFrameCombinedBags:SetParent(_blizzBagHidden)
        end
    end
    KillBlizzard()
    -- Blizzard's other bag frames stay parked for the session, so the keyring's
    -- frame is the one Blizzard bag window ever seen: Blizzard Skins+' keyring
    -- skin applies only while this is set.
    ns.BlizzardBagsParked = true

    local keyringHooked = setmetatable({}, { __mode = "k" })
    hooksecurefunc("ToggleBag", function(id)
        if KEYRING and id == KEYRING then
            -- Blizzard just opened or closed it; only an open one comes out.
            local f = ContainerFrameUtil_GetShownFrameForID and ContainerFrameUtil_GetShownFrameForID(KEYRING)
            if f then
                f:SetParent(ContainerFrameContainer or UIParent)
                if not keyringHooked[f] then
                    keyringHooked[f] = true
                    -- The frames are shared: once closed (its own shown flag
                    -- clear, not just a hidden UI), any bag it shows next stays hidden.
                    f:HookScript("OnHide", function(self)
                        if not self:IsShown() then self:SetParent(_blizzBagHidden) end
                    end)
                end
            end
            return
        end
        SmartToggleBags()
    end)

    -- Window that auto-opened the bags (merchant, mail, auction house, ...)
    local bagsOpener
    local function OpenForWindow(frame)
        -- Blizzard's OpenBackpack can call ToggleBackpack first, which already
        -- flipped our window this frame: read its state from before that.
        -- (With Relaxed Animations on, the reopen of that flip does not fade
        -- in: the escape registry skips a window hidden in the same frame.)
        local wasVisible = EUI_Bags:IsVisible()
        if _lastToggleTime == GetTime() then wasVisible = _visibleBeforeToggle end
        local open = wasVisible or ns.BagAutoWindowOn("bagAutoOpenWindows", ns.BagAutoWindowKey(frame))
        if open and not EUI_Bags:IsVisible() then
            ToggleEUI()
        elseif not open and EUI_Bags:IsVisible() then
            CloseBags()
        end
        if open and not wasVisible then bagsOpener = frame end
        KillBlizzard()
    end
    hooksecurefunc("OpenAllBags", OpenForWindow)
    -- Close with that window. A close that names no window (frame nil) counts
    -- as the opener's only while the opener no longer shows: MailFrame_Hide
    -- hides the mailbox, then passes an undefined `self` (nil). Any other nil
    -- close leaves the bags alone.
    local function CloseForWindow(frame)
        if not frame and bagsOpener and not bagsOpener:IsShown() then frame = bagsOpener end
        if not frame or frame ~= bagsOpener then return end
        bagsOpener = nil
        if EUI_Bags:IsShown() and ns.BagAutoWindowOn("bagAutoCloseWindows", ns.BagAutoWindowKey(frame)) then
            CloseBags()
        end
    end
    hooksecurefunc("CloseAllBags", CloseForWindow)
    -- The guild bank opens and closes the backpack alone, naming no window
    -- (12.2 and WoW Forever 1.60.2; packWasOpen is its own mark of that, nil on
    -- a client whose guild bank leaves the bags alone). Its backpack call can
    -- have flipped our window just before, which OpenForWindow undoes.
    EventUtil.ContinueOnAddOnLoaded("Blizzard_GuildBankUI", function()
        GuildBankFrame:HookScript("OnShow", function(self)
            if self.packWasOpen ~= nil then OpenForWindow(self) end
        end)
        GuildBankFrame:HookScript("OnHide", function(self)
            if self.packWasOpen ~= nil then CloseForWindow(self) end
        end)
    end)
    -- Closed by hand: a later open is the player's, so it stays open.
    -- Alt-Z also fires OnHide but leaves IsShown true.
    EUI_Bags:HookScript("OnHide", function(self)
        if not self:IsShown() then bagsOpener = nil end
    end)
    end -- not ns.PadUIStandDown()

    -- Recent Items: session-only tracking (resets on login/reload)
    -- Raised from 12 to 15 (the button pool reserves as many: RECENT_LIMIT, EUI_Bags_Slots.lua).
    local RECENT_MAX = 15
    EUI_Bags._recentItems = {}      -- itemID -> pickup number (higher = newer; ns.RecentCompare sorts by it)
    EUI_Bags._recentOrder = {}      -- ordered list of itemIDs (oldest first)
    EUI_Bags._recentSeq = 0         -- last pickup number handed out
    EUI_Bags._recentGained = {}     -- itemID -> amount picked up since listed (bagRecentShowGained, stackables only)
    local _knownItemCounts = {} -- itemID -> highest carried count (bags + worn gear) since the last bank/mail resync
    local _snapshotReady = false

    -- New Items Only or Show Picked-Up Amount, items that do not stack: each copy
    -- is told apart by its item GUID, so only the copies picked up since the
    -- listing show.
    EUI_Bags._recentCopies = {}     -- itemID -> set of GUIDs picked up since listed (none: every copy)
    local _knownItemGUIDs = {}      -- itemID -> set of carried GUIDs, false if a copy had none or max stack unknown
    local _noGUIDs = {}
    local _maxStack = {}            -- itemID -> max stack size (static item data)
    local GetItemGUID, DoesItemExist = C_Item.GetItemGUID, C_Item.DoesItemExist
    local _guidLoc = ItemLocation:CreateEmpty()
    -- The single-item slots of the last tally (bag, false for a worn slot; slot;
    -- itemID), reused every pass. GUIDs are read from them only when needed.
    local _oneBag, _oneSlot, _oneItem, _oneN = {}, {}, {}, 0
    -- The counts of the last pass while copies are tracked (CopiesOn: New Items
    -- Only or Show Picked-Up Amount; nil: none since the snapshot). At the
    -- mailbox the known counts keep their peak.
    local _lastCounts

    local function CopiesOn(bp)
        return bp.bagRecentNewOnly or bp.bagRecentShowGained
    end

    local function MaxStack(itemID)
        local n = _maxStack[itemID]
        if n == nil then
            n = C_Item.GetItemMaxStackSizeByID(itemID) -- nil while the item is not cached
            _maxStack[itemID] = n
        end
        return n
    end

    -- GUID of the i-th single-item slot, nil if it has none
    local function GUIDAt(i)
        local bag = _oneBag[i]
        if bag then _guidLoc:SetBagAndSlot(bag, _oneSlot[i]) else _guidLoc:SetEquipmentSlot(_oneSlot[i]) end
        local guid = GetItemGUID(_guidLoc)
        if guid ~= "" then return guid end
    end

    -- The GUID sets of the carried copies (last tally) of the items in want
    -- (itemID -> true), in one walk over the single-item slots: itemID -> set,
    -- false if a copy has no GUID.
    local function ReadGUIDs(want)
        local sets = {}
        for i = 1, _oneN do
            local id = _oneItem[i]
            if want[id] and sets[id] ~= false then
                local guid = GUIDAt(i)
                if guid then
                    local set = sets[id]
                    if not set then set = {}; sets[id] = set end
                    set[guid] = true
                else
                    sets[id] = false
                end
            end
        end
        return sets
    end

    -- Known GUIDs of every item that does not stack, from the last tally
    local function SeedGUIDs()
        wipe(_knownItemGUIDs)
        for i = 1, _oneN do
            local id = _oneItem[i]
            local set = _knownItemGUIDs[id]
            if set ~= false then
                local maxStack = MaxStack(id)
                local guid = maxStack == 1 and GUIDAt(i)
                if maxStack == nil or (maxStack == 1 and not guid) then
                    _knownItemGUIDs[id] = false
                elseif guid then
                    if not set then set = {}; _knownItemGUIDs[id] = set end
                    set[guid] = true
                end
            end
        end
    end

    -- Both are interaction state, not frame visibility -- a third-party bank/mail
    -- addon can hide the stock frame, but the server-tracked interaction stays
    -- accurate. Bank/warband bank contents are only queryable while physically
    -- there (or via a Personal Distance Inhibitor), so unlike mail there's no
    -- way to count them from a distance -- detection just freezes at the bank
    -- instead, the same as it does for mail.
    local function MailOpen()
        return (C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType
            and C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.MailInfo)) and true or false
    end
    local function BankOpen()
        if not (C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType) then return false end
        local PIT, IsAt = Enum.PlayerInteractionType, C_PlayerInteractionManager.IsInteractingWithNpcOfType
        -- some bankers open the character bank as CharacterBanker
        return (IsAt(PIT.Banker) or (PIT.CharacterBanker and IsAt(PIT.CharacterBanker))
            or IsAt(PIT.AccountBanker)) and true or false
    end

    -- One total per item across the bags AND worn gear: equipping, taking off
    -- and equipment set swaps only move an item between the two, so its total
    -- holds and nothing re-flags, while loot still raises it. Slots 1-30 are
    -- gear and profession gear, 31-35 the equipped bags (one item each); a worn
    -- stack (a thrown weapon stack on WoW Forever) counts by its size. The ammo
    -- slot (0) is skipped: it names a type whose ammo is already counted in the
    -- bags.
    -- track: also note the single-item slots (_oneBag, _oneSlot, _oneItem).
    local function TallyItemCounts(track)
        local counts, order = {}, {}
        local n = 0
        for bag = 0, 5 do
            local numSlots = C_Container.GetContainerNumSlots(bag)
            for slot = 1, numSlots do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then
                    if not counts[info.itemID] then order[#order + 1] = info.itemID end
                    counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 0)
                    if track and info.stackCount == 1 then
                        n = n + 1
                        _oneBag[n], _oneSlot[n], _oneItem[n] = bag, slot, info.itemID
                    end
                end
            end
        end
        for slot = INVSLOT_FIRST_EQUIPPED, CONTAINER_BAG_OFFSET + NUM_TOTAL_EQUIPPED_BAG_SLOTS do
            local itemID = GetInventoryItemID("player", slot)
            if itemID then
                if not counts[itemID] then order[#order + 1] = itemID end
                -- an equipped bag is one item, whatever its slot reports (0 on
                -- WoW Forever); any other worn slot holds at least one
                local c = GetInventoryItemCount("player", slot)
                if slot > CONTAINER_BAG_OFFSET or not c or c < 1 then c = 1 end
                counts[itemID] = (counts[itemID] or 0) + c
                if track and c == 1 then
                    n = n + 1
                    _oneBag[n], _oneSlot[n], _oneItem[n] = false, slot, itemID
                end
            end
        end
        _oneN = n
        return counts, order
    end

    -- Splitting a stack only moves items, but the source's count drops a moment
    -- before the new stack shows, and a pass in between would list the item as
    -- new once it does. itemID -> { n = amount split off, low, at = the count and
    -- time of the pass that saw the drop }. Not back within SPLIT_GRACE seconds:
    -- it left the bags (sold, deleted).
    local SPLIT_GRACE = 2
    local _splits = {}
    hooksecurefunc(C_Container, "SplitContainerItem", function(bag, slot, n)
        if type(bag) ~= "number" or bag < 0 or bag > 5 then return end
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if not (info and info.itemID and n) then return end
        local old = _splits[info.itemID]
        -- Auto Split: the piece before may still be on its way
        _splits[info.itemID] = { n = (old and old.at and old.n or 0) + n }
    end)

    -- The known count to compare with, and true while a split's piece is on its way
    local function SplitKnown(itemID, count, known)
        local split = _splits[itemID]
        if not split then return known end
        if split.at and GetTime() - split.at > SPLIT_GRACE then
            _splits[itemID] = nil
            return split.low
        end
        if count < known and count >= known - split.n then
            split.low, split.at = count, split.at or GetTime()
            return known, true
        end
        if split.at or count ~= known then _splits[itemID] = nil end
        return known
    end

    local function SnapshotKnownIDs()
        wipe(_splits)
        local track = CopiesOn(BP())
        _knownItemCounts = TallyItemCounts(track)
        if track then SeedGUIDs() else wipe(_knownItemGUIDs) end
        _lastCounts = nil
        _snapshotReady = true
    end

    -- Turning New Items Only or Show Picked-Up Amount on: the copies carried now
    -- are known, not new.
    function EUI_Bags.SeedRecentCopies()
        if not _snapshotReady or BankOpen() or not CopiesOn(BP()) then return end
        TallyItemCounts(true)
        SeedGUIDs()
    end

    -- The GUID set a flagged item lists, nil for every copy. cur (this pass) is
    -- a set only while CopiesOn() is true and only for an item that does not
    -- stack: it lists the copies new since they were last read, added to those it
    -- already lists. Unknown GUIDs, or no new one, fall back to every copy.
    local function PickedUpCopies(itemID, listed, cur, known)
        if not cur then return nil end
        local old = _knownItemGUIDs[itemID]
        if old == nil and known == 0 then old = _noGUIDs end
        if not old then return nil end
        local set = EUI_Bags._recentCopies[itemID]
        if listed and not set then return nil end
        set = set or {}
        for guid in pairs(cur) do
            if not old[guid] then set[guid] = true end
        end
        if next(set) == nil then return nil end
        return set
    end

    -- Whether cur holds a GUID the known set lacks
    local function HasNewGUID(cur, old)
        if not (cur and old) then return false end
        for guid in pairs(cur) do
            if not old[guid] then return true end
        end
        return false
    end

    -- A rise flags a new pickup; a drop (sold/used/deleted) lowers the known
    -- total so a later re-acquisition below the old peak still registers as
    -- new. Frozen entirely at a bank/warband bank -- depositing and withdrawing
    -- look identical to disposing of and looting, since bag contents are all
    -- this can see. MAIL_CLOSED, BANKFRAME_CLOSED, and
    -- PLAYER_INTERACTION_MANAGER_FRAME_HIDE below silently resync once the
    -- mailbox/bank closes, so none of that traffic falsely flags or evicts
    -- anything.
    --
    -- A mailbox is only half that problem, so it no longer freezes both ways: a
    -- RISE there can only be an item arriving (sending lowers a count, never
    -- raises one), which is what left auction returns landing with no trace.
    -- Drops stay ignored: sent, sold and deleted are indistinguishable.
    local function DetectNewItems()
        if not _snapshotReady or BankOpen() then return end
        local atMail = MailOpen()
        local bp = BP()
        local track = CopiesOn(bp)
        -- Sums stop while Show Picked-Up Amount is off (also after a profile switch)
        if not bp.bagRecentShowGained and next(EUI_Bags._recentGained) then wipe(EUI_Bags._recentGained) end
        local counts, order = TallyItemCounts(track)
        -- GUIDs known from an earlier on-period would go stale while off
        if not track and next(_knownItemGUIDs) then wipe(_knownItemGUIDs) end
        -- A trade's items stay locked in the bags until it completes; then a copy
        -- can arrive as another leaves, so the count holds. In the passes within
        -- TRADE_GRACE after the window closes, the GUIDs of every item that does
        -- not stack are read (TRADE_CLOSED queues one, whatever the event order).
        -- Elsewhere GUIDs are read only for an item whose count changed since the
        -- last pass, or whose known GUIDs are not a set (max stack was unknown, or
        -- the option came on without the setter), so they heal on any pass. A new
        -- GUID in a pass that does not raise the count is an arrival at the
        -- mailbox (drops are ignored there, so a copy sent and another taken bring
        -- the count back to its known peak), in a trade and right after one.
        local swaps = track and TradeJustClosed()
        local last = _lastCounts
        local want, sets
        if track then
            for _, itemID in ipairs(order) do
                local prev = last and (last[itemID] or 0) or (_knownItemCounts[itemID] or 0)
                if MaxStack(itemID) == 1 and (swaps or counts[itemID] ~= prev
                    or type(_knownItemGUIDs[itemID]) ~= "table") then
                    want = want or {}
                    want[itemID] = true
                end
            end
            if want then sets = ReadGUIDs(want) end
        end
        for _, itemID in ipairs(order) do
            local count = counts[itemID]
            local known, splitting = SplitKnown(itemID, count, _knownItemCounts[itemID] or 0)
            -- the item's GUID set: nil if it stacks or was not read, false if a
            -- copy has no GUID or its max stack is not known yet
            local cur
            if want and want[itemID] then
                cur = sets[itemID]
                if cur == nil then cur = {} end
            elseif track and count ~= known and MaxStack(itemID) == nil then
                cur = false
            end
            local swapped = (swaps or atMail or _openItemPanels.trade) and count <= known and HasNewGUID(cur, _knownItemGUIDs[itemID])
            -- New Items Only: more of a stackable item already carried does not
            -- flag. Mail or trade arrivals still do, and so does an item that does
            -- not stack (max stack 1), but only its new copies show.
            if (count > known or swapped) and (not bp.bagRecentNewOnly or known == 0 or atMail
                or _openItemPanels.trade or TradeJustClosed()
                or (MaxStack(itemID) or 0) == 1) then
                -- New, or more of a listed item: either way it is the newest now
                local recent, ro = EUI_Bags._recentItems, EUI_Bags._recentOrder
                local listed = recent[itemID] ~= nil
                if listed then
                    for i = #ro, 1, -1 do
                        if ro[i] == itemID then table.remove(ro, i); break end
                    end
                end
                EUI_Bags._recentCopies[itemID] = PickedUpCopies(itemID, listed, cur, known)
                EUI_Bags._recentSeq = EUI_Bags._recentSeq + 1
                recent[itemID] = EUI_Bags._recentSeq
                ro[#ro + 1] = itemID
                while #ro > RECENT_MAX do
                    local gone = table.remove(ro, 1)
                    recent[gone] = nil
                    EUI_Bags._recentCopies[gone] = nil
                    EUI_Bags._recentGained[gone] = nil
                end
            end
            -- Picked-up amount of a listed stackable: summed since it was listed,
            -- a fresh sum once none were carried.
            if count > known and EUI_Bags._recentItems[itemID] and bp.bagRecentShowGained
                and (MaxStack(itemID) or 1) > 1 then
                local gained = EUI_Bags._recentGained[itemID]
                EUI_Bags._recentGained[itemID] = (known == 0 or gained == nil) and (count - known) or (gained + count - known)
            end
            if not splitting and (not atMail or count > known) then
                _knownItemCounts[itemID] = count
            end
            if cur ~= nil then
                local old = _knownItemGUIDs[itemID]
                if atMail and old and cur then
                    -- drops are ignored at the mailbox: a sent copy stays known
                    for guid in pairs(cur) do old[guid] = true end
                elseif not atMail or count > known or not old then
                    _knownItemGUIDs[itemID] = cur
                end
            end
        end
        -- A picked-up amount never exceeds what is carried (used, sold, banked).
        for itemID, gained in pairs(EUI_Bags._recentGained) do
            local carried = counts[itemID] or 0
            local split = _splits[itemID]
            if gained > carried and not (split and split.at) then
                EUI_Bags._recentGained[itemID] = carried > 0 and carried or nil
            end
        end
        -- Items gone entirely (sold/used/deleted) no longer appear in `counts`;
        -- drop their known peak too. Worn gear is in `counts`, so an equipped
        -- item keeps its peak and taking it off later re-flags nothing.
        -- Skipped at the mailbox for the same reason drops are ignored above: an item
        -- gone from bags there was as likely posted or sent as disposed of, and
        -- dropping its peak would re-flag it as new the moment it came back.
        if not atMail then
            for itemID in pairs(_knownItemCounts) do
                if not counts[itemID] then
                    _knownItemCounts[itemID] = nil
                    _knownItemGUIDs[itemID] = nil
                end
            end
        end
        _lastCounts = track and counts or nil
    end

    -- "Clear" link on the Recent Items headers. Only the tracked set is dropped --
    -- _knownItemCounts already holds each item's current carried total, so nothing
    -- sitting in bags re-flags as new on the next DetectNewItems pass.
    function EUI_Bags:ClearRecentItems()
        wipe(EUI_Bags._recentItems)
        wipe(EUI_Bags._recentOrder)
        wipe(EUI_Bags._recentCopies)
        wipe(EUI_Bags._recentGained)
        if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    end

    -- Whether a view entry (one bag slot) belongs under Recent Items: its item is
    -- listed and, if only some copies are, the slot holds one of them.
    function EUI_Bags.IsRecentEntry(data)
        local itemID = data.info and data.info.itemID
        if not (itemID and EUI_Bags._recentItems[itemID]) then return false end
        local set = EUI_Bags._recentCopies[itemID]
        if not (set and data.bag and data.slot and CopiesOn(BP())) then return true end
        _guidLoc:SetBagAndSlot(data.bag, data.slot)
        if not DoesItemExist(_guidLoc) then return true end
        local guid = GetItemGUID(_guidLoc)
        if not guid or guid == "" then return true end
        return set[guid] == true
    end

    C_Timer.After(1, function() SnapshotKnownIDs() end)

    -- Debounced full refresh: one code path, no stale state. The first paint of a
    -- window stays at 0.1 s. When events kept landing during that window a burst is
    -- under way, so the NEXT windows re-arm on the trailing edge instead (at most
    -- four 0.1 s deferrals): a loot or vendor burst that fires BAG_UPDATE every few
    -- frames rebuilds about twice a second and once more after it settles, instead
    -- of ten times a second for the whole burst. An isolated event is untouched.
    local refreshPending, refreshAgain, refreshDefers, refreshBurst = false, false, 0, false
    EUI_Bags.refreshEnabled = true
    local function FireRefresh()
        if refreshBurst and refreshAgain and refreshDefers < 4 then
            refreshAgain = false
            refreshDefers = refreshDefers + 1
            C_Timer.After(0.1, FireRefresh)
            return
        end
        refreshBurst = refreshAgain
        if EUI_Bags:IsVisible() then
            -- an item-event pass: it may keep the layout hold
            ns.Hold.events.bags = true
            EUI_Bags:RefreshInventory()
            local detach = BP().detachReagentBag or false
            if detach and EUI_BagsReagent:IsVisible() then EUI_BagsReagent:RefreshInventory() end
        end
        refreshPending, refreshAgain, refreshDefers = false, false, 0
    end
    local function ScheduleRefresh()
        if not EUI_Bags.refreshEnabled then return end
        if refreshPending then refreshAgain = true; return end
        refreshPending, refreshAgain, refreshDefers = true, false, 0
        C_Timer.After(0.1, FireRefresh)
    end
    -- A watched tooltip finished loading and changed an item's red tint: repaint.
    EUI_Bags._tintRetry = function()
        if InCombatLockdown() then EUI_Bags._refreshPendingCombat = true; return end
        if EUI_Bags:IsVisible() then ScheduleRefresh() end
    end

    -- Cooldown-only repaint of the shown item buttons, once per frame at most.
    -- Each button keeps the cooldown it was last painted with (_cdS / _cdD, set
    -- by the full refresh too): an item shown twice, in Pinned or Recent Items
    -- and in its category, is two buttons over one slot data table.
    local cooldownQueued = false
    local function PaintCooldownPool(pool)
        for _, btn in pairs(pool) do
            if btn._cdItem and btn.Cooldown and btn:IsVisible() then
                local start, duration, enable = C_Container.GetContainerItemCooldown(btn:GetParent():GetID(), btn:GetID())
                if not (enable and enable ~= 0 and start > 0 and duration > 0) then
                    start, duration = nil, nil
                end
                if start ~= btn._cdS or duration ~= btn._cdD then
                    btn._cdS, btn._cdD = start, duration
                    -- A list row shows a cooldown only on its icon column.
                    if start and (not btn._lvIcon or btn._lvIcon:IsShown()) then
                        if not btn._lvIcon then btn.Cooldown:SetDrawEdge(true) end
                        btn.Cooldown:SetCooldown(start, duration)
                    else
                        btn.Cooldown:Clear()
                    end
                end
            end
        end
    end
    local function PaintCooldowns()
        cooldownQueued = false
        if not EUI_Bags:IsVisible() then return end
        PaintCooldownPool(itemSlots)
        if ns.ListRows then PaintCooldownPool(ns.ListRows) end
    end

    EUI_Bags:RegisterEvent("BAG_UPDATE")
    -- Equipping / unequipping a bag: its BAG_UPDATE can land before the slot
    -- counts change; BAG_UPDATE_DELAYED fires once the whole batch settles
    EUI_Bags:RegisterEvent("BAG_UPDATE_DELAYED")
    EUI_Bags:RegisterEvent("ITEM_LOCK_CHANGED")
    EUI_Bags:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
    -- A keystone's encoded level changing (downgrade on completion, or on reset)
    -- doesn't reliably fire BAG_UPDATE for its slot, so the keystone level text
    -- painted by RefreshInventory goes stale while bags stay open across the
    -- run -- GameTooltip looks correct because it re-queries fresh on every
    -- hover, independent of our repaint cycle. Force a refresh on these too.
    EUI_Bags:RegisterEvent("CHALLENGE_MODE_COMPLETED")
    EUI_Bags:RegisterEvent("CHALLENGE_MODE_RESET")
    -- Lindormi's NPC-dialogue keystone downgrade is the same in-place encoded-
    -- level change as above, just triggered outside any dungeon run -- neither
    -- CHALLENGE_MODE event applies (both are scoped to an active M+ run's
    -- lifecycle). GOSSIP_CLOSED is the generic "an NPC dialogue just ended"
    -- signal and fires reliably around her interaction; it also fires for every
    -- unrelated NPC gossip close, but ScheduleRefresh below is cheap and gated
    -- on bags being visible, so that's a harmless no-op rather than a real cost.
    EUI_Bags:RegisterEvent("GOSSIP_CLOSED")
    -- A skill rank change can flip an item's unusable tint (BagsItemUnusable)
    EUI_Bags:RegisterEvent("SKILL_LINES_CHANGED")
    -- Using an item that is not consumed changes no slot, so only this event
    -- reports its cooldown. Listened to while the bags show.
    EUI_Bags:HookScript("OnShow", function(self) self:RegisterEvent("BAG_UPDATE_COOLDOWN") end)
    -- Set created/renamed/deleted: rebuild split categories / refresh name labels.
    -- Registered only while a set feature is on: zero event cost when disabled
    -- (merged-mode routing stays correct without it -- the lookup rebuilds per
    -- classify pass; the event only serves the split children and name labels).
    function EUI_Bags.UpdateSetEventRegistration()
        if BP().bagSplitSetGearBySet or BP().bagShowSetGearName == true then
            EUI_Bags:RegisterEvent("EQUIPMENT_SETS_CHANGED")
        else
            EUI_Bags:UnregisterEvent("EQUIPMENT_SETS_CHANGED")
        end
    end
    EUI_Bags.UpdateSetEventRegistration()
    -- Replays a refresh that was deferred during combat (secure-button taint guard).
    EUI_Bags:RegisterEvent("PLAYER_REGEN_ENABLED") -- guardrails-allow: combat-deferral by Ellesmere: moved unchanged by the file split
    -- Drives the post-mailbox/bank Recent Items resync (see MailOpen/BankOpen/DetectNewItems above).
    if C_PlayerInteractionManager then
        EUI_Bags:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
    end

    -- Panels that move items one bag slot at a time (see SetItemPanelOpen).
    local ITEM_PANEL_EVENTS = {
        -- No MAIL_SHOW: the Inbox never takes items OUT of bags, so unmerging there churns for
        -- nothing -- only Send Mail matters (hooked below). MAIL_CLOSED is a belt against a stuck flag if the frame vanishes without its OnHide running.
        MAIL_CLOSED           = { "sendmail",  false },
        TRADE_SHOW            = { "trade",     true  },
        TRADE_CLOSED          = { "trade",     false },
        AUCTION_HOUSE_SHOW    = { "auction",   true  },
        AUCTION_HOUSE_CLOSED  = { "auction",   false },
        MERCHANT_SHOW         = { "merchant",  true  },
        MERCHANT_CLOSED       = { "merchant",  false },
        BANKFRAME_OPENED      = { "bank",      true  },
        BANKFRAME_CLOSED      = { "bank",      false },
        GUILDBANKFRAME_OPENED = { "guildbank", true  },
        GUILDBANKFRAME_CLOSED = { "guildbank", false },
    }
    -- pcall belt: RegisterEvent on an unknown event name is a HARD error, and this loop runs
    -- BEFORE the OnEvent wiring below, so one bad name kills StartAddon; a panel lost to a patch rename must degrade to "that panel doesn't unmerge", never a dead bags addon.
    for evt in pairs(ITEM_PANEL_EVENTS) do
        local ok = pcall(EUI_Bags.RegisterEvent, EUI_Bags, evt)
        if not ok then ITEM_PANEL_EVENTS[evt] = nil end
    end

    -- Send Mail is driven off the frame, not MAIL_SHOW, so switching tabs inside an open
    -- mailbox flips the state too. Blizzard_MailFrame loads with no LoadOnDemand, so the frame exists by now; the guard is belt.
    local function HookSendMail(frame)
        if not frame or not frame.HookScript then return end
        local function flip(open)
            if SetItemPanelOpen("sendmail", open) and EUI_Bags:IsVisible() then
                EUI_Bags:RefreshInventory()
            end
        end
        frame:HookScript("OnShow", function() flip(true) end)
        frame:HookScript("OnHide", function() flip(false) end)
        -- Already on the Send Mail tab when hooked (/reload with mailbox open): OnShow already fired, so seed from live state.
        if frame:IsShown() then flip(true) end
    end
    HookSendMail(_G.SendMailFrame)

    -- The saved slot size before the pool is built (out of combat only): a first
    -- bag open in combat could not resize the slots for the whole fight.
    ns.ApplySlotMetrics()
    -- Pre-warm the secure item-button pool out of combat: a ContainerFrameItemButtonTemplate created
    -- in lockdown is tainted (UseContainerItem() blocked in M+/Delves), so build every button we could
    -- need up front and let RefreshInventory only position/show clean ones. Slots the loading-screen
    -- pass already built are skipped; in lockdown this builds nothing and combat end tops it up.
    -- One button per slot here, what the views draw beyond that over the next frames.
    EUI_Bags:WarmSlotPool(nil, true)
    EUI_Bags:QueuePoolWarm()

    -- Seed this character's tracked currencies from Blizzard's on first load
    if EllesmereUIDB and C_CurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo then
        -- Only seed when this character's table is empty: first install, a
        -- fresh profile, or a character whose legacy seed was empty too.
        local co = CurrencyOrder()
        local hasAny = false
        if co then
            for _ in pairs(co) do hasAny = true; break end
        end
        if co and not hasAny then
            local order = 0
            for i = 1, 20 do
                local info = C_CurrencyInfo.GetBackpackCurrencyInfo(i)
                if not info then break end
                order = order + 1
                co[info.currencyTypesID] = order
            end
        end
    end

    -- Snapshot Blizzard's tracked currencies so we can diff on change.
    local _lastBlizzSet = {}
    local function ReadBlizzSet()
        local s = {}
        if C_CurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo then
            for i = 1, 20 do
                local info = C_CurrencyInfo.GetBackpackCurrencyInfo(i)
                if not info then break end
                s[info.currencyTypesID] = true
            end
        end
        return s
    end
    _lastBlizzSet = ReadBlizzSet()

    -- Sync our currency list with Blizzard's currency tab: newly checked added, newly
    -- unchecked removed. Currencies added through our dropdown (never in Blizzard's set) are untouched.
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("TokenFrame.OnTokenWatchChanged", function()
            if not EllesmereUIDB then return end
            local co = CurrencyOrder()
            if not co then return end
            local blizzSet = ReadBlizzSet()
            for cID in pairs(blizzSet) do
                if not co[cID] then
                    local maxOrder = 0
                    for _, ord in pairs(co) do
                        if type(ord) == "number" and ord > maxOrder then maxOrder = ord end
                    end
                    co[cID] = maxOrder + 1
                end
            end
            -- Remove currencies that were in Blizzard's set before but aren't now
            for cID in pairs(_lastBlizzSet) do
                if not blizzSet[cID] then
                    co[cID] = nil
                end
            end
            _lastBlizzSet = blizzSet
            if EUI_Bags:IsVisible() then
                SyncBagFrameToFooter()
            end
            EllesmereUI:RefreshPage()
        end, EUI_Bags)
    end

    -- DetectNewItems: one deferred pass per BAG_UPDATE burst, on the next
    -- frame. Same-frame dedupe alone stranded misses: the first event of a
    -- loot burst can tally before every bag involved is readable, and the
    -- skipped duplicates never re-ran the scan -- an item consumed before the
    -- next bag change (KP studies, planted seeds, learned cosmetics) was then
    -- missed forever. The deferred flush scans once, with the burst settled.
    local _detectQueued = false
    local function _DetectFlush() _detectQueued = false; DetectNewItems() end

    -- A Blizzard bag sort (MultiBag's Sort) only moves items, never changes
    -- what is carried, and its moves fire bag updates over a second or two:
    -- while one runs (on, until the sort's own end turns it off; sorts can
    -- overlap) those updates run no new-item pass, and one pass runs at its
    -- end. An item picked up meanwhile is found by that pass, and the bags
    -- repaint when it lists one.
    local detectHolds, detectSkipped = 0, false
    local function HeldDetectFlush()
        local seq = EUI_Bags._recentSeq
        _DetectFlush()
        if EUI_Bags._recentSeq ~= seq and EUI_Bags:IsVisible() then ScheduleRefresh() end
    end
    function EUI_Bags.HoldNewItemPass(on)
        if on then detectHolds = detectHolds + 1; return end
        if detectHolds == 0 then return end
        detectHolds = detectHolds - 1
        if detectHolds == 0 and detectSkipped then
            detectSkipped = false
            if not _detectQueued then
                _detectQueued = true
                C_Timer.After(0, HeldDetectFlush)
            end
        end
    end

    -- A BAG_UPDATE of a bank container / of the player's bags since the last BAG_UPDATE_DELAYED
    local bankInBatch, bagsInBatch = false, false
    EUI_Bags:SetScript("OnEvent", function(self, event, interactionType, lockSlot)
        if event == "PLAYER_REGEN_ENABLED" then
            -- Combat ended: build any slot the combat guard refused (a /reload in combat, a bag
            -- that grew while locked), shown or not, so the next fight opens a full grid; then
            -- replay any refresh deferred during combat.
            if EUI_Bags._poolShort then
                EUI_Bags._poolShort = nil
                EUI_Bags:WarmSlotPool()
            end
            if EUI_Bags._refreshPendingCombat then
                EUI_Bags._refreshPendingCombat = nil
                if EUI_Bags:IsVisible() then ns.Hold.events.bags = true; EUI_Bags:RefreshInventory() end
                if EUI_BagsReagent:IsVisible() and EUI_BagsReagent.RefreshInventory then
                    EUI_BagsReagent:RefreshInventory()
                end
            end
            return
        end
        if event == "MAIL_CLOSED" or event == "BANKFRAME_CLOSED" then
            -- Legacy belt, doesn't reliably fire on retail; the interaction-
            -- manager HIDE below is the live driver. Settle first: mail's own
            -- delivery, or a bank auto-deposit, can still be landing items just
            -- after close -- and hold detection down through the settle window
            -- too (_snapshotReady gates DetectNewItems), or those in-flight
            -- items would flag against the stale frozen baselines the moment
            -- the interaction check reads closed.
            _snapshotReady = false
            C_Timer.After(0.5, SnapshotKnownIDs)
            -- No return: falls through to the ITEM_PANEL_EVENTS handling below.
        end
        if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
            if interactionType == Enum.PlayerInteractionType.MailInfo
                or interactionType == Enum.PlayerInteractionType.Banker
                or interactionType == Enum.PlayerInteractionType.CharacterBanker
                or interactionType == Enum.PlayerInteractionType.AccountBanker then
                -- Same settle-window hold as the legacy branch above.
                _snapshotReady = false
                C_Timer.After(0.5, SnapshotKnownIDs)
            end
            return
        end
        local panel = ITEM_PANEL_EVENTS[event]
        if panel then
            if event == "TRADE_CLOSED" and CopiesOn(BP()) then
                tradeClosedAt = GetTime()
                -- The pass that looks for swapped copies runs even when the
                -- trade's BAG_UPDATE came before this event.
                if EUI_Bags.refreshEnabled ~= false and not _detectQueued then
                    _detectQueued = true
                    C_Timer.After(0, _DetectFlush)
                end
            end
            -- Tracked even while bags are hidden: the panel that opens them (OpenAllBags) can fire in either order with this event.
            if SetItemPanelOpen(panel[1], panel[2]) and EUI_Bags:IsVisible() then
                EUI_Bags:RefreshInventory()
            end
            -- Sell Junk shows with the merchant (only once the Junk Marker built it)
            if panel[1] == "merchant" and EUI_Bags._junkBtn then EUI_Bags:SyncHeaderIcons() end
            return
        end
        if event == "EQUIPMENT_SETS_CHANGED" then
            -- Invalidate even while hidden: the next open must not classify with
            -- categories built from the old set list.
            EUI_Bags.InvalidateSetCategories()
            if EUI_Bags:IsVisible() then ScheduleRefresh() end
            -- The bank's set names and Item Set Gear too (debounced, shown only)
            local bank = _G.EUI_BankFrame
            if bank and bank.ScheduleRefresh then bank.ScheduleRefresh() end
            return
        end
        if event == "CHALLENGE_MODE_COMPLETED" or event == "CHALLENGE_MODE_RESET"
           or event == "GOSSIP_CLOSED" then
            -- A keystone downgrade here doesn't need a hidden-side invalidation:
            -- the next manual open already forces a full RefreshInventory
            -- (ToggleEUI). This only matters while bags are already visible.
            if EUI_Bags:IsVisible() then ScheduleRefresh() end
            return
        end
        if event == "SKILL_LINES_CHANGED" then
            -- Weapon skill ups land mid-fight: repaint once when combat ends
            if InCombatLockdown() then EUI_Bags._refreshPendingCombat = true; return end
            if EUI_Bags:IsVisible() then ScheduleRefresh() end
            return
        end
        -- A bank container (bag 6 and up on both clients) is nothing the bags
        -- show, count or tally for new items: its updates and item locks (a bank
        -- sort fires them by the dozen) pass the bags by, and so does the end of
        -- a batch that changed no bag of the player's.
        local bankOnlyBatch
        if event == "BAG_UPDATE" then
            if type(interactionType) == "number" and interactionType > 5 then
                bankInBatch = true
                return
            end
            bagsInBatch = true
        elseif event == "BAG_UPDATE_DELAYED" then
            bankOnlyBatch = bankInBatch and not bagsInBatch
            bankInBatch, bagsInBatch = false, false
        elseif event == "ITEM_LOCK_CHANGED" then
            if type(interactionType) == "number" and interactionType > 5 and lockSlot ~= nil then return end
        end
        if event == "BAG_UPDATE" and EUI_Bags.refreshEnabled ~= false and not _detectQueued then
            if detectHolds > 0 then
                detectSkipped = true
            else
                _detectQueued = true
                C_Timer.After(0, _DetectFlush)
            end
        end
        if not EUI_Bags:IsVisible() then
            -- Closed bags draw nothing, but the next open can be in combat: the
            -- button pool follows what they hold now (a bigger bag, new items).
            if event == "BAG_UPDATE_DELAYED" and not bankOnlyBatch then EUI_Bags:QueuePoolWarm() end
            return
        end
        if event == "BAG_UPDATE" or event == "BAG_UPDATE_DELAYED" then
            if event == "BAG_UPDATE_DELAYED" then
                -- Equipped bag icons settle with the batch (bag equip / unequip)
                if EUI_BagsWindow:IsVisible() then EUI_BagsWindow:RefreshBags() end
                if bankOnlyBatch then return end
                -- A refresh the batch's own BAG_UPDATE armed already lands after
                -- it; re-arming would mark every single change as a burst.
                if refreshPending then return end
            end
            if not EUI_Bags.refreshEnabled then return end
            if EUI_Bags._unlockSort then EUI_Bags._unlockSort() end
            ScheduleRefresh()
        elseif event == "ITEM_LOCK_CHANGED" then
            if not EUI_Bags.refreshEnabled then return end
            if EUI_Bags._unlockSort then EUI_Bags._unlockSort() end
            ScheduleRefresh()
        elseif event == "BAG_UPDATE_COOLDOWN" then
            if not cooldownQueued then
                cooldownQueued = true
                C_Timer.After(0, PaintCooldowns)
            end
        elseif event == "CURRENCY_DISPLAY_UPDATE" then
            -- true: a gain may count up (Relaxed Animations)
            SyncBagFrameToFooter(true)
        end
    end)

    EUI_Bags:HookScript("OnHide", function()
        EUI_Bags:UnregisterEvent("BAG_UPDATE_COOLDOWN")
        EUI_BagsWindow:Hide()
        -- Controller cursor: the carried-item watch lives only while the bags are open.
        local watch = EUI_Bags._padCursorWatch
        if watch then
            watch:UnregisterAllEvents()
            EUI_Bags._padPlaceBtn:Hide()
        end
        -- The select modes (pin, assign, Junk Marker) end with the bags: their
        -- click catchers cover the screen (a real close only, not a hidden UI)
        if not EUI_Bags:IsShown() then
            if EUI_Bags._pinSelectMode then ExitPinSelectMode() end
            if EUI_Bags._assignSelectMode then ExitAssignSelectMode() end
        end
        -- Controller cursor: a Back press or a bank close hides the bags
        -- alone, so the detached reagent window goes with them.
        if EUI.PadInUse() and not EUI_Bags:IsShown() then
            EUI_BagsReagent:Hide()
        end
    end)

    EllesmereUI.RegisterEscapeClose(EUI_Bags, { arrive = true, closeAtOnce = true })
end

-------------------------------------------------------------------------------
--  Loader
-------------------------------------------------------------------------------
-- Per loading-screen event, the most the combat-reload pool pass may take (ms). The pass
-- runs in this frame's own handler (its own script budget); whatever it leaves is built at
-- PLAYER_ENTERING_WORLD, still behind the loading screen, then at combat end.
local WINDOW_WARM_MS = 40
local function ReleaseStaleSortMute()
    EllesmereUI.ReleaseStaleHold("Sound_EnableSFX", "EllesmereUIBags")
end
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        EUI_Bags:WarmSlotPool(WINDOW_WARM_MS)
        return
    end
    self:UnregisterEvent("PLAYER_LOGIN")
    -- The sort's sound effects mute, when a session ended with it held (a
    -- reload mid-sort): no sort runs at login, so it goes back, only while the
    -- sound effects still read the mute. Out of combat (some CVars cannot
    -- change in combat): a reload in combat waits for its end.
    if InCombatLockdown() then
        ns.CombatQueue.Defer("staleSortMute", ReleaseStaleSortMute)
    else
        ReleaseStaleSortMute()
    end
    -- Scheduled first, so nothing in the pass below can stop the module from starting.
    C_Timer.After(0.5, function()
        StartAddon()
        EUI_Bags:Hide()
        EUI_BagsReagent:Hide()
    end)
    -- A /reload in combat: the 0.5s start lands after the loading screen, in lockdown, where
    -- the combat guard refuses every slot and the bags would open empty all fight. Timers do
    -- not run during the loading screen, so build the pool here, in it. The guard is
    -- untouched: if it refuses here too, nothing is built and combat end builds the pool.
    -- Normal logins skip this and keep the 0.5s pre-warm.
    local inCombat = UnitAffectingCombat("player")
    if not (issecretvalue and issecretvalue(inCombat)) and inCombat then
        if not EUI_Bags:WarmSlotPool(WINDOW_WARM_MS) and not InCombatLockdown() then
            self:RegisterEvent("PLAYER_ENTERING_WORLD")
        end
    end
end)

-------------------------------------------------------------------------------
--  Shared with EllesmereUIBags_Grid.lua (loads after this file)
-------------------------------------------------------------------------------
function ns.GetSelection() return selectedCategoryIndex, selectedGroupName end
function ns.SetSelection(idx, group) SetSelectedCategoryIndex(idx); SetSelectedGroupName(group) end
ns.SLOT_SIZE, ns.SPACING = SLOT_SIZE, SPACING
ns.itemSlots = itemSlots
ns.itemDragFrame = _itemDragFrame
ns.catHeaders = _catHeaders
ns.expSubHeaders = _expSubHeaders
ns.QUEST_BORDER_COLOR = QUEST_BORDER_COLOR
ns.BagsItemUnusable = BagsItemUnusable
ns.GetFont = GetFont
ns.GetCatTitleSize = GetCatTitleSize
ns.SetInsetBorderThickness = SetInsetBorderThickness
ns.UpdatePawnArrow = UpdatePawnArrow
ns.PreCacheSortFields = PreCacheSortFields
-- Recent Items order in every view: newest pickup first (pickup numbers in
-- EUI_Bags._recentItems), the bag position breaking ties within one item
function ns.RecentCompare(a, b)
    local rec = EUI_Bags._recentItems
    local ra = (a.info and rec[a.info.itemID]) or 0
    local rb = (b.info and rec[b.info.itemID]) or 0
    if ra ~= rb then return ra > rb end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end
ns.VisualSortCompare = VisualSortCompare
ns.MergeDuplicates = MergeDuplicates
ns.RecentGainedItems = I.RecentGainedItems
ns.ApplySavedOrder = ApplySavedOrder
ns.BuildExpansionBuckets = BuildExpansionBuckets
ns.BuildSlotBuckets = BuildSlotBuckets
ns.GetArmorySlotBucket = GetArmorySlotBucket
ns.ArmorySlotGroupingEnabled = ArmorySlotGroupingEnabled
ns.IsArmoryGearCategory = IsArmoryGearCategory
ns.IsGearOnlyGroup = IsGearOnlyGroup
ns.GetOrCreateCatHeader = GetOrCreateCatHeader
ns.GetOrCreateExpSubHeader = GetOrCreateExpSubHeader
ns.ShowRecentClearButton = ShowRecentClearButton
ns.GetOrCreatePinOverlay = GetOrCreatePinOverlay
ns.GetOrCreateAssignOverlay = GetOrCreateAssignOverlay
ns.ResetAssignOverlays = ResetAssignOverlays

-- The start values the copies were built from: nothing may read them again.
I._anyItemPanelOpen, I.selectedCategoryIndex = nil, nil
I.broken = false
