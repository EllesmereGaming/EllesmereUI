if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Shared.lua
--
--  The pieces the bank shares through ns (inset border, item button skin,
--  sidebar header, grid scrollbar), controller support and the stack
--  splitter.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local GetItemInfoInstant = C_Item.GetItemInfoInstant
local EUI = EllesmereUI

local BP, GetFont, SetBagFont = I.BP, I.GetFont, I.SetBagFont
local GetItemMergeKey, MergedStacks = I.GetItemMergeKey, I.MergedStacks

-------------------------------------------------------------------------------
--  Debounced window refresh
-------------------------------------------------------------------------------
-- A refresh runs 0.1 s after the first event. When events kept landing during
-- that window a burst is under way, so the NEXT windows re-arm on the trailing
-- edge instead (at most four 0.1 s deferrals): a loot, vendor or sort burst that
-- fires every few frames repaints about twice a second and once more after it
-- settles, instead of ten times a second. An isolated event is untouched.
-- Returns the function that asks for one, and one telling whether one is due
function ns.RefreshTimer(run)
    local pending, again, defers, burst = false, false, 0, false
    local function Fire()
        if burst and again and defers < 4 then
            again, defers = false, defers + 1
            C_Timer.After(0.1, Fire)
            return
        end
        burst = again
        -- before the run: an error in it must not leave the timer waiting for good
        pending, again, defers = false, false, 0
        run()
    end
    return function()
        if pending then again = true; return end
        pending, again, defers = true, false, 0
        C_Timer.After(0.1, Fire)
    end, function() return pending end
end

-------------------------------------------------------------------------------
--  Inset border helper (1 physical pixel inside frame edge)
-------------------------------------------------------------------------------
local FV_SLOT_FRAME = "Interface\\Buttons\\UI-Quickslot2"
local FV_QUALITY_FRAME = "Interface\\Common\\WhiteIconFrame"

local function CreateInsetBorder(btn, isSlot, icon)
    if isSlot and ns.BagsForever() then
        local frame = btn:CreateTexture(nil, "OVERLAY")
        frame:SetAllPoints(btn)
        frame:SetTexture(FV_SLOT_FRAME)
        -- The visible 37x37 area of the stock 64x64 rim, centered one unit down.
        frame:SetTexCoord(13.5 / 64, 50.5 / 64, 12.5 / 64, 49.5 / 64)
        local mask = btn.Mask
        if not mask then
            mask = btn:CreateMaskTexture()
            mask:SetAllPoints(btn)
            mask:SetTexture("Interface\\Common\\common-iconmask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        end
        frame:AddMaskTexture(mask)
        if icon then
            icon:AddMaskTexture(mask)
            btn._fvIconMask = mask
        elseif btn.icon then
            btn.icon:AddMaskTexture(mask)
        end
        btn._fvSlotBorder = frame
        return
    end
    local PP = EUI and EUI.PP
    local px = (PP and PP.mult) or 1
    local WHITE = "Interface\\Buttons\\WHITE8X8"
    local t = btn:CreateTexture(nil, "OVERLAY", nil, 2); t:SetTexture(WHITE)
    t:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    t:SetHeight(px)
    local b = btn:CreateTexture(nil, "OVERLAY", nil, 2); b:SetTexture(WHITE)
    b:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    b:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    b:SetHeight(px)
    local l = btn:CreateTexture(nil, "OVERLAY", nil, 2); l:SetTexture(WHITE)
    l:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    l:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    l:SetWidth(px)
    local r = btn:CreateTexture(nil, "OVERLAY", nil, 2); r:SetTexture(WHITE)
    r:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    r:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    r:SetWidth(px)
    btn._brdT, btn._brdB, btn._brdL, btn._brdR = t, b, l, r
end

local function SetInsetBorderColor(btn, cr, cg, cb, ca)
    local frame = btn._fvSlotBorder
    if frame then
        frame.r, frame.g, frame.b, frame.a = cr, cg, cb, ca
        local color = ca > 0 and (cr ~= cg or cg ~= cb or cr > 0.25)
        local shade = not color and cr < 0.25 and cr or 1
        frame:SetVertexColor(shade, shade, shade, ca)
        local glow = btn._fvQualityBorder
        if color and not glow then
            glow = btn:CreateTexture(nil, "OVERLAY", nil, 1)
            glow:SetAllPoints(btn)
            glow:SetTexture(FV_QUALITY_FRAME)
            btn._fvQualityBorder = glow
        end
        if glow then
            glow:SetShown(color)
            if color then glow:SetVertexColor(cr, cg, cb, ca) end
        end
    elseif btn._brdT then
        local top = btn._brdT
        -- GetVertexColor does not return a SetColorTexture color
        top.r, top.g, top.b, top.a = cr, cg, cb, ca
        top:SetColorTexture(cr, cg, cb, ca)
        btn._brdB:SetColorTexture(cr, cg, cb, ca)
        btn._brdL:SetColorTexture(cr, cg, cb, ca)
        btn._brdR:SetColorTexture(cr, cg, cb, ca)
    end
end

local function GetInsetBorderStyle(btn)
    local frame = btn._fvSlotBorder
    if frame then return frame.r, frame.g, frame.b, frame.a end
    local top = btn._brdT
    if not top then return end
    return top.r, top.g, top.b, top.a, top:GetHeight()
end

-- Border thickness in px (1 normally, 2 for quest items); must be re-applied per render because item buttons are pooled.
local function SetInsetBorderThickness(btn, px)
    if btn._brdT then
        btn._brdT:SetHeight(px)
        btn._brdB:SetHeight(px)
        btn._brdL:SetWidth(px)
        btn._brdR:SetWidth(px)
    end
end

-------------------------------------------------------------------------------
--  Shared with the bank (EllesmereUIBags_Bank.lua loads after this file) via ns
-------------------------------------------------------------------------------
ns.CreateInsetBorder = CreateInsetBorder
ns.SetBagFont = SetBagFont
ns.SetInsetBorderColor = SetInsetBorderColor

function ns.GetSlotQuestFlags(bag, slot)
    local info = C_Container.GetContainerItemQuestInfo(bag, slot)
    if info and (info.isQuestItem or info.questID) then
        return true, info.questID and not info.isActive or nil
    end
end

function ns.SetForeverSlotQuestBorder(btn, isQuest, isStarter)
    local border = btn._fvQuestBorder
    if isQuest then
        if not border then
            border = btn:CreateTexture(nil, "OVERLAY", nil, 2)
            border:SetPoint("TOPLEFT", btn, "TOPLEFT")
            border:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, -1)
            btn._fvQuestBorder = border
        end
        local asset = isStarter and TEXTURE_ITEM_QUEST_BANG or TEXTURE_ITEM_QUEST_BORDER
        if border._asset ~= asset then
            border._asset = asset
            border:SetTexture(asset)
        end
        border:Show()
    elseif border then
        border:Hide()
    end
end

