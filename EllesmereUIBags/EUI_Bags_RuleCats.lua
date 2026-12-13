if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local RuleCats = {}
ns.RuleCats = RuleCats

local PRIO = { LOWEST = 1, LOW = 2, NORMAL = 3, HIGH = 4, HIGHEST = 5 }
RuleCats.PRIO = PRIO

function ns.CategoryEditBlocked()
    if not InCombatLockdown() then return false end
    EllesmereUI.PrintError(EllesmereUI.L("Cannot edit categories during combat."))
    return true
end

function RuleCats.Stage(cat)
    if cat.itemIDs then return 1 end
    if cat.isQuest then return 2 end
    if cat.isJunk then return 3 end
    if cat.isSetGear then return 4 end
    return 5
end

function RuleCats.DefaultPrio(cat)
    if cat.isUserCreated then return PRIO.HIGH end
    if RuleCats.Stage(cat) < 5 then return PRIO.NORMAL end
    return PRIO.LOWEST
end

-- The same categories may be turned off (CanDisableCategory).
function RuleCats.CanSetPriority(cat)
    return cat ~= nil and not (cat.isCatchAll or cat.isPinned or cat.isRecent or cat.isReagentBag
        or cat.isSpecialBag or cat.isEquipSet or cat.isVirtual)
end

local function Walked(cat, disabled)
    if cat.isCatchAll or cat.isVirtual then return false end
    if cat.isPinned or cat.isRecent or cat.isReagentBag or cat.isSpecialBag then return false end
    if cat.isUserCreated and disabled and disabled[cat._defaultName] then return false end
    return true
end

local function TypePart(cat)
    if cat.isSetGear or not cat.types or #cat.types == 0 then return false end
    return cat.isCatchAll or RuleCats.Stage(cat) < 5
end

local function DefaultPrioOf(c) return c.prio or RuleCats.DefaultPrio(c) end

local function WalkBefore(a, b)
    if a.prio ~= b.prio then return a.prio > b.prio end
    if a.stage ~= b.stage then return a.stage < b.stage end
    return a.idx < b.idx
end

local walkEntries, walkPool = {}, {}
local function AddEntry(n, v, prio, stage, idx)
    local e = walkPool[n]
    if not e then e = {}; walkPool[n] = e end
    e.v, e.prio, e.stage, e.idx = v, prio, stage, idx
    walkEntries[n] = e
    return n
end

-- Includes "override" (ITEM_TYPE_OVERRIDES) and -i: a quest or catch-all category's type match.
-- ruled: rule categories exist, so a type match takes its category's priority (else it keeps the built-in order)
function RuleCats.WalkOrder(cats, prioOf, disabled, ruled)
    prioOf = prioOf or DefaultPrioOf
    local n, typeTop = 0, PRIO.LOWEST
    for i, cat in ipairs(cats) do
        if Walked(cat, disabled) then
            n = AddEntry(n + 1, i, prioOf(cat) or RuleCats.DefaultPrio(cat), RuleCats.Stage(cat), i)
        end
        if TypePart(cat) then
            local prio = cat.prio or PRIO.LOWEST
            if ruled and not cat.isCatchAll then prio = prioOf(cat) or RuleCats.DefaultPrio(cat) end
            if prio > typeTop then typeTop = prio end
            n = AddEntry(n + 1, -i, prio, 5, i)
        end
    end
    -- type overrides correct an item's class, so they run before every type match
    n = AddEntry(n + 1, "override", typeTop, 4.5, 0)
    n = AddEntry(n + 1, "virtual", PRIO.NORMAL + 0.5, 0, 0)
    for i = #walkEntries, n + 1, -1 do walkEntries[i] = nil end
    table.sort(walkEntries, WalkBefore)
    local out = {}
    for i = 1, n do out[i] = walkEntries[i].v end
    return out
end

function RuleCats.NextKey(existingKeys)
    local n = tonumber(EllesmereUIDB and EllesmereUIDB.bagUserCatSeq) or 0
    for _, key in ipairs(existingKeys or {}) do
        local k = type(key) == "string" and tonumber(key:match("^Custom_(%d+)$"))
        if k and k > n then n = k end
    end
    n = n + 1
    return "Custom_" .. n, n
end

function RuleCats.MigrateVisualOrder(order, cats)
    local out = {}
    for k, list in pairs(order or {}) do
        if type(list) == "table" then
            if type(k) == "number" then
                local cat = cats[k]
                if cat and not cat.isVirtual and cat._defaultName then
                    out["c:" .. cat._defaultName] = list
                end
            elseif type(k) == "string" then
                out["g:" .. k] = list
            end
        end
    end
    return out
