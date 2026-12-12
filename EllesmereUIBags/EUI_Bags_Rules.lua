if EUI_CLIENT_BLOCKED then return end
local _, ns = ...

local Rules = {}
ns.Rules = Rules

local GRAMMAR, MAX_LEN, MAX_DEPTH, MAX_FACTOR = 1, 1024, 12, 1000
Rules.GRAMMAR, Rules.MAX_LEN = GRAMMAR, MAX_LEN

local OPS = { ["="] = "=", ["=="] = "=", ["!="] = "!=", [">"] = ">", [">="] = ">=",
              ["<"] = "<", ["<="] = "<=" }
local UNITS = { g = 10000, s = 100, c = 1 }
local IDENT_START, IDENT_CHAR = "^[%a_\128-\255]", "^[%w_\128-\255]"

local entries, order, valueOwner = {}, {}, {}

local KINDS = { enum = true, num = true, money = true, text = true, id = true }

-- What a field reads decides its cost tier; player and live data has no answer offline
local NEEDS = { instant = 0, item = 1, player = 1, slot = 2, live = 2, tooltip = 3 }
local LIVE = { player = true, live = true }

-- Optional fields as presence cases: the values of has:
Rules.Optional = {}

local function Settle(spec, base, level)
    local needs = spec.needs or (base and base.needs) or "instant"
    if NEEDS[needs] == nil then error("Rules.Define: unknown needs " .. tostring(needs), level) end
    spec.needs, spec.tier, spec.live = needs, NEEDS[needs], LIVE[needs] == true
    if base then
        if spec.volatile == nil then spec.volatile = base.volatile end
        if spec.deps == nil then spec.deps = base.deps end
    end
    spec.pure = spec.tier <= 1 and not spec.live and not spec.volatile
end

local function NumTest(arg)
    local op, n, lo, hi = arg.op, arg.n, arg.lo, arg.hi
    if lo then return function(v) return v >= lo and v <= hi end end
    if op == ">" then return function(v) return v > n end end
    if op == ">=" then return function(v) return v >= n end end
    if op == "<" then return function(v) return v < n end end
    if op == "<=" then return function(v) return v <= n end end
    return function(v) return v == n end
end

local function AnyFind(text, list)
    for i = 1, #list do
        if text:find(list[i], 1, true) then return true end
    end
    return false
end

