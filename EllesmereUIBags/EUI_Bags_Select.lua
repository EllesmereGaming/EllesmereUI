if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Select.lua
--
--  Pin and Assign selection modes, the Junk Marker and Sell Junk.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local GetItemInfo = C_Item.GetItemInfo
local EUI = EllesmereUI

local BP, GetAccentRGB, GetFont, IsGearItem = I.BP, I.GetAccentRGB, I.GetFont, I.IsGearItem
local IsItemPinned, NormalizePinKey = I.IsItemPinned, I.NormalizePinKey
local SetBagFont, _openItemPanels, PinnedItems = I.SetBagFont, I._openItemPanels, I.PinnedItems
local itemSlots, SetInsetBorderColor = I.itemSlots, I.SetInsetBorderColor
local GetInsetBorderStyle, SetInsetBorderThickness = I.GetInsetBorderStyle, I.SetInsetBorderThickness

-------------------------------------------------------------------------------
--  Pin Selection Mode
-------------------------------------------------------------------------------
local EnterPinSelectMode  -- forward declaration
local ExitPinSelectMode   -- forward declaration
local EnterAssignSelectMode  -- forward declaration

-- The "+" look shared by the pin and assign "+" overlays and the Compact
-- display's drop zones (EllesmereUIBags_Compact.lua): a dimmed button with a
-- "+" that brightens on hover and shows the button's _plusTip.
ns.PIN_PLUS_TIP = "Pin an Item"
ns.ASSIGN_PLUS_TIP = "Assign an item to this category"
do
    local function PlusOnEnter(self)
        if self._plusOff then return end  -- looks like an empty slot (ns.SyncPlusCells)
        self._hover = true
        self.plus:SetTextColor(1, 1, 1, 1)
        EUI.ShowWidgetTooltip(self, self._plusTip)
    end
    local function PlusOnLeave(self)
        self._hover = nil
        self.plus:SetTextColor(1, 1, 1, 0.5)
        EUI.HideWidgetTooltip()
    end
    function ns.CreatePlusButton(parent, tip)
        local ov = CreateFrame("Button", nil, parent)
        ov.bg = ov:CreateTexture(nil, "BACKGROUND")
        ov.bg:SetAllPoints()
        ov.bg:SetColorTexture(0, 0, 0, 0.4)
        ov.plus = ov:CreateFontString(nil, "OVERLAY")
        ov.plus:SetFont(GetFont(), 18, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
        ov.plus:SetPoint("CENTER", 0, 0)
        ov.plus:SetText("+")
        ov.plus:SetTextColor(1, 1, 1, 0.5)
        ov._plusTip = tip
        ov:SetScript("OnEnter", PlusOnEnter)
        ov:SetScript("OnLeave", PlusOnLeave)
        ov:RegisterForDrag("LeftButton")
        return ov
    end
    -- Ends the hover look of a plus button hidden under the mouse (it may get no OnLeave)
    function ns.EndPlusHover(btn)
        if btn._hover then PlusOnLeave(btn) end
    end
end

-- Pins the item on the cursor (the pin "+" overlay, the Compact Pinned drop
-- zone) and refreshes; returns true when the cursor held an item.
function ns.PinCursorItem()
    -- The third return is the item link: pins are keyed by it (NormalizePinKey)
    local cursorType, itemID, cursorLink = GetCursorInfo()
    if cursorType ~= "item" or not itemID then return false end
    local pinned = PinnedItems(true)
    if not pinned then ClearCursor(); return true end
    if not IsItemPinned(pinned, cursorLink, itemID) then
        pinned[NormalizePinKey(cursorLink, itemID)] = IsGearItem(cursorLink) and 1 or 999
        EUI_CategoryManager:OnJunkChanged()
    end
    ClearCursor()
    EUI_Bags:RefreshInventory()
    return true
end

-- Assigns the item on the cursor to the category catKey (the assign "+"
-- overlay, a Compact drop zone) and refreshes; returns true when the cursor held
-- an item. win: the "+" cell's window. In the bank an item from outside it goes
-- in too, and is filed only once it does (no room, a refund kept: left as it was).
function ns.AssignCursorItem(catKey, win)
    local cursorType, itemID = GetCursorInfo()
    if cursorType ~= "item" or not itemID or not catKey then return false end
    local function File()
        EUI_CategoryManager:AssignItem(itemID, catKey)
        ns.RepaintShared()
    end
    if win and win ~= EUI_Bags and win.PlaceHeldItem(File) then return true end
    ClearCursor()
    File()
    return true
end

-- The "+" overlays lie over an empty slot's item button and its overlays (the
-- window's level + 9 to + 15, ns.PinItemButton), so each placement levels them
-- from the window's current level: 100 over a window at level 1
local function OverSlots(ov, win)
    ov:SetFrameLevel((win or EUI_Bags):GetFrameLevel() + 99)
    return ov
end

-- A press or drop on a hidden "+" cell (ns.PlusCellsOn) pins and assigns
-- nothing. It acts as the empty space it looks like: an item from outside the
-- cell's window goes to a free slot, any other stays on the cursor.
local function HiddenPlusPress(self)
    if ns.PlusCellsOn() then return false end
    self._win.PlaceHeldItem()
    return true
end

-- Pin "+" overlay: a click-catcher frame placed over a regular empty slot
local function GetOrCreatePinOverlay()
    if EUI_Bags._pinOverlayBtn then return OverSlots(EUI_Bags._pinOverlayBtn) end
    local ov = ns.CreatePlusButton(EUI_Bags, ns.PIN_PLUS_TIP)
    ov._win = EUI_Bags
    ns.SizeSlot(ov)
    ov:SetScript("OnReceiveDrag", function(self)
        if not HiddenPlusPress(self) then ns.PinCursorItem() end
    end)
    ov:SetScript("OnClick", function(self)
        if HiddenPlusPress(self) then return end
        -- Click-to-place also pins
        if ns.PinCursorItem() then return end
        -- Controller cursor on screen: select mode hit-tests the hidden
        -- pointer, so explain the carry-then-press path instead.
        if EUI.PadCursorShown() then
            EUI.ShowWidgetTooltip(self, EllesmereUI.L("Pick up an item, then press + to pin it"))
            return
        end
        EUI.HideWidgetTooltip()
        -- Select modes raise the item grid: out of combat only
        if InCombatLockdown() then return end
        EnterPinSelectMode()
    end)
    ov:Hide()
    EUI_Bags._pinOverlayBtn = ov
    return OverSlots(ov)
end

-- Assign "+" overlay: click/drag an item to assign to a category; pooled so multiple sections can show one simultaneously.
-- One pool per window (the bags, the bank): a pass hides and reuses only its own window's.
local _assignPools = {}  -- win -> its overlays (n: how many its last pass placed)
local _assignOverlays = { n = 0 }  -- the window being laid out's pool
local _assignOverlayIdx = 0
local _assignWin  -- that window

local function GetOrCreateAssignOverlay()
    _assignOverlayIdx = _assignOverlayIdx + 1
    _assignOverlays.n = _assignOverlayIdx
    if _assignOverlays[_assignOverlayIdx] then return OverSlots(_assignOverlays[_assignOverlayIdx], _assignWin) end
    local ov = ns.CreatePlusButton(EUI_Bags, ns.ASSIGN_PLUS_TIP)
    ov._win = _assignWin or EUI_Bags  -- the pool's window
    ns.SizeSlot(ov)
    local function DoAssign(self)
        if HiddenPlusPress(self) then return end
        if ns.AssignCursorItem(self._assignCatKey, self._win) then return end
        -- No cursor item: enter assign select mode (like pin select)
        if self._assignCatKey then
            -- Controller cursor on screen: select mode hit-tests the hidden
            -- pointer, so explain the carry-then-press path instead.
            if EUI.PadCursorShown() then
                EUI.ShowWidgetTooltip(self, EllesmereUI.L("Pick up an item, then press + to add it to this category"))
                return
            end
            EUI.HideWidgetTooltip()
            -- Select modes raise the item grid: out of combat only
            if InCombatLockdown() then return end
            EnterAssignSelectMode(self._assignCatKey)
        end
    end
    ov:SetScript("OnReceiveDrag", DoAssign)
    ov:SetScript("OnClick", DoAssign)
    ov:Hide()
    _assignOverlays[_assignOverlayIdx] = ov
    return OverSlots(ov, _assignWin)
end

-- A window's pass starts: its pool's overlays hide, and the pass fills that pool
local function ResetAssignOverlays(win)
    win = win or EUI_Bags
    local pool = _assignPools[win]
    if not pool then pool = { n = 0 }; _assignPools[win] = pool end
    for i = 1, pool.n do pool[i]:Hide() end
    pool.n = 0
    _assignOverlays, _assignOverlayIdx, _assignWin = pool, 0, win
end

-- Show + Cells (bagPlusCells): nil = always, "shift" = while Shift is held,
-- "drag" = only while the cursor holds an item, "never". With "shift" an item on the
-- cursor does not show them, so a split stack is not assigned by accident. A
-- hidden cell keeps its place and its mouse (the slot button under it never
-- takes the click) and looks like an empty slot; with Close Up While Hidden
-- (bagPlusCellsCollapse) the layout leaves it out and lays out again when it
-- shows. "never" always leaves it out.
function ns.PlusCellsOn()
    local mode = BP().bagPlusCells
    if mode == "shift" then return IsShiftKeyDown() and true or false end
    if mode == "drag" then return GetCursorInfo() == "item" end
    return mode ~= "never"
end

local function PlusLook(ov, on)
    ov._plusOff = (not on) or nil
    ov.plus:SetShown(on)
    ov.bg:SetShown(on)
    if not on then ns.EndPlusHover(ov) end
end

-- Whether the layout places the "+" cells: shown, or hidden in their room
function ns.PlusCellsPlaced()
    local p = BP()
    if p.bagPlusCells == "never" then return false end
    return p.bagPlusCellsCollapse ~= true or ns.PlusCellsOn()
end

-- Listens for Shift only in While Holding Shift with a window open (closing:
-- the window whose OnHide asks)
local plusKeyWatch
function ns.WatchPlusKey(closing)
    local want = false
    if BP().bagPlusCells == "shift" then
        for _, w in ipairs(ns.Windows) do
            if w ~= closing and w:IsVisible() then want = true; break end
        end
    end
    if want then
        if not plusKeyWatch then
            plusKeyWatch = CreateFrame("Frame")
            plusKeyWatch:SetScript("OnEvent", function(_, _, key)
                if key == "LSHIFT" or key == "RSHIFT" then ns.SyncPlusCells() end
            end)
        end
        plusKeyWatch:RegisterEvent("MODIFIER_STATE_CHANGED")
    elseif plusKeyWatch then
        plusKeyWatch:UnregisterEvent("MODIFIER_STATE_CHANGED")
    end
end

-- Paints the placed pin and assign cells for the current mode, cursor and
-- Shift; a layout drawn without them (or with them) for another state lays
-- out again (win._plusLaidOut: whether the window's last Grid pass placed its
-- "+" cells, nil when its view has none)
function ns.SyncPlusCells()
    ns.WatchPlusKey()  -- the option or the profile may have changed
    ns.CompactZonesSync()
    local on = ns.PlusCellsOn()
    local placed, again = ns.PlusCellsPlaced(), false
    for _, w in ipairs(ns.Windows) do
        if w._plusLaidOut ~= nil and w._plusLaidOut ~= placed then
            w._plusLaidOut = nil
            if w:IsVisible() then
                again = true
                w:RefreshInventory()
            end
        end
    end
    if again then return end  -- those passes came through here
    for _, pool in pairs(_assignPools) do
        for i = 1, pool.n do PlusLook(pool[i], on) end
    end
    local pin = EUI_Bags._pinOverlayBtn
    if pin then PlusLook(pin, on) end
end

ExitPinSelectMode = function()
    EUI_Bags._pinSelectMode = false
    local cf = EUI_Bags._pinCatcher
    if cf then
        cf:UnregisterEvent("PLAYER_REGEN_DISABLED")
        cf:Hide()
    end
    local ov = EUI_Bags._pinOverlay
    if ov then
        ov:EnableMouse(false)
        if not ov._fadeOut then
            local fg = ov:CreateAnimationGroup()
            local a = fg:CreateAnimation("Alpha")
            a:SetFromAlpha(1); a:SetToAlpha(0); a:SetDuration(0.15)
            fg:SetScript("OnFinished", function() ov:Hide(); ov:SetAlpha(1) end)
            ov._fadeOut = fg
        end
        ov._fadeOut:Play()
    end
    local sf = EUI_Bags._scrollFrame
    if sf then sf:SetFrameStrata(EUI_Bags:GetFrameStrata()) end
end

-- Repaints an open bank (RefreshBank returns while it is closed), so the
-- search filter and Junk Marker changes show in both windows
function ns.RefreshOpenBank()
    local bank = _G.EUI_BankFrame
    if bank then bank:RefreshBank() end
end

-- whether the open bank shows the Warband's side (the bags then dim what it
-- cannot take)
function ns.WarbandShown()
    local bank = _G.EUI_BankFrame
    return bank and bank:IsVisible() and bank.IsWarbandView and bank:IsWarbandView() and true or false
