if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Refresh.lua
--
--  Category headers, the scroll frame, the resize grip and
--  RefreshInventory for the bags and the reagent bag.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true
local W, EUI_Bags, _slotCategories, _catHeaders, _expSubHeaders
I.OnSetWindow(function(v)
    W, EUI_Bags, _slotCategories = v, v.frame, v.pools.slotCategories
    _catHeaders, _expSubHeaders = v.pools.headers, v.pools.expHeaders
end)

local GetItemInfo = C_Item.GetItemInfo
local GetItemQualityColor = C_Item.GetItemQualityColor
local EUI = EllesmereUI
local GetUpgradeTrack = EUI.GetUpgradeTrack
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring  -- -1 on both clients; only wow forever has keys in it

local AbbrevDungeon, BP, GetColumns = I.AbbrevDungeon, I.BP, I.GetColumns
local GetItemLevelAtLocation, IsGearItem = I.GetItemLevelAtLocation, I.IsGearItem
local IsItemPinned, SetBagFont = I.IsItemPinned, I.SetBagFont
local AcquireSlotTable, bagSlots = I.AcquireSlotTable, I.bagSlots
local DetectAndApplySwaps, FOOTER_H = I.DetectAndApplySwaps, I.FOOTER_H
local PreCacheSortFields, reagentSlots = I.PreCacheSortFields, I.reagentSlots
local ReleaseAllSlotTables, SaveCategoryOrder = I.ReleaseAllSlotTables, I.SaveCategoryOrder
local TakeBagSnapshot, UpdatePawnArrow = I.TakeBagSnapshot, I.UpdatePawnArrow
local VisualSortCompare, UpdateBagMoneyDisplay = I.VisualSortCompare, I.UpdateBagMoneyDisplay
local UpdateCurrencyDisplays, SCROLLBAR_HIT_W = I.UpdateCurrencyDisplays, I.SCROLLBAR_HIT_W
local SetInsetBorderColor, GetOrCreateBagSlot = I.SetInsetBorderColor, I.GetOrCreateBagSlot
local GetOrCreateReagentSlot, PinnedItems = I.GetOrCreateReagentSlot, I.PinnedItems
local BuildSidebarButtons, GetSidebarWidth = I.BuildSidebarButtons, I.GetSidebarWidth


local _lastCatCounts = {}      -- category counts from last full refresh
local _lastTotalCount = 0      -- total item count from last full refresh

-- RefreshInventory's per-item reads. One location is reused for every slot
-- (CreateFromBagAndSlot builds a new mixin table per call). An item link names
-- one exact item, bonus IDs included, so its quality, bind type, gear flag and
-- upgrade track never change: they are kept per link, and only answers given
-- once the item's data is loaded (a quality came back), never an empty track,
-- so a later read can still fill them in. Bounded like the crafted-track memo.
local _slotLoc = ItemLocation:CreateEmpty()
local _linkFacts, _linkFactsN = {}, 0

-------------------------------------------------------------------------------
--  Category header pool (for "All Items" view)
-------------------------------------------------------------------------------

local function GetOrCreateCatHeader(idx)
    if _catHeaders[idx] then return _catHeaders[idx] end
    local f = ns.CreateFrame("Frame", nil, EUI_Bags)
    f:SetHeight(20)
    f._label = f:CreateFontString(nil, "OVERLAY")
    SetBagFont(f._label, 11)
    f._label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f._label:SetTextColor(0.7, 0.7, 0.7)
    f._label:SetJustifyH("LEFT")
    f._hint = f:CreateFontString(nil, "OVERLAY")
    SetBagFont(f._hint, 10)
    f._hint:SetPoint("LEFT", f._label, "RIGHT", 4, 0)
    f._hint:SetTextColor(0.7, 0.7, 0.7, 0.9)
    f._hint:SetJustifyH("LEFT")
    f._hint:SetText("")
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    f._line = f:CreateTexture(nil, "ARTWORK")
    f._line:SetHeight(px)
    f._line:SetPoint("LEFT", f._hint, "RIGHT", 6, 0)
    f._line:SetPoint("RIGHT", f, "RIGHT", -W.spacing, 0)
    f._line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
    if ns.BagsForever() then
        ns.SetForeverBagSectionColors(f._label, f._line)
    end
    _catHeaders[idx] = f
    return f
end