-- get(ctx) returns the field's value, false for none, nil while unknown
local COMPILE = {
    num = function(get, arg)
        local test = NumTest(arg)
        return function(ctx)
            local v = get(ctx)
            if v == nil then return nil end
            return v ~= false and test(v)
        end
    end,
    text = function(get, arg)
        local list = arg.values or { arg.text }
        return function(ctx)
            local v = get(ctx)
            if not v then return v end
            if type(v) == "string" then return AnyFind(v, list) end
            for i = 1, #v do
                if AnyFind(v[i], list) then return true end
            end
            return false
        end
    end,
    -- a value is one raw value, or a set of them
    enum = function(get, arg, map)
        local want, list = {}, {}
        for _, v in ipairs(arg.values) do
            for _, raw in ipairs(map and map[v] or { v }) do
                if not want[raw] then want[raw] = true; list[#list + 1] = raw end
            end
        end
        return function(ctx)
            local v = get(ctx)
            if not v then return v end
            if type(v) ~= "table" then return want[v] == true end
            for i = 1, #list do
                if v[list[i]] then return true end
            end
            return false
        end
    end,
}
COMPILE.money = COMPILE.num
COMPILE.id = COMPILE.enum

function Rules.CompileField(e, arg)
    return COMPILE[e.kind](e.get, arg, e.map)
end

local function Present(e)
    local get = e.get
    return function(ctx)
        local v = get(ctx)
        if v == nil then return nil end
        if type(v) == "table" then return next(v) ~= nil end
        return v ~= false
    end
end

local function Available(e)
    if e.avail and e.avail() == false then return false end
    if e.cases then
        for _, c in ipairs(e.cases) do
            if not (c.avail and c.avail() == false) then return true end
        end
        return false
    end
    return true
end

local function FindCase(e, v)
    for _, c in ipairs(e.cases) do
        if c.id == v then return c end
    end
end

local function SetOptional(entry)
    local list = Rules.Optional
    for i = #list, 1, -1 do
        if list[i].id == entry.id then table.remove(list, i) end
    end
    if not (entry.optional and entry.get) then return end
    local c = { id = entry.id, test = Present(entry), needs = entry.needs, deps = entry.deps,
                volatile = entry.volatile, avail = function() return Available(entry) end }
    Settle(c, nil, 4)
    list[#list + 1] = c
end

-- An enum is a get with an optional name -> raw values map, or per-value cases tested by test(ctx, value)
function Rules.Define(entry)
    if type(entry.id) ~= "string" or entry.id == "" then error("Rules.Define: missing id", 2) end
    if not KINDS[entry.kind] then error("Rules.Define: unknown kind for " .. entry.id, 2) end
    entry.id = entry.id:lower()
    Settle(entry, nil, 3)
    if entry.cases then
        for _, c in ipairs(entry.cases) do
            if not c.tier then Settle(c, entry, 3) end
        end
    elseif entry.kind == "enum" and not entry.values then
        error("Rules.Define: enum without values: " .. entry.id, 2)
    end
    -- a bare case value names its field in the error
    if entry.cases and entry.cases ~= Rules.Optional then
        for _, c in ipairs(entry.cases) do valueOwner[c.id] = entry.id end
    end
    if entry.get and not (entry.compile or entry.cases or entry.test) then
        entry.compile = function(arg) return Rules.CompileField(entry, arg) end
    end
    SetOptional(entry)
    local old = entries[entry.id]
    local at = #order + 1
    for i = 1, #order do if order[i] == old then at = i break end end
    order[at] = entry
    entries[entry.id] = entry
    for _, alias in ipairs(entry.aliases or {}) do entries[alias:lower()] = entry end
    if Rules.FlushCompiled then Rules.FlushCompiled() end
    return entry
end

function Rules.Lookup(word)
    if type(word) ~= "string" then return nil end
    return entries[word:lower()]
end

local function AllValues(e)
    if e.cases then
        local out = {}
        for i, c in ipairs(e.cases) do out[i] = c.id end
        return out
    end
    if type(e.values) == "function" then return e.values() or {} end
    return e.values or {}
end

-- The values this client can use
function Rules.Values(e)
    if not e.cases then return AllValues(e) end
    local out = {}
    for _, c in ipairs(e.cases) do
        if not (c.avail and c.avail() == false) then out[#out + 1] = c.id end
    end
    return out
end

function Rules.Usable(e)
    return (e.since or 1) <= GRAMMAR and Available(e)
end

-- Entries this client can use, in definition order
function Rules.Keywords()
    local i = 0
    return function()
        while true do
            i = i + 1
            local e = order[i]
            if not e then return nil end
            if Rules.Usable(e) then return e end
        end
    end
end

local function fail(pos, len, code, arg, expected)
    error({ pos = pos, len = len, code = code, arg = arg, expected = expected }, 0)
end

-- "1g50s": units in falling order, each with its own digits
local function Money(s, i)
    local total, j, prev, parts = 0, i, math.huge, 0
    while true do
        local num, u = s:match("^(%d+)([gsc])", j)
        if not num or UNITS[u] >= prev then break end
        total, j, prev, parts = total + tonumber(num) * UNITS[u], j + #num + 1, UNITS[u], parts + 1
        if not s:find("^%d", j) then break end
    end
    if parts == 0 or s:find(IDENT_CHAR, j) then return nil end
    return total, j - i, parts
end

local function RangeArg(t)
    return { lo = t.lo, hi = t.hi }
end

local function Tokenize(s)
    local toks, i, n = {}, 1, #s
    local function add(k, len, t)
        t = t or {}
        t.k, t.pos, t.len = k, i, len
        toks[#toks + 1] = t
        i = i + len
    end
    while i <= n do
        local c = s:sub(i, i)
        if c:find("^%s") then
            i = i + 1
        elseif c == "(" then add("lp", 1)
        elseif c == ")" then add("rp", 1)
        elseif c == ":" then add("colon", 1)
        elseif c == "," then add("comma", 1)
        elseif c == "*" then add("star", 1)
        elseif c == "!" and s:sub(i + 1, i + 1) == "=" then
            add("op", 2, { v = "!=" })
        elseif c == "<" or c == ">" or c == "=" then
            local op = s:match("^[<>=]=?", i)
            add("op", #op, { v = OPS[op] })
        elseif c:find("^%d") then
            local a, b, e = s:match("^(%d+)%s*%-%s*(%d+)()", i)
            local dec = s:match("^%d+%.%d+", i)
            local fa, fb = s:match("^(%d+)/(%d+)", i)
            if fa then
                local raw = fa .. "/" .. fb
                if tonumber(fb) == 0 then fail(i, #raw, "bad_factor", raw) end
                add("num", #raw, { v = tonumber(fa) / tonumber(fb), raw = raw, dec = true, frac = raw })
            elseif dec then
                add("num", #dec, { v = tonumber(dec), raw = dec, dec = true })
            elseif a then
                a, b = tonumber(a), tonumber(b)
                add("range", e - i, { lo = math.min(a, b), hi = math.max(a, b) })
            else
                local d = s:match("^%d+", i)
                local u = s:sub(i + #d, i + #d)
                local total, len, parts = Money(s, i)
                if parts and parts > 1 then
                    add("num", len, { v = total, raw = s:sub(i, i + len - 1), unit = "c" })
                elseif UNITS[u] and not s:find(IDENT_CHAR, i + #d + 1) then
                    add("num", #d + 1, { v = tonumber(d), raw = d .. u, unit = u })
                else
                    add("num", #d, { v = tonumber(d), raw = d })
                end
            end
        elseif c:find(IDENT_START) then
            local w = s:match("^[%a_\128-\255][%w_\128-\255]*", i)
            if w == "and" or w == "or" or w == "not" then
                add(w, #w)
            else
                add("ident", #w, { v = w })
            end
        elseif c == '"' or c == "'" then
            local e = s:find(c, i + 1, true)
            if not e then fail(i, n - i + 1, "unclosed", c) end
            add("quoted", e - i + 1, { v = s:sub(i + 1, e - 1) })
        else
            fail(i, 1, "unexpected", c)
        end
    end
    return toks
end

local function Run(s)
    local toks, n, p = Tokenize(s), #s, 1
    local ParseOr

    local function unexpected(t, expected)
        t = t or { pos = n + 1, len = 0 }
        fail(t.pos, t.len, "unexpected", nil, expected)
    end

    local function check(e, t, word)
        if (e.since or 1) > GRAMMAR then fail(t.pos, t.len, "since", word) end
        if not Available(e) then fail(t.pos, t.len, "unavailable", word) end
    end

    local function number(e, t)
        if t.dec then fail(t.pos, t.len, "bad_value") end
        if e.kind == "money" then
            return t.v * (UNITS[t.unit] or 1)
        end
        if t.unit then fail(t.pos, t.len, "unit", t.unit, {}) end
        return t.v
    end

    local function values(e)
        local kind = e.kind
        local tk = toks[p]
        if not tk then unexpected(nil, { "value" }) end
        if kind == "num" or kind == "money" then
            p = p + 1
            if tk.k == "range" and kind == "num" then
                return RangeArg(tk), tk
            elseif tk.k == "num" then
                return { op = "=", n = number(e, tk) }, tk
            end
            fail(tk.pos, tk.len, "bad_value")
        end
        local vals, last, names = {}, nil, AllValues(e)
        while true do
            tk = toks[p]
            if not tk then unexpected(nil, { "value" }) end
            local v
            if kind == "id" then
                if tk.k ~= "num" or tk.unit or tk.dec then fail(tk.pos, tk.len, "bad_value", tk.v) end
                v = tk.v
            elseif kind == "text" then
                if tk.k == "quoted" then
                    v = tk.v
                elseif tk.k == "ident" or tk.k == "num" then
                    v = tk.raw or tk.v
                end
                if not v or v == "" then fail(tk.pos, tk.len, "bad_value", tk.v) end
            else
                if tk.k == "ident" or tk.k == "quoted" then
                    for _, name in ipairs(names) do
                        if name:lower() == tk.v then v = tk.v break end
                    end
                end
                if not v then fail(tk.pos, tk.len, "bad_value", tk.v or tk.raw, Rules.Values(e)) end
                local c = e.cases and FindCase(e, v)
                if c and c.avail and c.avail() == false then fail(tk.pos, tk.len, "unavailable", v) end
            end
            vals[#vals + 1] = v
            last = tk
            p = p + 1
            if toks[p] and toks[p].k == "comma" then p = p + 1 else break end
        end
        if kind == "text" and #vals == 1 then return { text = vals[1] }, last end
        return { values = vals }, last
    end

    local function ref(e, t)
        if not t or t.k ~= "ident" then unexpected(t, { "field" }) end
        local re = entries[t.v]
        if not re then fail(t.pos, t.len, "unknown_kw", t.v) end
        check(re, t, t.v)
        if re.kind ~= e.kind then fail(t.pos, t.len, "ref_kind", t.v, { e.id }) end
        return re.id
    end

    local function term(t)
        local e = entries[t.v]
        if not e then
            if valueOwner[t.v] then fail(t.pos, t.len, "bare_value", t.v, { valueOwner[t.v] }) end
            fail(t.pos, t.len, "unknown_kw", t.v)
        end
        check(e, t, t.v)
        p = p + 1
        local kind, nx, arg, last = e.kind, toks[p], nil, t
        local numeric = kind == "num" or kind == "money"
        if nx and nx.k == "colon" then
            p = p + 1
            arg, last = values(e)
        elseif nx and nx.k == "op" then
            if not numeric then fail(nx.pos, nx.len, "no_compare", e.id) end
            if nx.v == "=" or nx.v == "!=" then fail(nx.pos, nx.len, "eq_op", e.id, { nx.v }) end
            local num = toks[p + 1]
            local star = toks[p + 2]
            if num and num.k == "num" and star and star.k == "star" then
                if num.unit or num.v <= 0 or num.v > MAX_FACTOR then fail(num.pos, num.len, "bad_factor", num.raw) end
                local r = toks[p + 3]
                arg, last = { op = nx.v, f = num.v, ft = num.frac or Rules.FactorRaw(num.v, num.raw), ref = ref(e, r) }, r
                p = p + 4
                return { k = "term", id = e.id, arg = arg, pos = t.pos, len = last.pos + last.len - t.pos }
            elseif num and num.k == "ident" then
                arg, last = { op = nx.v, f = 1, ref = ref(e, num) }, num
                p = p + 2
                return { k = "term", id = e.id, arg = arg, pos = t.pos, len = last.pos + last.len - t.pos }
            end
            if num and num.k == "num" and num.unit and kind ~= "money" then
                fail(num.pos, num.len, "unit", num.unit, {})
            end
            if not num then unexpected(nil, { "number" }) end
            if num.k ~= "num" then fail(num.pos, num.len, "bad_value") end
            arg, last = { op = nx.v, n = number(e, num) }, num
            p = p + 2
        else
            unexpected(nx, { ":" })
        end
        return { k = "term", id = e.id, arg = arg, pos = t.pos, len = last.pos + last.len - t.pos }
    end

    local function primary(depth)
        local t = toks[p]
        if not t then unexpected(nil, { "term", "(" }) end
        if t.k == "lp" then
            if depth >= MAX_DEPTH then fail(t.pos, t.len, "too_deep") end
            p = p + 1
            local e = ParseOr(depth + 1)
            local c = toks[p]
            if not c then fail(t.pos, t.len, "unclosed") end
            if c.k ~= "rp" then unexpected(c, { ")" }) end
            p = p + 1
            return e
        elseif t.k == "ident" then return term(t)
        end
        unexpected(t, { "term", "(" })
    end

    local function unary(depth)
        local t = toks[p]
        if t and t.k == "not" then
            if depth >= MAX_DEPTH then fail(t.pos, t.len, "too_deep") end
            p = p + 1
            return { k = "not", unary(depth + 1) }
        end
        return primary(depth)
    end

    local STARTS = { ident = true, ["not"] = true, lp = true }

    local function andExpr(depth)
        local first = unary(depth)
        local list = { first }
        while toks[p] do
            local k = toks[p].k
            if k == "and" then
                p = p + 1
                list[#list + 1] = unary(depth)
            elseif STARTS[k] then
                list[#list + 1] = unary(depth)
            else
                break
            end
        end
        if #list == 1 then return first end
        list.k = "and"
        return list
    end

    ParseOr = function(depth)
        local first = andExpr(depth)
        local list = { first }
        while toks[p] and toks[p].k == "or" do
            p = p + 1
            list[#list + 1] = andExpr(depth)
        end
        if #list == 1 then return first end
        list.k = "or"
        return list
    end

    local root = ParseOr(0)
    if toks[p] then unexpected(toks[p]) end
    return root
end

-- The values a rule's text gives one field, lowercased, each once
function Rules.TermValues(text, id)
    local out, seen = {}, {}
    local ok, ast = pcall(Rules.Parse, text)
    if not ok then return out end
    local function walk(n)
        if type(n) ~= "table" then return end
        if n.k == "term" and n.id == id and type(n.arg) == "table" then
            for _, v in ipairs(n.arg.values or {}) do
                if not seen[v] then
                    seen[v] = true
                    out[#out + 1] = v
                end
            end
        end
        for _, c in ipairs(n) do walk(c) end
    end
    walk(ast)
    return out
end

function Rules.Parse(text)
    local body = type(text) == "string" and text:match("^(.*%S)") or nil
    if not body then return nil, { pos = 1, len = 0, code = "unexpected", expected = { "term" } } end
    if #body > MAX_LEN then
        return nil, { pos = MAX_LEN + 1, len = #body - MAX_LEN, code = "too_long" }
    end
    local ok, res = pcall(Run, body:lower())
    if ok then return res end
    if type(res) == "table" then return nil, res end
    error(res, 0)
end

do
    local RESERVED = { ["and"] = true, ["or"] = true, ["not"] = true }

    local function Int(n) return ("%.0f"):format(n) end

    function Rules.MoneyText(n)
        n = math.floor(tonumber(n) or 0)
        if n <= 0 then return "0" end
        local g, s, c = math.floor(n / 10000), math.floor(n / 100) % 100, n % 100
        return (g > 0 and Int(g) .. "g" or "") .. (s > 0 and s .. "s" or "") .. (c > 0 and c .. "c" or "")
    end

    local function Quote(v)
        if v:find('"', 1, true) and not v:find("'", 1, true) then return "'" .. v .. "'" end
        return '"' .. v .. '"'
    end

    -- An unquoted value must come back from the tokenizer as the same single word
    local function Bare(v)
        return v:find("^[%a_\128-\255][%w_\128-\255]*$") ~= nil and not RESERVED[v]
    end

    local function Num(e, n)
        if e.kind == "money" then return Rules.MoneyText(n) end
        return Int(n)
    end

    function Rules.FactorText(f)
        return (("%.4f"):format(f):gsub("0+$", ""):gsub("%.$", ""))
    end

    -- the typed text, kept only where FactorText would round the factor
    function Rules.FactorRaw(f, raw)
        if tonumber(Rules.FactorText(f)) ~= f then return raw end
    end

    function Rules.ArgText(e, arg)
        if not arg then return "" end
        e = e or {}
        if arg.ref then
            local f = tonumber(arg.f) or 1
            local ft = arg.ft or (f ~= 1 and Rules.FactorText(f))
            return arg.op .. (ft and ft .. "*" or "") .. arg.ref
        end
        if arg.lo then return ":" .. Num(e, arg.lo) .. "-" .. Num(e, arg.hi) end
        if arg.op == "=" then return ":" .. Num(e, arg.n) end
        if arg.op then return arg.op .. Num(e, arg.n) end
        local list, out = arg.values or { arg.text }, {}
        for i, v in ipairs(list) do
            if e.kind == "id" then
                out[i] = Int(v)
            elseif e.kind == "enum" and Bare(tostring(v)) then
                out[i] = tostring(v)
            else
                out[i] = Quote(tostring(v))
            end
        end
        return ":" .. table.concat(out, ",")
    end

    local function Text(node)
        local k = node.k
        if k == "term" then return node.id .. Rules.ArgText(entries[node.id], node.arg) end
        if k == "not" then
            local inner = node[1]
            local s = Text(inner)
            if inner.k == "and" or inner.k == "or" then s = "(" .. s .. ")" end
            return "not " .. s
        end
        local parts = {}
        for i = 1, #node do
            local c = node[i]
            local s = Text(c)
            if c.k == "and" or c.k == "or" then s = "(" .. s .. ")" end
            parts[i] = s
        end
        return table.concat(parts, " " .. k .. " ")
    end

    function Rules.ToText(ast)
        if type(ast) ~= "table" then return "" end
        return Text(ast)
    end
end

do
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

    function Rules.Facts(link)
        if not link then return nil end
        local f = facts[link]
        if f then return f end
        if link:find("battlepet:", 1, true) then
            f = PetFacts(link)
            if not f then return nil end
        else
            local name, _, q, _, minLevel, _, _, maxStack, equipLoc, _, sellPrice, classID, subclassID, bindType, expID,
                setID, reagent = GetItemInfo(link)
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
            f = Rules.Facts(ctx.link) or false
            ctx.facts = f
        end
        if f then return f end
        ctx.needData = true
        return nil
    end

    function Rules.Context(ctx, link, itemID, bag, slot, quality, owner, info)
        ctx.link, ctx.itemID, ctx.bag, ctx.slot = link, itemID, bag, slot
        ctx.quality, ctx.owner, ctx.info = quality, owner, info
        ctx.offline = bag == nil
        ctx.facts, ctx.classID, ctx.needData = nil, nil, nil
        return ctx
    end

    local scratch = {}
    -- One field's value for an item link, outside a rule
    function Rules.FieldValue(id, link, quality)
        local e = entries[id]
        if not (e and e.get and link) then return nil end
        return e.get(Rules.Context(scratch, link, nil, nil, nil, quality, nil, nil))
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

    local dataQueued = false
    local function FireData()
        dataQueued = false
        Fire("data")
    end

    local function OnLoaded(_, _, itemID)
        if not pending[itemID] then return end
        pending[itemID] = nil
        pendingN = pendingN - 1
        if pendingN == 0 then loader:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
        Rules.Bump("data")
        if not dataQueued then
            dataQueued = true
            C_Timer.After(0, FireData)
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
        ctx.needData = nil
        local r = rule.fn(ctx)
        if r == nil then
            if ctx.needData then
                Request(ctx.itemID or (link and tonumber(link:match("item:(%d+)"))))
            end
        elseif memo then
            if rule.memoN >= MEMO_CAP then wipe(memo); rule.memoN = 0 end
            memo[link] = r
            rule.memoN = rule.memoN + 1
        end
        return r
    end
end