-- Item buttons (ContainerFrameItemButtonTemplate) carry frameLevel="10" in
-- Blizzard's XML, a fixed level that never follows their window: under a window
-- raised past it (High starts at 100) the window takes the clicks. So each one
-- sits at its window's level + 9: the template's own 10 over a window at level 1,
-- under Compact's drop zones (window + 22). The text overlay (+3, above the
-- cooldown swipe) and the warbank dim (+6) are fixed levels too and move with it.
local function PinItemButtonLevel(btn, level)
    btn:SetFrameLevel(level)
    if btn._textOverlay then btn._textOverlay:SetFrameLevel(level + 3) end
    if btn._warbankDim then btn._warbankDim:SetFrameLevel(level + 6) end
end

-------------------------------------------------------------------------------
--  Window spot (bags and bank)
--  Anchor to Corner (the Window Scale cog; bagAnchorCorner, on unless turned
--  off): a window holds a screen corner, so when it grows or shrinks with its
--  contents it keeps its margin to that corner's two edges (a window parked
--  bottom-right grows up and left). The corner is the one nearest the window's
--  center, or the one Bags Corner / Bank Corner names for it wherever it stands
--  (the same cog; bagCornerPoint / bankCornerPoint, unset = nearest). Such a
--  spot is saved as { point, relativePoint, x, y, corner = true or the corner
--  named }. Off: a drag or the grip pins the window by its top-left corner.
-------------------------------------------------------------------------------
local CORNER_KEY = { bagsPosition = "bagCornerPoint", bankPosition = "bankCornerPoint" }

function ns.WindowCornerOn()
    return BP().bagAnchorCorner ~= false
end

-- The corner mark a spot saved now for key's window carries (nil with the
-- switch off)
local function CornerMark(key)
    if not ns.WindowCornerOn() then return nil end
    return BP()[CORNER_KEY[key]] or true
end

-- corner: the corner to hold, nil for the nearest
function ns.AnchorWindowToCorner(frame, corner)
    local left, right = frame:GetLeft(), frame:GetRight()
    local top, bottom = frame:GetTop(), frame:GetBottom()
    if not (left and right and top and bottom) then return nil end
    -- Offsets are in the window's own scale (the bag scale option)
    local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local screenW, screenH = UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
    local isRight, isTop
    if corner then
        isRight, isTop = corner:find("RIGHT", 1, true) ~= nil, corner:find("TOP", 1, true) ~= nil
    else
        isRight, isTop = left + right > screenW, top + bottom > screenH
    end
    local PP = EUI.PP
    local x = PP.Snap(isRight and right - screenW or left)
    local y = PP.Snap(isTop and top - screenH or bottom)
    local point = (isTop and "TOP" or "BOTTOM") .. (isRight and "RIGHT" or "LEFT")
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, point, x, y)
    return { point = point, relativePoint = point, x = x, y = y, corner = corner or true }
end

-- Save a spot measured in the window's own scale as BP()[key]: every spot the
-- player sets goes through here. A saved spot is in the Window Scale setting's:
-- a window that still has another profile's (switched to in combat or during the
-- drag, an open bank) would open at the wrong place from it.
function ns.StoreSpot(frame, key, pos)
    local r = frame:GetScale() / (BP().bagScale or 1)
    if math.abs(r - 1) > 0.001 then pos.x, pos.y = pos.x * r, pos.y * r end
    BP()[key] = pos
end

-- Anchor the window to its corner (the one named for it, or the nearest) and
-- save that as BP()[key]
function ns.SaveWindowCorner(frame, key)
    local pos = ns.AnchorWindowToCorner(frame, BP()[CORNER_KEY[key]])
    if pos then ns.StoreSpot(frame, key, pos) end
end

-- Pin the window by its top-left corner where it stands and save that as BP()[key]
function ns.SaveWindowTopLeft(frame, key)
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then return end
    local PP = EUI.PP
    left, top = PP.Snap(left), PP.Snap(top)
    ns.StoreSpot(frame, key, { point = "TOPLEFT", relativePoint = "BOTTOMLEFT", x = left, y = top })
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

-- Save the spot a drag left the window at, in the form the switch asks for
function ns.SaveWindowPos(frame, key)
    if ns.WindowCornerOn() then
        ns.SaveWindowCorner(frame, key)
    else
        ns.SaveWindowTopLeft(frame, key)
    end
end

-- Call when the window shows: a spot saved in another form (the switch was
-- flipped or another corner named since) is saved again where the window
-- stands, a frame later so the open's refresh has sized it. A default spot
-- never saved stands until a corner is named. Never in combat: a later open
-- does it.
function ns.SettleWindowPos(frame, key)
    local pos = BP()[key]
    local mark = CornerMark(key)
    if (pos and pos.corner or nil) == mark or (not pos and mark == true) then return end
    C_Timer.After(0, function()
        if BP()[key] ~= pos or not frame:IsShown() or InCombatLockdown() then return end
        if (pos and pos.corner or nil) ~= CornerMark(key) then ns.SaveWindowPos(frame, key) end
    end)
end

-- The switch was flipped or another corner named: an open window takes the new
-- form on the next frame, a closed one at its next open.
function ns.WindowCornerChanged()
    local bank = _G.EUI_BankFrame
    if EUI_Bags:IsShown() then ns.SettleWindowPos(EUI_Bags, "bagsPosition") end
    if bank and bank:IsShown() then ns.SettleWindowPos(bank, "bankPosition") end
end

-- background color/opacity for bags and bank: the texture fades with the
-- opacity, the tint on top takes the color, or its Gradient (bagBgGradientEnabled
-- / Dir / Color, off by default) from that color to the Gradient color
function ns.ApplyWindowBackground(bg, overlay)
    if not (bg and overlay) then return end
    local p = BP()
    local o = (p.bagBgOpacity or 100) / 100
    local c = p.bagBgColor
    bg:SetAlpha(o)
    local r, g, b, a = c and c.r or 0, c and c.g or 0, c and c.b or 0, c and c.a or 0.25
    if p.bagBgGradientEnabled then
        local gc = p.bagBgGradientColor
        EUI.Gradient.Solid(overlay, p.bagBgGradientDir or "HORIZONTAL", r, g, b, a,
            gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, gc and gc.a or a)
    else
        EUI.Gradient.Solid(overlay, nil, r, g, b, a)
    end
    overlay:SetAlpha(o)
end

local slotBackgroundAtlases
function ns.SetSlotBackgroundTexture(tex, interactive)
    if ns.BagsForever() then
        if not slotBackgroundAtlases then slotBackgroundAtlases = {} end
        local atlas = interactive and "bags-item-slot64" or "bags-item-slot-blank"
        local exists = slotBackgroundAtlases[atlas]
        if exists == nil then
            exists = C_Texture.GetAtlasInfo(atlas) ~= nil
            slotBackgroundAtlases[atlas] = exists
        end
        if exists then
            tex:SetAtlas(atlas)
            return
        end
    end
    tex:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\icon-bg.png")
end

-- A slot button's empty-slot backdrop, built once on its first call (every
-- slot kind: bags grid, bank, keyring, the offline views).
function ns.GetBagSlotBackground(btn)
    if not btn._emptyBg then
        btn._emptyBg = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
        btn._emptyBg:SetAllPoints()
        ns.SetSlotBackgroundTexture(btn._emptyBg, true)
    end
    return btn._emptyBg
end

