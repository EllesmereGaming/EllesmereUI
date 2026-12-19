if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Grid.lua
--  Grid and Compact bag displays (bagDisplayMode = "grid" / "compact"): the
--  secure item-slot factory, RenderButton, and the layout pass of
--  EUI_Bags:RefreshInventory. Compact hands the pass's groups to
--  EllesmereUIBags_Compact.lua instead of drawing them in grid rows.
--  Mode is latched per session (EUI_Bags.IsListMode / IsCompactMode): in
--  list mode nothing here is ever built.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local W, EUI_Bags, itemSlots, _catHeaders, _expSubHeaders, _emptyPads
ns._bagsInternals.OnSetWindow(function(v)
    W, EUI_Bags, itemSlots, _emptyPads = v, v.frame, v.pools.slots, v.pools.emptyPads
    _catHeaders, _expSubHeaders = v.pools.headers, v.pools.expHeaders
end)

local EUI = EllesmereUI
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end
local GetItemInfo = C_Item.GetItemInfo
local GetItemQualityColor = C_Item.GetItemQualityColor

local _itemDragFrame = ns.itemDragFrame
local QUEST_BORDER_COLOR = ns.QUEST_BORDER_COLOR
local QualityBorderColor = ns.QualityBorderColor
local BagsItemUnusable = ns.BagsItemUnusable
local GetFont = ns.GetFont