end

function RuleCats.SetChildrenPending(split, numSets, cats)
    if not split or (numSets or 0) == 0 then return false end
    local children = 0
    for _, cat in ipairs(cats) do
        if cat.isEquipSet then children = children + 1 end
    end
    return children < numSets
end

-- The profile's visual order and whether it is re-keyed; nil until the saved variables are trustworthy.
function RuleCats.KeyedVisualOrder(p, cats)
    local keyed = p.bagVisualOrderKeyed
    if not keyed then
        local Lite = EllesmereUI and EllesmereUI.Lite
        if not (Lite and Lite.IsDBReady and Lite.IsDBReady()) then return nil end
    end
    if not p.bagVisualOrder then p.bagVisualOrder = {} end
    if keyed then return p.bagVisualOrder, true end
    local ids = C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetEquipmentSetIDs()
    if RuleCats.SetChildrenPending(p.bagSplitSetGearBySet, ids and #ids or 0, cats) then
        return p.bagVisualOrder, false
    end
    p.bagVisualOrder = RuleCats.MigrateVisualOrder(p.bagVisualOrder, cats)
    p.bagVisualOrderKeyed = true
    return p.bagVisualOrder, true
end

do
    local MODES = { "none", "category", "armortype", "slot", "expansion", "quality", "track", "itemtype" }
    local MODE_SET, RETAIL_ONLY = {}, { expansion = true, track = true }
    for _, m in ipairs(MODES) do MODE_SET[m] = true end
    local OTHER = 1000000
    local TRACK_ORDER = { Myth = 1, Hero = 2, Champion = 3, Veteran = 4, Adventurer = 5, Explorer = 6 }
    local BANK_MODE = { slot = "slot", expansion = "expansion", itemtype = "type",
                        armortype = "armortype", quality = "quality", track = "track" }
    RuleCats.OTHER = OTHER

    local function Forever() return EllesmereUI and EllesmereUI.IS_FOREVER end

    function RuleCats.CanSetGroupBy(cat)
        return cat ~= nil and not (cat.isEquipSet or cat.isVirtual or cat.isPinned or cat.isRecent)
    end

    function RuleCats.IsGroupMode(mode)
        return MODE_SET[mode] == true
    end

    -- nil (inherit the global nest options) for unknown modes and retail-only ones on WoW Forever
    function RuleCats.ValidGroupBy(mode)
        if not MODE_SET[mode] then return nil end
        if RETAIL_ONLY[mode] and Forever() then return nil end
        return mode
    end

    -- "category" splits a merged group's section by member, so only groups offer it
    function RuleCats.VisibleGroupModes(forGroup)
        local out = {}
        for _, m in ipairs(MODES) do
            if RuleCats.ValidGroupBy(m) and (forGroup or m ~= "category") then out[#out + 1] = m end
        end
        return out
    end

    -- the field each mode groups by, for its label
    local MODE_FIELD = { category = "category", armortype = "armor", slot = "slot", expansion = "expansion",
                         quality = "quality", track = "track", itemtype = "type" }
    function RuleCats.GroupByLabel(mode)
        if mode == nil then return EllesmereUI.L("Default") end
        if mode == "none" then return EllesmereUI.L("None") end
        local e = ns.Rules and ns.Rules.Lookup(MODE_FIELD[mode])
        return e and e.label or tostring(mode)
    end

    local otherLabel
    local function Other()
        otherLabel = otherLabel or EllesmereUI.L("Other")
        return OTHER, otherLabel
    end

    -- sortKey (ascending, unique per bucket), label; nil for "none" or an unknown mode
    function RuleCats.SubBucketKey(mode, link, data)
        if not link or not MODE_SET[mode] or mode == "none" then return nil end
        if mode == "slot" then return ns.GetArmorySlotBucket(data or { itemLink = link }) end
        if mode == "category" then
            local idx = data and data.categoryIndex
            local CM = _G.EUI_CategoryManager
            local cat = idx and CM and CM:GetCategories()[idx]
            if not cat then return Other() end
            return idx, cat.name
        end
        if mode == "expansion" then
            local id, label, unknown = ns.ExpansionBucket(link)
            if unknown then return OTHER, label end
            return -id, label
        end
        if mode == "quality" then
            local q = ns.Rules.FieldValue("quality", link, data and data.info and data.info.quality)
            if q == nil then return OTHER, UNKNOWN or EllesmereUI.L("Unknown") end
            return 10 - q, _G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q)
        end
        if mode == "track" then
            local key = ns.Rules.FieldValue("track", link)
            local rank = key and TRACK_ORDER[key]
            if not rank then return OTHER, EllesmereUI.L("No Track") end
            local info = C_Item.GetItemUpgradeInfo and C_Item.GetItemUpgradeInfo(link)
            return rank, info and info.trackString or key
        end
        local _, _, subType, _, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
        if classID == nil then return Other() end
        if mode == "armortype" then
            if classID ~= Enum.ItemClass.Armor then return Other() end
            local name = C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(classID, subclassID or 0)
            if not name or name == "" then name = subType end
            if not name or name == "" then return Other() end
            local sub = subclassID or 0
            if sub >= 1 and sub <= 4 then return sub, name end
            return sub == 0 and OTHER - 1 or 100 + sub, name
        end
        if not subType or subType == "" then return Other() end
        return classID * 100 + (subclassID or 0), subType
    end
    ns.SubBucketKey = RuleCats.SubBucketKey

    local function ItemTypeBefore(a, b)
        if (a.sortKey == OTHER) ~= (b.sortKey == OTHER) then return b.sortKey == OTHER end
        if a.label ~= b.label then return a.label < b.label end
        return a.sortKey < b.sortKey
    end
    local function SortKeyBefore(a, b) return a.sortKey < b.sortKey end

    -- { sortKey, label, items } in sortKey order; items keep their order
    function RuleCats.BuildGroupBuckets(mode, items)
        local byKey, out = {}, {}
        for _, d in ipairs(items) do
            local sk, label = RuleCats.SubBucketKey(mode, d.itemLink, d)
            if sk == nil then sk, label = Other() end
            local b = byKey[sk]
            if not b then
                b = { sortKey = sk, label = label, items = {} }
                byKey[sk] = b
                out[#out + 1] = b
            end
            b.items[#b.items + 1] = d
        end
        table.sort(out, mode == "itemtype" and ItemTypeBefore or SortKeyBefore)
        return out
    end

    -- kind: "slot" | "exp" | a group-by mode
    function RuleCats.NestBuckets(kind, items)
        if kind == "slot" then return ns.BuildSlotBuckets(items) end
        if kind == "exp" then return ns.BuildExpansionBuckets(items) end
        return RuleCats.BuildGroupBuckets(kind, items)
    end

    -- nil: no setting; false: "none"; else the nest kind
    function RuleCats.NestKind(mode)
        if mode == nil then return nil end
        if mode == "none" then return false end
        if mode == "expansion" then return "exp" end
        return mode
    end

    -- grid section: useSlotNest, useExpNest (a nest kind or false); nil mode keeps the global nest options
    function RuleCats.SectionNest(mode, slot, exp, eligible)
        if mode == nil then return slot, exp and "exp" or false end
        local kind = eligible and RuleCats.NestKind(mode)
        if not kind then return false, false end
        if kind == "slot" then return true, false end
        return false, kind
    end

    function RuleCats.BankDetailMode(mode) return BANK_MODE[mode] end

    -- list sub-section: label ("" for none), order (nil sorts by label)
    function RuleCats.ListSub(mode, d)
        if mode == "none" then return "", nil end
        local sk, label = RuleCats.SubBucketKey(mode, d.itemLink, d)
        if sk == nil then return "", nil end
        if mode == "itemtype" then return label, nil end
        return label, sk
    end
end

do
    local Rules = ns.Rules
    if Rules then
        local NAMES = {}
        local function Refresh()
            wipe(NAMES)
            local cm = _G.EUI_CategoryManager
            for _, c in ipairs(cm and cm:GetCategories() or {}) do
                if type(c.name) == "string" and not (c.isPinned or c.isRecent) then NAMES[#NAMES + 1] = c.name end
            end
        end

        Rules.Define({ id = "category", kind = "enum", needs = "tooltip", volatile = true, label = EllesmereUI.L("Category"),
            values = function() Refresh() return NAMES end,
            group = EllesmereUI.L("Item"), example = "category:consumables quality:epic",
            help = EllesmereUI.L("Items another category takes by its own rule or item types, or by hand assignment, whatever its priority."),
            test = function(ctx, name)
                local cm = _G.EUI_CategoryManager
                if not cm then return nil end
                local idx = cm:RuleCategoryByName(name)
                if not idx then return false end
                return cm:ItemMatches(idx, ctx)
            end })
    end
end
