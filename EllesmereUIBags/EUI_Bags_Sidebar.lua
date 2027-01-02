if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Sidebar.lua
--
--  The sidebar: drag-to-reorder, CreateSidebar, the category context
--  menu and BuildSidebarButtons.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local GetItemInfo = C_Item.GetItemInfo
local EUI = EllesmereUI

local BP, GetAccentRGB, GetDefaultBagType = I.BP, I.GetAccentRGB, I.GetDefaultBagType
local GetFont, IsItemPinned, NormalizePinKey = I.GetFont, I.IsItemPinned, I.NormalizePinKey
local SetBagFont, ClearGroupOrder = I.SetBagFont, I.ClearGroupOrder
local ResortAfterGroupChange, SIDEBAR_BTN_H = I.ResortAfterGroupChange, I.SIDEBAR_BTN_H
local SIDEBAR_ICON_SIZE, SIDEBAR_INDENT = I.SIDEBAR_ICON_SIZE, I.SIDEBAR_INDENT
local SIDEBAR_PAD, SIDEBAR_W_COLLAPSED = I.SIDEBAR_PAD, I.SIDEBAR_W_COLLAPSED
local SIDEBAR_W_EXPANDED, PinnedItems = I.SIDEBAR_W_EXPANDED, I.PinnedItems
local SetSelectedCategoryIndex = I.SetSelectedCategoryIndex
local BAG_VIEWS, BAG_VIEW_INDEX, BagViewShown = I.BAG_VIEWS, I.BAG_VIEW_INDEX, I.BagViewShown
local BagViewIndexShown, _slotCategories = I.BagViewIndexShown, I._slotCategories

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._bagsInternals, which hands the value to every copy.
local selectedCategoryIndex = I.selectedCategoryIndex
I.categoryIndexSetters[#I.categoryIndexSetters + 1] = function(v) selectedCategoryIndex = v end
local selectedGroupName
I.groupNameSetters[#I.groupNameSetters + 1] = function(v) selectedGroupName = v end

-------------------------------------------------------------------------------
--  Sidebar
-------------------------------------------------------------------------------
local _sidebarBtns = {}  -- array of sidebar button frames
-- each window keeps its own rows; these are the bags'. SW: the window whose
-- sidebar a drag is on (set as the press starts)
EUI_Bags._sidebarBtns = _sidebarBtns
local SW = EUI_Bags

-- 0 while collapsed under Hide Sidebar Icons When Collapsed (default off): the
-- sidebar hides and its expand arrow sits left of the window title.
-- fixed views up top: all items, onebag and multibag while their rows show
-- (the views menu hides them), plus bank when offline bank is on and its row
-- isn't hidden (bagHideBankRow)
local function OfflineBankOn()
    return (ns.Offline and ns.Offline.Enabled() and not BP().bagHideBankRow) and true or false
end
-- ...and one entry per virtual view another addon registered (none: no cost)
local function FixedViewCount()
    local n = OfflineBankOn() and 1 or 0
    for i = 1, #BAG_VIEWS do
        if BagViewShown(BAG_VIEWS[i]) then n = n + 1 end
    end
    local views = EUI_CategoryManager:GetViews()
    return views and (n + #views) or n
end

-- win: the window (the bags when nil); each saves its own collapse
local function GetSidebarWidth(win)
    local p = BP()
    if not p[(win or EUI_Bags).prefs.sidebarCollapsed] then return SIDEBAR_W_EXPANDED end
    return p.bagHideSidebarIconsCollapsed == true and 0 or SIDEBAR_W_COLLAPSED
end

-- The item grid starts after the full width, including the window rim.
local function GetSidebarContentWidth(sidebar, win)
    return math.max(0, GetSidebarWidth(win) - sidebar._leftInset)
end

-------------------------------------------------------------------------------
--  Sidebar drag-to-reorder (iOS-style: ghost + insert line + source fade)
-------------------------------------------------------------------------------
local _dragGhost         -- floating ghost frame (scaled 0.5x, 70% opacity)
local _dragFromCatIdx    -- category index being dragged (1-based into bagCategoryDefs)
local _dragSourceBtn     -- the button frame being dragged (to restore alpha)
local _dragInsertLine    -- accent-colored insertion line
local _dragGroupHL       -- accent-colored group highlight overlay
local _dragLastTarget    -- last computed insert target (avoid redundant updates)
local _dragLastMode      -- "above", "below", "group"
local _dragLastBtn       -- last target button (avoid redundant updates)
local _dragDropMode      -- current drop mode for StopSidebarDrag
local _dragDropTarget    -- current drop target catIdx
local _dragTargetIsHeader -- true when resolved target came from a group header button
local _dragInsertGroup    -- group name when insert position is inside a group

local function EnsureDragGhost()
    if _dragGhost then return _dragGhost end
    local g = CreateFrame("Frame", nil, UIParent)
    g:SetFrameStrata("TOOLTIP")
    g:SetSize(SIDEBAR_W_EXPANDED, SIDEBAR_BTN_H)
    g:SetAlpha(0.7)
    g:SetScale(0.5)
    g:EnableMouse(false)
    g.bg = g:CreateTexture(nil, "BACKGROUND")
    g.bg:SetAllPoints()
    g.bg:SetColorTexture(0.08, 0.08, 0.08, 0.9)
    g.icon = g:CreateTexture(nil, "ARTWORK")
    g.icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
    g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    g.label = g:CreateFontString(nil, "OVERLAY")
    SetBagFont(g.label, 11)
    g.label:SetPoint("LEFT", g.icon, "RIGHT", 6, 0)
    g.label:SetTextColor(1, 1, 1)
    g:Hide()
    _dragGhost = g
    return g
end

-- The line and highlight are made once per window's sidebar (SW: the window
-- being dragged in); _dragInsertLine and _dragGroupHL are the current drag's
local function EnsureInsertLine()
    local sidebar = SW._sidebar
    if not sidebar then return nil end
    if sidebar._dragInsertLine then
        _dragInsertLine = sidebar._dragInsertLine
        return _dragInsertLine
    end
    local eg = EUI.ELLESMERE_GREEN or { r = 0.047, g = 0.824, b = 0.616 }
    local line = sidebar:CreateTexture(nil, "OVERLAY", nil, 7)
    line:SetColorTexture(eg.r, eg.g, eg.b, 0.9)
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    line:SetHeight(px * 2)
    line:Hide()
    _dragInsertLine, sidebar._dragInsertLine = line, line
    return line
end

local function EnsureGroupHighlight()
    local sidebar = SW._sidebar
    if not sidebar then return nil end
    if sidebar._dragGroupHL then
        _dragGroupHL = sidebar._dragGroupHL
        return _dragGroupHL
    end
    local eg = EUI.ELLESMERE_GREEN or { r = 0.047, g = 0.824, b = 0.616 }
    local hl = CreateFrame("Frame", nil, sidebar)
    hl:SetFrameLevel(sidebar:GetFrameLevel() + 10)
    hl.bg = hl:CreateTexture(nil, "OVERLAY", nil, 6)
    hl.bg:SetAllPoints()
    hl.bg:SetColorTexture(eg.r, eg.g, eg.b, 0.15)
    -- Accent border
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local function MakeLine(point1, rel1, point2, rel2, w, h)
        local t = hl:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetColorTexture(eg.r, eg.g, eg.b, 0.6)
        t:SetPoint(point1, hl, rel1, 0, 0)
        t:SetPoint(point2, hl, rel2, 0, 0)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        return t
    end
    MakeLine("TOPLEFT", "TOPLEFT", "TOPRIGHT", "TOPRIGHT", nil, px)
    MakeLine("BOTTOMLEFT", "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMRIGHT", nil, px)
    MakeLine("TOPLEFT", "TOPLEFT", "BOTTOMLEFT", "BOTTOMLEFT", px, nil)
    MakeLine("TOPRIGHT", "TOPRIGHT", "BOTTOMRIGHT", "BOTTOMRIGHT", px, nil)
    hl:Hide()
    _dragGroupHL, sidebar._dragGroupHL = hl, hl
    return hl
end

-- Compute drop zone: which button the cursor is over and which zone (above/group/below).
-- Returns: targetCatIdx, mode ("above", "below", "group"), targetBtn
local function ComputeDropZone()
    -- Sidebar buttons carry the sidebar's effective scale, so divide the cursor by that
    -- (not UIParent's) to match btn:GetTop()/GetBottom() -- UIParent math picks the wrong row at scale != 100%.
    local sidebar = SW._sidebar
    local scale = (sidebar and sidebar:GetEffectiveScale()) or UIParent:GetEffectiveScale()
    local _, cy = GetCursorPosition()
    local cursorY = cy / scale

    local GROUP_ZONE = 4  -- pixels from center that count as "group" zone

    -- Walk visible sidebar buttons to find which one cursor is over
    for _, btn in ipairs(SW._sidebarBtns) do
        if btn:IsShown() and btn._catIdx and btn._catIdx > 0 then
            local top = btn:GetTop()
            local bot = btn:GetBottom()
            if top and bot and cursorY <= top and cursorY >= bot then
                local mid = (top + bot) / 2
                local distFromMid = math.abs(cursorY - mid)
                if distFromMid <= GROUP_ZONE then
                    return btn._catIdx, "group", btn
                elseif cursorY > mid then
                    return btn._catIdx, "above", btn
                else
                    return btn._catIdx, "below", btn
                end
            end
        end
    end
    -- Fallback: find nearest category button by Y distance
    local bestIdx, bestDist, bestBtn, bestMode = 1, math.huge, nil, "above"
    for _, btn in ipairs(SW._sidebarBtns) do
        if btn:IsShown() and btn._catIdx and btn._catIdx > 0 then
            local top = btn:GetTop()
            local bot = btn:GetBottom()
            if top and bot then
                local mid = (top + bot) / 2
                local dist = math.abs(cursorY - mid)
                if dist < bestDist then
                    bestDist = dist
                    bestIdx = btn._catIdx
                    bestBtn = btn
                    bestMode = cursorY > mid and "above" or "below"
                end
            end
        end
    end
    return bestIdx, bestMode, bestBtn
end

-- Compute insert line Y position for a given category target index
local function GetInsertLineY(targetCatIdx)
    -- offset: header (24) plus the fixed views
    local topOffset = 24 + FixedViewCount() * (SIDEBAR_BTN_H + SIDEBAR_PAD)
    local visSlot = 0
    local cats = EUI_CategoryManager:GetCategories()
    for i = 1, #cats do
        local isVisible = false
        for _, btn in ipairs(SW._sidebarBtns) do
            if btn:IsShown() and btn._catIdx == i then
                isVisible = true
                break
            end
        end
        if isVisible then
            visSlot = visSlot + 1
            if i == targetCatIdx then
                return -topOffset - ((visSlot - 1) * (SIDEBAR_BTN_H + SIDEBAR_PAD))
            end
        end
    end
    return -topOffset - (visSlot * (SIDEBAR_BTN_H + SIDEBAR_PAD))
end

-- The index right after a group as the list draws it, whole at its first shown
-- member: past the members (and sets) that follow that one in a row. Others can
-- stand further down, with categories of their own place in between
local function AfterGroup(group)
    local i = EUI_CategoryManager:FirstOnMember(group, BP().bagDisabledCategories)
    if not i then return nil end
    local cats = EUI_CategoryManager:GetCategories()
    repeat i = i + 1 until not (cats[i] and (cats[i].groupName == group or cats[i].isEquipSet))
    return i
end

local StartSidebarDrag  -- forward declaration (defined below)

-- Shared drag-detect frame for sidebar buttons (hidden when not dragging)
local _sidebarDragDetect = CreateFrame("Frame")
_sidebarDragDetect:Hide()
_sidebarDragDetect._btn = nil
_sidebarDragDetect:SetScript("OnUpdate", function(self)
    local btn = self._btn
    if not btn or not btn._dragPending then self:Hide(); return end
    local _, cy = GetCursorPosition()
    if math.abs(cy - (btn._dragStartY or cy)) > 4 then
        btn._dragPending = false
        btn._didDrag = true
        self:Hide()
        StartSidebarDrag(btn, btn._catIdx, btn._catName, btn._catIcon, btn._catIsAtlas)
    end
end)

local _dragUpdateFrame = CreateFrame("Frame")
_dragUpdateFrame:Hide()
_dragUpdateFrame:SetScript("OnUpdate", function()
    if not _dragFromCatIdx then _dragUpdateFrame:Hide(); return end

    local ghost = _dragGhost
    if ghost and ghost:IsShown() then
        local cx, cy = GetCursorPosition()
        local sc = UIParent:GetEffectiveScale()
        local gs = ghost:GetScale() or 1
        ghost:ClearAllPoints()
        ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / (sc * gs), cy / (sc * gs))
    end

    local target, mode, targetBtn = ComputeDropZone()

    if target ~= _dragLastTarget or mode ~= _dragLastMode or targetBtn ~= _dragLastBtn then
        _dragLastTarget = target
        _dragLastMode = mode
        _dragLastBtn = targetBtn
        local line = EnsureInsertLine()
        local hl = EnsureGroupHighlight()

        -- Don't group with self. A group's header carries its first member's index:
        -- that member can drop on it, only the header itself can't
        if mode == "group" and target == _dragFromCatIdx
            and (_dragSourceBtn._isGroupHeader or not targetBtn._isGroupHeader) then
            mode = "above"
        end

        local cats = EUI_CategoryManager:GetCategories()

        -- Block drops onto/above special entries (Pinned Items, Recent Items) -- nothing drags above the divider,
        -- and nothing lands among the virtual categories at the tail.
        local targetCatCheck = cats[target]
        if targetCatCheck and (targetCatCheck.isPinned or targetCatCheck.isRecent or targetCatCheck.isVirtual) then
            line:Hide(); hl:Hide()
            _dragDropMode = nil; _dragDropTarget = nil
            return
        end
        -- Can't group with or from a noGroup category (e.g. Reagent Bag)
        if mode == "group" and cats[target] and cats[target].noGroup then mode = "below" end
        if mode == "group" and cats[_dragFromCatIdx] and cats[_dragFromCatIdx].noGroup then mode = "above" end

        local fromCat = cats[_dragFromCatIdx]
        local targetCat = cats[target]
        -- Can't group with a grouped member (but CAN group with a group header to join that group)
        if mode == "group" and targetCat and targetCat.groupName and not (targetBtn and targetBtn._isGroupHeader) then
            mode = "above"
        end
        -- Can't group something already in a group with an ungrouped category (would nest groups)
        if mode == "group" and fromCat and fromCat.groupName and not (targetBtn and targetBtn._isGroupHeader) then
            mode = "above"
        end

        if mode == "group" and targetBtn then
            if line then line:Hide() end
            hl:ClearAllPoints()
            hl:SetPoint("TOPLEFT", targetBtn, "TOPLEFT", 2, 0)
            hl:SetPoint("BOTTOMRIGHT", targetBtn, "BOTTOMRIGHT", -2, 0)
            hl:Show()
            _dragDropMode = "group"
            _dragDropTarget = target
        else
            if hl then hl:Hide() end
            _dragDropMode = "insert"

            -- Resolve actual target index: "above N" = N, "below N" = N+1
            -- Exception: "below header" = same gap as "above first member" = N (not N+1)
            local resolvedTarget = target
            -- a collapsed group shows no members: below its header is after the group
            local pastGroup = mode == "below" and targetBtn and targetBtn._isGroupHeader
                and ns.IsGroupCollapsed(targetBtn._groupName)
            if pastGroup then
                resolvedTarget = AfterGroup(targetBtn._groupName) or target + 1
            elseif mode == "below" then
                if targetBtn and targetBtn._isGroupHeader then
                    resolvedTarget = target
                else
                    resolvedTarget = target + 1
                end
            end

            -- Set children are a contiguous runtime block re-anchored on rebuild:
            -- an insert between them would not actually land there, so suppress
            -- the line instead of promising a position the drop can't keep.
            if targetBtn and targetBtn._isEquipSet then
                if line then line:Hide() end
                _dragDropTarget = nil
                _dragInsertGroup = nil
                return
            end

            -- Determine if insert position is inside a group
            local insideGroup = nil
            local fromNoGroup = cats[_dragFromCatIdx] and cats[_dragFromCatIdx].noGroup
            local posInGroup = not pastGroup and targetBtn and targetCat and targetCat.groupName
                and (targetBtn._isGroupMember or (targetBtn._isGroupHeader and mode == "below"))
            if posInGroup then
                if fromNoGroup then
                    -- noGroup categories can't enter groups; suppress line entirely
                    if line then line:Hide() end
                    _dragDropTarget = nil
                    _dragInsertGroup = nil
                    return
                end
                insideGroup = targetCat.groupName
            end

            -- No-op check: skip if same position AND group membership isn't changing
            local fromCatGroup = cats[_dragFromCatIdx] and cats[_dragFromCatIdx].groupName
            local groupChanges = (insideGroup or false) ~= (fromCatGroup or false)
            local isNoOp = not groupChanges
                and (resolvedTarget == _dragFromCatIdx or resolvedTarget == _dragFromCatIdx + 1)

            if isNoOp then
                if line then line:Hide() end
                _dragDropTarget = nil
                _dragInsertGroup = nil
            else
                _dragDropTarget = resolvedTarget
                _dragTargetIsHeader = not pastGroup and targetBtn and targetBtn._isGroupHeader or false
                _dragInsertGroup = insideGroup

                if target and line then
                    -- Position line in the gap between buttons (centered in SIDEBAR_PAD)
                    local gapOff = math.floor(SIDEBAR_PAD / 2)
                    local leftOff = insideGroup and (4 + SIDEBAR_INDENT) or 4
                    if mode == "below" and targetBtn then
                        line:ClearAllPoints()
                        line:SetPoint("TOPLEFT", targetBtn, "BOTTOMLEFT", leftOff, -gapOff)
                        line:SetPoint("TOPRIGHT", targetBtn, "BOTTOMRIGHT", -4, -gapOff)
                    elseif targetBtn then
                        line:ClearAllPoints()
                        line:SetPoint("TOPLEFT", targetBtn, "TOPLEFT", leftOff, gapOff)
                        line:SetPoint("TOPRIGHT", targetBtn, "TOPRIGHT", -4, gapOff)
                    else
                        local sidebar = SW._sidebar
                        local lineY = GetInsertLineY(target)
                        line:ClearAllPoints()
                        line:SetPoint("TOPLEFT", sidebar, "TOPLEFT", leftOff, lineY)
                        line:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", -4, lineY)
                    end
                    line:Show()
                end
            end
        end
    end
end)

StartSidebarDrag = function(btnSelf, catIdx, catName, catIcon, catIsAtlas)
    _dragFromCatIdx = catIdx
    _dragSourceBtn = btnSelf
    _dragLastTarget = nil
    _dragLastMode = nil
    _dragLastBtn = nil
    _dragDropMode = nil
    _dragDropTarget = nil

    local ghost = EnsureDragGhost()
    ghost:SetSize(btnSelf:GetWidth(), SIDEBAR_BTN_H)
    if catIsAtlas then
        ghost.icon:SetAtlas(catIcon or "")
        ghost.icon:SetTexCoord(0, 1, 0, 1)
    else
        ghost.icon:SetTexture(EllesmereUI.ClientIcon(catIcon or 134400))
        ghost.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    ghost.label:SetText(catName or "?")
    local collapsed = BP()[SW.prefs.sidebarCollapsed]
    ns.AnchorBagSidebarIcon(ghost.icon, collapsed and ns.BagsForever(), 8)
    if collapsed then ghost.label:Hide() else ghost.label:Show() end
    ghost:Show()

    -- Source button: fade to 30% (iOS lift effect)
    btnSelf:SetAlpha(0.3)

    EnsureInsertLine()
    _dragUpdateFrame:Show()
end

local function IndexOf(cats, cat)
    for i, c in ipairs(cats) do
        if c == cat then return i end
    end
end

-- The drop's change to the categories' order and groups
local function ApplyDrop()
    local cats = EUI_CategoryManager:GetCategories()
    local fromCat = cats[_dragFromCatIdx]
    local fromGroup = fromCat and fromCat.groupName
    local isHeader = _dragSourceBtn and _dragSourceBtn._isGroupHeader
    local dropMode = _dragDropMode
    local dropTarget = _dragDropTarget

    -- (its own index is the target of a first member dropped on its group's header)
    if dropMode == "group" and dropTarget and (dropTarget ~= _dragFromCatIdx or fromGroup) then
        -- GROUP MODE: merge dragged category with target
        local targetCat = cats[dropTarget]
        local targetGroup = targetCat and targetCat.groupName

        if targetCat and not (isHeader and fromGroup == targetGroup) then
            -- A member onto its own group's header only moves to the group's end.
            -- Group-to-group is always allowed (old group may disband, that's fine)
            if fromGroup and fromGroup ~= targetGroup then
                ClearGroupOrder(fromGroup)
                EUI_CategoryManager:UngroupCategory(_dragFromCatIdx)
            end

            if targetGroup then
                -- Move to bottom of group
                local groupMembers = EUI_CategoryManager:GetGroupMembers(targetGroup)
                local lastMemberIdx = groupMembers[#groupMembers]
                local curFromIdx = IndexOf(cats, fromCat)
                if curFromIdx and lastMemberIdx then
                    local dest = lastMemberIdx + 1
                    if dest > #cats + 1 then dest = #cats + 1 end
                    if curFromIdx ~= dest then
                        EUI_CategoryManager:ReorderCategory(curFromIdx, dest)
                    end
                end
                -- Add to group (already in position); re-find index after the move
                EUI_CategoryManager:AddToGroup(IndexOf(cats, fromCat), targetGroup)
                -- Its own group can have a new name by the new order: no change of
                -- groups, the item orders stay (no re-sort below)
                if fromGroup == targetGroup then fromGroup = fromCat.groupName end
            else
                -- Create new group: move dragged category to right after target first
                local curFromIdx = IndexOf(cats, fromCat)
                local curTargetIdx = IndexOf(cats, targetCat)
                if curFromIdx and curTargetIdx and curFromIdx ~= curTargetIdx then
                    -- Place after target so target stays first in the new group
                    local dest = curTargetIdx + 1
                    if dest > #cats then dest = #cats end
                    EUI_CategoryManager:ReorderCategory(curFromIdx, dest)
                end
                -- Re-find indices after move
                local idx1, idx2 = IndexOf(cats, targetCat), IndexOf(cats, fromCat)
                if idx1 and idx2 then
                    EUI_CategoryManager:GroupCategories({ idx1, idx2 })
                end
            end
        end
    elseif dropMode == "insert" and dropTarget then
        local target = dropTarget

        local fromGroupName = fromCat and fromCat.groupName
        local dropGroupChanges = (_dragInsertGroup or false) ~= (fromGroupName or false)
        if target ~= _dragFromCatIdx or dropGroupChanges then
            if isHeader and fromGroup then
                -- Group header drag: move ALL members as a block to the drop's
                -- place. Members that are off can sit apart from the rest
                local members = EUI_CategoryManager:GetGroupMembers(fromGroup)
                if #members > 0 then
                    EUI_CategoryManager:KeepItemOrders()
                    local insertAt, ordered = dropTarget, {}
                    for _, mi in ipairs(members) do
                        ordered[#ordered + 1] = cats[mi]
                        if mi < dropTarget then insertAt = insertAt - 1 end
                    end
                    for m = #members, 1, -1 do table.remove(cats, members[m]) end
                    if insertAt < 1 then insertAt = 1 end
                    if insertAt > #cats + 1 then insertAt = #cats + 1 end
                    -- Virtual categories stay the tail and Junk stays last (as in ReorderCategory)
                    local last = EUI_CategoryManager:GetSavedCount()
                    if insertAt > last + 1 then insertAt = last + 1 end
                    if cats[last] and cats[last].isJunk and insertAt > last then insertAt = last end
                    for b = #ordered, 1, -1 do
                        table.insert(cats, insertAt, ordered[b])
                    end
                    -- Persist the block move; without this it reverts on the next
                    -- rebuild (equip-set groups rebuild on every set change).
                    EUI_CategoryManager:SaveState()
                end
            elseif fromGroup then
                -- Grouped member dragged to insert position
                local members = EUI_CategoryManager:GetGroupMembers(fromGroup)
                local minIdx = EUI_CategoryManager:FirstOnMember(fromGroup, BP().bagDisabledCategories)

                -- outside every group, only the place over its own header is still its group's
                local inGroup = (_dragInsertGroup == fromGroup)
                    or (not _dragInsertGroup and target == minIdx)
                if inGroup and target ~= _dragFromCatIdx then
                    -- Check if trying to move above the group (target == minIdx from the upper half of
                    -- the header button, not its lower half or the first member)
                    if target == minIdx and _dragFromCatIdx ~= minIdx and #members >= 2 and _dragTargetIsHeader and not _dragInsertGroup then
                        -- Ungroup and place above the group
                        ClearGroupOrder(fromGroup)
                        EUI_CategoryManager:UngroupCategory(_dragFromCatIdx)
                        local newIdx
                        for i, cat in ipairs(cats) do
                            if cat == fromCat then newIdx = i; break end
                        end
                        if newIdx then
                            EUI_CategoryManager:ReorderCategory(newIdx, minIdx)
                        end
                    else
                        -- Normal intra-group reorder
                        EUI_CategoryManager:ReorderCategory(_dragFromCatIdx, target)
                    end
                    if not EUI_CategoryManager:IsGroupNameCustom(fromGroup) then
                        EUI_CategoryManager:RegenerateGroupName(fromGroup)
                        -- Still its group, under the new name: the orders stay (no
                        -- re-sort below)
                        fromGroup = fromCat.groupName or fromGroup
                    end
                else
                    -- Drag out of group
                    if #members >= 1 then
                        ClearGroupOrder(fromGroup)
                        EUI_CategoryManager:UngroupCategory(_dragFromCatIdx)
                        -- Re-find index after ungroup may have shifted things
                        local newIdx
                        for i, cat in ipairs(cats) do
                            if cat == fromCat then newIdx = i; break end
                        end
                        if newIdx then
                            -- Check if destination is inside another group -- auto-join it
                            local destGroup = _dragInsertGroup
                            if destGroup == fromGroup then destGroup = nil end
                            if destGroup then
                                EUI_CategoryManager:ReorderCategory(newIdx, target)
                                -- Re-find after move
                                for i, cat in ipairs(cats) do
                                    if cat == fromCat then
                                        EUI_CategoryManager:AddToGroup(i, destGroup)
                                        break
                                    end
                                end
                                if not EUI_CategoryManager:IsGroupNameCustom(destGroup) then
                                    EUI_CategoryManager:RegenerateGroupName(destGroup)
                                end
                            else
                                EUI_CategoryManager:ReorderCategory(newIdx, target)
                            end
                        end
                    end
                end
            else
                -- Check if insert position is inside a group -- auto-join that group
                local destGroup = _dragInsertGroup
                if destGroup then
                    EUI_CategoryManager:ReorderCategory(_dragFromCatIdx, target)
                    for i, cat in ipairs(cats) do
                        if cat == fromCat then
                            EUI_CategoryManager:AddToGroup(i, destGroup)
                            break
                        end
                    end
                    if not EUI_CategoryManager:IsGroupNameCustom(destGroup) then
                        EUI_CategoryManager:RegenerateGroupName(destGroup)
                    end
                else
                    EUI_CategoryManager:ReorderCategory(_dragFromCatIdx, target)
                end
            end
        end
    end

    -- Re-sort any categories affected by group membership changes
    local newFromCat = nil
    for i, cat in ipairs(cats) do if cat == fromCat then newFromCat = cat; break end end
    local oldGroup = fromGroup
    local newGroup = newFromCat and newFromCat.groupName
    if oldGroup ~= newGroup then
        local resortCats = {}
        -- Find the moved category's current index
        for i, cat in ipairs(cats) do
            if cat == fromCat then resortCats[#resortCats + 1] = i; break end
        end
        if oldGroup then
            local oldMembers = EUI_CategoryManager:GetGroupMembers(oldGroup)
            if oldMembers then
                for _, mi in ipairs(oldMembers) do resortCats[#resortCats + 1] = mi end
            end
        end
        if newGroup then
            local newMembers = EUI_CategoryManager:GetGroupMembers(newGroup)
            if newMembers then
                for _, mi in ipairs(newMembers) do resortCats[#resortCats + 1] = mi end
            end
        end
        ResortAfterGroupChange(resortCats, newGroup or oldGroup)
        if oldGroup and newGroup and oldGroup ~= newGroup then
            ResortAfterGroupChange({}, oldGroup)
        end
    end

end

local function StopSidebarDrag()
    if not _dragFromCatIdx then return end

    if _dragSourceBtn then _dragSourceBtn:SetAlpha(1) end
    ns.KeepSelections(ApplyDrop)

    _dragFromCatIdx = nil
    _dragSourceBtn = nil
    _dragLastTarget = nil
    _dragLastMode = nil
    _dragLastBtn = nil
    _dragDropMode = nil
    _dragDropTarget = nil
    _dragTargetIsHeader = nil
    _dragInsertGroup = nil
    _dragUpdateFrame:Hide()
    if _dragGhost then _dragGhost:Hide() end
    if _dragInsertLine then _dragInsertLine:Hide() end
    if _dragGroupHL then _dragGroupHL:Hide() end
    if EUI_Bags._unlockSort then EUI_Bags._unlockSort() end
    ns.RepaintShared()
end

-- a drop made outside the sidebar (the visibility menu), through the sidebar
-- drag's own drop. mode "group": onto target (a category, or a group's first
-- member with onHeader). mode "insert": before index target, inside group
-- (nil = outside every group). fromHeader moves fromIdx's whole group
function ns.DropCategory(fromIdx, fromHeader, mode, target, group, onHeader)
    if _dragFromCatIdx then return end  -- a sidebar drag is running
    _dragFromCatIdx = fromIdx
    _dragSourceBtn = { _isGroupHeader = fromHeader or false, SetAlpha = function() end }
    _dragDropMode, _dragDropTarget = mode, target
    _dragInsertGroup, _dragTargetIsHeader = group, onHeader or false
    StopSidebarDrag()
end

-- win: the window to give a sidebar (its frames go on it: _sidebar, _sidebarHdr,
-- _sidebarSF, _sidebarChild, _collapseBtn, _titleArrow)
local function CreateSidebar(win)
    if win._sidebar then return end
    local key = win.prefs.sidebarCollapsed

    local forever = ns.BagsForever()
    local inset = forever and ns.ForeverBagSidebarInset(win) or 0
    local sidebar = CreateFrame("Frame", nil, win)
    sidebar._leftInset = inset
    local width = GetSidebarContentWidth(sidebar, win)
    sidebar:SetPoint("TOPLEFT", win, "TOPLEFT", inset, -win.Header:GetHeight())
    sidebar:SetPoint("BOTTOMLEFT", win.Footer, "TOPLEFT", inset, 0)
    sidebar:SetWidth(width)
    sidebar.bg = sidebar:CreateTexture(nil, "BACKGROUND", nil, 2)
    sidebar.bg:SetAllPoints()
    sidebar.bg:SetColorTexture(0, 0, 0, 0.25)

    -- Right-edge separator
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    sidebar.sep = sidebar:CreateTexture(nil, "ARTWORK")
    sidebar.sep:SetWidth(px)
    sidebar.sep:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", 0, 0)
    sidebar.sep:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", 0, 0)
    sidebar.sep:SetColorTexture(0.15, 0.15, 0.15, 1)

    -- Sidebar header: "Categories" label + collapse arrow
    local sidebarHdr, collapseBtn, UpdateCollapseArrow = ns.CreateSidebarHeader(sidebar, EllesmereUI.L("Categories"), win.prefs.sidebarCollapsed)

    -- The expand arrow left of the window title, shown while a collapsed
    -- sidebar hides (Hide Sidebar Icons When Collapsed; BuildSidebarButtons)
    local titleArrow = ns.SidebarArrowButton(win.Header, "Expand Sidebar")
    titleArrow:SetPoint("LEFT", win.Header, "LEFT", 8, 0)
    if forever then
        sidebar.bg:SetColorTexture(0.10, 0.065, 0.035, 0.45)
        sidebar.sep:SetColorTexture(0.45, 0.33, 0.21, 0.85)
        titleArrow:ClearAllPoints()
        titleArrow:SetPoint("LEFT", win.Header, "TOPLEFT", 39, win.Header._foreverControlsY)
    end
    titleArrow._icon:SetRotation(math.pi)
    titleArrow:Hide()

    -- With Anchor to Corner a window keeps the edges of the corner it holds by
    -- its anchor (a right corner: its right edge). Without it, a window right of
    -- the screen's middle is moved to keep that edge and pinned there by its
    -- top-left corner.
    local function ToggleSidebar()
        local oldRight, oldTop
        if not ns.WindowCornerOn() then
            local center = win:GetCenter()
            local screenW = UIParent:GetWidth()
            if center and screenW and center > screenW / 2 then
                oldRight, oldTop = win:GetRight(), win:GetTop()
            end
        end

        BP()[key] = not BP()[key]
        UpdateCollapseArrow()
        sidebar:SetWidth(GetSidebarContentWidth(sidebar, win))
        win:RefreshInventory()

        if oldRight and oldTop then
            local left = oldRight - win:GetWidth()
            win:ClearAllPoints()
            win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, oldTop)
            ns.StoreSpot(win, win.prefs.position, { point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = left, y = oldTop })
        end
    end
    collapseBtn:SetScript("OnClick", ToggleSidebar)
    titleArrow:SetScript("OnClick", function()
        EUI.HideWidgetTooltip()
        ToggleSidebar()
    end)

    -- Sidebar scroll frame (below header, above footer)
    local sidebarSF = CreateFrame("ScrollFrame", nil, sidebar)
    sidebarSF:SetPoint("TOPLEFT", sidebarHdr, "BOTTOMLEFT", 0, 0)
    sidebarSF:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", 0, 0)
    sidebarSF:EnableMouseWheel(true)
    local sidebarChild = CreateFrame("Frame", nil, sidebarSF)
    sidebarChild:SetWidth(width)
    sidebarSF:SetScrollChild(sidebarChild)

    local SIDEBAR_SCROLL_STEP = 28
    sidebarSF:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = sidebarChild:GetHeight() - self:GetHeight()
        if maxScroll <= 0 then return end
        local cur = self:GetVerticalScroll()
        local newVal = math.max(0, math.min(maxScroll, cur - delta * SIDEBAR_SCROLL_STEP))
        self:SetVerticalScroll(newVal)
    end)
    -- A list that now fits (Auto-Size, a taller window, fewer categories) goes back up:
    -- the wheel does nothing then, so the rows above the view could not be reached.
    sidebarSF:SetScript("OnScrollRangeChanged", function(self, _, range)
        if self:GetVerticalScroll() > range then self:SetVerticalScroll(range) end
    end)

    win._sidebar = sidebar
    win._sidebarHdr = sidebarHdr
    win._sidebarSF = sidebarSF
    win._sidebarChild = sidebarChild
    win._collapseBtn = collapseBtn
    win._titleArrow = titleArrow
end

-- One-time tip on the sidebar's categories: they can be dragged to reorder.
-- New users only (an account that ran Bags before it starts with it seen:
-- bags_category_tip_existing_seen_v1 in EllesmereUI_Migration.lua). Shown
-- whenever the bags open with the sidebar showing, until its Okay is
-- clicked (EllesmereUIDB.bagCategoryTipSeen); a sidebar that hides takes it
-- down until the next time. Its arrow points at the first category that can
-- be dragged (past the fixed views and the unmovable Pinned / Recent rows),
-- re-anchored on every sidebar build. It never first shows in combat (the box
-- takes the mouse over the grid), and it waits while its row is scrolled out
-- of the list's view.
-- Its layer and level come from the window's at every placement and after
-- every raise (EUI_Bags:RepinIconLevels), as the item buttons' do: the window
-- is raised on every open and click and moved by Frame Strata.
-- With Relaxed Animations on it shows at full alpha, carried in by the bag
-- window's own fade, never with its own fade-in: the tip is shown right before
-- the window's fade starts (its OnShow hooks), and the alpha it set itself
-- during that fade went back to its alpha at the fade's start, 0, the moment
-- the fade ended (owner report 2026-11-27: it faded in over the opening bags,
-- then vanished as their fade stopped; his dump: shown, level 61 over the
-- window's 1).
function ns.RelevelCategoryTip()
    local tip = EUI_Bags._catTip
    if not tip then return end
    tip:SetFrameStrata(EUI_Bags:GetFrameStrata())
    tip:SetFrameLevel(EUI_Bags:GetFrameLevel() + 60)
end

-- The first open after a login or reload shows sidebar rows built while the
-- window was hidden, whose rects come with that open's first layout pass: the
-- tip is asked again once, a frame later, when its row's place cannot be read
-- yet (it never showed on that open before).
local _catTipRetry = false
local function RetryCategoryTip()
    _catTipRetry = false
    if not EllesmereUIDB.bagCategoryTipSeen then ns.ShowCategoryTip() end
end

function ns.ShowCategoryTip()
    if EllesmereUIDB.bagCategoryTipSeen then return end
    local sidebar, sf = EUI_Bags._sidebar, EUI_Bags._sidebarSF
    if not (sidebar and sidebar:IsShown() and EUI_Bags:IsShown()) then return end
    local tip = EUI_Bags._catTip
    if InCombatLockdown() and not (tip and tip:IsShown()) then return end
    if not EUI_Bags._catTipScrollHooked then
        EUI_Bags._catTipScrollHooked = true
        sf:HookScript("OnVerticalScroll", function()
            if not EllesmereUIDB.bagCategoryTipSeen then ns.ShowCategoryTip() end
        end)
    end
    local target
    for i = 1, #_sidebarBtns do
        local b = _sidebarBtns[i]
        if b:IsShown() and (b._catIdx or 0) >= 1 and not b._noMove then target = b; break end
    end
    if not target then return end
    local _, cy = target:GetCenter()
    local top, bottom = sf:GetTop(), sf:GetBottom()
    if not (cy and top and bottom) then
        if not _catTipRetry then
            _catTipRetry = true
            C_Timer.After(0, RetryCategoryTip)
        end
        return
    end
    if not (cy <= top and cy >= bottom) then
        if tip then tip:Hide() end
        return
    end
    if not tip then
        -- The panel tips' metrics (the CDM tip's), the height fitted to the text
        tip = EllesmereUI.BuildTipCallout(EUI_Bags, {
            width = 250, arrow = "left",
            text = EllesmereUI.L("Categories can be dragged\nto reorder them."),
            strata = false, level = EUI_Bags:GetFrameLevel() + 60,
            font = EUI.GetFontPath("bags"), fontSize = 12, spacing = 4,
            textTop = 15, gap = 12, btnBottom = 12,
            onOkay = function() EllesmereUIDB.bagCategoryTipSeen = true end,
        })
        EUI_Bags._catTip = tip
    end
    ns.RelevelCategoryTip()
    -- Drawn at the options panel's density (GetPopupScale on UIParent: one unit
    -- = one physical pixel x Window Scale) whatever the bag window's and the
    -- UI's scale, so it matches the panel's tips; built with PanelPP for that.
    tip:SetScale(UIParent:GetEffectiveScale() * EllesmereUI.GetPopupScale() / EUI_Bags:GetEffectiveScale())
    tip:ClearAllPoints()
    tip:SetPoint("LEFT", target, "RIGHT", 12, 0)
    if not tip:IsShown() then
        if EllesmereUI.Motion.IsOn("windows") then
            tip:SetScript("OnUpdate", nil)   -- an own fade left from an earlier show
            tip:SetAlpha(1)
            tip:Show()
        else
            EllesmereUI.ShowTipCallout(tip)
        end
    end
end

-------------------------------------------------------------------------------
--  The view switches: All Items, OneBag, MultiBag, Pinned Items and Recent
--  Items, each on while its row shows (the visibility menu's bags section).
--  Pinned Items and Recent Items are their Show switches
--  (bagShowPinnedItems / bagShowRecentItems, as in the options); the three
--  views hide from the sidebar alone (bagHiddenViews), and the last of them
--  that shows cannot be unticked.
-------------------------------------------------------------------------------
local VIEW_ICONS = { all = 133633, onebag = 133634, multibag = 133635 }
-- The two categories' Show switches, each with the flag its category carries
local SHOW_SWITCHES = {
    { key = "bagShowPinnedItems", flag = "isPinned", label = "Pinned Items", id = "pinned" },
    { key = "bagShowRecentItems", flag = "isRecent", label = "Recent Items", id = "recent" },
}
local SWITCH_BY_ID = { pinned = SHOW_SWITCHES[1], recent = SHOW_SWITCHES[2] }

-- the top of the sidebar: the three views and the two categories, in the
-- order the visibility menu set (bagSidebarOrder). unset: the view the bags
-- open on, then the other views, pinned and recent
local TOP_KEYS = { "all", "onebag", "multibag", "pinned", "recent" }
local function TopOrder()
    local saved, list, seen = BP().bagSidebarOrder, {}, {}
    if type(saved) == "table" then
        local known = {}
        for _, k in ipairs(TOP_KEYS) do known[k] = true end
        for _, k in ipairs(saved) do
            if known[k] and not seen[k] then seen[k] = true; list[#list + 1] = k end
        end
        for _, k in ipairs(TOP_KEYS) do
            if not seen[k] then list[#list + 1] = k end
        end
        return list
    end
    local open = GetDefaultBagType()
    list[1] = open
    for _, k in ipairs(TOP_KEYS) do
        if k ~= open then list[#list + 1] = k end
    end
    return list
end

function ns.SetSidebarTopOrder(list)
    BP().bagSidebarOrder = list
    EUI_Bags:RefreshInventory()
end

-- the category a switch shows (its index too)
local function SwitchCategory(cats, switch)
    for c = 1, #cats do
        if cats[c][switch.flag] then return c, cats[c] end
    end
end

-- A view's name, translated where it is drawn
local function ViewLabel(key)
    if key == "onebag" then return EllesmereUI.L("OneBag") end
    if key == "multibag" then return EllesmereUI.L("MultiBag") end
    return EllesmereUI.L("All Items")
end

-- A view's sidebar entry (one per shown view and sidebar build)
local function ViewEntry(key, count)
    return { catIdx = BAG_VIEW_INDEX[key], name = ViewLabel(key), icon = VIEW_ICONS[key], count = count }
end

-- A view's box can change while it is hidden or another of the three shows
local function ViewBoxEnabled(key)
    if not BagViewShown(key) then return true end
    for i = 1, #BAG_VIEWS do
        local other = BAG_VIEWS[i]
        if other ~= key and BagViewShown(other) then return true end
    end
    return false
end

-- The open row was just hidden: the bags show the view they open on
local function LeaveOpenRow()
    SetSelectedCategoryIndex(ns.OpenBagViewIndex())
    if EUI_Bags._scrollFrame then EUI_Bags._scrollFrame:SetVerticalScroll(0) end
end

local function ToggleViewBox(key)
    local p = BP()
    local hidden = p.bagHiddenViews
    if BagViewShown(key) then
        if not ViewBoxEnabled(key) then return end
        if type(hidden) ~= "table" then
            hidden = {}
            p.bagHiddenViews = hidden
        end
        hidden[key] = true
    else
        hidden[key] = nil
        -- every view shows again: no table left in the profile
        if next(hidden) == nil then p.bagHiddenViews = nil end
    end
    -- the open view lost its row (All Items too, when it showed only because
    -- all three were marked and another view is shown now)
    if not selectedGroupName and not BagViewIndexShown(selectedCategoryIndex) then LeaveOpenRow() end
    EUI_Bags:RefreshInventory()
    -- the open customization panel lists these switches too
    if ns.RepaintVisibility then ns.RepaintVisibility() end
end

local function ShowSwitchOn(switch) return BP()[switch.key] ~= false end
local function ToggleShowSwitch(switch)
    local p = BP()
    local on = p[switch.key] == false
    p[switch.key] = on
    if not on and not selectedGroupName then
        local open = EUI_CategoryManager:GetCategories()[selectedCategoryIndex]
        if open and open[switch.flag] then LeaveOpenRow() end
    end
    EUI_Bags:RefreshInventory()
    if ns.RepaintVisibility then ns.RepaintVisibility() end
    -- an open options page shows the switch as it is now
    EllesmereUI:RefreshPage()
end

-- The five boxes, into a menu (a click keeps the menu open and re-reads them)
local function AddViewBoxes(root)
    for i = 1, #BAG_VIEWS do
        local key = BAG_VIEWS[i]
        local box = root:CreateCheckbox(ViewLabel(key), BagViewShown, ToggleViewBox, key)
        box:SetEnabled(function() return ViewBoxEnabled(key) end)
    end
    -- the two categories under the names their rows show
    local cats = EUI_CategoryManager:GetCategories()
    for i = 1, #SHOW_SWITCHES do
        local switch = SHOW_SWITCHES[i]
        local name
        for c = 1, #cats do
            if cats[c][switch.flag] then name = cats[c].name; break end
        end
        root:CreateCheckbox(name or EllesmereUI.L(switch.label), ShowSwitchOn, ToggleShowSwitch, switch)
    end
end
local function ViewsMenu(_, root) AddViewBoxes(root) end
EUI_Bags.ViewsMenu = ViewsMenu  -- a view row's right click (each window its own)

-- the bank row for the customization menu: shown, and a switch for it
function ns.BankRowShown() return not BP().bagHideBankRow end
function ns.ToggleBankRow()
    local p = BP()
    p.bagHideBankRow = not p.bagHideBankRow or nil
    if p.bagHideBankRow and ns.GetSelection() == ns.OFFLINE_BANK_VIEW then LeaveOpenRow() end
    EUI_Bags:RefreshInventory()
end

-- the same five switches for the visibility menu: label, icon, atlas, on,
-- enabled (false for the last view that shows), toggle, and catKey for
-- pinned and recent (their rename and change icon)
function ns.ViewToggles()
    local list = {}
    local cats = EUI_CategoryManager:GetCategories()
    for _, key in ipairs(TopOrder()) do
        local switch = SWITCH_BY_ID[key]
        if switch then
            local _, cat = SwitchCategory(cats, switch)
            list[#list + 1] = { key = key, label = (cat and cat.name) or EllesmereUI.L(switch.label),
                icon = cat and cat.icon, atlas = cat and cat.isAtlas, on = ShowSwitchOn(switch),
                catKey = cat and cat._defaultName, enabled = true, toggle = function() ToggleShowSwitch(switch) end }
        else
            list[#list + 1] = { key = key, label = ViewLabel(key), icon = VIEW_ICONS[key], on = BagViewShown(key),
                enabled = ViewBoxEnabled(key), toggle = function() ToggleViewBox(key) end }
        end
    end
    return list
end

-- Controller cursor: a pad has no middle click and no drag, so while one is in
-- use the category menu also offers unpinning, removing assigned items and
-- moving the entry one place up or down. A move runs the drag's own drop
-- path (StopSidebarDrag) with the neighbour the sidebar shows.
local function PadCategoryEntries(root, win, btn, cat, catIdx, isGroupHeader, isGroupMember)
    local rows = {}

    -- Pinned Items: every pinned item in the bags, once per pin key.
    if cat.isPinned then
        local pinned = PinnedItems()
        local seen
        for bag = 0, 5 do
            for slot = 1, (pinned and C_Container.GetContainerNumSlots(bag) or 0) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                local link = info and info.itemID and C_Container.GetContainerItemLink(bag, slot)
                if info and info.itemID and IsItemPinned(pinned, link, info.itemID) then
                    local key = NormalizePinKey(link, info.itemID)
                    seen = seen or {}
                    if key and not seen[key] then
                        seen[key] = true
                        local itemID = info.itemID
                        rows[#rows + 1] = { text = link or tostring(itemID), fn = function()
                            local p = PinnedItems(true)
                            if p then p[key] = nil; p[itemID] = nil end
                            EUI_CategoryManager:OnJunkChanged()
                            EUI_Bags:RefreshInventory()
                        end }
                    end
                end
            end
        end
        rows.title = EllesmereUI.L("Unpin Item")
    -- A category items can be assigned to: every item assigned to it.
    elseif not isGroupHeader and EUI_CategoryManager:CanAssignToCategory(catIdx) then
        local catKey = cat._defaultName
        if catKey then
            for _, itemID in ipairs(EUI_CategoryManager:AssignedItems(catKey)) do
                local name, link = GetItemInfo(itemID)
                rows[#rows + 1] = { text = link or name or ("item:" .. itemID), sort = name or "", fn = function()
                    EUI_CategoryManager:UnassignItem(itemID)
                    ns.RepaintShared()
                end }
            end
            table.sort(rows, function(a, b) return a.sort < b.sort end)
        end
        rows.title = EllesmereUI.L("Remove Assigned Item")
    end

    -- Move Up / Move Down against the neighboring rows of its window's sidebar.
    local btns, me = win._sidebarBtns, nil
    for i = 1, #btns do
        if btns[i] == btn and btn:IsShown() then me = i; break end
    end
    local function Row(j)
        local b = btns[j]
        if b and b:IsShown() then return b end
    end
    local upTarget, downTarget, moveGroup
    -- Junk stays last: it never moves (ReorderCategory keeps the rest above it)
    if me and not cat.noMove and not btn._noMove and not cat.isJunk then
        local group = cat.groupName
        if isGroupMember and group then
            -- Within its own group only (set children are skipped).
            local j = me - 1
            while Row(j) and Row(j)._isEquipSet do j = j - 1 end
            local q = Row(j)
            if q and q._isGroupMember and q._groupName == group then upTarget = q._catIdx end
            j = me + 1
            while Row(j) and Row(j)._isEquipSet do j = j + 1 end
            q = Row(j)
            if q and q._isGroupMember and q._groupName == group then downTarget = q._catIdx + 1 end
            moveGroup = group
        else
            -- A plain category, or a group header moving its whole block past
            -- the neighbouring entry (a whole group counts as one entry).
            local j = me - 1
            while Row(j) and (Row(j)._isEquipSet or Row(j)._isGroupMember) do j = j - 1 end
            local q = Row(j)
            if q and q._catIdx > 0 and not q._noMove then upTarget = q._catIdx end
            j = me + 1
            while Row(j) and (Row(j)._isEquipSet or (isGroupHeader and Row(j)._isGroupMember and Row(j)._groupName == group)) do
                j = j + 1
            end
            q = Row(j)
            if q and q._catIdx > 0 and not q._noMove then
                if q._isGroupHeader and q._groupName then
                    downTarget = AfterGroup(q._groupName)
                else
                    local nextCat = EUI_CategoryManager:GetCategories()[q._catIdx]
                    if not (nextCat and nextCat.isJunk) then downTarget = q._catIdx + 1 end
                end
            end
        end
    end
    local function Move(target)
        -- The sidebar may have been rebuilt while the menu was open: act only
        -- when the same row still shows the same category.
        if EUI_CategoryManager:GetCategories()[catIdx] ~= cat or btn._catIdx ~= catIdx or not btn:IsShown()
            or (btn._isGroupHeader or false) ~= (isGroupHeader or false) then
            return
        end
        _dragFromCatIdx = catIdx
        _dragSourceBtn = btn
        _dragDropMode = "insert"
        _dragDropTarget = target
        _dragInsertGroup = moveGroup
        _dragTargetIsHeader = false
        StopSidebarDrag()
    end

    if #rows == 0 and not upTarget and not downTarget then return end
    root:CreateDivider()
    if upTarget then root:CreateButton(EllesmereUI.L("Move Up"), function() Move(upTarget) end) end
    if downTarget then root:CreateButton(EllesmereUI.L("Move Down"), function() Move(downTarget) end) end
    if #rows > 0 then
        local sub = root:CreateButton(rows.title)
        -- A long list scrolls inside the menu instead of running off screen.
        if #rows > 20 then sub:SetScrollMode(20 * 20) end
        for _, r in ipairs(rows) do sub:CreateButton(r.text, r.fn) end
    end
end

-------------------------------------------------------------------------------
--  Rename, Change Icon and Delete: one ask each, for the sidebar menu and the
--  category view's links. A category is known by its key and found again when
--  the popup answers, since indexes move while it is open.
-------------------------------------------------------------------------------
-- A category the user made or a default one, by its key (never a set child
-- or another addon's category)
local function CategoryIndex(key)
    local cats = EUI_CategoryManager:GetCategories()
    for i = 1, #cats do
        local c = cats[i]
        if c._defaultName == key and not (c.isEquipSet or c.isVirtual) then return i, cats end
    end
end

-- Runs fn, a change to the category list, its order or its groups, and keeps
-- every window on what it shows: a category by its key, a group by its members
-- when its name changes. One that is gone gives way to the view its window
-- opens on
function ns.KeepSelections(fn)
    local cats = EUI_CategoryManager:GetCategories()
    local refs, any = {}, false
    for w, win in ipairs(ns.Windows) do
        local idx, group = win.GetSelection()
        refs[w] = { key = idx > 0 and cats[idx] and cats[idx]._defaultName, group = group }
        any = any or idx > 0 or group ~= nil
    end
    if not any then return fn() end  -- every window is on a view
    -- the groups' members before the change
    local members = {}
    for _, c in ipairs(cats) do
        local g = c.groupName
        if g then
            members[g] = members[g] or {}
            members[g][#members[g] + 1] = c._defaultName
        end
    end
    fn()
    cats = EUI_CategoryManager:GetCategories()
    local at, now = {}, {}
    for i, c in ipairs(cats) do
        at[c._defaultName] = i
        if c.groupName then now[c.groupName] = true end
    end
    -- a gone group's new name: the one most of its members are in now (a member
    -- that left for another group does not take the window along)
    local function NewName(group)
        local was, count, best = members[group] or {}, {}, nil
        for _, key in ipairs(was) do
            local c = cats[at[key]]
            local g = c and c.groupName
            if g then
                count[g] = (count[g] or 0) + 1
                if not best or count[g] > count[best] then best = g end
            end
        end
        return best and (count[best] > 1 or #was == 1) and best or nil
    end
    for w, win in ipairs(ns.Windows) do
        local ref = refs[w]
        local idx = win.GetSelection()
        local gone
        if ref.key then
            local i = at[ref.key]
            if not i then gone = true elseif i ~= idx then win.SetSelection(i, ref.group) end
        elseif ref.group and not now[ref.group] then
            local name = NewName(ref.group)
            if name then win.SetSelection(idx, name) else gone = true end
        end
        if gone then
            win.SetSelection(win.OpenViewIndex(), nil)
            if win._scrollFrame then win._scrollFrame:SetVerticalScroll(0) end
        end
    end
end

-- renames a category by its key (blank or the same name changes nothing)
function ns.RenameCategory(key, newName)
    newName = newName and strtrim(newName) or ""
    local i, list = CategoryIndex(key)
    if not i or newName == "" or newName == list[i].name then return end
    -- a group named after its members takes the new name
    ns.KeepSelections(function() EUI_CategoryManager:RenameCategory(i, newName) end)
    -- both windows, and an open customization panel shows the new name
    ns.RepaintShared()
end

function ns.AskRenameCategory(key)
    local idx, cats = CategoryIndex(key)
    if not idx then return end
    local name = cats[idx].name
    EUI:ShowInputPopup({
        title = "Rename Category",
        message = EllesmereUI.Lf("Enter a new name for \"%1$s\":", name),
        placeholder = name,
        confirmText = "Rename",
        cancelText = "Cancel",
        profileBound = true,
        outsidePanel = true,
        onConfirm = function(newName) ns.RenameCategory(key, newName) end,
    })
end

-- The icons of the items a category holds now, each once, added to lead
-- (seen: the icons it holds already). Pinned Items and Recent Items hold the
-- pinned and the recent items, the Reagent Bag the reagent bag's (bag 5), the
-- Item Set Gear anchor its set children's items too; the bags' last refresh
-- says where every other item is filed.
local function AddItemIcons(lead, seen, idx, cat)
    local pinned = cat.isPinned and PinnedItems()
    local recent = cat.isRecent and EUI_Bags._recentItems
    local withSets = cat.isSetGear and not cat.isEquipSet
    local cats = EUI_CategoryManager:GetCategories()
    for bag = 0, 5 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local icon = info and info.iconFileID
            if icon and not seen[icon] then
                local held
                if cat.isPinned then
                    held = pinned and IsItemPinned(pinned, C_Container.GetContainerItemLink(bag, slot), info.itemID)
                elseif cat.isRecent then
                    held = recent and EUI_Bags.IsRecentEntry({ bag = bag, slot = slot, info = info })
                elseif cat.isReagentBag then
                    -- the bag's own items, also while Categorize Reagent Bag Items
                    -- files them under their item categories
                    held = bag == 5
                else
                    local ci = _slotCategories[bag * 1000 + slot]
                    held = ci == idx or (withSets and ci and cats[ci] and cats[ci].isEquipSet)
                end
                if held then
                    seen[icon] = true
                    lead[#lead + 1] = icon
                end
            end
        end
    end
end

-- A bare texture name from the picker's game list is a file under Interface\Icons
local function IconFile(icon)
    if type(icon) == "string" and not icon:find("\\", 1, true) then return "Interface\\Icons\\" .. icon end
    return icon
end

-- The picker lists a default category's own icon first (picking it goes back
-- to it), then the icons of the category's items.
function ns.AskCategoryIcon(key)
    local idx, cats = CategoryIndex(key)
    if not idx then return end
    local cat = cats[idx]
    local lead, seen, atlas = {}, {}, nil
    local builtin = cat.builtinIcon
    if builtin ~= nil then
        if cat.builtinIsAtlas then
            atlas = { [builtin] = true }
            lead[1] = builtin
        else
            lead[1] = EllesmereUI.ClientIcon(builtin)
        end
        seen[lead[1]] = true
    end
    AddItemIcons(lead, seen, idx, cat)
    local asked = BP()  -- the profile it is asked in: a pick after a switch changes nothing
    local subtitle
    if builtin ~= nil then
        subtitle = EllesmereUI.Lf("Choose an icon for \"%1$s\". Its own icon comes first, then the icons of its items.", cat.name)
    else
        subtitle = EllesmereUI.Lf("Choose an icon for \"%1$s\". The icons of its items come first.", cat.name)
    end
    EllesmereUI.ShowIconPicker({
        title = EllesmereUI.L("Change Icon"),
        subtitle = subtitle,
        current = cat.isAtlas and cat.icon or EllesmereUI.ClientIcon(cat.icon),
        lead = lead,
        atlas = atlas,
        customID = true,  -- any file id, as the New Category popup takes
        onPick = function(icon)
            local i = CategoryIndex(key)
            if not i or BP() ~= asked then return end
            if not (atlas and atlas[icon]) then icon = IconFile(icon) end
            if EUI_CategoryManager:SetCategoryIcon(i, icon) then ns.RepaintShared() end
        end,
    })
end

-- A group's icon: the picker lists its categories' icons first. The first one
-- is what it shows without its own; picking that goes back to it.
function ns.AskGroupIcon(group)
    local CM = EUI_CategoryManager
    local cats, members = CM:GetCategories(), CM:GetGroupMembers(group)
    if not members[1] then return end
    local _, first = CM:FirstOnMember(group, BP().bagDisabledCategories)
    first = first or cats[members[1]]
    local lead, seen, atlas = {}, {}, {}
    local function Add(cat)
        local icon = cat.icon or 134400
        if cat.isAtlas then atlas[icon] = true else icon = EllesmereUI.ClientIcon(icon) end
        if seen[icon] then return end
        seen[icon] = true
        lead[#lead + 1] = icon
    end
    Add(first)
    for _, mi in ipairs(members) do Add(cats[mi]) end
    local current, isAtlas = CM:GroupIcon(group, first)
    local asked = BP()  -- as AskCategoryIcon
    EllesmereUI.ShowIconPicker({
        title = EllesmereUI.L("Change Icon"),
        subtitle = EllesmereUI.Lf("Choose an icon for %1$s. Its categories' icons come first. Pick the first one to go back to the default.",
            CM:GroupDisplayName(group)),
        current = isAtlas and current or EllesmereUI.ClientIcon(current or 134400),
        lead = lead,
        atlas = atlas,
        customID = true,
        onPick = function(icon)
            if BP() ~= asked or not CM:GetGroupMembers(group)[1] then return end
            if icon == lead[1] then
                icon = nil
            elseif not atlas[icon] then
                icon = IconFile(icon)
            end
            CM:SetGroupIcon(group, icon)
            ns.RepaintShared()
        end,
    })
end

-- An own category as text, to copy (what travels: EUI_Bags_Share.lua), or why it
-- has none
function ns.AskShareCategory(key)
    local text, why = EUI_CategoryManager:ShareCategory(key)
    if not text then
        if why then
            EllesmereUI:ShowConfirmPopup({
                title = "Share Category",
                message = why,
                confirmText = "Okay",
                hideCancel = true,
                outsidePanel = true,
            })
        end
        return
    end
    EllesmereUI:ShowCopyPopup(EllesmereUI.L("Share Category"),
        EllesmereUI.L("Copy the text below. It goes into Import Category in the bags' customization panel."),
        text, { keep = "bagCategory", outsidePanel = true })
end

-- The other way: that text makes a new category at the end of the list, and the
-- panel opens with its settings. note: with a bad text what is wrong, with a good
-- one what the player should know of it, if anything (told in the chat)
function ns.AskImportCategory()
    local entry, note
    EllesmereUI:ShowInputPopup({
        title = "Import Category",
        message = EllesmereUI.L("Paste the text of a shared category:"),
        confirmText = "Import",
        maxLetters = 20000,
        validate = function(text)
            entry, note = EUI_CategoryManager:ReadSharedCategory(strtrim(text or ""))
            if not entry then return note end
        end,
        profileBound = true,
        outsidePanel = true,
        onConfirm = function()
            local _, key
            ns.KeepSelections(function() _, key = EUI_CategoryManager:AddSharedCategory(entry) end)
            ns.RepaintShared()
            if key then ns.ShowCustomizationFor(key) end
            if note then EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "[EllesmereUI]|r " .. note) end
        end,
    })
end

-- Where a category's items go while it is off: to the next one in the list that
-- takes them, those of quests, housing and junk to the catch-all
function ns.OffText(cat)
    if cat.isJunk or cat._defaultName == "Quest Items" or cat._defaultName == "Housing" then
        local catchAll = EUI_CategoryManager:GetCatchAll()
        return EllesmereUI.Lf("While it is off, its items go to \"%1$s\".", catchAll and catchAll.name or EllesmereUI.L("Miscellaneous"))
    end
    return EllesmereUI.L("While it is off, its items go to the next category that takes them.")
end

-- Delete takes the categories the Enabled Categories list offers
-- (CanDisableCategory): one the user made is removed, a default one is
-- turned off and comes back from the customization panel's Categories section.
local function DeletableIndex(key)
    local i, cats = CategoryIndex(key)
    if i and EUI_CategoryManager:CanDisableCategory(cats[i]) then return i, cats end
end

local function RemoveUserCategory(key)
    local idx, cats = DeletableIndex(key)
    if not idx or not cats[idx].isUserCreated then return end
    ns.KeepSelections(function()
        -- Out of its group first: a group named after two members disbands
        local group = cats[idx].groupName
        if group then
            ClearGroupOrder(group)
            EUI_CategoryManager:UngroupCategory(idx)
        end
        EUI_CategoryManager:RemoveCustomCategory(idx)
    end)
    ns.CategoryGone(key)
    ns.RepaintShared()
end

-- Its saved group and order stay, so turning it back on puts it where it was.
-- An open category or group that goes leaves for the view the bags open on
-- (RefreshInventory); an open options page shows it unticked.
local function TurnOffCategory(key)
    local idx, cats = DeletableIndex(key)
    if not idx or cats[idx].isUserCreated then return end
    local p = BP()
    local dc = p.bagDisabledCategories
    if type(dc) ~= "table" then
        dc = {}
        p.bagDisabledCategories = dc
    end
    dc[key] = true
    ns.RepaintShared()
    EllesmereUI:RefreshPage()
end

function ns.AskDeleteCategory(key)
    local idx, cats = DeletableIndex(key)
    if not idx then return end
    local cat = cats[idx]
    if cat.isUserCreated then
        EUI:ShowConfirmPopup({
            title = "Delete Category",
            message = EllesmereUI.Lf("Are you sure you want to delete \"%1$s\"? All item assignments will be removed.", cat.name),
            confirmText = "Delete",
            cancelText = "Cancel",
            profileBound = true,
            onConfirm = function() RemoveUserCategory(key) end,
        })
        return
    end
    EUI:ShowConfirmPopup({
        title = "Delete Category",
        message = EllesmereUI.Lf("Are you sure you want to delete \"%1$s\"? %2$s You can turn it back on in the Turned Off Categories section of the bags' customization panel.",
            cat.name, ns.OffText(cat)),
        confirmText = "Delete",
        cancelText = "Cancel",
        profileBound = true,
        onConfirm = function() TurnOffCategory(key) end,
    })
end

-- a category's Sort By: nil (the usual order), "name", "quality", "ilvl" or
-- "count", saved by its key (bagCategorySort). a change re-sorts its saved
-- order, and its group's
function ns.CategorySort(key)
    local m = BP().bagCategorySort
    return m and m[key] or nil
end

function ns.SetCategorySort(key, mode)
    ns.SetKeyed("bagCategorySort", key, mode)
    local i, cats = CategoryIndex(key)
    if i then ResortAfterGroupChange({ i }, cats[i].groupName) end
    ns.RepaintShared()
end

-- Group by Expansion for a section of All Bags: the category's own choice
-- (bagNestByExpansionOverride, by key), else its group's ("group:" .. its
-- name), else All Bags'. key nil: a group drawn as one list
function ns.NestByExpansion(key, group)
    local p = BP()
    local o = p.bagNestByExpansionOverride
    local v = o and key and o[key]
    if v == nil and o and group then v = o["group:" .. group] end
    if v == nil then return p.bagNestByExpansion == true end
    return v
end

-- Group by Gear Slot, the same way (bagGearSlotOverride). All Bags' own
-- reaches only the gear categories, and groups of nothing else. inherited:
-- leave out the category's own choice (or, with cat nil, the group's). An
-- equipment set follows Item Set Gear (setAnchor)
function ns.GroupByGearSlot(cat, group, inherited)
    if cat and cat.setAnchor then
        cat = cat.setAnchor
        group = group or cat.groupName
    end
    local o = BP().bagGearSlotOverride
    if o then
        local v
        if cat and not inherited then v = o[cat._defaultName] end
        if v == nil and group and (cat or not inherited) then v = o["group:" .. group] end
        if v ~= nil then return v end
    end
    if not ns.ArmorySlotGroupingEnabled() then return false end
    if cat then return ns.IsArmoryGearCategory(cat) end
    return ns.IsGearOnlyGroup(group)
end

function ns.GearSlotChoice(key)
    local o = BP().bagGearSlotOverride
    return o and o[key]
end

function ns.SetGearSlot(key, v)
    ns.SetKeyed("bagGearSlotOverride", key, v)
    ns.RepaintShared()
end

-- a key's own choice: true, false, or nil for Default
function ns.NestByExpansionChoice(key)
    local o = BP().bagNestByExpansionOverride
    return o and o[key]
end

function ns.SetNestByExpansion(key, v)
    ns.SetKeyed("bagNestByExpansionOverride", key, v)
    ns.RepaintShared()
end

-- Group by Item Property, a key's own choice: a property, "none", or nil for Default
function ns.ItemPropertyChoice(key)
    local o = BP().bagItemPropertyOverride
    return o and ns.ItemPropertyMode(o[key])
end

function ns.SetItemProperty(key, v)
    ns.SetKeyed("bagItemPropertyOverride", key, v)
    ns.RepaintShared()
end

-- What splits a section inside its expansions: "slot", an item property, or nil.
-- The nearest choice wins (the category's own, its group's, then All Items'),
-- and on All Items the equip slots keep the gear they reach. Arguments as
-- ns.GroupByGearSlot's
function ns.InnerGroupBy(cat, group, inherited)
    local slot = ns.GroupByGearSlot(cat, group, inherited) and "slot" or nil
    if cat and cat.setAnchor then
        cat = cat.setAnchor
        group = group or cat.groupName
    end
    local function At(key)
        local v = ns.ItemPropertyChoice(key)
        if v and v ~= "none" then return v end
        if slot and ns.GearSlotChoice(key) then return slot end
        if v then return slot or "none" end
    end
    local v = cat and not inherited and At(cat._defaultName)
    if not v and group then v = At("group:" .. group) end
    if not v then v = slot or ns.ItemPropertyMode(BP().bagItemProperty) end
    return v ~= "none" and v or nil
end

-- the same for a category in its group's own view, where All Items' equip
-- slots reach it only as they reach the whole group
function ns.MemberGroupBy(cat, group)
    cat = cat and (cat.setAnchor or cat)
    local key = cat and cat._defaultName
    if key and ns.GearSlotChoice(key) == nil and not ns.ItemPropertyChoice(key) then
        return ns.InnerGroupBy(nil, group)
    end
    return ns.InnerGroupBy(cat, group)
end

-- whether All Bags shows a group's categories as sub-sections: its own choice,
-- saved by its name (bagSplitGroupOverride), else Group by Category
function ns.SplitGroup(group)
    local p = BP()
    local o = p.bagSplitGroupOverride
    local v = o and o[group]
    if v == nil then return p.bagSplitGroupsByCategory == true end
    return v
end

-- a group's own choice: true, false, or nil for Default
function ns.SplitGroupChoice(group)
    local o = BP().bagSplitGroupOverride
    return o and o[group]
end

function ns.SetSplitGroup(group, v)
    ns.SetKeyed("bagSplitGroupOverride", group, v)
    ns.RepaintShared()
end

-- a group whose members the sidebar hides, saved by its name (bagCollapsedGroups)
function ns.IsGroupCollapsed(group)
    local m = group and BP().bagCollapsedGroups
    return m and m[group] == true or false
end

function ns.SetGroupCollapsed(group, collapse)
    ns.SetKeyed("bagCollapsedGroups", group, collapse or nil)
    ns.RepaintShared()
end

-- a category's own rule for when it holds nothing: "show" or "hide", saved by
-- its key (bagEmptyRule). nil follows Hide Empty, which keeps
-- user-made categories anyway
function ns.CategoryEmptyRule(key)
    local m = BP().bagEmptyRule
    return m and m[key] or nil
end

function ns.SetCategoryEmptyRule(key, rule)
    ns.SetKeyed("bagEmptyRule", key, rule)
    ns.RepaintShared()
end

-- whether an empty category leaves the sidebar without a rule of its own:
-- not pinned / recent, nor user-made
function ns.HidesWhenEmpty(cat)
    if not cat or BP().bagHideEmptyCategories == false then return false end
    return (not cat.noMove or cat.isVirtual) and not cat.isUserCreated
end

-- the same, with its rule
function ns.DropsWhenEmpty(cat)
    local rule = cat and ns.CategoryEmptyRule(cat._defaultName)
    if rule then return rule == "hide" end
    return ns.HidesWhenEmpty(cat)
end

-- a category's color, saved by its key (bagCategoryColor; a group's key is
-- "group:" .. its name). r, g, b, or nil without one
function ns.CategoryColor(key)
    local m = key and BP().bagCategoryColor
    local c = m and m[key]
    if c then return c.r, c.g, c.b end
end

-- nil r clears it
function ns.SetCategoryColor(key, r, g, b)
    ns.SetKeyed("bagCategoryColor", key, r and { r = r, g = g, b = b } or nil)
    ns.RepaintShared()
end

-- text in its category's color (as it was without one)
function ns.TintText(text, key)
    local r, g, b = ns.CategoryColor(key)
    if not r or not text or text == "" then return text end
    return EllesmereUI.HexColor(r, g, b) .. text .. "|r"
end

-- a group's new name (an empty or unchanged one is ignored)
function ns.RenameGroup(group, newName)
    newName = newName and strtrim(newName) or ""
    if newName == "" or newName == group or not EUI_CategoryManager:GetGroupMembers(group)[1] then return end
    ns.KeepSelections(function()
        EUI_CategoryManager:RenameGroup(group, newName)
        EUI_CategoryManager:SetGroupNameCustom(newName, true)
    end)
    ns.RepaintShared()
end

-- a category's or group's menu entries, for the visibility menu's cogs (catIdx:
-- a group's first member for its header). rename and change icon are the
-- cog's own, so a menu opened elsewhere asks for them here (withRename), and
-- gets the way to the cog too. btn, win: the sidebar row that opened it.
-- view, items: where the cog wants the entries for how it shows and what it holds
local function AddCategoryEntries(rootDescription, catIdx, isGroupHeader, isGroupMember, withRename, btn, view, items, win)
    view, items = view or rootDescription, items or rootDescription
    local cats = EUI_CategoryManager:GetCategories()
    local cat = cats[catIdx]
    if not cat or cat.isEquipSet or cat.isVirtual then return end
    do
        local myGroup = cat.groupName

        local function AddCustomize(key)
            rootDescription:CreateButton(EllesmereUI.L("Customize..."), function() ns.ShowCustomizationFor(key) end)
        end
        local function AddOwnEntries()
            local key = cat._defaultName
            rootDescription:CreateButton(EllesmereUI.L("Rename"), function() ns.AskRenameCategory(key) end)
            rootDescription:CreateButton(EllesmereUI.L("Change Icon"), function() ns.AskCategoryIcon(key) end)
            AddCustomize(key)
            if cat.isUserCreated then
                rootDescription:CreateButton(EllesmereUI.L("Share..."), function() ns.AskShareCategory(key) end)
            end
        end

        if isGroupHeader and myGroup then
            if withRename then
                rootDescription:CreateButton(EllesmereUI.L("Rename"), function()
                    EUI:ShowInputPopup({
                        title = "Rename Group",
                        message = EllesmereUI.L("Enter a new name for this group:"),
                        placeholder = EUI_CategoryManager:GroupDisplayName(myGroup),
                        confirmText = "Rename",
                        cancelText = "Cancel",
                        profileBound = true,
                        outsidePanel = true,
                        onConfirm = function(newName) ns.RenameGroup(myGroup, newName) end,
                    })
                end)
                rootDescription:CreateButton(EllesmereUI.L("Change Icon"), function() ns.AskGroupIcon(myGroup) end)
                AddCustomize("group:" .. myGroup)
            end
            local folded = ns.IsGroupCollapsed(myGroup)
            view:CreateButton(folded and EllesmereUI.L("Expand Group") or EllesmereUI.L("Collapse Group"), function()
                ns.SetGroupCollapsed(myGroup, not folded)
            end)
            rootDescription:CreateButton(EllesmereUI.L("Disband Group"), function()
                ClearGroupOrder(myGroup)
                ns.KeepSelections(function() EUI_CategoryManager:DisbandGroup(myGroup) end)
                ns.RepaintShared()
            end)
            local groupHidden = EUI_CategoryManager:HiddenGroups()[myGroup]
            view:CreateButton(groupHidden and EllesmereUI.L("Show in All Items") or EllesmereUI.L("Hide in All Items"), function()
                EUI_CategoryManager:SetGroupHidden(myGroup, not groupHidden)
                ns.RepaintShared()
            end)
        elseif isGroupMember and myGroup then
            if withRename then AddOwnEntries() end
            rootDescription:CreateButton(EllesmereUI.Lf("Ungroup %1$s", cat.name), function()
                ClearGroupOrder(myGroup)
                ns.KeepSelections(function() EUI_CategoryManager:UngroupCategory(catIdx) end)
                ns.RepaintShared()
            end)
        else
            if withRename then AddOwnEntries() end

            if not cat.noGroup then
                -- A turned-off category shows nowhere, a group whose members are
                -- all off neither; each list shows only when it has an entry
                local dc = BP().bagDisabledCategories
                rootDescription:CreateButton(EllesmereUI.L("Create Group"), function()
                    local key = cat._defaultName
                    EUI:ShowInputPopup({
                        title = "Create Group",
                        message = EllesmereUI.L("Enter a name for this group:"),
                        placeholder = cat.name,
                        initialText = cat.name,
                        selectText = true,
                        maxLetters = 40,
                        confirmText = "Create",
                        cancelText = "Cancel",
                        profileBound = true,
                        outsidePanel = true,
                        onConfirm = function(name)
                            local i = CategoryIndex(key)
                            if i and EUI_CategoryManager:CreateGroup(i, name) then ns.RepaintShared() end
                        end,
                    })
                end)
                local groupSub
                for ci, other in ipairs(cats) do
                    if ci ~= catIdx and not other.groupName and not other.noGroup
                        and not EUI_CategoryManager:IsCategoryOff(other, dc) then
                        groupSub = groupSub or rootDescription:CreateButton(EllesmereUI.L("Create Group With"))
                        groupSub:CreateButton(other.name, function()
                            EUI_CategoryManager:GroupCategories({ catIdx, ci })
                            ns.RepaintShared()
                        end)
                    end
                end

                local addSub
                for _, gn in ipairs(EUI_CategoryManager:GetGroupNames()) do
                    if EUI_CategoryManager:FirstOnMember(gn, dc) then
                        addSub = addSub or rootDescription:CreateButton(EllesmereUI.L("Add to Group"))
                        addSub:CreateButton(EUI_CategoryManager:GroupDisplayName(gn), function()
                            ns.KeepSelections(function() EUI_CategoryManager:AddToGroup(catIdx, gn) end)
                            ns.RepaintShared()
                        end)
                    end
                end
            end

            -- Equip-set children fold into their anchor in All Items. With
            -- categorized reagents, the bag's items use their item sections.
            if not cat.noMove and not cat.isEquipSet
                and not (cat.isReagentBag and BP().bagCategorizeReagents == true) then
                local catKey = cat._defaultName
                local hidden = BP().bagHiddenInAllItems
                local catHidden = hidden and hidden[catKey]
                view:CreateButton(catHidden and EllesmereUI.L("Show in All Items") or EllesmereUI.L("Hide in All Items"), function()
                    ns.SetKeyed("bagHiddenInAllItems", catKey, not catHidden or nil)
                    ns.RepaintShared()
                end)
            end
        end

        -- Gear per character: the category's gear differs per character
        if not isGroupHeader and EUI_CategoryManager:CanAssignToCategory(catIdx)
            and cat._defaultName ~= EUI_CategoryManager.JUNK_KEY then
            local catKey = cat._defaultName
            local perChar = EUI_CategoryManager:IsCategoryPerCharacter(catKey)
            items:CreateButton(perChar and EllesmereUI.L("Share Gear Across Characters") or EllesmereUI.L("Keep Gear per Character"), function()
                EUI_CategoryManager:SetCategoryPerCharacter(catKey, not perChar)
                ns.RepaintShared()
            end)
        end

        -- Delete: one the user made is removed, a default one turned off (never
        -- from a group's header row, which stands for the whole group)
        if not isGroupHeader and EUI_CategoryManager:CanDisableCategory(cat) then
            rootDescription:CreateButton(EllesmereUI.L("Delete"), function()
                ns.AskDeleteCategory(cat._defaultName)
            end)
        end

        -- Controller cursor: unpin / remove / move entries (no middle click or drag on a pad).
        if btn and EUI.PadInUse() then
            PadCategoryEntries(rootDescription, win, btn, cat, catIdx, isGroupHeader, isGroupMember)
        end
    end
end

-- the visibility menu's cog: a category's entries past its rename and change icon
function ns.AddCategoryMenu(root, catIdx, isGroupHeader, view, items)
    local cat = EUI_CategoryManager:GetCategories()[catIdx]
    if not cat then return end
    AddCategoryEntries(root, catIdx, isGroupHeader, not isGroupHeader and cat.groupName ~= nil, false, nil, view, items)
end

-- a sidebar row's right click: the whole menu
local function ShowCategoryContextMenu(btn, catIdx, isGroupHeader, isGroupMember, win)
    local cat = EUI_CategoryManager:GetCategories()[catIdx]
    if not cat or cat.isEquipSet or cat.isVirtual then return end
    MenuUtil.CreateContextMenu(btn, function(_, root)
        -- Pinned Items and Recent Items: the views menu's boxes come first
        if cat.isPinned or cat.isRecent then
            AddViewBoxes(root)
            root:CreateDivider()
        end
        AddCategoryEntries(root, catIdx, isGroupHeader, isGroupMember, true, btn, nil, nil, win)
    end)
end

-- Forever does not include the newer icon files used by the Midnight picker.
-- Keep its choices to long-standing client icons, including a profession icon.
ns.NEW_CATEGORY_ICONS = EUI_CLIENT_FOREVER and {
    134400, 132996, 136240, 136241, 136242, 136244, 136245,
    136246, 136247, 136248, 136249, 132485, 132640, 134332,
} or {
    7514178, 7548926, 7427980, 7548966, 2143125,
    6025441, 7451177, 7548901, 7501337, 7704166,
    7549083, 7549010, 7136579, 7549012,
}

-- the bags' rows over the categories: their views (in the top order), Pinned and
-- Recent Items, other addons' views and the offline bank. Each window lists its
-- own rows there (win.SidebarTop); the categories under them are every window's
local function BagsSidebarTop(displayList, cats, categoryCounts, totalCount)
    -- The three views whose rows show (the views menu hides a row) and Pinned
    -- and Recent Items while they're on, in the top order (TopOrder)
    local openView = GetDefaultBagType()
    local anyHidden = BP().bagHiddenViews ~= nil
    for _, key in ipairs(TopOrder()) do
        local switch = SWITCH_BY_ID[key]
        if switch then
            local ci, cat = SwitchCategory(cats, switch)
            if cat and ShowSwitchOn(switch) and not EUI_CategoryManager:IsCategoryOff(cat, BP().bagDisabledCategories) then
                displayList[#displayList + 1] = { catIdx = ci, name = cat.name, icon = cat.icon or 134400, isAtlas = cat.isAtlas,
                    count = categoryCounts and categoryCounts[ci] or 0, noMove = cat.noMove, isPinned = cat.isPinned,
                    isRecent = cat.isRecent, isUserCreated = cat.isUserCreated, isVirtual = cat.isVirtual, top = true }
            end
        elseif key == openView or not anyHidden or BagViewShown(key) then
            local e = ViewEntry(key, totalCount)
            e.top = true
            displayList[#displayList + 1] = e
        end
    end
    -- virtual views (EUI_CategoryManager:RegisterVirtualView), after the three
    local views = EUI_CategoryManager:GetViews()
    if views then
        for _, v in ipairs(views) do
            displayList[#displayList + 1] = { catIdx = v.idx, name = v.name, icon = v.icon, isAtlas = v.isAtlas, count = totalCount, top = true }
        end
    end
    -- bank: the offline bank view
    if OfflineBankOn() then
        displayList[#displayList + 1] = { catIdx = -3, name = EllesmereUI.L("Bank"), icon = 133784, top = true }
    end
end
EUI_Bags.SidebarTop = BagsSidebarTop

-- The selection as the window's rows name it: a window whose view rows carry
-- more than the view (the bank's, its bank too) says so (win.RowSelection)
local function RowSelection(win)
    return (win.RowSelection or win.GetSelection)()
end

-- Puts the new category popup beside a button, on its right or its left
function ns.PlaceNewCategoryPopup(popup, anchor, onLeft)
    -- Controller cursor: Cancel finds Add Category, which toggles the popup closed.
    if EUI.PadCP() then popup.CloseButton = anchor end
    popup:ClearAllPoints()
    if onLeft then
        popup:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -4, 0)
    else
        popup:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 4, 0)
    end
end

-- The new category popup beside the button that opened it (anchor): the
-- sidebar's Add Category, or the customization panel's. The same button closes
-- it. key: names the button where it can change (the panel's rows are reused)
function ns.ToggleNewCategoryPopup(win, anchor, key, onLeft)
    key = key or anchor
    local popup = win._newCatPopup
    if popup and popup:IsShown() and popup._key == key then popup:Hide(); return end
    if not popup then
        popup = CreateFrame("Frame", nil, win)
        popup:SetFrameStrata("DIALOG")
        popup:SetSize(240, 230)
        popup:SetClampedToScreen(true)
        popup:EnableMouse(true)
        local bg = popup:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
        local PP = EUI and EUI.PP
        if PP and PP.CreateBorder then PP.CreateBorder(popup, 0.2, 0.2, 0.2, 1) end

        local title = popup:CreateFontString(nil, "OVERLAY")
        SetBagFont(title, 13)
        title:SetPoint("TOPLEFT", popup, "TOPLEFT", 10, -10)
        title:SetTextColor(1, 1, 1, 0.9)
        title:SetText(EllesmereUI.L("New Custom Category"))

        -- Close X (the look of the module's other dialogs): closes as
        -- Escape and a second click on Add Category do.
        local close = CreateFrame("Button", nil, popup)
        close:SetSize(12, 12)
        close:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -9, -9)
        close.icon = close:CreateTexture(nil, "OVERLAY")
        close.icon:SetAllPoints()
        close.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
        close.icon:SetAlpha(0.7)
        close:SetScript("OnEnter", function() close.icon:SetAlpha(0.9) end)
        close:SetScript("OnLeave", function() close.icon:SetAlpha(0.7) end)
        close:SetScript("OnClick", function() popup:Hide() end)

        local eb = CreateFrame("EditBox", nil, popup)
        eb:SetSize(220, 22)
        eb:SetPoint("TOPLEFT", popup, "TOPLEFT", 10, -30)
        eb:SetAutoFocus(false)
        eb:SetFont(GetFont(), 12, "")
        eb:SetTextColor(1, 1, 1, 1)
        eb:SetTextInsets(6, 6, 0, 0)
        eb:SetMaxLetters(30)
        local ebBg = eb:CreateTexture(nil, "BACKGROUND")
        ebBg:SetAllPoints()
        ebBg:SetColorTexture(0.1, 0.1, 0.1, 1)
        if PP and PP.CreateBorder then PP.CreateBorder(eb, 0.15, 0.15, 0.15, 1) end
        eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        popup._nameEB = eb

        local iconLbl = popup:CreateFontString(nil, "OVERLAY")
        SetBagFont(iconLbl, 11)
        iconLbl:SetPoint("TOPLEFT", eb, "BOTTOMLEFT", 0, -8)
        iconLbl:SetTextColor(0.7, 0.7, 0.7, 1)
        iconLbl:SetText(EllesmereUI.L("Icon:"))

        local ICON_IDS = ns.NEW_CATEGORY_ICONS
        popup._iconIDs = ICON_IDS
        local ICON_SZ = 28
        local ICON_PAD = 4
        local ICONS_PER_ROW = 7
        local iconBtns = {}
        popup._selectedIcon = ICON_IDS[1]

        local ar, ag, ab = GetAccentRGB()
        local bPx = (PP and PP.mult or 1) * 2

        -- Shows the pick: beside the ID box, and marked in the grid or, when it is
        -- none of those, there
        local function UpdateSelection()
            local listed = false
            for _, ob in ipairs(iconBtns) do
                local on = ob._iconID == popup._selectedIcon
                ob._border:SetShown(on)
                listed = listed or on
            end
            popup._customBorder:SetShown(not listed)
            popup._prevTex:SetTexture(popup._selectedIcon)
        end
        popup._updateSelection = UpdateSelection
        -- A pick from the grid or the picker empties the ID box
        local function PickIcon(icon)
            popup._customEB:SetText("")
            popup._selectedIcon = icon
            UpdateSelection()
        end

        for idx, iconID in ipairs(ICON_IDS) do
            local ib = CreateFrame("Button", nil, popup)
            ib:SetSize(ICON_SZ, ICON_SZ)
            local col = (idx - 1) % ICONS_PER_ROW
            local row = math.floor((idx - 1) / ICONS_PER_ROW)
            ib:SetPoint("TOPLEFT", iconLbl, "BOTTOMLEFT", col * (ICON_SZ + ICON_PAD), -(4 + row * (ICON_SZ + ICON_PAD)))
            local tex = ib:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints()
            tex:SetTexture(iconID)
            tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            ib._tex = tex
            ib._iconID = iconID
            -- Accent-colored 2px border for selection
            local border = CreateFrame("Frame", nil, ib)
            border:SetPoint("TOPLEFT", -bPx, bPx)
            border:SetPoint("BOTTOMRIGHT", bPx, -bPx)
            border:SetFrameLevel(ib:GetFrameLevel() + 2)
            local bTop = border:CreateTexture(nil, "OVERLAY"); bTop:SetColorTexture(ar, ag, ab, 1)
            bTop:SetPoint("TOPLEFT"); bTop:SetPoint("TOPRIGHT"); bTop:SetHeight(bPx)
            local bBot = border:CreateTexture(nil, "OVERLAY"); bBot:SetColorTexture(ar, ag, ab, 1)
            bBot:SetPoint("BOTTOMLEFT"); bBot:SetPoint("BOTTOMRIGHT"); bBot:SetHeight(bPx)
            local bLeft = border:CreateTexture(nil, "OVERLAY"); bLeft:SetColorTexture(ar, ag, ab, 1)
            bLeft:SetPoint("TOPLEFT"); bLeft:SetPoint("BOTTOMLEFT"); bLeft:SetWidth(bPx)
            local bRight = border:CreateTexture(nil, "OVERLAY"); bRight:SetColorTexture(ar, ag, ab, 1)
            bRight:SetPoint("TOPRIGHT"); bRight:SetPoint("BOTTOMRIGHT"); bRight:SetWidth(bPx)
            border:Hide()
            ib._border = border
            ib:SetScript("OnClick", function(s) PickIcon(s._iconID) end)
            ib:SetScript("OnEnter", function(s) s._tex:SetAlpha(1) end)
            ib:SetScript("OnLeave", function(s) s._tex:SetAlpha(0.85) end)
            ib._tex:SetAlpha(0.85)
            iconBtns[idx] = ib
        end
        popup._iconBtns = iconBtns

        -- Custom icon ID label + preview + editbox
        local lastRow = math.ceil(#ICON_IDS / ICONS_PER_ROW)
        local customLbl = popup:CreateFontString(nil, "OVERLAY")
        SetBagFont(customLbl, 11)
        customLbl:SetPoint("TOPLEFT", iconLbl, "BOTTOMLEFT", 0, -(4 + lastRow * (ICON_SZ + ICON_PAD) + 6))
        customLbl:SetTextColor(0.7, 0.7, 0.7, 1)
        customLbl:SetText(EllesmereUI.L("Custom Icon ID:"))

        local preview = CreateFrame("Frame", nil, popup)
        preview:SetSize(22, 22)
        preview:SetPoint("TOPLEFT", customLbl, "BOTTOMLEFT", 0, -4)
        local prevTex = preview:CreateTexture(nil, "ARTWORK")
        prevTex:SetAllPoints()
        prevTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        prevTex:SetTexture(ICON_IDS[1])
        popup._prevTex = prevTex
        -- Accent border on the preview (for custom mode)
        local cBorder = CreateFrame("Frame", nil, preview)
        cBorder:SetPoint("TOPLEFT", -bPx, bPx)
        cBorder:SetPoint("BOTTOMRIGHT", bPx, -bPx)
        cBorder:SetFrameLevel(preview:GetFrameLevel() + 2)
        local cbTop = cBorder:CreateTexture(nil, "OVERLAY"); cbTop:SetColorTexture(ar, ag, ab, 1)
        cbTop:SetPoint("TOPLEFT"); cbTop:SetPoint("TOPRIGHT"); cbTop:SetHeight(bPx)
        local cbBot = cBorder:CreateTexture(nil, "OVERLAY"); cbBot:SetColorTexture(ar, ag, ab, 1)
        cbBot:SetPoint("BOTTOMLEFT"); cbBot:SetPoint("BOTTOMRIGHT"); cbBot:SetHeight(bPx)
        local cbLeft = cBorder:CreateTexture(nil, "OVERLAY"); cbLeft:SetColorTexture(ar, ag, ab, 1)
        cbLeft:SetPoint("TOPLEFT"); cbLeft:SetPoint("BOTTOMLEFT"); cbLeft:SetWidth(bPx)
        local cbRight = cBorder:CreateTexture(nil, "OVERLAY"); cbRight:SetColorTexture(ar, ag, ab, 1)
        cbRight:SetPoint("TOPRIGHT"); cbRight:SetPoint("BOTTOMRIGHT"); cbRight:SetWidth(bPx)
        cBorder:Hide()
        popup._customBorder = cBorder

        local customEB = CreateFrame("EditBox", nil, popup)
        customEB:SetSize(80, 22)
        customEB:SetPoint("LEFT", preview, "RIGHT", 8, 0)
        customEB:SetAutoFocus(false)
        customEB:SetFont(GetFont(), 11, "")
        customEB:SetTextColor(1, 1, 1, 1)
        customEB:SetTextInsets(4, 4, 0, 0)
        customEB:SetNumeric(true)
        local cBg = customEB:CreateTexture(nil, "BACKGROUND")
        cBg:SetAllPoints()
        cBg:SetColorTexture(0.1, 0.1, 0.1, 1)
        if PP and PP.CreateBorder then PP.CreateBorder(customEB, 0.15, 0.15, 0.15, 1) end
        customEB:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
        customEB:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
        customEB:SetScript("OnTextChanged", function(s)
            local id = tonumber(s:GetText())
            if id and id > 0 then
                popup._selectedIcon = id
                UpdateSelection()
            end
        end)
        popup._customEB = customEB

        -- All Icons: the suite's icon picker, these icons first, then the game's
        local allBtn = CreateFrame("Button", nil, popup)
        allBtn:SetSize(102, 22)
        allBtn:SetPoint("LEFT", customEB, "RIGHT", 8, 0)
        local aBg = allBtn:CreateTexture(nil, "BACKGROUND")
        aBg:SetAllPoints()
        aBg:SetColorTexture(0.15, 0.15, 0.15, 1)
        if PP and PP.CreateBorder then PP.CreateBorder(allBtn, 0.25, 0.25, 0.25, 1) end
        local aLbl = allBtn:CreateFontString(nil, "OVERLAY")
        SetBagFont(aLbl, 11)
        aLbl:SetPoint("LEFT", 4, 0)
        aLbl:SetPoint("RIGHT", -4, 0)
        aLbl:SetWordWrap(false)
        aLbl:SetTextColor(1, 1, 1, 0.9)
        aLbl:SetText(EllesmereUI.L("All Icons"))
        allBtn:SetScript("OnEnter", function() aBg:SetColorTexture(0.2, 0.2, 0.2, 1) end)
        allBtn:SetScript("OnLeave", function() aBg:SetColorTexture(0.15, 0.15, 0.15, 1) end)
        allBtn:SetScript("OnClick", function()
            -- a focused box would take the picker's Escape
            popup._nameEB:ClearFocus()
            customEB:ClearFocus()
            popup._picker = EllesmereUI.ShowIconPicker({
                title = EllesmereUI.L("New Custom Category"),
                current = popup._selectedIcon,
                lead = ICON_IDS,
                customID = true,
                onPick = function(icon) PickIcon(IconFile(icon)) end,
            })
        end)
        -- the picker goes with the popup
        popup:SetScript("OnHide", function() EllesmereUI.CloseIconPicker(popup._picker) end)

        local createBtn = CreateFrame("Button", nil, popup)
        createBtn:SetSize(220, 26)
        createBtn:SetPoint("BOTTOMLEFT", popup, "BOTTOMLEFT", 10, 10)
        local cBtnBg = createBtn:CreateTexture(nil, "BACKGROUND")
        cBtnBg:SetAllPoints()
        cBtnBg:SetColorTexture(0.15, 0.15, 0.15, 1)
        if PP and PP.CreateBorder then PP.CreateBorder(createBtn, 0.25, 0.25, 0.25, 1) end
        local cBtnLbl = createBtn:CreateFontString(nil, "OVERLAY")
        SetBagFont(cBtnLbl, 12)
        cBtnLbl:SetPoint("CENTER")
        cBtnLbl:SetTextColor(1, 1, 1, 0.9)
        cBtnLbl:SetText(EllesmereUI.L("Create"))
        createBtn:SetScript("OnEnter", function() cBtnBg:SetColorTexture(0.2, 0.2, 0.2, 1) end)
        createBtn:SetScript("OnLeave", function() cBtnBg:SetColorTexture(0.15, 0.15, 0.15, 1) end)
        -- Red flash validation for empty fields
        local function MakeFlashBorder(parent)
            local fb = CreateFrame("Frame", nil, parent)
            fb:SetPoint("TOPLEFT", -1, 1)
            fb:SetPoint("BOTTOMRIGHT", 1, -1)
            fb:SetFrameLevel(parent:GetFrameLevel() + 5)
            local edges = {}
            local function MakeEdge(p1, p2, isHoriz)
                local t = fb:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(0.9, 0.15, 0.15, 0)
                if isHoriz then
                    t:SetPoint(p1); t:SetPoint(p2); t:SetHeight(1)
                else
                    t:SetPoint(p1); t:SetPoint(p2); t:SetWidth(1)
                end
                edges[#edges + 1] = t
            end
            MakeEdge("TOPLEFT", "TOPRIGHT", true)
            MakeEdge("BOTTOMLEFT", "BOTTOMRIGHT", true)
            MakeEdge("TOPLEFT", "BOTTOMLEFT", false)
            MakeEdge("TOPRIGHT", "BOTTOMRIGHT", false)
            fb._edges = edges
            fb._elapsed = 0
            fb._active = false
            fb:SetScript("OnUpdate", function(self, dt)
                if not self._active then self:Hide(); return end
                self._elapsed = self._elapsed + dt
                if self._elapsed >= 0.7 then
                    self._active = false
                    for _, e in ipairs(self._edges) do e:SetColorTexture(0.9, 0.15, 0.15, 0) end
                    self:Hide()
                    return
                end
                local t = self._elapsed / 0.7
                local a = 0.7 * (1 - t)
                for _, e in ipairs(self._edges) do e:SetColorTexture(0.9, 0.15, 0.15, a) end
            end)
            fb:Hide()
            fb.Flash = function(self)
                self._elapsed = 0
                self._active = true
                for _, e in ipairs(self._edges) do e:SetColorTexture(0.9, 0.15, 0.15, 0.7) end
                self:Show()
            end
            return fb
        end
        local nameFlash = MakeFlashBorder(eb)
        popup._nameFlash = nameFlash

        local function Create()
            local name = strtrim(popup._nameEB:GetText() or "")
            if name == "" then
                popup._nameFlash:Flash()
                popup._nameEB:SetFocus()
                return
            end
            local icon = popup._selectedIcon or 134400
            local idx
            ns.KeepSelections(function() idx = EUI_CategoryManager:AddCustomCategory(name) end)
            if idx then
                local cats = EUI_CategoryManager:GetCategories()
                if cats[idx] then
                    cats[idx].icon = icon
                    cats[idx].isAtlas = nil
                end
                EUI_CategoryManager:SaveState()
            end
            popup:Hide()
            ns.RepaintShared()
        end
        createBtn:SetScript("OnClick", Create)
        eb:SetScript("OnEnterPressed", Create)

        -- EnableKeyboard and SetPropagateKeyboardInput are protected in
        -- combat: the popup takes the keyboard as it shows out of combat
        -- (below) and stands aside in it, keys reaching the game.
        popup:SetScript("OnKeyDown", function(s, key)
            if InCombatLockdown() then return end
            if key == "ESCAPE" then s:Hide(); s:SetPropagateKeyboardInput(false)
            else s:SetPropagateKeyboardInput(true) end
        end)
        win._newCatPopup = popup
    end
    popup._nameEB:SetText("")
    popup._customEB:SetText("")
    popup._selectedIcon = popup._iconIDs[1]
    popup._updateSelection()
    popup._key = key
    ns.PlaceNewCategoryPopup(popup, anchor, onLeft)
    if not InCombatLockdown() then
        popup:EnableKeyboard(true)
        popup:SetPropagateKeyboardInput(true)
    end
    popup:Show()
    popup._nameEB:SetFocus()
end

-- win: the window whose sidebar to paint (its frames, rows and selection)
local function BuildSidebarButtons(win, categoryCounts, totalCount)
    local sidebar = win._sidebar
    if not sidebar then return end
    local sidebarBtns = win._sidebarBtns
    local collapsed = BP()[win.prefs.sidebarCollapsed]
    local sidebarW = GetSidebarContentWidth(sidebar, win)
    sidebar:SetWidth(sidebarW)
    -- A collapsed sidebar with no icon strip hides; its expand arrow sits left
    -- of the window title meanwhile (the tip on the categories waits for it)
    local hidden = sidebarW == 0
    if win._sidebarHidden ~= hidden then
        win._sidebarHidden = hidden
        sidebar:SetShown(not hidden)
        local hdr = win.Header
        win._titleArrow:SetShown(hidden)
        if not ns.BagsForever() then
            hdr.title:ClearAllPoints()
            hdr.title:SetPoint("LEFT", hdr, "LEFT", hidden and 24 or 8, 0)
        end
        if hidden and win._catTip then win._catTip:Hide() end
    end
    -- Nothing to paint on a hidden sidebar: un-hiding comes back through here
    if hidden then return end

    if win._sidebarHdr then
        if collapsed then win._sidebarHdr._label:Hide()
        else win._sidebarHdr._label:Show() end
    end

    local cats = EUI_CategoryManager and EUI_CategoryManager:GetCategories() or {}
    local selectedCategoryIndex, selectedGroupName = RowSelection(win)

    -- Build display list: { catIdx, name, icon, count, isGroupHeader, groupName, indent }
    local displayList = {}
    -- the window's own rows over the categories (its views and shortcuts)
    win.SidebarTop(displayList, cats, categoryCounts, totalCount)

    -- Split-mode set children: rendered nested under the "Item Set Gear" anchor
    -- wherever it sits (plain or inside a group), skipped by the main loop.
    -- Scan gated on split mode: zero extra work while it's off.
    local setChildren, setChildTotal = nil, 0
    -- Separated: the set rows sit at the anchor's own level, like categories
    local setsApart = BP().bagSplitSetGearBySet and not EUI_CategoryManager:FoldSetChildren(win.key == "bank")
    if BP().bagSplitSetGearBySet then
        for i, c in ipairs(cats) do
            if c.isEquipSet then
                setChildren = setChildren or {}
                setChildren[#setChildren + 1] = i
                setChildTotal = setChildTotal + (categoryCounts and categoryCounts[i] or 0)
            end
        end
    end
    local function EmitSetChildren(level)
        if setsApart then level = level - 1 end
        if not setChildren or (collapsed and level > 0) then return end
        for _, sci in ipairs(setChildren) do
            local sc = cats[sci]
            displayList[#displayList + 1] = {
                catIdx = sci, name = sc.name, icon = sc.icon or 134400,
                count = categoryCounts and categoryCounts[sci] or 0,
                indent = level > 0 and level or nil, isEquipSet = true,
            }
        end
    end
    local function IsSetAnchor(c) return c and c.isSetGear and not c.isEquipSet end

    -- A turned-off category (Enabled Categories, or Delete on a default one)
    -- shows no row, and a group whose members are all off no header
    local dc = BP().bagDisabledCategories
    local renderedGroups = {}
    -- the bags' own containers' categories (the Reagent Bag, a special bag, the
    -- keyring) hold nothing of another window's
    local ownBags = win == EUI_Bags
    for ci, cat in ipairs(cats) do
        if not ownBags and (cat.isReagentBag or cat.isSpecialBag or cat.isKeyring) then
            -- no row
        elseif cat.groupName then
            if not renderedGroups[cat.groupName] and not EUI_CategoryManager:IsCategoryOff(cat, dc) then
                renderedGroups[cat.groupName] = true
                -- Group header: sum counts of its members (+ set children on the anchor)
                local members = EUI_CategoryManager:GetGroupMembers(cat.groupName)
                local groupCount = 0
                -- The first member that is on lends the group its icon
                local firstCat
                -- Check if any member is user-created (keep group visible if so)
                local groupHasUserCreated = false
                for _, mi in ipairs(members) do
                    local mc = cats[mi]
                    if not EUI_CategoryManager:IsCategoryOff(mc, dc) then
                        groupCount = groupCount + (categoryCounts and categoryCounts[mi] or 0)
                        if IsSetAnchor(mc) then groupCount = groupCount + setChildTotal end
                        firstCat = firstCat or mc
                        if mc.isUserCreated then groupHasUserCreated = true end
                    end
                end
                if firstCat then
                    local folded = ns.IsGroupCollapsed(cat.groupName)
                    local icon, isAtlas = EUI_CategoryManager:GroupIcon(cat.groupName, firstCat)
                    displayList[#displayList + 1] = {
                        catIdx = ci, name = EUI_CategoryManager:GroupDisplayName(cat.groupName),
                        icon = icon or 134400, isAtlas = isAtlas,
                        count = groupCount, isGroupHeader = true, groupName = cat.groupName,
                        isUserCreated = groupHasUserCreated, isCollapsed = folded,
                    }
                    -- Indented members (hidden when the sidebar or the group is collapsed)
                    if not collapsed and not folded then
                        for _, mi in ipairs(members) do
                            local mc = cats[mi]
                            if not EUI_CategoryManager:IsCategoryOff(mc, dc) then
                                local anchor = IsSetAnchor(mc)
                                local folded = anchor and not setsApart
                                displayList[#displayList + 1] = {
                                    catIdx = mi, name = mc.name, icon = mc.icon or 134400, isAtlas = mc.isAtlas,
                                    count = (categoryCounts and categoryCounts[mi] or 0) + (folded and setChildTotal or 0),
                                    indent = true, groupName = cat.groupName, isGroupMember = true,
                                    isUserCreated = mc.isUserCreated,
                                }
                                -- Set children: third level under a grouped anchor
                                if anchor then EmitSetChildren(2) end
                            end
                        end
                    end
                end
            end
        elseif cat.isEquipSet then
            -- Emitted by EmitSetChildren under the anchor
        elseif EUI_CategoryManager:IsCategoryOff(cat, dc) then
            -- Turned off: no row
        else
            local anchor = IsSetAnchor(cat)
            local count = (categoryCounts and categoryCounts[ci] or 0) + (anchor and not setsApart and setChildTotal or 0)
            local isUserCreated = not cat.isCatchAll and (not cat.types or #cat.types == 0)
            -- Pinned/Recent Items are in the top block
            if cat.isPinned or cat.isRecent then
                -- skip
            else
                displayList[#displayList + 1] = { catIdx = ci, name = cat.name, icon = cat.icon or 134400, isAtlas = cat.isAtlas, count = count, noMove = cat.noMove, isPinned = cat.isPinned, isRecent = cat.isRecent, isUserCreated = cat.isUserCreated, isVirtual = cat.isVirtual }
                if anchor then EmitSetChildren(1) end
            end
        end
    end

    -- Hide empty categories (sidebar-only visual, does not affect grouping):
    -- Hide Empty, or a category's own rule (its cog's
    -- Show / Hide When Empty). An empty group goes once all its members do.
    local hideEmpty = BP().bagHideEmptyCategories ~= false
    if hideEmpty or BP().bagEmptyRule then
        local function Drops(entry)
            if entry.count ~= 0 or entry.catIdx < 1 then return false end
            if entry.isGroupHeader then
                for _, mi in ipairs(EUI_CategoryManager:GetGroupMembers(entry.groupName)) do
                    if not ns.DropsWhenEmpty(cats[mi]) then return false end
                end
                return true
            end
            -- set children follow the global switch
            if entry.isEquipSet then return hideEmpty end
            return ns.DropsWhenEmpty(cats[entry.catIdx])
        end
        local filtered = {}
        for _, entry in ipairs(displayList) do
            if not Drops(entry) then filtered[#filtered + 1] = entry end
        end
        displayList = filtered
    end

    for i = 1, #displayList do
        if not sidebarBtns[i] then
            local btn = CreateFrame("Button", nil, win._sidebarChild or sidebar)
            btn:SetHeight(SIDEBAR_BTN_H)
            btn._indicator = btn:CreateTexture(nil, "OVERLAY")
            local PP = EUI and EUI.PP
            local px = (PP and PP.mult) or 1
            btn._indicator:SetWidth(px * 2)
            btn._indicator:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
            btn._indicator:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
            btn._bg = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
            btn._bg:SetAllPoints()
            btn._bg:SetColorTexture(1, 1, 1, 0)
            btn._icon = btn:CreateTexture(nil, "ARTWORK")
            btn._icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
            btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn._label = btn:CreateFontString(nil, "OVERLAY")
            SetBagFont(btn._label, 11)
            btn._label:SetJustifyH("LEFT")
            btn._label:SetWordWrap(false)
            btn._label:SetPoint("LEFT", btn._icon, "RIGHT", 6, 0)
            btn._label:SetPoint("RIGHT", btn, "RIGHT", -30, 0)
            btn._count = btn:CreateFontString(nil, "OVERLAY")
            SetBagFont(btn._count, 10)
            btn._count:SetJustifyH("RIGHT")
            btn._count:SetTextColor(0.5, 0.5, 0.5)
            btn._count:SetPoint("RIGHT", btn, "RIGHT", -6, 0)

            btn:SetScript("OnEnter", function(self)
                if _dragFromCatIdx then return end
                local ci, gn = RowSelection(win)
                local isSel = (self._isGroupHeader and self._groupName == gn)
                    or (not self._isGroupHeader and self._catIdx == ci and not gn)
                    or self._holdsSel
                if not isSel then self._bg:SetColorTexture(1, 1, 1, 0.06) end
                local tip = self._tip
                if BP()[win.prefs.sidebarCollapsed] then
                    local name = (self._catName or "?") .. (self._catCount and (" (" .. self._catCount .. ")") or "")
                    tip = tip and (name .. "\n" .. tip) or name
                end
                if tip and EUI.ShowWidgetTooltip then EUI.ShowWidgetTooltip(self, tip) end
            end)
            btn:SetScript("OnLeave", function(self)
                local ci, gn = RowSelection(win)
                local isSel = (self._isGroupHeader and self._groupName == gn)
                    or (not self._isGroupHeader and self._catIdx == ci and not gn)
                    or self._holdsSel
                if not isSel then self._bg:SetColorTexture(1, 1, 1, 0) end
                EUI.HideWidgetTooltip()
            end)
            btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            btn:SetScript("OnClick", function(self, button)
                if self._off then return end
                if button == "RightButton" then
                    local idx = self._catIdx
                    if idx > 0 then
                        ShowCategoryContextMenu(self, idx, self._isGroupHeader, self._isGroupMember, win)
                    elseif idx >= -2 and win.ViewsMenu then
                        -- All Items, OneBag, MultiBag (not the offline Bank or another addon's view)
                        MenuUtil.CreateContextMenu(self, win.ViewsMenu)
                    elseif win.RowMenu then
                        -- the window's own rows (the bank's tabs: their settings)
                        win.RowMenu(self, idx)
                    end
                    return
                end
                -- Pinned Items pins the held item, as the pin "+" cell and Compact's
                -- Pinned zone do (an empty cursor falls through to the view)
                if self._isPinned and ns.PinCursorItem() then return end
                -- Drag-to-sidebar: if the cursor holds an item, assign it to this
                -- category; a group's header files it in the group's first member
                -- that is on
                if self._catIdx and self._catIdx > 0 then
                    local cursorType, cursorItemID = GetCursorInfo()
                    if cursorType == "item" and cursorItemID then
                        local target = self._catIdx
                        if self._isGroupHeader and self._groupName then
                            target = EUI_CategoryManager:FirstOnMember(self._groupName, BP().bagDisabledCategories)
                        end
                        if target and EUI_CategoryManager:CanAssignToCategory(target) then
                            local cats = EUI_CategoryManager:GetCategories()
                            local cat = cats[target]
                            if cat then
                                EUI_CategoryManager:AssignItem(cursorItemID, cat._defaultName)
                                ClearCursor()
                                ns.RepaintShared()
                                return
                            end
                        end
                    end
                end
                if self._didDrag then self._didDrag = false; return end
                if self._isGroupHeader and self._groupName then
                    win.SetSelection(0, self._groupName)
                else
                    win.SetSelection(self._catIdx, nil)
                end
                if win._scrollFrame then win._scrollFrame:SetVerticalScroll(0) end
                win:RefreshInventory()
            end)
            btn:SetScript("OnMouseDown", function(self, button)
                if button ~= "LeftButton" then return end
                -- Equip-set cats and Junk: ReorderCategory rejects them; don't start the drag either
                if self._catIdx <= 0 or self._noMove or self._isEquipSet then return end
                local dragCat = EUI_CategoryManager:GetCategories()[self._catIdx]
                if dragCat and dragCat.isJunk then return end
                self._didDrag = false
                local _, startY = GetCursorPosition()
                self._dragStartY = startY
                self._dragPending = true
                SW = win  -- the drag's window
                _sidebarDragDetect._btn = self
                _sidebarDragDetect:Show()
            end)
            btn:SetScript("OnMouseUp", function(self, button)
                if button ~= "LeftButton" then return end
                self._dragPending = false
                _sidebarDragDetect:Hide()
                if self._didDrag then StopSidebarDrag() end
            end)


            sidebarBtns[i] = btn
        end
    end

    for i = #displayList + 1, #sidebarBtns do sidebarBtns[i]:Hide() end

    local sidebarChild = win._sidebarChild

    -- Separator line between All Items/OneBag and categories
    if not sidebar._catDivider then
        local PP = EUI and EUI.PP
        local px = (PP and PP.mult) or 1
        local div = (sidebarChild or sidebar):CreateTexture(nil, "ARTWORK")
        div:SetHeight(px)
        div:SetColorTexture(0.2, 0.2, 0.2, 1)
        sidebar._catDivider = div
    end

    -- Position and populate (buttons go in the scroll child)
    if sidebarChild then sidebarChild:SetWidth(sidebarW) end
    local y = 0
    local ar, ag, ab = GetAccentRGB()
    local INDENT = SIDEBAR_INDENT
    -- placed below under the top block's last row; hidden when nothing follows it
    sidebar._catDivider:Hide()

    -- the open category, whose collapsed group's header shows it selected
    local openCat = not selectedGroupName and selectedCategoryIndex > 0
        and EUI_CategoryManager:GetCategories()[selectedCategoryIndex]
    for i, entry in ipairs(displayList) do
        local btn = sidebarBtns[i]
        local isSelected
        if entry.isGroupHeader then
            isSelected = (entry.groupName == selectedGroupName)
                or (entry.isCollapsed and openCat and openCat.groupName == entry.groupName) or false
        else
            isSelected = (not selectedGroupName and entry.catIdx == selectedCategoryIndex)
        end

        btn._catIdx = entry.catIdx
        btn._catName = entry.name
        btn._catIcon = entry.icon
        btn._catIsAtlas = entry.isAtlas
        btn._catCount = entry.count
        btn._isGroupHeader = entry.isGroupHeader or false
        btn._isGroupMember = entry.isGroupMember or false
        btn._groupName = entry.groupName
        btn._noMove = entry.noMove or false
        btn._isEquipSet = entry.isEquipSet or false
        btn._isPinned = entry.isPinned or false
        btn._holdsSel = entry.isGroupHeader and isSelected and entry.groupName ~= selectedGroupName
        -- a window's own row may have a hover text (tip), a count in the accent
        -- color (hot), and may stand there gray, not to be picked (off)
        btn._tip = entry.tip
        btn._off = entry.off or false

        btn:SetParent(sidebarChild or sidebar)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", sidebarChild or sidebar, "TOPLEFT", 0, y)
        btn:SetWidth(sidebarW)

        -- entry.indent: true = 1 level (legacy group members), or a number of levels
        local indentLv = (entry.indent == true and 1) or entry.indent or 0
        local leftPad = (indentLv ~= 0 and not collapsed) and (8 + INDENT * indentLv) or 8
        ns.AnchorBagSidebarIcon(btn._icon, collapsed, leftPad)
        if entry.isAtlas then
            btn._icon:SetAtlas(entry.icon)
            btn._icon:SetTexCoord(0, 1, 0, 1)
        else
            -- Through the client icon map: a default the Forever client
            -- cannot draw takes its vanilla-era stand-in there.
            btn._icon:SetTexture(EllesmereUI.ClientIcon(entry.icon))
            btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        btn._icon:SetAlpha(isSelected and 1 or entry.off and 0.3 or 0.75)
        -- Smaller icon for indented members
        if entry.indent then
            btn._icon:SetSize(SIDEBAR_ICON_SIZE - 2, SIDEBAR_ICON_SIZE - 2)
        else
            btn._icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
        end

        if collapsed then
            btn._label:Hide()
            btn._count:Hide()
        else
            btn._label:Show()
            btn._label:SetText(entry.name)
            local cr, cg, cb
            if entry.isGroupHeader then
                cr, cg, cb = ns.CategoryColor("group:" .. entry.groupName)
            elseif entry.catIdx and entry.catIdx > 0 then
                local c = EUI_CategoryManager:GetCategories()[entry.catIdx]
                cr, cg, cb = ns.CategoryColor(c and c._defaultName)
            end
            btn._label:SetTextColor(cr or 1, cg or 1, cb or 1, isSelected and 1 or entry.off and 0.35 or 0.75)

            btn._count:Show()
            btn._count:SetText(entry.count and tostring(entry.count) or "")
            if entry.hot then btn._count:SetTextColor(ar, ag, ab)
            elseif btn._hot then btn._count:SetTextColor(0.5, 0.5, 0.5) end
            btn._hot = entry.hot
        end
        local showExpand = entry.isCollapsed and not collapsed
        if showExpand and not btn._expand then
            btn._expand = ns.SidebarArrowButton(btn, EllesmereUI.L("Expand Group"))
            btn._expand._icon:SetRotation(math.pi)
            btn._expand:SetPoint("RIGHT", btn, "RIGHT", -30, 0)
            btn._expand:SetScript("OnClick", function(self)
                local g = self:GetParent()._groupName
                if g then ns.SetGroupCollapsed(g, false) end
            end)
        end
        if btn._expand then btn._expand:SetShown(showExpand) end
        btn._label:SetPoint("RIGHT", btn, "RIGHT", showExpand and -46 or -30, 0)

        if isSelected then
            btn._indicator:SetColorTexture(ar, ag, ab, 1)
            btn._indicator:Show()
            btn._bg:SetColorTexture(ar, ag, ab, 0.1)
        else
            btn._indicator:Hide()
            btn._bg:SetColorTexture(1, 1, 1, 0)
        end

        btn:Show()
        y = y - SIDEBAR_BTN_H - SIDEBAR_PAD

        -- Divider under the top block, however many of its rows show
        local nextEntry = displayList[i + 1]
        if entry.top and nextEntry and not nextEntry.top then
            y = y - 4  -- spacing above line
            local div = sidebar._catDivider
            div:SetParent(sidebarChild or sidebar)
            div:ClearAllPoints()
            local inset = math.floor(sidebarW * 0.08)
            div:SetPoint("TOPLEFT", sidebarChild or sidebar, "TOPLEFT", inset, y)
            div:SetPoint("TOPRIGHT", sidebarChild or sidebar, "TOPRIGHT", -inset, y)
            div:Show()
            y = y - (div:GetHeight() or 1) - 4  -- spacing below line
        end
    end

    -- "+Add Category" button at the bottom of the sidebar
    local hideAddCat = BP().bagHideAddCategory
    if not collapsed and not hideAddCat then
        if not sidebar._addCatBtn then
            local btn = CreateFrame("Button", nil, sidebarChild or sidebar)
            btn:SetHeight(SIDEBAR_BTN_H)
            btn._bg = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
            btn._bg:SetAllPoints()
            btn._bg:SetColorTexture(1, 1, 1, 0)
            btn._icon = btn:CreateTexture(nil, "ARTWORK")
            btn._icon:SetSize(SIDEBAR_ICON_SIZE, SIDEBAR_ICON_SIZE)
            btn._icon:SetPoint("LEFT", btn, "LEFT", 8, 0)
            btn._icon:SetTexture(134400)
            btn._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn._icon:SetAlpha(0.5)
            btn._label = btn:CreateFontString(nil, "OVERLAY")
            SetBagFont(btn._label, 11)
            btn._label:SetJustifyH("LEFT")
            btn._label:SetWordWrap(false)
            btn._label:SetPoint("LEFT", btn._icon, "RIGHT", 6, 0)
            btn._label:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
            btn._label:SetText(EllesmereUI.L("Add Category"))
            btn._label:SetTextColor(1, 1, 1, 0.4)
            btn:SetScript("OnEnter", function(self)
                self._bg:SetColorTexture(1, 1, 1, 0.06)
                self._label:SetTextColor(1, 1, 1, 0.8)
                self._icon:SetAlpha(0.8)
            end)
            btn:SetScript("OnLeave", function(self)
                self._bg:SetColorTexture(1, 1, 1, 0)
                self._label:SetTextColor(1, 1, 1, 0.4)
                self._icon:SetAlpha(0.5)
            end)
            btn:SetScript("OnClick", function(self) ns.ToggleNewCategoryPopup(win, self) end)
            sidebar._addCatBtn = btn
        end
        local addBtn = sidebar._addCatBtn
        addBtn:SetParent(sidebarChild or sidebar)
        addBtn:ClearAllPoints()
        addBtn:SetPoint("TOPLEFT", sidebarChild or sidebar, "TOPLEFT", 0, y - 4)
        addBtn:SetWidth(sidebarW)
        addBtn:Show()
        y = y - SIDEBAR_BTN_H - 4
    elseif sidebar._addCatBtn then
        sidebar._addCatBtn:Hide()
    end

    if sidebarChild then
        sidebarChild:SetHeight(math.abs(y) + 4)
    end

    -- The one-time "categories can be dragged" tip follows its category row
    if not EllesmereUIDB.bagCategoryTipSeen then ns.ShowCategoryTip() end
end

I.BuildSidebarButtons, I.CreateSidebar = BuildSidebarButtons, CreateSidebar
I.GetSidebarWidth = GetSidebarWidth
I.broken = false