-- Tint over an empty slot's backdrop. Keep painted regions weakly so a
-- color change can retint them without a relayout.
local slotBgs = setmetatable({}, { __mode = "k" })
function ns.PaintSlotBackground(tex, alpha)
    tex._slotBgAlpha = alpha
    slotBgs[tex] = true
    local c = BP().bagSlotBgColor
    if c then
        tex:SetVertexColor(c.r, c.g, c.b)
        tex:SetAlpha(alpha * (c.a or 1))
    else
        tex:SetVertexColor(1, 1, 1)
        tex:SetAlpha(alpha)
    end
end

-- the slot background picker: just the shown ones (hidden ones get painted when they show)
function ns.RetintSlotBackgrounds()
    for tex in pairs(slotBgs) do
        if tex:IsVisible() then ns.PaintSlotBackground(tex, tex._slotBgAlpha) end
    end
end

function ns.PinItemButton(btn, window)
    PinItemButtonLevel(btn, window:GetFrameLevel() + 9)
end

-- Re-pins a pool after its window's level moved (a strata change, a raise), once
-- per level: window[memoKey] holds the level the pool was last pinned at. Nothing
-- else moves these buttons, and new ones are pinned at creation from the live level.
function ns.PinItemPool(pool, window, memoKey)
    local level = window:GetFrameLevel() + 9
    if window[memoKey] == level then return end
    window[memoKey] = level
    for _, btn in pairs(pool) do PinItemButtonLevel(btn, level) end
end

-- WoW Forever's item buttons round the icon and the pushed art with the
-- button's own Mask (retail's templates carry IconMask, stripped where the
-- slots are skinned). The bags draw both square.
local function DropMask(tex, m)
    if not tex then return end
    for i = tex:GetNumMaskTextures(), 1, -1 do
        if tex:GetMaskTexture(i) == m then tex:RemoveMaskTexture(m) end
    end
end
function ns.UnmaskItemButton(btn)
    local m = btn.Mask
    if not m then return end
    DropMask(btn.icon, m)
    DropMask(btn:GetPushedTexture(), m)
end

-- An item-level label's color by the Bags settings: the custom color, else the
-- upgrade track's, else the crafted track's, else the quality's. The bank's
-- slots and the offline bags and banks paint through it.
function ns.ItemLevelColor(link, quality)
    local p = BP()
    local color = p.itemlevelUseCustomColor and p.itemlevelCustomColor
    if not color and link and EUI.GetUpgradeTrack then
        local rank, trackColor = EUI.GetUpgradeTrack(link)
        color = rank and rank ~= "" and trackColor or EUI.GetCraftedTrackColor(link)
    end
    if color then return color.r, color.g, color.b end
    local r, g, b = C_Item.GetItemQualityColor(quality)
    return r, g, b
end

-- An item's icon on a slot. WoW Forever's SetItemButtonTexture resets the
-- icon's crop on every call (retail's keeps it), so the zoom goes back on.
function ns.SetSlotIcon(btn, texture)
    btn:SetItemButtonTexture(texture)
    local z = BP().bagItemIconZoom or 0.08
    btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
end

-- Recent Items "Show Picked-Up Amount": marker for the proxies RecentGainedItems
-- builds (_recentGained, with the carried amount in _recentCarried). Their
-- count reads "OLD+N" with "+N" in green, or "+N" alone.
-- full: the amount carried before the pickups, then "+N" in green through a
-- color escape; nil when nothing was carried before. short: "+N" uncolored.
function ns.RecentGainedText(n, carried)
    local short = "+" .. n
    local old = (carried or n) - n
    if old <= 0 then return nil, short end
    return old .. GREEN_FONT_COLOR:WrapTextInColorCode(short), short
end

-- Flat look for a ContainerFrameItemButtonTemplate slot, plus the text overlay
-- (above the cooldown swipe) with Count, ItemLevelText and BindTypeText.
-- Methods only: writing properties onto Blizzard template sub-objects taints.
-- opts: anchorIcon (re-anchor icon to the button), cooldownFont (restyle the
-- cooldown text), flatHighlight (bank: 8% white highlight, with highlight and
-- pushed textures looked up by template field first). Returns the overlay.
function ns.SkinItemButton(btn, opts)
    if btn.NewItemTexture then btn.NewItemTexture:Hide(); btn.NewItemTexture:SetAlpha(0) end
    if btn.BattlepayItemTexture then btn.BattlepayItemTexture:Hide(); btn.BattlepayItemTexture:SetAlpha(0) end
    if btn.flash then btn.flash:Hide(); btn.flash:SetAlpha(0) end
    if btn.newitemglowAnim then btn.newitemglowAnim:Stop() end

    ns.SizeSlot(btn)
    if btn.icon then
        local z = BP().bagItemIconZoom or 0.08
        btn.icon:SetTexCoord(z, 1 - z, z, 1 - z)
        if opts.anchorIcon then
            btn.icon:ClearAllPoints()
            btn.icon:SetAllPoints(btn)
        end
    end

    local ht, pt
    if opts.flatHighlight then
        ht = btn.HighlightTexture or btn:GetHighlightTexture()
        if ht then ht:SetTexture(nil); ht:SetColorTexture(1, 1, 1, 0.08) end
        pt = btn.PushedTexture or btn:GetPushedTexture()
    else
        ht = btn:GetHighlightTexture()
        pt = btn:GetPushedTexture()
    end
    if ht then ht:ClearAllPoints(); ht:SetAllPoints(btn) end
    if pt then
        pt:SetAtlas(nil)
        pt:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\highlight-3.png")
        pt:SetTexCoord(0, 1, 0, 1)
        pt:ClearAllPoints(); pt:SetAllPoints(btn)
        pt:SetVertexColor(0.973, 0.839, 0.604, 1)
    end

    if btn.NormalTexture then
        btn.NormalTexture:SetAlpha(0)
        -- 64 px in the template: on a small slot it hangs below the last row,
        -- and the scroll range counts it
        btn.NormalTexture:ClearAllPoints()
        btn.NormalTexture:SetAllPoints(btn)
    end
    if btn.IconBorder then btn.IconBorder:SetAlpha(0) end

    if btn.icon and btn.IconMask then
        btn.icon:RemoveMaskTexture(btn.IconMask)
        btn.IconMask:Hide()
        btn.IconMask:SetTexture(nil)
        btn.IconMask:ClearAllPoints()
        btn.IconMask:SetSize(0.001, 0.001)
    end
    ns.UnmaskItemButton(btn)

    if opts.cooldownFont and btn.Cooldown then
        local cdText = btn.Cooldown:GetRegions()
        if cdText and cdText.SetFont then
            EllesmereUI.ApplyIconTextFont(cdText, GetFont(), 11, "bags")
        end
    end

    CreateInsetBorder(btn, true)
    SetInsetBorderColor(btn, 0.25, 0.25, 0.25, 1)

    local textOverlay = CreateFrame("Frame", nil, btn)
    textOverlay:SetAllPoints()
    textOverlay:SetFrameLevel(btn:GetFrameLevel() + 3)
    btn._textOverlay = textOverlay

    local fontPath = GetFont()
    local outline = (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG"
    local countFS = btn.Count
    if countFS then
        countFS:SetParent(textOverlay)
        EllesmereUI.ApplyIconTextFont(countFS, fontPath, BP().bagCountFontSize or 11, "bags")
        countFS:ClearAllPoints()
        countFS:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    end

    -- Item level text (top-left, gear only)
    if not btn.ItemLevelText then
        btn.ItemLevelText = textOverlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.ItemLevelText:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        btn.ItemLevelText:SetTextColor(1, 1, 1, 1)
    end
    btn.ItemLevelText:SetFont(fontPath, BP().itemlevelFontSize or 12, outline)
    btn.ItemLevelText:SetText("")

    -- Bind Type text (bottom-left)
    if not btn.BindTypeText then
        btn.BindTypeText = textOverlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.BindTypeText:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 2)
        btn.BindTypeText:SetTextColor(1, 1, 1, 1)
    end
    btn.BindTypeText:SetFont(fontPath, BP().bagBindTypeFontSize or 11, outline)
    btn.BindTypeText:SetText("")
    return textOverlay