end

-- a change to what the windows share (the categories, their groups, order,
-- collapse, filing and looks): on the next frame every open one repaints once
-- (the bags, the bank, the detached reagent bag, the customization panel),
-- however many changes this frame makes. Nothing while none is open.
local repaintQueued = false
local function RepaintOpen()
    repaintQueued = false
    for _, w in ipairs(ns.Windows) do
        if w:IsVisible() then w:RefreshInventory() end
    end
    if EUI_BagsReagent:IsVisible() then EUI_BagsReagent:RefreshInventory() end
    if ns.RepaintVisibility then ns.RepaintVisibility() end
end
function ns.RepaintShared()
    if repaintQueued then return end
    local open = EUI_BagsReagent:IsVisible()
    for _, w in ipairs(ns.Windows) do open = open or w:IsVisible() end
    if not open then return end
    repaintQueued = true
    C_Timer.After(0, RepaintOpen)
end

-------------------------------------------------------------------------------
--  Assign Selection Mode: dim the screen, click an item to assign it to a category (mirrors Pin Selection Mode).
-------------------------------------------------------------------------------
local _assignSelectCatKey = nil

local function ExitAssignSelectMode()
    local wasJunk = EUI_Bags._junkMode
    EUI_Bags._assignSelectMode = false
    EUI_Bags._junkMode = nil
    _assignSelectCatKey = nil
    local cf = EUI_Bags._assignCatcher
    if cf then
        cf._clearHover()
        cf:UnregisterEvent("PLAYER_REGEN_DISABLED")
        cf:Hide()
    end
    local ov = EUI_Bags._assignOverlay
    if ov then
        ov:EnableMouse(false)
        if not ov:IsVisible() then
            -- Hidden with the bags: nothing to fade out
            if ov._fadeIn then ov._fadeIn:Stop() end
            ov:Hide()
            ov:SetAlpha(1)
        else
            if not ov._fadeOut then
                local fg = ov:CreateAnimationGroup()
                local a = fg:CreateAnimation("Alpha")
                a:SetFromAlpha(1); a:SetToAlpha(0); a:SetDuration(0.15)
                fg:SetScript("OnFinished", function() ov:Hide(); ov:SetAlpha(1) end)
                ov._fadeOut = fg
            end
            ov._fadeOut:Play()
        end
    end
    local sf = EUI_Bags._scrollFrame
    if sf then sf:SetFrameStrata(EUI_Bags:GetFrameStrata()) end
    local bank = _G.EUI_BankFrame
    if bank and bank._assignRaised then
        bank._assignRaised = nil
        bank._scrollFrame:SetFrameStrata(bank:GetFrameStrata())
    end
    -- The coins mark mode put on junk items go
    if wasJunk then ns.PaintJunkModeMarks() end
    -- The coin goes back into the header's layer and takes its own clicks again
    local coin = wasJunk and EUI_Bags._junkBtn
    if coin then
        coin:SetFrameStrata(EUI_Bags:GetFrameStrata())
        coin:SetFrameLevel(coin:GetParent():GetFrameLevel() + 1)
        coin:SetMouseClickEnabled(true)
    end
