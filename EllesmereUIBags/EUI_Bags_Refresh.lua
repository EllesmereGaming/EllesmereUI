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

local GetItemInfo = C_Item.GetItemInfo
local GetItemQualityColor = C_Item.GetItemQualityColor
local EUI = EllesmereUI
local GetUpgradeTrack = EUI.GetUpgradeTrack
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring  -- -1 on both clients; only wow forever has keys in it

local AbbrevDungeon, BP, GetColumns = I.AbbrevDungeon, I.BP, I.GetColumns
local GetItemLevelAtLocation, IsGearItem = I.GetItemLevelAtLocation, I.IsGearItem
local IsItemPinned, SetBagFont, SLOT_SIZE = I.IsItemPinned, I.SetBagFont, I.SLOT_SIZE
local SPACING, _pendingResortCats = I.SPACING, I._pendingResortCats
ns.OnSlotMetrics(function(m) SLOT_SIZE, SPACING = m[1], m[2] end)
local _pendingResortGroups, _slotCategories = I._pendingResortGroups, I._slotCategories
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
local SetGearCatSet, SetPaintedPanelOpen = I.SetGearCatSet, I.SetPaintedPanelOpen

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._bagsInternals, which hands the value to every copy.
-- (the selection is the window's: win.GetSelection)
local _anyItemPanelOpen = I._anyItemPanelOpen
I.anyItemPanelOpenSetters[#I.anyItemPanelOpenSetters + 1] = function(v) _anyItemPanelOpen = v end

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
local _catHeaders = {}  -- pool of header frames
-- each window keeps its own headers (both can be open at once); these are the bags'
EUI_Bags._catHeaders = _catHeaders

-- win: the window whose pool to take from (the bags when nil)
local function GetOrCreateCatHeader(idx, win)
    win = win or EUI_Bags
    local pool = win._catHeaders
    if pool[idx] then return pool[idx] end
    local f = CreateFrame("Frame", nil, win)
    f._win = win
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
    f._line:SetPoint("RIGHT", f, "RIGHT", -SPACING, 0)
    f._line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
    if ns.BagsForever() then
        ns.SetForeverBagSectionColors(f._label, f._line)
    end
    pool[idx] = f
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
        hit = CreateFrame("Frame", nil, hdr)
        hit:SetPoint("TOPLEFT", hdr._label, "TOPLEFT", 0, 2)
        hit:SetPoint("BOTTOMRIGHT", hdr._label, "BOTTOMRIGHT", 0, -2)
        hit:SetScript("OnEnter", HeaderHintOnEnter)
        hit:SetScript("OnLeave", EUI.HideWidgetTooltip)
        -- After the scripts: motion only, never clicks
        hit:SetMouseClickEnabled(false)
        hdr._hintHit = hit
    end
    hit:SetMouseMotionEnabled(text ~= nil and ns.PassClicks(hit))
end
end

-- A header link ("Hide", "Clear") is as wide as its text, never under minW
function ns.FitHeaderLink(btn, minW)
    btn:SetWidth(math.max(minW, math.ceil(btn._fs:GetUnboundedStringWidth() or 0) + 2))
end

-- "Clear" link on a Recent Items header, sitting just left of its "Hide" link
-- (or at the header's right edge when there is none, as in the list).
-- Opt-in (bagShowRecentClear, default off): callers gate on the setting, so a
-- user who never enables it never has the button built. Pooled on the header
-- like _hideBtn; hidden by the per-refresh header reset.
local function ShowRecentClearButton(hdr, hideBtn)
    if not hdr._clearBtn then
        local cb = CreateFrame("Button", nil, hdr)
        cb:SetSize(34, 16)
        cb._fs = cb:CreateFontString(nil, "OVERLAY")
        SetBagFont(cb._fs, 9)
        cb._fs:SetAllPoints()
        cb._fs:SetText(EllesmereUI.L("Clear"))
        cb._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        cb:SetScript("OnEnter", function(self)
            self._fs:SetTextColor(1, 1, 1, 0.9)
            EUI.ShowWidgetTooltip(self, "Clears the Recent Items list.")
        end)
        cb:SetScript("OnLeave", function(self)
            self._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
            EUI.HideWidgetTooltip()
        end)
        cb:SetScript("OnClick", function()
            if EUI_Bags.ClearRecentItems then EUI_Bags:ClearRecentItems() end
        end)
        hdr._clearBtn = cb
    end
    ns.FitHeaderLink(hdr._clearBtn, 34)
    hdr._clearBtn:ClearAllPoints()
    if hideBtn then
        hdr._clearBtn:SetPoint("RIGHT", hideBtn, "LEFT", -6, 0)
    else
        hdr._clearBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
    end
    hdr._clearBtn:Show()
    return hdr._clearBtn
end

-- Indented subheaders under a category (expansion names) for All Items nesting
local _expSubHeaders = {}
EUI_Bags._expSubHeaders = _expSubHeaders

local function GetOrCreateExpSubHeader(idx, win)
    win = win or EUI_Bags
    local pool = win._expSubHeaders
    if pool[idx] then return pool[idx] end
    local f = CreateFrame("Frame", nil, win)
    f:SetHeight(16)
    f._label = f:CreateFontString(nil, "OVERLAY")
    SetBagFont(f._label, 9)
    f._label:SetPoint("LEFT", f, "LEFT", 0, 0)
    f._label:SetTextColor(0.55, 0.55, 0.55)
    f._label:SetJustifyH("LEFT")
    pool[idx] = f
    return f
end

-------------------------------------------------------------------------------
--  Scroll Frame + Scrollbar for item grid
-------------------------------------------------------------------------------
-- win: the window to give an item area (its frames go on it: _scrollFrame,
-- _scrollChild, _scrollTrack, _updateThumb)
local function CreateBagScrollFrame(win)
    if win._scrollFrame then return end

    local sidebarW = GetSidebarWidth(win)
    local headerH = win.Header:GetHeight()
    local rightInset = ns.BagsForever() and -7 or -1
    win._scrollRightInset = rightInset

    -- ScrollFrame: fills between header, footer, and sidebar
    local sf = CreateFrame("ScrollFrame", nil, win)
    sf:SetPoint("TOPLEFT", win, "TOPLEFT", sidebarW, -(headerH + 1))
    sf:SetPoint("BOTTOMRIGHT", win.Footer, "TOPRIGHT", rightInset, 0)
    sf:EnableMouseWheel(true)

    -- Scroll child: tall frame that holds all items
    local child = CreateFrame("Frame", nil, sf)
    child:SetWidth(sf:GetWidth())
    child:SetHeight(1)  -- updated by RefreshInventory
    child:EnableMouse(false)  -- let clicks pass through to item buttons
    sf:SetScrollChild(child)

    -- Track (always visible)
    local track, _, UpdateThumb = ns.AttachGridScrollbar(win, sf, true, false)
    track:SetPoint("TOPRIGHT", win, "TOPRIGHT", rightInset, -(headerH + 1))
    track:SetPoint("BOTTOMRIGHT", win.Footer, "TOPRIGHT", rightInset, 0)
    -- the footer can take another height between refreshes
    sf:SetScript("OnScrollRangeChanged", UpdateThumb)

    win._scrollFrame = sf
    win._scrollChild = child
    win._scrollTrack = track
    win._updateThumb = UpdateThumb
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
--  height, each only once the cursor left its edge by a few px (GR.SLIP).
--  While dragging, the edges follow the cursor; the content re-lays
--  out every relayoutStep px (frame._resizing set meanwhile) and the width
--  settles on release. OnUpdate only while a drag is held. Double-click
--  resets the window to its default size. The footer's right-edge text keeps
--  clear of whichever icons show (cfg.inset(px)).
--  cfg: step, relayoutStep (optional, default step), minCols, minH,
--  getCols(), getHeight(), save(cols, h) (nil: that edge did not move),
--  finish(), posKey (the profile key of the window's saved spot),
--  reset(), inset(px), isLocked(), setLocked(v), widthOnly() (optional: the
--  window picks its own height, so a drag sets the width alone)
-------------------------------------------------------------------------------
do
-- Art, alphas and the footer text clearance (the lock alone, or the grip with
-- the lock beside it), plus the handlers this block adds: one table keeps the
-- chunk's local count low.
local GR = {
    RESIZE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\resize_element.png",
    LOCKED = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-lock-locked.png",
    UNLOCKED = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-lock-unlocked.png",
    A = 0.4, HOVER = 0.8, LOCK_INSET = 18, GRIP_INSET = 36,
    SLIP = 8,  -- px the cursor goes before an edge follows it
}

-- Pin the top-left corner so only the right and bottom edges move. The pin
-- is the saved spot, unless Anchor to Corner takes the window back
-- to its corner on release (GripStop)
function GR.Pin(frame, cfg, d)
    d.pinned = true
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", d.left, d.top)
    if not ns.WindowCornerOn() then
        ns.StoreSpot(frame, cfg.posKey, { point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = d.left, y = d.top })
    end
end

local function GripStop(grip)
    grip:SetScript("OnUpdate", nil)
    if grip._drag then
        local sameProfile, pinned = grip._drag.profile == BP(), grip._drag.pinned
        grip._drag = nil
        grip:GetParent()._resizing = nil
        grip._cfg.finish()
        -- Back to its corner; without Anchor to Corner the pin saved as the
        -- first edge moved stands. A profile switched to meanwhile keeps its
        -- own spot
        if sameProfile and pinned and ns.WindowCornerOn() then ns.SaveWindowCorner(grip:GetParent(), grip._cfg.posKey) end
        ns.BagsReleased()
    end
    grip:SetAlpha(grip:IsMouseOver() and GR.HOVER or GR.A)
end

local function GripOnUpdate(grip)
    if not IsMouseButtonDown("LeftButton") then GripStop(grip); return end
    local d, cfg = grip._drag, grip._cfg
    if d.profile ~= BP() then return end  -- a profile switched to meanwhile keeps its own size and spot
    local frame = grip:GetParent()
    local cx, cy = GetCursorPosition()
    local es = frame:GetEffectiveScale()
    cx, cy = cx / es, cy / es
    -- An edge stays put, and its size unsaved, until the cursor is SLIP px out
    -- of line with it; from there it follows without a jump
    if not d.wide and math.abs(cx - d.x) >= GR.SLIP then
        d.wide = true
        d.x = d.x + (cx > d.x and GR.SLIP or -GR.SLIP)
    end
    if not d.tall and not d.widthOnly and math.abs(cy - d.y) >= GR.SLIP then
        d.tall = true
        d.y = d.y + (cy > d.y and GR.SLIP or -GR.SLIP)
        d.h = math.floor(frame:GetHeight() + 0.5)  -- a new width may have fitted it anew
    end
    if not (d.wide or d.tall) then return end
    if not d.pinned then GR.Pin(frame, cfg, d) end
    local step = cfg.step
    local dx, cols, h = 0
    if d.wide then
        dx = math.floor(cx - d.x + 0.5)
        dx = math.max((cfg.minCols - d.cols) * step, math.min((d.maxCols - d.cols) * step, dx))
        cols = d.cols + math.floor(dx / step)
    end
    local bucket = math.floor(dx / (cfg.relayoutStep or step))
    if d.tall then h = math.max(cfg.minH, math.min(d.maxH, math.floor(d.h + (d.y - cy) + 0.5))) end
    if dx == d.lastDX and h == d.lastH then return end
    local relayout = bucket ~= d.lastBucket
    d.lastDX, d.lastBucket, d.lastH = dx, bucket, h
    cfg.save(cols, h)
    if relayout then cfg.finish() end
    -- After the refresh, which sets the snapped size
    if d.wide then frame:SetWidth(d.frameW + dx) end
    if h then frame:SetHeight(h) end
end

local function GripOnMouseDown(grip, button)
    if button ~= "LeftButton" then return end
    local frame, cfg = grip:GetParent(), grip._cfg
    local left, top, right, bottom = frame:GetLeft(), frame:GetTop(), frame:GetRight(), frame:GetBottom()
    if not left then return end
    local cx, cy = GetCursorPosition()
    local es = frame:GetEffectiveScale()
    local screenW = UIParent:GetRight() * UIParent:GetEffectiveScale() / es
    local cols, h = cfg.getCols(), cfg.getHeight()
    grip._drag = {
        x = cx / es, y = cy / es, left = left, top = top, cols = cols, h = h, lastBucket = 0, lastDX = 0,
        frameW = frame:GetWidth(), profile = BP(),
        widthOnly = cfg.widthOnly and cfg.widthOnly() or false,
        maxCols = math.max(cols, cols + math.floor((screenW - right) / cfg.step)),
        maxH = math.max(h, h + math.floor(bottom)),
    }
    frame._resizing = true
    -- Keep the hover look while the cursor runs ahead of the snapped edge
    grip:SetAlpha(GR.HOVER)
    grip:SetScript("OnUpdate", GripOnUpdate)
end

local function GripReset(grip)
    GripStop(grip)
    grip._cfg.reset()
end

local function GripOnEnter(grip)
    grip:SetAlpha(GR.HOVER)
    local cfg = grip._cfg
    EUI.ShowWidgetTooltip(grip, cfg.widthOnly and cfg.widthOnly()
        and EllesmereUI.L("Drag to set the width. Double-click to let Auto-Size pick it.")
        or EllesmereUI.L("Drag to resize. Double-click to reset."))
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
    local b = CreateFrame("Button", nil, frame)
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
-- while unlocked. Runs on every refresh, so it repaints only when that state
-- changes.
function ns.UpdateResizeGrip(frame, cfg)
    local grip, lock = frame._resizeGrip, frame._lockBtn
    local locked = cfg.isLocked()
    if lock and frame._gripCfg == cfg and frame._gripLocked == locked then return end
    frame._gripCfg, frame._gripLocked = cfg, locked
    if not lock then
        lock = GR.IconButton(frame, 13, 17)
        lock:SetScript("OnEnter", GR.LockOnEnter)
        lock:SetScript("OnLeave", GR.LockOnLeave)
        lock:SetScript("OnClick", GR.LockOnClick)
        frame._lockBtn = lock
    end
    lock._cfg = cfg
    lock._icon:SetTexture(locked and GR.LOCKED or GR.UNLOCKED)
    lock:ClearAllPoints()
    local inset = GR.LOCK_INSET
    if locked then
        if grip then grip:Hide() end
        lock:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    else
        if not grip then
            grip = GR.IconButton(frame, 18, 18, GR.RESIZE)
            grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
            grip:SetScript("OnMouseDown", GripOnMouseDown)
            grip:SetScript("OnMouseUp", GripStop)
            grip:SetScript("OnDoubleClick", GripReset)
            grip:SetScript("OnEnter", GripOnEnter)
            grip:SetScript("OnLeave", GR.GripOnLeave)
            -- Window closed mid-drag: end the drag instead of resuming on reopen
            grip:SetScript("OnHide", GripStop)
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

local _bagGripCfg = {
    step = SLOT_SIZE + SPACING, minCols = 8, minH = 300,
    getCols = function()
        return EUI_Bags.AutoSizeOn() and EUI_Bags._asCols or BP().bagColumns or 12
    end,
    getHeight = function() return math.floor(EUI_Bags:GetHeight() + 0.5) end,
    save = function(cols, h)
        local p = BP()
        if EUI_Bags.AutoSizeOn() then
            -- Auto-Size keeps this width and fits the height
            p.bagAutoSizeColumns = cols
            EUI_Bags:ResetLayoutWidths()
            return
        end
        if cols then p.bagColumns = cols end
        if h then p.bagHeight = h end
        if EUI_Bags._updateThumb then EUI_Bags._updateThumb() end
    end,
    finish = function() EUI_Bags:RefreshInventory() end,
    posKey = "bagsPosition",
    reset = function()
        local p = BP()
        if EUI_Bags.AutoSizeOn() then
            p.bagAutoSizeColumns = nil
            EUI_Bags:ResetLayoutWidths()
        else
            p.bagColumns, p.bagHeight, p.bagListWidth = nil, nil, nil
        end
        EUI_Bags:RefreshInventory()
    end,
    -- The gold display sits in the footer's bottom-right corner
    inset = I.PositionBagMoney,
    isLocked = function() return BP().bagWindowLocked == true end,
    setLocked = function(v) BP().bagWindowLocked = v and true or false end,
    -- Auto-Size owns the height
    widthOnly = function() return EUI_Bags.AutoSizeOn() end,
}

-- List display: free width (rows have no cell grid), saved in pixels. It keeps
-- the default slot pitch: the slot sliders are for Grid and Compact
local LIST_PITCH = 38
local _bagListGripCfg = setmetatable({
    step = 1, relayoutStep = LIST_PITCH, minCols = 300,
    getCols = function() return BP().bagListWidth or GetColumns() * LIST_PITCH end,
    save = function(w, h)
        local p = BP()
        if w then p.bagListWidth = w end
        if h then p.bagHeight = h end
        if EUI_Bags._updateThumb then EUI_Bags._updateThumb() end
    end,
}, { __index = _bagGripCfg })
-- each window sizes by its own grip settings (these are the bags')
EUI_Bags.gripCfg, EUI_Bags.listGripCfg = _bagGripCfg, _bagListGripCfg
-- a new slot size: grow-only widths start over, and the detached reagent
-- window and bag bar lay out again (the main refresh does the rest)
ns.OnSlotMetrics(function(m)
    _bagGripCfg.step = m[1] + m[2]
    _bagGripCfg.minCols = math.max(1, math.ceil(8 * 38 / (m[1] + m[2])))
    EUI_Bags._compactCols, EUI_Bags._compactW = nil, nil
    EUI_Bags._asCols, EUI_Bags._asMaxGridW, EUI_Bags._asMaxH = nil, nil, nil
    if EUI_BagsReagent:IsShown() and EUI_BagsReagent.RefreshInventory then EUI_BagsReagent:RefreshInventory() end
    if EUI_BagsWindow:IsShown() and EUI_BagsWindow.RefreshBags then EUI_BagsWindow:RefreshBags() end
end)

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

-- a bag type's own count, named by the client's word for it ("Herb Bag", "Soul Bag")
local function FormatTypeSlots(name, used, total, format)
    if format == "free" then return EllesmereUI.Lf("%s: %d free", name, total - used) end
    if format == "free_total" then return EllesmereUI.Lf("%s: %d / %d free", name, total - used, total) end
    return EllesmereUI.Lf("%s: %d / %d", name, used, total)
end
-- the icon as the footer's currencies draw theirs
local function FormatIconSlots(icon, used, total, format)
    local n = format == "used_total" and used or total - used
    return "|T" .. tostring(icon) .. ":17:17:0:1:64:64:5:59:5:59|t |cffffffff" .. n
        .. (format == "free" and "" or " / " .. total) .. "|r"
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
--  keeps its alpha. The two arrays are built at the first wave and reused (the
--  engine copies them at the start).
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
        if not frames then frames, delays = {}, {} end
        n, vTop, vBottom, waveNow = 0, nil, nil, now
        if win._itemSlots then
            local sf = win._scrollFrame
            if not sf then return end
            vTop, vBottom = sf:GetTop(), sf:GetBottom()
            if not (vTop and vBottom) then return end
            AddHolders(win._itemSlots)
            AddHolders(win._listRows)
            local pads = win._emptyPads
            if pads then
                for i = 1, #pads do Add(pads[i]) end
            end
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
        local k = WAVE_STEP / (SLOT_SIZE + SPACING)
        if (hi - lo) * k > WAVE_SPREAD then k = WAVE_SPREAD / (hi - lo) end
        for i = 1, n do delays[i] = (delays[i] - lo) * k end
        M.Cascade(frames, n, DelayOf)
    end
end

-- The normal window height; a content fit never goes under it, but for WoW Forever, the Compact display and
-- Auto-Size's Shrink and Fit Items Only.
local FIXED_H = 650
-- The part of the category list that stays in view under Auto-Size's Fit Items Only
local MIN_LIST_H = 170

-- Sizes the window's height to a content height where it fits its content (Auto-Size, and WoW Forever with no
-- grip-set height), on the running max while open. False where the window keeps its fixed or grip-set height:
-- the bank always.
-- contentH: the live grid's, or the offline panel's while that covers the grid (no live item is laid out under it).
-- win: the window being laid out (its frame, which carries its header, footer and scroll frame)
local function FitWindowHeight(win, contentH, headerH, footerH, sidebarW)
    local autoSize = win.AutoSizeOn()
    -- A grip-set height overrides WoW Forever's grow-only content fit (under Auto-Size the grip sets no height)
    if not (autoSize or (EUI.IS_FOREVER and win == EUI_Bags and not BP()[win.prefs.height])) then return false end
    -- Screen cap (95%, or Auto-Size's Max Height); taller content scrolls
    local maxH, userCap = win.AutoSizeMaxH(not autoSize)
    local fitH = contentH + headerH + footerH + 2
    local neededH
    -- Auto-Size's Fit Items Only: the category list sets no floor, it scrolls
    local itemsOnly = autoSize and win == EUI_Bags and BP().bagAutoSizeItemsOnly == true
    if EUI.IS_FOREVER or win.IsCompactMode() or itemsOnly
        or (autoSize and win == EUI_Bags and BP().bagAutoSizeShrink == true) then
        -- Fit the content instead of flooring at FIXED_H (WoW Forever bags hold far fewer slots, the Compact
        -- display packs them tight, and Auto-Size's Shrink follows the content down: a folded section),
        -- never shorter than the category list; on WoW Forever without Auto-Size the normal height stays the
        -- cap (taller content scrolls).
        if not autoSize then maxH = math.min(maxH, FIXED_H + footerH - FOOTER_H) end
        local sbHdr, sbChild = win._sidebarHdr, win._sidebarChild
        local listH = sbChild and sbChild:GetHeight() or 0
        if itemsOnly then listH = math.min(listH, MIN_LIST_H) end
        local sbH = headerH + footerH + (sbHdr and sbHdr:GetHeight() or 0) + listH
        -- A hidden sidebar (collapsed, no icon strip) sets no floor
        if sidebarW == 0 then sbH = 0 end
        neededH = math.min(math.max(fitH, sbH), maxH)
    else
        -- Cap at the screen first, then floor at FIXED_H so the window is never smaller than normal (even on short screens).
        -- A Max Height the player set wins over that floor.
        neededH = math.max(FIXED_H, math.min(fitH, maxH))
        if userCap then neededH = math.min(neededH, maxH) end
    end
    win._asMaxH = win.AutoSizeNext(neededH, win._asMaxH)
    win:SetHeight(win._asMaxH)
    return true
end

-- The offline panel's items took another height between refreshes (item data that landed, a change of the
-- character it shows): the window follows.
function ns.FitBagsToOffline(offlineH)
    FitWindowHeight(EUI_Bags, offlineH, EUI_Bags.Header:GetHeight(), EUI_Bags._footerH or FOOTER_H, GetSidebarWidth())
    ns.FitWindowWidth(EUI_Bags)
end

local function FinishRefresh(win, curY, gridContentW, sidebarW, regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)
    ns.EndItemWait(win)
    local selectedCategoryIndex = win.GetSelection()
    -- In combat the sort button's lock depends on the view just painted.
    if InCombatLockdown() and win._applySortEnabled then win._applySortEnabled() end
    local sf, child = win._scrollFrame, win._scrollChild
    local headerH = win.Header:GetHeight()
    local contentH = math.abs(curY) + 10
    if child then child:SetHeight(contentH) end

    -- Update scroll frame position + thumb (deferred one frame so layout updates scrollRange)
    if sf then
        sf:SetVerticalScroll(math.min(sf:GetVerticalScroll(), sf:GetVerticalScrollRange()))
    end
    C_Timer.After(0, function()
        if win._updateThumb then win._updateThumb() end
    end)

    -- Update scroll track left position to match sidebar
    if win._scrollTrack then
        win._scrollTrack:ClearAllPoints()
        local rightInset = win._scrollRightInset
        win._scrollTrack:SetPoint("TOPRIGHT", win, "TOPRIGHT", rightInset, -(headerH + 1))
        win._scrollTrack:SetPoint("BOTTOMRIGHT", win.Footer, "TOPRIGHT", rightInset, 0)
    end

    -- 6. Size frame. Default: fixed height, dynamic width. Auto-size: height grows to fit content
    -- (no vertical scroll), width follows column count; both track a running max while open (never shrink mid-session, unless Auto-Size's Shrink is on), floored at FIXED_H (unless Shrink or Fit Items Only fits the height) and capped at the screen (or Auto-Size's Max Height).
    -- WoW Forever, and Auto-Size with the Compact display: height fits the content on that running max, with no FIXED_H floor (FitWindowHeight).
    -- Resize grip height: the whole window, footer inside it (so a footer
    -- re-wrap never moves the bottom edge)
    local userH = BP()[win.prefs.height]
    local totalW = sidebarW + gridContentW
    local autoSize = win.AutoSizeOn()
    if autoSize then
        win._asMaxGridW = win.AutoSizeNext(gridContentW, win._asMaxGridW)
        totalW = sidebarW + win._asMaxGridW
    end

    if win.Header and win.Header.itemCount then
        -- Optional capacity formats count physical slots, not filtered items.
        local format = BP().bagSlotCountFormat
        if format ~= "free" and format ~= "free_total" then format = "used_total" end
        local isBags = win == EUI_Bags
        local types = isBags and ns.SlotCountTypes() or {}
        local icons = isBags and BP().bagSlotCountIcons == true
        -- Retail: Separate Reagent Slots, the reagent bag on a second line.
        local reagentLine = not EllesmereUI.IS_FOREVER and BP().bagSeparateReagentSlots == true
        local separate = reagentLine or types[1] ~= nil
            or (EllesmereUI.IS_FOREVER and BP().bagSeparateFifthSlot == true)
        local countText
        -- A virtual view shows the whole bag, so it counts slots as All Items does.
        if not separate and format == "used_total"
            and selectedCategoryIndex ~= 0 and selectedCategoryIndex ~= -1 and selectedCategoryIndex ~= -2
            and not EUI_CategoryManager:GetViewByIndex(selectedCategoryIndex) then
            countText = EllesmereUI.Lf("%d Items", totalCount)
        else
            local apart = reagentLine and reagentTotal > 0
            local used = regularUsed + (apart and 0 or reagentUsed)
            local total = regularTotal + (apart and 0 or reagentTotal)
            countText = icons and FormatIconSlots(133633, used, total, format) or FormatSlots(used, total, false, format)
            for _, t in ipairs(types) do
                if icons then
                    countText = countText .. "  " .. FormatIconSlots(t.icon, t.total - t.free, t.total, format)
                else
                    countText = countText .. "  |  " .. FormatTypeSlots(t.label, t.total - t.free, t.total, format)
                end
            end
            if apart then
                countText = countText .. "\n" .. FormatSlots(reagentUsed, reagentTotal, true, format)
            end
        end
        win:SetItemCount(countText)
    end

    -- the window's footer: the bags' currencies, or its own (win.LayoutFooter:
    -- returns its height). It wraps at the width without the scrollbar's room, so
    -- its height never depends on whether the scrollbar shows
    win._baseW = totalW
    local currencyFooterH
    if win == EUI_Bags then
        currencyFooterH = UpdateCurrencyDisplays(totalW) or FOOTER_H
    else
        currencyFooterH = win.LayoutFooter and win.LayoutFooter(totalW) or FOOTER_H
    end

    if not FitWindowHeight(win, contentH, headerH, currencyFooterH, sidebarW) then
        win:SetHeight(userH or win.defaultHeight or (FIXED_H + currencyFooterH - FOOTER_H))
    end
    ns.FitWindowWidth(win)

    if win == EUI_Bags then UpdateBagMoneyDisplay() end
    ns.ApplyWindowBackground(win.bg, win.bgOverlay)
    -- View may have changed under a held item (catch layer on / off)
    if win._syncDropTarget and GetCursorInfo() == "item" then win._syncDropTarget() end
    ns.UpdateResizeGrip(win, win.IsListMode() and win.listGripCfg or win.gripCfg)
    -- the offline bank panel goes over the items (bank picked, or an alt); its
    -- items, not the grid it covers, are then what a content fit sizes to
    local offlineH = win == EUI_Bags and ns.OfflinePanel and ns.OfflinePanel(sidebarW)
    if offlineH then FitWindowHeight(win, offlineH, headerH, currencyFooterH, sidebarW) end
    ns.FitWindowWidth(win)
    -- Relaxed Animations: the bags just showed, so their slots wave in
    if ns._motion and win._waveAt == GetTime() then WaveSlots(win) end
end

-- A turned-off category (Enabled Categories, or Delete on a default one) shows
-- nowhere: while it is open, or a group whose members are all off, the bags
-- show the view they open on. Costs one category lookup per refresh (a walk of
-- the list while a group is open).
local function LeaveTurnedOff(win)
    local dc = BP().bagDisabledCategories  -- nil = none; Hide on This Character is apart
    local mgr = EUI_CategoryManager
    local selectedCategoryIndex, selectedGroupName = win.GetSelection()
    if selectedGroupName then
        if mgr:FirstOnMember(selectedGroupName, dc) then return end
    elseif selectedCategoryIndex > 0 then
        local cat = mgr:GetCategories()[selectedCategoryIndex]
        if not (cat and mgr:IsCategoryOff(cat, dc)) then return end
    else
        return
    end
    win.SetSelection(win.OpenViewIndex(), nil)
    if win._scrollFrame then win._scrollFrame:SetVerticalScroll(0) end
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

-- one pass over a window: gather, classify, then lay out its sidebar and items.
-- win.key names it to the layout hold; win._holdWasOn: its last pass ran the
-- hold, so an off pass drops the recording
-- The bags' containers, in order: each { bag, kind }. kind: "bag" (counts in
-- the footer's bag space), "reagent" (counts apart), "special" (counts in
-- neither) or "keyring" (its items only, no empty slots). Each window lists its
-- own (win.Containers); the gather below reads whatever it lists.
local _bagContainers, _apartBags = {}, {}
function EUI_Bags.Containers()
    local special = ns.SpecialBags()
    -- the types the slot count shows apart count there, not in the bag space
    wipe(_apartBags)
    for _, t in ipairs(ns.SlotCountTypes()) do
        for _, b in ipairs(t.bags) do _apartBags[b] = true end
    end
    -- the keyring after the bags while its category is on (wow forever)
    local keyring = KEYRING and BP().bagShowKeyring == true
    local n = 0
    for b = 0, keyring and 6 or 5 do
        local bag = b == 6 and KEYRING or b
        local restricted = _apartBags[bag] or (special and special[bag])
        if bag == 5 and EllesmereUI.IS_FOREVER and not restricted then
            -- The fifth slot is the reagent bag slot, so a bag that takes
            -- materials counts there: a reagent bag (family 0) and a profession
            -- bag alike. Only one that holds nothing but arrows (1), bullets (2)
            -- or soul shards (4) stays out, as a special bag in slots 1-4 does.
            local family = ns.FifthSlotFamily()
            restricted = family == 1 or family == 2 or family == 4
        end
        n = n + 1
        local c = _bagContainers[n] or {}
        _bagContainers[n] = c
        c.bag = bag
        c.kind = (b == 6 and "keyring") or (restricted and "special") or (bag == 5 and "reagent") or "bag"
    end
    for i = n + 1, #_bagContainers do _bagContainers[i] = nil end
    return _bagContainers
end

local function RefreshWindow(win)
    if not win:IsVisible() then return end
    ns.ApplySlotMetrics()
    LeaveTurnedOff(win)
    -- the window's own selection: its view (0 All Items, -1 one block, -2 one
    -- section per container, more for its own) or a category, and a group
    local selectedCategoryIndex, selectedGroupName = win.GetSelection()
    -- the bags' own extras: the Pinned Items, Recent Items and Reagent Bag
    -- shortcuts, the select modes, new-item glows and the offline views
    local isBags = win == EUI_Bags
    local warbandShown = isBags and C_Bank and ns.WarbandShown()

    -- A select mode's hover box sits on a button this refresh may refill: put
    -- that button's border back now and re-test the hover after
    -- (assign and mark modes take the bank's items too, pins the bags' alone)
    local hoverCatcher = EUI_Bags._assignCatcher
    if hoverCatcher and hoverCatcher:IsShown() then hoverCatcher._clearHover(); hoverCatcher._hoverDirty = true end
    hoverCatcher = isBags and EUI_Bags._pinCatcher
    if hoverCatcher and hoverCatcher:IsShown() then hoverCatcher._clearHover(); hoverCatcher._hoverDirty = true end

    -- Refreshing during combat (bags opened mid-fight in M+/Delves) is safe: moving already-created
    -- buttons taints nothing; only CREATING a secure ContainerFrameItemButtonTemplate in lockdown
    -- poisons it (UseContainerItem() -> ADDON_ACTION_FORBIDDEN). GetOrCreateSlot returns nil in combat (pre-warmed pool makes this rare); PLAYER_REGEN_ENABLED replays a full refresh for anything skipped.
    if InCombatLockdown() then win._refreshPendingCombat = true end
    -- The other views may need more buttons than this one (a pin, a new category, new items)
    if isBags then EUI_Bags:QueuePoolWarm() end

    -- Category indices shift when the list rebuilds (split-mode set categories
    -- come and go); rebuilt below on first IsGearCategory call, so never stale.
    SetGearCatSet(nil)

    if isBags then C_NewItems.ClearAll() end

    -- 1. Gather items from the window's containers (the bags': 0-4 + reagent bag 5)
    ReleaseAllSlotTables(win)
    local tempItems = {}
    local emptySlots = {}
    local regularUsed, regularTotal = 0, 0
    local reagentUsed, reagentTotal = 0, 0
    local special = ns.SpecialBags()
    -- the option read first: an off pass makes no Hold call
    local holdOn = BP()[win.prefs.hold] == true and ns.Hold.On(win.key)

    for _, c in ipairs(win.Containers()) do
        local bag, kind = c.bag, c.kind
        local numSlots = C_Container.GetContainerNumSlots(bag)
        if kind == "reagent" then
            reagentTotal = numSlots
        elseif kind == "bag" then
            regularTotal = regularTotal + numSlots
        end
        for slot = 1, numSlots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                if kind == "reagent" then
                    reagentUsed = reagentUsed + 1
                elseif kind == "bag" then
                    regularUsed = regularUsed + 1
                end
                local itemLink = C_Container.GetContainerItemLink(bag, slot)
                local d = AcquireSlotTable()
                d.bag = bag; d.slot = slot; d.info = info; d.itemLink = itemLink
                EUI_Bags.ApplyBindKeyword(info, bag, slot)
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
                    _slotLoc:SetBagAndSlot(bag, slot)
                    local loc = _slotLoc
                    -- Slot-grouping fields (_equipSlot/_classID/_subclassID) are NOT
                    -- pre-cached here: GetArmorySlotBucket fetches them lazily, only
                    -- for gear items and only while Group by Gear Slot is on, so the
                    -- feature costs nothing on the refresh path when disabled.
                    d._giQuality = q
                    d._giBindType = bindType
                    -- Track rank + cooldown: only for types that need them
                    d._isGear = isGear
                    -- The List view's iLvl column always needs the real level
                    d._giIlvl = isGear and (BP().showItemlevelInBags ~= false or win.IsListMode())
                        and GetItemLevelAtLocation(loc, itemLink) or nil
                    -- Upgrade tracks: the grid's item level color and rank; the
                    -- List view only while its Track column shows or sorts.
                    if isGear and GetUpgradeTrack
                        and (not win.IsListMode() or ns.ListUsesColumn("track")) then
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
                        elseif d._giIlvl and not (BP().itemlevelUseCustomColor and BP().itemlevelCustomColor) then
                            d._giTrackColor = EUI.GetCraftedTrackColor(itemLink)
                        end
                    end
                    -- Warbound check (the bags' warbank dim, while it shows) + WuE bind check (gear only, when bind-type text is enabled).
                    if loc and C_Item.DoesItemExist(loc) then
                        if warbandShown and C_Bank.IsItemAllowedInBankType then
                            d._isWarbound = C_Bank.IsItemAllowedInBankType(Enum.BankType.Account, loc)
                        end
                        if isGear and not info.isBound and BP().bagDisplayBindType then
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
                    local cdStart, cdDur, cdEnable = C_Container.GetContainerItemCooldown(bag, slot)
                    if cdEnable and cdEnable ~= 0 and cdStart > 0 and cdDur > 0 then
                        d._cdStart = cdStart; d._cdDuration = cdDur
                    end
                    -- _isQuest (any quest item, incl. active objectives + starters) drives the gold
                    -- border; _isQuestStarter (questID set but inactive) is Blizzard's "!" and drives the corner marker.
                    d._isQuest, d._isQuestStarter = ns.GetSlotQuestFlags(bag, slot)
                end
                tempItems[#tempItems + 1] = d
            elseif kind ~= "keyring" then
                local d = AcquireSlotTable()
                d.bag = bag; d.slot = slot
                emptySlots[#emptySlots + 1] = d
            end
        end
    end

    -- 1b. Detect manual item swaps and update saved visual order
    local isAllItems = selectedCategoryIndex == 0 and not selectedGroupName
    local swapDetected = DetectAndApplySwaps(tempItems, isAllItems, win)
    TakeBagSnapshot(tempItems, win)

    -- Only an item-event pass with no put-in holds
    local held = false
    if holdOn then
        win._holdWasOn = true
        held = ns.Hold.BeginPass(win.key, HoldBagTotals(tempItems))
    elseif win._holdWasOn then
        win._holdWasOn = false
        ns.Hold.BeginPass(win.key)
    end

    -- Show blocked-swap tooltip in category/group views (not All Items, not OneBag)
    if swapDetected and not isAllItems and selectedCategoryIndex ~= -1 and selectedCategoryIndex ~= -2 then
        if EUI.ShowWidgetTooltip then
            -- Controller cursor: the pointer may be hidden, so anchor to the window.
            EUI.ShowWidgetTooltip(win, "Positions can only be changed\nin the All Items, OneBag, or MultiBag views", (not EUI.PadInUse()) and { anchor = "cursor" } or nil)
            C_Timer.After(3, function()
                EUI.HideWidgetTooltip()
            end)
        end
    end

    -- 2. Classify all items and get counts
    local categoryCounts, totalCount = EUI_CategoryManager:ClassifyAll(tempItems)

    -- 2a. Snapshot slot->category mapping for partial refresh (the bags')
    local categorizeReagents = isBags and BP().bagCategorizeReagents == true
    local reagentCount = 0
    if isBags then wipe(_slotCategories) end
    for _, data in ipairs(tempItems) do
        if isBags and data.categoryIndex and data.bag and data.slot then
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
    local showPinned = isBags and BP().bagShowPinnedItems ~= false
    local pinnedSet = isBags and PinnedItems() or nil
    local hidePinned = BP().bagHidePinnedInCategories == true
    -- Dim Items in OneBag/MultiBag: in those views (-1 / -2), while the Pinned
    -- Items quickview shows there, a pinned item is drawn dimmed in its bag
    -- section (the slot and row painters skip the quickview's own copy).
    local dimPinned = (selectedCategoryIndex == -1 or selectedCategoryIndex == -2)
        and BP().bagPinnedInOneBag ~= false and BP().bagDimPinnedInOneBag == true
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
    local showRecent = isBags and BP().bagShowRecentItems ~= false
    if recentCatIdx and win._recentItems and showRecent then
        for _, data in ipairs(tempItems) do
            if not data._pinnedOnly and win.IsRecentEntry(data) then
                recentCount = recentCount + 1
            end
        end
        categoryCounts[recentCatIdx] = recentCount
    end
    -- The Reagent Bag shortcut counts physical slots alongside their item categories.
    if reagentCatIdx then categoryCounts[reagentCatIdx] = reagentCount end

    -- 2c. viewing an alt: the sidebar counts their bags instead
    local altView = isBags and ns.OfflineAlt and ns.OfflineAlt()
    if altView then categoryCounts, totalCount = ns.OfflineCounts() end
    -- an alt or the offline bank view: its panel takes the item area
    local offlineUp = altView or (isBags and ns.Offline and ns.Offline.Enabled() and selectedCategoryIndex == ns.OFFLINE_BANK_VIEW)

    -- 3. Update sidebar
    BuildSidebarButtons(win, categoryCounts, totalCount)

    -- 4. Filter items by selected category/group + search
    local isRecentView = recentCatIdx and selectedCategoryIndex == recentCatIdx
    local isPinnedView = pinnedCatIdx and selectedCategoryIndex == pinnedCatIdx
    local reagentView = not selectedGroupName and selectedCategoryIndex == reagentCatIdx and reagentCatIdx or nil
    local filterSet = nil  -- nil = show all
    do
        local cats = EUI_CategoryManager:GetCategories()
        -- The "Item Set Gear" anchor view (and any group holding it) folds in the
        -- split-mode set children; a group keeps them when they are separated too.
        local function AddSetChildren(anchorIdx, inGroup)
            if not BP().bagSplitSetGearBySet then return end
            if not inGroup and not EUI_CategoryManager:FoldSetChildren(not isBags) then return end
            if not (cats[anchorIdx] and cats[anchorIdx].isSetGear and not cats[anchorIdx].isEquipSet) then return end
            for i, c in ipairs(cats) do
                if c.isEquipSet then filterSet[i] = true end
            end
        end
        if selectedGroupName then
            filterSet = {}
            local members = EUI_CategoryManager:GetGroupMembers(selectedGroupName)
            for _, mi in ipairs(members) do
                filterSet[mi] = true
                AddSetChildren(mi, true)
            end
        elseif selectedCategoryIndex > 0 and not isRecentView and not isPinnedView and not reagentView then
            filterSet = { [selectedCategoryIndex] = true }
            AddSetChildren(selectedCategoryIndex)
        end
    end

    local displayItems = {}
    for _, data in ipairs(tempItems) do
        local show = true
        if offlineUp then
            show = false  -- the offline panel covers these
        elseif isRecentView then
            show = win._recentItems and win.IsRecentEntry(data)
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
    local view = EUI_CategoryManager:GetViewByIndex(selectedCategoryIndex)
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
        local keepRec = view.keepRecent and showRecent and win._recentItems ~= nil
        local junkCat = EUI_CategoryManager:GetCategories()[EUI_CategoryManager._junkCatIdx or 0]
        local junkSection = not (junkCat and EUI_CategoryManager:IsCategoryOff(junkCat, BP().bagDisabledCategories))
        for _, data in ipairs(displayItems) do
            local info = data.info
            local itemID = info and info.itemID
            local link = data.itemLink
            if link then
                local quality = info and info.quality
                local junk = data._junk
                data._vgJunk = junkSection and junk or nil
                data._vg = junk and 0
                    or EUI_CategoryManager:ClassifyView(view, link, itemID, data.bag, data.slot, quality)
                data._vgPin = keepPin and itemID and IsItemPinned(keepPin, link, itemID) or nil
                data._vgOnly = data._vgPin and data._pinnedOnly or nil
                data._vgRec = keepRec and not data._pinnedOnly and win.IsRecentEntry(data) or nil
            else
                data._vg, data._vgJunk, data._vgPin, data._vgOnly, data._vgRec = nil, nil, nil, nil, nil
            end
        end
    end

    -- 4b. Pending resort: sort + save order for categories invalidated by group changes (reuses already-scanned tempItems, no bag re-scan).
    -- One with an item whose data is still loading stays pending: the pass that follows the data sorts it again.
    -- The bags' pass only: the saved order is of the bags' items, so the bank leaves it pending for them.
    if isBags and (next(_pendingResortCats) or next(_pendingResortGroups)) then
        local itemsByCat = {}
        for _, data in ipairs(tempItems) do
            local ci = data.categoryIndex
            if ci then
                if not itemsByCat[ci] then itemsByCat[ci] = {} end
                itemsByCat[ci][#itemsByCat[ci] + 1] = data
            end
        end
        for key in pairs(_pendingResortCats) do
            local ci = EUI_CategoryManager:IndexOf(key)
            local items = ci and itemsByCat[ci] or {}
            local waits = #items > 1 and PreCacheSortFields(items)
            if #items > 1 then table.sort(items, VisualSortCompare) end
            if ci then SaveCategoryOrder(ci, items) end
            if not waits then _pendingResortCats[key] = nil end
        end
        for gn in pairs(_pendingResortGroups) do
            local members, waits = EUI_CategoryManager:GetGroupMembers(gn), false
            if members and #members > 0 then
                local merged = {}
                for _, mi in ipairs(members) do
                    for _, data in ipairs(itemsByCat[mi] or {}) do
                        merged[#merged + 1] = data
                    end
                end
                if #merged > 1 then waits = PreCacheSortFields(merged); table.sort(merged, VisualSortCompare) end
                SaveCategoryOrder(gn, merged)
            end
            if not waits then _pendingResortGroups[gn] = nil end
        end
    end

    -- OneBag gives each WoW Forever special bag a section of its own.
    local spBags = 0
    if special then
        for _ in pairs(special) do spBags = spBags + 1 end
    end

    -- Auto-size: pick a column count keeping the window near its base shape (columns grow
    -- ~sqrt of slot count) while fitting the active tab. Grows only, never shrinks while open
    -- (running max in _asCols, reset on close) unless Auto-Size's Shrink is on; HEIGHT follows rendered content up to the screen cap. Decided BEFORE GetColumns() so the grid renders at this count.
    if win.AutoSizeOn() then
        local baseCols = BP()[win.prefs.columns] or 12
        -- tuned at the default 38 px pitch, scaled to the current one
        local pitch = SLOT_SIZE + SPACING
        local BASE_ROWS = 15 * 38 / pitch  -- rows visible at the base (FIXED_H) height
        local HDR = 0.74 * 38 / pitch      -- section-header height in slot-row units (~28/38)
        -- Slot count (n) + section-header count (S) for the active tab. Headers add HEIGHT
        -- but not WIDTH, so they MUST fold into the estimate or a header-heavy tab (All Items with many categories) grows taller than wide.
        local n, S
        if selectedCategoryIndex > 0 and not selectedGroupName then
            n = (categoryCounts and categoryCounts[selectedCategoryIndex]) or #tempItems
            -- The anchor view folds in its set children's items; count them too
            if EUI_CategoryManager:FoldSetChildren(not isBags) then
                local szCats = EUI_CategoryManager:GetCategories()
                local selCat = szCats[selectedCategoryIndex]
                if selCat and selCat.isSetGear and not selCat.isEquipSet and categoryCounts then
                    for i, c in ipairs(szCats) do
                        if c.isEquipSet then n = n + (categoryCounts[i] or 0) end
                    end
                end
            end
            S = 1
        elseif selectedCategoryIndex == 0 and not selectedGroupName then
            -- All Items: one section per non-empty category
            n = #tempItems + #emptySlots
            S = 0
            if categoryCounts then
                -- Set children fold into their anchor's section: count them as one
                local sizeCats = EUI_CategoryManager:FoldSetChildren(not isBags) and EUI_CategoryManager:GetCategories() or nil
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
        elseif selectedCategoryIndex == -2 then
            -- MultiBag: one section per container that has slots (+ reagent)
            n = #tempItems + #emptySlots
            S = 0
            local _, sectionOf = ns.SlotSectionKeys(win, true)
            local counted = {}
            for bag, key in pairs(sectionOf) do
                if not counted[key] and C_Container.GetContainerNumSlots(bag) > 0 then
                    counted[key] = true
                    S = S + 1
                end
            end
            if S < 1 then S = 1 end
        else
            -- OneBag / group view: a few sections (pinned/recent/main/reagent,
            -- plus OneBag's special bags)
            n = #tempItems + #emptySlots
            S = 3 + (selectedCategoryIndex == -1 and spBags or 0)
        end
        n = math.max(n, 1)
        -- Compact: no header rows; each block's gap and part-filled last row
        -- (about a cell) and the label bands are folded into the cell count
        -- as an estimate
        if win.IsCompactMode() then
            n = (n + S - 1) * (1 + ns.CompactBandHeight() / (SLOT_SIZE + SPACING))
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
        local sbW = GetSidebarWidth(win)
        local sc = win:GetScale(); if not sc or sc <= 0 then sc = 1 end
        local maxGridW = (UIParent:GetWidth() / sc) * 0.95 - sbW - 30
        local maxCols = math.max(baseCols, math.floor(maxGridW / (SLOT_SIZE + SPACING)))
        if ideal < baseCols then ideal = baseCols end
        if ideal > maxCols then ideal = maxCols end
        -- the width the player set with the grip
        local fixed = BP().bagAutoSizeColumns
        local cols = fixed and math.min(fixed, maxCols) or win.AutoSizeNext(ideal, win._asCols)
        -- Shrink would reflow the held groups: a held pass keeps the columns
        if held and win._asCols and cols < win._asCols then cols = win._asCols end
        win._asCols = cols
    end

    local columns = GetColumns(win)
    local sidebarW = GetSidebarWidth(win)
    local headerH = win.Header:GetHeight()
    local gridPadX = 10
    local gridW = columns * (SLOT_SIZE + SPACING)
    -- List rows take the grip-set width (List has no Auto-Size), by default the default pitch's
    if win.IsListMode() then
        gridW = BP()[win.prefs.listWidth] or columns * LIST_PITCH
    end
    local scrollbarPad = SCROLLBAR_HIT_W + 2

    -- Update scroll frame left edge to track sidebar width
    local sf = win._scrollFrame
    local child = win._scrollChild
    -- List: below its column header, set before the rows paint (the item overlays
    -- test the mouse against them)
    local colHdrH = win.IsListMode() and ns.LIST_HEADER_H or 0
    if sf then
        sf:ClearAllPoints()
        sf:SetPoint("TOPLEFT", win, "TOPLEFT", sidebarW, -(headerH + 1 + colHdrH))
        sf:SetPoint("BOTTOMRIGHT", win.Footer, "TOPRIGHT", win._scrollRightInset, 0)
    end
    if child then
        child:SetWidth(gridW + gridPadX * 2 + scrollbarPad)
    end

    -- Both views below paint with the current panel state, merging or not
    -- (slot views and an unmerged list never reach MergeDuplicates). The unmerge
    -- state is set again by whichever merge helper runs in this paint.
    SetPaintedPanelOpen(_anyItemPanelOpen)
    win._paintedUnmerged = nil

    -- no live items laid out under the offline panel (select modes would hit them)
    local liveItems, liveEmpty = tempItems, emptySlots
    if offlineUp then liveItems, liveEmpty = {}, {} end

    -- List display (latched per session): rows replace the grid; the column
    -- header bar takes the top of the scroll area
    if win.IsListMode() and sf then
        local listH = ns.RenderListView(win, displayItems, {
            -- Left / Right Gap: space between the list area edges and the rows
            rowW = math.max(100, gridW + gridPadX * 2 + scrollbarPad - (BP().bagListGapL or 15) - (BP().bagListGapR or 23)),
            startX = BP().bagListGapL or 15,
            leftX = sidebarW, topY = -(headerH + 1),
            allItems = isAllItems,
            slotView = (selectedCategoryIndex == -1 and "one") or (selectedCategoryIndex == -2 and "multi") or nil,
            -- A virtual view: sections by its groups; Pinned / Recent sections only
            -- when it keeps them (view.keepPinned / keepRecent)
            view = view,
            -- Same rule as the grid's Recent Items section
            recent = (showRecent and (view and view.keepRecent
                or not view and (isAllItems or (selectedCategoryIndex < 0 and BP().bagRecentInOneBag == true))))
                and win._recentItems or nil,
            -- The Recent Items tab: its items in one newest-first section
            recentOnly = isRecentView or nil,
            reagentView = reagentView,
            -- Empty rows in the bags alone, and only when nothing is search-filtered out
            emptySlots = isBags and (#displayItems == #liveItems) and liveEmpty or nil,
            -- Same rule as the grid's Pinned Items section
            pinned = (showPinned and (view and view.keepPinned
                or not view and (isAllItems or (selectedCategoryIndex < 0 and BP().bagPinnedInOneBag ~= false))))
                and pinnedSet or nil,
        })
        FinishRefresh(win, -(listH + colHdrH), gridW + gridPadX * 2 + scrollbarPad + 2, sidebarW, regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)
        return
    end

    local curY = ns.RenderGridView(win, liveItems, displayItems, liveEmpty, child, columns, gridW, gridPadX, showPinned, pinnedSet)
    ns.SyncPlusCells()  -- the "+" cells it placed: shown or plain (Show + Cells)

    -- Compact: the window drops the remainder its widest band leaves short of
    -- the columns, less than a cell (ns.CompactBagsContentW). While open it
    -- only grows back, so a refresh never pulls the edge in under the cursor;
    -- a new column count, or a close, starts over.
    if win.IsCompactMode() then
        local w = ns.CompactBagsContentW()
        if w and w < gridW then
            if win._compactCols ~= columns then
                win._compactCols, win._compactW = columns, w
            elseif w > (win._compactW or 0) then
                win._compactW = w
            end
            gridW = win._compactW
        else
            win._compactCols, win._compactW = columns, gridW
        end
        if child then child:SetWidth(gridW + gridPadX * 2 + scrollbarPad) end
    end

    -- The same gap on both sides of the cells (RenderGridView starts them at gridPadX + 5)
    FinishRefresh(win, curY, gridW - SPACING + (gridPadX + 5) * 2 + ns.GridIndentRoom(win, columns), sidebarW,
        regularUsed, regularTotal, reagentUsed, reagentTotal, totalCount)

    -- A held group outgrew its cells: lay out once more without the hold
    if held and ns.Hold.ReleaseOutgrown(win.key) then win:RefreshInventory() end
end

function EUI_Bags:RefreshInventory() return RefreshWindow(self) end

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
                local showItemlevel = BP().showItemlevelInBags ~= false
                if showItemlevel then
                    if itemLink then
                        local _, _, quality = GetItemInfo(itemLink)
                        if IsGearItem(itemLink) then
                            local loc = ItemLocation:CreateFromBagAndSlot(data.bag, data.slot)
                            local level = GetItemLevelAtLocation(loc, itemLink)
                            local fs = BP().itemlevelFontSize or 12
                            btn.ItemLevelText:SetFont(STANDARD_TEXT_FONT, fs, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
                            btn.ItemLevelText:SetText(level or "")
                            local r, g, b
                            if BP().itemlevelUseCustomColor and BP().itemlevelCustomColor then
                                r, g, b = BP().itemlevelCustomColor.r, BP().itemlevelCustomColor.g, BP().itemlevelCustomColor.b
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
        parent:SetPoint("TOPLEFT", startX + (col * (SLOT_SIZE + SPACING)), startY - (row * (SLOT_SIZE + SPACING)))
        end
    end

    EUI_BagsReagent:SetWidth(REAGENT_COLUMNS * (SLOT_SIZE + SPACING) - SPACING + startX * 2)
    EUI_BagsReagent:SetHeight(math.abs(startY) + (math.ceil(#tempItems / REAGENT_COLUMNS) * (SLOT_SIZE + SPACING)) + 40)
    -- Relaxed Animations: the reagent bag just showed, so its slots wave in
    if ns._motion and EUI_BagsReagent._waveAt == GetTime() then WaveSlots(EUI_BagsReagent) end
end

function EUI_BagsWindow:RefreshBags()
    if not EUI_BagsWindow:IsVisible() then return end
    for _, btn in pairs(bagSlots) do btn:GetParent():Hide() end
    local startX, startY = 10, -10
    local BAG_COLUMNS = 6
    for i = 0, 5 do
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
        parent:SetPoint("TOPLEFT", EUI_BagsWindow, "TOPLEFT", startX + ((BAG_COLUMNS - 1 - i) * (SLOT_SIZE + SPACING)), startY)
    end
    EUI_BagsWindow:SetSize((BAG_COLUMNS * (SLOT_SIZE + SPACING)) + 15, SLOT_SIZE + 20)
end

I._catHeaders, I._expSubHeaders = _catHeaders, _expSubHeaders
I.CreateBagScrollFrame, I.GetOrCreateCatHeader = CreateBagScrollFrame, GetOrCreateCatHeader
I.GetOrCreateExpSubHeader = GetOrCreateExpSubHeader
I.ShowRecentClearButton = ShowRecentClearButton
I.RefreshWindow = RefreshWindow
I.broken = false