end

-- The sidebar's 12 px collapse / expand arrow (the caller anchors it and turns
-- its icon): 0.4 alpha, 0.9 on hover with its tooltip (a string, or a
-- function returning one).
do
    local function ArrowOnEnter(self)
        self._icon:SetAlpha(0.9)
        local tip = self._tip
        if type(tip) == "function" then tip = tip() end
        EUI.ShowWidgetTooltip(self, tip)
    end
    local function ArrowOnLeave(self)
        self._icon:SetAlpha(0.4)
        EUI.HideWidgetTooltip()
    end
    function ns.SidebarArrowButton(parent, tip)
        local btn = CreateFrame("Button", nil, parent)
        btn:SetSize(12, 12)
        btn._icon = btn:CreateTexture(nil, "OVERLAY")
        btn._icon:SetAllPoints()
        btn._icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-left.png")
        btn._icon:SetAlpha(0.4)
        btn._tip = tip
        btn:SetScript("OnEnter", ArrowOnEnter)
        btn:SetScript("OnLeave", ArrowOnLeave)
        return btn
    end
end

-- Sidebar header: label + collapse arrow for the profile flag dbKey. The
-- caller's OnClick flips the flag, then calls the returned UpdateArrow.
function ns.CreateSidebarHeader(sidebar, label, dbKey)
    local hdr = CreateFrame("Frame", nil, sidebar)
    hdr:SetHeight(24)
    hdr:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", sidebar, "TOPRIGHT", 0, 0)

    hdr._label = hdr:CreateFontString(nil, "OVERLAY")
    SetBagFont(hdr._label, 10)
    hdr._label:SetPoint("LEFT", hdr, "LEFT", 8, 0)
    hdr._label:SetText(label)
    hdr._label:SetTextColor(0.5, 0.5, 0.5)

    local collapseBtn = ns.SidebarArrowButton(hdr, function()
        return BP()[dbKey] and "Expand Sidebar" or "Collapse Sidebar"
    end)

    local function UpdateArrow()
        collapseBtn:ClearAllPoints()
        if BP()[dbKey] then
            collapseBtn._icon:SetRotation(math.pi)
            collapseBtn:SetPoint("CENTER", hdr, "CENTER", 0, 0)
        else
            collapseBtn._icon:SetRotation(0)
            collapseBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)
        end
    end
    UpdateArrow()
    return hdr, collapseBtn, UpdateArrow
end

local SCROLLBAR_W = 4   -- thumb width

-- Room a showing scrollbar takes at a window's right edge: the thumb and its inset.
function ns.ScrollbarRoom()
    return SCROLLBAR_W + (ns.BagsForever() and 7 or 1)
end

-- Sets a window's width: win._baseW, plus the scrollbar's room while its items
-- scroll. List rows keep that room in their Right Gap.
function ns.FitWindowWidth(win)
    local w = win._baseW
    if not w then return end  -- before its first refresh
    if not win.IsListMode() then
        local sf = ns.OfflineScroll and ns.OfflineScroll(win) or win._scrollFrame
        if sf:GetScrollChild():GetHeight() - sf:GetHeight() > 0.5 then w = w + ns.ScrollbarRoom() end
    end
    win:SetWidth(w)
end