end

-- Select modes' hit-test: the shown grid slot or list row under the cursor,
-- only over the scroll frame (rows scrolled out of view stay shown under the
-- header, the footer or outside the window; the scroll frame only clips them).
-- Cursor / each button's OWN effective scale: GetRect() is in button units.
-- withBank (mark and assign modes): the open bank's slots and rows count too,
-- under its own scroll frame; the bags win where the two open windows overlap.
function ns.SelectSlotUnderCursor(withBank)
    if ns.OfflineUp and ns.OfflineUp() then return nil end  -- an alt's items aren't real slots
    local sf = EUI_Bags._scrollFrame
    local pool, rows = itemSlots, ns.ListRows
    if not (sf and sf:IsVisible() and sf:IsMouseOver()) then
        local bank = withBank and _G.EUI_BankFrame
        local bsf = bank and bank:IsShown() and bank._scrollFrame
        if not (bsf and bsf:IsMouseOver()) then return nil end
        if ns.BankOfflineUp and ns.BankOfflineUp() then return nil end
        pool, rows = bank._bankSlots, bank._bankRows
    end
    local rawCx, rawCy = GetCursorPosition()
    for _ = 1, 2 do
        for _, btn in pairs(pool) do
            if btn:IsShown() and btn:GetParent():IsShown() then
                local es = btn:GetEffectiveScale()
                local cx, cy = rawCx / es, rawCy / es
                local l, b, w, h = btn:GetRect()
                if l and b and w and h and cx >= l and cx <= l + w and cy >= b and cy <= b + h then
                    return btn
                end
            end
        end
        pool = rows
        if not pool then break end
    end
    return nil
end

-- Mark mode going on or off: the coin on every shown junk item, in the bags
-- and the open bank (on while the mode is; off again after it, except where
-- Show Coin Icon keeps it on the grid slots). One pass per switch.
local function MarkJunkPool(pool, optCoin)
    if not pool then return end
    local marking = EUI_Bags._junkMode
    local keep = marking or (optCoin and BP().bagShowJunkCoin == true)
    for _, btn in pairs(pool) do
        if (marking or btn._junkCoin) and btn:IsShown() and btn:GetParent():IsShown() then
            local bag, slot = btn:GetParent():GetID(), btn:GetID()
            local id = keep and C_Container.GetContainerItemID(bag, slot)
            ns.PaintJunkCoin(btn, id and EUI_CategoryManager:IsJunk(id, nil, nil, C_Container.GetContainerItemLink(bag, slot), bag, slot) or false)
        end
    end
end
function ns.PaintJunkModeMarks()
    MarkJunkPool(itemSlots, true)
    MarkJunkPool(ns.ListRows)
    local bank = _G.EUI_BankFrame
    if bank and bank:IsShown() and not (ns.BankOfflineUp and ns.BankOfflineUp()) then
        MarkJunkPool(bank._bankSlots, true)
        MarkJunkPool(bank._bankRows)
    end
end

