if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local RuleCats = {}
ns.RuleCats = RuleCats

local PRIO = { LOWEST = 1, LOW = 2, NORMAL = 3, HIGH = 4, HIGHEST = 5 }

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

function RuleCats.CanSetPriority(cat)
    return cat ~= nil and not (cat.isCatchAll or cat.isPinned or cat.isRecent or cat.isReagentBag
        or cat.isSpecialBag or cat.isEquipSet or cat.isVirtual)
end

local function Walked(cat)
    if cat.isCatchAll or cat.isVirtual then return false end
    if cat.isPinned or cat.isRecent or cat.isReagentBag or cat.isSpecialBag then return false end
    return true
end

local function TypePart(cat)
    if cat.isSetGear or not cat.types or #cat.types == 0 then return false end
    return cat.isCatchAll or RuleCats.Stage(cat) < 5
end

local function DefaultPrioOf(c) return c.prio or RuleCats.DefaultPrio(c) end

-- Higher priority first; then user categories, older first; then built-ins by stage and fixed order; never the sidebar
local function WalkBefore(a, b)
    if a.prio ~= b.prio then return a.prio > b.prio end
    if a.user ~= b.user then return a.user end
    if a.stage ~= b.stage then return a.stage < b.stage end
    if a.ord ~= b.ord then return a.ord < b.ord end
    if a.sub ~= b.sub then return a.sub < b.sub end
    return a.key < b.key
end

local walkEntries, walkPool = {}, {}
local function AddEntry(n, v, prio, cat, stage, sub)
    local e = walkPool[n]
    if not e then e = {}; walkPool[n] = e end
    e.v, e.prio, e.stage, e.sub = v, prio, stage, sub
    e.user = cat ~= nil and cat.isUserCreated == true
    e.ord = cat and (cat._order or math.huge) or 0
    e.key = cat and cat._defaultName or ""
    walkEntries[n] = e
    return n
end

-- Entries: category indexes, "override", "virtual" and -i (a type match); ruled: type matches take their category's priority
function RuleCats.WalkOrder(cats, ruled)
    local n, typeTop = 0, PRIO.LOWEST
    for i, cat in ipairs(cats) do
        if Walked(cat) then
            n = AddEntry(n + 1, i, DefaultPrioOf(cat), cat, RuleCats.Stage(cat), 0)
        end
        if TypePart(cat) then
            local prio = cat.prio or PRIO.LOWEST
            if ruled and not cat.isCatchAll then prio = DefaultPrioOf(cat) end
            if prio > typeTop then typeTop = prio end
            n = AddEntry(n + 1, -i, prio, cat, 5, 1)
        end
    end
    -- type overrides correct an item's class, so they run before every type match
    n = AddEntry(n + 1, "override", typeTop, nil, 4.5, 0)
    n = AddEntry(n + 1, "virtual", PRIO.NORMAL + 0.5, nil, 0, 0)
    for i = #walkEntries, n + 1, -1 do walkEntries[i] = nil end
    table.sort(walkEntries, WalkBefore)
    local out = {}
    for i = 1, n do out[i] = walkEntries[i].v end
    return out
end

local function RankBefore(x, y)
    if (x.isUserCreated == true) ~= (y.isUserCreated == true) then return x.isUserCreated == true end
    local ox, oy = x._order or math.huge, y._order or math.huge
    if ox ~= oy then return ox < oy end
    return (x._defaultName or "") < (y._defaultName or "")
end

-- cats indexes with user categories first, oldest first, then built-ins in their fixed order
function RuleCats.RankOrder(cats)
    local out = {}
    for i = 1, #cats do out[i] = i end
    table.sort(out, function(a, b) return RankBefore(cats[a], cats[b]) end)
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

-- The visual order and whether it is keyed, nil until saved variables load; split: the set categories exist
function RuleCats.KeyedVisualOrder(p, cats, split)
    local keyed = p.bagVisualOrderKeyed
    if not keyed then
        local Lite = EllesmereUI and EllesmereUI.Lite
        if not (Lite and Lite.IsDBReady and Lite.IsDBReady()) then return nil end
    end
    if not p.bagVisualOrder then p.bagVisualOrder = {} end
    if keyed then return p.bagVisualOrder, true end
    local ids = C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetEquipmentSetIDs()
    if RuleCats.SetChildrenPending(split, ids and #ids or 0, cats) then
        return p.bagVisualOrder, false
    end
    p.bagVisualOrder = RuleCats.MigrateVisualOrder(p.bagVisualOrder, cats)
    p.bagVisualOrderKeyed = true
    return p.bagVisualOrder, true
end

do
    local Rules = ns.Rules
    local NAMES, KEYS = {}, {}
    local function Refresh(into, field)
        wipe(into)
        local cm = _G.EUI_CategoryManager
        for _, c in ipairs(cm and cm:GetCategories() or {}) do
            if type(c[field]) == "string" and not (c.isPinned or c.isRecent) then into[#into + 1] = c[field] end
        end
        return into
    end

    Rules.Define({ id = "category", kind = "enum", needs = "tooltip", volatile = true, label = EllesmereUI.L("Category"),
        values = function() return Refresh(NAMES, "name") end,
        accept = function() return Refresh(KEYS, "_defaultName") end,
        group = EllesmereUI.L("Item"), example = "category:consumables quality:epic",
        help = EllesmereUI.L("Items another category takes by its own rule or item types, or by hand assignment, whatever its priority. Renaming that category keeps the rule."),
        test = function(ctx, word)
            local cm = _G.EUI_CategoryManager
            if not cm then return nil end
            local idx = cm:RuleCategory(word)
            if not idx then return false end
            return cm:ItemMatches(idx, ctx)
        end })

    -- A rule as saved: category: values name the category's key, so a rename or another language keeps it.
    function RuleCats.StoredText(cm, text)
        return Rules.MapValues(text, "category", function(word)
            local _, c = cm:RuleCategory(word, true)
            return c and c._defaultName:lower()
        end)
    end

    -- A saved rule as the editor shows it: category: values by the category's current name
    function RuleCats.ShownText(cm, text)
        return Rules.MapValues(text, "category", function(word)
            local _, c = cm:RuleCategory(word)
            return c and c.name
        end)
    end
end
