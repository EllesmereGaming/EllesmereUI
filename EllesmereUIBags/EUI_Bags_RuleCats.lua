if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local RuleCats = {}
ns.RuleCats = RuleCats

local PRIO = { LOWEST = 1, LOW = 2, NORMAL = 3, HIGH = 4, HIGHEST = 5 }
RuleCats.PRIO = PRIO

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

local function DefaultPrioOf(c) return RuleCats.DefaultPrio(c) end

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
function RuleCats.WalkOrder(cats, prioOf, disabled)
    prioOf = prioOf or DefaultPrioOf
    local n, typeTop = 0, PRIO.LOWEST
    for i, cat in ipairs(cats) do
        if Walked(cat, disabled) then
            n = AddEntry(n + 1, i, prioOf(cat) or RuleCats.DefaultPrio(cat), RuleCats.Stage(cat), i)
        end
        if TypePart(cat) then
            local prio = PRIO.LOWEST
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