-- Item-grid scrollbar: a 4px thumb in a 16px hit strip; the caller anchors the
-- returned track. Scrolls instantly, not smoothed (so not AttachSmoothScrollbar).
-- clamp: pull the scroll back into range on every update (content may have
-- shrunk). rawWheel: the wheel reads sf's scroll range directly rather than the
-- thumb metrics, which give up when the track is too short for a thumb.
local SCROLLBAR_HIT_W = 16  -- invisible hit area width
function ns.AttachGridScrollbar(host, sf, clamp, rawWheel)
    local SCROLL_STEP = 40  -- pixels per mouse wheel tick
    local THUMB_MIN_H = 20  -- minimum thumb height

    local track = CreateFrame("Button", nil, host)
    track:SetWidth(SCROLLBAR_HIT_W)
    track:SetFrameLevel(sf:GetFrameLevel() + 5)

    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetWidth(SCROLLBAR_W)
    trackBg:SetPoint("TOP", track, "TOP", 0, 0)
    trackBg:SetPoint("BOTTOM", track, "BOTTOM", 0, 0)
    trackBg:SetPoint("RIGHT", track, "RIGHT", 0, 0)
    trackBg:SetColorTexture(1, 1, 1, 0.06)

    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(SCROLLBAR_W)
    thumb:SetColorTexture(1, 1, 1, 0.25)
    thumb:Hide()

    local _isDragging = false
    local _dragStartY = 0
    local _dragStartPct = 0

    local function GetScrollMetrics()
        local scrollRange = sf:GetVerticalScrollRange()
        if not scrollRange or scrollRange <= 0 then return nil end
        local trackH = track:GetHeight()
        local ext = sf:GetHeight() / (sf:GetHeight() + scrollRange)
        local thumbH = math.max(THUMB_MIN_H, trackH * ext)
        local maxTravel = trackH - thumbH
        if maxTravel <= 0 then return nil end
        local pct = sf:GetVerticalScroll() / scrollRange
        return pct, thumbH, maxTravel, scrollRange
    end

    local function UpdateThumb()
        if clamp then
            local range = sf:GetVerticalScrollRange() or 0
            local cur = sf:GetVerticalScroll()
            if cur > range then sf:SetVerticalScroll(range) end
        end
        local pct, thumbH, maxTravel = GetScrollMetrics()
        -- Hidden, the hit strip would take clicks meant for the last column
        track:EnableMouse(pct ~= nil)
        if not pct then
            thumb:Hide()
            trackBg:Hide()
            return
        end
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -(pct * maxTravel))
        thumb:Show()
        trackBg:Show()
    end

    -- On the scroll frame and on host (items might not cover the full area)
    local function OnWheel(_, delta)
        local scrollRange
        if rawWheel then
            scrollRange = sf:GetVerticalScrollRange()
            if scrollRange and scrollRange <= 0 then scrollRange = nil end
        else
            scrollRange = select(4, GetScrollMetrics())
        end
        if not scrollRange then return end
        local cur = sf:GetVerticalScroll()
        local newVal = math.max(0, math.min(scrollRange, cur - delta * SCROLL_STEP))
        sf:SetVerticalScroll(newVal)
        UpdateThumb()
    end
    sf:SetScript("OnMouseWheel", OnWheel)
    host:EnableMouseWheel(true)
    host:SetScript("OnMouseWheel", OnWheel)

    -- Thumb dragging (dragUpdate must be declared before OnMouseDown uses it)
    local dragUpdate = CreateFrame("Frame")
    dragUpdate:Hide()
    dragUpdate:SetScript("OnUpdate", function(self)
        if not _isDragging then self:Hide(); return end
        if not IsMouseButtonDown("LeftButton") then
            _isDragging = false; self:Hide()
            thumb:SetColorTexture(1, 1, 1, 0.25)
            return
        end
        local pct, thumbH, maxTravel, scrollRange = GetScrollMetrics()
        if not pct then _isDragging = false; self:Hide(); return end
        local scale = track:GetEffectiveScale()
        local _, cy = GetCursorPosition()
        local deltaY = (_dragStartY - cy / scale)
        local deltaPct = deltaY / maxTravel
        local newPct = math.max(0, math.min(1, _dragStartPct + deltaPct))
        sf:SetVerticalScroll(newPct * scrollRange)
        UpdateThumb()
    end)

    track:RegisterForDrag("LeftButton")
    track:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local pct, thumbH, maxTravel, scrollRange = GetScrollMetrics()
        if not pct then return end

        local scale = track:GetEffectiveScale()
        local _, cy = GetCursorPosition()
        local trackTop = track:GetTop() * scale
        local cursorLocalY = (trackTop - cy) / scale

        -- Check if cursor is on the thumb
        local thumbTop = pct * maxTravel
        local thumbBot = thumbTop + thumbH
        if cursorLocalY >= thumbTop and cursorLocalY <= thumbBot then
            _isDragging = true
            _dragStartY = cy / scale
            _dragStartPct = pct
            dragUpdate:Show()
        else
            -- Click on track: jump to position
            local clickPct = math.max(0, math.min(1, (cursorLocalY - thumbH / 2) / maxTravel))
            sf:SetVerticalScroll(clickPct * scrollRange)
            UpdateThumb()
            _isDragging = true
            _dragStartY = cy / scale
            _dragStartPct = clickPct
            dragUpdate:Show()
        end
    end)

    track:SetScript("OnMouseUp", function()
        _isDragging = false
    end)

    track:SetScript("OnEnter", function() thumb:SetColorTexture(1, 1, 1, 0.4) end)
    track:SetScript("OnLeave", function()
        if not _isDragging then thumb:SetColorTexture(1, 1, 1, 0.25) end
    end)

    -- Controller cursor (a pad has no wheel): one-notch step buttons at the
    -- track ends, a visible track, a thumb that follows every scroll (the
    -- cursor scrolls the grid itself) and a track that is not a cursor stop
    -- (a press there would jump to the hidden pointer). The owner calls
    -- track.PadSync(on) at its show edge; nothing is built before a
    -- controller is in use.
    local padUp, padDown, padOn
    local function PadSteps()
        local show = padOn and trackBg:IsShown() or false
        padUp:SetShown(show)
        padDown:SetShown(show)
    end
    function track.PadSync(on)
        on = on and true or false
        if not padUp then
            if not on then return end
            padUp, padDown = ns.PadStepButtons(host, SCROLLBAR_HIT_W, function(delta) OnWheel(nil, delta) end)
            padUp:SetFrameLevel(track:GetFrameLevel() + 1)
            padDown:SetFrameLevel(track:GetFrameLevel() + 1)
            padUp:SetPoint("TOP", track, "TOP", 0, 0)
            padDown:SetPoint("BOTTOM", track, "BOTTOM", 0, 0)
            hooksecurefunc(trackBg, "Show", PadSteps)
            hooksecurefunc(trackBg, "Hide", PadSteps)
            sf:HookScript("OnVerticalScroll", function() UpdateThumb() end)
            EUI.PadHint(track, "nodeignore")
        end
        if on == padOn then return end
        padOn = on
        trackBg:SetColorTexture(1, 1, 1, on and 0.15 or 0.06)
        PadSteps()
    end
    return track, thumb, UpdateThumb
end

-------------------------------------------------------------------------------
--  Controller support (the bags and the bank). Everything here runs only on
--  an edge that already exists (a show, a click, a menu open) behind the
--  shared controller signal; mouse/keyboard players never build any of it.
-------------------------------------------------------------------------------
do
    local ARROW_UP   = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-up3.png"
    local ARROW_DOWN = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png"

    local function MakeStep(parent, size, icon, onClick)
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(size, size)
        local t = b:CreateTexture(nil, "OVERLAY")
        t:SetSize(size - 4, size - 4)
        t:SetPoint("CENTER", b, "CENTER", 0, 0)
        t:SetTexture(icon)
        b:SetAlpha(0.5)
        b:SetScript("OnEnter", function(self) self:SetAlpha(0.9) end)
        b:SetScript("OnLeave", function(self) self:SetAlpha(0.5) end)
        b:SetScript("OnClick", onClick)
        b:Hide()
        return b
    end

    -- Up/down step buttons for a wheel-only scroller: step(1) scrolls up one
    -- notch, step(-1) down. Created hidden; the caller anchors them.
    function ns.PadStepButtons(parent, size, step)
        return MakeStep(parent, size, ARROW_UP, function() step(1) end),
               MakeStep(parent, size, ARROW_DOWN, function() step(-1) end)
    end

    -- Sidebar step buttons (categories, bank tabs) in the sidebar header, left
    -- of the collapse arrow: shown while a controller is in use, the sidebar
    -- is expanded and its entries overflow. Each click runs the sidebar's own
    -- wheel handler once (one entry). Called at the window's show edge.
    local function SidebarStepsUpdate(st)
        local show = st.on and not BP()[st.key] and (st.child:GetHeight() - st.sf:GetHeight()) > 0.5
        st.up:SetShown(show)
        st.down:SetShown(show)
    end

    function ns.PadSidebarSync(hdr, sf, child, dbKey, on)
        if not (hdr and sf and child) then return end
        local st = hdr._padSteps
        if not st then
            if not on then return end
            local up, down = ns.PadStepButtons(hdr, 14, function(delta)
                local wheel = sf:GetScript("OnMouseWheel")
                if wheel then wheel(sf, delta) end
            end)
            down:SetPoint("RIGHT", hdr, "RIGHT", -22, 0)
            up:SetPoint("RIGHT", down, "LEFT", -2, 0)
            st = { up = up, down = down, sf = sf, child = child, key = dbKey }
            hdr._padSteps = st
            -- The rebuild sets the list height; the window can resize it too.
            local function Update() SidebarStepsUpdate(st) end
            hooksecurefunc(child, "SetHeight", Update)
            sf:HookScript("OnSizeChanged", Update)
        end
        st.on = on and true or false
        SidebarStepsUpdate(st)
    end

    -- Blizzard's bag frames live under a hidden parent. One that its own
    -- toggle opened keeps reporting shown after we close the bags ourselves,
    -- so the next Back press counts as "closed a bag" and does nothing else.
    -- Only frames that are shown but not visible (still under that parent)
    -- are touched, and no Blizzard OnHide runs for them.
    function ns.PadReleaseBlizzBags()
        local f = ContainerFrameCombinedBags
        if f and f:IsShown() and not f:IsVisible() then f:Hide() end
        for i = 1, 13 do
            f = _G["ContainerFrame" .. i]
            if f and f:IsShown() and not f:IsVisible() then f:Hide() end
        end
    end

    -- WoW Forever's Gamepad interface style navigates Blizzard's own bags and
    -- bank with the D-pad, so the takeover stands down for the session there.
    -- Decided once, at login; a later style switch asks for a reload, once.
    local standDown, styleAsked
    function ns.PadUIStandDown()
        if standDown == nil then standDown = EUI.PadGamepadUI() end
        return standDown
    end

    -- Says once per account that the bags stand down. A login with the setup wizard
    -- due or in combat leaves it to the next one (Print drops lines in some content).
    function ns.PadStandDownNotice()
        if EllesmereUI._setupWizardDue or InCombatLockdown() or EllesmereUIDB.bagPadNoticeShown then return end
        EllesmereUIDB.bagPadNoticeShown = true
        EllesmereUI.Print(EllesmereUI.L("|cff00ff00[EllesmereUI]|r Bags and Bank are off under the Gamepad interface style, so the D-pad can navigate Blizzard's own bags."))
    end

    function ns.PadStyleChanged()
        if styleAsked then return end
        -- No prompt while the first-run setup wizard is due or showing: it
        -- ends in a reload, which matches the bags to the style.
        if EllesmereUI._setupWizardDue then return end
        styleAsked = true
        -- The Gamepad style's D-pad cannot reach the popup, so chat says it too.
        -- A confirm, not RequestReload: this can run outside a click, which
        -- cannot reload; the popup's click can.
        EllesmereUI.PrintError(EllesmereUI.L("The interface style changed. Type /reload so the bags match it."))
        EUI:ShowConfirmPopup({
            title       = EllesmereUI.L("Reload Required"),
            message     = EllesmereUI.L("The interface style changed. Reload so the bags match it."),
            confirmText = EllesmereUI.L("Reload Now"),
            cancelText  = EllesmereUI.L("Later"),
            reload      = true,
        })
    end