-- A frame that takes mouse motion is still the mouse focus: it drops every
-- click and item drop on it, and takes hover from the frames beneath (the bag
-- window's drop target), unless it passes them on. Those switches are
-- protected (out of combat only): a frame made in combat takes no mouse until
-- a later paint out of combat turns them on. Returns whether the frame passes
-- clicks on. Shared with the Compact display's labels.
function ns.PassClicks(f)
    if f._passClicks or not f.SetPropagateMouseClicks then return true end
    if InCombatLockdown() then return false end
    f:SetPropagateMouseClicks(true)
    if f.SetPropagateMouseMotion then f:SetPropagateMouseMotion(true) end
    f._passClicks = true
    return true
end

-- The Pinned / Recent header hint, shown while the header's label is
-- hovered; nil clears it. The hover frame is built with the first hint.
do
local function HeaderHintOnEnter(self)
    local hint = self:GetParent()._hintText
    if hint then EUI.ShowWidgetTooltip(self, hint) end
end
function ns.SetHeaderHint(hdr, text)
    hdr._hintText = text
    local hit = hdr._hintHit
    if not hit then
        if not text then return end
        hit = ns.CreateFrame("Frame", nil, hdr)
        hit:SetPoint("TOPLEFT", hdr._label, "TOPLEFT", 0, 2)
        hit:SetPoint("BOTTOMRIGHT", hdr._label, "BOTTOMRIGHT", 0, -2)
        hit:SetScript("OnEnter", ns.WinScript(HeaderHintOnEnter))
        hit:SetScript("OnLeave", ns.WinScript(EUI.HideWidgetTooltip))
        -- After the scripts: motion only, never clicks
        hit:SetMouseClickEnabled(false)
        hdr._hintHit = hit
    end
    hit:SetMouseMotionEnabled(text ~= nil and ns.PassClicks(hit))
end
end

-- "Clear" link on a Recent Items header, sitting just left of its "Hide" link
-- (or at the header's right edge when there is none, as in the list).
-- Opt-in (bagShowRecentClear, default off): callers gate on the setting, so a
-- user who never enables it never has the button built. Pooled on the header
-- like _hideBtn; hidden by the per-refresh header reset.
local function ShowRecentClearButton(hdr, hideBtn)
    if not hdr._clearBtn then
        local cb = ns.CreateFrame("Button", nil, hdr)
        cb:SetSize(34, 16)
        cb._fs = cb:CreateFontString(nil, "OVERLAY")
        SetBagFont(cb._fs, 9)
        cb._fs:SetAllPoints()
        cb._fs:SetText(EllesmereUI.L("Clear"))
        cb._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        cb:SetScript("OnEnter", ns.WinScript(function(self)
            self._fs:SetTextColor(1, 1, 1, 0.9)
            EUI.ShowWidgetTooltip(self, "Clears the Recent Items list.")
        end))
        cb:SetScript("OnLeave", ns.WinScript(function(self)
            self._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
            EUI.HideWidgetTooltip()
        end))
        cb:SetScript("OnClick", ns.WinScript(function()
            if EUI_Bags.ClearRecentItems then EUI_Bags:ClearRecentItems() end
        end))
        hdr._clearBtn = cb
    end
    hdr._clearBtn:ClearAllPoints()
    if hideBtn then
        hdr._clearBtn:SetPoint("RIGHT", hideBtn, "LEFT", -6, 0)
    else
        hdr._clearBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
    end
    hdr._clearBtn:Show()
    return hdr._clearBtn
end


local function GetOrCreateExpSubHeader(idx)
    if _expSubHeaders[idx] then return _expSubHeaders[idx] end
    local f = ns.CreateFrame("Frame", nil, EUI_Bags)
    f:SetHeight(16)
    f._label = f:CreateFontString(nil, "OVERLAY")
    SetBagFont(f._label, 9)
    f._label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f._label:SetTextColor(0.55, 0.55, 0.55)
    f._label:SetJustifyH("LEFT")
    _expSubHeaders[idx] = f
    return f
end

-------------------------------------------------------------------------------
--  Scroll Frame + Scrollbar for item grid
-------------------------------------------------------------------------------
local function CreateBagScrollFrame()
    if EUI_Bags._scrollFrame then return end

    local sidebarW = GetSidebarWidth()
    local headerH = EUI_Bags.Header:GetHeight()
    local rightInset = ns.BagsForever() and -7 or -1
    EUI_Bags._scrollRightInset = rightInset

    -- ScrollFrame: fills between header, footer, and sidebar
    local sf = ns.CreateFrame("ScrollFrame", nil, EUI_Bags)
    sf:SetPoint("TOPLEFT", EUI_Bags, "TOPLEFT", sidebarW, -(headerH + 1))
    sf:SetPoint("BOTTOMRIGHT", EUI_Bags.Footer, "TOPRIGHT", rightInset, 0)
    sf:EnableMouseWheel(true)

    -- Scroll child: tall frame that holds all items
    local child = ns.CreateFrame("Frame", nil, sf)
    child:SetWidth(sf:GetWidth())
    child:SetHeight(1)  -- updated by RefreshInventory
    child:EnableMouse(false)  -- let clicks pass through to item buttons
    sf:SetScrollChild(child)

    -- Track (always visible)
    local track, _, UpdateThumb = ns.AttachGridScrollbar(EUI_Bags, sf)
    track:SetPoint("TOPRIGHT", EUI_Bags, "TOPRIGHT", rightInset, -(headerH + 1))
    track:SetPoint("BOTTOMRIGHT", EUI_Bags.Footer, "TOPRIGHT", rightInset, 0)

    EUI_Bags._scrollFrame = sf
    EUI_Bags._scrollChild = child
    EUI_Bags._scrollTrack = track
    EUI_Bags._updateThumb = UpdateThumb
end

-------------------------------------------------------------------------------
--  RefreshInventory
-------------------------------------------------------------------------------
-- Shared tail of RefreshInventory (grid and list view): scroll child height,
-- scrollbar, frame size, item count. curY = bottom of the rendered content.
-------------------------------------------------------------------------------
--  Resize grip and lock: the bag and bank windows' bottom-right corner, as on
--  a damage meter window. Unlocked: the open lock with the resize grip right
--  of it; locked: the closed lock alone in the corner, and the window neither
--  resizes nor moves. Clicking the lock toggles it. Dragging the grip steps
--  the width unit (a grid column, or 1px for the list views) and sets the
--  height. While dragging, the edges follow the cursor; the content re-lays
--  out every relayoutStep px (frame._resizing set meanwhile) and the width
--  settles on release. OnUpdate only while a drag is held. Double-click
--  resets the window to its default size. The footer's right-edge text keeps
--  clear of whichever icons show (cfg.inset(px)).
--  cfg: step, relayoutStep (optional, default step), minCols, minH,
--  getCols(), getHeight(), save(cols, h), finish(), posKey (the profile key
--  of the window's saved spot),
--  reset(), inset(px), isLocked(), setLocked(v), hidden() (optional: the
--  window sizes itself, so neither icon shows)
-------------------------------------------------------------------------------
do
-- Art, alphas and the footer text clearance (the lock alone, or the grip with
-- the lock beside it), plus the handlers this block adds: one table keeps the
-- chunk's local count low.
local GR = {
    RESIZE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\resize_element.png",
    LOCKED = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-lock-locked.png",
    UNLOCKED = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-lock-unlocked.png",
    A = 0.4, HOVER = 0.8, LOCK_INSET = 18, GRIP_INSET = 36, DEAD = 8,
}

local function GripStop(grip)
    grip:SetScript("OnUpdate", nil)
    if grip._drag then
        grip._drag = nil
        grip:GetParent()._resizing = nil
        grip._cfg.finish()
        -- Back to its corner; without Anchor to Corner the pin
        -- saved as the drag began stands
        if ns.WindowCornerOn() then ns.SaveWindowCorner(grip:GetParent(), grip._cfg.posKey) end
    end
    grip:SetAlpha(grip:IsMouseOver() and GR.HOVER or GR.A)
end

local function GripOnUpdate(grip)
    if not IsMouseButtonDown("LeftButton") then GripStop(grip); return end
    local d, cfg = grip._drag, grip._cfg
    local cx, cy = GetCursorPosition()
    local es = grip:GetParent():GetEffectiveScale()
    local step = cfg.step
    local dx = math.floor(cx / es - d.x + 0.5)
    -- Hand drift is no resize: each axis stays put until the drag leaves the dead zone on it
    if not d.wFree and math.abs(dx) < GR.DEAD then
        dx = 0
    else
        -- Leaving the zone moves the origin with it, so the edge tracks the cursor without a jump
        if not d.wFree then
            d.wFree = true
            local s = dx > 0 and GR.DEAD or -GR.DEAD
            d.x, dx = d.x + s, dx - s
        end
        dx = math.max((cfg.minCols - d.cols) * step, math.min((d.maxCols - d.cols) * step, dx))
    end
    local cols = d.cols + math.floor(dx / step)
    local bucket = math.floor(dx / (cfg.relayoutStep or step))
    local h = math.floor(d.h + (d.y - cy / es) + 0.5)
    if not d.hFree and math.abs(h - d.h) < GR.DEAD then
        h = d.h
    else
        if not d.hFree then
            d.hFree = true
            local s = h > d.h and GR.DEAD or -GR.DEAD
            d.y, h = d.y - s, h - s
        end
        h = math.max(cfg.minH, math.min(d.maxH, h))
    end
    if dx == d.lastDX and h == d.lastH then return end
    local relayout = bucket ~= d.lastBucket
    d.lastDX, d.lastBucket, d.lastH = dx, bucket, h
    cfg.save(cols, h, d.h, d.cols)
    if relayout then cfg.finish() end
    -- After the refresh, which sets the snapped size
    grip:GetParent():SetSize(d.frameW + dx, h)
end

local function GripOnMouseDown(grip, button)
    if button ~= "LeftButton" then return end
    local frame, cfg = grip:GetParent(), grip._cfg
    local left, top, right, bottom = frame:GetLeft(), frame:GetTop(), frame:GetRight(), frame:GetBottom()
    if not left then return end
    -- Pin the top-left corner so only the right and bottom edges move. The pin
    -- is the saved spot, unless Anchor to Corner takes the window back
    -- to its corner on release (GripStop)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    if not ns.WindowCornerOn() then
        BP()[cfg.posKey] = { point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = left, y = top }
    end
    local cx, cy = GetCursorPosition()
    local es = frame:GetEffectiveScale()
    local screenW = UIParent:GetRight() * UIParent:GetEffectiveScale() / es
    local cols, h = cfg.getCols(), cfg.getHeight()
    grip._drag = {
        x = cx / es, y = cy / es, cols = cols, h = h, lastBucket = 0, lastDX = 0, lastH = h,
        frameW = frame:GetWidth(),
        maxCols = math.max(cols, cols + math.floor((screenW - right) / cfg.step)),
        maxH = math.max(h, h + math.floor(bottom)),
    }
    frame._resizing = true
    -- Keep the hover look while the cursor runs ahead of the snapped edge
    grip:SetAlpha(GR.HOVER)
    grip:SetScript("OnUpdate", ns.WinScript(GripOnUpdate))
end

local function GripReset(grip)
    GripStop(grip)
    grip._cfg.reset()
end

local function GripOnEnter(grip)
    grip:SetAlpha(GR.HOVER)
    EUI.ShowWidgetTooltip(grip, EllesmereUI.L("Drag to resize. Double-click to reset."))
end

function GR.GripOnLeave(grip)
    if not grip._drag then grip:SetAlpha(GR.A) end
    EUI.HideWidgetTooltip()
end

function GR.LockTooltip(lock)
    EUI.ShowWidgetTooltip(lock, EllesmereUI.L(lock._cfg.isLocked() and "Locked" or "Unlocked"))
end

function GR.LockOnEnter(lock)
    lock:SetAlpha(GR.HOVER)
    GR.LockTooltip(lock)
end

function GR.LockOnLeave(lock)
    lock:SetAlpha(GR.A)
    EUI.HideWidgetTooltip()
end

function GR.LockOnClick(lock)
    local cfg = lock._cfg
    cfg.setLocked(not cfg.isLocked())
    ns.UpdateResizeGrip(lock:GetParent(), cfg)
    GR.LockTooltip(lock)
end

function GR.IconButton(frame, w, h, path)
    local b = ns.CreateFrame("Button", nil, frame)
    b:SetSize(w, h)
    b:SetFrameLevel(frame:GetFrameLevel() + 50)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetDesaturated(true)
    if path then tex:SetTexture(path) end
    b._icon = tex
    b:SetAlpha(GR.A)
    return b
end

-- The lock always shows (it also holds the window in place); the grip only
-- while unlocked and the window does not size itself. Runs on every refresh,
-- so it repaints only when that state changes.
function ns.UpdateResizeGrip(frame, cfg)
    local grip, lock = frame._resizeGrip, frame._lockBtn
    local locked = cfg.isLocked()
    local noGrip = locked or (cfg.hidden and cfg.hidden()) or false
    if lock and frame._gripCfg == cfg and frame._gripLocked == locked and frame._gripNoGrip == noGrip then return end
    frame._gripCfg, frame._gripLocked, frame._gripNoGrip = cfg, locked, noGrip
    if not lock then
        lock = GR.IconButton(frame, 13, 17)
        lock:SetScript("OnEnter", ns.WinScript(GR.LockOnEnter))
        lock:SetScript("OnLeave", ns.WinScript(GR.LockOnLeave))
        lock:SetScript("OnClick", ns.WinScript(GR.LockOnClick))
        frame._lockBtn = lock
    end
    lock._cfg = cfg
    lock._icon:SetTexture(locked and GR.LOCKED or GR.UNLOCKED)
    lock:ClearAllPoints()
    local inset = GR.LOCK_INSET
    if noGrip then
        if grip then grip:Hide() end
        lock:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    else
        if not grip then
            grip = GR.IconButton(frame, 18, 18, GR.RESIZE)
            grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
            grip:SetScript("OnMouseDown", ns.WinScript(GripOnMouseDown))
            grip:SetScript("OnMouseUp", ns.WinScript(GripStop))
            grip:SetScript("OnDoubleClick", ns.WinScript(GripReset))
            grip:SetScript("OnEnter", ns.WinScript(GripOnEnter))
            grip:SetScript("OnLeave", ns.WinScript(GR.GripOnLeave))
            -- Window closed mid-drag: end the drag instead of resuming on reopen
            grip:SetScript("OnHide", ns.WinScript(GripStop))
            frame._resizeGrip = grip
        end
        if not grip._drag then grip._cfg = cfg end
        grip:Show()
        lock:SetPoint("RIGHT", grip, "LEFT", -2, 0)
        inset = GR.GRIP_INSET
    end
    lock:Show()
    if frame._gripInset ~= inset then
        frame._gripInset = inset
        cfg.inset(inset)
    end
end
end -- resize grip

local LIST_PITCH = 38
-- A bank that follows the bags' columns or height takes their new size at once
local function RefreshFollowingBank()
    local bank = W.key == "bags" and _G.EUI_BankFrame
    local bw = bank and bank._win
    if bw and bank:IsVisible() and not (bw:State("columns") and bw:State("height")) then ns.RefreshOpenBank() end
end
-- A drag that leaves the height where it began saves none, so a following window keeps following
local function SaveGripHeight(h, startH)
    if W:State("height") or h ~= startH then W:SetState("height", h) end
end
local function NewGripCfgs(win)
    local grid = {
        step = win.slotSize + win.spacing, minCols = 8, minH = 300,
        getCols = function() return W:Columns() end,
        getHeight = function() return math.floor(EUI_Bags:GetHeight() + 0.5) end,
        save = function(cols, h, startH)
            if W:State("columns") or cols ~= W:Columns() then W:SetState("columns", cols) end
            SaveGripHeight(h, startH)
            if EUI_Bags._updateThumb then EUI_Bags._updateThumb() end
        end,
        finish = function() EUI_Bags:RefreshInventory(); RefreshFollowingBank() end,
        posKey = win.spec.stateKeys.position,
        reset = function()
            W:SetState("columns", nil)
            W:SetState("height", nil)
            W:SetState("listWidth", nil)
            EUI_Bags:RefreshInventory()
            RefreshFollowingBank()
        end,
        -- The footer's right-edge text keeps clear of the corner icons
        inset = function(px)
            if W.spec.footerInset then W.spec.footerInset(px) else I.PositionBagMoney(px) end
        end,
        isLocked = function() return W:State("locked") == true end,
        setLocked = function(v) W:SetState("locked", v and true or false) end,
        -- Auto-Size owns the window size
        hidden = function() return EUI_Bags.AutoSizeOn() end,
    }
    -- List display: free width in pixels at the default slot pitch (the slot sliders are Grid and Compact's)
    local list = setmetatable({
        step = 1, relayoutStep = LIST_PITCH, minCols = 300,
        getCols = function() return W:State("listWidth") or GetColumns() * LIST_PITCH end,
        save = function(w, h, startH, startW)
            if W:State("listWidth") or w ~= startW then W:SetState("listWidth", w) end
            SaveGripHeight(h, startH)
            if EUI_Bags._updateThumb then EUI_Bags._updateThumb() end
        end,
    }, { __index = grid })
    win.gripCfg, win.listGripCfg = grid, list
end
-- a new slot size: grow-only widths start over, and the bags' detached reagent
-- window and bag bar lay out again (the main refresh does the rest)
function ns.WindowSlotMetrics(size, gap)
    if not W.gripCfg then NewGripCfgs(W) end
    W.gripCfg.step = size + gap
    W.gripCfg.minCols = math.max(1, math.ceil(8 * 38 / (size + gap)))
    EUI_Bags._compactCols, EUI_Bags._compactW = nil, nil
    EUI_Bags._asCols, EUI_Bags._asMaxGridW, EUI_Bags._asMaxH = nil, nil, nil
    if W.spec.onSlotMetrics then W.spec.onSlotMetrics(W) end
end

local function FormatSlots(used, total, reagent, format)
    if format == "free" then
        if reagent then return EllesmereUI.Lf("%d Reagent slots free", total - used) end
        return EllesmereUI.Lf("%d Slots free", total - used)
    elseif format == "free_total" then
        if reagent then return EllesmereUI.Lf("%d / %d Reagent slots free", total - used, total) end
        return EllesmereUI.Lf("%d / %d Slots free", total - used, total)
    end
    if reagent then return EllesmereUI.Lf("%d / %d Reagent slots", used, total) end
    return EllesmereUI.Lf("%d / %d Slots", used, total)
end

-- WoW Forever's Separate 5th Bag Slot Counter: the fifth bag's half, named by
-- the client's own word for its kind ("Herb Bag", "Soul Bag"; a plain bag
-- "5th Bag"), in the same three formats.
local function FifthBagName()
    local itemID = GetInventoryItemID("player", C_Container.ContainerIDToInventoryID(5))
    if itemID then
        local _, _, subType, _, _, _, subclassID = C_Item.GetItemInfoInstant(itemID)
        if subType and subType ~= "" and subclassID ~= 0 then return subType end
    end
    return EllesmereUI.L("5th Bag")
end
local function FormatFifthSlots(used, total, format)
    local name = FifthBagName()
    if format == "free" then return EllesmereUI.Lf("%s: %d free", name, total - used) end
    if format == "free_total" then return EllesmereUI.Lf("%s: %d / %d free", name, total - used, total) end
    return EllesmereUI.Lf("%s: %d / %d", name, used, total)
end

-------------------------------------------------------------------------------
--  Relaxed Animations: the bag cascade. A bag window that showed in this
--  frame (its OnShow stamps _waveAt, only while the feature is on) fades the
--  slots it shows in as a soft wave from the top-left, together with its own
--  arrival: about 24 ms per step of row plus column, the whole spread at most
--  0.30 s. What fades is the holder around each item button (a frame of ours
--  whose alpha nothing writes) and the grid's filler pads, never a secure
--  button; the engine writes their alpha by hand (no animation group: website
--  bug #575), counts the wave as one start and refuses it in combat. A
--  refresh of a window already shown, a sort, a search or a view change never
--  waves: _waveAt is the showing frame's only. A slot scrolled out of view
--  keeps its alpha. Each window reuses its own two arrays (the engine copies
--  them at the start).
-------------------------------------------------------------------------------
local WaveSlots
do
    -- WAVE_AGAIN: a little over a window's arrival (0.35 s)
    local WAVE_STEP, WAVE_SPREAD, WAVE_MAX, WAVE_AGAIN = 0.024, 0.30, 600, 0.4
    local frames, delays
    local function DelayOf(i) return delays[i] end
    local n, vTop, vBottom, waveNow = 0, nil, nil, nil
    -- f takes part while shown and, with a view, while inside it; delays[n]
    -- holds its distance from the top-left first (left minus top). A frame a
    -- layout earlier in the same frame already waved is skipped before its
    -- place is read (_mWaved: that frame's time).
    local function Add(f)
        if n >= WAVE_MAX or f._mWaved == waveNow or not f:IsShown() then return end
        local top, left = f:GetTop(), f:GetLeft()
        if not (top and left) then return end
        if vTop and (top <= vBottom or top - f:GetHeight() >= vTop) then return end
        n = n + 1
        frames[n] = f
        delays[n] = left - top
        f._mWaved = waveNow
    end
    local function AddHolders(buttons)
        if not buttons then return end
        for i = 1, #buttons do
            local b = buttons[i]
            if b then Add(b:GetParent()) end
        end
    end
    -- win: EUI_Bags (its scroll frame is the view) or EUI_BagsReagent
    function WaveSlots(win)
        local M = ns._motion
        if not M or InCombatLockdown() then return end
        -- Hidden at once and shown again while its own arrival still plays (the
        -- engine lets that arrival go on): the window keeps the wave it had, so
        -- a slot that already faded never starts over at the window's alpha.
        -- Every layout of the showing frame still waves.
        local now = GetTime()
        local last = win._waveLast
        if last and last ~= now and now - last < WAVE_AGAIN then return end
        -- A window whose own arrival goes on from an earlier show stands at a
        -- partial alpha: its slots would show at their own alpha under it for a
        -- frame before the wave's hold takes them (a blink), so it keeps its
        -- fade alone. A fresh arrival reads 0 (written before it plays), or 1
        -- when this layout runs before the arrival starts.
        local wa = win:GetAlpha()
        if type(wa) == "number" and wa > 0 and wa < 1 then return end
        win._waveLast = now
        frames, delays = W.pools.waveFrames, W.pools.waveDelays
        n, vTop, vBottom, waveNow = 0, nil, nil, now
        if win == EUI_Bags then
            local sf = EUI_Bags._scrollFrame
            if not sf then return end
            vTop, vBottom = sf:GetTop(), sf:GetBottom()
            if not (vTop and vBottom) then return end
            AddHolders(W.pools.slots)
            AddHolders(W.pools.rows)
            local pads = W.pools.emptyPads
            for i = 1, #pads do Add(pads[i]) end
        else
            AddHolders(reagentSlots)
        end
        if n == 0 then return end
        -- distance to delay: one step per slot pitch, the spread kept to WAVE_SPREAD
        local lo, hi = delays[1], delays[1]
        for i = 2, n do
            local d = delays[i]
            if d < lo then lo = d elseif d > hi then hi = d end
        end
        local k = WAVE_STEP / (W.slotSize + W.spacing)
        if (hi - lo) * k > WAVE_SPREAD then k = WAVE_SPREAD / (hi - lo) end
        for i = 1, n do delays[i] = (delays[i] - lo) * k end
        M.Cascade(frames, n, DelayOf)
    end
end


-- Sizes the window's height to a content height where it fits its content (Auto-Size, and WoW Forever with no
-- grip-set height), on the running max while open. False where the window keeps its fixed or grip-set height.
-- contentH: the live grid's, or the offline panel's while that covers the grid (no live item is laid out under it).
local function FitWindowHeight(contentH, headerH, footerH, sidebarW)
    local autoSize = EUI_Bags.AutoSizeOn()
    -- A grip-set height overrides WoW Forever's grow-only content fit (Auto-Size hides the grip)
    if not (autoSize or (EUI.IS_FOREVER and not W:Height())) then return false end
    -- Screen cap (95%, or Auto-Size's Max Height); taller content scrolls
    local maxH, userCap = EUI_Bags.AutoSizeMaxH(not autoSize)
    local fitH = contentH + headerH + footerH + 2
    local neededH
    if EUI.IS_FOREVER or EUI_Bags.IsCompactMode() then
        -- Fit the content instead of flooring at W.fixedHeight (WoW Forever bags hold far fewer slots, and the Compact
        -- display packs them tight), never shorter than the category list; on WoW Forever without Auto-Size the
        -- normal height stays the cap (taller content scrolls).
        if not autoSize then maxH = math.min(maxH, W.fixedHeight + footerH - FOOTER_H) end
        local sbHdr, sbChild = EUI_Bags._sidebarHdr, EUI_Bags._sidebarChild
        local sbH = headerH + footerH + (sbHdr and sbHdr:GetHeight() or 0) + (sbChild and sbChild:GetHeight() or 0)
        -- A hidden sidebar (collapsed, no icon strip) sets no floor
        if sidebarW == 0 then sbH = 0 end
        neededH = math.min(math.max(fitH, sbH), maxH)
    else
        -- Cap at the screen first, then floor at W.fixedHeight so the window is never smaller than normal (even on short screens).
        -- A Max Height the player set wins over that floor.
        neededH = math.max(W.fixedHeight, math.min(fitH, maxH))
        if userCap then neededH = math.min(neededH, maxH) end
    end
    EUI_Bags._asMaxH = EUI_Bags.AutoSizeNext(neededH, EUI_Bags._asMaxH)
    EUI_Bags:SetHeight(EUI_Bags._asMaxH)
    return true
end

local function FinishRefresh(curY, gridContentW, sidebarW, regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)
    -- The sort button's lock depends on the view and source just painted.
    if EUI_Bags._applySortEnabled then EUI_Bags._applySortEnabled() end
    local sf, child = EUI_Bags._scrollFrame, EUI_Bags._scrollChild
    local headerH = EUI_Bags.Header:GetHeight()
    local contentH = math.abs(curY) + 10
    if child then child:SetHeight(contentH) end

    -- Update scroll frame position + thumb (deferred one frame so layout updates scrollRange)
    if sf then
        sf:SetVerticalScroll(math.min(sf:GetVerticalScroll(), sf:GetVerticalScrollRange()))
    end
    C_Timer.After(0, ns.WinLater(function()
        if EUI_Bags._updateThumb then EUI_Bags._updateThumb() end
    end))

    -- Update scroll track left position to match sidebar
    if EUI_Bags._scrollTrack then
        EUI_Bags._scrollTrack:ClearAllPoints()
        local rightInset = EUI_Bags._scrollRightInset
        EUI_Bags._scrollTrack:SetPoint("TOPRIGHT", EUI_Bags, "TOPRIGHT", rightInset, -(headerH + 1))
        EUI_Bags._scrollTrack:SetPoint("BOTTOMRIGHT", EUI_Bags.Footer, "TOPRIGHT", rightInset, 0)
    end

    -- Auto-Size and FitWindowHeight track a running max while open; only Auto-Size's Shrink lets it drop.
    -- Resize grip height: the whole window, footer inside it (so a footer
    -- re-wrap never moves the bottom edge)
    local userH = W:Height()
    local totalW = sidebarW + gridContentW
    local autoSize = EUI_Bags.AutoSizeOn()
    if autoSize then
        EUI_Bags._asMaxGridW = EUI_Bags.AutoSizeNext(gridContentW, EUI_Bags._asMaxGridW)
        totalW = sidebarW + EUI_Bags._asMaxGridW
    end

    if W.spec.itemCount then
        EUI_Bags:SetItemCount(W.spec.itemCount(W))
    elseif EUI_Bags.Header and EUI_Bags.Header.itemCount then
        -- Optional capacity formats count physical slots, not filtered items.
        local format = W:Cfg("bagSlotCountFormat")
        -- Retail: Separate Reagent Slots, the reagent bag on a second line.
        -- WoW Forever: Separate 5th Bag Slot Counter, the fifth bag on the same
        -- line (its header keeps one).
        local fifth = EllesmereUI.IS_FOREVER and BP().bagSeparateFifthSlot == true
        local separate = fifth or (not EllesmereUI.IS_FOREVER and BP().bagSeparateReagentSlots == true)
        local countText
        -- A virtual view shows the whole bag, so it counts slots as All Items does.
        if not separate and format ~= "free" and format ~= "free_total"
            and W.sel ~= 0 and W.sel ~= -1 and W.sel ~= -2
            and not EUI_CategoryManager:GetViewByIndex(W.sel) then
            countText = EllesmereUI.Lf("%d Items", totalCount)
        elseif separate then
            countText = FormatSlots(regularUsed, regularTotal, false, format)
            if reagentTotal > 0 and fifth then
                countText = countText .. "  |  " .. FormatFifthSlots(reagentUsed, reagentTotal, format)
            elseif reagentTotal > 0 then
                countText = countText .. "\n" .. FormatSlots(reagentUsed, reagentTotal, true, format)
            end
        else
            countText = FormatSlots(regularUsed + reagentUsed, regularTotal + reagentTotal, false, format)
        end
        EUI_Bags:SetItemCount(countText)
    end

    local currencyFooterH = UpdateCurrencyDisplays(totalW) or FOOTER_H

    EUI_Bags:SetWidth(totalW)
    if not FitWindowHeight(contentH, headerH, currencyFooterH, sidebarW) then
        EUI_Bags:SetHeight(userH or (W.fixedHeight + currencyFooterH - FOOTER_H))
    end

    if W.spec.afterRefresh then W.spec.afterRefresh(W) else UpdateBagMoneyDisplay() end
    ns.ApplyWindowBackground(EUI_Bags.bg, EUI_Bags.bgOverlay, W)
    -- View may have changed under a held item (catch layer on / off)
    if EUI_Bags._syncDropTarget and GetCursorInfo() == "item" then EUI_Bags._syncDropTarget() end
    if not W.gripCfg then NewGripCfgs(W) end
    ns.UpdateResizeGrip(EUI_Bags, EUI_Bags.IsListMode() and W.listGripCfg or W.gripCfg)
    if ns.SyncOfflineHeader then ns.SyncOfflineHeader(W) end
    -- Relaxed Animations: the window just showed, so its slots wave in
    if ns._motion and EUI_Bags._waveAt == GetTime() then WaveSlots(EUI_Bags) end
end

-- A turned-off category (Enabled Categories, or Delete on a default one) shows
-- nowhere: while it is open, or a group whose members are all off, the bags
-- show the view they open on. Costs one category lookup per refresh (a walk of
-- the list while a group is open), nothing while no category is off.
local function LeaveTurnedOff()
    local dc = BP().bagDisabledCategories
    if not dc then return end
    local mgr = EUI_CategoryManager
    if W.group then
        if mgr:FirstOnMember(W.group, dc) then return end
        W.group = nil
    elseif W.sel > 0 then
        local cat = mgr:GetCategories()[W.sel]
        if not (cat and mgr:IsCategoryOff(cat, dc)) then return end
    else
        return
    end
    if W.spec.openView then W.spec.openView(W) else W.sel = ns.OpenBagViewIndex() end
    if EUI_Bags._scrollFrame then EUI_Bags._scrollFrame:SetVerticalScroll(0) end
end

-- Refiles items classified before their data loaded; the watch runs only while some wait
local DATA_EVENTS = { "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }
local DATA_SETTLE = 0.2
local function RefileLoadedItems()
    if InCombatLockdown() then
        ns.CombatQueue.Defer("bagsRefile_" .. W.key, ns.WinLater(RefileLoadedItems))
        return
    end
    W.dataRefile = false
    if EUI_Bags._refreshSoon then EUI_Bags._refreshSoon() end
end
local function OnItemData(_, _, itemID)
    local pending = W.dataPending
    if not (itemID and pending and pending[itemID]) then return end
    pending[itemID] = nil
    -- answered once: an item whose data never comes cannot keep refreshing the window
    W.dataAnswered[itemID] = true
    if W.dataRefile then return end
    W.dataRefile = true
    C_Timer.After(DATA_SETTLE, ns.WinLater(RefileLoadedItems))
end
local function SyncItemDataWatch()
    local on = next(W.dataPending) ~= nil
    -- nothing waits: an item that leaves the client's cache later is asked about again
    if not on then wipe(W.dataAnswered) end
    local f = W.dataWatch
    if on == (f ~= nil and f._on) then return end
    if not f then
        f = ns.CreateFrame("Frame")
        f._on = false
        f:SetScript("OnEvent", ns.WinScript(OnItemData))
        W.dataWatch = f
    end
    f._on = on
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    for _, ev in ipairs(DATA_EVENTS) do
        if not valid or valid(ev) then
            if on then f:RegisterEvent(ev) else f:UnregisterEvent(ev) end
        end
    end
end

-- Item totals of the gathered items (bags 0-5) for the hold's put-in check
local holdTotals = {}
local function HoldBagTotals(tempItems)
    wipe(holdTotals)
    for i = 1, #tempItems do
        local info = tempItems[i].info
        local id = info.itemID
        if id then holdTotals[id] = (holdTotals[id] or 0) + (info.stackCount or 1) end
    end
    return holdTotals
end

function EUI_Bags:RefreshInventory()
    if not EUI_Bags:IsVisible() then return end
    ns.ApplySlotMetrics(W)
    if W.spec.beforeRefresh then W.spec.beforeRefresh(W) end
    LeaveTurnedOff()
    local bagsWin = W.key == "bags"
    local src = W.source
    local live = src:Live()
    local liveBags = bagsWin and live

    -- A select mode's hover box sits on a button this refresh may refill: put
    -- that button's border back now and re-test the hover after
    local hoverCatcher = EUI_Bags._assignCatcher
    if hoverCatcher and hoverCatcher:IsShown() then hoverCatcher._clearHover(); hoverCatcher._hoverDirty = true end
    hoverCatcher = EUI_Bags._pinCatcher
    if hoverCatcher and hoverCatcher:IsShown() then hoverCatcher._clearHover(); hoverCatcher._hoverDirty = true end

    -- Refreshing during combat (bags opened mid-fight in M+/Delves) is safe: moving already-created
    -- buttons taints nothing; only CREATING a secure ContainerFrameItemButtonTemplate in lockdown
    -- poisons it (UseContainerItem() -> ADDON_ACTION_FORBIDDEN). GetOrCreateSlot returns nil in combat (pre-warmed pool makes this rare); PLAYER_REGEN_ENABLED replays a full refresh for anything skipped.
    if InCombatLockdown() then EUI_Bags._refreshPendingCombat = true end

    -- Category indices shift when the list rebuilds (split-mode set categories
    -- come and go); rebuilt below on first IsGearCategory call, so never stale.
    W.gearCatSet = nil

    if liveBags then C_NewItems.ClearAll() end

    -- 1. Gather items from all bags (0-4 + reagent bag 5)
    ReleaseAllSlotTables()
    local tempItems = {}
    local emptySlots = {}
    local regularUsed, regularTotal = 0, 0
    local reagentUsed, reagentTotal = 0, 0
    local special = liveBags and ns.SpecialBags()
    -- Separate 5th Bag Slot Counter: the fifth bag counts apart whatever it holds.
    local fifthApart = EllesmereUI.IS_FOREVER and BP().bagSeparateFifthSlot == true
    -- the option read first: an off pass makes no Hold call
    local holdOn = live and W:Cfg("bagHoldLayout") == true and ns.Hold.On(W.key)
    if not live then src:SetQuery(W.spec.searchText and W.spec.searchText() or EUI_Bags._appliedSearch) end

    for _, bag in ipairs(src.ScanContainers and src:ScanContainers() or src:Containers()) do
        local numSlots = src:NumSlots(bag)
        local restricted = (special and special[bag]) or bag == KEYRING
        if live and bag == 5 and EllesmereUI.IS_FOREVER and not fifthApart then
            -- The fifth slot is the reagent bag slot, so a bag that takes
            -- materials counts there: a reagent bag (family 0) and a profession
            -- bag alike. Only one that holds nothing but arrows (1), bullets (2)
            -- or soul shards (4) stays out, as a special bag in slots 1-4 does.
            local family = ns.FifthSlotFamily()
            restricted = family == 1 or family == 2 or family == 4
        end
        if bag == 5 and not restricted then
            reagentTotal = numSlots
        elseif not restricted then
            regularTotal = regularTotal + numSlots
        end
        for slot = 1, numSlots do
            local info = src:Info(bag, slot)
            if info then
                if bag == 5 and not restricted then
                    reagentUsed = reagentUsed + 1
                elseif not restricted then
                    regularUsed = regularUsed + 1
                end
                local itemLink = src:Link(bag, slot)
                local d = AcquireSlotTable()
                d.bag = bag; d.slot = slot; d.info = info; d.itemLink = itemLink
                if live then EUI_Bags.ApplyBindKeyword(info, bag, slot) end
                -- Pre-cache per-item data for RenderButton (zero API calls at render time)
                if itemLink then
                    local facts = _linkFacts[itemLink]
                    local q, bindType, isGear
                    if facts then
                        q, bindType, isGear = facts.q, facts.bindType, facts.isGear
                    else
                        local _
                        _, _, q, _, _, _, _, _, _, _, _, _, _, bindType = GetItemInfo(itemLink)
                        isGear = IsGearItem(itemLink)
                        if q ~= nil then
                            if _linkFactsN >= 4000 then wipe(_linkFacts); _linkFactsN = 0 end
                            facts = { q = q, bindType = bindType, isGear = isGear }
                            _linkFacts[itemLink] = facts
                            _linkFactsN = _linkFactsN + 1
                        end
                    end
                    local loc
                    if live then _slotLoc:SetBagAndSlot(bag, slot); loc = _slotLoc end
                    -- Slot-grouping fields (_equipSlot/_classID/_subclassID) are NOT
                    -- pre-cached here: GetArmorySlotBucket fetches them lazily, only
                    -- for gear items and only while Group Gear by Slot is on, so the
                    -- feature costs nothing on the refresh path when disabled.
                    d._giQuality = q
                    d._giBindType = bindType
                    -- Track rank + cooldown: only for types that need them
                    d._isGear = isGear
                    -- The List view's iLvl column always needs the real level
                    d._giIlvl = isGear and (W:Cfg("showItemlevelInBags") ~= false or EUI_Bags.IsListMode())
                        and GetItemLevelAtLocation(loc, itemLink) or nil
                    -- Upgrade tracks: the grid's item level color and rank; the
                    -- List view only while its Track column shows or sorts.
                    if isGear and GetUpgradeTrack
                        and (not EUI_Bags.IsListMode() or ns.ListUsesColumn("track")) then
                        local rankText, trackColor
                        if facts and facts.trackText then
                            rankText, trackColor = facts.trackText, facts.trackColor
                        else
                            rankText, trackColor = GetUpgradeTrack(itemLink)
                            if facts and rankText and rankText ~= "" then
                                facts.trackText, facts.trackColor = rankText, trackColor
                            end
                        end
                        if rankText and rankText ~= "" then
                            d._giTrackRank = rankText
                            d._giTrackColor = trackColor
                        elseif d._giIlvl and not (W:Cfg("itemlevelUseCustomColor") and W:Cfg("itemlevelCustomColor")) then
                            d._giTrackColor = EUI.GetCraftedTrackColor(itemLink)
                        end
                    end
                    -- Warbound check (warbank dim overlay) + WuE bind check (gear only, when bind-type text is enabled).
                    if loc and C_Item.DoesItemExist(loc) then
                        if C_Bank and C_Bank.IsItemAllowedInBankType then
                            d._isWarbound = C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, loc)
                        end
                        if isGear and not info.isBound and W:Cfg("bagDisplayBindType") then
                            d._isWuE = C_Item.IsBoundToAccountUntilEquip(loc)
                        end
                    end
                    -- Keystone data (rare, fast string match gates the API calls)
                    if info.itemID == 180653 or itemLink:find("keystone:", 1, true) then
                        local ksMap, ksLvl = itemLink:match("keystone:[^:]*:(%d+):(%d+)")
                        if ksLvl then
                            d._ksLevel = ksLvl
                            d._ksAbbrev = AbbrevDungeon(tonumber(ksMap))
                            local ok, color = pcall(C_ChallengeMode.GetKeystoneLevelRarityColor, tonumber(ksLvl))
                            if ok and color then
                                d._ksR = color.r; d._ksG = color.g; d._ksB = color.b
                            end
                        end
                    end
                    -- Cooldown (any item can have a cooldown: trinkets, consumables, toys, etc.)
                    if live then
                        local cdStart, cdDur, cdEnable = C_Container.GetContainerItemCooldown(bag, slot)
                        if cdEnable and cdEnable ~= 0 and cdStart > 0 and cdDur > 0 then
                            d._cdStart = cdStart; d._cdDuration = cdDur
                        end
                        -- _isQuest (any quest item, incl. active objectives + starters) drives the gold
                        -- border; _isQuestStarter (questID set but inactive) is Blizzard's "!" and drives the corner marker.
                        d._isQuest, d._isQuestStarter = ns.GetSlotQuestFlags(bag, slot)
                    end
                end
                tempItems[#tempItems + 1] = d
            elseif bag ~= KEYRING then
                local d = AcquireSlotTable()
                d.bag = bag; d.slot = slot
                emptySlots[#emptySlots + 1] = d
            end
        end
    end

    -- 1b. Detect manual item swaps and update saved visual order
    local isAllItems = W.sel == 0 and not W.group
    local swapDetected = liveBags and DetectAndApplySwaps(tempItems, isAllItems)
    if liveBags then TakeBagSnapshot(tempItems) end

    -- Only an item-event pass with no put-in holds
    local held = false
    if holdOn then
        W.holdWasOn = true
        held = ns.Hold.BeginPass(W.key, HoldBagTotals(tempItems))
    elseif W.holdWasOn then
        W.holdWasOn = false
        ns.Hold.BeginPass(W.key)
    end

    -- Show blocked-swap tooltip in category/group views (not All Items, not OneBag)
    if swapDetected and not isAllItems and W.sel ~= -1 and W.sel ~= -2 then
        if EUI.ShowWidgetTooltip then
            -- Controller cursor: the pointer may be hidden, so anchor to the window.
            EUI.ShowWidgetTooltip(EUI_Bags, "Positions can only be changed\nin the All Items, OneBag, or MultiBag views", (not EUI.PadInUse()) and { anchor = "cursor" } or nil)
            C_Timer.After(3, ns.WinLater(function()
                EUI.HideWidgetTooltip()
            end))
        end
    end

    -- 2. Classify all items and get counts
    if not W.dataPending then W.dataPending, W.dataAnswered = {}, {} end
    local categoryCounts, totalCount = EUI_CategoryManager:ClassifyAll(tempItems, nil, src, W)
    SyncItemDataWatch()

    -- 2a. Snapshot slot->category mapping for partial refresh
    local categorizeReagents = BP().bagCategorizeReagents == true
    local reagentCount = 0
    wipe(_slotCategories)
    for _, data in ipairs(tempItems) do
        if data.categoryIndex and data.bag and data.slot then
            _slotCategories[data.bag * 1000 + data.slot] = data.categoryIndex
            if categorizeReagents and data.bag == 5 then reagentCount = reagentCount + 1 end
        end
    end

    -- 2b. Count the Pinned Items, Recent Items and Reagent Bag shortcuts
    local recentCatIdx, pinnedCatIdx, reagentCatIdx
    do
        local cats = EUI_CategoryManager:GetCategories()
        for i, cat in ipairs(cats) do
            if cat.isRecent then recentCatIdx = i end
            if cat.isPinned then pinnedCatIdx = i end
            if categorizeReagents and cat.isReagentBag then reagentCatIdx = i end
        end
    end
    local showPinned = W:Cfg("bagShowPinnedItems") ~= false
    local pinnedSet = PinnedItems()
    local hidePinned = W:Cfg("bagHidePinnedInCategories") == true
    -- Dim Items in OneBag/MultiBag: in those views (-1 / -2), while the Pinned
    -- Items quickview shows there, a pinned item is drawn dimmed in its bag
    -- section (the slot and row painters skip the quickview's own copy).
    local dimPinned = (W.sel == -1 or W.sel == -2)
        and W:Cfg("bagPinnedInOneBag") ~= false and W:Cfg("bagDimPinnedInOneBag") == true
    if pinnedCatIdx and pinnedSet and showPinned then
        local pinnedCount = 0
        for _, data in ipairs(tempItems) do
            if data.info and data.info.itemID and IsItemPinned(pinnedSet, data.itemLink, data.info.itemID) then
                pinnedCount = pinnedCount + 1
                if dimPinned then data._pinDim = true end
                if hidePinned then
                    -- Keep the category for sorting and gear/stack handling.
                    data._pinnedOnly = true
                    local ci = data.categoryIndex
                    if ci then
                        categoryCounts[ci] = categoryCounts[ci] - 1
                        if reagentCatIdx and data.bag == 5 then reagentCount = reagentCount - 1 end
                    end
                end
            end
        end
        categoryCounts[pinnedCatIdx] = pinnedCount
    end
    local recentCount = 0
    local showRecent = liveBags and BP().bagShowRecentItems ~= false
    if recentCatIdx and EUI_Bags._recentItems and showRecent then
        for _, data in ipairs(tempItems) do
            if not data._pinnedOnly and EUI_Bags.IsRecentEntry(data) then
                recentCount = recentCount + 1
            end
        end
        categoryCounts[recentCatIdx] = recentCount
    end
    -- The Reagent Bag shortcut counts physical slots alongside their item categories.
    if reagentCatIdx then categoryCounts[reagentCatIdx] = reagentCount end

    -- 3. Update sidebar
    BuildSidebarButtons(categoryCounts, totalCount)

    -- Cache counts for partial refresh
    _lastCatCounts = categoryCounts
    _lastTotalCount = totalCount

    -- 4. Filter items by selected category/group + search
    local isRecentView = recentCatIdx and W.sel == recentCatIdx
    local isPinnedView = pinnedCatIdx and W.sel == pinnedCatIdx
    local reagentView = not W.group and W.sel == reagentCatIdx and reagentCatIdx or nil
    local filterSet = nil  -- nil = show all
    do
        local cats = EUI_CategoryManager:GetCategories()
        -- The "Item Set Gear" anchor view (and any group holding it) folds in the
        -- split-mode set children; a group keeps them when they are separated too.
        local function AddSetChildren(anchorIdx, inGroup)
            if not W:Cfg("bagSplitSetGearBySet") then return end
            if not inGroup and not EUI_CategoryManager:FoldSetChildren(W) then return end
            if not (cats[anchorIdx] and cats[anchorIdx].isSetGear and not cats[anchorIdx].isEquipSet) then return end
            for i, c in ipairs(cats) do
                if c.isEquipSet then filterSet[i] = true end
            end
        end
        if W.group then
            filterSet = {}
            local members = EUI_CategoryManager:GetGroupMembers(W.group)
            for _, mi in ipairs(members) do
                filterSet[mi] = true
                AddSetChildren(mi, true)
            end
        elseif W.sel > 0 and not isRecentView and not isPinnedView and not reagentView then
            filterSet = { [W.sel] = true }
            AddSetChildren(W.sel)
        end
    end

    local displayItems = {}
    for _, data in ipairs(tempItems) do
        local show = true
        if isRecentView then
            show = EUI_Bags._recentItems and EUI_Bags.IsRecentEntry(data)
        elseif isPinnedView then
            show = data.info and data.info.itemID and pinnedSet and IsItemPinned(pinnedSet, data.itemLink, data.info.itemID)
        elseif reagentView then
            show = data.bag == 5 and data.categoryIndex
        elseif filterSet then
            show = data.categoryIndex and filterSet[data.categoryIndex]
        end
        if data._pinnedOnly and (isRecentView or reagentView or filterSet) then show = false end
        if show and data.info and data.info.isFiltered then show = false end
        if show then displayItems[#displayItems + 1] = data end
    end

    -- 4a. A virtual view (another addon's entry in the top list) is selected: each
    -- shown item gets its group. Nothing runs while no view is registered.
    local view = EUI_CategoryManager:GetViewByIndex(W.sel)
    if view then
        -- _vg = the item's group (0 = Other). A view that keeps Pinned / Recent (the same
        -- switches as All Items) also marks the items those sections repeat: _vgPin, _vgRec.
        -- As in All Items, such an item stays in its group too. Only a pinned item that is
        -- hidden in its category (_pinnedOnly, Hide Items in Their Categories) leaves it: _vgOnly.
        -- Junk (what Sell Junk sells, while the Junk Marker is on) is not offered to the
        -- provider: _vgJunk files it in a Junk section of ours, drawn last, or in Other
        -- while the Junk category is turned off (elsewhere it goes to the catch-all
        -- then). An item whose link has not loaded is not offered either and stays
        -- unstamped (_vg nil): it is not drawn, as in All Items.
        local keepPin = view.keepPinned and showPinned and pinnedSet or nil
        local keepRec = view.keepRecent and showRecent and EUI_Bags._recentItems ~= nil
        local junkCat = EUI_CategoryManager:GetCategories()[EUI_CategoryManager._junkCatIdx or 0]
        local junkSection = not (junkCat and EUI_CategoryManager:IsCategoryOff(junkCat, BP().bagDisabledCategories))
        for _, data in ipairs(displayItems) do
            local info = data.info
            local itemID = info and info.itemID
            local link = data.itemLink
            if link then
                local quality = info and info.quality
                local junk = EUI_CategoryManager:IsJunk(itemID, quality) or nil
                data._vgJunk = junkSection and junk or nil
                data._vg = junk and 0
                    or EUI_CategoryManager:ClassifyView(view, link, itemID, live and data.bag or nil, live and data.slot or nil, quality)
                data._vgPin = keepPin and itemID and IsItemPinned(keepPin, link, itemID) or nil
                data._vgOnly = data._vgPin and data._pinnedOnly or nil
                data._vgRec = keepRec and not data._pinnedOnly and EUI_Bags.IsRecentEntry(data) or nil
            else
                data._vg, data._vgJunk, data._vgPin, data._vgOnly, data._vgRec = nil, nil, nil, nil, nil
            end
        end
    end

    -- 4b. Pending resort: sort + save order for categories invalidated by group changes (reuses already-scanned tempItems, no bag re-scan).
    local _pendingResortCats, _pendingResortGroups = W.pools.resortCats, W.pools.resortGroups
    if live and (next(_pendingResortCats) or next(_pendingResortGroups)) then
        local cats = EUI_CategoryManager:GetCategories()
        local itemsByCat = {}
        for _, data in ipairs(tempItems) do
            local ci = data.categoryIndex
            if ci then
                if not itemsByCat[ci] then itemsByCat[ci] = {} end
                itemsByCat[ci][#itemsByCat[ci] + 1] = data
            end
        end
        for ci in pairs(_pendingResortCats) do
            local items = itemsByCat[ci] or {}
            if #items > 1 then PreCacheSortFields(items); table.sort(items, VisualSortCompare) end
            SaveCategoryOrder(ci, items)
        end
        for gn in pairs(_pendingResortGroups) do
            local members = EUI_CategoryManager:GetGroupMembers(gn)
            if members and #members > 0 then
                local merged = {}
                for _, mi in ipairs(members) do
                    for _, data in ipairs(itemsByCat[mi] or {}) do
                        merged[#merged + 1] = data
                    end
                end
                if #merged > 1 then PreCacheSortFields(merged); table.sort(merged, VisualSortCompare) end
                SaveCategoryOrder(gn, merged)
            end
        end
        wipe(_pendingResortCats)
        wipe(_pendingResortGroups)
    end

    -- OneBag gives each WoW Forever special bag a section of its own.
    local spBags = 0
    if special then
        for _ in pairs(special) do spBags = spBags + 1 end
    end

    -- Auto-size: pick a column count keeping the window near its base shape (columns grow
    -- ~sqrt of slot count) while fitting the active tab. Grows only, never shrinks while open
    -- (running max in _asCols, reset on close) unless Auto-Size's Shrink is on; HEIGHT follows rendered content up to the screen cap. Decided BEFORE GetColumns() so the grid renders at this count.
    if EUI_Bags.AutoSizeOn() then
        local baseCols = W:Columns()
        -- tuned at the default 38 px pitch, scaled to the current one
        local pitch = W.slotSize + W.spacing
        local BASE_ROWS = 15 * 38 / pitch  -- rows visible at the base (W.fixedHeight) height
        local HDR = 0.74 * 38 / pitch      -- section-header height in slot-row units (~28/38)
        -- Slot count (n) + section-header count (S) for the active tab. Headers add HEIGHT
        -- but not WIDTH, so they MUST fold into the estimate or a header-heavy tab (All Items with many categories) grows taller than wide.
        local n, S
        if W.sel > 0 and not W.group then
            n = (categoryCounts and categoryCounts[W.sel]) or #tempItems
            -- The anchor view folds in its set children's items; count them too
            if EUI_CategoryManager:FoldSetChildren(W) then
                local szCats = EUI_CategoryManager:GetCategories()
                local selCat = szCats[W.sel]
                if selCat and selCat.isSetGear and not selCat.isEquipSet and categoryCounts then
                    for i, c in ipairs(szCats) do
                        if c.isEquipSet then n = n + (categoryCounts[i] or 0) end
                    end
                end
            end
            S = 1
        elseif W.sel == 0 and not W.group then
            -- All Items: one section per non-empty category
            n = #tempItems + #emptySlots
            S = 0
            if categoryCounts then
                -- Set children fold into their anchor's section: count them as one
                local sizeCats = EUI_CategoryManager:FoldSetChildren(W) and EUI_CategoryManager:GetCategories() or nil
                local hasSetChild = false
                for i, c in pairs(categoryCounts) do
                    if i ~= reagentCatIdx and c and c > 0 then
                        if sizeCats and sizeCats[i] and sizeCats[i].isEquipSet then hasSetChild = true
                        else S = S + 1 end
                    end
                end
                if hasSetChild then S = S + 1 end
            end
            if S < 1 then S = 1 end
        elseif view then
            -- Virtual view: one section per group (+ "Other", + Pinned / Recent when
            -- it keeps them, + our Junk section while the Junk Marker is on); no
            -- empty slots drawn
            n = #displayItems
            S = #view.groups + 1 + (view.keepPinned and 1 or 0) + (view.keepRecent and 1 or 0)
                + (EUI_CategoryManager:IsJunkMarkerEnabled() and 1 or 0)
        elseif W.sel == -2 then
            -- MultiBag: one section per bag that has slots (+ reagent)
            n = #tempItems + #emptySlots
            S = 0
            for _, bag in ipairs(src:Containers()) do if src:NumSlots(bag) > 0 then S = S + 1 end end
            if S < 1 then S = 1 end
        else
            -- OneBag / group view: a few sections (pinned/recent/main/reagent,
            -- plus OneBag's special bags)
            n = #tempItems + #emptySlots
            S = 3 + (W.sel == -1 and spBags or 0)
        end
        n = math.max(n, 1)
        -- Compact: no header rows; each block's gap and part-filled last row
        -- (about a cell) and the label bands are folded into the cell count
        -- as an estimate
        if EUI_Bags.IsCompactMode() then
            n = (n + S - 1) * (1 + ns.CompactBandHeight() / (W.slotSize + W.spacing))
            S = 0
        end
        local ideal = baseCols
        -- Only grow when the tab won't fit at the base column count.
        if math.ceil(n / baseCols) + math.ceil(HDR * S) > BASE_ROWS then
            -- Cols such that item+header rows keep the base rows:cols slope (grow together):
            -- solve A*cols^2 - HDR*S*cols - n = 0, where A = BASE_ROWS/baseCols.
            local A = BASE_ROWS / baseCols
            local hs = HDR * S
            ideal = math.ceil((hs + math.sqrt(hs * hs + 4 * A * n)) / (2 * A))
        end
        local sbW = GetSidebarWidth()
        local sc = EUI_Bags:GetScale(); if not sc or sc <= 0 then sc = 1 end
        local maxGridW = (UIParent:GetWidth() / sc) * 0.95 - sbW - 30
        local maxCols = math.max(baseCols, math.floor(maxGridW / (W.slotSize + W.spacing)))
        if ideal < baseCols then ideal = baseCols end
        if ideal > maxCols then ideal = maxCols end
        local cols = EUI_Bags.AutoSizeNext(ideal, EUI_Bags._asCols)
        -- Shrink would reflow the held groups: a held pass keeps the columns
        if held and EUI_Bags._asCols and cols < EUI_Bags._asCols then cols = EUI_Bags._asCols end
        EUI_Bags._asCols = cols
    end

    local columns = GetColumns()
    local sidebarW = GetSidebarWidth()
    local headerH = EUI_Bags.Header:GetHeight()
    local gridPadX = 10
    local gridW = columns * (W.slotSize + W.spacing)
    -- List rows take the grip-set width (List has no Auto-Size), by default the default pitch's
    if EUI_Bags.IsListMode() then
        gridW = W:State("listWidth") or columns * LIST_PITCH
    end
    local scrollbarPad = SCROLLBAR_HIT_W + 2

    -- Update scroll frame left edge to track sidebar width
    local sf = EUI_Bags._scrollFrame
    local child = EUI_Bags._scrollChild
    if sf then
        sf:ClearAllPoints()
        sf:SetPoint("TOPLEFT", EUI_Bags, "TOPLEFT", sidebarW, -(headerH + 1))
        sf:SetPoint("BOTTOMRIGHT", EUI_Bags.Footer, "TOPRIGHT", EUI_Bags._scrollRightInset, 0)
    end
    if child then
        child:SetWidth(gridW + gridPadX * 2 + scrollbarPad)
    end

    -- Both views below paint with the current panel state, merging or not
    -- (slot views and an unmerged list never reach MergeDuplicates). The unmerge
    -- state is set again by whichever merge helper runs in this paint.
    W.paintedPanelOpen = W.itemPanelOpen
    EUI_Bags._paintedUnmerged = nil

    -- no live items laid out under the offline panel (select modes would hit them)
    local liveItems, liveEmpty = tempItems, emptySlots

    -- List display (latched per session): rows replace the grid; the column
    -- header bar takes the top of the scroll area
    if EUI_Bags.IsListMode() and sf then
        local listH, colHdrH = ns.RenderListView(displayItems, {
            -- Left / Right Gap: space between the list area edges and the rows
            rowW = math.max(100, gridW + gridPadX * 2 + scrollbarPad - (W:Cfg("bagListGapL") or 15) - (W:Cfg("bagListGapR") or 23)),
            startX = W:Cfg("bagListGapL") or 15,
            leftX = sidebarW, topY = -(headerH + 1),
            allItems = isAllItems,
            slotView = (W.sel == -1 and "one") or (W.sel == -2 and "multi") or nil,
            -- A virtual view: sections by its groups; Pinned / Recent sections only
            -- when it keeps them (view.keepPinned / keepRecent)
            view = view,
            -- Same rule as the grid's Recent Items section
            recent = (showRecent and (view and view.keepRecent
                or not view and (isAllItems or (W.sel < 0 and BP().bagRecentInOneBag == true))))
                and EUI_Bags._recentItems or nil,
            -- The Recent Items tab: its items in one newest-first section
            recentOnly = isRecentView or nil,
            reagentView = reagentView,
            -- Empty rows only when nothing is search-filtered out
            emptySlots = (#displayItems == #liveItems) and liveEmpty or nil,
            -- Same rule as the grid's Pinned Items section
            pinned = (showPinned and (view and view.keepPinned
                or not view and (isAllItems or (W.sel < 0 and W:Cfg("bagPinnedInOneBag") ~= false))))
                and pinnedSet or nil,
        })
        sf:SetPoint("TOPLEFT", EUI_Bags, "TOPLEFT", sidebarW, -(headerH + 1 + colHdrH))
        FinishRefresh(-(listH + colHdrH), gridW + gridPadX * 2 + scrollbarPad + 2, sidebarW, regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)
        return
    end

    local curY = ns.RenderGridView(liveItems, displayItems, liveEmpty, child, columns, gridW, gridPadX, showPinned, pinnedSet)

    -- Compact: the window drops the remainder its widest band leaves short of
    -- the columns, less than a cell (ns.CompactBagsContentW). While open it
    -- only grows back, so a refresh never pulls the edge in under the cursor;
    -- a new column count, or a close, starts over.
    if EUI_Bags.IsCompactMode() then
        local w = ns.CompactBagsContentW()
        if w and w < gridW then
            if EUI_Bags._compactCols ~= columns then
                EUI_Bags._compactCols, EUI_Bags._compactW = columns, w
            elseif w > (EUI_Bags._compactW or 0) then
                EUI_Bags._compactW = w
            end
            gridW = EUI_Bags._compactW
        else
            EUI_Bags._compactCols, EUI_Bags._compactW = columns, gridW
        end
        if child then child:SetWidth(gridW + gridPadX * 2 + scrollbarPad) end
    end

    FinishRefresh(curY, gridW + gridPadX * 2 + scrollbarPad + 2, sidebarW, regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)

    -- A held group outgrew its cells: lay out once more without the hold
    if held and ns.Hold.ReleaseOutgrown(W.key) then EUI_Bags:RefreshInventory() end
end

-------------------------------------------------------------------------------
--  Reagent Bag Refresh
-------------------------------------------------------------------------------
function EUI_BagsReagent:RefreshInventory()
    if not EUI_BagsReagent:IsVisible() then return end
    -- Same secure-button rule as EUI_Bags:RefreshInventory: viewing in combat is fine, creating is not (GetOrCreateReagentSlot refuses); mark pending so combat-end tops up.
    if InCombatLockdown() then EUI_Bags._refreshPendingCombat = true end
    local tempItems = {}
    local numSlots = C_Container.GetContainerNumSlots(5)
    if numSlots > 0 then
        for slot = 1, numSlots do
            local info = C_Container.GetContainerItemInfo(5, slot)
            tempItems[#tempItems + 1] = { bag = 5, slot = slot, info = info }
        end
    end

    for _, btn in pairs(reagentSlots) do btn:GetParent():Hide() end

    local startX, startY = 15, -45
    local REAGENT_COLUMNS = 4
    for i, data in ipairs(tempItems) do
        local btn = GetOrCreateReagentSlot(i)
        if btn then  -- nil during combat (avoids minting tainted secure buttons)
        local parent = btn:GetParent()
        parent:ClearAllPoints()
        parent:Show()
        btn:Show()
        btn:SetID(data.slot)
        parent:SetID(data.bag)
        local itemLink = data.info and C_Container.GetContainerItemLink(data.bag, data.slot)

        if not data.info then
            btn:SetItemButtonTexture(nil)
            btn:SetItemButtonCount(0)
            SetItemButtonDesaturated(btn, false)
            if btn.icon then btn.icon:Hide() end
            if btn.ItemLevelText then btn.ItemLevelText:SetText("") end
            SetInsetBorderColor(btn, 0.25, 0.25, 0.25, 1)
            if btn._fvSlotBorder then ns.SetForeverSlotQuestBorder(btn, false) end
        else
            if btn.icon then btn.icon:Show() end
            ns.SetSlotIcon(btn, data.info.iconFileID)
            btn:SetItemButtonCount(data.info.stackCount)
            SetItemButtonDesaturated(btn, data.info.isLocked)
            local filtered = data.info.isFiltered
            btn:SetAlpha(filtered and 0.2 or 1)
            if btn._textOverlay then btn._textOverlay:SetAlpha(filtered and 0.2 or 1) end

            if btn.ItemLevelText and data.info.itemID then
                local showItemlevel = W:Cfg("showItemlevelInBags") ~= false
                if showItemlevel then
                    if itemLink then
                        local _, _, quality = GetItemInfo(itemLink)
                        if IsGearItem(itemLink) then
                            local loc = ItemLocation:CreateFromBagAndSlot(data.bag, data.slot)
                            local level = GetItemLevelAtLocation(loc, itemLink)
                            local fs = W:Cfg("itemlevelFontSize") or 12
                            btn.ItemLevelText:SetFont(STANDARD_TEXT_FONT, fs, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
                            btn.ItemLevelText:SetText(level or "")
                            local r, g, b
                            if W:Cfg("itemlevelUseCustomColor") and W:Cfg("itemlevelCustomColor") then
                                r, g, b = W:Cfg("itemlevelCustomColor").r, W:Cfg("itemlevelCustomColor").g, W:Cfg("itemlevelCustomColor").b
                            else
                                r, g, b = GetItemQualityColor(quality or 1)
                            end
                            btn.ItemLevelText:SetTextColor(r, g, b, 1)
                        else btn.ItemLevelText:SetText("") end
                    else btn.ItemLevelText:SetText("") end
                else btn.ItemLevelText:SetText("") end
            end

            local r, g, b = ns.QualityBorderColor(data.info.quality or 1)
            SetInsetBorderColor(btn, r, g, b, 1)
            if btn._fvSlotBorder then
                ns.SetForeverSlotQuestBorder(btn, ns.GetSlotQuestFlags(data.bag, data.slot))
            end
        end
        UpdatePawnArrow(btn, itemLink)
        if next(EUI_Bags.itemOverlayIcons) ~= nil then
            data.itemLink = itemLink
            EUI_Bags.RunItemOverlays(btn, data)
        end
        -- Tooltip requery after the slot re-assignment (see RenderButton).
        if GameTooltip:IsOwned(btn) then
            if data.info and btn.UpdateTooltip then btn:UpdateTooltip() else GameTooltip:Hide() end
        end

        local col = (i - 1) % REAGENT_COLUMNS
        local row = math.floor((i - 1) / REAGENT_COLUMNS)
        parent:SetPoint("TOPLEFT", startX + (col * (W.slotSize + W.spacing)), startY - (row * (W.slotSize + W.spacing)))
        end
    end

    EUI_BagsReagent:SetWidth((REAGENT_COLUMNS * (W.slotSize + W.spacing)) + 30)
    EUI_BagsReagent:SetHeight(math.abs(startY) + (math.ceil(#tempItems / REAGENT_COLUMNS) * (W.slotSize + W.spacing)) + 40)
    -- Relaxed Animations: the reagent bag just showed, so its slots wave in
    if ns._motion and EUI_BagsReagent._waveAt == GetTime() then WaveSlots(EUI_BagsReagent) end
end

function EUI_BagsWindow:RefreshBags()
    if not EUI_BagsWindow:IsVisible() then return end
    for _, btn in pairs(bagSlots) do btn:GetParent():Hide() end
    local startX, startY = 10, -10
    local BAG_COLUMNS = 6
    for _, i in ipairs(W.source:Containers()) do
        local displayIdx = i + 1
        local btn = GetOrCreateBagSlot(displayIdx)
        local parent = btn:GetParent()
        btn:SetID(i)
        parent:Show()
        local invID = C_Container.ContainerIDToInventoryID(i)
        local texture = GetInventoryItemTexture("player", invID)
        local quality = GetInventoryItemQuality("player", invID) or 0
        local free = C_Container.GetContainerNumFreeSlots(i)
        local total = C_Container.GetContainerNumSlots(i)
        if i == 0 then btn.icon:SetTexture(133633)
        elseif texture then btn.icon:SetTexture(texture)
        else btn.icon:SetTexture("Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag") end
        if total > 0 then btn.Count:SetText(free); btn.Count:Show()
        else btn.Count:Hide() end
        local bdrR, bdrG, bdrB = 0.25, 0.25, 0.25
        if quality > 0 then bdrR, bdrG, bdrB = ns.QualityBorderColor(quality) end
        SetInsetBorderColor(btn, bdrR, bdrG, bdrB, 1)
        btn._bdrR, btn._bdrG, btn._bdrB = bdrR, bdrG, bdrB

        -- Blizzard's bag bar order: backpack on the right, reagent bag on the left
        parent:ClearAllPoints()
        parent:SetPoint("TOPLEFT", EUI_BagsWindow, "TOPLEFT", startX + ((BAG_COLUMNS - 1 - i) * (W.slotSize + W.spacing)), startY)
    end
    EUI_BagsWindow:SetSize((BAG_COLUMNS * (W.slotSize + W.spacing)) + 15, W.slotSize + 20)
end

I.CreateBagScrollFrame, I.GetOrCreateCatHeader = CreateBagScrollFrame, GetOrCreateCatHeader
I.GetOrCreateExpSubHeader = GetOrCreateExpSubHeader
I.ShowRecentClearButton = ShowRecentClearButton
I.broken = false
