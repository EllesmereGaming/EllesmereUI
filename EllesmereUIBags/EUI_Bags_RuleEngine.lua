if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local Rules = ns.Rules

local GRAMMAR, FindCase = Rules.GRAMMAR, Rules.FindCase
local GetItemInfo, GetItemInfoInstant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
local WEAPON, ARMOR = Enum.ItemClass.Weapon, Enum.ItemClass.Armor
local FACTS_CAP = 4000
local BATTLEPET = Enum.ItemClass.Battlepet or 17
local facts, factsN = {}, 0

-- A caged pet sits in the cage item 82800: unbound, unsellable, not gear
local function PetFacts(link)
    local species, q = link:match("battlepet:(%d+):%d+:(%d+)")
    if not species then return nil end
    local name = link:match("|h%[(.-)%]|h")
    if (name == nil or name == "") and C_PetJournal and C_PetJournal.GetPetInfoBySpeciesID then
        name = C_PetJournal.GetPetInfoBySpeciesID(tonumber(species))
    end
    if name == nil or name == "" then return nil end
    return { q = tonumber(q), bindType = Enum.ItemBind and Enum.ItemBind.None or 0, isGear = false,
             classID = BATTLEPET, equipLoc = "", sellPrice = 0, name = name, reagent = false, pet = true }
end

-- itemID: asked instead of a link that is no item: link (a keystone)
function Rules.Facts(link, itemID)
    if not link then return nil end
    local f = facts[link]
    if f then return f end
    if link:find("battlepet:", 1, true) then
        f = PetFacts(link)
        if not f then return nil end
    else
        local key = link
        if itemID and not link:find("item:", 1, true) then key = itemID end
        local name, _, q, _, minLevel, _, _, maxStack, equipLoc, _, sellPrice, classID, subclassID, bindType, expID,
            setID, reagent = GetItemInfo(key)
        if q == nil then return nil end
        f = { q = q, bindType = bindType, isGear = classID == WEAPON or classID == ARMOR,
              classID = classID, subclassID = subclassID, equipLoc = equipLoc, expID = expID,
              sellPrice = sellPrice, name = name, reagent = reagent == true, minLevel = minLevel,
              maxStack = maxStack, setID = setID }
    end
    if factsN >= FACTS_CAP then wipe(facts); factsN = 0 end
    facts[link] = f
    factsN = factsN + 1
    return f
end

function Rules.ItemFacts(ctx)
    local f = ctx.facts
    if f == nil then
        f = Rules.Facts(ctx.link, ctx.itemID) or false
        ctx.facts = f
    end
    if f then return f end
    ctx.needData = true
    return nil
end

function Rules.ItemID(ctx)
    return ctx.itemID or (ctx.link and tonumber(ctx.link:match("item:(%d+)")))
end

function Rules.Context(ctx, link, itemID, bag, slot, quality, owner, info)
    ctx.link, ctx.itemID, ctx.bag, ctx.slot = link, itemID, bag, slot
    ctx.quality, ctx.owner, ctx.info = quality, owner, info
    ctx.offline = bag == nil or slot == nil
    ctx.facts, ctx.classID, ctx.needData = nil, nil, nil
    return ctx
end

-- classID, subclassID, equipLoc from the local item DB, kept on the context
function Rules.Instant(ctx)
    local c = ctx.classID
    if c == nil then
        local key = ctx.itemID or ctx.link
        local _, loc, sub
        if key then _, _, _, loc, _, c, sub = GetItemInfoInstant(key) end
        c = c or false
        ctx.classID, ctx.subclassID, ctx.equipLoc = c, sub, loc
    end
    return c or nil, ctx.subclassID, ctx.equipLoc
end
local Instant = Rules.Instant

local counters = { rule = 0, data = 0, sets = 0, collect = 0 }
local gen = 0
local listeners, watchers = {}, {}
local pending, asked, pendingN, loader = {}, {}, 0, nil
Rules.pending = pending

function Rules.Bump(dep)
    counters[dep] = (counters[dep] or 0) + 1
    gen = gen + 1
    if dep == "rule" then wipe(asked) end
end

-- fn runs once, the first time a compiled rule depends on dep
function Rules.WatchDep(dep, fn) watchers[dep] = fn end

-- events: names, or { avail, name } for an event only some clients have; calm: hold the notify until combat ends
function Rules.WatchEvents(dep, events, calm)
    local queued = false
    local function Flush()
        queued = false
        if calm and InCombatLockdown() and ns.CombatQueue then
            ns.CombatQueue.Defer("rules_" .. dep, Flush)
            return
        end
        Rules.Notify(dep)
    end
    Rules.WatchDep(dep, function()
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            if queued then return end
            queued = true
            C_Timer.After(0, Flush)
        end)
        for _, ev in ipairs(events) do
            local name = ev
            if type(ev) == "table" then name = ev[1]() and ev[2] end
            -- an event this client lacks errors in RegisterEvent
            if name then pcall(f.RegisterEvent, f, name) end
        end
    end)