end

-- Gold border for quest items (overrides the normal quality border).
local QUEST_BORDER_COLOR = { r = 1.0, g = 0.82, b = 0.0 }

-------------------------------------------------------------------------------
--  Stack splitter: replaces Blizzard's StackSplitFrame on our bag/bank slots
--  and on the guild bank's (opt-in) with a house dialog that adds Auto Split --
--  repeated splits into empty slots until the remainder is at most the chosen size.
-------------------------------------------------------------------------------
do
    local dialog
    local job          -- { bag, slot, itemID, size, targets, window, ops, pending, issuedAt, mergeKey }
    local StepJob

    -- Container and guild bank slots share the dialog and job; only the API differs.
    local containerOps = {
        ownerBag = function(owner) return owner:GetParent():GetID() end,
        info     = C_Container.GetContainerItemInfo,
        numSlots = C_Container.GetContainerNumSlots,
        -- Read at the call: the bank (AskRefundDrop) and Recent Items (EUI_Bags_Start.lua) hook it.
        split    = function(bag, slot, n) C_Container.SplitContainerItem(bag, slot, n) end,
        pickup   = C_Container.PickupContainerItem,
    }
    local guildOps = {
        ownerBag = function() return GetCurrentGuildBankTab() end,
        -- A tab that is no longer viewed reads as empty so a running job stops there.
        info = function(tab, slot)
            if tab ~= GetCurrentGuildBankTab() then return nil end
            local texture, count, locked = GetGuildBankItemInfo(tab, slot)
            if not texture then return nil end
            local link = GetGuildBankItemLink(tab, slot)
            return { stackCount = count, isLocked = locked, itemID = link and GetItemInfoInstant(link) or 0 }
        end,
        numSlots = function() return 98 end,
        split    = SplitGuildBankItem,
        pickup   = PickupGuildBankItem,
    }

    local function StopJob()
        local held = job and job.held
        job = nil
        if held then EUI_Bags.HoldNewItemPass(false) end
    end

    -- Keeps a split's piece out of its item's merged stack. Marked BEFORE the
    -- move, so the refresh it triggers already shows the piece.
    local function MarkApart(mergeKey, bag, slot)
        local marks = EUI_Bags._unmergedLinks
        if not marks then marks = {}; EUI_Bags._unmergedLinks = marks end
        local slots = marks[mergeKey]
        if not slots then slots = {}; marks[mergeKey] = slots end
        if slots ~= true then slots[bag * 1000 + slot] = true end
    end

    -- Polled on a short timer. The new stack's slot can still read empty for a
    -- moment after the source count has updated, so slots already used as a
    -- destination are skipped for the rest of the job.
    local function Later()
        local this = job
        C_Timer.After(0.05, function() if job == this then StepJob() end end)
    end

    -- A piece bigger than any one stack: the biggest (job.bag, job.slot) is
    -- filled from the others up to job.size, one move per server round trip.
    local function StepGather()
        local ops = job.ops
        local info = ops.info(job.bag, job.slot)
        if not info or info.itemID ~= job.itemID then StopJob(); return end
        if info.isLocked or (job.pending and info.stackCount ~= job.pending) then
            if GetTime() - job.issuedAt > 2 then ClearCursor(); StopJob() else Later() end
            return
        end
        job.pending = nil
        local need = job.size - info.stackCount
        if need <= 0 then StopJob(); return end
        -- the smallest stack that covers it, else the biggest
        local src, n
        for _, st in ipairs(job.sources) do
            local i = ops.info(st.bag, st.slot)
            if i and i.itemID == job.itemID and not i.isLocked then
                local c = i.stackCount
                if not src or (c >= need and (n < need or c < n)) or (n < need and c > n) then src, n = st, c end
            end
        end
        if not src then StopJob(); return end
        ClearCursor()
        if n > need then ops.split(src.bag, src.slot, need) else ops.pickup(src.bag, src.slot) end
        ops.pickup(job.bag, job.slot)
        job.pending = info.stackCount + math.min(n, need)
        job.issuedAt = GetTime()
        Later()
    end

    -- One split per server round trip: issue, wait for the source stack to
    -- settle at the expected count, repeat.
    StepJob = function()
        if not job then return end
        if not job.window:IsVisible() then StopJob(); return end
        if job.sources then return StepGather() end
        local ops = job.ops
        local info = ops.info(job.bag, job.slot)
        if not info or info.itemID ~= job.itemID then StopJob(); return end
        if info.isLocked or (job.pending and info.stackCount ~= job.pending) then
            if GetTime() - job.issuedAt > 2 then ClearCursor(); StopJob() else Later() end
            return
        end
        job.pending = nil
        if info.stackCount <= job.size then StopJob(); return end
        for _, bagID in ipairs(job.targets) do
            for s = 1, ops.numSlots(bagID) do
                local key = bagID * 1000 + s
                if not job.used[key] and not ops.info(bagID, s) then
                    job.used[key] = true
                    if job.mergeKey then MarkApart(job.mergeKey, bagID, s) end
                    ClearCursor()
                    ops.split(job.bag, job.slot, job.size)
                    ops.pickup(bagID, s)
                    -- Single placed split: one issue, no settle polling.
                    if job.once then StopJob(); return end
                    job.pending = info.stackCount - job.size
                    job.issuedAt = GetTime()
                    Later()
                    return
                end
            end
        end
        -- no room for the first piece: the game's own words
        if next(job.used) == nil then
            if job.window.SayFull then job.window:SayFull()
            elseif job.window == EUI_Bags or job.window == EUI_BagsReagent then EUI.PrintError(ERR_INV_FULL) end
        end
        StopJob()
    end

    -- once = a single split placed into the first empty target slot (the views
    -- that draw no empty slots have nowhere to drop a cursor stack).
    local function StartJob(bag, slot, itemID, size, targets, window, ops, once, mergeKey)
        job = { bag = bag, slot = slot, itemID = itemID, size = size, targets = targets, window = window,
                ops = ops, used = {}, issuedAt = GetTime(), once = once, mergeKey = mergeKey }
        StepJob()
    end

    -- A split of a merged stack takes the amount from all the stacks it shows:
    -- one that already holds it only comes apart, else a bigger one is split,
    -- else the biggest is filled up from the rest.
    local function SplitMerged(stacks, itemID, n, auto, window, ops, key)
        local exact, over, top
        for _, st in ipairs(stacks) do
            if not st.locked then
                if st.count == n then exact = exact or st end
                if st.count > n and (not over or st.count < over.count) then over = st end
                if not top or st.count > top.count then top = st end
            end
        end
        if not top then return end
        if over and (auto or not exact) then
            local from = auto and top or over
            StartJob(from.bag, from.slot, itemID, n, ns.SplitTargetBags(from.bag), window, ops, not auto, key)
            return
        end
        local piece = exact or top
        MarkApart(key, piece.bag, piece.slot)
        if exact then EUI_Bags:RefreshInventory(); return end
        local rest = {}
        for _, st in ipairs(stacks) do
            if st ~= piece then rest[#rest + 1] = st end
        end
        job = { bag = piece.bag, slot = piece.slot, itemID = itemID, size = n, sources = rest, window = window,
                ops = ops, issuedAt = GetTime(), held = true }
        -- moves between stacks are nothing new for Recent Items
        EUI_Bags.HoldNewItemPass(true)
        StepJob()
    end

    -- The most the dialog can split off: of a merged stack up to a full stack,
    -- always leaving one behind. Also the stacks it stands for, if any.
    local function SplitMax(d, info)
        local stacks, sum
        if d._placeOnce and d._window == EUI_Bags then stacks, sum = MergedStacks(d._bag, d._slot) end
        if not stacks then return info.stackCount end
        local full = C_Item.GetItemMaxStackSizeByID(info.itemID) or info.stackCount
        return math.max(math.min(sum - 1, full), 1), stacks
    end

    -- Closing the window a dialog or job belongs to ends it; other windows are unaffected.
    local function WindowHidden(win)
        if dialog and dialog._window == win then dialog:Hide() end
        if job and job.window == win then StopJob() end
        -- Closing the bags ends every session unmerge; the next open merges again.
        if win == EUI_Bags and EUI_Bags._unmergedLinks then wipe(EUI_Bags._unmergedLinks) end
    end

    -- Re-checks the slot the dialog was opened on after every repaint: pooled
    -- buttons get repurposed, and the count can change under us.
    local function Validate()
        if not dialog or not dialog:IsShown() then return end
        local owner = dialog._owner
        if not owner:IsVisible() or dialog._ops.ownerBag(owner) ~= dialog._bag or owner:GetID() ~= dialog._slot then
            dialog:Hide(); return
        end
        local info = dialog._ops.info(dialog._bag, dialog._slot)
        if not info or info.itemID ~= dialog._itemID or not info.stackCount or info.stackCount < 2 then
            dialog:Hide(); return
        end
        local top = SplitMax(dialog, info)
        if top ~= dialog._max then
            dialog:SetRange(1, top)
            dialog:SetValue(dialog:Current())
        end
    end

    local function MakeButton(parent, w, h, label, PP)
        local b = CreateFrame("Button", nil, parent)
        b:SetSize(w, h)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.15, 0.15, 0.15, 1)
        if PP and PP.CreateBorder then PP.CreateBorder(b, 0.25, 0.25, 0.25, 1) end
        local fs = b:CreateFontString(nil, "OVERLAY")
        SetBagFont(fs, 12)
        fs:SetPoint("CENTER", 0, 0)
        fs:SetTextColor(1, 1, 1, 0.9)
        fs:SetText(label)
        b:SetScript("OnEnter", function() bg:SetColorTexture(0.2, 0.2, 0.2, 1) end)
        b:SetScript("OnLeave", function() bg:SetColorTexture(0.15, 0.15, 0.15, 1) end)
        return b
    end

    local function DoSplit(auto)
        local d = dialog
        local bag, slot, n, ops = d._bag, d._slot, d:Current(), d._ops
        d:Hide()
        local info = ops.info(bag, slot)
        if not info or info.isLocked or info.itemID ~= d._itemID or not info.stackCount then return end
        local _, stacks = SplitMax(d, info)
        if stacks then
            local key = GetItemMergeKey(C_Container.GetContainerItemLink(bag, slot))
            SplitMerged(stacks, info.itemID, n, auto, d._window, ops, key)
            return
        end
        if n >= info.stackCount then return end
        -- Only the bags' own items merge (bank items never do here)
        local key
        if d._window == EUI_Bags or d._window == EUI_BagsReagent then
            key = GetItemMergeKey(C_Container.GetContainerItemLink(bag, slot))
        end
        if auto or d._placeOnce then
            StartJob(bag, slot, info.itemID, n, d._targets, d._window, ops, not auto, key)
        else
            -- the piece's slot is not known yet: every stack of the item stays apart
            if key then
                local set = EUI_Bags._unmergedLinks
                if not set then set = {}; EUI_Bags._unmergedLinks = set end
                set[key] = true
            end
            ClearCursor()
            ops.split(bag, slot, n)
        end
    end

    -- The splitter's own dark look on the shared quantity window
    -- (EllesmereUI.CreateQuantityDialog).
    local SKIN = {
        frame = function(d)
            local PP = EUI.PP
            local bg = d:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
            if PP and PP.CreateBorder then PP.CreateBorder(d, 0.2, 0.2, 0.2, 1) end
        end,
        font = SetBagFont,
        button = function(parent, w, h, label) return MakeButton(parent, w, h, label, EUI.PP) end,
        editBox = function(eb)
            local PP = EUI.PP
            eb:SetFont(GetFont(), 12, "")
            local ebBg = eb:CreateTexture(nil, "BACKGROUND")
            ebBg:SetAllPoints()
            ebBg:SetColorTexture(0.1, 0.1, 0.1, 1)
            if PP and PP.CreateBorder then PP.CreateBorder(eb, 0.15, 0.15, 0.15, 1) end
        end,
        close = function(close)
            close:SetSize(12, 12)
            close:SetPoint("TOPRIGHT", close:GetParent(), "TOPRIGHT", -9, -9)
            close.icon = close:CreateTexture(nil, "OVERLAY")
            close.icon:SetAllPoints()
            close.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
            close.icon:SetAlpha(0.7)
            close:SetScript("OnEnter", function() close.icon:SetAlpha(0.9) end)
            close:SetScript("OnLeave", function() close.icon:SetAlpha(0.7) end)
        end,
    }

    local function CreateDialog()
        local d = EUI.CreateQuantityDialog({
            name = "EUI_BagsStackSplitFrame", width = 206, height = 94,
            title = EllesmereUI.L("Split Stack"), editWidth = 56, maxLetters = 5,
            skin = SKIN,
            onEnter = function() DoSplit(IsAltKeyDown()) end,
            buttons = {
                { key = "split", label = EllesmereUI.L("Split"), width = 88, height = 24,
                  point = "BOTTOMLEFT", onClick = function() DoSplit(false) end, primary = true },
                { key = "auto", label = EllesmereUI.L("Auto Split"), width = 88, height = 24,
                  point = "BOTTOMRIGHT", onClick = function() DoSplit(true) end,
                  tooltip = EllesmereUI.L("Split this stack into empty slots repeatedly until only the chosen amount or less remains. Alt+Enter does the same.") },
            },
        })

        hooksecurefunc(EUI_Bags, "RefreshInventory", Validate)
        EUI_Bags:HookScript("OnHide", function() WindowHidden(EUI_Bags) end)
        hooksecurefunc(EUI_BagsReagent, "RefreshInventory", Validate)
        EUI_BagsReagent:HookScript("OnHide", function() WindowHidden(EUI_BagsReagent) end)
        local bankFrame = _G.EUI_BankFrame
        if bankFrame then
            hooksecurefunc(bankFrame, "RefreshInventory", Validate)
            bankFrame:HookScript("OnHide", function() WindowHidden(bankFrame) end)
        end
        return d
    end

    -- Runs from the slot PostClick hooks, after Blizzard's OnModifiedClick has
    -- opened StackSplitFrame on this button (its lock/count/cursor checks passed).
    -- targets: bagIDs Auto Split may fill, in order; window: closing it aborts a job.
    function EUI_Bags.ShowStackSplitter(owner, targets, window, ops)
        -- Always on in the bags' and the bank's All Items (0) and category (> 0)
        -- views: they draw no empty slots, so Blizzard's cursor split has nowhere to
        -- land and a plain Split places its stack instead. Everywhere else the
        -- Stack Splitter setting decides whether the dialog replaces the popup.
        -- A virtual view (EUI_CategoryManager:RegisterVirtualView) draws no empty slots
        -- either, nor does the bank's List display.
        local view = window.GetSelection and window.GetSelection()
        local placeOnce = view ~= nil and (view >= 0 or EUI_CategoryManager:GetViewByIndex(view) ~= nil
            or (window ~= EUI_Bags and window.IsListMode()))
        if not placeOnce and BP().bagStackSplitter ~= true then return end
        local maxStack = EUI.StackSplitFor(owner)
        if not maxStack then return end
        -- Its OnHide leaves .owner on the owner button and writes a flag onto
        -- it, which nothing reads on a click path.
        EUI.TakeStackSplit()
        ops = ops or containerOps
        local bag, slot = ops.ownerBag(owner), owner:GetID()
        local info = ops.info(bag, slot)
        if not info or not info.itemID then return end
        dialog = dialog or CreateDialog()
        StopJob()
        dialog._owner, dialog._bag, dialog._slot, dialog._itemID = owner, bag, slot, info.itemID
        dialog._targets, dialog._window, dialog._ops = targets, window, ops
        dialog._placeOnce = placeOnce
        local top, stacks = SplitMax(dialog, info)
        dialog:SetRange(1, stacks and top or maxStack)
        dialog:SetValue(1)
        dialog:Open(owner)
        dialog:FocusInput()
    end

    -- Blizzard's guild bank buttons open StackSplitFrame the same way ours do,
    -- so the same PostClick takeover applies. Auto Split stays on the viewed tab.
    local function HookGuildBank()
        local gb = GuildBankFrame
        if not gb or not gb.Columns then return end
        for _, column in ipairs(gb.Columns) do
            for _, b in ipairs(column.Buttons) do
                b:HookScript("PostClick", function(self)
                    EUI_Bags.ShowStackSplitter(self, { GetCurrentGuildBankTab() }, gb, guildOps)
                end)
            end
        end
        hooksecurefunc(gb, "Update", Validate)
        gb:HookScript("OnHide", function() WindowHidden(gb) end)
    end
    if EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_GuildBankUI", HookGuildBank)
    end