-- junk: Junk Marker mode -- clicks toggle marks, the mode stays open, and only
-- the bag window dims (the "+" assign dims the whole screen).
EnterAssignSelectMode = function(catKey, junk)
    if ns.OfflineUp and ns.OfflineUp() then return end  -- nothing live to pick while an alt or bank is up
    EUI_Bags._assignSelectMode = true
    EUI_Bags._junkMode = junk or nil
    _assignSelectCatKey = catKey

    local cacheKey = junk and "_assignOverlayBag" or "_assignOverlayFull"
    if not EUI_Bags[cacheKey] then
        local ov = CreateFrame("Frame", nil, junk and EUI_Bags or UIParent)
        if junk then
            -- The bag's own strata: the item grid rides the scroll frame, raised
            -- to FULLSCREEN_DIALOG below, so only the bag behind the items dims.
            ov:SetFrameStrata(EUI_Bags:GetFrameStrata())
            ov:SetFrameLevel(EUI_Bags:GetFrameLevel() + 20)
            ov:SetAllPoints(EUI_Bags)
        else
            ov:SetFrameStrata("FULLSCREEN_DIALOG")
            ov:SetFrameLevel(0)
            ov:SetAllPoints(UIParent)
        end
        ov:EnableMouse(true)
        ov.bg = ov:CreateTexture(nil, "BACKGROUND")
        ov.bg:SetAllPoints()
        ov.bg:SetColorTexture(0, 0, 0, 0.6)
        ov:SetScript("OnMouseDown", function() ExitAssignSelectMode() end)
        -- Escape (and controller Back) ends the mode before closing the bags,
        -- through the escape proxy: the overlay takes no keyboard input
        EllesmereUI.RegisterEscapeClose(ov, { notOwned = true, onEscape = function() ExitAssignSelectMode() end })
        EUI_Bags[cacheKey] = ov
    end
    EUI_Bags._assignOverlay = EUI_Bags[cacheKey]
    local ov = EUI_Bags._assignOverlay
    -- A fade-out still running from a quick exit would hide the dim mid-mode,
    -- and the exit turned its mouse off
    if ov._fadeOut then ov._fadeOut:Stop() end
    ov:EnableMouse(true)
    ov:SetAlpha(0)
    ov:Show()
    if not ov._fadeIn then
        local fg = ov:CreateAnimationGroup()
        local a = fg:CreateAnimation("Alpha")
        a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.15)
        fg:SetScript("OnFinished", function() ov:SetAlpha(1) end)
        ov._fadeIn = fg
    end
    ov._fadeIn:Play()

    -- Raise scroll frame above overlay
    local sf = EUI_Bags._scrollFrame
    if sf then sf:SetFrameStrata("FULLSCREEN_DIALOG") end
    -- Assigning takes the open bank's items too (Junk Marker leaves the bank undimmed)
    local bank = not junk and _G.EUI_BankFrame
    if bank and bank:IsShown() and bank._scrollFrame then
        bank._scrollFrame:SetFrameStrata("FULLSCREEN_DIALOG")
        bank._assignRaised = true
    end

    local FindBtnUnderCursor = ns.SelectSlotUnderCursor

    -- Click catcher with hover highlight
    if not EUI_Bags._assignCatcher then
        local cf = CreateFrame("Frame", nil, UIParent)
        cf:SetFrameStrata("FULLSCREEN_DIALOG")
        cf:SetFrameLevel(500)
        cf:EnableMouse(true)
        -- Combat ends the mode (registered only while it is on)
        cf:SetScript("OnEvent", function() ExitAssignSelectMode() end)

        local hoverOv = cf:CreateTexture(nil, "OVERLAY")
        hoverOv:SetColorTexture(1, 1, 1, 0.4)
        hoverOv:Hide()
        local hoveredBtn = nil
        local savedR, savedG, savedB, savedA, savedBrdSize

        local function ClearHover()
            if hoveredBtn then
                if savedR then SetInsetBorderColor(hoveredBtn, savedR, savedG, savedB, savedA) end
                if savedBrdSize then SetInsetBorderThickness(hoveredBtn, savedBrdSize) end
            end
            hoveredBtn = nil
            savedR = nil
            savedBrdSize = nil
            hoverOv:ClearAllPoints()
            hoverOv:Hide()
        end
        cf._clearHover = ClearHover

        -- Re-tests only when the cursor or the scroll moved, or on a show
        -- (_hoverDirty); the wheel scrolls under a still cursor
        local lastX, lastY, lastScroll, lastBankScroll
        cf:SetScript("OnUpdate", function(self)
            local x, y = GetCursorPosition()
            local sf = EUI_Bags._scrollFrame
            local s = sf and sf:GetVerticalScroll() or 0
            local bsf = _G.EUI_BankFrame and _G.EUI_BankFrame._scrollFrame
            local bs = bsf and bsf:GetVerticalScroll() or 0
            if x == lastX and y == lastY and s == lastScroll and bs == lastBankScroll and not self._hoverDirty then return end
            lastX, lastY, lastScroll, lastBankScroll = x, y, s, bs
            self._hoverDirty = nil
            local btn = FindBtnUnderCursor(true)
            if btn == hoveredBtn then return end
            ClearHover()
            if btn and btn.icon and btn.icon:IsShown() then
                savedR, savedG, savedB, savedA, savedBrdSize = GetInsetBorderStyle(btn)
                if savedR then
                    local ar, ag, ab = GetAccentRGB()
                    SetInsetBorderColor(btn, ar, ag, ab, 1)
                    local PP = EUI and EUI.PP
                    local px2 = ((PP and PP.mult) or 1) * 2
                    SetInsetBorderThickness(btn, px2)
                end
                hoverOv:ClearAllPoints()
                hoverOv:SetAllPoints(btn)
                hoverOv:Show()
                hoveredBtn = btn
            end
        end)

        cf:SetScript("OnMouseDown", function(self, button)
            if button == "RightButton" then ClearHover(); ExitAssignSelectMode(); return end
            local junkMode = EUI_Bags._junkMode
            -- Junk Marker: a click on the coin ends the mode, on its release
            -- (OnMouseUp below), so the press does nothing here
            local coin = junkMode and EUI_Bags._junkBtn
            if coin and coin:IsShown() and coin:IsMouseOver() then return end
            -- Junk Marker: the close button still closes the bags
            if junkMode and EUI_Bags._closeBtn and EUI_Bags._closeBtn:IsMouseOver() then
                ExitAssignSelectMode()
                EUI_Bags._closeBtn:Click()
                return
            end
            -- Junk Marker: the open bank is part of the mode (its items are
            -- marked like the bags'), and its close button still closes it
            local bank = junkMode and _G.EUI_BankFrame
            if bank and not bank:IsShown() then bank = nil end
            if bank and bank._closeBtn and bank._closeBtn:IsMouseOver() then
                ExitAssignSelectMode()
                bank._closeBtn:Click()
                return
            end
            local btn = FindBtnUnderCursor(true)
            if btn then
                local bagID = btn:GetParent():GetID()
                local slotID = btn:GetID()
                if bagID and slotID and slotID > 0 then
                    local info = C_Container.GetContainerItemInfo(bagID, slotID)
                    if info and info.itemID and _assignSelectCatKey then
                        if junkMode then
                            -- The item moves into Junk (or back out) at once, in the
                            -- bags and an open bank; the mode stays on, and the hover
                            -- is tested again for what now lies under the cursor
                            ClearHover()
                            EUI_CategoryManager:ToggleJunk(info.itemID)
                            EUI_Bags:RefreshInventory()
                            ns.RefreshOpenBank()
                            self._hoverDirty = true
                        else
                            ClearHover()
                            EUI_CategoryManager:AssignItem(info.itemID, _assignSelectCatKey)
                            ExitAssignSelectMode()
                            ns.RepaintShared()
                        end
                        return
                    end
                end
            end
            -- Junk Marker: a click on empty bag or bank space keeps the mode;
            -- anywhere outside the two windows, right-click or Esc ends it
            if junkMode and (EUI_Bags:IsMouseOver() or (bank and bank:IsMouseOver())) then return end
            ClearHover()
            ExitAssignSelectMode()
        end)

        -- Junk Marker: the coin's click. In the mode the coin takes no
        -- clicks of its own (they come here whatever its frame level is at
        -- that moment), and the release over it ends the mode.
        cf:SetScript("OnMouseUp", function(_, button)
            if button ~= "LeftButton" or not EUI_Bags._junkMode then return end
            local coin = EUI_Bags._junkBtn
            if coin and coin:IsShown() and coin:IsMouseOver() then
                ClearHover()
                ExitAssignSelectMode()
            end
        end)

        cf:SetAllPoints(UIParent)
        cf:Hide()
        EUI_Bags._assignCatcher = cf
    end
    local cf = EUI_Bags._assignCatcher
    cf._hoverDirty = true
    cf:RegisterEvent("PLAYER_REGEN_DISABLED")
    cf:Show()
    -- Junk Marker: the coin stays bright above the dim. Its clicks go to the
    -- catcher while the mode is on (a click on it ends the mode there);
    -- its hover and tooltip stay its own.
    local coin = junk and EUI_Bags._junkBtn
    if coin then
        coin:SetFrameStrata("FULLSCREEN_DIALOG")
        coin:SetFrameLevel(cf:GetFrameLevel() + 1)
        coin:SetMouseClickEnabled(false)
    end
    -- Every junk item shows its coin while the mode is on
    if junk then ns.PaintJunkModeMarks() end
end

-------------------------------------------------------------------------------
--  Junk Marker: the header coin (mark mode) and Sell Junk (at merchants). Both
--  buttons are built on the first enable; nothing exists while it is off.
-------------------------------------------------------------------------------
do
local function BuildButtons()
    local header = EUI_Bags._bagsBtn:GetParent()
    -- Placed by SyncHeaderIcons, left of the next shown header icon
    local junk = CreateFrame("Button", nil, header)
    junk:SetSize(22, 22)
    -- Our own coin art (the item badge and the Junk category keep the game's
    -- coin). It sits inside a thin margin: drawn 24 px, the coin fills the button
    junk.icon = junk:CreateTexture(nil, "OVERLAY")
    junk.icon:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\gold.png")
    junk.icon:SetSize(24, 24)
    junk.icon:SetPoint("CENTER")
    junk.icon:SetAlpha(0.9)
    junk:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Click items to mark or unmark them as junk."))
    end)
    junk:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)
    junk:SetScript("OnClick", function(self)
        EUI.HideWidgetTooltip()
        -- Mark mode on: the coin ends it
        if EUI_Bags._junkMode then ExitAssignSelectMode(); return end
        if InCombatLockdown() then return end
        -- An item on the cursor: mark or unmark that one
        local cursorType, itemID = GetCursorInfo()
        if cursorType == "item" and itemID then
            EUI_CategoryManager:ToggleJunk(itemID)
            ClearCursor()
            EUI_Bags:RefreshInventory()
            ns.RefreshOpenBank()
            return
        end
        -- Controller cursor on screen: mark mode hit-tests the hidden
        -- pointer, so explain the carry-then-press path instead.
        if EUI.PadCursorShown() then
            EUI.ShowWidgetTooltip(self, EllesmereUI.L("Pick up an item, then press the coin to mark it as junk"))
            return
        end
        EnterAssignSelectMode(EUI_CategoryManager.JUNK_KEY, true)
    end)
    -- A double-click is one press: its second click runs this instead of
    -- OnClick, which would end the mode the first click started
    junk:SetScript("OnDoubleClick", function() end)
    EUI_Bags._junkBtn = junk

    local sell = CreateFrame("Button", nil, header)
    sell:SetPoint("RIGHT", junk, "LEFT", -6, 0)
    local bg = sell:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.4)
    sell.label = sell:CreateFontString(nil, "OVERLAY")
    SetBagFont(sell.label, 10)
    sell.label:SetPoint("CENTER")
    sell.label:SetText(EllesmereUI.L("Sell Junk"))
    sell.label:SetTextColor(0.85, 0.82, 0.55)
    -- Sized to its label (translations run longer)
    sell:SetSize(math.max(58, math.ceil(sell.label:GetStringWidth()) + 14), 18)
    sell:SetScript("OnEnter", function(self)
        self.label:SetTextColor(1, 0.96, 0.66)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Sells all your junk items."))
    end)
    sell:SetScript("OnLeave", function(self)
        self.label:SetTextColor(0.85, 0.82, 0.55)
        EUI.HideWidgetTooltip()
    end)
    sell:SetScript("OnClick", function()
        EUI.HideWidgetTooltip()
        EUI_Bags:SellJunk()
    end)
    EUI_Bags._sellJunkBtn = sell
