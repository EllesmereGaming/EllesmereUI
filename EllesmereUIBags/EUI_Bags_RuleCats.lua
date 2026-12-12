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
