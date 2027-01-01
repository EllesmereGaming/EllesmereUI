if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Data.lua
--
--  Layout constants, the selection and item-panel state, the visual sort,
--  the expansion and armory buckets, the slot data pool with saved order
--  and swap detection, the slot pools and the Pawn arrows.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local GetItemInfo = C_Item.GetItemInfo
local GetItemInfoInstant = C_Item.GetItemInfoInstant
local EUI = EllesmereUI
local GetUpgradeTrack = EUI.GetUpgradeTrack

local BP, SetAnyItemPanelOpen = I.BP, I.SetAnyItemPanelOpen
local SetPaintedPanelOpen = I.SetPaintedPanelOpen

-------------------------------------------------------------------------------
--  Sidebar constants
-------------------------------------------------------------------------------
local SIDEBAR_W_EXPANDED  = 160
local SIDEBAR_W_COLLAPSED = 32
local SIDEBAR_BTN_H       = 26
local SIDEBAR_ICON_SIZE   = 18
local SIDEBAR_PAD         = 2
local SIDEBAR_INDENT      = 16
local HEADER_H            = 35
local FOOTER_H            = 28

-- Runtime state (never persisted; always "All" on load): 0 = All Items,
-- -1 = OneBag, -2 = MultiBag, >0 = category index
I.selectedCategoryIndex = 0

-- Invalidate categories after the equipment-set list changes (event or the
-- split-mode toggle): the rebuild shifts indices, "EquipSet:"..setID survives
-- renames
function EUI_Bags.InvalidateSetCategories()
    local mgr = _G.EUI_CategoryManager
    if mgr then ns.KeepSelections(function() mgr:OnEquipmentSetsChanged() end) end
end