-- Equipment set name label, bottom-center; shared by bag and bank buttons.
-- Lazy FontString: built on the first name, cleared on nil (pooled buttons).
local function PaintSetName(btn, name)
    if not name then
        if btn.SetNameText then btn.SetNameText:SetText("") end
        return
    end
    if not btn.SetNameText then
        local overlay = btn._textOverlay or btn
        btn.SetNameText = overlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.SetNameText:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 2)
        btn.SetNameText:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
        btn.SetNameText:SetTextColor(1, 1, 1, 1)
        btn.SetNameText:SetJustifyH("CENTER")
        btn.SetNameText:SetWordWrap(false)
        btn.SetNameText:SetMaxLines(1)
        btn.SetNameText:SetFont(GetFont(), W:Cfg("bagSetNameFontSize") or 9, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
    end
    btn.SetNameText:SetText(name)
end
local GetCatTitleSize = ns.GetCatTitleSize
local SetBagFont = ns.SetBagFont
local CreateInsetBorder = ns.CreateInsetBorder
local SetInsetBorderColor = ns.SetInsetBorderColor
local SetInsetBorderThickness = ns.SetInsetBorderThickness
local SlotMiddleClick = ns.SlotMiddleClick
local UpdatePawnArrow = ns.UpdatePawnArrow
local IsItemPinned = ns.IsItemPinned
local PreCacheSortFields = ns.PreCacheSortFields
local VisualSortCompare = ns.VisualSortCompare
local RecentCompare = ns.RecentCompare
local MergeDuplicates = ns.MergeDuplicates
local REAGENT_BADGES = ns.BAG_REAGENT_BADGES
local RecentGainedItems = ns.RecentGainedItems
local ApplySavedOrder = ns.ApplySavedOrder
-- Junk Marker state, read once per RenderGridView pass for every RenderButton
local junkOn = false
-- Reagent Bag Icon state, read once per pass by ReadReagentBadge (badgeStyle nil = off)
local badgeStyle, badgeSize
-- Compact display state, read once per RenderGridView pass
local compactOn = false
local BuildExpansionBuckets = ns.BuildExpansionBuckets
local BuildSlotBuckets = ns.BuildSlotBuckets
-- Collect a physical bag section in container/slot order for live and saved views.
-- The sort and the filter pass are file-level, so a call builds only its list.
local function BySlot(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end
local function AppendSection(slots, source, bag)
    for _, item in ipairs(source) do
        if item.bag == bag then slots[#slots + 1] = item end
    end
end
local function BagSectionSlots(items, empties, bag)
    local slots = {}
    AppendSection(slots, items, bag)
    local used = #slots
    AppendSection(slots, empties, bag)
    table.sort(slots, BySlot)
    return slots, used
end

-- Section label for a bag ID (All Bags grid and list)
function ns.BagDisplayName(bag)
    if bag == 0 then return EllesmereUI.L("Backpack") end
    if bag == 5 then return EllesmereUI.L("Reagent Bag") end
    local invID = C_Container.ContainerIDToInventoryID(bag)
    local link = invID and GetInventoryItemLink("player", invID)
    return (link and GetItemInfo(link)) or EllesmereUI.Lf("Bag %d", bag)
end

local ArmorySlotGroupingEnabled = ns.ArmorySlotGroupingEnabled
local IsArmoryGearCategory = ns.IsArmoryGearCategory
local IsGearOnlyGroup = ns.IsGearOnlyGroup
local GetOrCreateCatHeader = ns.GetOrCreateCatHeader
local GetOrCreateExpSubHeader = ns.GetOrCreateExpSubHeader
local ShowRecentClearButton = ns.ShowRecentClearButton
local GetOrCreatePinOverlay = ns.GetOrCreatePinOverlay
local GetOrCreateAssignOverlay = ns.GetOrCreateAssignOverlay
local ResetAssignOverlays = ns.ResetAssignOverlays

-------------------------------------------------------------------------------
--  Slot Factory
-------------------------------------------------------------------------------
local function GetOrCreateSlot(idx)
    if itemSlots[idx] then return itemSlots[idx] end
    -- NEVER CreateFrame a secure ContainerFrameItemButtonTemplate in combat -- a button
    -- born in combat is tainted (UseContainerItem() -> ADDON_ACTION_FORBIDDEN in M+/Delves).
    -- Pre-warmed pool covers normal counts; past it, callers skip the slot until PLAYER_REGEN_ENABLED
    -- builds it (_poolShort).
    local display = not W.source:Live()
    if not display and InCombatLockdown() then EUI_Bags._poolShort = true; return nil end

    local slotParent = ns.CreateFrame("Frame", nil, EUI_Bags)
    ns.SizeSlot(slotParent)
    local btn = display and ns.NewDisplayButton(slotParent)
        or ns.CreateFrame("ItemButton", nil, slotParent, "ContainerFrameItemButtonTemplate")
    ns.PinItemButton(btn, EUI_Bags)
    btn:SetAllPoints(slotParent)
    if not display then
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn:RegisterForDrag("LeftButton")
        btn:HookScript("OnDragStart", ns.WinScript(function()
            _itemDragFrame:Show()
        end))

        -- Right-click deposit routing to the selected bank tab (see BankRoutePreClick)
        btn:HookScript("PreClick", ns.WinScript(ns.BankRoutePreClick))
        btn:HookScript("OnClick", ns.WinScript(ns.BankRouteOnClick))

        btn:HookScript("OnMouseUp", ns.WinScript(SlotMiddleClick))

        -- Shift-click on a stack: the split dialog in views with no empty slots; Stack Splitter adds the rest
        btn:HookScript("PostClick", ns.WinScript(function(self)
            EUI_Bags.ShowStackSplitter(self, ns.WinSplitTargets(self:GetParent():GetID()), EUI_Bags)
        end))
    end

    local textOverlay = ns.SkinItemButton(btn)
    local countSize = W:Cfg("bagCountFontSize") or 11
    local fontPath = GetFont()

    -- Keystone level text (top-left, same as item level)
    if not btn.KeystoneText then
        btn.KeystoneText = textOverlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.KeystoneText:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        btn.KeystoneText:SetTextColor(1, 1, 1, 1)
    end
    btn.KeystoneText:SetFont(fontPath, countSize, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
    btn.KeystoneText:SetText("")
    -- Keystone dungeon abbreviation (bottom-right, same position as stack count)
    if not btn.KeystoneDungeonText then
        btn.KeystoneDungeonText = textOverlay:CreateFontString(nil, "OVERLAY", nil, 7)
        btn.KeystoneDungeonText:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 2)
        btn.KeystoneDungeonText:SetTextColor(1, 1, 1, 1)
        btn.KeystoneDungeonText:SetJustifyH("RIGHT")
    end
    btn.KeystoneDungeonText:SetFont(fontPath, math.max(countSize - 2, 7), (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
    btn.KeystoneDungeonText:SetText("")

    -- Equipment set name FontString is lazy-created in RenderButton: never
    -- built while Show Set Name on Gear is off (zero cost disabled).

    itemSlots[idx] = btn
    return btn
end
ns.GetOrCreateSlot = GetOrCreateSlot

-- A slot's desaturation (locked; grey items and Junk Marker junk while Junk
-- Item Visuals' Desaturate is on) and its Junk Marker coin badge (its Show Coin
-- Icon): the game's coin, cropped round, lifted past the bottom-left corner.
-- The coin badge of one slot or list row (made on first use), past the
-- bottom-left corner of its icon. Mark mode shows it on every junk item, in
-- the bags and the bank, so a click's result shows at once; outside the mode
-- only the bag window's grid draws it (Show Coin Icon).
local function PaintJunkCoin(btn, on)
    local coin = btn._junkCoin
    if not on then
        if coin then coin:Hide() end
        return
    end
    if not coin then
        coin = btn:CreateTexture(nil, "OVERLAY", nil, 6)
        coin:SetTexture(ns.JUNK_COIN)
        coin:SetTexCoord(0.12, 0.88, 0.12, 0.88)
        local mask = btn:CreateMaskTexture()
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(coin)
        coin:AddMaskTexture(mask)
        coin:SetSize(12, 12)
        coin:SetPoint("BOTTOMLEFT", btn._lvIcon or btn, "BOTTOMLEFT", -3, -3)
        btn._junkCoin = coin
    end
    coin:Show()
end
ns.PaintJunkCoin = PaintJunkCoin

local function PaintJunkState(btn, info, markerJunk)
    local quality = info.quality or 1
    SetItemButtonDesaturated(btn, info.isLocked
        or (W:Cfg("bagDesaturateJunkItems") == true and (quality == 0 or markerJunk)) or false)
    PaintJunkCoin(btn, markerJunk and (W:Cfg("bagShowJunkCoin") == true or EUI_Bags._junkMode) or false)
end

-- Reads the Reagent Bag Icon settings for a render pass; true while an icon is chosen.
local function ReadReagentBadge()
    local p = BP()
    badgeStyle = REAGENT_BADGES.styles[p.bagReagentBadge]
    if not badgeStyle then return false end
    local v = tonumber(p.bagReagentBadgeSize)
    badgeSize = v and math.max(8, math.min(24, math.floor(v + 0.5))) or 12
    return true
end
ns.ReadReagentBadge = ReadReagentBadge  -- shared with EllesmereUIBags_List.lua

-- Reagent Bag Icon badge, top-right of anchor (default btn), 3px past the corner like
-- the Junk coin; created on first show. show needs a ReadReagentBadge pass that
-- returned true. iconSize: the List view's icon; the badge there is 10/12 of the
-- set size, at most 0.6 of the icon.
local function PaintReagentBadge(btn, show, anchor, iconSize)
    local badge = btn._reagentBadge
    if show then
        if not badge then
            badge = (btn._textOverlay or btn):CreateTexture(nil, "OVERLAY", nil, 5)
            badge:SetPoint("TOPRIGHT", anchor or btn, "TOPRIGHT", 3, 3)
            btn._reagentBadge = badge
        end
        local size = badgeSize
        if iconSize then
            size = math.min(math.floor(badgeSize * 10 / 12 + 0.5), math.floor(iconSize * 0.6))
        end
        if badge._size ~= size then
            badge._size = size
            badge:SetSize(size, size)
        end
        if badge._style ~= badgeStyle then
            badge._style = badgeStyle
            badge:SetAtlas(badgeStyle.atlas)
        end
        badge:Show()
    elseif badge then
        badge:Hide()
    end
end
ns.PaintReagentBadge = PaintReagentBadge  -- shared with EllesmereUIBags_List.lua

-- Stack count. A Recent Items picked-up proxy shows "OLD+N" with a green "+N"
-- when that fits the button, else "+N" in green, also for 1. _recentGainedN
-- marks a pooled button whose count color the next entry resets.
local function SetSlotCount(btn, data)
    local fs = btn.Count
    if btn._recentGainedN and fs then fs:SetTextColor(1, 1, 1) end
    local n = data._recentGained and data._mergedCount or nil
    btn._recentGainedN = n
    btn:SetItemButtonCount(data.info and (data._mergedCount or data.info.stackCount) or 0)
    if n and fs then
        local full, short = ns.RecentGainedText(n, data._recentCarried)
        fs:Show()
        if full then
            fs:SetText(full)
            fs:SetTextColor(1, 1, 1)
            if fs:GetStringWidth() <= btn:GetWidth() - 2 then return end
        end
        fs:SetText(short)
        fs:SetTextColor(GREEN_FONT_COLOR:GetRGB())
    end
end

-------------------------------------------------------------------------------
--  RenderButton
-------------------------------------------------------------------------------
local function PlaceGridSlot(frame, col, row, x, y)
    local pitch = W.slotSize + W.spacing
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", x + col * pitch, y - row * pitch)
end

local function RenderBagSection(parent, header, label, slots, columns, x, y, paint)
    local pitch = W.slotSize + W.spacing
    if header then
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
        header:SetWidth(columns * pitch)
        header._label:SetText(label)
        header:Show()
        y = y - 22
    end
    for i, item in ipairs(slots) do
        paint(item, (i - 1) % columns, math.floor((i - 1) / columns), x, y)
    end
    return y - math.ceil(#slots / columns) * pitch - 6
end

-- reagentSection: the button sits in a Reagent Bag section (no Reagent Bag Icon there)
local function RenderButton(btn, data, _, col, row, startX, currentY, _, interactiveEmpties, reagentSection)
    local parent = btn:GetParent()
    PlaceGridSlot(parent, col, row, startX, currentY)
    parent:Show()
    btn:Show()

    btn:SetID(data.slot or 0)
    parent:SetID(data.bag or 0)
    -- For the cooldown-only pass: whether the button holds an item, and the
    -- cooldown the block below paints it with.
    btn._cdItem = data.info and true or nil
    btn._cdS, btn._cdD = data._cdStart, data._cdDuration

    -- Always clear overlays upfront (pooled buttons carry stale state from prior items)
    if btn.ProfessionQualityOverlay then
        btn.ProfessionQualityOverlay:SetAlpha(0)
    end
    if btn.IconOverlay then btn.IconOverlay:SetAlpha(0); btn.IconOverlay:Hide() end
    if btn.IconOverlay2 then btn.IconOverlay2:SetAlpha(0); btn.IconOverlay2:Hide() end

    -- Empty slot background (created once, reused)
    ns.GetBagSlotBackground(btn)

    if not data.info then
        btn:SetItemButtonTexture(nil)
        SetSlotCount(btn, data)
        SetItemButtonDesaturated(btn, false)
        if btn.icon then btn.icon:Hide() end
        btn._emptyBg:Show()
        if interactiveEmpties then
            btn:EnableMouse(true)
            ns.PaintSlotBackground(btn._emptyBg, 0.6)
            SetInsetBorderColor(btn, 0.15, 0.15, 0.15, 0.5)
        else
            btn:EnableMouse(false)
            ns.PaintSlotBackground(btn._emptyBg, 0.35)
            SetInsetBorderColor(btn, 0, 0, 0, 0.3)
        end
        -- Reset to 1px and drop the marker, or a pooled slot vacated by a quest item keeps the 2px gold border + atlas.
        SetInsetBorderThickness(btn, (EUI and EUI.PP and EUI.PP.mult) or 1)
        if btn._fvQuestBorder then btn._fvQuestBorder:Hide() end
        if btn._questMarker then btn._questMarker:Hide() end
        if btn._junkCoin then btn._junkCoin:Hide() end
        if btn._reagentBadge then btn._reagentBadge:Hide() end
        if btn.Cooldown then btn.Cooldown:Clear() end
        if btn.ItemLevelText then btn.ItemLevelText:SetText("") end
        if btn.KeystoneText then btn.KeystoneText:SetText("") end
        if btn.KeystoneDungeonText then btn.KeystoneDungeonText:SetText("") end
        if btn.BindTypeText then btn.BindTypeText:SetText("") end
        if btn.SetNameText then btn.SetNameText:SetText("") end
        if btn.ProfessionQualityOverlay then btn.ProfessionQualityOverlay:Hide() end
        if btn.IconBorder then btn.IconBorder:Hide() end
        if btn.NormalTexture then btn.NormalTexture:SetAlpha(0) end
        if btn._warbankDim then btn._warbankDim:Hide() end
        btn:SetAlpha(1)
    else
        btn:EnableMouse(true)
        btn._emptyBg:Hide()
        if btn.icon then btn.icon:Show() end
        ns.SetSlotIcon(btn, data.info.iconFileID)
        SetSlotCount(btn, data)
        btn._isMerged = data._mergedCount and true or nil

        local quality = data.info.quality or 1
        PaintJunkState(btn, data.info, junkOn and EUI_CategoryManager:IsJunk(data.info.itemID, quality))
        if badgeStyle or btn._reagentBadge then
            -- The All Bags bag sections (interactiveEmpties) hold bag 5 only in their Reagent Bag section.
            -- A Recent Items picked-up entry (_recentGained) stands for every stack of its item, in any bag: no badge.
            PaintReagentBadge(btn, badgeStyle and data.bag == 5 and not data._recentGained
                and not (reagentSection or interactiveEmpties))
        end

        -- Search misses, and a pinned item dimmed in an All Bags / All Bank Tabs section (its bright copy is in Pinned Items)
        local filtered = data.info.isFiltered or (interactiveEmpties and data._pinDim) or false
        btn:SetAlpha(filtered and 0.2 or 1)
        if btn._textOverlay then btn._textOverlay:SetAlpha(filtered and 0.2 or 1) end

        local iType = data._giType

        -- Item Level + Upgrade Rank (gear only)
        if btn.ItemLevelText then
            if data._isGear then
                local showIlvl = W:Cfg("showItemlevelInBags") ~= false
                if showIlvl then
                    btn.ItemLevelText:SetText(data._giIlvl or "")
                    -- Track color + rank (pre-cached on data table)
                    local r, g, b
                    local rankText = data._giTrackRank or ""
                    local trackColor = data._giTrackColor
                    if W:Cfg("itemlevelUseCustomColor") and W:Cfg("itemlevelCustomColor") then
                        r, g, b = W:Cfg("itemlevelCustomColor").r, W:Cfg("itemlevelCustomColor").g, W:Cfg("itemlevelCustomColor").b
                    elseif trackColor then
                        r, g, b = trackColor.r, trackColor.g, trackColor.b
                    else
                        r, g, b = GetItemQualityColor(data._giQuality or 1)
                    end
                    btn.ItemLevelText:SetTextColor(r, g, b, 1)
                    local countFS = btn.Count
                    if countFS and W:Cfg("bagShowTrackRank") and rankText ~= "" then
                        countFS:SetText(rankText:match("^(%d+)/") or rankText)
                        countFS:SetTextColor(r, g, b, 1)
                        countFS:Show()
                    end
                else
                    btn.ItemLevelText:SetText("")
                end
            else
                btn.ItemLevelText:SetText("")
            end
        end

        -- Keystone: level top-left, abbreviated dungeon name bottom-right
        if btn.KeystoneText then
            if data._ksLevel then
                btn.KeystoneText:SetText(data._ksLevel)
                btn.KeystoneText:SetTextColor(data._ksR or 1, data._ksG or 1, data._ksB or 1, 1)
                if btn.KeystoneDungeonText then
                    btn.KeystoneDungeonText:SetText(data._ksAbbrev or "")
                    btn.KeystoneDungeonText:SetTextColor(1, 1, 1, 1)
                end
            else
                btn.KeystoneText:SetText("")
                if btn.KeystoneDungeonText then btn.KeystoneDungeonText:SetText("") end
            end
        end

        -- BoE/WuE bottom-left (gear only); skipped for quest starters, which use that corner for the quest marker.
        if btn.BindTypeText then
            if data._isGear and not data.info.isBound and not data._isQuestStarter
               and W:Cfg("bagDisplayBindType") then
                EUI_Bags.SetBindTypeText(btn.BindTypeText, data._isWuE, data._giBindType, quality)
            else
                btn.BindTypeText:SetText("")
            end
        end

        -- Equipment set name bottom-center (stamped by ClassifyAll for set gear;
        -- stamping is gated on the toggle, so _setName is nil while it's off).
        -- FontString is lazy: never built while off; once built it is cleared on
        -- every render because buttons are pooled.
        if data._setName or btn.SetNameText then
            -- Yields when the upgrade-track rank occupies Count in the same row
            -- (mirrors the rank-display condition in the ItemLevelText block above)
            local rankShown = data._setName and data._isGear and W:Cfg("bagShowTrackRank")
                and W:Cfg("showItemlevelInBags") ~= false
                and (data._giTrackRank or "") ~= ""
            PaintSetName(btn, not rankShown and data._setName or nil)
        end

        -- Profession quality overlay: let SetItemButtonQuality decide so every item type is covered, not just guessed "profession" ones.
        if data.itemLink then
            btn:SetItemButtonQuality(quality, data.itemLink, false, false)
        end
        -- Visibility via alpha 0/1 only (immune to parent inheritance), even though SetItemButtonQuality may have called Show() internally.
        if btn.ProfessionQualityOverlay then
            if btn.ProfessionQualityOverlay:IsShown() then
                btn.ProfessionQualityOverlay:SetAlpha(1)
                if btn._textOverlay then
                    btn.ProfessionQualityOverlay:SetParent(btn._textOverlay)
                end
            else
                btn.ProfessionQualityOverlay:SetAlpha(0)
            end
        end
        -- Cosmetic/warbound overlays: SetItemButtonQuality re-shows these, so handle AFTER it; reparent to textOverlay to render above inset borders.
        if btn.IconOverlay then
            if btn.IconOverlay:IsShown() then
                btn.IconOverlay:SetAlpha(1)
                if btn._textOverlay then btn.IconOverlay:SetParent(btn._textOverlay) end
            else
                btn.IconOverlay:SetAlpha(0)
            end
        end
        if btn.icon and data.info and data.info.itemID then
            local live = W.source:Live()
            if BagsItemUnusable(live and data.bag or nil, live and data.slot or nil, data.itemLink, data.info.itemID) then
                btn.icon:SetVertexColor(1, 0.1, 0.1)
            elseif EUI._IsItemKnown(data.info.itemID, data.itemLink) then
                local kc = EUI._KNOWN_ITEM_COLOR
                btn.icon:SetVertexColor(kc.r, kc.g, kc.b)
            else
                btn.icon:SetVertexColor(1, 1, 1)
            end
        end
        if btn.IconOverlay2 then
            if btn.IconOverlay2:IsShown() then
                btn.IconOverlay2:SetAlpha(1)
                if btn._textOverlay then btn.IconOverlay2:SetParent(btn._textOverlay) end
            else
                btn.IconOverlay2:SetAlpha(0)
            end
        end
        if btn.IconBorder then btn.IconBorder:Hide() end
        if btn.NormalTexture then btn.NormalTexture:SetAlpha(0) end

        -- Quest items get a gold 2px border overriding the 1px quality border;
        -- thickness is re-set every render because buttons are pooled.
        local _bpx = (EUI and EUI.PP and EUI.PP.mult) or 1
        if btn._fvSlotBorder then
            local r, g, b = QualityBorderColor(quality)
            SetInsetBorderColor(btn, r, g, b, 1)
            ns.SetForeverSlotQuestBorder(btn, data._isQuest, data._isQuestStarter)
        elseif data._isQuest then
            SetInsetBorderThickness(btn, _bpx * 2)
            SetInsetBorderColor(btn, QUEST_BORDER_COLOR.r, QUEST_BORDER_COLOR.g, QUEST_BORDER_COLOR.b, filtered and 0.2 or 1)
        else
            SetInsetBorderThickness(btn, _bpx)
            local r, g, b = QualityBorderColor(quality)
            SetInsetBorderColor(btn, r, g, b, filtered and 0.2 or 1)
        end
        -- Quest marker atlas (lazy, reused). Only for items that START a quest you
        -- have not accepted; active-quest objective items get the border, no marker.
        if data._isQuestStarter and not btn._fvSlotBorder then
            if not btn._questMarker then
                local qm = (btn._textOverlay or btn):CreateTexture(nil, "OVERLAY", nil, 6)
                qm:SetAtlas("Crosshair_Quest_64")
                qm:SetSize(22, 22)
                qm:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", -3, 2)
                btn._questMarker = qm
            end
            btn._questMarker:Show()
        elseif btn._questMarker then
            btn._questMarker:Hide()
        end

        -- Warbank dim overlay: dim non-warbound items while a warband tab is open.
        if not btn._warbankDim then
            local dimFrame = ns.CreateFrame("Frame", nil, btn)
            dimFrame:SetAllPoints()
            -- Above the text overlay (+3); ns.PinItemButton moves it with the button
            dimFrame:SetFrameLevel(btn:GetFrameLevel() + 6)
            local dim = dimFrame:CreateTexture(nil, "OVERLAY")
            dim:SetAllPoints()
            dim:SetColorTexture(0, 0, 0, 0.75)
            dimFrame:Hide()
            btn._warbankDim = dimFrame
        end
        local bank = _G.EUI_BankFrame
        local showDim = bank and bank:IsVisible() and bank:IsWarbandView() and bank._win.source:Live()
            and not data._isWarbound
        if showDim then
            btn._warbankDim:Show()
        else
            btn._warbankDim:Hide()
        end

        if btn.Cooldown then
            if data._cdStart then
                btn.Cooldown:SetDrawEdge(true)
                btn.Cooldown:SetCooldown(data._cdStart, data._cdDuration)
            else
                btn.Cooldown:Clear()
            end
        end

    end
    UpdatePawnArrow(btn, data.itemLink)
    EUI_Bags.RunItemOverlays(btn, data)

    -- Same requery the native container update does after re-assigning a slot: the
    -- cursor can be resting on this button while the repaint moves another item under
    -- it, and nothing re-reads the tooltip until the mouse moves (it kept showing the
    -- sold item, or stayed hidden for the one that slid in). Presence comes from our
    -- own render data: the template's HasItem() reads a field only its own update writes.
    if GameTooltip:IsOwned(btn) then
        if data.info and btn.UpdateTooltip then btn:UpdateTooltip() else GameTooltip:Hide() end
    end
end
ns.RenderButton = RenderButton  -- shared with EllesmereUIBags_Compact.lua

-- "Hide" link on a Pinned / Recent header. Headers are pooled across views, so
-- the link reads the setting it turns off (_dbKey) and its tooltip (_tooltip)
-- from fields that every pass showing it sets.
local function GetHeaderHideButton(hdr)
    local hb = hdr._hideBtn
    if hb then return hb end
    hb = ns.CreateFrame("Button", nil, hdr)
    hb:SetSize(30, 16)
    hb._fs = hb:CreateFontString(nil, "OVERLAY")
    SetBagFont(hb._fs, 9)
    hb._fs:SetAllPoints()
    hb._fs:SetText(EllesmereUI.L("Hide"))
    hb._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
    hb:SetScript("OnEnter", ns.WinScript(function(self)
        self._fs:SetTextColor(1, 1, 1, 0.9)
        EUI.ShowWidgetTooltip(self, self._tooltip)
    end))
    hb:SetScript("OnLeave", ns.WinScript(function(self)
        self._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        EUI.HideWidgetTooltip()
    end))
    hb:SetScript("OnClick", ns.WinScript(function(self)
        W:SetCfg(self._dbKey, false)
        EUI_Bags:RefreshInventory()
    end))
    hdr._hideBtn = hb
    return hb
end

-- The category view's "Rename | Change Icon | Delete" links, built once (one
-- frame, kept on the first header). A click asks about the open category
-- through the sidebar menu's own asks.
function ns.BuildCategoryLinks(parent, level)
    local ef = ns.CreateFrame("Frame", nil, parent)
    ef:SetHeight(16)
    ef:SetFrameLevel(level)
    local function Click(self)
        local ci = ns.GetSelection()
        local cat = ci and ci > 0 and EUI_CategoryManager:GetCategories()[ci]
        if cat then self._ask(cat._defaultName) end
    end
    local function Link(text, ask, r, g, b)
        local btn = ns.CreateFrame("Button", nil, ef)
        btn._fs = btn:CreateFontString(nil, "OVERLAY")
        SetBagFont(btn._fs, 10)
        btn._fs:SetText(text)
        btn._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        -- the link is as wide as its text, which differs per language
        btn:SetAllPoints(btn._fs)
        btn._ask = ask
        btn:SetScript("OnEnter", ns.WinScript(function(s) s._fs:SetTextColor(r, g, b, 1) end))
        btn:SetScript("OnLeave", ns.WinScript(function(s) s._fs:SetTextColor(0.5, 0.5, 0.5, 0.7) end))
        btn:SetScript("OnClick", ns.WinScript(Click))
        return btn
    end
    local function Bar()
        local d = ef:CreateFontString(nil, "OVERLAY")
        SetBagFont(d, 10)
        d:SetText("|")
        d:SetTextColor(0.3, 0.3, 0.3, 0.7)
        return d
    end
    ef._rename = Link(EllesmereUI.L("Rename"), ns.AskRenameCategory, 1, 1, 1)
    ef._icon = Link(EllesmereUI.L("Change Icon"), ns.AskCategoryIcon, 1, 1, 1)
    ef._delete = Link(EllesmereUI.L("Delete"), ns.AskDeleteCategory, 1, 0.3, 0.3)
    ef._bar1, ef._bar2 = Bar(), Bar()
    return ef
end

-- Which links show, right to left: Delete while the category can go
-- (CanDisableCategory), Change Icon, Rename. Laid out again only when that changes.
function ns.LayoutCategoryLinks(ef, canDelete)
    canDelete = canDelete and true or false
    if ef._canDelete == canDelete then return end
    ef._canDelete = canDelete
    local del, icon, bar2 = ef._delete, ef._icon, ef._bar2
    del._fs:ClearAllPoints()
    bar2:ClearAllPoints()
    icon._fs:ClearAllPoints()
    if canDelete then
        del._fs:SetPoint("RIGHT", ef, "RIGHT", 0, 0)
        bar2:SetPoint("RIGHT", del._fs, "LEFT", -6, 0)
        icon._fs:SetPoint("RIGHT", bar2, "LEFT", -6, 0)
    else
        icon._fs:SetPoint("RIGHT", ef, "RIGHT", 0, 0)
    end
    del:SetShown(canDelete)
    bar2:SetShown(canDelete)
    local bar1, ren = ef._bar1, ef._rename
    bar1:ClearAllPoints()
    bar1:SetPoint("RIGHT", icon._fs, "LEFT", -6, 0)
    ren._fs:ClearAllPoints()
    ren._fs:SetPoint("RIGHT", bar1, "LEFT", -6, 0)
end

-- Lightweight empty pad pool (no ItemButton template, just bg + border)
-- Pads placed this pass (the grid pass resets it; Compact places its pads after the grid's)
local _emptyPadIdx = 0

local function GetOrCreateEmptyPad(idx)
    if _emptyPads[idx] then return _emptyPads[idx] end
    local f = ns.CreateFrame("Frame", nil, EUI_Bags)
    ns.SizeSlot(f)
    f:EnableMouse(false)
    f._bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._bg:SetAllPoints()
    ns.SetSlotBackgroundTexture(f._bg, false)
    f._bg:SetAlpha(0.35)
    CreateInsetBorder(f, true)
    SetInsetBorderColor(f, 0, 0, 0, 0.3)
    _emptyPads[idx] = f
    return f
end

-- The pass's next pad at (x, y) from parent's top left (held cells)
local function PlaceEmptyPad(parent, x, y)
    _emptyPadIdx = _emptyPadIdx + 1
    local pad = GetOrCreateEmptyPad(_emptyPadIdx)
    pad:SetParent(parent)
    pad:ClearAllPoints()
    pad:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    ns.PaintSlotBackground(pad._bg, 0.35)
    pad:Show()
end
ns.PlaceEmptyPad = PlaceEmptyPad

-- While the layout hold is active: a bucket's held cells, a bucket array's section key (made on first use)
local holdCells, holdSection

-- Puts a section's held buckets that emptied back in place (as Compact)
local function HoldBuckets(buckets, sectionKey)
    local Hold = ns.Hold
    local _, keys = Hold.Buckets(W.key, sectionKey, buckets, buckets, "items")
    for i, b in ipairs(buckets) do holdCells[b] = Hold.Cells(W.key, keys[i], #b.items) end
    holdSection[buckets] = sectionKey
end

-- A held block of n items keeps its cells: padFn(n, count) pads the rest; returns the cells
local function HoldPads(padFn, key, n)
    local cells = ns.Hold.Cells(W.key, key, n)
    if cells > n then padFn(n, cells - n) end
    return cells
end

-------------------------------------------------------------------------------
--  Grid layout pass. Called by RefreshInventory after the shared scan,
--  classify, filter and scroll setup; returns the content bottom (curY).
-------------------------------------------------------------------------------
function ns.RenderGridView(tempItems, displayItems, emptySlots, child, columns, gridW, gridPadX, showPinned, pinnedSet)
    local selectedCategoryIndex, selectedGroupName = ns.GetSelection()
    -- a virtual view's selection (nil for every other view): its own branch below
    local view = EUI_CategoryManager:GetViewByIndex(selectedCategoryIndex)
    junkOn = EUI_CategoryManager:IsJunkMarkerEnabled()
    compactOn = EUI_Bags.IsCompactMode() == true
    -- Held groups keep their cells, freed cells stay as pads
    local holdOn = ns.Hold.active[W.key]
    if holdOn and not holdCells then holdCells, holdSection = {}, {} end
    local hideEmpty = W:Cfg("bagHideEmptyCategories") ~= false
    -- W.dragReveal changes only out of combat (ns.SyncDragReveal); in combat the layout keeps it
    local reveal = hideEmpty and W.dragReveal and (InCombatLockdown() or GetCursorInfo() == "item")
    -- An empty drop target that Hide Empty Categories hides: shows while an item is held
    local function Revealed()
        W.revealable = true
        if not reveal then return false end
        W.revealShown = W.revealShown + 1
        return true
    end
    -- The "+" add cells: only while an item is held out of combat
    local addCells = W.dragReveal and not InCombatLockdown() and GetCursorInfo() == "item"
    local function AddCells()
        W.revealable = true
        if not addCells then return false end
        W.revealShown = W.revealShown + 1
        return true
    end
    ReadReagentBadge()

    -- 5. Render grid into scroll child
    for _, btn in pairs(itemSlots) do
        if btn.ProfessionQualityOverlay then btn.ProfessionQualityOverlay:SetAlpha(0) end
        if btn.IconOverlay then btn.IconOverlay:SetAlpha(0); btn.IconOverlay:Hide() end
        if btn.IconOverlay2 then btn.IconOverlay2:SetAlpha(0); btn.IconOverlay2:Hide() end
    end
    for _, pad in pairs(_emptyPads) do pad:Hide() end
    local catTitleSize = GetCatTitleSize()
    for _, hdr in pairs(_catHeaders) do
        hdr:Hide(); hdr._hint:SetText("")
        if hdr._hintText then ns.SetHeaderHint(hdr, nil) end
        if hdr._hideBtn then hdr._hideBtn:Hide() end
        if hdr._clearBtn then hdr._clearBtn:Hide() end
        hdr._line:ClearAllPoints()
        hdr._line:SetPoint("LEFT", hdr._hint, "RIGHT", 6, 0)
        hdr._line:SetPoint("RIGHT", hdr, "RIGHT", -W.spacing, 0)
        SetBagFont(hdr._label, catTitleSize)
        SetBagFont(hdr._hint, catTitleSize - 1)
    end
    -- The category view's Rename | Change Icon | Delete row sits on the scroll
    -- child, outside its header; the single category view shows it again when needed
    do
        local links = _catHeaders[1] and _catHeaders[1]._catLinksFrame
        if links then links:Hide() end
    end
    for _, sh in pairs(_expSubHeaders) do
        sh:Hide()
        sh._label:SetTextColor(0.55, 0.55, 0.55)
    end
    if EUI_Bags._pinOverlayBtn then EUI_Bags._pinOverlayBtn:Hide() end
    ResetAssignOverlays()

    -- Items position relative to scroll child (startX = padding only, no sidebar offset)
    local startX = gridPadX + 5
    local curY = -6
    local slotIdx = 0
    W.plusItem = nil
    if compactOn then ns.CompactBagsBegin(holdOn) end

    _emptyPadIdx = 0

    local function RenderEmptyPad(itemCount, padCount)
        for p = 1, padCount do
            _emptyPadIdx = _emptyPadIdx + 1
            local pad = GetOrCreateEmptyPad(_emptyPadIdx)
            pad:SetParent(child)
            pad:ClearAllPoints()
            local totalIdx = itemCount + p
            local col = (totalIdx - 1) % columns
            local row = math.floor((totalIdx - 1) / columns)
            pad:SetPoint("TOPLEFT", startX + (col * (W.slotSize + W.spacing)), curY - (row * (W.slotSize + W.spacing)))
            ns.PaintSlotBackground(pad._bg, 0.35)
            pad:Show()
        end
    end

    -- cells: a held block's cell count (items, then pads), else #blockItems
    local function RenderItemBlock(blockItems, reagentSection, cells)
        local n = #blockItems
        for j, data in ipairs(blockItems) do
            slotIdx = slotIdx + 1
            local btn = GetOrCreateSlot(slotIdx)
            if btn then  -- nil during combat (avoids minting tainted secure buttons)
                btn:GetParent():SetParent(child)
                local col = (j - 1) % columns
                local row = math.floor((j - 1) / columns)
                RenderButton(btn, data, slotIdx, col, row, startX, curY, columns, nil, reagentSection)
            end
        end
        if cells and cells > n then
            RenderEmptyPad(n, cells - n)
            n = cells
        end
        local remainder = n % columns
        local padCount
        if n == 0 then
            padCount = columns
        elseif remainder == 0 then
            padCount = 0
        else
            padCount = columns - remainder
        end
        -- Filler pads are cosmetic row-fillers (the "+" button is the only real slot); NEVER clamp to #emptySlots or they vanish when bags are full.
        if padCount > 0 then
            RenderEmptyPad(n, padCount)
        end
        local totalInBlock = n + math.max(padCount, 0)
        local blockRows = math.ceil(totalInBlock / columns)
        curY = curY - (blockRows * (W.slotSize + W.spacing))
    end

    -- Compact Armory layout. Reuses the existing slot, sub-header, empty-pad,
    -- and assignment pools; only the coordinates differ from the full-row path.
    local armorySlotGrouping = ArmorySlotGroupingEnabled()
    local RenderCompactSlotBuckets
    if not compactOn and W:Cfg("bagCompactArmorySlotGroups") and armorySlotGrouping then
        RenderCompactSlotBuckets = function(buckets, subHeaderIdx, assignCatKey)
            local stride = W.slotSize + W.spacing
            local usableWidth = columns * stride - W.spacing
            local headerGap = 18
            local epsilon = 0.5
            local categoryGap = math.max(8, W.spacing * 3)
            local assignBucket = assignCatKey and buckets[1] and 1 or nil
            local gapKey = holdOn and holdSection[buckets]
            if gapKey then gapKey = gapKey .. ns.Hold.GAP end

            -- Prepare the headers first so their text widths can reserve enough
            -- horizontal space before the buckets are packed into rows.
            for index, bucket in ipairs(buckets) do
                subHeaderIdx = subHeaderIdx + 1
                local header = GetOrCreateExpSubHeader(subHeaderIdx)
                header:SetParent(child)
                local text = bucket.label .. " (" .. #bucket.items .. ")"
                header._label:SetText(text)
                SetBagFont(header._label, math.max(8, catTitleSize - 2))

                local cells = holdOn and holdCells[bucket] or #bucket.items
                local itemCount = cells + ((index == assignBucket) and 1 or 0)
                local span = math.min(columns, itemCount)
                local bucketWidth = span * stride - W.spacing
                bucket._compactHeader = header
                bucket._compactItemCount = itemCount
                bucket._compactSpan = span
                bucket._compactRows = math.ceil(itemCount / span)
                bucket._compactWidth = bucketWidth

                if itemCount <= columns then
                    local textW = header._label:GetStringWidth() or 0
                    if gapKey then textW = ns.Hold.LabelW(text, textW, math.max(8, catTitleSize - 2)) end
                    categoryGap = math.max(categoryGap, textW + 6 - bucketWidth)
                end
            end
            -- held: the gap the hold started with
            if gapKey then categoryGap = ns.Hold.PlanW(W.key, gapKey, categoryGap) end

            local function RenderPadsAt(itemTop, usedWidth)
                local padCount = math.floor((usableWidth - usedWidth + epsilon) / stride)
                for index = 1, padCount do
                    _emptyPadIdx = _emptyPadIdx + 1
                    local pad = GetOrCreateEmptyPad(_emptyPadIdx)
                    pad:SetParent(child)
                    pad:ClearAllPoints()
                    pad:SetPoint("TOPLEFT", child, "TOPLEFT",
                        startX + usedWidth + W.spacing + (index - 1) * stride, itemTop)
                    ns.PaintSlotBackground(pad._bg, 0.35)
                    pad:Show()
                end
            end

            local rowTop = curY
            local usedWidth = 0
            local rowItemRows = 0

            for index, bucket in ipairs(buckets) do
                local span = bucket._compactSpan
                local itemRows = bucket._compactRows
                local bucketWidth = bucket._compactWidth
                local startOffset = usedWidth > 0 and usedWidth + categoryGap or 0

                -- Multi-row buckets always begin on a fresh row. Smaller buckets
                -- share a row for as long as the next one still fits.
                if usedWidth > 0
                    and (startOffset + bucketWidth > usableWidth + epsilon or itemRows > 1) then
                    RenderPadsAt(rowTop - headerGap, usedWidth)
                    rowTop = rowTop - headerGap - rowItemRows * stride
                    usedWidth = 0
                    rowItemRows = 0
                    startOffset = 0
                end

                local header = bucket._compactHeader
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", child, "TOPLEFT", startX + startOffset, rowTop)
                header:SetWidth(math.max(1, bucketWidth))
                header:Show()

                for itemIndex, data in ipairs(bucket.items) do
                    slotIdx = slotIdx + 1
                    local btn = GetOrCreateSlot(slotIdx)
                    if btn then
                        btn:GetParent():SetParent(child)
                        local col = (itemIndex - 1) % span
                        local row = math.floor((itemIndex - 1) / span)
                        RenderButton(btn, data, slotIdx, col, row,
                            startX + startOffset, rowTop - headerGap, columns)
                    end
                end
                if holdOn then
                    for c = #bucket.items + 1, holdCells[bucket] do
                        PlaceEmptyPad(child, startX + startOffset + ((c - 1) % span) * stride,
                            rowTop - headerGap - math.floor((c - 1) / span) * stride)
                    end
                end

                if index == assignBucket and AddCells() then
                    slotIdx = slotIdx + 1
                    local assignSlot = GetOrCreateSlot(slotIdx)
                    if assignSlot then
                        assignSlot:GetParent():SetParent(child)
                        local itemIndex = (holdOn and holdCells[bucket] or #bucket.items) + 1
                        local col = (itemIndex - 1) % span
                        local row = math.floor((itemIndex - 1) / span)
                        RenderButton(assignSlot, { bag = 0, slot = 0 }, slotIdx, col, row,
                            startX + startOffset, rowTop - headerGap, columns)
                        local overlay = GetOrCreateAssignOverlay()
                        overlay._assignCatKey = assignCatKey
                        overlay:SetParent(child)
                        overlay:ClearAllPoints()
                        overlay:SetAllPoints(assignSlot)
                        overlay:Show()
                    end
                end

                usedWidth = startOffset + bucketWidth
                rowItemRows = math.max(rowItemRows, itemRows)

                if itemRows > 1 then
                    local remainder = bucket._compactItemCount % columns
                    if remainder > 0 then
                        local lastRowWidth = remainder * stride - W.spacing
                        RenderPadsAt(rowTop - headerGap - (itemRows - 1) * stride,
                            lastRowWidth)
                    end
                    rowTop = rowTop - headerGap - itemRows * stride
                    usedWidth = 0
                    rowItemRows = 0
                end
            end

            if usedWidth > 0 then
                RenderPadsAt(rowTop - headerGap, usedWidth)
                rowTop = rowTop - headerGap - rowItemRows * stride
            end

            curY = rowTop - 6
            return subHeaderIdx
        end
    end

    local RenderSlotBuckets
    if armorySlotGrouping and not compactOn then
        RenderSlotBuckets = function(buckets, subHeaderIdx, assignCatKey)
            if RenderCompactSlotBuckets then
                return RenderCompactSlotBuckets(buckets, subHeaderIdx, assignCatKey)
            end

            local assignShown = false
            for _, bucket in ipairs(buckets) do
                local cells = holdOn and holdCells[bucket] or #bucket.items
                if cells > 0 then
                    subHeaderIdx = subHeaderIdx + 1
                    local header = GetOrCreateExpSubHeader(subHeaderIdx)
                    header:SetParent(child)
                    header:ClearAllPoints()
                    header:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                    header:SetWidth(gridW)
                    header._label:SetText(bucket.label .. " (" .. #bucket.items .. ")")
                    SetBagFont(header._label, math.max(8, catTitleSize - 2))
                    header:Show()
                    curY = curY - 18
                    RenderItemBlock(bucket.items, nil, cells)

                    if assignCatKey and not assignShown and AddCells() then
                        assignShown = true
                        local remainder = cells % columns
                        if remainder ~= 0 then
                            curY = curY + (W.slotSize + W.spacing)
                        end
                        slotIdx = slotIdx + 1
                        local assignSlot = GetOrCreateSlot(slotIdx)
                        if assignSlot then
                            assignSlot:GetParent():SetParent(child)
                            RenderButton(assignSlot, { bag = 0, slot = 0 }, slotIdx,
                                remainder, 0, startX, curY, columns)
                            local overlay = GetOrCreateAssignOverlay()
                            overlay._assignCatKey = assignCatKey
                            overlay:SetParent(child)
                            overlay:ClearAllPoints()
                            overlay:SetAllPoints(assignSlot)
                            overlay:Show()
                        end
                        curY = curY - (W.slotSize + W.spacing)
                    end
                end
            end
            curY = curY - 6
            return subHeaderIdx
        end
    end


    if selectedCategoryIndex == -2 then
        -- All Bags reuses tempItems and emptySlots instead of re-querying the bags.
        local headerIdx = 0

        -- Pinned Items quickview (display-only duplicates)
        local showPinnedSlotView = (W:Cfg("bagPinnedInOneBag") ~= false) and showPinned
        local pinItems = {}
        if showPinnedSlotView and pinnedSet then
            for _, d in ipairs(tempItems) do
                if d.info and d.info.itemID and IsItemPinned(pinnedSet, d.itemLink, d.info.itemID) then
                    pinItems[#pinItems + 1] = d
                end
            end
        end
        if showPinnedSlotView and hideEmpty and #pinItems == 0 and not Revealed() then showPinnedSlotView = false end
        if showPinnedSlotView then
            if #pinItems > 0 then pinItems = MergeDuplicates(pinItems) end
            if compactOn then
                ns.CompactBagsSection(EllesmereUI.L("Pinned Items"), pinItems, "pinned")
            else
            headerIdx = headerIdx + 1
            local pinHdr = GetOrCreateCatHeader(headerIdx)
            pinHdr:SetParent(child)
            pinHdr:ClearAllPoints()
            pinHdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            pinHdr:SetWidth(columns * (W.slotSize + W.spacing))
            pinHdr._label:SetText(EllesmereUI.L("Pinned Items"))
            ns.SetHeaderHint(pinHdr, EllesmereUI.L("Middle Click to Add or Remove"))
            local pinHide = GetHeaderHideButton(pinHdr)
            pinHide._dbKey = "bagPinnedInOneBag"
            pinHide._tooltip = "Hides Pinned Items. Re-show in settings."
            pinHdr._hideBtn:ClearAllPoints()
            pinHdr._hideBtn:SetPoint("RIGHT", pinHdr, "RIGHT", 0, 0)
            pinHdr._hideBtn:Show()
            pinHdr._line:ClearAllPoints()
            pinHdr._line:SetPoint("LEFT", pinHdr._hint, "RIGHT", 6, 0)
            pinHdr._line:SetPoint("RIGHT", pinHdr._hideBtn, "LEFT", -6, 0)
            pinHdr:Show()
            curY = curY - 22

            for j, data in ipairs(pinItems) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then  -- nil during combat (avoids minting tainted secure buttons)
                    btn:GetParent():SetParent(child)
                    local col = (j - 1) % columns
                    local row = math.floor((j - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns)
                end
            end
            local pinItemCount = #pinItems
            if holdOn then pinItemCount = HoldPads(RenderEmptyPad, ns.Hold.LABEL .. EllesmereUI.L("Pinned Items"), pinItemCount) end
            if AddCells() then
                local pinIdx = pinItemCount + 1
                slotIdx = slotIdx + 1
                local pinSlot = GetOrCreateSlot(slotIdx)
                if pinSlot then  -- nil during combat (avoids minting tainted secure buttons)
                    pinSlot:GetParent():SetParent(child)
                    local col = (pinIdx - 1) % columns
                    local row = math.floor((pinIdx - 1) / columns)
                    RenderButton(pinSlot, { bag = 0, slot = 0 }, slotIdx, col, row, startX, curY, columns)
                    local ov = GetOrCreatePinOverlay()
                    ov:SetParent(child)
                    ov:ClearAllPoints()
                    ov:SetAllPoints(pinSlot)
                    ov:Show()
                    pinItemCount = pinItemCount + 1
                end
            end
            -- Pad remaining slots in last row
            local pinRemainder = pinItemCount % columns
            local pinPadCount = pinRemainder == 0 and 0 or (columns - pinRemainder)
            if pinItemCount == 0 then pinPadCount = columns end
            if pinPadCount > 0 then
                RenderEmptyPad(pinItemCount, pinPadCount)
            end
            local pinTotal = pinItemCount + pinPadCount
            local pinRows = math.ceil(pinTotal / columns)
            curY = curY - (pinRows * (W.slotSize + W.spacing)) - 6
            end -- compact vs grid
        end

        -- Recent Items quickview (display-only duplicates)
        local showRecentSlotView = BP().bagRecentInOneBag == true
        local showRecent = BP().bagShowRecentItems ~= false
        local recentItems = {}
        if showRecentSlotView and showRecent and EUI_Bags._recentItems then
            for _, d in ipairs(tempItems) do
                if not d._pinnedOnly and EUI_Bags.IsRecentEntry(d) then
                    recentItems[#recentItems + 1] = d
                end
            end
        end
        if showRecentSlotView and showRecent and not (hideEmpty and #recentItems == 0) then
            if #recentItems > 0 then
                recentItems = RecentGainedItems(recentItems)
                recentItems = MergeDuplicates(recentItems)
                table.sort(recentItems, RecentCompare)
            end
            if compactOn then
                ns.CompactBagsSection(EllesmereUI.L("Recent Items"), recentItems, "recent")
            else
            headerIdx = headerIdx + 1
            local recHdr = GetOrCreateCatHeader(headerIdx)
            recHdr:SetParent(child)
            recHdr:ClearAllPoints()
            recHdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            recHdr:SetWidth(columns * (W.slotSize + W.spacing))
            recHdr._label:SetText(EllesmereUI.L("Recent Items"))
            ns.SetHeaderHint(recHdr, EllesmereUI.L("Extra quickview display, your items are also in their category"))
            local recHide = GetHeaderHideButton(recHdr)
            recHide._dbKey = "bagRecentInOneBag"
            recHide._tooltip = "Hides Recent Items. Re-show in settings."
            recHdr._hideBtn:ClearAllPoints()
            recHdr._hideBtn:SetPoint("RIGHT", recHdr, "RIGHT", 0, 0)
            recHdr._hideBtn:Show()
            local recLineAnchor = recHdr._hideBtn
            if BP().bagShowRecentClear == true
               and EUI_Bags._recentItems and next(EUI_Bags._recentItems) then
                recLineAnchor = ShowRecentClearButton(recHdr, recHdr._hideBtn)
            end
            recHdr._line:ClearAllPoints()
            recHdr._line:SetPoint("LEFT", recHdr._hint, "RIGHT", 6, 0)
            recHdr._line:SetPoint("RIGHT", recLineAnchor, "LEFT", -6, 0)
            recHdr:Show()
            curY = curY - 22

            for j, data in ipairs(recentItems) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then  -- nil during combat (avoids minting tainted secure buttons)
                    btn:GetParent():SetParent(child)
                    local col = (j - 1) % columns
                    local row = math.floor((j - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns)
                end
            end
            local recItemCount = #recentItems
            if holdOn then recItemCount = HoldPads(RenderEmptyPad, ns.Hold.LABEL .. EllesmereUI.L("Recent Items"), recItemCount) end
            local recRemainder = recItemCount % columns
            local recPadCount = recRemainder == 0 and 0 or (columns - recRemainder)
            if recItemCount == 0 then recPadCount = columns end
            if recPadCount > 0 then
                RenderEmptyPad(recItemCount, recPadCount)
            end
            local recTotal = recItemCount + recPadCount
            local recRows = math.ceil(recTotal / columns)
            curY = curY - (recRows * (W.slotSize + W.spacing)) - 6
            end -- compact vs grid
        end

        -- One section header + item grid for a slot list, advancing the shared
        -- curY/slotIdx/headerIdx upvalues (used by All Bags' per-bag sections).
        local function PaintBagSlot(data, col, row, x, y)
            slotIdx = slotIdx + 1
            local btn = GetOrCreateSlot(slotIdx)
            if btn then  -- nil during combat (avoids minting tainted secure buttons)
                btn:GetParent():SetParent(child)
                RenderButton(btn, data, slotIdx, col, row, x, y, columns, true)
            end
        end
        local function RenderBagGrid(label, slotList)
            if #slotList == 0 then return end
            if compactOn then ns.CompactBagsSlots(label, slotList); return end
            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            curY = RenderBagSection(child, hdr, label, slotList, columns, startX, curY, PaintBagSlot)
        end

        -- One section per equipped bag (0-4), items + empties in slot order
        for _, bag in ipairs(W.source:MultiContainers()) do
            local bagList, bagFilled = BagSectionSlots(tempItems, emptySlots, bag)
            if #bagList > 0 then
                RenderBagGrid(W.source:SectionLabel(bag, bagFilled, #bagList), bagList)
            end
        end

        -- Reagent Bag (5): items + empties from bag 5
        local reagentSlotList, reagFilled = BagSectionSlots(tempItems, emptySlots, 5)
        if #reagentSlotList > 0 then
            local reagLabel = EllesmereUI.Lf("Reagent Bag (%d / %d)", reagFilled, #reagentSlotList)
            if compactOn then
                ns.CompactBagsSlots(reagLabel, reagentSlotList)
            else
            headerIdx = headerIdx + 1
            local reagHdr = GetOrCreateCatHeader(headerIdx)
            reagHdr:SetParent(child)
            reagHdr:ClearAllPoints()
            reagHdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            reagHdr:SetWidth(columns * (W.slotSize + W.spacing))
            reagHdr._label:SetText(reagLabel)
            reagHdr:Show()
            curY = curY - 22

            for i, data in ipairs(reagentSlotList) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then  -- nil during combat (avoids minting tainted secure buttons)
                    btn:GetParent():SetParent(child)
                    local col = (i - 1) % columns
                    local row = math.floor((i - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns, true)
                end
            end
            local reagRows = math.ceil(#reagentSlotList / columns)
            curY = curY - (reagRows * (W.slotSize + W.spacing))
            end -- compact vs grid
        end

    elseif selectedCategoryIndex == 0 and not selectedGroupName then
        -- "All Items" view: group by category with headers
        local cats = EUI_CategoryManager:GetCategories()
        local itemsByCat = {}
        for i = 1, #cats do itemsByCat[i] = {} end
        for _, data in ipairs(displayItems) do
            local ci = data.categoryIndex
            if ci and itemsByCat[ci] and not data._pinnedOnly then
                itemsByCat[ci][#itemsByCat[ci] + 1] = data
            end
        end
        for i = 1, #cats do
            if #itemsByCat[i] > 0 and not cats[i].isRecent then
                ApplySavedOrder(cats[i].groupName or i, itemsByCat[i])
            end
        end
        -- Merge duplicates after ordering so first-in-visual-order wins
        for i = 1, #cats do
            if #itemsByCat[i] > 1 then itemsByCat[i] = MergeDuplicates(itemsByCat[i]) end
        end

        -- A group draws its name, then each member as a section nested under it
        local renderedGroups = {}
        local headerIdx = 0
        local expSubIdx = 0
        -- nil outside a group; the group's pending label until its first shown member, then false
        local groupHeader, groupGear = nil, false

        local function EmitGroupHeader()
            local text = groupHeader
            groupHeader = false
            if compactOn then ns.CompactBagsGroupHeader(text); return end
            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            hdr:SetWidth(gridW)
            hdr._label:SetText(text)
            hdr:Show()
            curY = curY - 22
        end

        -- tintKey: the color key of a section with no category to file into (Pinned / Recent Items)
        local function RenderSection(sectionName, sectionItems, keepEmpty, showPinAdd, alwaysShow, assignCatIdx, nestByExpansion, reagentSection, tintKey)
            local itemCount = #sectionItems
            local drop = itemCount == 0 and not keepEmpty
            local revealed = drop and (showPinAdd or assignCatIdx and EUI_CategoryManager:CanAssignToCategory(assignCatIdx)) and Revealed()
            if revealed then drop = false end
            if drop and not holdOn then return end

            local gearNest
            if groupHeader ~= nil then gearNest = groupGear else gearNest = IsGearOnlyGroup(sectionName) end
            local useSlotNest = armorySlotGrouping
                and gearNest
                and itemCount > 0
                and not showPinAdd
                and not alwaysShow

            local useExpNest = nestByExpansion
                and W:Cfg("bagNestByExpansion")
                and not useSlotNest
                and itemCount > 0
                and not showPinAdd
                and not alwaysShow

            -- sectionName is the group's key; this is what the label shows
            local label = EUI_CategoryManager:GroupDisplayName(sectionName)

            -- Held: keyed by the category's identity (a group's NAME, else a LABEL)
            local holdKey
            if holdOn then
                local cat = assignCatIdx and EUI_CategoryManager:GetCategories()[assignCatIdx]
                if not cat then
                    holdKey = ns.Hold.LABEL .. label
                elseif cat.groupName == sectionName then
                    holdKey = ns.Hold.NAME .. sectionName
                else
                    holdKey = cat._defaultName
                end
                -- whether it shows (false: dropped) and how it nests, as at the hold's start
                local mode = ns.Hold.Mode(W.key, holdKey, not drop and (useSlotNest and "slot" or useExpNest and "exp" or "flat"), itemCount)
                if revealed then mode = "flat" end
                if not mode then return end
                useSlotNest, useExpNest = mode == "slot" and armorySlotGrouping, mode == "exp"
            end
            if groupHeader then EmitGroupHeader() end

            -- the label in its color: a group's, else its category's
            local tintCat = assignCatIdx and EUI_CategoryManager:GetCategories()[assignCatIdx]
            local tinted = ns.TintText(label, tintKey or ((not tintCat or tintCat.groupName == sectionName)
                and "group:" .. sectionName or tintCat._defaultName))

            -- Compact: the collector draws this section (EllesmereUIBags_Compact.lua)
            if compactOn then
                local assignKey
                if assignCatIdx and EUI_CategoryManager:CanAssignToCategory(assignCatIdx) then
                    local aCat = EUI_CategoryManager:GetCategories()[assignCatIdx]
                    assignKey = aCat and aCat._defaultName
                end
                local kind = (showPinAdd and "pinned") or (alwaysShow and "recent")
                    or (useSlotNest and "slot") or (useExpNest and "exp") or "flat"
                ns.CompactBagsSection(tinted, sectionItems, kind, assignKey, nil, nil, reagentSection, holdKey)
                return
            end

            if groupHeader ~= nil then
                expSubIdx = expSubIdx + 1
                local sh = GetOrCreateExpSubHeader(expSubIdx)
                sh:SetParent(child)
                sh:ClearAllPoints()
                sh:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                sh:SetWidth(gridW)
                sh._label:SetText(label .. " (" .. itemCount .. ")")
                SetBagFont(sh._label, math.max(8, catTitleSize - 1))
                sh._label:SetTextColor(0.7, 0.7, 0.7)
                sh:Show()
                curY = curY - 18
            else
            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            hdr:SetWidth(gridW)
            hdr._label:SetText(tinted .. " (" .. itemCount .. ")")
            -- Pinned / Recent: their hint shows while the label is hovered
            if showPinAdd then
                ns.SetHeaderHint(hdr, EllesmereUI.L("Middle Click to Add or Remove"))
            elseif alwaysShow then
                ns.SetHeaderHint(hdr, EllesmereUI.L("Extra quickview display, your items are also in their category"))
            end
            -- Hide button for Pinned / Recent sections
            if showPinAdd or alwaysShow then
                GetHeaderHideButton(hdr)
                hdr._hideBtn._dbKey = showPinAdd and "bagShowPinnedItems" or "bagShowRecentItems"
                hdr._hideBtn._tooltip = showPinAdd and "Hides Pinned Items. Re-show in settings." or "Hides Recent Items. Re-show in settings."
                hdr._hideBtn:ClearAllPoints()
                hdr._hideBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
                hdr._hideBtn:Show()
                -- Recent Items only, opt-in: "Clear" left of "Hide", and only when
                -- there is something to clear.
                local lineAnchor = hdr._hideBtn
                if alwaysShow and not showPinAdd
                   and BP().bagShowRecentClear == true
                   and EUI_Bags._recentItems and next(EUI_Bags._recentItems) then
                    lineAnchor = ShowRecentClearButton(hdr, hdr._hideBtn)
                end
                hdr._line:ClearAllPoints()
                hdr._line:SetPoint("LEFT", hdr._hint, "RIGHT", 6, 0)
                hdr._line:SetPoint("RIGHT", lineAnchor, "LEFT", -6, 0)
            end
            hdr:Show()
            curY = curY - 22
            end

            if useSlotNest then
                local buckets = BuildSlotBuckets(sectionItems)
                if holdOn then HoldBuckets(buckets, holdKey) end
                if #buckets > 0 then
                    local showAssign = assignCatIdx and EUI_CategoryManager
                        and EUI_CategoryManager:CanAssignToCategory(assignCatIdx)
                    local cats = showAssign and EUI_CategoryManager:GetCategories()
                    local assignCat = cats and cats[assignCatIdx]
                    expSubIdx = RenderSlotBuckets(buckets, expSubIdx,
                        assignCat and assignCat._defaultName)
                    return
                end
            end

            if useExpNest then
                local buckets = BuildExpansionBuckets(sectionItems)
                if holdOn then HoldBuckets(buckets, holdKey) end
                if #buckets > 0 then
                    local showAssign = assignCatIdx and EUI_CategoryManager
                        and EUI_CategoryManager:CanAssignToCategory(assignCatIdx)
                    local assignShown = false
                    for _, buck in ipairs(buckets) do
                        local cells = holdOn and holdCells[buck] or #buck.items
                        if cells > 0 then
                            expSubIdx = expSubIdx + 1
                            local sh = GetOrCreateExpSubHeader(expSubIdx)
                            sh:SetParent(child)
                            sh:ClearAllPoints()
                            sh:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                            sh:SetWidth(gridW)
                            sh._label:SetText(buck.label .. " (" .. #buck.items .. ")")
                            SetBagFont(sh._label, math.max(8, catTitleSize - 2))
                            sh:Show()
                            curY = curY - 18
                            RenderItemBlock(buck.items, reagentSection, cells)
                            -- Place assign "+" after the first bucket's items (newest expansion)
                            if showAssign and not assignShown then
                                assignShown = true
                                local cats = EUI_CategoryManager:GetCategories()
                                local aCat = cats[assignCatIdx]
                                if aCat then
                                    -- RenderItemBlock already advanced curY; back up to place at the next slot after the items.
                                    local n = cells
                                    local remainder = n % columns
                                    if remainder == 0 then
                                        -- Last row filled exactly: curY already sits on the new row the button needs.
                                    else
                                        -- Back up to the row the items are on
                                        curY = curY + (W.slotSize + W.spacing)
                                    end
                                    slotIdx = slotIdx + 1
                                    local aSlot = GetOrCreateSlot(slotIdx)
                                    if aSlot then
                                    aSlot:GetParent():SetParent(child)
                                    local col = remainder
                                    RenderButton(aSlot, { bag = 0, slot = 0 }, slotIdx, col, 0, startX, curY, columns)
                                    local aOv = GetOrCreateAssignOverlay()
                                    aOv._assignCatKey = aCat._defaultName
                                    aOv:SetParent(child)
                                    aOv:ClearAllPoints()
                                    aOv:SetAllPoints(aSlot)
                                    aOv:Show()
                                    end
                                    -- Re-advance curY for the row
                                    curY = curY - (W.slotSize + W.spacing)
                                end
                            end
                        end
                    end
                    curY = curY - 6
                    return
                end
            end

            for j, data in ipairs(sectionItems) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then
                    btn:GetParent():SetParent(child)
                    local col = (j - 1) % columns
                    local row = math.floor((j - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns, nil, reagentSection)
                end
            end
            if holdOn then itemCount = HoldPads(RenderEmptyPad, holdKey, itemCount) end

            -- Pin "+" button: a regular empty slot with a "+" overlay on top
            if showPinAdd and AddCells() then
                local pinIdx = itemCount + 1
                slotIdx = slotIdx + 1
                local pinSlot = GetOrCreateSlot(slotIdx)
                if pinSlot then
                    pinSlot:GetParent():SetParent(child)
                    local col = (pinIdx - 1) % columns
                    local row = math.floor((pinIdx - 1) / columns)
                    RenderButton(pinSlot, { bag = 0, slot = 0 }, slotIdx, col, row, startX, curY, columns)
                    local ov = GetOrCreatePinOverlay()
                    ov:SetParent(child)
                    ov:ClearAllPoints()
                    ov:SetAllPoints(pinSlot)
                    ov:Show()
                    itemCount = itemCount + 1
                end
            end

            -- Assign "+" button: for categories that accept item assignments
            if assignCatIdx and EUI_CategoryManager
               and EUI_CategoryManager:CanAssignToCategory(assignCatIdx) and AddCells() then
                local cats = EUI_CategoryManager:GetCategories()
                local aCat = cats[assignCatIdx]
                if aCat then
                    local aIdx = itemCount + 1
                    slotIdx = slotIdx + 1
                    -- GetOrCreateSlot returns nil in combat lockdown (a slot born in combat is tainted); skip, PLAYER_REGEN_ENABLED replays the refresh.
                    local aSlot = GetOrCreateSlot(slotIdx)
                    if aSlot then
                        aSlot:GetParent():SetParent(child)
                        local col = (aIdx - 1) % columns
                        local row = math.floor((aIdx - 1) / columns)
                        RenderButton(aSlot, { bag = 0, slot = 0 }, slotIdx, col, row, startX, curY, columns)
                        local aOv = GetOrCreateAssignOverlay()
                        aOv._assignCatKey = aCat._defaultName
                        aOv:SetParent(child)
                        aOv:ClearAllPoints()
                        aOv:SetAllPoints(aSlot)
                        aOv:Show()
                        itemCount = itemCount + 1
                    end
                end
            end

            local remainder = itemCount % columns
            local padCount
            if itemCount == 0 then
                padCount = columns
            elseif remainder == 0 then
                padCount = 0
            else
                padCount = columns - remainder
            end
            -- Filler pads are cosmetic (the "+" assign/pin button is the only real slot); NEVER clamp to #emptySlots or they vanish when bags are full.
            if padCount > 0 then
                RenderEmptyPad(itemCount, padCount)
            end

            local totalInSection = itemCount + math.max(padCount, 0)
            local sectionRows = math.ceil(totalInSection / columns)
            curY = curY - (sectionRows * (W.slotSize + W.spacing)) - 6
        end

        local hiddenSet = BP().bagHiddenInAllItems or {}
        -- A category not shown in this window has no section (its items are in the next matching category's)
        local winKey = W.key
        -- Separated set categories (Split Set Gear by Set's Separate Sets in Bags) draw
        -- right after their Item Set Gear anchor's section, or the section of the group
        -- holding it: they move with it in the sidebar and hide with it (a set
        -- category's own index is fixed until the list is built again).
        local function RenderSetSections()
            if EUI_CategoryManager:FoldSetChildren(W) then return end
            for si, sc in ipairs(cats) do
                if sc.isEquipSet and not EUI_CategoryManager:IsCategoryOff(sc, winKey) then
                    RenderSection(sc.name, itemsByCat[si] or {}, not hideEmpty, nil, nil, si, true)
                end
            end
        end
        for ci, cat in ipairs(cats) do
            if cat.isPinned then
                -- Pinned Items quickview
                if pinnedSet and showPinned then
                    local pinItems = {}
                    for _, data in ipairs(displayItems) do
                        if data.info and data.info.itemID and IsItemPinned(pinnedSet, data.itemLink, data.info.itemID) then
                            pinItems[#pinItems + 1] = data
                        end
                    end
                    if #pinItems > 0 then pinItems = MergeDuplicates(pinItems) end
                    RenderSection(cat.name, pinItems, not ns.DropsWhenEmpty(cat), true, nil, nil, nil, nil, cat._defaultName)
                end
            elseif cat.isRecent then
                -- Recent Items: display-only duplicate (items also appear in their normal category)
                if EUI_Bags._recentItems
                   and (BP().bagShowRecentItems ~= false) then
                    local recentItems = {}
                    for _, data in ipairs(displayItems) do
                        if not data._pinnedOnly and EUI_Bags.IsRecentEntry(data) then
                            recentItems[#recentItems + 1] = data
                        end
                    end
                    if #recentItems > 0 then
                        recentItems = RecentGainedItems(recentItems)
                        recentItems = MergeDuplicates(recentItems)
                        table.sort(recentItems, RecentCompare)
                    end
                    RenderSection(EllesmereUI.L("Recent Items"), recentItems, not ns.DropsWhenEmpty(cat), false, true, nil, nil, nil, cat._defaultName)
                end
            elseif cat.groupName then
                local gName = cat.groupName
                if not renderedGroups[gName] then
                    renderedGroups[gName] = true
                    if not hiddenSet[gName] then
                        local fold = EUI_CategoryManager:FoldSetChildren(W)
                        local shown, shownItems, total = {}, {}, 0
                        for _, mi in ipairs(EUI_CategoryManager:GetGroupMembers(gName)) do
                            local mc = cats[mi]
                            if not mc.isEquipSet and not EUI_CategoryManager:IsCategoryOff(mc, winKey) then
                                local mItems = itemsByCat[mi] or {}
                                -- The Item Set Gear anchor folds in its set children's items
                                if fold and mc.isSetGear then
                                    local folded = {}
                                    for _, data in ipairs(mItems) do folded[#folded + 1] = data end
                                    for i, c in ipairs(cats) do
                                        if c.isEquipSet and itemsByCat[i] then
                                            for _, data in ipairs(itemsByCat[i]) do folded[#folded + 1] = data end
                                        end
                                    end
                                    if #folded > 0 then ApplySavedOrder(gName, folded) end
                                    mItems = folded
                                elseif mc.isSetGear then
                                    for i, c in ipairs(cats) do
                                        if c.isEquipSet and itemsByCat[i] then total = total + #itemsByCat[i] end
                                    end
                                end
                                shown[#shown + 1] = mi
                                shownItems[mi] = mItems
                                total = total + #mItems
                            end
                        end
                        if #shown > 0 then
                            groupHeader = EUI_CategoryManager:GroupDisplayName(gName) .. " (" .. total .. ")"
                            groupGear = IsGearOnlyGroup(gName)
                            for _, mi in ipairs(shown) do
                                local mc = cats[mi]
                                RenderSection(mc.name, shownItems[mi], not ns.DropsWhenEmpty(mc), nil, nil, mi, true, mc.isReagentBag)
                                if mc.isSetGear then RenderSetSections() end
                            end
                            if groupHeader == false and compactOn then ns.CompactBagsGroupEnd() end
                            groupHeader = nil
                        end
                    end
                end
            elseif cat.isEquipSet then
                -- Set children render inside their anchor's section, or right after it
                -- when separated (RenderSetSections), never at their own place
            else
                if not hiddenSet[cat._defaultName] and not EUI_CategoryManager:IsCategoryOff(cat, winKey) then
                    local catItems = itemsByCat[ci] or {}
                    -- The Item Set Gear anchor folds in its set children's items
                    if cat.isSetGear and EUI_CategoryManager:FoldSetChildren(W) then
                        local folded = nil
                        for i, c in ipairs(cats) do
                            if c.isEquipSet and itemsByCat[i] then
                                if not folded then
                                    folded = {}
                                    for _, data in ipairs(catItems) do folded[#folded + 1] = data end
                                end
                                for _, data in ipairs(itemsByCat[i]) do folded[#folded + 1] = data end
                            end
                        end
                        catItems = folded or catItems
                    end
                    RenderSection(cat.name, catItems, not ns.DropsWhenEmpty(cat), cat.isPinned, cat.isRecent, ci, true, cat.isReagentBag)
                    if cat.isSetGear then RenderSetSections() end
                end
            end
        end
    elseif view then
        -- Virtual view (EUI_CategoryManager:RegisterVirtualView): EUI's Pinned Items and
        -- Recent Items sections first when the view keeps them, then the view's groups in
        -- its order, "Other" after them, and our own Junk section last (junk is never
        -- offered to the provider). As in All Items, Pinned and Recent repeat their items:
        -- an item in them is in its section too (a pinned item hidden in its category is
        -- not). A section with no items is not drawn. Nothing here is saved.
        local groups = view.groups
        local nGroups = #groups
        local byGroup = { [-3] = {}, [-2] = {}, [-1] = {} }  -- -1 Pinned, -2 Recent, -3 Junk, 0 Other, 1.. groups
        for g = 0, nGroups do byGroup[g] = {} end
        for _, data in ipairs(displayItems) do
            -- _vg / _vgJunk / _vgPin / _vgRec / _vgOnly: set by Refresh. An item it left
            -- unstamped (its link has not loaded) is not drawn, as in All Items.
            local vg = data._vg
            if vg then
                if data._vgPin then byGroup[-1][#byGroup[-1] + 1] = data end
                if data._vgRec then byGroup[-2][#byGroup[-2] + 1] = data end
                if not data._vgOnly then
                    local list = data._vgJunk and byGroup[-3] or byGroup[vg] or byGroup[0]
                    list[#list + 1] = data
                end
            end
        end
        local headerIdx = 0
        -- One section. kind: "pinned" / "recent" (EUI's own: its hint, Hide link, the pin
        -- "+" cell and the Clear link, as in All Items) or nil (a group). key: a group's
        -- hold key (its view key, JUNK for Junk; Other has none).
        local function RenderViewSection(label, sItems, kind, hint, key)
            local holdKey = holdOn and (kind and ns.Hold.LABEL .. label or key or ns.Hold.OTHER .. label)
            if #sItems > 0 then
                if kind == "recent" then
                    sItems = RecentGainedItems(sItems)
                    sItems = MergeDuplicates(sItems)
                    table.sort(sItems, RecentCompare)
                else
                    PreCacheSortFields(sItems)
                    table.sort(sItems, VisualSortCompare)
                    sItems = MergeDuplicates(sItems)
                end
            elseif (not kind or hideEmpty and not (kind == "pinned" and Revealed()))
                and not (holdKey and ns.Hold.Cells(W.key, holdKey, 0) > 0) then
                return
            end
            local n = #sItems
            if compactOn then
                ns.CompactBagsSection(label, sItems, kind or "flat", nil, nil, hint, nil, holdKey)
                return
            end
            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            hdr:SetWidth(gridW)
            hdr._label:SetText(label .. " (" .. n .. ")")
            if kind then
                ns.SetHeaderHint(hdr, hint)
                GetHeaderHideButton(hdr)
                hdr._hideBtn._dbKey = kind == "pinned" and "bagShowPinnedItems" or "bagShowRecentItems"
                hdr._hideBtn._tooltip = kind == "pinned" and "Hides Pinned Items. Re-show in settings."
                    or "Hides Recent Items. Re-show in settings."
                hdr._hideBtn:ClearAllPoints()
                hdr._hideBtn:SetPoint("RIGHT", hdr, "RIGHT", 0, 0)
                hdr._hideBtn:Show()
                local lineAnchor = hdr._hideBtn
                if kind == "recent" and BP().bagShowRecentClear == true
                   and EUI_Bags._recentItems and next(EUI_Bags._recentItems) then
                    lineAnchor = ShowRecentClearButton(hdr, hdr._hideBtn)
                end
                hdr._line:ClearAllPoints()
                hdr._line:SetPoint("LEFT", hdr._hint, "RIGHT", 6, 0)
                hdr._line:SetPoint("RIGHT", lineAnchor, "LEFT", -6, 0)
            end
            hdr:Show()
            curY = curY - 22
            for j, data in ipairs(sItems) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then  -- nil during combat (avoids minting tainted secure buttons)
                    btn:GetParent():SetParent(child)
                    local col = (j - 1) % columns
                    local row = math.floor((j - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns)
                end
            end
            local cells = holdOn and HoldPads(RenderEmptyPad, holdKey, n) or n
            if kind == "pinned" and AddCells() then
                -- The pin "+" cell, a regular empty slot with the "+" overlay on top
                slotIdx = slotIdx + 1
                local pinSlot = GetOrCreateSlot(slotIdx)
                if pinSlot then
                    pinSlot:GetParent():SetParent(child)
                    RenderButton(pinSlot, { bag = 0, slot = 0 }, slotIdx, cells % columns, math.floor(cells / columns),
                        startX, curY, columns)
                    local ov = GetOrCreatePinOverlay()
                    ov:SetParent(child)
                    ov:ClearAllPoints()
                    ov:SetAllPoints(pinSlot)
                    ov:Show()
                    cells = cells + 1
                end
            end
            local remainder = cells % columns
            local padCount = cells == 0 and columns or (remainder == 0 and 0 or columns - remainder)
            -- Cosmetic filler pads (see the group view)
            if padCount > 0 then RenderEmptyPad(cells, padCount) end
            curY = curY - (math.ceil((cells + padCount) / columns) * (W.slotSize + W.spacing)) - 6
        end
        -- Same switches as All Items: Show Pinned Items / Show Recent Items
        if #byGroup[-1] > 0 or (view.keepPinned and showPinned and pinnedSet) then
            RenderViewSection(EllesmereUI.L("Pinned Items"), byGroup[-1], "pinned",
                EllesmereUI.L("Middle Click to Add or Remove"))
        end
        if #byGroup[-2] > 0 or (view.keepRecent and BP().bagShowRecentItems ~= false and EUI_Bags._recentItems) then
            RenderViewSection(EllesmereUI.L("Recent Items"), byGroup[-2], "recent",
                EllesmereUI.L("Extra quickview display, your items are also in their category"))
        end
        for g = 1, nGroups + 1 do
            RenderViewSection(g <= nGroups and groups[g].name or view.otherName, byGroup[g <= nGroups and g or 0],
                nil, nil, holdOn and g <= nGroups and groups[g].key)
        end
        -- What Sell Junk sells stays ours: the Junk section, under the Junk category's name
        -- (junk exists only while the Junk Marker is on, when this refresh's classify pass
        -- has found that category); a held Junk block stays once sold
        if #byGroup[-3] > 0 or holdOn then
            local junkCat = EUI_CategoryManager:GetCategories()[EUI_CategoryManager._junkCatIdx]
            RenderViewSection(junkCat and junkCat.name or EUI_CategoryManager.JUNK_KEY, byGroup[-3], nil, nil, holdOn and ns.Hold.JUNK)
        end
    else
        if selectedGroupName then
            -- Group view: items split by member category with headers
            local cats = EUI_CategoryManager:GetCategories()
            local members = EUI_CategoryManager:GetGroupMembers(selectedGroupName)
            local headerIdx = 0
            local expSubIdx = 0
            local useSlotNest = armorySlotGrouping and IsGearOnlyGroup(selectedGroupName)

            -- Separated set children are members of their own, after the anchor
            if W:Cfg("bagSplitSetGearBySet") and not EUI_CategoryManager:FoldSetChildren(W) then
                local withSets = {}
                for _, mi in ipairs(members) do
                    withSets[#withSets + 1] = mi
                    if cats[mi] and cats[mi].isSetGear and not cats[mi].isEquipSet then
                        for i, c in ipairs(cats) do
                            if c.isEquipSet then withSets[#withSets + 1] = i end
                        end
                    end
                end
                members = withSets
            end
            local itemsByMember = {}
            for _, mi in ipairs(members) do itemsByMember[mi] = {} end
            -- Split-mode set children fold into their anchor member's section
            local anchorMi, childSet
            if EUI_CategoryManager:FoldSetChildren(W) then
                for _, mi in ipairs(members) do
                    if cats[mi] and cats[mi].isSetGear and not cats[mi].isEquipSet then anchorMi = mi; break end
                end
                if anchorMi then
                    childSet = {}
                    for i, c in ipairs(cats) do if c.isEquipSet then childSet[i] = true end end
                end
            end
            for _, data in ipairs(displayItems) do
                local ci = data.categoryIndex
                if ci and itemsByMember[ci] then
                    itemsByMember[ci][#itemsByMember[ci] + 1] = data
                elseif ci and childSet and childSet[ci] then
                    itemsByMember[anchorMi][#itemsByMember[anchorMi] + 1] = data
                end
            end

            -- A member not shown in this window has no section
            local winKey = W.key
            for _, mi in ipairs(members) do
                local memberCat = cats[mi]
                local memberItems = itemsByMember[mi] or {}
                local memberOff = EUI_CategoryManager:IsCategoryOff(memberCat, winKey)
                local drop = #memberItems == 0
                if drop then
                    local rule = memberCat and ns.CategoryEmptyRule and ns.CategoryEmptyRule(memberCat._defaultName)
                    if rule then drop = rule == "hide" else drop = hideEmpty end
                end
                local revealed = drop and not memberOff and EUI_CategoryManager:CanAssignToCategory(mi) and Revealed()
                if revealed then drop = false end
                local memberNest = useSlotNest and #memberItems > 0
                -- held: showing and nesting as at the hold's start
                local holdKey
                if holdOn then
                    -- a member without a category: its member index
                    holdKey = memberCat and memberCat._defaultName or ns.Hold.LABEL .. "?" .. mi
                    local mode = ns.Hold.Mode(W.key, holdKey, not drop and (memberNest and "slot" or "flat"), #memberItems)
                    if revealed then mode = "flat" end
                    drop, memberNest = not mode, mode == "slot" and useSlotNest
                end
                if not drop and not memberOff then

                if #memberItems > 0 then
                    PreCacheSortFields(memberItems)
                    table.sort(memberItems, VisualSortCompare)
                    memberItems = MergeDuplicates(memberItems)
                end

                if compactOn then
                    local aKey = EUI_CategoryManager:CanAssignToCategory(mi) and memberCat and memberCat._defaultName or nil
                    ns.CompactBagsSection(memberCat and ns.TintText(memberCat.name, memberCat._defaultName) or "?", memberItems,
                        memberNest and "slot" or "flat", aKey, nil, nil, nil, holdKey)
                else
                headerIdx = headerIdx + 1
                local hdr = GetOrCreateCatHeader(headerIdx)
                hdr:SetParent(child)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                hdr:SetWidth(gridW)
                hdr._label:SetText((memberCat and ns.TintText(memberCat.name, memberCat._defaultName) or "?") .. " (" .. #memberItems .. ")")
                hdr:Show()
                curY = curY - 22

                if memberNest then
                    local buckets = BuildSlotBuckets(memberItems)
                    if holdOn then HoldBuckets(buckets, holdKey) end
                    local showAssign = EUI_CategoryManager and EUI_CategoryManager:CanAssignToCategory(mi)
                    expSubIdx = RenderSlotBuckets(buckets, expSubIdx,
                        showAssign and memberCat and memberCat._defaultName)
                else
                for j, data in ipairs(memberItems) do
                    slotIdx = slotIdx + 1
                    local btn = GetOrCreateSlot(slotIdx)
                    if btn then
                        btn:GetParent():SetParent(child)
                        local col = (j - 1) % columns
                        local row = math.floor((j - 1) / columns)
                        RenderButton(btn, data, slotIdx, col, row, startX, curY, columns)
                    end
                end

                -- Assign "+" per member sub-section in group view, after held pads
                local memberItemCount = #memberItems
                if holdOn then memberItemCount = HoldPads(RenderEmptyPad, holdKey, memberItemCount) end
                if EUI_CategoryManager and EUI_CategoryManager:CanAssignToCategory(mi) and AddCells() then
                    local aIdx = memberItemCount + 1
                    slotIdx = slotIdx + 1
                    local aSlot = GetOrCreateSlot(slotIdx)
                    if aSlot then  -- nil during combat (avoids minting tainted secure buttons)
                        aSlot:GetParent():SetParent(child)
                        local col = (aIdx - 1) % columns
                        local row = math.floor((aIdx - 1) / columns)
                        RenderButton(aSlot, { bag = 0, slot = 0 }, slotIdx, col, row, startX, curY, columns)
                        local aOv = GetOrCreateAssignOverlay()
                        aOv._assignCatKey = memberCat._defaultName
                        aOv:SetParent(child)
                        aOv:ClearAllPoints()
                        aOv:SetAllPoints(aSlot)
                        aOv:Show()
                        memberItemCount = memberItemCount + 1
                    end
                end

                local remainder = memberItemCount % columns
                local padCount
                if memberItemCount == 0 then padCount = columns
                elseif remainder == 0 then padCount = 0
                else padCount = columns - remainder end
                -- Cosmetic filler pads -- never clamp to free bag slots (see above).
                if padCount > 0 then
                    RenderEmptyPad(memberItemCount, padCount)
                end

                local totalInSection = memberItemCount + math.max(padCount, 0)
                local sectionRows = math.ceil(totalInSection / columns)
                curY = curY - (sectionRows * (W.slotSize + W.spacing)) - 6

                end -- slot nest vs flat grid

                end -- compact vs grid

                end -- hideEmpty guard
            end
        else
            -- Single category view: header + flat grid with empty padding
            local cats = EUI_CategoryManager:GetCategories()
            local selCat = cats[selectedCategoryIndex]
            if #displayItems > 0 then
                if not (selCat and selCat.isRecent) then
                    PreCacheSortFields(displayItems)
                    table.sort(displayItems, VisualSortCompare)
                end
                if selCat and selCat.isRecent then displayItems = RecentGainedItems(displayItems) end
                displayItems = MergeDuplicates(displayItems)
                if selCat and selCat.isRecent then table.sort(displayItems, RecentCompare) end
            end
            local headerName = selCat and selCat.name
            if headerName then
                local headerIdx = 1
                local hdr = GetOrCreateCatHeader(headerIdx)

                -- "Rename | Change Icon | Delete" over a category the user made or
                -- a default one: the sidebar menu's asks, by the open category's key
                if not hdr._catLinksFrame then
                    hdr._catLinksFrame = ns.BuildCategoryLinks(child, (hdr:GetFrameLevel() or 1) + 1)
                end

                -- Position the links above the header, then the header below
                if selCat and not selCat.isEquipSet and not selCat.isVirtual then
                    local ef = hdr._catLinksFrame
                    ns.LayoutCategoryLinks(ef, EUI_CategoryManager:CanDisableCategory(selCat))
                    ef:SetParent(child)
                    ef:ClearAllPoints()
                    ef:SetPoint("TOPRIGHT", child, "TOPLEFT", startX + gridW, curY)
                    ef:SetWidth(gridW)
                    ef:Show()
                    curY = curY - 18
                elseif hdr._catLinksFrame then
                    hdr._catLinksFrame:Hide()
                end

                -- Compact draws the name as the group's label instead
                if not compactOn then
                hdr:SetParent(child)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                hdr:SetWidth(gridW)
                hdr._label:SetText(ns.TintText(headerName, selCat._defaultName) .. " (" .. #displayItems .. ")")
                -- Pinned / Recent: their hint shows while the label is hovered
                if selCat and selCat.isPinned then
                    ns.SetHeaderHint(hdr, EllesmereUI.L("Middle Click to Add or Remove"))
                elseif selCat and selCat.isRecent then
                    ns.SetHeaderHint(hdr, EllesmereUI.L("Extra quickview display, your items are also in their category"))
                end
                hdr:Show()
                curY = curY - 22
                end -- grid header
            end

            local itemCount = #displayItems
            local useSlotNest = armorySlotGrouping
                and selCat and IsArmoryGearCategory(selCat)
                and itemCount > 0
            -- held: nesting as at the hold's start (empty then: as now)
            local holdKey
            if holdOn then
                holdKey = selCat and selCat._defaultName or ns.Hold.LABEL
                useSlotNest = ns.Hold.Mode(W.key, holdKey, itemCount > 0 and (useSlotNest and "slot" or "flat"), itemCount) == "slot"
                    and armorySlotGrouping
            end

            if compactOn then
                local aKey
                if useSlotNest and selectedCategoryIndex > 0
                   and EUI_CategoryManager:CanAssignToCategory(selectedCategoryIndex) then
                    aKey = selCat._defaultName
                end
                -- The grid header's Pinned / Recent hint, on the label's hover
                local hint
                if selCat and selCat.isPinned then
                    hint = EllesmereUI.L("Middle Click to Add or Remove")
                elseif selCat and selCat.isRecent then
                    hint = EllesmereUI.L("Extra quickview display, your items are also in their category")
                end
                ns.CompactBagsSection(selCat and ns.TintText(headerName, selCat._defaultName) or headerName or "", displayItems, useSlotNest and "slot" or "flat", aKey, true, hint, selCat and selCat.isReagentBag, holdKey)
            elseif useSlotNest then
                local expSubIdx = 0
                local buckets = BuildSlotBuckets(displayItems)
                if holdOn then HoldBuckets(buckets, holdKey) end
                local showAssign = selectedCategoryIndex > 0
                    and EUI_CategoryManager
                    and EUI_CategoryManager:CanAssignToCategory(selectedCategoryIndex)
                expSubIdx = RenderSlotBuckets(buckets, expSubIdx,
                    showAssign and selCat and selCat._defaultName)
            else
            for i, data in ipairs(displayItems) do
                slotIdx = slotIdx + 1
                local btn = GetOrCreateSlot(slotIdx)
                if btn then
                    btn:GetParent():SetParent(child)
                    local col = (i - 1) % columns
                    local row = math.floor((i - 1) / columns)
                    RenderButton(btn, data, slotIdx, col, row, startX, curY, columns, nil, selCat and selCat.isReagentBag)
                end
            end
            if holdOn then itemCount = HoldPads(RenderEmptyPad, holdKey, itemCount) end

            local remainder = itemCount % columns
            local padCount
            if itemCount == 0 then
                padCount = columns
            elseif remainder == 0 then
                padCount = 0
            else
                padCount = columns - remainder
            end
            -- Cosmetic filler pads -- never clamp to free bag slots (see above).
            if padCount > 0 then
                RenderEmptyPad(itemCount, padCount)
            end

            local totalItems = itemCount + math.max(padCount, 0)
            local gridRows = math.ceil(totalItems / columns)
            curY = curY - (gridRows * (W.slotSize + W.spacing))
            end -- slot nest vs flat grid
        end
    end

    -- Compact: pack and draw the groups this pass collected
    if compactOn then
        slotIdx, curY = ns.CompactBagsPlace(child, startX, curY, columns, slotIdx)
    end

    -- Hide slots that were not rendered this pass
    for i = slotIdx + 1, #itemSlots do
        local btn = itemSlots[i]
        if btn then btn:GetParent():Hide() end
    end
    if holdOn then wipe(holdCells); wipe(holdSection) end
    return curY
end