end

function Rules.Gen() return gen end

-- Moves when compiled rules are flushed (FlushCompiled)
function Rules.CompileGen() return counters.rule end

function Rules.OnChanged(fn) listeners[#listeners + 1] = fn end

local function Fire(reason)
    for i = 1, #listeners do listeners[i](reason) end
end

function Rules.Notify(dep)
    Rules.Bump(dep)
    Fire(dep)
end

-- as the windows' own data watch (DATA_SETTLE), so a burst of loads repaints once
local DATA_SETTLE = 0.2
local dataQueued = false
local function FireData()
    dataQueued = false
    Fire("data")
end

local soon = {}
function Rules.NotifySoon(dep)
    if soon[dep] then return end
    soon[dep] = true
    C_Timer.After(DATA_SETTLE, function()
        soon[dep] = nil
        Rules.Notify(dep)
    end)
end

local function OnLoaded(_, _, itemID)
    if not pending[itemID] then return end
    pending[itemID] = nil
    pendingN = pendingN - 1
    if pendingN == 0 then loader:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
    Rules.Bump("data")
    if not dataQueued then
        dataQueued = true
        C_Timer.After(DATA_SETTLE, FireData)
    end
end

local function Request(itemID)
    if not itemID or pending[itemID] or asked[itemID] then return end
    local cached = C_Item.IsItemDataCachedByID
    if cached and cached(itemID) then return end
    asked[itemID] = true
    if not loader then
        loader = CreateFrame("Frame")
        loader:SetScript("OnEvent", OnLoaded)
    end
    if pendingN == 0 then loader:RegisterEvent("ITEM_DATA_LOAD_RESULT") end
    pending[itemID] = true
    pendingN = pendingN + 1
    C_Item.RequestLoadItemDataByID(itemID)
end

local CACHE_CAP, MEMO_CAP = 64, 4000
local cache, cacheN, tick = {}, 0, 0

local function Kleene(kind, list)
    local n, stop = #list, kind ~= "and"
    return function(ctx)
        local unknown = false
        for i = 1, n do
            local r = list[i](ctx)
            if r == stop then return stop elseif r == nil then unknown = true end
        end
        if unknown then return nil end
        return not stop
    end
end

local function ClassSetOf(e, arg)
    local c = e.classes
    if type(c) == "function" then return c(arg) end
    return c
end

local function Leaf(spec, info)
    if not spec.pure then info.pure = false end
    for _, d in ipairs(spec.deps or {}) do info.deps[d] = true end
end

local function Offline(spec, fn)
    if not spec.live then return fn end
    return function(ctx)
        if ctx.offline then return nil end
        return fn(ctx)
    end
end

local CMP = {
    [">"] = function(a, b) return a > b end, [">="] = function(a, b) return a >= b end,
    ["<"] = function(a, b) return a < b end, ["<="] = function(a, b) return a <= b end,
}

-- field op factor * field; no value on either side never matches
local function BuildRef(e, node, info)
    local arg = node.arg
    local re = Rules.Lookup(arg.ref)
    local a, b, cmp, f = e and e.get, re and re.get, CMP[arg.op], tonumber(arg.f) or 1
    if not (a and b and cmp) then
        error({ pos = node.pos, len = node.len, code = "bad_value", arg = node.id }, 0)
    end
    Leaf(e, info)
    Leaf(re, info)
    local offline = e.live or re.live
    return function(ctx)
        if offline and ctx.offline then return nil end
        local x = a(ctx)
        if x == false then return false end
        local y = b(ctx)
        if y == false then return false end
        if x == nil or y == nil then return nil end
        return cmp(x, f * y)
    end, math.max(e.tier, re.tier), nil
end

-- returns fn, tier, classSet; info collects pure and deps across leaves
local function Build(node, info)
    local k = node.k
    if k == "term" then
        local e = Rules.Lookup(node.id)
        if e and (e.cases or e.test) then
            local any = { k = "or" }
            for i, v in ipairs(node.arg and node.arg.values or {}) do
                any[i] = { k = "case", e = e, v = v, pos = node.pos, len = node.len }
            end
            if #any == 1 then return Build(any[1], info) end
            return Build(any, info)
        end
        if node.arg and node.arg.ref then return BuildRef(e, node, info) end
        local fn = e and e.compile and e.compile(node.arg)
        if type(fn) ~= "function" then
            error({ pos = node.pos, len = node.len, code = "bad_value", arg = node.id }, 0)
        end
        Leaf(e, info)
        return Offline(e, fn), e.tier, ClassSetOf(e, node.arg)
    elseif k == "case" then
        local e, v = node.e, node.v
        local spec = e.cases and FindCase(e, v) or e
        local test = spec.test or e.test
        if not test then error({ pos = node.pos, len = node.len, code = "bad_value", arg = v }, 0) end
        Leaf(spec, info)
        return Offline(spec, function(ctx) return test(ctx, v) end), spec.tier, ClassSetOf(spec, nil)
    elseif k == "not" then
        local inner, tier = Build(node[1], info)
        return function(ctx)
            local r = inner(ctx)
            if r == nil then return nil end
            return not r
        end, tier, nil
    end
    local kids = {}
    for i = 1, #node do
        local child = node[i]
        if child.k == k then
            for j = 1, #child do kids[#kids + 1] = child[j] end
        else
            kids[#kids + 1] = child
        end
    end
    local built, maxTier, set = {}, 0, nil
    for i, child in ipairs(kids) do
        local fn, tier, cs = Build(child, info)
        built[i] = { fn = fn, tier = tier, i = i }
        if tier > maxTier then maxTier = tier end
        if k == "and" then
            if cs then
                if set then
                    local both = {}
                    for c in pairs(cs) do if set[c] then both[c] = true end end
                    set = both
                else
                    set = cs
                end
            end
        elseif i == 1 or set then
            if cs then
                local union = {}
                for c in pairs(set or {}) do union[c] = true end
                for c in pairs(cs) do union[c] = true end
                set = union
            else
                set = false
            end
        end
    end
    table.sort(built, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        return a.i < b.i
    end)
    local fns = {}
    for i, b in ipairs(built) do fns[i] = b.fn end
    return Kleene(k, fns), maxTier, set or nil
end

function Rules.Compile(text, gv)
    gv = tonumber(gv) or GRAMMAR
    if gv > GRAMMAR then return nil, { pos = 1, len = 0, code = "newer_grammar" } end
    local key = gv .. "|" .. tostring(text)
    tick = tick + 1
    local hit = cache[key]
    if hit then
        hit.used = tick
        return hit.rule
    end
    local ast, err = Rules.Parse(text)
    if not ast then return nil, err end
    local info = { pure = true, deps = {} }
    local ok, fn, tier, classSet = pcall(Build, ast, info)
    if not ok then
        if type(fn) == "table" then return nil, fn end
        error(fn, 0)
    end
    for d in pairs(info.deps) do
        local w = watchers[d]
        if w then watchers[d] = nil; w() end
    end
    local rule = { fn = fn, tier = tier, pure = info.pure, deps = info.deps, classSet = classSet,
                   text = text, gv = gv, memo = {}, memoN = 0 }
    if cacheN >= CACHE_CAP then
        local oldKey, oldUsed
        for ck, c in pairs(cache) do
            if not oldUsed or c.used < oldUsed then oldKey, oldUsed = ck, c.used end
        end
        cache[oldKey] = nil
        cacheN = cacheN - 1
    end
    cache[key] = { rule = rule, used = tick }
    cacheN = cacheN + 1
    return rule
end

function Rules.FlushCompiled()
    wipe(cache)
    cacheN = 0
    Rules.Bump("rule")
end

-- An item a search rule matches shows even when the game's name search filtered it
function Rules.SearchFiltered(rule, ctx, filtered)
    if not rule or not filtered then return filtered end
    return Rules.Match(rule, ctx) ~= true
end

local function MemoGen(rule)
    local g = counters.rule
    for d in pairs(rule.deps) do g = g + (counters[d] or 0) end
    return g
end

function Rules.Match(rule, ctx)
    local set = rule.classSet
    if set then
        local c = Instant(ctx)
        if c and not set[c] then return false end
    end
    local link, memo = ctx.link, nil
    if rule.pure and link then
        memo = rule.memo
        if rule.seenGen ~= gen then
            rule.seenGen = gen
            local g = MemoGen(rule)
            if rule.memoGen ~= g then
                wipe(memo)
                rule.memoN, rule.memoGen = 0, g
            end
        end
        local m = memo[link]
        if m ~= nil then return m end
    end
    -- a nested match (category:) shares ctx: keep the outer rule's request
    local outer = ctx.needData
    ctx.needData = nil
    local r = rule.fn(ctx)
    if r == nil then
        if ctx.needData then
            Request(Rules.ItemID(ctx))
        end
    elseif memo then
        if rule.memoN >= MEMO_CAP then wipe(memo); rule.memoN = 0 end
        memo[link] = r
        rule.memoN = rule.memoN + 1
    end
    ctx.needData = outer or ctx.needData
    return r
end