-- Visual sort: quality desc > name > itemID > bag > slot; the bag+slot tiebreaker makes output deterministic (Lua 5.1 sort is unstable).
local _trackRank = EUI._TRACK_RANK
-- Gear category lookup: built lazily, maps catIdx -> true for gear categories
local _gearCatSet
I.gearCatSetSetters[#I.gearCatSetSetters + 1] = function(v) _gearCatSet = v end
local function IsGearCategory(catIdx)
    if not _gearCatSet then
        _gearCatSet = {}
        local cats = EUI_CategoryManager and EUI_CategoryManager:GetCategories()
        if cats then
            for i, cat in ipairs(cats) do
                if cat.isSetGear
                or (cat.types and (cat._defaultName == "Armor"
                    or cat._defaultName == "Weapons / Trinkets")) then
                    _gearCatSet[i] = true
                end
            end
        end
    end
    return _gearCatSet[catIdx]
end

-- Item panels (mail/trade/AH/vendor/bank/guildbank) take one bag slot at a time; a merged button
-- only hands over the slot behind it (3 merged mails would mail 1), so duplicates stay unmerged while any panel is open. bagMergeDuplicates disables merging outright.
local _openItemPanels = {}
local _anyItemPanelOpen = false
I.anyItemPanelOpenSetters[#I.anyItemPanelOpenSetters + 1] = function(v) _anyItemPanelOpen = v end
-- Returns true when the aggregate state flipped and the bags' view merges
-- (Merge Duplicates, or Recent Items showing picked-up amounts), so the caller
-- can refresh. A view that does not merge paints the same either way: its
-- painted state just follows, so neither this nor OnShow repaints.
-- A panel change ends a held bags layout: then true too.
local function SetItemPanelOpen(key, open)
    local refresh = ns.Hold and _openItemPanels[key] ~= (open or nil) and ns.Hold.ReleaseHeld("bags")
    _openItemPanels[key] = open or nil
    local any = next(_openItemPanels) ~= nil
    if any == _anyItemPanelOpen then return refresh end
    SetAnyItemPanelOpen(any)
    local bp = BP()
    local merges = bp.bagMergeDuplicates ~= false or bp.bagRecentShowGained == true
    if not merges then
        SetPaintedPanelOpen(any)
    elseif not any and not (bp.bagAutoSizeShrink == true and EUI_Bags.AutoSizeOn()) then
        -- The stacks merge again: a window that only grows while open starts over
        EUI_Bags:ResetLayoutWidths()
    end
    return merges or refresh
end

-- Pre-cache sort fields onto item data tables to avoid API calls in comparator.
-- The per-table _sortCached flag only covers repeats within one pass: every
-- physical-sort retry builds fresh item tables, so it re-ran GetItemInfo and
-- GetItemUpgradeInfo for every item on every pass. All five fields are pure
-- functions of the item link, so memo them on the link instead. Incomplete
-- item data (nil name) is never stored and still resolves on a later pass.
-- _sortGear stays per item: it follows the category, not the link. Returns true
-- when an item waits for its data (ns.WaitForItem): the window sorts again then.
local PreCacheSortFields
do
    local cache = {}
    local cacheCount = 0
    PreCacheSortFields = function(items)
        local waits = false
        -- each item's category Sort By (bagCategorySort, by category key)
        local sortMap = BP().bagCategorySort
        local cats = sortMap and EUI_CategoryManager and EUI_CategoryManager:GetCategories()
        -- _sortPos keeps the order strict while a Sort By is set: gear without
        -- one shares the first gear category's place, the rest keep their own
        local gearPos
        if cats then
            for i = 1, #cats do
                if IsGearCategory(i) then gearPos = i; break end
            end
        end
        for _, d in ipairs(items) do
            local c = cats and d.categoryIndex and cats[d.categoryIndex]
            d._sortMode = c and sortMap[c._defaultName] or nil
            if d.itemLink and not d._sortCached then
                local c = cache[d.itemLink]
                if not c then
                    local name, _, quality, ilvl, _, itemType = GetItemInfo(d.itemLink)
                    local rank = 0
                    if GetUpgradeTrack and _trackRank then
                        local _, color = GetUpgradeTrack(d.itemLink)
                        rank = color and _trackRank[color] or 0
                        local craftedColor = EUI.GetCraftedTrackColor(d.itemLink)
                        if craftedColor then
                            rank = _trackRank[craftedColor]
                            ilvl = C_Item.GetDetailedItemLevelInfo(d.itemLink) or ilvl
                        end
                    end
                    c = { name = name or "", quality = quality or 0, ilvl = ilvl or 0,
                          itemType = itemType or "", rank = rank, complete = name ~= nil }
                    if c.complete then
                        -- Links are per-item-instance, so the table would grow
                        -- with every distinct item seen in a session.
                        if cacheCount >= 4000 then wipe(cache); cacheCount = 0 end
                        cache[d.itemLink] = c
                        cacheCount = cacheCount + 1
                    end
                end
                d._sortName = c.name
                d._sortQuality = c.quality
                d._sortIlvl = c.ilvl
                d._sortType = c.itemType
                d._sortTrackRank = c.rank
                d._sortGear = d.categoryIndex and IsGearCategory(d.categoryIndex) or false
                if c.complete then d._sortCached = true
                elseif ns.ItemDataMissing(d.itemLink) and ns.WaitForItem(d.info and d.info.itemID) then waits = true end
            end
            d._sortPos = cats and (d._sortGear and not d._sortMode and gearPos or d.categoryIndex or 9999) or nil
        end
        return waits
    end
end

local function StackOf(d) return d._mergedCount or (d.info and d.info.stackCount) or 1 end

local function VisualSortCompare(a, b)
    -- Sort By set somewhere: places first, then the category's own order
    -- among its items (in a shared place the category with one goes first)
    local mode = a._sortMode
    if a._sortPos and b._sortPos then
        if a._sortPos ~= b._sortPos then return a._sortPos < b._sortPos end
        if (mode == nil) ~= (b._sortMode == nil) then return mode ~= nil end
    end
    if mode and a.categoryIndex == b.categoryIndex then
        if mode == "name" then
            if a._sortName ~= b._sortName then return a._sortName < b._sortName end
        elseif mode == "quality" then
            if a._sortQuality ~= b._sortQuality then return a._sortQuality > b._sortQuality end
        elseif mode == "ilvl" then
            if a._sortIlvl ~= b._sortIlvl then return a._sortIlvl > b._sortIlvl end
        elseif mode == "count" then
            local ac, bc = StackOf(a), StackOf(b)
            if ac ~= bc then return ac > bc end
        end
    end
    -- Gear sort: track (descending) > ilvl (descending) -- only for gear categories
    if a._sortGear and b._sortGear then
        if a._sortTrackRank ~= b._sortTrackRank then return a._sortTrackRank > b._sortTrackRank end
        if a._sortTrackRank > 0 and b._sortTrackRank > 0 then
            if a._sortIlvl ~= b._sortIlvl then return a._sortIlvl > b._sortIlvl end
        end
    end
    -- Category grouping; skipped for gear so track/ilvl win in merged gear groups
    local aCat = a.categoryIndex or 9999
    local bCat = b.categoryIndex or 9999
    if aCat ~= bCat and not (a._sortGear and b._sortGear) then return aCat < bCat end
    -- Sub-type grouping within merged categories (e.g. Professions vs Recipes)
    if a._sortType ~= b._sortType then return a._sortType < b._sortType end
    -- Fallback: rarity > name > itemID > bag:slot
    if a._sortQuality ~= b._sortQuality then return a._sortQuality > b._sortQuality end
    if a._sortName ~= b._sortName then return a._sortName < b._sortName end
    local ai = (a.info and a.info.itemID) or 0
    local bi = (b.info and b.info.itemID) or 0
    if ai ~= bi then return ai < bi end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-------------------------------------------------------------------------------
--  Expansion nesting (All Items view): ns.ItemExpansion + labels
-------------------------------------------------------------------------------
-- The game's own name for an expansion ID, in the client's language; the
-- fallbacks cover an ID this client has no name for.
local function ExpansionName(id)
    local name = _G["EXPANSION_NAME" .. id]
    if name and name ~= "" then return name end
    if id == 0 then return EllesmereUI.L("Classic") end
    if id == 11 then return "Midnight" end
    return EllesmereUI.Lf("Expansion %1$d", id)
end

-- whether the window being laid out shows a bank (ns.UseSlotTables): each item
-- under its own expansion there, and in slot order (the saved item orders are of
-- the bags' items)
local _inBank = false

-- sortKey: higher = newer expansion, shown first. Unknown / uncached last.
local function BuildExpansionBuckets(itemList)
    local byKey = {}
    for _, data in ipairs(itemList) do
        local link, id = data.itemLink, nil
        if link then
            id = ns.ItemExpansion(link, _inBank)
            if id == nil and ns.ItemDataMissing(link) then ns.WaitForItem(data.info and data.info.itemID) end
        end
        local sk = id or -999
        local b = byKey[sk]
        if not b then
            b = { sortKey = sk, label = id and ExpansionName(id) or UNKNOWN or EllesmereUI.L("Unknown"), items = {} }
            byKey[sk] = b
        end
        b.items[#b.items + 1] = data
    end
    local keys = {}
    for sk in pairs(byKey) do
        keys[#keys + 1] = sk
    end
    table.sort(keys, function(a, b) return a > b end)
    local out = {}
    for _, sk in ipairs(keys) do
        out[#out + 1] = byKey[sk]
    end
    return out
end

-------------------------------------------------------------------------------
--  Armory slot grouping: equip-slot sub-headers inside gear-only sidebar groups
-------------------------------------------------------------------------------
local IC_WEAPON = Enum.ItemClass.Weapon
local IC_ARMOR  = Enum.ItemClass.Armor

local function IsArmoryGearCategory(cat)
    if not cat then return false end
    if cat.isEquipSet then return true end
    if cat.isSetGear then return true end
    return cat._defaultName == "Weapons / Trinkets" or cat._defaultName == "Armor"
end

local function IsGearOnlyGroup(groupName)
    if not groupName or not EUI_CategoryManager then return false end
    local members = EUI_CategoryManager:GetGroupMembers(groupName)
    if not members or #members == 0 then return false end
    local cats = EUI_CategoryManager:GetCategories()
    if not cats then return false end
    for _, mi in ipairs(members) do
        if not IsArmoryGearCategory(cats[mi]) then return false end
    end
    return true
end

-- Constants hoisted out of the per-item path (built once at load).
local ARMORY_IDS = {
    wand     = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Wand) or 19,
    bow      = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Bows) or 2,
    gun      = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Guns) or 3,
    crossbow = (Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Crossbow) or 18,
    cosmetic = Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cosmetic,
}
-- equipSlot -> { sortKey, Blizzard global-string name for the label }
local ARMORY_ARMOR_SLOTS = {
    INVTYPE_HEAD      = { 10, "INVTYPE_HEAD" },
    INVTYPE_NECK      = { 20, "INVTYPE_NECK" },
    INVTYPE_SHOULDER  = { 30, "INVTYPE_SHOULDER" },
    INVTYPE_CLOAK     = { 40, "INVTYPE_CLOAK" },
    INVTYPE_CHEST     = { 50, "INVTYPE_CHEST" },
    INVTYPE_ROBE      = { 50, "INVTYPE_CHEST" },
    INVTYPE_BODY      = { 60, "INVTYPE_BODY" },
    INVTYPE_TABARD    = { 70, "INVTYPE_TABARD" },
    INVTYPE_WRIST     = { 80, "INVTYPE_WRIST" },
    INVTYPE_HAND      = { 90, "INVTYPE_HAND" },
    INVTYPE_WAIST     = { 100, "INVTYPE_WAIST" },
    INVTYPE_LEGS      = { 110, "INVTYPE_LEGS" },
    INVTYPE_FEET      = { 120, "INVTYPE_FEET" },
    INVTYPE_FINGER    = { 140, "INVTYPE_FINGER" },
    INVTYPE_TRINKET   = { 150, "INVTYPE_TRINKET" },
}

-- Sort key, label and name of an equip slot's group (no name: Other)
local function ArmorySlot(equipSlot, classID, subclassID)
    if classID == IC_ARMOR and ARMORY_IDS.cosmetic and subclassID == ARMORY_IDS.cosmetic then
        return 130, EllesmereUI.L("Cosmetic"), "Cosmetic"
    end
    if equipSlot == "INVTYPE_WEAPONOFFHAND" or equipSlot == "INVTYPE_HOLDABLE" or equipSlot == "INVTYPE_SHIELD" then
        return 180, EllesmereUI.L("OH"), "OH"
    end
    if classID == IC_WEAPON then
        if subclassID == ARMORY_IDS.wand then
            return 170, EllesmereUI.L("1H"), "1H"
        end
        if subclassID == ARMORY_IDS.bow or subclassID == ARMORY_IDS.gun or subclassID == ARMORY_IDS.crossbow then
            return 190, _G["INVTYPE_RANGED"] or EllesmereUI.L("Ranged"), "Ranged"
        end
        if equipSlot == "INVTYPE_2HWEAPON" then
            return 160, EllesmereUI.L("2H"), "2H"
        end
        if equipSlot == "INVTYPE_RANGED" or equipSlot == "INVTYPE_RANGEDRIGHT" then
            return 190, _G["INVTYPE_RANGED"] or EllesmereUI.L("Ranged"), "Ranged"
        end
        if equipSlot == "INVTYPE_WEAPON" or equipSlot == "INVTYPE_WEAPONMAINHAND" then
            return 170, EllesmereUI.L("1H"), "1H"
        end
    end
    local entry = ARMORY_ARMOR_SLOTS[equipSlot]
    if entry then
        return entry[1], _G[entry[2]] or equipSlot, entry[2]
    end
    return 999, EllesmereUI.L("Other")
end

-- The equip slot group an item is in, for the Equipment Slot condition (nil: none)
function ns.GearSlotKey(equipSlot, classID, subclassID)
    local _, _, key = ArmorySlot(equipSlot, classID, subclassID)
    return key
end

-- The groups that condition offers, in Group by Gear Slot's order: { key, label }
-- each, by position and by name (built once)
local _slotChoices
function ns.RuleSlotChoices()
    if _slotChoices then return _slotChoices end
    local list = {
        { order = 160, key = "2H", label = EllesmereUI.L("2H") }, { order = 170, key = "1H", label = EllesmereUI.L("1H") },
        { order = 180, key = "OH", label = EllesmereUI.L("OH") },
        { order = 190, key = "Ranged", label = _G["INVTYPE_RANGED"] or EllesmereUI.L("Ranged") },
    }
    for slot, entry in pairs(ARMORY_ARMOR_SLOTS) do
        if slot == entry[2] then list[#list + 1] = { order = entry[1], key = slot, label = _G[slot] or slot } end
    end
    if ARMORY_IDS.cosmetic and not EllesmereUI.IS_FOREVER then
        list[#list + 1] = { order = 130, key = "Cosmetic", label = EllesmereUI.L("Cosmetic") }
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    for _, c in ipairs(list) do c[1], c[2] = c.key, c.label end
    _slotChoices = list
    return list
end

-- Sort key + label for one item's equip slot. Item facts are fetched lazily
-- (GetItemInfoInstant, local client DB) and cached on the slot table -- the
-- refresh pre-cache deliberately does not fill them, so this runs only for
-- gear items and only while Group by Gear Slot is on (grid, Compact and the
-- List display's gear categories).
local function GetArmorySlotBucket(data)
    local equipSlot = data._equipSlot
    local classID = data._classID
    local subclassID = data._subclassID
    if data.itemLink and classID == nil then
        local _
        _, _, _, equipSlot, _, classID, subclassID = GetItemInfoInstant(data.itemLink)
        data._equipSlot, data._classID, data._subclassID = equipSlot, classID, subclassID
    end
    return ArmorySlot(equipSlot or "", classID, subclassID)
end

local function BuildSlotBuckets(itemList)
    local byKey = {}
    for _, data in ipairs(itemList) do
        local sk, label = GetArmorySlotBucket(data)
        local b = byKey[sk]
        if not b then
            b = { sortKey = sk, label = label, items = {} }
            byKey[sk] = b
        end
        b.items[#b.items + 1] = data
    end
    local keys = {}
    for sk in pairs(byKey) do
        keys[#keys + 1] = sk
    end
    table.sort(keys)
    local out = {}
    for _, sk in ipairs(keys) do
        local b = byKey[sk]
        if #b.items > 0 then
            PreCacheSortFields(b.items)
            table.sort(b.items, VisualSortCompare)
            out[#out + 1] = b
        end
    end
    return out
end

-------------------------------------------------------------------------------
--  Group by Item Property: one item fact, in place of the equip slot
-------------------------------------------------------------------------------
local PROPS = { "itemtype", "armortype", "quality", "track" }
local PROP_LAST = 1000000
ns.PROP_LAST = PROP_LAST

-- the saved choice as one this client has ("none" counts), else nil
function ns.ItemPropertyMode(v)
    if v == "none" then return v end
    if v == "track" and EUI.IS_FOREVER then return nil end
    for _, m in ipairs(PROPS) do if m == v then return v end end
end

function ns.ItemPropertyChoices()
    local names = { itemtype = EllesmereUI.L("Item Type"), armortype = EllesmereUI.L("Armor Type"),
        quality = EllesmereUI.L("Quality"), track = EllesmereUI.L("Upgrade Track") }
    local out = {}
    for _, m in ipairs(PROPS) do
        if ns.ItemPropertyMode(m) then out[#out + 1] = { m, names[m] } end
    end
    return out
end

-- Sort key (ascending) and label of an item's group. An item type's key is its
-- name: several item classes share one
function ns.ItemPropertyBucket(mode, data)
    local link = data.itemLink
    if not link then return PROP_LAST, EllesmereUI.L("Other") end
    if mode == "quality" then
        local q = data.info and data.info.quality or C_Item.GetItemQualityByID(link)
        if not q then return PROP_LAST, UNKNOWN or EllesmereUI.L("Unknown") end
        return 100 - q, _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q)
    end
    if mode == "track" then
        local key = EUI.GetUpgradeTrackKey(link)
        local rank = key and tIndexOf(ns.TRACK_ORDER, key)
        if not rank then return PROP_LAST, EllesmereUI.L("No Track") end
        local info = C_Item.GetItemUpgradeInfo(link)
        return -rank, info and info.trackString or key
    end
    local _, _, subType, _, _, classID, subclassID = GetItemInfoInstant(link)
    if not subType or subType == "" or (mode == "armortype" and classID ~= IC_ARMOR) then
        return PROP_LAST, EllesmereUI.L("Other")
    end
    if mode == "itemtype" then return subType, subType end
    -- Cloth to Plate first; the rest (shields, relics), then Miscellaneous
    if subclassID == 0 then return PROP_LAST - 1, subType end
    return subclassID <= 4 and subclassID or 100 + subclassID, subType
end

-- the same for an inner split (ns.InnerGroupBy)
function ns.InnerBucket(mode, data)
    if mode == "slot" then return GetArmorySlotBucket(data) end
    return ns.ItemPropertyBucket(mode, data)
end

local function PropertyBefore(a, b)
    a, b = a.sortKey, b.sortKey
    if (a == PROP_LAST) ~= (b == PROP_LAST) then return b == PROP_LAST end
    return a < b
end

local function BuildPropertyBuckets(items, mode)
    local byKey, out = {}, {}
    for _, data in ipairs(items) do
        local sk, label = ns.ItemPropertyBucket(mode, data)
        local b = byKey[sk]
        if not b then
            b = { sortKey = sk, label = label, items = {} }
            byKey[sk] = b
            out[#out + 1] = b
        end
        b.items[#b.items + 1] = data
    end
    table.sort(out, PropertyBefore)
    return out
end

-- How a section's items split: "exp", an inner split ("slot" or an item
-- property), or "exp/" .. that one (it inside each expansion: every bucket
-- carries its expansion as band)
function ns.BuildSubSections(items, how)
    local inner = how:match("^exp/(.+)$")
    local function Inner(list, mode)
        if mode == "slot" then return BuildSlotBuckets(list) end
        return BuildPropertyBuckets(list, mode)
    end
    if not inner and how ~= "exp" then return Inner(items, how) end
    local exps = BuildExpansionBuckets(items)
    if not inner then
        for _, e in ipairs(exps) do e.isExp = true end
        return exps
    end
    local out = {}
    for _, e in ipairs(exps) do
        for _, b in ipairs(Inner(e.items, inner)) do
            b.band, b.sortKey = e.label, e.sortKey .. "/" .. b.sortKey
            out[#out + 1] = b
        end
    end
    return out
end
local function AnyWithProperty(items, mode)
    for _, data in ipairs(items) do
        if ns.ItemPropertyBucket(mode, data) ~= PROP_LAST then return true end
    end
    return false
end
-- inner: ns.InnerGroupBy's answer, left out when none of items has that
-- property; exp: whether Group by Expansion is on
function ns.SubSectionMode(inner, exp, items)
    if inner and inner ~= "slot" and not AnyWithProperty(items, inner) then inner = nil end
    return inner and (exp and "exp/" .. inner or inner) or exp and "exp" or "flat"
end
-- whether a section's kind splits its items
function ns.SplitsItems(kind)
    return kind ~= nil and kind ~= "flat" and kind ~= "pinned" and kind ~= "recent"
end

local function ArmorySlotGroupingEnabled()
    if not BP().bagArmoryGroupBySlot then return false end
    local dc = BP().bagDisabledCategories
    return not (dc and dc["Armor"])
end

-- Compact Sub-Sections (the Grid's small sub-sections side by side), one
-- switch: "all" packs expansions, equip slots and a split group's categories
-- (bagCompactSubSections), "slots" the equip slots alone, while Group by Gear
-- Slot is on (bagCompactArmorySlotGroups, until the switch is used again).
-- nil: off
function ns.GetCompactSubSections()
    local p = BP()
    if p.bagCompactSubSections == true then return "all" end
    return p.bagCompactArmorySlotGroups == true and ArmorySlotGroupingEnabled() and "slots" or nil
end
function ns.SetCompactSubSections(on)
    local p = BP()
    on = on and true or false
    p.bagCompactSubSections, p.bagCompactArmorySlotGroups = on, on
end

-------------------------------------------------------------------------------
--  Slot data table pool (avoids ~200 table allocations per refresh)
-------------------------------------------------------------------------------
-- Each window keeps the tables its last pass handed out (win._slotTables, n
-- = how many): one window's pass never recycles what the other still shows.
-- _active: the list of the window being laid out (ns.UseSlotTables)
local _slotPool = {}
local _slotPoolN = 0
EUI_Bags._slotTables = { n = 0 }
local _active = EUI_Bags._slotTables

-- (showsBank: a saved view, of a bank's items)
local function UseSlotTables(win)
    if not win._slotTables then win._slotTables = { n = 0 } end
    _active = win._slotTables
    _inBank = win.key == "bank" or win.showsBank == true
end
ns.UseSlotTables = UseSlotTables

local function AcquireSlotTable()
    local t
    if _slotPoolN > 0 then
        t = _slotPool[_slotPoolN]
        _slotPool[_slotPoolN] = nil
        _slotPoolN = _slotPoolN - 1
        wipe(t)
    else
        t = {}
    end
    local a = _active
    a.n = a.n + 1
    a[a.n] = t
    return t
end

-------------------------------------------------------------------------------
--  Item data still loading: a pass that needs it (a rule, a sort by name, Group
--  by Expansion) notes the item, and its window lays out once more when it is
--  there. Listened to only while something waits, off again when the window hides
-------------------------------------------------------------------------------
local DATA_SETTLE = 0.2  -- after the last answer of a burst
local DATA_EVENTS = { "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }
-- the live window whose pass runs (ReleaseAllSlotTables to EndItemWait); nil in a
-- saved view, which has a watch of its own
local _waitWin

-- wait: item IDs the last pass needs; before: the pass before's; done: answered
-- (once each: what never loads must not lay the window out for ever)
local function NewItemWait(win)
    local d = { wait = {}, before = {}, done = {}, on = false }
    win._itemWait = d
    local f = CreateFrame("Frame")
    local function Listen(on)
        if on == d.on then return end
        d.on = on
        for _, e in ipairs(DATA_EVENTS) do
            if on then f:RegisterEvent(e) else f:UnregisterEvent(e) end
        end
    end
    d.Listen = Listen
    local function LayOut()
        if not win:IsVisible() then return end
        ns.Hold.events[win.key] = true  -- not the player's change: a held layout may stay
        win:RefreshInventory()
    end
    local function Settle()
        local left = d.last + DATA_SETTLE - GetTime()
        if left > 0.01 then C_Timer.After(left, Settle); return end
        d.armed = nil
        if InCombatLockdown() then ns.CombatQueue.Defer("bagsItemData:" .. win.key, LayOut) else LayOut() end
    end
    f:SetScript("OnEvent", function(_, _, itemID)
        if not (itemID and d.wait[itemID]) then return end
        d.wait[itemID], d.done[itemID] = nil, true
        d.last = GetTime()
        if d.armed then return end
        d.armed = true
        C_Timer.After(DATA_SETTLE, Settle)
    end)
    win:HookScript("OnHide", function()
        Listen(false)
        wipe(d.wait); wipe(d.before); wipe(d.done)
    end)
    return d
end

-- Notes an item whose data the running pass needs; returns whether it is waited for
function ns.WaitForItem(itemID)
    local win = _waitWin
    if not (win and itemID) then return false end
    local d = win._itemWait or NewItemWait(win)
    if d.done[itemID] then return false end
    if not d.wait[itemID] then
        d.wait[itemID] = true
        if not d.before[itemID] then C_Item.RequestLoadItemDataByID(itemID) end
    end
    return true
end

-- The pass is over: listen while it left something waiting
function ns.EndItemWait(win)
    if _waitWin == win then _waitWin = nil end
    local d = win._itemWait
    if d then d.Listen(next(d.wait) ~= nil and win:IsVisible()) end
end

-- win: the window starting a pass (its tables go back to the pool; the pass's
-- new ones are its own)
local function ReleaseAllSlotTables(win)
    UseSlotTables(win)
    _waitWin = not win.readOnly and win or nil
    local d = win._itemWait
    if d then d.wait, d.before = wipe(d.before), d.wait end
    local a = _active
    for i = 1, a.n do
        _slotPoolN = _slotPoolN + 1
        _slotPool[_slotPoolN] = a[i]
        a[i] = nil
    end
    a.n = 0
end

local function GetItemMergeKey(link)
    if not link or not link:find(":Player-", 1, true) then return link end
    -- Ignore the crafter GUID while keeping the item's quality and bonuses.
    return (link:gsub("(|Hitem:[^|]-):Player%-%d+%-%x+([:|])", "%1:%2", 1))
end

-- Reagent Bag Icon choices (bagReagentBadge, bagReagentBadgeSize).
local REAGENT_BADGES = {
    order = { "none",
              "goldleaf", "goldnugget", "goldhammer", "profession",
              "wqherbalism", "wqmining", "wqskinning", "wqalchemy", "wqtailoring", "wqleatherworking",
              "wqenchanting", "wqblacksmithing", "wqengineering" },
    styles = {
        goldleaf         = { atlas = "Professions_Tracking_Herb", label = "Golden Leaf" },
        goldnugget       = { atlas = "Professions_Tracking_Ore", label = "Gold Nugget" },
        goldhammer       = { atlas = "Professions-Crafting-Orders-Icon", label = "Golden Hammer" },
        profession       = { atlas = "profession", label = "Profession" },
        wqherbalism      = { atlas = "worldquest-icon-herbalism", label = "Herbalism" },
        wqmining         = { atlas = "worldquest-icon-mining", label = "Mining" },
        wqskinning       = { atlas = "worldquest-icon-skinning", label = "Skinning" },
        wqalchemy        = { atlas = "worldquest-icon-alchemy", label = "Alchemy" },
        wqtailoring      = { atlas = "worldquest-icon-tailoring", label = "Tailoring" },
        wqleatherworking = { atlas = "worldquest-icon-leatherworking", label = "Leatherworking" },
        wqenchanting     = { atlas = "worldquest-icon-enchanting", label = "Enchanting" },
        wqblacksmithing  = { atlas = "worldquest-icon-blacksmithing", label = "Blacksmithing" },
        wqengineering    = { atlas = "worldquest-icon-engineering", label = "Engineering" },
    },
}
ns.BAG_REAGENT_BADGES = REAGENT_BADGES  -- also read by EllesmereUIBags_Grid.lua and the Bags options page
-- Reagent bag keys of one MergeDuplicates call while a Reagent Bag Icon is on (reused)
local _seenReag = {}

-- Whether a split keeps this slot out of its item's merged stack (marks:
-- EUI_Bags._unmergedLinks). By merge key: the slots its pieces were placed in,
-- or true for every stack, when a piece went to the cursor.
local function KeptApart(marks, key, data)
    local m = marks and key and marks[key]
    return m == true or (m and m[data.bag * 1000 + data.slot]) or false
end

-- Merge duplicate non-gear items within an already-ordered list.
-- Must run AFTER ApplySavedOrder so the first occurrence in visual order wins.
-- Returns a new list; the caller's tables are NEVER modified. A merged winner is
-- replaced in the returned list by a pooled, display-only shallow copy carrying
-- the aggregate in _mergedCount. Invariant: only those copies ever carry
-- _mergedCount, which is also the "already a copy" test below. If anyone ever
-- writes _mergedCount back onto a canonical slot table, both break.
-- The result must not outlive the render pass that produced it: the copies come
-- from the slot pool and are recycled by ReleaseAllSlotTables on the next refresh.
local function MergeDuplicates(items)
    -- Record what this paint was built with, so the bags OnShow can tell that
    -- the state changed while they were hidden and repaint (see OnShow).
    SetPaintedPanelOpen(_anyItemPanelOpen)
    if _anyItemPanelOpen or BP().bagMergeDuplicates == false then return items end
    -- Session-only unmerge marks (EUI_Bags._unmergedLinks, keyed by merge key,
    -- GetItemMergeKey above, not by link: set by the split dialog, wiped when
    -- the bags close or are sorted, never persisted): a split's pieces stay
    -- apart, so they are visible in these views.
    local unmerged = EUI_Bags._unmergedLinks
    -- Painted-with-marks state, the same job _paintedPanelOpen does: the bags
    -- OnShow repaints when the marks were wiped by the close that hid them.
    EUI_Bags._paintedUnmerged = (unmerged ~= nil and next(unmerged) ~= nil) or nil
    local seen = {}
    -- Reagent Bag Icon on: reagent bag stacks merge only with each other.
    local seenReag = REAGENT_BADGES.styles[BP().bagReagentBadge] and wipe(_seenReag) or seen
    local out = {}
    for _, data in ipairs(items) do
        local key = not data._isGear and not IsGearCategory(data.categoryIndex or 0) and GetItemMergeKey(data.itemLink)
        if key and not KeptApart(unmerged, key, data) then
            local into = data.bag == 5 and seenReag or seen
            local idx = into[key]
            if idx then
                local prev = out[idx]
                if not prev._mergedCount then
                    -- First duplicate for this key: swap the winner out for a copy.
                    -- The aggregate cannot live on the winner itself, because the
                    -- OneBag/MultiBag bag grid paints those same slot tables with no
                    -- merge pass of its own and would show one slot's count inflated
                    -- by its twins. data.info stays shared by reference on purpose.
                    local proxy = AcquireSlotTable()
                    for k, v in pairs(prev) do proxy[k] = v end
                    proxy._mergedCount = prev.info.stackCount or 1
                    out[idx] = proxy
                    prev = proxy
                end
                local sum = prev._mergedCount + (data.info.stackCount or 1)
                -- A click acts on the one slot behind the button, and a stack of
                -- 1 cannot be split: a bigger one stands in for it.
                if (prev.info.stackCount or 1) == 1 and (data.info.stackCount or 1) > 1 then
                    local cat = prev.categoryIndex  -- it stays where the first one is filed
                    wipe(prev)
                    for k, v in pairs(data) do prev[k] = v end
                    prev.categoryIndex = cat
                end
                prev._mergedCount = sum
            else
                out[#out + 1] = data
                into[key] = #out
            end
        else
            out[#out + 1] = data
        end
    end
    return out
end

-- The stacks MergeDuplicates shows as one with this slot ({ bag, slot, count,
-- locked } each) and their sum; nil when it stands alone.
local function MergedStacks(bag, slot)
    if _anyItemPanelOpen or BP().bagMergeDuplicates == false then return nil end
    local link = C_Container.GetContainerItemLink(bag, slot)
    local key = GetItemMergeKey(link)
    local marks = EUI_Bags._unmergedLinks
    if not key or KeptApart(marks, key, { bag = bag, slot = slot }) then return nil end
    -- gear (stacks of thrown weapons too) is never shown merged
    if I.IsGearItem(link) or IsGearCategory(I._slotCategories[bag * 1000 + slot] or 0) then return nil end
    -- the reagent bag's stacks merge with the bags' only when they share a
    -- category and show no icon of their own
    local first, last = 0, 5
    if BP().bagCategorizeReagents ~= true or REAGENT_BADGES.styles[BP().bagReagentBadge] then
        if bag == 5 then first = 5 else last = 4 end
    end
    local itemID = C_Container.GetContainerItemID(bag, slot)
    local list, sum = {}, 0
    -- WoW Forever: the special bags are a category of their own, so their stacks
    -- merge with each other only
    local special = ns.SpecialBags()
    local own = special ~= nil and special[bag] ~= nil
    for b = first, last do
        for s = 1, ((special ~= nil and special[b] ~= nil) == own) and C_Container.GetContainerNumSlots(b) or 0 do
            local info = C_Container.GetContainerItemInfo(b, s)
            if info and info.itemID == itemID and GetItemMergeKey(C_Container.GetContainerItemLink(b, s)) == key then
                local st = { bag = b, slot = s, count = info.stackCount or 1, locked = info.isLocked }
                if not KeptApart(marks, key, st) then
                    list[#list + 1] = st
                    sum = sum + st.count
                end
            end
        end
    end
    if #list < 2 then return nil end
    return list, sum
end

-- Recent Items "Show Picked-Up Amount" (bagRecentShowGained): a post-pass over
-- an already built Recent list, merged or not. All entries of an item with a
-- picked-up sum (EUI_Bags._recentGained) become one pooled, display-only proxy
-- at the position of the first, carrying the sum in _mergedCount, capped by
-- the amount those entries carry. The proxy copies the smallest stack (ties:
-- lower bag, then slot), so a click or drag on it moves the least. Same
-- contract as MergeDuplicates: input tables are never modified, the result
-- dies with the render pass, and while an item panel is open the list stays
-- as it is (a proxy showing x1 would hand over the whole real stack).
local _gainedCarried, _gainedBest = {}, {} -- scratch, wiped per call
local function RecentGainedItems(items)
    if BP().bagRecentShowGained ~= true then return items end
    SetPaintedPanelOpen(_anyItemPanelOpen)
    if _anyItemPanelOpen then return items end
    -- A split's pieces stay apart, as in MergeDuplicates.
    local unmerged = EUI_Bags._unmergedLinks
    EUI_Bags._paintedUnmerged = (unmerged ~= nil and next(unmerged) ~= nil) or nil
    if not EUI_Bags._paintedUnmerged then unmerged = nil end
    local gained = EUI_Bags._recentGained
    if not gained or next(gained) == nil then return items end
    -- First pass: the carried amount and the representative slot per item.
    local carried, best = _gainedCarried, _gainedBest
    wipe(carried); wipe(best)
    for _, d in ipairs(items) do
        local id = d.info and d.info.itemID
        if id and gained[id] and not (unmerged and KeptApart(unmerged, GetItemMergeKey(d.itemLink), d)) then
            carried[id] = (carried[id] or 0) + (d._mergedCount or d.info.stackCount or 1)
            local b = best[id]
            local n = d.info.stackCount or 1
            local bn = b and (b.info.stackCount or 1)
            if not b or n < bn or (n == bn and (d.bag < b.bag or (d.bag == b.bag and d.slot < b.slot))) then
                best[id] = d
            end
        end
    end
    if next(carried) == nil then return items end
    -- Second pass: the proxy replaces the first entry, the others drop out.
    local out = {}
    for _, d in ipairs(items) do
        local id = d.info and d.info.itemID
        local c = id and carried[id]
        if c and not (unmerged and KeptApart(unmerged, GetItemMergeKey(d.itemLink), d)) then
            local src = best[id]
            if src then
                best[id] = nil
                local proxy = AcquireSlotTable()
                for k, v in pairs(src) do proxy[k] = v end
                local g = gained[id]
                proxy._mergedCount = g < c and g or c
                -- The "+N" count (EUI_Bags_Shared.lua)
                proxy._recentGained = true
                proxy._recentCarried = c
                out[#out + 1] = proxy
            end
        else
            out[#out + 1] = d
        end
    end
    return out
end

-- Saved visual order per category/group (key: a category's index or a group's name;
-- CategoryManager:ItemOrder): an ordered list of item IDs; missing items append to
-- the end. A virtual category's is kept for the session: nothing of it is saved.
local _virtualOrder = {}
local function VirtualKey(key)
    if EUI_CategoryManager:IsVirtual(key) then return EUI_CategoryManager:GetCategories()[key]._defaultName end
end

local function SaveCategoryOrder(key, items)
    local list = {}
    for i, data in ipairs(items) do
        list[i] = data.info and data.info.itemID or 0
    end
    local virtual = VirtualKey(key)
    if virtual then _virtualOrder[virtual] = list else EUI_CategoryManager:SetItemOrder(key, list) end
end

local function ApplySavedOrder(key, items)
    if _inBank then return end
    local virtual = VirtualKey(key)
    local saved
    if virtual then saved = _virtualOrder[virtual] else saved = EUI_CategoryManager:ItemOrder(key) end
    if not saved or #saved == 0 then return end

    -- Build position queues per itemID: each ID maps to its saved positions
    local posQueues = {}
    for i, id in ipairs(saved) do
        if not posQueues[id] then posQueues[id] = {} end
        local q = posQueues[id]
        q[#q + 1] = i
    end

    -- Assign each item a saved position (consume from queue) or append to end
    local consumed = {}
    local nextUnsaved = #saved + 1
    for _, data in ipairs(items) do
        local id = data.info and data.info.itemID or 0
        local q = posQueues[id]
        local ci = consumed[id] or 1
        if q and ci <= #q then
            data._savedPos = q[ci]
            consumed[id] = ci + 1
        else
            data._savedPos = nextUnsaved
            nextUnsaved = nextUnsaved + 1
        end
    end

    table.sort(items, function(a, b)
        if a._savedPos ~= b._savedPos then return a._savedPos < b._savedPos end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
end

-- Clear saved visual order for a group (called when ungrouping)
local function ClearGroupOrder(groupName)
    if groupName and EUI_CategoryManager:ItemOrder(groupName) then
        EUI_CategoryManager:SetItemOrder(groupName, nil)
    end
end

-- Bag snapshot: tracks bag:slot -> itemID between refreshes for swap
-- detection (win._snapshot; the bags' alone, the bank shows its slots' order)
local function TakeBagSnapshot(tempItems, win)
    if win ~= EUI_Bags then return end
    local snap = win._snapshot
    if snap then wipe(snap) else snap = {}; win._snapshot = snap end
    for _, d in ipairs(tempItems) do
        if d.info and d.info.itemID then
            snap[d.bag * 1000 + d.slot] = d.info.itemID
        end
    end
end

-- Detect manual item swaps in the bags since their last pass; with applySwap,
-- also updates the saved item orders. Returns true if a swap was detected.
local function DetectAndApplySwaps(tempItems, applySwap, win)
    if win ~= EUI_Bags then return false end
    local _bagSnapshot = win._snapshot
    if not (_bagSnapshot and next(_bagSnapshot)) then return false end

    local current = {}
    for _, d in ipairs(tempItems) do
        if d.info and d.info.itemID then
            current[d.bag * 1000 + d.slot] = d.info.itemID
        end
    end

    local swapChanges = {}
    for key, oldID in pairs(_bagSnapshot) do
        local curID = current[key]
        if curID and curID ~= oldID then
            swapChanges[#swapChanges + 1] = { curID = curID, oldID = oldID }
        end
    end

    -- Swap pattern: exactly 2 item-to-item changes that cross-match
    if #swapChanges == 2 then
        local c1, c2 = swapChanges[1], swapChanges[2]
        if c1.curID == c2.oldID and c2.curID == c1.oldID and c1.curID ~= c2.curID then
            if applySwap then
                local id1, id2 = c1.curID, c2.curID
                -- The saved orders, then the virtual categories' session orders
                local vo = EUI_CategoryManager:KeepItemOrders() or {}
                for pass = 1, 2 do
                    for _, saved in pairs(vo) do
                        local idx1, idx2
                        for i, sid in ipairs(saved) do
                            if sid == id1 and not idx1 then idx1 = i
                            elseif sid == id2 and not idx2 then idx2 = i end
                        end
                        if idx1 and idx2 then
                            saved[idx1], saved[idx2] = saved[idx2], saved[idx1]
                        end
                    end
                    vo = _virtualOrder
                end
            end
            return true
        end
    end
    return false
end

-- Category keys + group names needing re-sort: filled by ResortAfterGroupChange, consumed by RefreshInventory.
local _pendingResortCats = {}
local _pendingResortGroups = {}

-- Invalidate saved order; RefreshInventory does the re-sort on already-scanned items.
local function ResortAfterGroupChange(catIndices, groupName)
    local cats = EUI_CategoryManager:GetCategories()
    for _, ci in ipairs(catIndices) do
        EUI_CategoryManager:SetItemOrder(ci, nil)
        _pendingResortCats[cats[ci]._defaultName] = true
    end
    if groupName then
        EUI_CategoryManager:SetItemOrder(groupName, nil)
        _pendingResortGroups[groupName] = true
    end
end

-------------------------------------------------------------------------------
--  Slot pools
-------------------------------------------------------------------------------
local itemSlots    = {}
EUI_Bags._itemSlots = itemSlots  -- the bags' pool (each window keeps its own)
local reagentSlots = {}
local bagSlots     = {}

-------------------------------------------------------------------------------
--  Pawn bag upgrade advisor integration
-------------------------------------------------------------------------------
local pawnRegistered = false
local pawnPending = setmetatable({}, { __mode = "k" })
local pawnPositioned = setmetatable({}, { __mode = "k" })
local pawnRetryScheduled = false
local UpdatePawnArrow

local function RetryPawnArrows()
    pawnRetryScheduled = false
    local pending = pawnPending
    pawnPending = setmetatable({}, { __mode = "k" })

    for btn, expectedLink in pairs(pending) do
        local parent = btn:GetParent()
        local currentLink = parent and C_Container.GetContainerItemLink(parent:GetID(), btn:GetID())
        if btn:IsShown() and currentLink == expectedLink then
            UpdatePawnArrow(btn, currentLink)
        end
    end
end

UpdatePawnArrow = function(btn, itemLink)
    if not pawnRegistered or not btn.UpgradeIcon then return end
    if not pawnPositioned[btn] then
        btn.UpgradeIcon:ClearAllPoints()
        btn.UpgradeIcon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        btn.UpgradeIcon:SetSize(16, 16)
        pawnPositioned[btn] = true
    end
    btn.UpgradeIcon:Hide()

    if not itemLink or not PawnCommon or not PawnCommon.ShowBagUpgradeAdvisor then
        pawnPending[btn] = nil
        return
    end

    local isUpgrade = PawnShouldItemLinkHaveUpgradeArrow(itemLink, true)
    if isUpgrade == nil then
        pawnPending[btn] = itemLink
        if not pawnRetryScheduled then
            pawnRetryScheduled = true
            C_Timer.After(0, RetryPawnArrows)
        end
    else
        pawnPending[btn] = nil
        btn.UpgradeIcon:SetShown(isUpgrade)
    end
end

local function RefreshPawnArrows()
    if EUI_Bags:IsVisible() then
        if ns.Hold then ns.Hold.events.bags = true end
        EUI_Bags:RefreshInventory()
    end
    if EUI_BagsReagent:IsVisible() then EUI_BagsReagent:RefreshInventory() end
end

local function RegisterPawnIntegration()
    if pawnRegistered or (BP().enhancedBags == false and not EllesmereUI._IS_STANDALONE) then return end
    if type(PawnRegisterThirdPartyBag) ~= "function"
        or type(PawnShouldItemLinkHaveUpgradeArrow) ~= "function" then return end

    pawnRegistered = true
    PawnRegisterThirdPartyBag("EllesmereUI Bags", {
        RefreshAll = RefreshPawnArrows,
    })
end

-------------------------------------------------------------------------------
--  Per-category state (for targeted sidebar updates on item count changes)
-------------------------------------------------------------------------------
local _slotCategories = {}     -- bag*1000+slot -> categoryIndex from last full refresh

I._anyItemPanelOpen, I._openItemPanels = _anyItemPanelOpen, _openItemPanels
I._pendingResortCats, I._pendingResortGroups = _pendingResortCats, _pendingResortGroups
I._slotCategories, I.AcquireSlotTable = _slotCategories, AcquireSlotTable
I.ApplySavedOrder, I.ArmorySlotGroupingEnabled = ApplySavedOrder, ArmorySlotGroupingEnabled
I.bagSlots, I.ClearGroupOrder = bagSlots, ClearGroupOrder
I.DetectAndApplySwaps, I.FOOTER_H = DetectAndApplySwaps, FOOTER_H
I.GetArmorySlotBucket, I.HEADER_H = GetArmorySlotBucket, HEADER_H
I.GetItemMergeKey = GetItemMergeKey
I.IsArmoryGearCategory, I.IsGearOnlyGroup = IsArmoryGearCategory, IsGearOnlyGroup
I.itemSlots, I.MergeDuplicates = itemSlots, MergeDuplicates
I.MergedStacks = MergedStacks
I.PreCacheSortFields, I.reagentSlots = PreCacheSortFields, reagentSlots
I.RecentGainedItems = RecentGainedItems
I.RegisterPawnIntegration = RegisterPawnIntegration
I.ReleaseAllSlotTables, I.ResortAfterGroupChange = ReleaseAllSlotTables, ResortAfterGroupChange
I.SaveCategoryOrder = SaveCategoryOrder
I.SetItemPanelOpen, I.SIDEBAR_BTN_H = SetItemPanelOpen, SIDEBAR_BTN_H
I.SIDEBAR_ICON_SIZE, I.SIDEBAR_INDENT = SIDEBAR_ICON_SIZE, SIDEBAR_INDENT
I.SIDEBAR_PAD, I.SIDEBAR_W_COLLAPSED = SIDEBAR_PAD, SIDEBAR_W_COLLAPSED
I.SIDEBAR_W_EXPANDED, I.TakeBagSnapshot = SIDEBAR_W_EXPANDED, TakeBagSnapshot
I.UpdatePawnArrow, I.VisualSortCompare = UpdatePawnArrow, VisualSortCompare
I.broken = false
