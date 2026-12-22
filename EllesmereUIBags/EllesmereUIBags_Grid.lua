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

local EUI = EllesmereUI
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end
local GetItemInfo = C_Item.GetItemInfo
local GetItemQualityColor = C_Item.GetItemQualityColor

local SLOT_SIZE, SPACING = ns.SLOT_SIZE, ns.SPACING
ns.OnSlotMetrics(function(m) SLOT_SIZE, SPACING = m[1], m[2] end)
-- W: the window this pass lays out (RenderGridView sets it). Its pools
-- (_itemSlots, _catHeaders, _expSubHeaders, _emptyPads) and layout state are
-- its own, as both windows can be open at once
local W = EUI_Bags
local _itemDragFrame = ns.itemDragFrame
local QUEST_BORDER_COLOR = ns.QUEST_BORDER_COLOR
local QualityBorderColor = ns.QualityBorderColor
local BagsItemUnusable = ns.BagsItemUnusable
local GetFont = ns.GetFont

-- Equipment set name label, bottom-center; shared by bag and bank buttons.
-- Lazy FontString: built on the first name, cleared on nil (pooled buttons).
function ns.PaintSetName(btn, name)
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
        btn.SetNameText:SetFont(GetFont(), BP().bagSetNameFontSize or 9, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
    end
    btn.SetNameText:SetText(name)
end
local GetCatTitleSize = ns.GetCatTitleSize
local SetBagFont = ns.SetBagFont
local CreateInsetBorder = ns.CreateInsetBorder
local SetInsetBorderColor = ns.SetInsetBorderColor
local SetInsetBorderThickness = ns.SetInsetBorderThickness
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
local function AppendSection(slots, source, bag, includeBag)
    for _, item in ipairs(source) do
        if (bag == nil or item.bag == bag) and (not includeBag or includeBag(item.bag)) then
            slots[#slots + 1] = item
        end
    end
end
local function BagSectionSlots(items, empties, bag, includeBag)
    local slots = {}
    AppendSection(slots, items, bag, includeBag)
    local used = #slots
    AppendSection(slots, empties, bag, includeBag)
    table.sort(slots, BySlot)
    return slots, used
end
ns.BagSectionSlots = BagSectionSlots

-- Section label for a bag ID (MultiBag grid and list)
function ns.BagDisplayName(bag)
    if bag == 0 then return EllesmereUI.L("Backpack") end
    if bag == 5 then return EllesmereUI.L("Reagent Bag") end
    local invID = C_Container.ContainerIDToInventoryID(bag)
    local link = invID and GetInventoryItemLink("player", invID)
    return (link and GetItemInfo(link)) or EllesmereUI.Lf("Bag %d", bag)
end

-- The bags' slot views (OneBag, MultiBag): the section a container's slots go
-- in, nil for none. MultiBag: a section per bag. OneBag: the main bags as one
-- ("main"); a WoW Forever special bag (ns.SpecialBags) and the reagent bag keep
-- their own. The keyring (WoW Forever's Keyring category) is no bag of either.
-- Each window sorts its own containers (win.SlotSection) and names the sections.
function EUI_Bags.SlotSection(bag, isMulti)
    if bag < 0 then return nil end
    if isMulti or bag == 5 then return bag end
    local special = ns.SpecialBags()
    if special and special[bag] then return bag end
    return "main"
end
-- a section's name (the List view's title) and its title with counts (the grid's)
function EUI_Bags.SlotSectionName(key)
    if key == "main" then return EllesmereUI.L("Main Bags") end
    return ns.BagDisplayName(key)
end
function EUI_Bags.SlotSectionLabel(key, filled, total)
    if key == "main" then return EllesmereUI.Lf("Main Bags (%d / %d)", filled, total) end
    if key == 5 then return EllesmereUI.Lf("Reagent Bag (%d / %d)", filled, total) end
    return ns.BagDisplayName(key) .. " (" .. filled .. " / " .. total .. ")"
end

-- A window's slot-view sections in its containers' order: keys, and sectionOf
-- (container -> its section's key)
local function SlotSectionKeys(win, isMulti)
    local keys, sectionOf, seen = {}, {}, {}
    for _, c in ipairs(win.Containers()) do
        local key = win.SlotSection(c.bag, isMulti)
        if key ~= nil then
            sectionOf[c.bag] = key
            if not seen[key] then
                seen[key] = true
                keys[#keys + 1] = key
            end
        end
    end
    return keys, sectionOf
end
ns.SlotSectionKeys = SlotSectionKeys

-- The sections' slots: each { key, slots (items and empties in slot order), filled }
local function SlotSections(win, items, empties, isMulti)
    local keys, sectionOf = SlotSectionKeys(win, isMulti)
    local list, byKey = {}, {}
    for i, key in ipairs(keys) do
        local sec = { key = key, slots = {}, filled = 0 }
        list[i], byKey[key] = sec, sec
    end
    for _, d in ipairs(items) do
        local sec = byKey[sectionOf[d.bag]]
        if sec then
            sec.slots[#sec.slots + 1] = d
            sec.filled = sec.filled + 1
        end
    end
    for _, d in ipairs(empties) do
        local sec = byKey[sectionOf[d.bag]]
        if sec then sec.slots[#sec.slots + 1] = d end
    end
    for _, sec in ipairs(list) do table.sort(sec.slots, BySlot) end
    return list
end

local ArmorySlotGroupingEnabled = ns.ArmorySlotGroupingEnabled
local IsArmoryGearCategory = ns.IsArmoryGearCategory
local IsGearOnlyGroup = ns.IsGearOnlyGroup
local function GetOrCreateCatHeader(i) return ns.GetOrCreateCatHeader(i, W) end
local function GetOrCreateExpSubHeader(i) return ns.GetOrCreateExpSubHeader(i, W) end
local ShowRecentClearButton = ns.ShowRecentClearButton
local GetOrCreatePinOverlay = ns.GetOrCreatePinOverlay
local GetOrCreateAssignOverlay = ns.GetOrCreateAssignOverlay
local ResetAssignOverlays = ns.ResetAssignOverlays

-------------------------------------------------------------------------------
--  Slot Factory
-------------------------------------------------------------------------------
-- win: the window whose pool to take from (the pass's when nil)
local function GetOrCreateSlot(idx, win)
    win = win or W
    local itemSlots = win._itemSlots
    if itemSlots[idx] then return itemSlots[idx] end
    -- a read-only window (the offline view) makes its own display buttons
    if win.MakeSlot then
        itemSlots[idx] = win.MakeSlot()
        return itemSlots[idx]
    end
    -- NEVER CreateFrame a secure ContainerFrameItemButtonTemplate in combat -- a button
    -- born in combat is tainted (UseContainerItem() -> ADDON_ACTION_FORBIDDEN in M+/Delves).
    -- Pre-warmed pool covers normal counts; past it, callers skip the slot until PLAYER_REGEN_ENABLED
    -- builds it (_poolShort).
    if InCombatLockdown() then win._poolShort = true; return nil end

    local slotParent = CreateFrame("Frame", nil, win)
    ns.SizeSlot(slotParent)
    local btn = CreateFrame("ItemButton", nil, slotParent, "ContainerFrameItemButtonTemplate")
    btn._euiBagSlot = true
    ns.PinItemButton(btn, win)
    btn:SetAllPoints(slotParent)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:HookScript("OnDragStart", function()
        _itemDragFrame:Show()
    end)
    -- the window's own clicks (the bags': EUI_Bags.HookSlot)
    win.HookSlot(btn)

    local textOverlay = ns.SkinItemButton(btn, { anchorIcon = true, cooldownFont = true })
    local countSize = BP().bagCountFontSize or 11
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
    local p = BP()
    local quality = info.quality or 1
    SetItemButtonDesaturated(btn, info.isLocked
        or (p.bagDesaturateJunkItems == true and (quality == 0 or markerJunk)) or false)
    PaintJunkCoin(btn, markerJunk and (p.bagShowJunkCoin == true or EUI_Bags._junkMode) or false)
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
    local pitch = SLOT_SIZE + SPACING
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", x + col * pitch, y - row * pitch)
end
ns.PlaceGridSlot = PlaceGridSlot

local function RenderBagSection(parent, header, label, slots, columns, x, y, paint)
    local pitch = SLOT_SIZE + SPACING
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
ns.RenderBagSection = RenderBagSection

-- reagentSection: the button sits in a Reagent Bag section (no Reagent Bag Icon there)
local function RenderButton(btn, data, _, col, row, startX, currentY, _, interactiveEmpties, reagentSection)
    local parent = btn:GetParent()
    if W.PaintItem then
        PlaceGridSlot(parent, col, row, startX, currentY)
        parent:Show()
        W.PaintItem(btn, data)
        return
    end
    PlaceGridSlot(parent, col, row, startX, currentY)
    parent:Show()
    btn:Show()

    btn:SetID(data.slot or 0)
    parent:SetID(data.bag or 0)
    -- the category it is drawn in (the customization panel's item tags)
    btn._catIdx = data.categoryIndex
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
            -- The OneBag / MultiBag bag sections (interactiveEmpties) hold bag 5 only in their Reagent Bag section.
            -- A Recent Items picked-up entry (_recentGained) stands for every stack of its item, in any bag: no badge.
            PaintReagentBadge(btn, badgeStyle and data.bag == 5 and not data._recentGained
                and not (reagentSection or interactiveEmpties))
        end

        -- Search misses, and a pinned item in a OneBag / MultiBag bag section
        -- (the interactive slot sections) while Dim Items in OneBag/MultiBag
        -- is on: its bright copy sits in the Pinned Items section.
        local filtered = data.info.isFiltered or (interactiveEmpties and data._pinDim) or false
        btn:SetAlpha(filtered and 0.2 or 1)
        if btn._textOverlay then btn._textOverlay:SetAlpha(filtered and 0.2 or 1) end

        local iType = data._giType

        -- Item Level + Upgrade Rank (gear only)
        if btn.ItemLevelText then
            if data._isGear then
                local showIlvl = BP().showItemlevelInBags ~= false
                if showIlvl then
                    btn.ItemLevelText:SetText(data._giIlvl or "")
                    -- Track color + rank (pre-cached on data table)
                    local r, g, b
                    local rankText = data._giTrackRank or ""
                    local trackColor = data._giTrackColor
                    if BP().itemlevelUseCustomColor and BP().itemlevelCustomColor then
                        r, g, b = BP().itemlevelCustomColor.r, BP().itemlevelCustomColor.g, BP().itemlevelCustomColor.b
                    elseif trackColor then
                        r, g, b = trackColor.r, trackColor.g, trackColor.b
                    else
                        r, g, b = GetItemQualityColor(data._giQuality or 1)
                    end
                    btn.ItemLevelText:SetTextColor(r, g, b, 1)
                    local countFS = btn.Count
                    if countFS and BP().bagShowTrackRank and rankText ~= "" then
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
               and BP().bagDisplayBindType then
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
            local rankShown = data._setName and data._isGear and BP().bagShowTrackRank
                and BP().showItemlevelInBags ~= false
                and (data._giTrackRank or "") ~= ""
            ns.PaintSetName(btn, not rankShown and data._setName or nil)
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
            if BagsItemUnusable(data.bag, data.slot, data.itemLink, data.info.itemID) then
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
        local showDim = W == EUI_Bags and not data._isWarbound and ns.WarbandShown()
        if showDim and not btn._warbankDim then
            local dimFrame = CreateFrame("Frame", nil, btn)
            dimFrame:SetAllPoints()
            -- Above the text overlay (+3); ns.PinItemButton moves it with the button
            dimFrame:SetFrameLevel(btn:GetFrameLevel() + 6)
            local dim = dimFrame:CreateTexture(nil, "OVERLAY")
            dim:SetAllPoints()
            dim:SetColorTexture(0, 0, 0, 0.75)
            dimFrame:Hide()
            btn._warbankDim = dimFrame
        end
        if btn._warbankDim then btn._warbankDim:SetShown(showDim) end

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
    hb = CreateFrame("Button", nil, hdr)
    hb:SetSize(30, 16)
    hb._fs = hb:CreateFontString(nil, "OVERLAY")
    SetBagFont(hb._fs, 9)
    hb._fs:SetAllPoints()
    hb._fs:SetText(EllesmereUI.L("Hide"))
    hb._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
    hb:SetScript("OnEnter", function(self)
        self._fs:SetTextColor(1, 1, 1, 0.9)
        EUI.ShowWidgetTooltip(self, self._tooltip)
    end)
    hb:SetScript("OnLeave", function(self)
        self._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        EUI.HideWidgetTooltip()
    end)
    hb:SetScript("OnClick", function(self)
        BP()[self._dbKey] = false
        self:GetParent()._win:RefreshInventory()  -- the header's window
    end)
    hdr._hideBtn = hb
    return hb
end

-- The category view's "Rename | Change Icon | Delete" links, built once (one
-- frame, kept on the first header). A click asks about the open category
-- through the sidebar menu's own asks.
function ns.BuildCategoryLinks(parent, level)
    local ef = CreateFrame("Frame", nil, parent)
    ef:SetHeight(16)
    ef:SetFrameLevel(level)
    ef._win = W  -- built by its window's pass (one per window)
    local function Click(self)
        local ci = ef._win.GetSelection()
        local cat = ci and ci > 0 and EUI_CategoryManager:GetCategories()[ci]
        if cat then self._ask(cat._defaultName) end
    end
    local function Link(text, ask, r, g, b)
        local btn = CreateFrame("Button", nil, ef)
        btn._fs = btn:CreateFontString(nil, "OVERLAY")
        SetBagFont(btn._fs, 10)
        btn._fs:SetText(text)
        btn._fs:SetTextColor(0.5, 0.5, 0.5, 0.7)
        -- the link is as wide as its text, which differs per language
        btn:SetAllPoints(btn._fs)
        btn._ask = ask
        btn:SetScript("OnEnter", function(s) s._fs:SetTextColor(r, g, b, 1) end)
        btn:SetScript("OnLeave", function(s) s._fs:SetTextColor(0.5, 0.5, 0.5, 0.7) end)
        btn:SetScript("OnClick", Click)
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
if not EUI_Bags._emptyPads then EUI_Bags._emptyPads = {} end
-- Pads placed this pass (the grid pass resets it; Compact places its pads after the grid's)
local _emptyPadIdx = 0

local function GetOrCreateEmptyPad(idx)
    local pads = W._emptyPads
    if pads[idx] then return pads[idx] end
    local f = CreateFrame("Frame", nil, W)
    ns.SizeSlot(f)
    f:EnableMouse(false)
    f._bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f._bg:SetAllPoints()
    ns.SetSlotBackgroundTexture(f._bg, false)
    f._bg:SetAlpha(0.35)
    CreateInsetBorder(f, true)
    SetInsetBorderColor(f, 0, 0, 0, 0.3)
    pads[idx] = f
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

-- A folded All Items section shows its header alone (ns.SectionCollapsed,
-- shared with the List display). Its header's label folds and unfolds it.
-- COLLAPSE_ARROW: after a folded header's text, so folding does not move its name
local COLLAPSE_ARROW = " |TInterface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-right.png:10:10|t"
-- An item on the cursor is not a fold: in the bags, one from outside goes
-- where a drop on the window puts it (the label covers the drop layer)
local function CollapseDrop(self)
    if GetCursorInfo() ~= "item" then return false end
    if self:GetParent()._win == EUI_Bags and ns.PlaceExternalCursorItem then ns.PlaceExternalCursorItem() end
    return true
end
local function CollapseOnClick(self)
    if CollapseDrop(self) then return end
    ns.SetSectionCollapsed(self._key, not ns.SectionCollapsed(self._key))
    for _, w in ipairs(ns.Windows or { EUI_Bags }) do
        if w:IsVisible() and w.RefreshInventory then w:RefreshInventory() end
    end
    -- a read-only window is not in ns.Windows
    local win = self:GetParent()._win
    if win.readOnly then win.Repaint() end
end
local function CollapseOnEnter(self)
    self:GetParent()._label:SetAlpha(0.8)
    EUI.ShowWidgetTooltip(self, ns.SectionCollapsed(self._key)
        and EllesmereUI.L("Click to expand.")
        or EllesmereUI.L("Click to collapse."))
end
local function CollapseOnLeave(self)
    self:GetParent()._label:SetAlpha(1)
    EUI.HideWidgetTooltip()
end
local function ShowCollapseButton(hdr, key, collapsed)
    local b = hdr._collapseBtn
    if not b then
        b = CreateFrame("Button", nil, hdr)
        b:SetPoint("TOPLEFT", hdr._label, "TOPLEFT", 0, 2)
        b:SetPoint("BOTTOMRIGHT", hdr._label, "BOTTOMRIGHT", 0, -2)
        b:SetScript("OnClick", CollapseOnClick)
        b:SetScript("OnReceiveDrag", CollapseDrop)
        b:SetScript("OnEnter", CollapseOnEnter)
        b:SetScript("OnLeave", CollapseOnLeave)
        hdr._collapseBtn = b
    end
    b._key = key
    b:Show()
    if collapsed then hdr._label:SetText((hdr._label:GetText() or "") .. COLLAPSE_ARROW) end
end

-- whether the window laid out folds the set categories into Item Set Gear
local function FoldSets() return EUI_CategoryManager:FoldSetChildren(W.key == "bank") end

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
function ns.RenderGridView(win, tempItems, displayItems, emptySlots, child, columns, gridW, gridPadX, showPinned, pinnedSet)
    W = win
    ns.UseSlotTables(win)
    local itemSlots = win._itemSlots
    local selectedCategoryIndex, selectedGroupName = win.GetSelection()
    -- a virtual view's selection (nil for every other view): its own branch below
    local view = EUI_CategoryManager:GetViewByIndex(selectedCategoryIndex)
    junkOn = EUI_CategoryManager:IsJunkMarkerEnabled()
    compactOn = win.IsCompactMode() == true
    -- Held groups keep their cells, freed cells stay as pads
    local holdOn = ns.Hold.active[win.key]
    if holdOn and not holdCells then holdCells, holdSection = {}, {} end
    ReadReagentBadge()

    -- 5. Render grid into scroll child
    for _, btn in pairs(itemSlots) do
        if btn.ProfessionQualityOverlay then btn.ProfessionQualityOverlay:SetAlpha(0) end
        if btn.IconOverlay then btn.IconOverlay:SetAlpha(0); btn.IconOverlay:Hide() end
        if btn.IconOverlay2 then btn.IconOverlay2:SetAlpha(0); btn.IconOverlay2:Hide() end
    end
    if win._emptyPads then
        for _, pad in pairs(win._emptyPads) do pad:Hide() end
    end
    local catTitleSize = GetCatTitleSize()
    local catHeaders = win._catHeaders
    for _, hdr in pairs(catHeaders) do
        hdr:Hide(); hdr._hint:SetText("")
        if hdr._hintText then ns.SetHeaderHint(hdr, nil) end
        if hdr._hideBtn then hdr._hideBtn:Hide() end
        if hdr._clearBtn then hdr._clearBtn:Hide() end
        if hdr._collapseBtn then
            hdr._collapseBtn:Hide()
        end
        hdr._line:ClearAllPoints()
        hdr._line:SetPoint("LEFT", hdr._hint, "RIGHT", 6, 0)
        hdr._line:SetPoint("RIGHT", hdr, "RIGHT", -SPACING, 0)
        SetBagFont(hdr._label, catTitleSize)
        SetBagFont(hdr._hint, catTitleSize - 1)
    end
    -- The category view's Rename | Change Icon | Delete row sits on the scroll
    -- child, outside its header; the single category view shows it again when needed
    do
        local links = catHeaders[1] and catHeaders[1]._catLinksFrame
        if links then links:Hide() end
    end
    for _, sh in pairs(win._expSubHeaders) do
        sh:Hide()
    end
    if win == EUI_Bags and EUI_Bags._pinOverlayBtn then EUI_Bags._pinOverlayBtn:Hide() end
    ResetAssignOverlays(win)

    -- Items position relative to scroll child (startX = padding only, no sidebar offset)
    local startX = gridPadX + 5
    local curY = -6
    local slotIdx = 0
    if compactOn then ns.CompactBagsBegin(holdOn, win) end

    _emptyPadIdx = 0
    -- Fill Rows With Empty Slots: off, the cosmetic row-filler pads keep their
    -- room but draw nothing (a held block's freed cells still show)
    local fillRows = BP().bagFillRowPads ~= false
    -- the "+" cells: placed, or left out while hidden (Show + Cells); a
    -- read-only window has none
    local plusOn = not win.readOnly and ns.PlusCellsPlaced()
    if not win.readOnly then ns.plusLaidOut = plusOn end

    local function RenderEmptyPad(itemCount, padCount)
        for p = 1, padCount do
            _emptyPadIdx = _emptyPadIdx + 1
            local pad = GetOrCreateEmptyPad(_emptyPadIdx)
            pad:SetParent(child)
            pad:ClearAllPoints()
            local totalIdx = itemCount + p
            local col = (totalIdx - 1) % columns
            local row = math.floor((totalIdx - 1) / columns)
            pad:SetPoint("TOPLEFT", startX + (col * (SLOT_SIZE + SPACING)), curY - (row * (SLOT_SIZE + SPACING)))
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
        if padCount > 0 and fillRows then
            RenderEmptyPad(n, padCount)
        end
        local totalInBlock = n + math.max(padCount, 0)
        local blockRows = math.ceil(totalInBlock / columns)
        curY = curY - (blockRows * (SLOT_SIZE + SPACING))
    end

    -- The assign "+" after a block RenderItemBlock drew (cells: its cells): on
    -- the items' last row, else on a row of its own
    local function PlaceAssignAfter(cells, key)
        if not plusOn then return end
        local remainder = cells % columns
        if remainder ~= 0 or cells == 0 then
            curY = curY + (SLOT_SIZE + SPACING)
        end
        slotIdx = slotIdx + 1
        local assignSlot = GetOrCreateSlot(slotIdx)
        if assignSlot then
            assignSlot:GetParent():SetParent(child)
            RenderButton(assignSlot, { bag = 0, slot = 0 }, slotIdx,
                remainder, 0, startX, curY, columns)
            local overlay = GetOrCreateAssignOverlay()
            overlay._assignCatKey = key
            overlay:SetParent(child)
            overlay:ClearAllPoints()
            overlay:SetAllPoints(assignSlot)
            overlay:Show()
        end
        curY = curY - (SLOT_SIZE + SPACING)
    end

    -- Compact Sub-Sections: small buckets (equip slots, expansions, a split
    -- group's categories) side by side. Reuses the existing slot, sub-header,
    -- empty-pad, and assignment pools; only the coordinates differ from the
    -- full-row path. A bucket's own assignKey and reagent win over the args.
    local armorySlotGrouping = ArmorySlotGroupingEnabled()
    local RenderCompactBuckets
    if not compactOn and BP().bagCompactArmorySlotGroups then
        RenderCompactBuckets = function(buckets, subHeaderIdx, assignCatKey, reagentSection)
            local stride = SLOT_SIZE + SPACING
            local usableWidth = columns * stride - SPACING
            local headerGap = 18
            local titleGap = 20
            local epsilon = 0.5
            local categoryGap = math.max(8, SPACING * 3)
            local gapKey = holdOn and holdSection[buckets]
            if gapKey then gapKey = gapKey .. ns.Hold.GAP end
            -- with the "+" cells left out, a bucket kept only for its "+" has no cells
            if not plusOn then
                local kept = {}
                for _, b in ipairs(buckets) do
                    if (holdOn and holdCells[b] or #b.items) > 0 then kept[#kept + 1] = b end
                end
                buckets = kept
            end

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
                bucket._assignKey = plusOn and (bucket.assignKey or (index == 1 and assignCatKey)) or nil
                local itemCount = cells + (bucket._assignKey and 1 or 0)
                local span = math.min(columns, itemCount)
                local bucketWidth = span * stride - SPACING
                bucket._compactHeader = header
                bucket._compactItemCount = itemCount
                bucket._compactSpan = span
                bucket._compactRows = math.ceil(itemCount / span)
                bucket._compactWidth = bucketWidth
                bucket._compactLabelW = 0

                if itemCount <= columns then
                    local textW = header._label:GetStringWidth() or 0
                    if gapKey then textW = ns.Hold.LabelW(text, textW, math.max(8, catTitleSize - 2)) end
                    categoryGap = math.max(categoryGap, textW + 6 - bucketWidth)
                    bucket._compactLabelW = textW
                end
            end
            -- held: the gap the hold started with
            if gapKey then categoryGap = ns.Hold.PlanW(W.key, gapKey, categoryGap) end

            -- Units: a bucket alone, or a split group's category (its first bucket's
            -- unit: size, title header). A category that fits on one row keeps its
            -- buckets together under its title; one that does not gets a full-width
            -- title over its own rows
            local units, banded = {}, false
            local i = 1
            while i <= #buckets do
                local spec = buckets[i].unit
                local unit = { first = i, last = math.min(#buckets, i + (spec and spec.size or 1) - 1),
                    title = spec and spec.title }
                local width, multi = 0, false
                for k = unit.first, unit.last do
                    local b = buckets[k]
                    if b._compactRows > 1 then multi = true end
                    width = width + (k > unit.first and categoryGap or 0) + b._compactWidth
                end
                if unit.title then
                    width = math.max(width, (unit.title._label:GetStringWidth() or 0) + 30)
                end
                unit.width = width
                unit.fits = not multi and width <= usableWidth + epsilon
                unit.boxed = unit.fits and (unit.title ~= nil or unit.last > unit.first)
                if unit.boxed and unit.title then banded = true end
                units[#units + 1] = unit
                i = unit.last + 1
            end
            local band = banded and titleGap or 0

            -- the row's filler pads from padFrom (the right edge of its last cells)
            local function RenderPadsAt(itemTop, padFrom)
                if not fillRows then return end
                local usedWidth = padFrom
                local padCount = math.floor((usableWidth - usedWidth + epsilon) / stride)
                for index = 1, padCount do
                    _emptyPadIdx = _emptyPadIdx + 1
                    local pad = GetOrCreateEmptyPad(_emptyPadIdx)
                    pad:SetParent(child)
                    pad:ClearAllPoints()
                    pad:SetPoint("TOPLEFT", child, "TOPLEFT",
                        startX + usedWidth + SPACING + (index - 1) * stride, itemTop)
                    ns.PaintSlotBackground(pad._bg, 0.35)
                    pad:Show()
                end
            end

            -- a bucket's label at top, its items under it
            local function PlaceBucket(bucket, x, top)
                local span = bucket._compactSpan
                local itemTop = top - headerGap
                local header = bucket._compactHeader
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", child, "TOPLEFT", startX + x, top)
                header:SetWidth(math.max(1, bucket._compactWidth))
                header:Show()

                for itemIndex, data in ipairs(bucket.items) do
                    slotIdx = slotIdx + 1
                    local btn = GetOrCreateSlot(slotIdx)
                    if btn then
                        btn:GetParent():SetParent(child)
                        local col = (itemIndex - 1) % span
                        local row = math.floor((itemIndex - 1) / span)
                        RenderButton(btn, data, slotIdx, col, row,
                            startX + x, itemTop, columns, nil, bucket.reagent or reagentSection)
                    end
                end
                if holdOn then
                    for c = #bucket.items + 1, holdCells[bucket] do
                        PlaceEmptyPad(child, startX + x + ((c - 1) % span) * stride,
                            itemTop - math.floor((c - 1) / span) * stride)
                    end
                end

                if bucket._assignKey then
                    slotIdx = slotIdx + 1
                    local assignSlot = GetOrCreateSlot(slotIdx)
                    if assignSlot then
                        assignSlot:GetParent():SetParent(child)
                        local itemIndex = (holdOn and holdCells[bucket] or #bucket.items) + 1
                        local col = (itemIndex - 1) % span
                        local row = math.floor((itemIndex - 1) / span)
                        RenderButton(assignSlot, { bag = 0, slot = 0 }, slotIdx, col, row,
                            startX + x, itemTop, columns)
                        local overlay = GetOrCreateAssignOverlay()
                        overlay._assignCatKey = bucket._assignKey
                        overlay:SetParent(child)
                        overlay:ClearAllPoints()
                        overlay:SetAllPoints(assignSlot)
                        overlay:Show()
                    end
                end
            end

            local rowTop = curY
            -- usedWidth: the row's room so far (a title wider than its cells
            -- included); padFrom: where its last cells end, the pads' start
            local usedWidth, padFrom = 0, 0
            local rowItemRows = 0

            -- pads the row and moves under it (rowBand: its title band)
            local function EndRow(rowBand)
                if usedWidth > 0 then
                    RenderPadsAt(rowTop - rowBand - headerGap, padFrom)
                    rowTop = rowTop - rowBand - headerGap - rowItemRows * stride
                end
                usedWidth, padFrom, rowItemRows = 0, 0, 0
            end

            -- Multi-row buckets always begin on a fresh row. Smaller buckets
            -- share a row for as long as the next one still fits.
            local function PackBucket(bucket, rowBand)
                local bucketWidth = bucket._compactWidth
                local itemRows = bucket._compactRows
                local startOffset = usedWidth > 0 and usedWidth + categoryGap or 0
                -- it fits when its cells and its label do (a label wider than
                -- its cells would run past the window's edge)
                local needW = math.max(bucketWidth, bucket._compactLabelW)
                if usedWidth > 0
                    and (startOffset + needW > usableWidth + epsilon or itemRows > 1) then
                    EndRow(rowBand)
                    startOffset = 0
                end
                PlaceBucket(bucket, startOffset, rowTop - rowBand)
                usedWidth = startOffset + bucketWidth
                padFrom = startOffset + bucket._compactWidth
                rowItemRows = math.max(rowItemRows, itemRows)
                if itemRows > 1 then
                    local remainder = bucket._compactItemCount % columns
                    if remainder > 0 then
                        local lastRowWidth = remainder * stride - SPACING
                        RenderPadsAt(rowTop - rowBand - headerGap - (itemRows - 1) * stride,
                            lastRowWidth)
                    end
                    rowTop = rowTop - rowBand - headerGap - itemRows * stride
                    usedWidth, padFrom, rowItemRows = 0, 0, 0
                end
            end

            for _, unit in ipairs(units) do
                if unit.boxed then
                    local startOffset = usedWidth > 0 and usedWidth + categoryGap or 0
                    if usedWidth > 0 and startOffset + unit.width > usableWidth + epsilon then
                        EndRow(band)
                        startOffset = 0
                    end
                    if unit.title then
                        unit.title:ClearAllPoints()
                        unit.title:SetPoint("TOPLEFT", child, "TOPLEFT", startX + startOffset, rowTop)
                        unit.title:SetWidth(unit.width + SPACING)
                        unit.title:Show()
                    end
                    local x = startOffset
                    for k = unit.first, unit.last do
                        local b = buckets[k]
                        PlaceBucket(b, x, rowTop - band)
                        padFrom = x + b._compactWidth
                        x = x + b._compactWidth + categoryGap
                    end
                    usedWidth = startOffset + unit.width
                    rowItemRows = math.max(rowItemRows, 1)
                elseif unit.title then
                    EndRow(band)
                    unit.title:ClearAllPoints()
                    unit.title:SetPoint("TOPLEFT", child, "TOPLEFT", startX, rowTop)
                    unit.title:SetWidth(gridW)
                    unit.title:Show()
                    rowTop = rowTop - titleGap
                    for k = unit.first, unit.last do PackBucket(buckets[k], 0) end
                    EndRow(0)
                else
                    PackBucket(buckets[unit.first], band)
                end
            end
            EndRow(band)

            curY = rowTop - 6
            return subHeaderIdx
        end
    end

    -- Sub-sections under a section's header: a sub-header and its items each,
    -- or packed (Compact Sub-Sections). The "+" goes after the first bucket's
    -- items, or after each bucket that has its own assignKey
    local RenderBuckets
    if not compactOn then
        RenderBuckets = function(buckets, subHeaderIdx, assignCatKey, reagentSection)
            if RenderCompactBuckets then
                return RenderCompactBuckets(buckets, subHeaderIdx, assignCatKey, reagentSection)
            end

            local assignShown = false
            for _, bucket in ipairs(buckets) do
                local cells = holdOn and holdCells[bucket] or #bucket.items
                if cells > 0 or (plusOn and bucket.assignKey) then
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
                    RenderItemBlock(bucket.items, bucket.reagent or reagentSection, cells)

                    local aKey = bucket.assignKey
                    if not aKey and not assignShown then aKey = assignCatKey end
                    if aKey then
                        assignShown = true
                        PlaceAssignAfter(cells, aKey)
                    end
                end
            end
            curY = curY - 6
            return subHeaderIdx
        end
    end


    if selectedCategoryIndex == -1 or selectedCategoryIndex == -2 then
        -- OneBag/MultiBag: Pinned Items (display-only) + bag section(s) + Reagent Bag. OneBag
        -- merges bags 0-4 into one "Main Bags" section, MultiBag renders one per bag; reuses tempItems + emptySlots instead of re-querying bags.
        local headerIdx = 0
        local isMulti = (selectedCategoryIndex == -2)

        -- Pinned Items quickview (display-only duplicates)
        local showPinnedOneBag = (BP().bagPinnedInOneBag ~= false) and showPinned
        if showPinnedOneBag then
            local pinItems = {}
            if pinnedSet then
                for _, d in ipairs(tempItems) do
                    if d.info and d.info.itemID and IsItemPinned(pinnedSet, d.itemLink, d.info.itemID) then
                        pinItems[#pinItems + 1] = d
                    end
                end
            end
            if #pinItems > 0 then pinItems = MergeDuplicates(pinItems) end
            if compactOn then
                ns.CompactBagsSection(EllesmereUI.L("Pinned Items"), pinItems, "pinned")
            else
            headerIdx = headerIdx + 1
            local pinHdr = GetOrCreateCatHeader(headerIdx)
            pinHdr:SetParent(child)
            pinHdr:ClearAllPoints()
            pinHdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            pinHdr:SetWidth(columns * (SLOT_SIZE + SPACING))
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
            if plusOn then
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
            if pinPadCount > 0 and fillRows then
                RenderEmptyPad(pinItemCount, pinPadCount)
            end
            local pinTotal = pinItemCount + pinPadCount
            local pinRows = math.ceil(pinTotal / columns)
            curY = curY - (pinRows * (SLOT_SIZE + SPACING)) - 6
            end -- compact vs grid
        end

        -- Recent Items quickview (display-only duplicates): the bags' own
        local showRecentOneBag = W == EUI_Bags and BP().bagRecentInOneBag == true
        local showRecent = BP().bagShowRecentItems ~= false
        if showRecentOneBag and showRecent then
            local recentItems = {}
            if W._recentItems then
                for _, d in ipairs(tempItems) do
                    if not d._pinnedOnly and W.IsRecentEntry(d) then
                        recentItems[#recentItems + 1] = d
                    end
                end
            end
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
            recHdr:SetWidth(columns * (SLOT_SIZE + SPACING))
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
               and W._recentItems and next(W._recentItems) then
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
            if recPadCount > 0 and fillRows then
                RenderEmptyPad(recItemCount, recPadCount)
            end
            local recTotal = recItemCount + recPadCount
            local recRows = math.ceil(recTotal / columns)
            curY = curY - (recRows * (SLOT_SIZE + SPACING)) - 6
            end -- compact vs grid
        end

        -- One section header + item grid for a slot list, advancing the shared
        -- curY/slotIdx/headerIdx upvalues (used by OneBag's "Main Bags" and MultiBag's per-bag sections).
        local function PaintBagSlot(data, col, row, x, y)
            slotIdx = slotIdx + 1
            local btn = GetOrCreateSlot(slotIdx)
            if btn then  -- nil during combat (avoids minting tainted secure buttons)
                btn:GetParent():SetParent(child)
                RenderButton(btn, data, slotIdx, col, row, x, y, columns, true)
            end
        end
        -- flush: no gap after it (the reagent bag's, the bags' last)
        local function RenderBagGrid(label, slotList, flush)
            if #slotList == 0 then return end
            if compactOn then ns.CompactBagsSlots(label, slotList); return end
            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            curY = RenderBagSection(child, hdr, label, slotList, columns, startX, curY, PaintBagSlot)
            if flush then curY = curY + 6 end
        end

        -- OneBag: the window's containers merged into its sections (the bags':
        -- Main Bags, then a WoW Forever special bag's own, then the Reagent
        -- Bag); MultiBag: a section per container. Each in slot order.
        for _, sec in ipairs(SlotSections(win, tempItems, emptySlots, isMulti)) do
            RenderBagGrid(win.SlotSectionLabel(sec.key, sec.filled, #sec.slots), sec.slots, sec.key == 5)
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
            if #itemsByCat[i] > 0 and not cats[i].groupName and not cats[i].isRecent then
                ApplySavedOrder(i, itemsByCat[i])
            end
        end
        -- Merge duplicates after ordering so first-in-visual-order wins
        for i = 1, #cats do
            if #itemsByCat[i] > 1 then itemsByCat[i] = MergeDuplicates(itemsByCat[i]) end
        end

        -- Build render sections: ungrouped = individual, grouped = merged under group name
        local renderedGroups = {}
        local headerIdx = 0
        local expSubIdx = 0

        -- tintKey: the color key of a section with no category to file into (Pinned / Recent Items)
        local function RenderSection(sectionName, sectionItems, isUserCreated, showPinAdd, alwaysShow, assignCatIdx, nestByExpansion, reagentSection, tintKey)
            local itemCount = #sectionItems
            local drop = itemCount == 0 and not isUserCreated and not showPinAdd and not alwaysShow
            if drop and not holdOn then return end

            local useSlotNest = armorySlotGrouping
                and IsGearOnlyGroup(sectionName)
                and itemCount > 0
                and not showPinAdd
                and not alwaysShow

            local useExpNest = nestByExpansion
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
                if not mode then return end
                useSlotNest, useExpNest = mode == "slot" and armorySlotGrouping, mode == "exp"
            end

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

            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            hdr:SetWidth(gridW)
            hdr._label:SetText(tinted .. " (" .. itemCount .. ")")
            -- Foldable: a category not in a group, or a group (its members fold with it)
            local collapseKey = tintCat and not showPinAdd and not alwaysShow
                and (tintCat.groupName == sectionName and "group:" .. sectionName or tintCat._defaultName) or nil
            local collapsed = collapseKey and ns.SectionCollapsed(collapseKey)
            if collapseKey then ShowCollapseButton(hdr, collapseKey, collapsed) end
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
                   and W._recentItems and next(W._recentItems) then
                    lineAnchor = ShowRecentClearButton(hdr, hdr._hideBtn)
                end
                hdr._line:ClearAllPoints()
                hdr._line:SetPoint("LEFT", hdr._hint, "RIGHT", 6, 0)
                hdr._line:SetPoint("RIGHT", lineAnchor, "LEFT", -6, 0)
            end
            hdr:Show()
            curY = curY - 22
            if collapsed then curY = curY - 4; return end

            if useSlotNest then
                local buckets = BuildSlotBuckets(sectionItems)
                if holdOn then HoldBuckets(buckets, holdKey) end
                if #buckets > 0 then
                    local showAssign = assignCatIdx and EUI_CategoryManager
                        and EUI_CategoryManager:CanAssignToCategory(assignCatIdx)
                    local cats = showAssign and EUI_CategoryManager:GetCategories()
                    local assignCat = cats and cats[assignCatIdx]
                    expSubIdx = RenderBuckets(buckets, expSubIdx,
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
                    local aCat = showAssign and EUI_CategoryManager:GetCategories()[assignCatIdx]
                    expSubIdx = RenderBuckets(buckets, expSubIdx, aCat and aCat._defaultName, reagentSection)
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
            if showPinAdd and plusOn then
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
            if plusOn and assignCatIdx and EUI_CategoryManager
               and EUI_CategoryManager:CanAssignToCategory(assignCatIdx) then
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
            if padCount > 0 and fillRows then
                RenderEmptyPad(itemCount, padCount)
            end

            local totalInSection = itemCount + math.max(padCount, 0)
            local sectionRows = math.ceil(totalInSection / columns)
            curY = curY - (sectionRows * (SLOT_SIZE + SPACING)) - 6
        end

        local hiddenSet = BP().bagHiddenInAllItems or {}
        -- A turned-off category shows no section (its items are in the catch-all's)
        local dc = BP().bagDisabledCategories
        -- Separated set categories (Split Set Gear by Set's Separate Sets in Bags) draw
        -- right after their Item Set Gear anchor's section. With the anchor in a group,
        -- a split group has them as members after the anchor; a merged one has them before
        -- its section when no category that is on comes before the anchor in it, else after
        -- it. They hide with the anchor (a set category's own index is fixed until the
        -- list is built again).
        -- nest: their anchor's section's Nest by Expansion
        local function RenderSetSections(nest)
            if FoldSets() then return end
            for si, sc in ipairs(cats) do
                if sc.isEquipSet and not EUI_CategoryManager:IsCategoryOff(sc, dc) then
                    RenderSection(sc.name, itemsByCat[si] or {}, false, nil, nil, si, nest)
                end
            end
        end

        -- Split Groups by Category: the group's header, then its categories as
        -- sub-sections. When one of them nests (slots, expansions), each gets a
        -- header line and its own sub-sections. owner: each item's member.
        -- Returns false to draw the group merged (nothing shows, or held so)
        local function RenderSplitGroup(group, members, merged, owner, nest)
            local byMember = {}
            for _, data in ipairs(merged) do
                local mi = owner[data]
                local list = byMember[mi]
                if not list then list = {}; byMember[mi] = list end
                list[#list + 1] = data
            end
            local shown, anyNest, visible = {}, false, false
            for _, mi in ipairs(members) do
                local mc = cats[mi]
                if mc and not EUI_CategoryManager:IsCategoryOff(mc, dc) then
                    local items = byMember[mi] or {}
                    local m = {
                        cat = mc, items = items,
                        how = (armorySlotGrouping and IsArmoryGearCategory(mc) and "slot") or (nest and "exp") or "flat",
                        assign = plusOn and EUI_CategoryManager:CanAssignToCategory(mi) and mc._defaultName or nil,
                    }
                    -- an empty one shows only for its placed "+" (one it keeps when empty)
                    m.show = #items > 0 or (m.assign ~= nil and not ns.DropsWhenEmpty(mc))
                    if m.how ~= "flat" then anyNest = true end
                    if m.show then visible = true end
                    shown[#shown + 1] = m
                end
            end
            local holdKey = holdOn and ns.Hold.NAME .. group
            if holdKey then
                if ns.Hold.Mode(W.key, holdKey, visible and "split", #merged) ~= "split" then return false end
            elseif not visible then
                return false
            end

            headerIdx = headerIdx + 1
            local hdr = GetOrCreateCatHeader(headerIdx)
            hdr:SetParent(child)
            hdr:ClearAllPoints()
            hdr:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
            hdr:SetWidth(gridW)
            hdr._label:SetText(ns.TintText(EUI_CategoryManager:GroupDisplayName(group), "group:" .. group)
                .. " (" .. #merged .. ")")
            -- folded: the header alone, as RenderSection's
            local folded = ns.SectionCollapsed("group:" .. group)
            ShowCollapseButton(hdr, "group:" .. group, folded)
            hdr:Show()
            curY = curY - 22
            if folded then curY = curY - 4; return true end

            if not anyNest then
                local buckets = {}
                for _, m in ipairs(shown) do
                    if m.show then
                        buckets[#buckets + 1] = { sortKey = m.cat._defaultName, items = m.items,
                            label = ns.TintText(m.cat.name, m.cat._defaultName),
                            assignKey = m.assign, reagent = m.cat.isReagentBag }
                    end
                end
                if holdOn then HoldBuckets(buckets, holdKey) end
                expSubIdx = RenderBuckets(buckets, expSubIdx)
                return true
            end

            -- Compact Sub-Sections: one packing, each category a unit that keeps
            -- its sub-sections together under its title
            if RenderCompactBuckets then
                local all = {}
                for _, m in ipairs(shown) do
                    local n = #m.items
                    local key = holdOn and m.cat._defaultName
                    local how = m.show and m.how
                    if key then how = ns.Hold.Mode(W.key, key, how, n) end
                    if how == "slot" and not armorySlotGrouping then how = "flat" end
                    local name = ns.TintText(m.cat.name, m.cat._defaultName)
                    local arr
                    if how and how ~= "flat" then
                        arr = how == "slot" and BuildSlotBuckets(m.items) or BuildExpansionBuckets(m.items)
                        if key then HoldBuckets(arr, key) end
                        if #arr == 0 then how = "flat" end
                    end
                    if how == "flat" then
                        arr = { { sortKey = 0, label = name, items = m.items } }
                        if key then HoldBuckets(arr, key) end
                        if (holdOn and holdCells[arr[1]] or n) == 0 and not m.assign then how = nil end
                    end
                    if how then
                        for _, b in ipairs(arr) do
                            b.unit, b.assignKey, b.reagent = nil, nil, m.cat.isReagentBag
                        end
                        arr[1].assignKey = m.assign
                        if how ~= "flat" then
                            headerIdx = headerIdx + 1
                            local t = GetOrCreateCatHeader(headerIdx)
                            t:SetParent(child)
                            t._label:SetText(name .. " (" .. n .. ")")
                            SetBagFont(t._label, math.max(8, catTitleSize - 1))
                            arr[1].unit = { size = #arr, title = t }
                        end
                        for _, b in ipairs(arr) do all[#all + 1] = b end
                    end
                end
                if holdOn then holdSection[all] = holdKey end
                expSubIdx = RenderBuckets(all, expSubIdx)
                return true
            end

            for _, m in ipairs(shown) do
                local n = #m.items
                local key = holdOn and m.cat._defaultName
                local how = m.show and m.how
                if key then how = ns.Hold.Mode(W.key, key, how, n) end
                if how == "slot" and not armorySlotGrouping then how = "flat" end
                local buckets
                if how and how ~= "flat" then
                    buckets = how == "slot" and BuildSlotBuckets(m.items) or BuildExpansionBuckets(m.items)
                    if key then HoldBuckets(buckets, key) end
                    if #buckets == 0 then how = "flat" end
                end
                if how then
                    headerIdx = headerIdx + 1
                    local sh = GetOrCreateCatHeader(headerIdx)
                    sh:SetParent(child)
                    sh:ClearAllPoints()
                    sh:SetPoint("TOPLEFT", child, "TOPLEFT", startX, curY)
                    sh:SetWidth(gridW)
                    sh._label:SetText(ns.TintText(m.cat.name, m.cat._defaultName) .. " (" .. n .. ")")
                    SetBagFont(sh._label, math.max(8, catTitleSize - 1))
                    sh:Show()
                    curY = curY - 20
                    if how == "flat" then
                        local cells = key and ns.Hold.Cells(W.key, key, n) or n
                        RenderItemBlock(m.items, m.cat.isReagentBag, cells)
                        if m.assign then PlaceAssignAfter(cells, m.assign) end
                        curY = curY - 6
                    else
                        expSubIdx = RenderBuckets(buckets, expSubIdx, m.assign, m.cat.isReagentBag)
                    end
                end
            end
            return true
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
                    RenderSection(cat.name, pinItems, false, true, nil, nil, nil, nil, cat._defaultName)
                end
            elseif cat.isRecent then
                -- Recent Items: display-only duplicate (items also appear in their normal category)
                if W._recentItems
                   and (BP().bagShowRecentItems ~= false) then
                    local recentItems = {}
                    for _, data in ipairs(displayItems) do
                        if not data._pinnedOnly and W.IsRecentEntry(data) then
                            recentItems[#recentItems + 1] = data
                        end
                    end
                    if #recentItems > 0 then
                        recentItems = RecentGainedItems(recentItems)
                        recentItems = MergeDuplicates(recentItems)
                        table.sort(recentItems, RecentCompare)
                    end
                    RenderSection(EllesmereUI.L("Recent Items"), recentItems, false, false, true, nil, nil, nil, cat._defaultName)
                end
            elseif cat.groupName then
                if not renderedGroups[cat.groupName] then
                    renderedGroups[cat.groupName] = true
                    if not hiddenSet[cat.groupName] then
                        local members = EUI_CategoryManager:GetGroupMembers(cat.groupName)
                        -- Split Groups by Category: each item's member
                        local owner = not compactOn and ns.SplitGroup(cat.groupName) and {} or nil
                        -- the Item Set Gear anchor while its sets are separated and on
                        local anchor
                        if not FoldSets() then
                            for _, mi in ipairs(members) do
                                local mc = cats[mi]
                                if mc.isSetGear then
                                    if not EUI_CategoryManager:IsCategoryOff(mc, dc) then anchor = mi end
                                    break
                                end
                            end
                        end
                        -- a split group: the sets are members of it
                        if owner and anchor then
                            local withSets = {}
                            for _, mi in ipairs(members) do
                                withSets[#withSets + 1] = mi
                                if mi == anchor then
                                    for i, c in ipairs(cats) do
                                        if c.isEquipSet then withSets[#withSets + 1] = i end
                                    end
                                end
                            end
                            members, anchor = withSets, nil
                        end
                        local merged = {}
                        for _, mi in ipairs(members) do
                            if itemsByCat[mi] then
                                for _, data in ipairs(itemsByCat[mi]) do
                                    merged[#merged + 1] = data
                                    if owner then owner[data] = mi end
                                end
                            end
                            -- The Item Set Gear anchor folds in its set children's items
                            if FoldSets() and cats[mi] and cats[mi].isSetGear and not cats[mi].isEquipSet then
                                for i, c in ipairs(cats) do
                                    if c.isEquipSet and itemsByCat[i] then
                                        for _, data in ipairs(itemsByCat[i]) do
                                            merged[#merged + 1] = data
                                            if owner then owner[data] = mi end
                                        end
                                    end
                                end
                            end
                        end
                        if #merged > 0 then
                            ApplySavedOrder(cat.groupName, merged)
                        end
                        -- Its "+" files into the first member that is on; a group
                        -- whose members are all off has no section
                        local firstOn = EUI_CategoryManager:FirstOnMember(cat.groupName, dc)
                        if firstOn then
                            local nest = ns.NestByExpansion(nil, cat.groupName)
                            -- first in the group: its sets lead it, and fold on their own
                            if anchor == firstOn then RenderSetSections(nest) end
                            if not (owner and RenderSplitGroup(cat.groupName, members, merged, owner, nest)) then
                                RenderSection(cat.groupName, merged, false, nil, nil, firstOn, nest)
                            end
                            -- after it: its sets fold with the group
                            if anchor and anchor ~= firstOn
                               and (compactOn or not ns.SectionCollapsed("group:" .. cat.groupName)) then
                                RenderSetSections(nest)
                            end
                        end
                    end
                end
            elseif cat.isEquipSet then
                -- Set children render inside their anchor's section, or right after it
                -- when separated (RenderSetSections), never at their own place
            else
                if not hiddenSet[cat._defaultName] and not EUI_CategoryManager:IsCategoryOff(cat, dc) then
                    local catItems = itemsByCat[ci] or {}
                    -- The Item Set Gear anchor folds in its set children's items
                    if cat.isSetGear and FoldSets() then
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
                    local isUserCreated = cat.isUserCreated
                    local nest = ns.NestByExpansion(cat._defaultName)
                    RenderSection(cat.name, catItems, isUserCreated, cat.isPinned, cat.isRecent, ci, nest, cat.isReagentBag)
                    -- (Compact folds nothing)
                    if cat.isSetGear and (compactOn or not ns.SectionCollapsed(cat._defaultName)) then RenderSetSections(nest) end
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
            elseif not kind and not (holdKey and ns.Hold.Cells(W.key, holdKey, 0) > 0) then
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
                   and W._recentItems and next(W._recentItems) then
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
            if kind == "pinned" and plusOn then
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
            if padCount > 0 and fillRows then RenderEmptyPad(cells, padCount) end
            curY = curY - (math.ceil((cells + padCount) / columns) * (SLOT_SIZE + SPACING)) - 6
        end
        -- Same switches as All Items: Show Pinned Items / Show Recent Items
        if #byGroup[-1] > 0 or (view.keepPinned and showPinned and pinnedSet) then
            RenderViewSection(EllesmereUI.L("Pinned Items"), byGroup[-1], "pinned",
                EllesmereUI.L("Middle Click to Add or Remove"))
        end
        if #byGroup[-2] > 0 or (view.keepRecent and BP().bagShowRecentItems ~= false and W._recentItems) then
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
            if BP().bagSplitSetGearBySet and not FoldSets() then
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
            if FoldSets() then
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

            local hideEmpty = BP().bagHideEmptyCategories ~= false
            -- A turned-off member shows no section
            local dc = BP().bagDisabledCategories
            for _, mi in ipairs(members) do
                local memberCat = cats[mi]
                local memberItems = itemsByMember[mi] or {}
                local drop = #memberItems == 0
                if drop then
                    local rule = memberCat and ns.CategoryEmptyRule and ns.CategoryEmptyRule(memberCat._defaultName)
                    if rule then drop = rule == "hide" else drop = hideEmpty end
                end
                local memberNest = useSlotNest and #memberItems > 0
                -- held: showing and nesting as at the hold's start
                local holdKey
                if holdOn then
                    -- a member without a category: its member index
                    holdKey = memberCat and memberCat._defaultName or ns.Hold.LABEL .. "?" .. mi
                    local mode = ns.Hold.Mode(W.key, holdKey, not drop and (memberNest and "slot" or "flat"), #memberItems)
                    drop, memberNest = not mode, mode == "slot" and useSlotNest
                end
                if not drop and not EUI_CategoryManager:IsCategoryOff(memberCat, dc) then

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
                    expSubIdx = RenderBuckets(buckets, expSubIdx,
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
                if plusOn and EUI_CategoryManager and EUI_CategoryManager:CanAssignToCategory(mi) then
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
                if padCount > 0 and fillRows then
                    RenderEmptyPad(memberItemCount, padCount)
                end

                local totalInSection = memberItemCount + math.max(padCount, 0)
                local sectionRows = math.ceil(totalInSection / columns)
                curY = curY - (sectionRows * (SLOT_SIZE + SPACING)) - 6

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
                expSubIdx = RenderBuckets(buckets, expSubIdx,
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
            if padCount > 0 and fillRows then
                RenderEmptyPad(itemCount, padCount)
            end

            local totalItems = itemCount + math.max(padCount, 0)
            local gridRows = math.ceil(totalItems / columns)
            curY = curY - (gridRows * (SLOT_SIZE + SPACING))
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