end

-- A bag window header icon (Protected Items, Lock Item Positions): art, size x
-- size, on a dark disc inside the bag slots' gold rim (bag-border), a round
-- medallion like the coin and the brush beside it. The rim is drawn 24 px, as
-- the coin is; its ring sits 1 px up and left of its art's center (a drop shadow
-- fills the bottom right), so the disc and the icon are centered on the ring,
-- not on the button. header: the bank window's (nil: the bags').
function ns.NewHeaderMedallion(art, size, header)
    local b = CreateFrame("Button", nil, header or EUI_Bags._bagsBtn:GetParent())
    b:SetSize(22, 22)
    b:SetAlpha(0.9)
    local disc = b:CreateTexture(nil, "BACKGROUND")
    disc:SetColorTexture(0.26, 0.23, 0.2)
    disc:SetSize(18, 18)
    disc:SetPoint("CENTER", -1, 1)
    local mask = b:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(disc)
    disc:AddMaskTexture(mask)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(art)
    b.icon:SetSize(size, size)
    b.icon:SetPoint("CENTER", -1, 1)
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetAtlas("bag-border")
    rim:SetSize(24, 24)
    rim:SetPoint("CENTER")
    return b
end

-- The click catcher of a header icon's mode (Protected Items, Lock Item
-- Positions): one plain button that goes over the hovered slot and takes its
-- left and right clicks. Built out of combat only (SetPassThroughButtons).
function ns.NewSlotCatcher(onEnter, onLeave, onClick)
    local c = CreateFrame("Button", nil, UIParent)
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- The slot's own middle-click (pin, unassign) never loses the item.
    c:SetPassThroughButtons("MiddleButton")
    -- Above the bag window: at the slot's own strata the slot keeps the mouse.
    c:SetFrameStrata("TOOLTIP")
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    c:SetScript("OnEnter", onEnter)
    c:SetScript("OnLeave", onLeave)
    c:SetScript("OnClick", onClick)
    c:Hide()
    return c
end

I.CreateInsetBorder, I.QUEST_BORDER_COLOR = CreateInsetBorder, QUEST_BORDER_COLOR
I.GetInsetBorderStyle = GetInsetBorderStyle
I.SCROLLBAR_HIT_W, I.SetInsetBorderColor = SCROLLBAR_HIT_W, SetInsetBorderColor
I.SetInsetBorderThickness = SetInsetBorderThickness
I.broken = false
