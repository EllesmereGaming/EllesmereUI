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
local valueSpots

local function LatinLower(c)
    local b = c:byte()
    if b ~= 151 then return "\195" .. string.char(b + 32) end
end
local function CyrillicLower(c)
    local b = c:byte()
    if b < 144 then return "\209" .. string.char(b + 16) end
    if b < 160 then return "\208" .. string.char(b + 32) end
    return "\209" .. string.char(b - 32)
end

-- string.lower that also lowers the Latin-1 and Cyrillic capitals of UTF-8 text
function Rules.Lower(s)
    s = s:lower()
    if not s:find("[\195\208]") then return s end
    return (s:gsub("\195([\128-\158])", LatinLower):gsub("\208([\128-\175])", CyrillicLower))
end
local Lower = Rules.Lower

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

-- The rank an ordered enum's value compares by (e.rank: raw value -> rank); nil: it has none
function Rules.RankOf(e, value)
    local raws = e.map and e.map[value] or { value }
    return e.rank[raws[1]]
end

-- an ordered enum compared with one of its values (quality>=epic)
local function CompileOrdered(e, arg)
    local get, rank, n, op = e.get, e.rank, Rules.RankOf(e, arg.value), arg.op
    local test = NumTest({ op = op, n = n })
    return function(ctx)
        local v = get(ctx)
        if not v then return v end
        local r = rank[v]
        return r ~= nil and test(r)
    end
end

function Rules.CompileField(e, arg)
    if arg.value ~= nil and e.rank then return CompileOrdered(e, arg) end
    return COMPILE[e.kind](e.get, arg, e.map)
end

-- The values of an ordered enum that compare, in their order
function Rules.RankedValues(e)
    local out = {}
    if not e.rank then return out end
    for _, v in ipairs(Rules.Values(e)) do
        if Rules.RankOf(e, Lower(tostring(v))) ~= nil then out[#out + 1] = v end
    end
    table.sort(out, function(a, b) return Rules.RankOf(e, Lower(tostring(a))) < Rules.RankOf(e, Lower(tostring(b))) end)
    return out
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
Rules.FindCase = FindCase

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
    Rules.FlushCompiled()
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
                        if Lower(name) == tk.v then v = tk.v break end
                    end
                    if not v and e.accept then
                        for _, word in ipairs(e.accept()) do
                            if Lower(word) == tk.v then v = tk.v break end
                        end
                    end
                elseif e.raw and tk.k == "num" and not (tk.unit or tk.dec) then
                    v = tk.v
                end
                if not v then fail(tk.pos, tk.len, "bad_value", tk.v or tk.raw, Rules.Values(e)) end
                if valueSpots then valueSpots[#valueSpots + 1] = { id = e.id, pos = tk.pos, len = tk.len, v = v } end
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
        elseif nx and nx.k == "op" and e.rank then
            if nx.v == "=" or nx.v == "!=" then fail(nx.pos, nx.len, "eq_op", e.id, { nx.v }) end
            local vt = toks[p + 1]
            if not vt then unexpected(nil, { "value" }) end
            local v
            if vt.k == "ident" or vt.k == "quoted" then
                for _, name in ipairs(AllValues(e)) do
                    if Lower(name) == vt.v then v = vt.v break end
                end
            elseif e.raw and vt.k == "num" and not (vt.unit or vt.dec) then
                v = vt.v
            end
            if v == nil or Rules.RankOf(e, v) == nil then
                fail(vt.pos, vt.len, "bad_value", vt.v or vt.raw, Rules.RankedValues(e))
            end
            if valueSpots then valueSpots[#valueSpots + 1] = { id = e.id, pos = vt.pos, len = vt.len, v = v } end
            arg, last = { op = nx.v, value = v }, vt
            p = p + 2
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
    local ok, res = pcall(Run, Lower(body))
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
        if arg.op and arg.value ~= nil then
            local v = arg.value
            if type(v) == "number" then return arg.op .. Int(v) end
            return arg.op .. (Bare(v) and v or Quote(v))
        end
        if arg.op then return arg.op .. Num(e, arg.n) end
        local list, out = arg.values or { arg.text }, {}
        for i, v in ipairs(list) do
            if e.kind == "id" or type(v) == "number" then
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

    function Rules.ValueText(v)
        if Bare(v) then return v end
        return Quote(v)
    end
end

-- text with each value of field id that fn(value) maps to a word replaced by it; text as given when it does not parse
function Rules.MapValues(text, id, fn)
    if type(text) ~= "string" then return text end
    local spots = {}
    valueSpots = spots
    local ok, ast = pcall(Rules.Parse, text)
    valueSpots = nil
    if not (ok and ast) then return text end
    for i = #spots, 1, -1 do
        local s = spots[i]
        local w = s.id == id and fn(s.v)
        if w then text = text:sub(1, s.pos - 1) .. Rules.ValueText(w) .. text:sub(s.pos + s.len) end
    end
    return text
end
