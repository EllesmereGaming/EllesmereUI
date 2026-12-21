if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)
local Model = ns.RuleEditorModel

local MAX_SUGGEST = 8
local OPERATORS = { "and", "or", "not" }
local TERM_AFTER = { ["("] = true }
local VALUE_KINDS = { enum = true, text = true, id = true }
local COMPARE = { ">=", "<=", ">", "<", ":" }

local function Comparable(e)
    return type(e) == "table" and (e.kind == "num" or e.kind == "money")
end

local function CompareCandidates(head, out)
    for _, op in ipairs(COMPARE) do
        out[#out + 1] = { label = op, insert = head .. op, kind = "op" }
    end
end

local function MapCaret(esc, caret)
    local i, n = 1, 0
    while i <= caret do
        if esc:byte(i) == 124 and esc:byte(i + 1) == 124 then
            if i + 1 > caret then break end
            i = i + 2
        else
            i = i + 1
        end
        n = n + 1
    end
    return n
end

local function InQuote(s)
    local q
    for i = 1, #s do
        local c = s:sub(i, i)
        if q then
            if c == q then q = nil end
        elseif c == '"' or c == "'" then
            q = c
        end
    end
    return q ~= nil
end

-- How well s contains q: 0 starts with it, 1 at a word start, 2 anywhere; nil when absent; second value the position
local function MatchRank(s, q)
    if q == "" then return 0, 1 end
    local at = s:find(q, 1, true)
    if not at then return nil end
    if at == 1 then return 0, 1 end
    local p = at
    while p do
        if s:sub(p - 1, p - 1):find("[^%w]") then return 1, p end
        p = s:find(q, p + 1, true)
    end
    return 2, at
end

local function RankFirst(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.pos ~= b.pos then return a.pos < b.pos end
    if a.len ~= b.len then return a.len < b.len end
end

local function ByRank(a, b)
    local r = RankFirst(a, b)
    if r ~= nil then return r end
    return a.order < b.order
end

local function ByRankLabel(a, b)
    local r = RankFirst(a, b)
    if r ~= nil then return r end
    return a.label < b.label
end

-- out[1..MAX_SUGGEST] = the best of found by cmp
local function Top(found, out, cmp)
    table.sort(found, cmp)
    for i = 1, math.min(#found, MAX_SUGGEST) do out[i] = found[i] end
end

local function KeywordMatch(e, prefix)
    local r, at = MatchRank(e.id, prefix)
    if r then return r, at end
    for _, a in ipairs(e.aliases or {}) do
        r, at = MatchRank(a:lower(), prefix)
        if r then return r + 3, at end
    end
end

local function EnumCandidates(e, p2, prefix, full, out)
    local used = {}
    for v in (p2:match(":([%w_,\128-\255]*)$") or ""):gmatch("[%w_\128-\255]+") do used[v:lower()] = true end
    for v in p2:gmatch('"([^"]*)"') do used[v:lower()] = true end
    local found = {}
    for i, name in ipairs(ns.Rules.Values(e) or {}) do
        local lv = tostring(name):lower()
        local rank, at = MatchRank(lv, prefix)
        if rank and not used[lv] and lv ~= full then
            local ins = lv:find("^[%w_\128-\255]+$") and lv or ('"' .. lv .. '"')
            found[#found + 1] = { label = lv, insert = ins, kind = "val", test = e.id .. ":" .. ins,
                rank = rank, pos = at, len = 0, order = i }
        end
    end
    Top(found, out, ByRank)
end

function Model.Candidates(esc, caret)
    local Rules = ns.Rules
    local out = {}
    if type(esc) ~= "string" then return out, 0, 0 end
    caret = math.max(0, math.min(tonumber(caret) or #esc, #esc))
    local u = Model.Unescape(esc)
    local at = MapCaret(esc, caret)
    local left = u:sub(1, at)
    local word = left:match("[%w_\128-\255]*$")
    local right = u:sub(at + 1):match("^[%w_\128-\255]*")
    local from = #Model.Escape(u:sub(1, at - #word))
    local to = #Model.Escape(u:sub(1, at + #right))
    if InQuote(left) then return out, from, to end
    local p2 = left:sub(1, #left - #word):gsub("%s+$", "")
    local prefix, full = word:lower(), (word .. right):lower()

    local flat = (p2:gsub('"[^"]*"', "q"):gsub("'[^']*'", "q"))
    local field = flat:match("([%a_][%w_\128-\255]*):$") or flat:match("([%a_][%w_\128-\255]*):[%w_,\128-\255]*,$")
    if field then
        local e = Rules.Lookup(field)
        if e and e.kind == "enum" and Rules.Usable(e) then
            EnumCandidates(e, p2, prefix, full, out)
        end
        return out, from, to
    end
    local opField = flat:match("([%a_][%w_\128-\255]*)%s*[<>]=?$")
        or flat:match("([%a_][%w_\128-\255]*)%s*[<>]=?%s*[%d%./]+%s*%*$")
    if opField then
        local e = Rules.Lookup(opField:lower())
        if Comparable(e) and (word == "" or word:find("^[%a_]")) then
            local found = {}
            for f in Rules.Keywords() do
                local rank, at = MatchRank(f.id, prefix)
                if f.kind == e.kind and rank and f.id ~= full and f.id ~= e.id then
                    found[#found + 1] = { label = f.id, insert = f.id, kind = "kw", rank = rank, pos = at,
                        len = #f.id, order = #found }
                end
            end
            Top(found, out, ByRank)
        end
        return out, from, to
    end
    if p2:find("[:,<>=]$") then return out, from, to end

    local before = p2:match("([%a_][%w_\128-\255]*)$")
    local prev = before and p2:sub(1, #p2 - #before):match("(%S)%s*$")
    local beforeE = before and not (prev and prev:find("[:,<>=]")) and Rules.Lookup(before:lower())
    if word == "" and Comparable(beforeE) then
        CompareCandidates("", out)
        return out, from, to
    end
    if word ~= "" and right == "" and Comparable(Rules.Lookup(prefix)) then
        local pp = p2:match("(%S)$")
        if not (pp and pp:find("[:,<>=]")) then
            CompareCandidates(word, out)
            return out, from, to
        end
    end

    local termPos = p2 == "" or TERM_AFTER[p2:sub(-1)] or p2:find("%f[%w_]and$") or p2:find("%f[%w_]or$")
        or p2:find("%f[%w_]not$")
    if word == "" then
        if not termPos then
            local pad = left:sub(-1) == " " and "" or " "
            for _, op in ipairs(OPERATORS) do
                out[#out + 1] = { label = op, insert = pad .. op .. " ", kind = "op" }
            end
        end
        return out, from, to
    end
    if not word:find("^[%a_]") then return out, from, to end

    local found = {}
    for e in Rules.Keywords() do
        local rank, at = KeywordMatch(e, prefix)
        if rank then
            local ins = VALUE_KINDS[e.kind] and (e.id .. ":") or e.id
            if ins:lower() ~= full then
                found[#found + 1] = { label = ins, insert = ins, kind = "kw", rank = rank, pos = at, len = #e.id,
                    order = #found }
            end
        end
    end
    Top(found, out, ByRankLabel)
    if not termPos then
        for _, w in ipairs({ "and", "or" }) do
            if w:sub(1, #prefix) == prefix and w ~= full and #out < MAX_SUGGEST then
                out[#out + 1] = { label = w, insert = w .. " ", kind = "op" }
            end
        end
    end
    return out, from, to
end

-- The bracket next to the caret (at = characters left of it) and its partner, or nil when it has none.
function Model.BracketPair(text, at)
    if type(text) ~= "string" then return nil end
    local partner, stack, q = {}, {}, nil
    for i = 1, #text do
        local c = text:sub(i, i)
        if q then
            if c == q then q = nil end
        elseif c == '"' or c == "'" then
            q = c
        elseif c == "(" then
            stack[#stack + 1] = i
            partner[i] = false
        elseif c == ")" then
            local o = table.remove(stack)
            partner[i] = o or false
            if o then partner[o] = i end
        end
    end
    at = tonumber(at) or 0
    for _, i in ipairs({ at, at + 1 }) do
        if partner[i] ~= nil then return i, partner[i] or nil end
    end
    return nil
end

function Model.Accept(text, caret, cand)
    local _, from, to = Model.Candidates(text, caret)
    local ins = Model.Escape(cand.insert)
    return text:sub(1, from) .. ins .. text:sub(to + 1), from + #ins
end
Model.MapCaret = MapCaret