end

-- WoW Forever's Keyring Icon: opens the keyring popup above itself
-- (EUI_Bags_Keyring.lua), for players who hide the bag bar. Built on the
-- first enable, wearing the bag bar keyring button's own glyph.
local function BuildKeyringButton()
    local b = CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(24, 24)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(19, 19)
    b.icon:SetPoint("CENTER")
    b.icon:SetAlpha(0.9)
    -- The gold rim of the bag slot buttons, matching Show Bags' bag-main art
    if C_Texture.GetAtlasInfo("bag-border") then
        b.rim = b:CreateTexture(nil, "OVERLAY")
        b.rim:SetAllPoints()
        b.rim:SetAtlas("bag-border")
        b.rim:SetAlpha(0.9)
    end
    local kb = _G.KeyRingButton
    local src = _G.KeyRingButtonIconTexture
    if not (src and src.GetTexture and src:GetTexture()) then
        src = kb and kb.GetNormalTexture and kb:GetNormalTexture()
    end
    local atlas = src and src.GetAtlas and src:GetAtlas()
    if atlas then
        b.icon:SetAtlas(atlas)
    elseif src and src:GetTexture() then
        b.icon:SetTexture(src:GetTexture())
        b.icon:SetTexCoord(src:GetTexCoord())
    else
        b.icon:SetTexture("Interface\\Buttons\\UI-Button-KeyRing")
        b.icon:SetTexCoord(0, 0.5625, 0, 0.609375)
    end
    b:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        if self.rim then self.rim:SetAlpha(1) end
        -- The client's own word for it, in the client's language
        EUI.ShowWidgetTooltip(self, _G.KEYRING or "Keyring")
    end)
    b:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        if self.rim then self.rim:SetAlpha(0.9) end
        EUI.HideWidgetTooltip()
    end)
    b:SetScript("OnClick", function(self)
        EUI.HideWidgetTooltip()
        if ns.ToggleKeyringWindow then ns.ToggleKeyringWindow(self) end
    end)
    EUI_Bags._keyringBtn = b
