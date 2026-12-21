if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local M = {}
ns.RuleBuilderModel = M
M.MAX_LEVEL = 5

local NUM_CMPS = { "=", ">", ">=", "<", "<=" }
local REF_CMPS = { [">"] = true, [">="] = true, ["<"] = true, ["<="] = true }

local function Numeric(kind) return kind == "num" or kind == "money" end
local function Ranked(P) return P ~= nil and P.e ~= nil and P.e.rank ~= nil end
-- an enum condition picks from the list unless it compares an ordered field (quality>=epic)
local function Listed(P, cmp) return P ~= nil and P.values ~= nil and (cmp == "is" or not Ranked(P)) end
M.Listed = Listed

function M.Label(id)
    local e = ns.Rules.Lookup(id)
    return e and e.label or id
end

function M.Group(op, items, neg)
    return { k = "group", op = op or "and", items = items or {}, neg = neg and true or false }
end

function M.CanAddGroup(level) return level < M.MAX_LEVEL end

-- The fields a condition can test, in keyword order
function M.Props()
    local Rules = ns.Rules
    local props, byKey = {}, {}
    for e in Rules.Keywords() do
        local P = { key = e.id, label = M.Label(e.id), kind = e.kind, e = e }
        if e.kind == "enum" then
            P.values = {}
            for i, v in ipairs(Rules.Values(e) or {}) do P.values[i] = Rules.Lower(tostring(v)) end
        end
        byKey[e.id] = P
        props[#props + 1] = P
    end
    return props, byKey
end

function M.Prop(key)
    local _, byKey = M.Props()
    return byKey[key]
end

local function NumberLabel(key, n)
    local GetClass, GetSub = C_Item.GetItemClassInfo, C_Item.GetItemSubClassInfo
    if key == "type" and GetClass then return GetClass(n) end
    if key == "subtype" and GetSub then
        local sub = GetSub(math.floor(n / 256), n % 256)
        local class = GetClass and GetClass(math.floor(n / 256))
        if sub and class then return sub .. " (" .. class .. ")" end
        return sub
    end
end

-- The game's name for a type, subtype, quality or slot word; a subtype of several classes leaves the class out
local function GameName(P, v)
    local raws = P.e and P.e.map and P.e.map[v]
    local raw = raws and raws[1]
    if raw == nil then return nil end
    if P.key == "subtype" and #raws > 1 then
        return C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(math.floor(raw / 256), raw % 256)
    end
    if P.key == "type" or P.key == "subtype" then return NumberLabel(P.key, raw) end
    if P.key == "quality" then return _G["ITEM_QUALITY" .. raw .. "_DESC"] end
    if P.key == "slot" then return _G[raw] end
end

-- An enum field's menu entries: its names, then any selected game number with the game's name for it
function M.ValueItems(P, selected)
    local out, known = {}, {}
    for n, v in ipairs(P and P.values or {}) do
        out[n] = { key = v, label = P.key == "has" and M.Label(v) or GameName(P, v) or v }
        known[v] = true
    end
    for _, v in ipairs(selected or {}) do
        local n = not known[v] and tonumber(v)
        if n then
            known[v] = true
            out[#out + 1] = { key = v, label = NumberLabel(P.key, n) or v }
        end
    end
    return out
end

function M.Cmps(P)
    if not P then return {} end
    if P.kind == "text" then return { "contains" } end
    if Numeric(P.kind) then
        local out = {}
        for i, op in ipairs(NUM_CMPS) do out[i] = op end
        if P.kind == "num" then out[#out + 1] = "range" end
        return out
    end
    if Ranked(P) then return { "is", ">", ">=", "<", "<=" } end
    return { "is" }
end

function M.CanRef(P, cmp) return P ~= nil and Numeric(P.kind) and REF_CMPS[cmp] == true end

-- Other fields a number field can be compared with: the same kind
function M.Refs(P)
    local out = {}
    if not (P and Numeric(P.kind)) then return out end
    for _, R in ipairs((M.Props())) do
        if R.kind == P.kind and R.key ~= P.key then out[#out + 1] = R end
    end
    return out
end

function M.CmpLabel(cmp)
    if cmp == "is" then return EllesmereUI.L("is") end
    if cmp == "contains" then return EllesmereUI.L("contains") end
    if cmp == "range" then return EllesmereUI.L("between") end
    return cmp
end

function M.Cond(prop, cmp, values, arg, neg)
    return { k = "cond", prop = prop, cmp = cmp, values = values, arg = arg, neg = neg and true or false }
end

local function Reset(c, P)
    c.prop, c.cmp, c.values, c.arg, c.text, c.bad, c.ref = P.key, M.Cmps(P)[1], nil, nil, nil, false, nil
    if Numeric(P.kind) then c.cmp = ">=" end
    if P.values then c.values = {} end
    return c
end

-- A new condition starts blank: no field, so it is unfinished until one is picked
function M.NewCond(P)
    if not P then return M.Cond() end
    return Reset(M.Cond(), P)
end

function M.SetProp(c, P) Reset(c, P) end

-- ok, arg: the value box text read the way the rule text would read it
function M.ParseValue(e, cmp, s, ref)
    s = type(s) == "string" and s:match("^%s*(.-)%s*$") or ""
    if ref then
        if not (e and REF_CMPS[cmp]) then return false end
        local a, b = s:match("^(%d+)/(%d+)$")
        local f = s == "" and 1 or (a and tonumber(b) > 0 and tonumber(a) / tonumber(b))
            or (s:find("^%d+%.?%d*$") and tonumber(s))
        if not f or f <= 0 or f > 1000 then return false end
        return true, { op = cmp, f = f, ft = a and s or ns.Rules.FactorRaw(f, s), ref = ref }
    end
    if s == "" or not e then return false end
    local numeric = Numeric(e.kind)
    local colon = cmp == "=" or cmp == "range" or not (numeric or e.rank and cmp ~= "is")
    local ok, ast = pcall(ns.Rules.Parse, e.id .. (colon and ":" or cmp) .. s)
    if ok and ast and ast.k == "term" and ast.id == e.id and ast.arg then
        local arg = ast.arg
        if numeric and ((cmp == "range") ~= (arg.lo ~= nil)) then return false end
        return true, arg
    end
    if e.kind == "text" and not (s:find('"', 1, true) and s:find("'", 1, true)) then
        return true, { text = ns.Rules.Lower(s) }
    end
    return false
end

function M.ValueText(e, arg)
    if not arg or not e then return "" end
    if arg.ref then
        local f = tonumber(arg.f) or 1
        return arg.ft or (f ~= 1 and ns.Rules.FactorText(f)) or ""
    end
    local t = ns.Rules.ArgText(e, arg)
    if arg.op and arg.op ~= "=" then return t:sub(#arg.op + 1) end
    if e.kind == "text" and arg.text and not arg.text:find("^[\"']") and not arg.text:find(",", 1, true) then
        return arg.text
    end
    return t:sub(2)
end

function M.Reparse(c)
    local P = M.Prop(c.prop)
    if not P or Listed(P, c.cmp) then return end
    if not c.text then c.text = M.ValueText(P.e, c.arg) end
    local ok, arg = M.ParseValue(P.e, c.cmp, c.text, c.ref)
    c.bad = not ok
    c.arg = ok and arg or nil
end

local function CondAST(c)
    local P = M.Prop(c.prop)
    if not P or c.bad then return nil end
    local arg
    if Listed(P, c.cmp) then
        if not c.values or #c.values == 0 then return nil end
        arg = { values = {} }
        for i, v in ipairs(c.values) do arg.values[i] = v end
    else
        if not c.arg then return nil end
        arg = c.arg
        if c.ref then
            arg = { op = c.cmp, f = arg.f, ft = arg.ft, ref = c.ref }
        elseif arg.value ~= nil then
            arg = { op = c.cmp, value = arg.value }
        elseif Numeric(P.kind) and not arg.lo then
            arg = { op = c.cmp, n = arg.n }
        end
    end
    local node = { k = "term", id = P.key, arg = arg }
    if c.neg then node = { k = "not", node } end
    return node
end

function M.SetCmp(node, cmp)
    local P = M.Prop(node.prop)
    node.cmp = cmp
    if node.ref and not M.CanRef(P, cmp) then node.ref, node.text = nil, "" end
    if Listed(P, cmp) then
        node.values = node.values or {}
        node.bad = false
    elseif P and P.values and node.text == nil then
        node.text = node.values and node.values[1] or ""
    end
    if P and not Listed(P, cmp) then
        node.text = M.CleanValue(P.e, cmp, node.text, node.ref)
        M.Reparse(node)
    end
end

-- ast (nil for an empty builder), ok (false while a condition is unfinished)
function M.ToAST(node)
    if node.k == "cond" then
        local a = CondAST(node)
        return a, a ~= nil
    end
    local list = {}
    for _, item in ipairs(node.items) do
        local a, ok = M.ToAST(item)
        if not ok then return nil, false end
        if a then list[#list + 1] = a end
    end
    if #list == 0 then return nil, true end
    local out = list[1]
    if #list > 1 then
        list.k = node.op
        out = list
    end
    if node.neg then out = { k = "not", out } end
    return out, true
end

local function CondOf(node, neg, byKey)
    local P = byKey[node.id]
    local a = node.arg
    if not P or a == nil then return nil end
    if a.op and a.value ~= nil and Ranked(P) then return M.Cond(P.key, a.op, nil, a, neg) end
    if P.values then
        local vals = {}
        for i, v in ipairs(a.values or {}) do vals[i] = ns.Rules.Lower(tostring(v)) end
        return M.Cond(P.key, "is", vals, nil, neg)
    end
    if P.kind == "text" then return M.Cond(P.key, "contains", nil, a, neg) end
    if not Numeric(P.kind) then return M.Cond(P.key, "is", nil, a, neg) end
    if a.lo then return M.Cond(P.key, "range", nil, a, neg) end
    if a.ref then
        if not REF_CMPS[a.op] or not byKey[a.ref] then return nil end
        local c = M.Cond(P.key, a.op, nil, { op = a.op, f = a.f, ft = a.ft, ref = a.ref }, neg)
        c.ref = a.ref
        return c
    end
    return M.Cond(P.key, a.op or "=", nil, a, neg)
end

local function Add(g, node, level, neg, byKey)
    local k = node.k
    if k == "not" then
        if node[1] == nil then return false end
        return Add(g, node[1], level, not neg, byKey)
    end
    if k == "term" then
        local c = CondOf(node, neg, byKey)
        if not c then return false end
        g.items[#g.items + 1] = c
        return true
    end
    if k ~= "and" and k ~= "or" then return false end
    if not M.CanAddGroup(level) then return false end
    local sub = M.Group(k, {}, neg)
    g.items[#g.items + 1] = sub
    for i = 1, #node do
        if not Add(sub, node[i], level + 1, false, byKey) then return false end
    end
    return true
end

-- Root group of the rule, or nil when the builder cannot show it
function M.FromAST(ast)
    local root = M.Group("and")
    if ast == nil then return root end
    local _, byKey = M.Props()
    if ast.k == "and" or ast.k == "or" then
        root.op = ast.k
        for i = 1, #ast do
            if not Add(root, ast[i], 1, false, byKey) then return nil end
        end
        return root
    end
    if not Add(root, ast, 1, false, byKey) then return nil end
    return root
end

-- Characters a value box drops as they are typed; nil keeps everything.
function M.Disallowed(e, cmp, ref)
    if not e then return nil end
    if ref then return "[^%d%./]" end
    if e.kind == "id" then return "[^%d,%s]" end
    if e.kind == "money" then return "[^%dgscGSC%s]" end
    if e.kind == "num" then return cmp == "range" and "[^%d%-%s]" or "[^%d]" end
    return nil
end

function M.CleanValue(e, cmp, s, ref)
    local pat = M.Disallowed(e, cmp, ref)
    if not pat or type(s) ~= "string" then return s end
    return (s:gsub(pat, ""))
end

function M.Hint(e, cmp, ref)
    if not e then return "" end
    if ref then return "1" end
    if e.kind == "id" then return "12345, 67890" end
    if e.kind == "money" then return "1g50s" end
    if e.kind == "text" then return EllesmereUI.L("part of the name") end
    if e.kind == "num" then return cmp == "range" and "600-620" or "600" end
    if e.rank and cmp ~= "is" then
        local v = ns.Rules.RankedValues(e)
        return v[math.ceil(#v / 2)] or ""
    end
    return ""
end


local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local ROW_H, GROUP_INDENT = 30, 18
local CONN_W, PROP_W, CMP_W, VALUE_W, NOT_W, REF_W, TIMES_W = 72, 124, 76, 168, 72, 110, 14
local PAREN_X = CONN_W + 4 + NOT_W + 6
local REMOVE_W, MIN_VALUE_W = 24, 60
local cmpFit  -- CMP_W widened to the longest comparator label, measured once

local function FitCmp(dd)
    if not cmpFit then
        local lbl, w = dd._euiLbl, 0
        for _, c in ipairs({ "is", "contains", "range", ">=", "<=" }) do
            lbl:SetText(M.CmpLabel(c))
            w = math.max(w, lbl:GetStringWidth() or 0)
        end
        lbl:SetText("")
        -- the label sits 12px in and stops 5px short of the arrow
        cmpFit = math.max(CMP_W, math.ceil(w) + 44)
    end
    EUI.PanelPP.Size(dd, cmpFit, 26)
    return cmpFit
end
local LEVEL_COLORS = {
    { 1, 1, 1 }, { 0.05, 0.82, 0.62 }, { 0.45, 0.65, 1 }, { 0.95, 0.6, 0.25 }, { 0.85, 0.45, 0.9 },
}

local Builder = {}
Builder.__index = Builder
ns.RuleBuilder = {}

local function Escape(s) return ns.RuleEditorModel.Escape(s) end
local function Unescape(s) return ns.RuleEditorModel.Unescape(s) end

local function Button(parent, w, text, tip)
    local b = ns.RuleUI.Button(parent, text, false, "LEFT", parent, "LEFT", 0, 0)
    b:SetSize(w, 24)
    if tip then
        b:HookScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, tip) end)
        b:HookScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    end
    return b
end

local function Take(pool, i, make, owner)
    local f = pool[i]
    if not f then f = make(owner); pool[i] = f end
    return f
end

-- Hides pool[n+1..] and clears the named fields on each
local function HideFrom(pool, n, ...)
    for i = n + 1, #pool do
        local f = pool[i]
        f:Hide()
        for k = 1, select("#", ...) do f[select(k, ...)] = nil end
    end
end

local function Dropdown(B, parent, w, values, order, get, set)
    local dd, lbl = EUI.BuildDropdownControl(parent, w, parent:GetFrameLevel() + 2, values, order, get, set)
    dd._draft = true
    EUI.PanelPP.Size(dd, w, 26)
    dd._euiLbl = lbl
    return ns.LiftMenu(dd, B.popup)
end

local function TextButton(parent, size, text)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, ROW_H)
    b.lbl = EUI.MakeFont(b, 18, nil, 1, 1, 1, 0.75)
    b.lbl:SetPoint("CENTER")
    b.lbl:SetText(text)
    return b
end

local function Glow(blk, on)
    if not blk then return end
    local c = blk.color
    blk.bar:SetColorTexture(c[1], c[2], c[3], on and 1 or 0.55)
    blk.bar:SetWidth(on and 3 or 2)
    blk.bg:SetColorTexture(c[1], c[2], c[3], on and 0.10 or 0.035)
    for _, p in ipairs(blk.parens) do p.lbl:SetTextColor(c[1], c[2], c[3], on and 1 or 0.8) end
end

local function GlowEnter(self) Glow(self.blk, true) end
local function GlowLeave(self) Glow(self.blk, false) end


local function PaintBox(row)
    if row.node and row.node.bad then
        row.box._brd:SetColor(0.9, 0.2, 0.2, 0.9)
    else
        row.box._brd:SetColor(1, 1, 1, 0.12)
    end
    row.hint:SetShown(row.box:GetText() == "")
end

function Builder:Changed()
    local ast, ok = M.ToAST(self.root)
    if self.onChange then self.onChange(ast, ok) end
end

function Builder:Queue()
    if self.queued then return end
    self.queued = true
    C_Timer.After(0, self.flush)
end

function Builder:AddCond(g)
    g.items[#g.items + 1] = M.NewCond()
    self:Layout()
    self:Changed()
end

function Builder:AddGroup(g, level)
    if not M.CanAddGroup(level) then return end
    g.items[#g.items + 1] = M.Group(g.op == "and" and "or" or "and", {})
    self:Layout()
    self:Changed()
end

function Builder:Remove(row)
    local items = row.parent and row.parent.items
    if not items then return end
    for i = 1, #items do
        if items[i] == row.node then
            table.remove(items, i)
            break
        end
    end
    self:Layout()
    self:Changed()
end

function Builder:SetOp(g, op)
    if not g or g.op == op then return end
    g.op = op
    self:Queue()
    self:Changed()
end

function Builder:SetNeg(g, neg)
    if not g or g.neg == neg then return end
    g.neg = neg
    self:Changed()
end

function Builder:SetProp(node, key)
    local P = M.Prop(key)
    if not node or not P then return end
    M.SetProp(node, P)
    self:Queue()
    self:Changed()
end

function Builder:SetCmp(node, cmp)
    if not node or node.cmp == cmp then return end
    M.SetCmp(node, cmp)
    self:Queue()
    self:Changed()
end

function Builder:SetRef(node, key)
    key = key ~= "" and key or nil
    if not node or node.ref == key then return end
    node.ref, node.text = key, ""
    M.Reparse(node)
    self:Queue()
    self:Changed()
end

function Builder:SetValue(node, v, on)
    if not node then return end
    local list = {}
    for _, x in ipairs(node.values or {}) do
        if x ~= v then list[#list + 1] = x end
    end
    if on then list[#list + 1] = v end
    node.values = list
    self:Changed()
end

function Builder:SetValueText(row, raw)
    local node = row.node
    if not node then return end
    local P = M.Prop(node.prop)
    local e = P and P.e
    local text = Unescape(raw)
    local clean = M.CleanValue(e, node.cmp, text, node.ref)
    if clean ~= text then
        local pos = row.box:GetCursorPosition() - (#text - #clean)
        row.box:SetText(Escape(clean))
        row.box:SetCursorPosition(math.max(0, pos))
    end
    node.text = clean
    M.Reparse(node)
    PaintBox(row)
    self:Changed()
end

local function FillProps(values, order)
    wipe(values)
    wipe(order)
    values._noLoc = true
    for i, P in ipairs((M.Props())) do
        order[i] = P.key
        values[P.key] = P.label
    end
end

local function NewRow(self)
    local B = self
    local row = CreateFrame("Frame", nil, self.child)
    row:SetHeight(ROW_H)

    local connValues = { _noLoc = true, ["and"] = EllesmereUI.L("and"), ["or"] = EllesmereUI.L("or") }
    row.conn = Dropdown(self, row, CONN_W, connValues, { "and", "or" },
        function() return row.parent and row.parent.op end, function(v) B:SetOp(row.parent, v) end)
    row.conn:SetPoint("LEFT", row, "LEFT", 0, 0)

    local negValues = { _noLoc = true, pos = " ", neg = EllesmereUI.L("not") }
    row.notBtn = Dropdown(self, row, NOT_W, negValues, { "pos", "neg" },
        function() return row.node and row.node.neg and "neg" or "pos" end,
        function(v) B:SetNeg(row.node, v == "neg") end)
    row.notBtn:SetPoint("LEFT", row, "LEFT", CONN_W + 4, 0)

    row.open = TextButton(row, 16, "(")
    row.open:SetPoint("LEFT", row, "LEFT", PAREN_X, 0)
    row.open:SetScript("OnEnter", GlowEnter)
    row.open:SetScript("OnLeave", GlowLeave)

    row.propValues, row.propOrder = {}, {}
    row.prop = Dropdown(self, row, PROP_W, row.propValues, row.propOrder,
        function() return row.node and row.node.prop end, function(v) B:SetProp(row.node, v) end)
    row.prop:SetPoint("LEFT", row, "LEFT", PAREN_X, 0)

    row.cmpValues, row.cmpOrder = { _noLoc = true }, {}
    row.cmp = Dropdown(self, row, CMP_W, row.cmpValues, row.cmpOrder,
        function() return row.node and row.node.cmp end, function(v) B:SetCmp(row.node, v) end)
    row.cmp:SetPoint("LEFT", row.prop, "RIGHT", 4, 0)
    FitCmp(row.cmp)

    row.box = ns.MakeRuleBox(row, VALUE_W, 26, ns.Rules.MAX_LEN)
    row.box:SetPoint("LEFT", row.cmp, "RIGHT", 4, 0)
    row.box:SetScript("OnTextChanged", function(box, userInput)
        if userInput then B:SetValueText(row, box:GetText()) end
    end)
    row.hint = EUI.MakeFont(row.box, 12, nil, 1, 1, 1, 0.25)
    row.hint:SetPoint("LEFT", row.box, "LEFT", 8, 0)

    row.refValues, row.refOrder = { _noLoc = true }, {}
    row.ref = Dropdown(self, row, REF_W, row.refValues, row.refOrder,
        function() return row.node and row.node.ref or "" end, function(v) B:SetRef(row.node, v) end)
    row.ref:SetPoint("LEFT", row.box, "RIGHT", TIMES_W, 0)
    row.times = EUI.MakeFont(row, 12, nil, 1, 1, 1, 0.6)
    row.times:SetPoint("CENTER", row.box, "RIGHT", TIMES_W / 2, 0)
    row.times:SetText("x")

    local function Items()
        local P = row.node and M.Prop(row.node.prop)
        return M.ValueItems(P, row.node and row.node.values)
    end
    local function Has(v)
        for _, x in ipairs(row.node and row.node.values or {}) do
            if x == v then return true end
        end
        return false
    end
    row.multi, row.multiRefresh = EUI.BuildVisOptsCBDropdown(row, VALUE_W, row:GetFrameLevel() + 2, Items, Has,
        function(v, on) B:SetValue(row.node, v, on) end, nil, 10, true, false, nil,
        { undo = false, noAllLabel = true, emptyLabel = "Select..." })
    EUI.PanelPP.Size(row.multi, VALUE_W, 26)
    row.multi:SetPoint("LEFT", row.cmp, "RIGHT", 4, 0)
    ns.LiftMenu(row.multi, self.popup)

    row.remove = Button(row, 24, "x", EllesmereUI.L("Remove"))
    row.remove:ClearAllPoints()
    row.remove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.remove:SetScript("OnClick", function() B:Remove(row) end)

    return row
end
function Builder:Row(i) return Take(self.rows, i, NewRow, self) end

local function NewAddRow(self)
    local B = self
    local row = CreateFrame("Frame", nil, self.child)
    row:SetHeight(ROW_H)
    row.addCond = Button(row, 100, EllesmereUI.L("+ Condition"))
    row.addCond:ClearAllPoints()
    row.addCond:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.addCond:SetScript("OnClick", function() B:AddCond(row.node) end)
    row.addGroup = Button(row, 80, EllesmereUI.L("+ Group"))
    row.addGroup:ClearAllPoints()
    row.addGroup:SetPoint("LEFT", row.addCond, "RIGHT", 4, 0)
    row.addGroup:SetScript("OnClick", function() B:AddGroup(row.node, row.level) end)
    return row
end
function Builder:AddRow(i) return Take(self.adds, i, NewAddRow, self) end

local function NewCloseRow(self)
    local row = CreateFrame("Frame", nil, self.child)
    row:SetHeight(ROW_H)
    row.close = TextButton(row, 16, ")")
    row.close:SetPoint("LEFT", row, "LEFT", PAREN_X, 0)
    row.close:SetScript("OnEnter", GlowEnter)
    row.close:SetScript("OnLeave", GlowLeave)
    return row
end
function Builder:CloseRow(i) return Take(self.closes, i, NewCloseRow, self) end

local function NewBlock(self)
    local blk = CreateFrame("Frame", nil, self.child)
    blk:SetFrameLevel(self.child:GetFrameLevel())
    blk.bg = blk:CreateTexture(nil, "BACKGROUND")
    blk.bg:SetAllPoints()
    blk.bar = blk:CreateTexture(nil, "ARTWORK")
    blk.bar:SetPoint("TOPLEFT", blk, "TOPLEFT", 0, -4)
    blk.bar:SetPoint("BOTTOMLEFT", blk, "BOTTOMLEFT", 0, 4)
    blk.hit = CreateFrame("Frame", nil, blk)
    blk.hit:SetPoint("TOPLEFT", blk, "TOPLEFT", -3, 0)
    blk.hit:SetPoint("BOTTOMRIGHT", blk, "BOTTOMLEFT", 5, 0)
    blk.hit:EnableMouse(true)
    blk.hit.blk = blk
    blk.hit:SetScript("OnEnter", GlowEnter)
    blk.hit:SetScript("OnLeave", GlowLeave)
    blk.parens = {}
    return blk
end
function Builder:Block(i) return Take(self.blocks, i, NewBlock, self) end

function Builder:BindCond(row, node)
    local P = M.Prop(node.prop)
    if row.propGen ~= self.propGen then
        FillProps(row.propValues, row.propOrder)
        row.propGen = self.propGen
        row.prop._invalidateMenu()
    end
    if P then
        row.prop._euiLbl:SetText(P.label)
        row.prop._euiLbl:SetTextColor(1, 1, 1, 1)
    else
        row.prop._euiLbl:SetText(EllesmereUI.L("Select field..."))
        row.prop._euiLbl:SetTextColor(1, 1, 1, 0.4)
    end

    row.cmp:SetShown(P ~= nil)
    local sig = P and (Ranked(P) and P.key or P.kind) or ""
    if row.cmpSig ~= sig then
        local vals, order = row.cmpValues, row.cmpOrder
        wipe(order)
        for i, c in ipairs(M.Cmps(P)) do
            order[i] = c
            vals[c] = M.CmpLabel(c)
        end
        row.cmpSig = sig
        row.cmp._invalidateMenu()
    end
    row.cmp._refreshLabel()

    local listed = Listed(P, node.cmp)
    row.multi:SetShown(listed)
    if listed then row.multiRefresh(true) end
    row.box:SetShown(P ~= nil and not listed)
    local canRef = M.CanRef(P, node.cmp)
    row.ref:SetShown(canRef)
    row.times:SetShown(canRef and node.ref ~= nil)
    -- the value fills the row up to the remove button
    local valueW = math.max(MIN_VALUE_W + (canRef and REF_W + TIMES_W or 0),
        math.floor(row:GetWidth() - PAREN_X - PROP_W - 4 - FitCmp(row.cmp) - 4 - 6 - REMOVE_W))
    EUI.PanelPP.Size(row.box, canRef and valueW - REF_W - TIMES_W or valueW, 26)
    EUI.PanelPP.Size(row.multi, valueW, 26)
    if canRef then
        local refSig = P.key
        if row.refSig ~= refSig then
            local vals, order = row.refValues, row.refOrder
            wipe(order)
            order[1], vals[""] = "", EllesmereUI.L("value")
            for _, R in ipairs(M.Refs(P)) do
                order[#order + 1] = R.key
                vals[R.key] = R.label
            end
            row.refSig = refSig
            row.ref._invalidateMenu()
        end
        row.ref._refreshLabel()
        row.ref._euiLbl:SetTextColor(1, 1, 1, node.ref and 1 or 0.4)
    end
    if P and not listed then
        row.box:SetText(Escape(node.text or M.ValueText(P.e, node.arg)))
        row.hint:SetText(M.Hint(P.e, node.cmp, node.ref))
        PaintBox(row)
    end
end

function Builder:Bind(row, node, parent, index, level)
    row.node, row.parent, row.level = node, parent, level
    local pc = LEVEL_COLORS[level] or LEVEL_COLORS[1]
    row.conn._refreshLabel()
    row.conn._euiLbl:SetTextColor(pc[1], pc[2], pc[3], 1)
    row.conn:SetShown(index > 1)
    local isGroup = node.k == "group"
    row.notBtn._refreshLabel()
    row.open:SetShown(isGroup)
    row.prop:SetShown(not isGroup)
    if isGroup then
        row.cmp:Hide()
        row.box:Hide()
        row.ref:Hide()
        row.times:Hide()
        row.multi:Hide()
    else
        self:BindCond(row, node)
    end
end

function Builder:PlaceAdd(g, level, x0, y)
    self.na = self.na + 1
    local add = self:AddRow(self.na)
    add:ClearAllPoints()
    add:SetPoint("TOPLEFT", self.child, "TOPLEFT", x0, -y)
    add:SetWidth(self.w - x0)
    add.node, add.level = g, level
    add.addGroup:SetShown(M.CanAddGroup(level))
    add:Show()
end

function Builder:Walk(g, level, y)
    local x0 = (level - 1) * GROUP_INDENT
    local child = self.child
    for i, node in ipairs(g.items) do
        self.n = self.n + 1
        local row = self:Row(self.n)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", child, "TOPLEFT", x0, -y)
        row:SetWidth(self.w - x0)
        self:Bind(row, node, g, i, level)
        row:Show()
        local top = y
        y = y + ROW_H
        if node.k == "group" then
            local inner = x0 + GROUP_INDENT
            y = self:Walk(node, level + 1, y)
            self:PlaceAdd(node, level + 1, inner, y)
            y = y + ROW_H
            self.nc = self.nc + 1
            local close = self:CloseRow(self.nc)
            close:ClearAllPoints()
            close:SetPoint("TOPLEFT", child, "TOPLEFT", x0, -y)
            close:SetWidth(self.w - x0)
            close:Show()
            y = y + ROW_H
            self.nb = self.nb + 1
            local blk = self:Block(self.nb)
            blk:ClearAllPoints()
            blk:SetPoint("TOPLEFT", child, "TOPLEFT", inner - 8, -(top + ROW_H))
            blk:SetSize(self.w - inner + 8, y - top - ROW_H * 2)
            blk.color = LEVEL_COLORS[level + 1] or LEVEL_COLORS[1]
            blk.parens[1], blk.parens[2] = row.open, close.close
            row.open.blk, close.close.blk = blk, blk
            Glow(blk, false)
            blk:Show()
        end
    end
    return y
end

function Builder:Layout()
    self.queued = false
    self.n, self.na, self.nb, self.nc = 0, 0, 0, 0
    local y = self:Walk(self.root, 1, 0)
    self:PlaceAdd(self.root, 1, 0, y)
    y = y + ROW_H
    HideFrom(self.rows, self.n, "node", "parent")
    HideFrom(self.adds, self.na, "node")
    HideFrom(self.closes, self.nc)
    HideFrom(self.blocks, self.nb)
    self.child:SetHeight(math.max(1, y))
    if self.updateThumb then self.updateThumb() end
end

-- false when the rule is unsupported; the builder keeps its old rule then
function Builder:SetAST(ast)
    local root = M.FromAST(ast)
    if not root then return false end
    self.root = root
    self.propGen = self.propGen + 1
    self:Layout()
    return true
end

function Builder:ClearFocus()
    for i = 1, #self.rows do self.rows[i].box:ClearFocus() end
end

-- onChange(ast, ok) runs after every edit; popup lifts the dropdown menus above it
function ns.RuleBuilder.Attach(parent, onChange, popup, w, h)
    local B = setmetatable({ rows = {}, adds = {}, closes = {}, blocks = {}, onChange = onChange, popup = popup,
                             w = w - 14, propGen = 0, root = M.Group("and") }, Builder)
    B.flush = function() if B.queued then B:Layout() end end
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    B.frame = f
    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetAllPoints()
    B.child = CreateFrame("Frame", nil, sf)
    B.child:SetSize(B.w, 1)
    sf:SetScrollChild(B.child)
    B.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = ROW_H, child = B.child })
    f:Hide()
    return B
end