end

-- The header's icons (Top Bar Icons), right to left from the search box:
-- Sort, Show Bags, Quick Actions, the Junk Marker's coin and WoW Forever's Keyring, each
-- shown one left of the next shown one; Sell Junk sits left of the coin while a merchant is open, and
-- mark mode ends when the Junk Marker goes off. Hidden icons keep a point (the
-- bags overview window hangs from Show Bags). Run at header build, by the
-- options dropdown, on profile changes and on merchant open / close.
function EUI_Bags:SyncHeaderIcons()
    local bags = self._bagsBtn
    if not bags then return end
    local p = BP()
    local prev, gap = self._searchBox, 13
    local sortOn = p.bagShowSortIcon ~= false
    self._sortBtn:SetShown(sortOn)
    local forever = ns.BagsForever()
    if sortOn or forever then prev, gap = self._sortBtn, 6 end
    -- Lock Item Positions (EllesmereUIBags_SortLock.lua), off by default: beside Sort
    local sortLock = ns.SyncSortLockIcon and ns.SyncSortLockIcon(prev, gap)
    if sortLock then prev, gap = sortLock, 6 end
    local bagsOn = p.bagShowBagsIcon ~= false
    bags:ClearAllPoints()
    bags:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
    bags:SetShown(bagsOn)
    if bagsOn then
        prev, gap = bags, 6
    else
        EUI_BagsWindow:Hide()  -- opened only from Show Bags
    end
    -- Quick Actions (EllesmereUIBags_QuickActions.lua), off by default
    local quick = ns.SyncQuickActionsIcon(prev, gap)
    if quick then prev, gap = quick, 6 end
    -- Protected Items (EllesmereUIBags_Protect.lua), off by default
    local protect = ns.SyncProtectIcon and ns.SyncProtectIcon(prev, gap)
    if protect then prev, gap = protect, 6 end
    local junkOn = EUI_CategoryManager:IsJunkMarkerEnabled()
    if junkOn and not self._junkBtn then BuildButtons() end
    if self._junkBtn then
        self._junkBtn:ClearAllPoints()
        self._junkBtn:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
        self._junkBtn:SetShown(junkOn)
        self._sellJunkBtn:SetShown(junkOn and _openItemPanels.merchant == true)
    end
    local edge = prev
    if junkOn and self._junkBtn then
        edge = self._sellJunkBtn:IsShown() and self._sellJunkBtn or self._junkBtn
    end
    -- Keyring (WoW Forever only), on by default
    local keyOn = EUI.IS_FOREVER == true and p.bagShowKeyringIcon ~= false
    if keyOn and not self._keyringBtn then BuildKeyringButton() end
    if self._keyringBtn then
        self._keyringBtn:ClearAllPoints()
        self._keyringBtn:SetPoint("RIGHT", edge, "LEFT", -6, 0)
        self._keyringBtn:SetShown(keyOn)
        if keyOn then edge = self._keyringBtn end
    end
    if not keyOn and self._keyringWin then self._keyringWin:Hide() end
    -- Delete Extra Soul Shards (WoW Forever warlocks), off by default
    local shard = ns.SyncShardIcon and ns.SyncShardIcon(edge)
    if shard then edge = shard end
    -- Low Reagent Warning (WoW Forever), off by default
    local reagent = ns.SyncReagentIcon and ns.SyncReagentIcon(edge)
    if reagent then edge = reagent end
    -- Old Conjured Items (WoW Forever mages), off by default
    local conj = ns.SyncConjuredIcon and ns.SyncConjuredIcon(edge)
    if conj then edge = conj end
    -- The leftmost shown icon bounds the search on Forever and the title on EUI.
    if forever then
        local search, header = self._searchBox, bags:GetParent()
        search:ClearAllPoints()
        search:SetPoint("LEFT", header, "TOPLEFT", header._foreverSearchX, header._foreverToolsY)
        search:SetPoint("RIGHT", edge, "LEFT", -6, 0)
    end
    if not junkOn and self._junkMode then ExitAssignSelectMode() end
    if not forever then
        self._hdrEdge = edge
        self:FitHeaderText()
    end
end

-- Did the player leave this bag out of junk selling (Blizzard's bag menu)?
local function JunkSaleOff(bag)
    if bag == 0 then return C_Container.GetBackpackSellJunkDisabled() end
    return C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.ExcludeJunkSell)
end

-- The slots one Sell Junk sweep may sell, gathered once as bag * 1000 + slot
-- (ids holds each one's itemID): marked or grey junk worth something, outside
-- WoW Forever's special bags, equipment sets and pins, and not still
-- refundable (Blizzard's own right-click never sells those without asking, and
-- a fresh purchase of a marked item would otherwise go unasked). Returns how
-- many junk items it kept back (the summary counts them as not sold).
-- A bag left out of junk selling keeps its greys, uncounted: only items marked
-- as junk by hand sell from it.
-- greys: every grey that is junk (IsGreyJunk) instead of what the Junk Marker
-- calls junk (Auto Sell Junk with the marker off, see EllesmereUIQoL).
local function GatherJunkSlots(slots, ids, greys)
    local special = ns.SpecialBags()
    local setGear = EUI_CategoryManager:GetSetGearLookup()
    local pinned = PinnedItems()
    local kept = 0
    EUI_CategoryManager:BeginFiling()
    for bag = 0, 5 do
        if not (special and special[bag]) then
            local markedOnly = JunkSaleOff(bag)
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local junk = info and info.itemID and (greys
                    and info.quality == Enum.ItemQuality.Poor
                        and EUI_CategoryManager:IsGreyJunk(info.itemID, nil, info.hyperlink, bag, slot)
                    or not greys and EUI_CategoryManager:IsJunk(info.itemID, info.quality, nil, info.hyperlink, bag, slot))
                if junk and markedOnly then
                    junk = not greys and EUI_CategoryManager:GetAssignment(info.itemID) == EUI_CategoryManager.JUNK_KEY
                end
                if junk then
                    local keep = info.hasNoValue or setGear[bag * 1000 + slot]
                        or (pinned and IsItemPinned(pinned, info.hyperlink, info.itemID))
                    if not keep then
                        local p = C_Container.GetContainerItemPurchaseInfo(bag, slot, false)
                        keep = p and p.refundSeconds and p.refundSeconds > 0
                    end
                    if keep then
                        kept = kept + 1
                    else
                        slots[#slots + 1] = bag * 1000 + slot
                        ids[#ids + 1] = info.itemID
                    end
                end
            end
        end
    end
    EUI_CategoryManager:EndFiling()
    return kept
end

-- One item every 0.08 s, until the gathered slots run out, the merchant
-- closes, combat starts or the cursor holds an item (a sale waiting on its
-- confirmation: press Sell Junk again once it is answered). A sale counts once
-- its slot has emptied; the summary (what sold, and what was left unsold)
-- waits for the server to answer the sales in flight, 2 s at most.
-- force: the caller saw MERCHANT_SHOW, which can run before Bags' own merchant
-- flag is set. greys: see GatherJunkSlots.
function EUI_Bags:SellJunk(force, greys)
    if self._junkSelling or InCombatLockdown() or not (force or _openItemPanels.merchant) then return end
    self._junkSelling = true
    local slots, ids, values, sent = {}, {}, {}, {}
    local kept = GatherJunkSlots(slots, ids, greys)
    local i, done = 0, false
    local function Landed(k)
        local key = slots[k]
        return C_Container.GetContainerItemID(math.floor(key / 1000), key % 1000) ~= ids[k]
    end
    local function InFlight()
        for n = 1, #sent do
            local k = sent[n]
            if not Landed(k) then
                local key = slots[k]
                local info = C_Container.GetContainerItemInfo(math.floor(key / 1000), key % 1000)
                if info and info.isLocked then return true end
            end
        end
        return false
    end
    -- The summary (the bags repaint from the sales' own BAG_UPDATEs)
    local function Finish()
        if done then return end
        done = true
        local f = EUI_Bags._junkSettle
        if f then f:UnregisterAllEvents() end
        EUI_Bags._junkSelling = nil
        local sold, earned = 0, 0
        for n = 1, #sent do
            if Landed(sent[n]) then sold, earned = sold + 1, earned + values[sent[n]] end
        end
        -- Not sold: the junk kept back (no sell price, equipment sets, pins,
        -- refundable), and a gathered slot still holding its item (a sale
        -- refused or waiting on its confirmation, or the sweep cut short)
        local left = kept
        for k = 1, #slots do
            if not Landed(k) then left = left + 1 end
        end
        local tag = EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r "
        if sold > 0 then
            local msg = EllesmereUI.Lf("Sold %1$d junk item(s)", sold)
            if earned > 0 then msg = msg .. "  " .. EllesmereUI.CoinString(earned) end
            EllesmereUI.Print(tag .. msg)
        end
        if left > 0 then
            EllesmereUI.Print(tag .. EllesmereUI.Lf("%d junk item(s) could not be sold.", left))
        end
    end
    -- Sales still in flight: finish once the server has answered them (their
    -- slots emptied or unlocked), or after 2 s at the latest
    local function Report()
        if not InFlight() then return Finish() end
        local f = EUI_Bags._junkSettle
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", function(self) self._check() end)
            EUI_Bags._junkSettle = f
        end
        f._check = function() if not InFlight() then Finish() end end
        f:RegisterEvent("BAG_UPDATE_DELAYED")
        f:RegisterEvent("ITEM_LOCK_CHANGED")
        C_Timer.After(2, Finish)
    end
    local function step()
        local live = (force or _openItemPanels.merchant) and not InCombatLockdown() and not CursorHasItem()
        force = nil
        while live and i < #slots do
            i = i + 1
            local key = slots[i]
            local bag, slot = math.floor(key / 1000), key % 1000
            local info = C_Container.GetContainerItemInfo(bag, slot)
            -- Still the gathered item, and not locked
            if info and info.itemID == ids[i] and not info.isLocked then
                values[i] = ((info.hyperlink and select(11, GetItemInfo(info.hyperlink))) or 0) * (info.stackCount or 1)
                sent[#sent + 1] = i
                C_Container.UseContainerItem(bag, slot)
                C_Timer.After(0.08, step)
                return
            end
        end
        Report()
    end
    step()
end

-- Profile switch: the window's spot, the categories (Junk with them), the
-- header icons and the customization panel follow the new profile
function EUI_Bags:OnProfileApplied()
    -- Before the refresh, which sizes the window by its scale. Not there until
    -- StartAddon, which places the window itself.
    if ns.PlaceBagsForProfile then ns.PlaceBagsForProfile(true) end
    self.InvalidateSetCategories()
    self:SyncHeaderIcons()
    if self:IsShown() then self:RefreshInventory() else self:QueuePoolWarm() end
    ns.RefreshOpenBank()
    if ns.PanelProfileApplied then ns.PanelProfileApplied() end
    EUI_CategoryManager:OnJunkChanged()  -- the new profile may switch the Junk Marker
end
end -- Junk Marker

EnterPinSelectMode = function()
    if ns.OfflineUp and ns.OfflineUp() then return end
    EUI_Bags._pinSelectMode = true

    -- Dark overlay covers the entire screen including bags
    if not EUI_Bags._pinOverlay then
        local ov = CreateFrame("Frame", nil, UIParent)
        ov:SetFrameStrata("FULLSCREEN_DIALOG")
        ov:SetFrameLevel(0)
        ov:SetAllPoints(UIParent)
        ov:EnableMouse(true)
        ov.bg = ov:CreateTexture(nil, "BACKGROUND")
        ov.bg:SetAllPoints()
        ov.bg:SetColorTexture(0, 0, 0, 0.6)
        ov:SetScript("OnMouseDown", function() ExitPinSelectMode() end)
        -- Escape (and controller Back) ends the mode before closing the bags,
        -- through the escape proxy: the overlay takes no keyboard input
        EllesmereUI.RegisterEscapeClose(ov, { notOwned = true, onEscape = function() ExitPinSelectMode() end })
        EUI_Bags._pinOverlay = ov
    end
    local ov = EUI_Bags._pinOverlay
    -- A fade-out still running from a quick exit would hide the dim mid-mode,
    -- and the exit turned its mouse off (clicks outside the grid end the mode)
    if ov._fadeOut then ov._fadeOut:Stop() end
    ov:EnableMouse(true)
    ov:SetAlpha(0)
    ov:Show()
    if not ov._fadeIn then
        local fg = ov:CreateAnimationGroup()
        local a = fg:CreateAnimation("Alpha")
        a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.15)
        fg:SetScript("OnFinished", function() ov:SetAlpha(1) end)
        ov._fadeIn = fg
    end
    ov._fadeIn:Play()

    -- Raise the scroll frame above the overlay so item icons are visible
    local sf = EUI_Bags._scrollFrame
    if sf then sf:SetFrameStrata("FULLSCREEN_DIALOG") end

    local FindBtnUnderCursor = ns.SelectSlotUnderCursor

    -- Click catcher above the raised icons: swallows clicks (items aren't used/equipped), then pins whichever icon was clicked.
    if not EUI_Bags._pinCatcher then
        local cf = CreateFrame("Frame", nil, UIParent)
        cf:SetFrameStrata("FULLSCREEN_DIALOG")
        cf:SetFrameLevel(500)
        cf:EnableMouse(true)
        -- Combat ends the mode (registered only while it is on)
        cf:SetScript("OnEvent", function() ExitPinSelectMode() end)

        -- Hover highlight: accent border (2px) + white overlay
        local pinHoverOv = cf:CreateTexture(nil, "OVERLAY")
        pinHoverOv:SetColorTexture(1, 1, 1, 0.4)
        pinHoverOv:Hide()
        local pinHoveredBtn = nil
        local pinSavedR, pinSavedG, pinSavedB, pinSavedA
        local pinSavedBrdSize

        local function ClearPinHover()
            if pinHoveredBtn then
                if pinSavedR then
                    SetInsetBorderColor(pinHoveredBtn, pinSavedR, pinSavedG, pinSavedB, pinSavedA)
                end
                if pinSavedBrdSize then SetInsetBorderThickness(pinHoveredBtn, pinSavedBrdSize) end
            end
            pinHoveredBtn = nil
            pinSavedR = nil
            pinSavedBrdSize = nil
            pinHoverOv:ClearAllPoints()
            pinHoverOv:Hide()
        end
        cf._clearHover = ClearPinHover

        -- Re-tests only when the cursor or the scroll moved, or on a show or a
        -- bag refresh (_hoverDirty); the wheel scrolls under a still cursor
        local lastX, lastY, lastScroll
        cf:SetScript("OnUpdate", function(self)
            local x, y = GetCursorPosition()
            local sf = EUI_Bags._scrollFrame
            local s = sf and sf:GetVerticalScroll() or 0
            if x == lastX and y == lastY and s == lastScroll and not self._hoverDirty then return end
            lastX, lastY, lastScroll = x, y, s
            self._hoverDirty = nil
            local btn = FindBtnUnderCursor()
            if btn == pinHoveredBtn then return end
            ClearPinHover()
            if btn and btn.icon and btn.icon:IsShown() then
                pinSavedR, pinSavedG, pinSavedB, pinSavedA, pinSavedBrdSize = GetInsetBorderStyle(btn)
                if pinSavedR then
                    local ar, ag, ab = GetAccentRGB()
                    SetInsetBorderColor(btn, ar, ag, ab, 1)
                    local PP = EUI and EUI.PP
                    local px2 = ((PP and PP.mult) or 1) * 2
                    SetInsetBorderThickness(btn, px2)
                end
                pinHoverOv:ClearAllPoints()
                pinHoverOv:SetAllPoints(btn)
                pinHoverOv:Show()
                pinHoveredBtn = btn
            end
        end)

        cf:SetScript("OnMouseDown", function(_, button)
            if button == "RightButton" then ClearPinHover(); ExitPinSelectMode(); return end
            local btn = FindBtnUnderCursor()
            if btn then
                local bagID = btn:GetParent():GetID()
                local slotID = btn:GetID()
                if bagID and slotID and slotID > 0 then
                    local info = C_Container.GetContainerItemInfo(bagID, slotID)
                    if info and info.itemID then
                        local pinned = PinnedItems(true)
                        if not pinned then ClearPinHover(); ExitPinSelectMode(); return end
                        local itemLink = C_Container.GetContainerItemLink(bagID, slotID)
                        local pinKey = NormalizePinKey(itemLink, info.itemID)
                        pinned[pinKey] = (pinned[pinKey] or 0) + 1
                        EUI_CategoryManager:OnJunkChanged()
                        ClearPinHover()
                        ExitPinSelectMode()
                        EUI_Bags:RefreshInventory()
                        return
                    end
                end
            end
            ClearPinHover()
            ExitPinSelectMode()
        end)

        cf:SetScript("OnHide", function() ClearPinHover() end)
        EUI_Bags._pinCatcher = cf
    end
    -- Position catcher over the scroll frame area
    local sf = EUI_Bags._scrollFrame
    if sf then
        -- Anchored, not sized from GetRect: the window has its own scale and can grow while open.
        EUI_Bags._pinCatcher:ClearAllPoints()
        EUI_Bags._pinCatcher:SetAllPoints(sf)
    end
    EUI_Bags._pinCatcher._hoverDirty = true
    EUI_Bags._pinCatcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    EUI_Bags._pinCatcher:Show()
end

I.ExitAssignSelectMode, I.ExitPinSelectMode = ExitAssignSelectMode, ExitPinSelectMode
I.GetOrCreateAssignOverlay = GetOrCreateAssignOverlay
I.GetOrCreatePinOverlay, I.ResetAssignOverlays = GetOrCreatePinOverlay, ResetAssignOverlays
I.broken = false
