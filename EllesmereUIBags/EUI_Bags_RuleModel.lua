if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

local Model = {}
ns.RuleEditorModel = Model

local DEFAULT_ICON = 134400
local function NewPrio() return ns.RuleCats.DefaultPrio({ isUserCreated = true }) end

local function Trim(s)
    return type(s) == "string" and (s:match("^%s*(.-)%s*$")) or ""
end
-- The first maxChars UTF-8 characters, never a split one
local function Utf8Cut(s, maxChars)
    local out, n = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]?[\128-\191]?[\128-\191]?") do
        if n >= maxChars then break end
        n = n + 1
        out[n] = ch
    end
    return table.concat(out)
end
Model.DEFAULT_ICON, Model.NewPrio, Model.Trim, Model.Utf8Cut = DEFAULT_ICON, NewPrio, Trim, Utf8Cut

function Model.PrioLabels()
    return {
        EllesmereUI.L("Lowest"), EllesmereUI.L("Low"), EllesmereUI.L("Normal"),
        EllesmereUI.L("High"), EllesmereUI.L("Highest"), _noLoc = true,
    }
end

-- "default" stands for no setting (nil)
function Model.GroupByChoices()
    local GB = ns.GroupBy
    local values, order = { default = GB.Label(nil), _noLoc = true }, { "default" }
    for _, m in ipairs(GB.Modes()) do
        values[m] = GB.Label(m)
        order[#order + 1] = m
    end
    return values, order
end

local function CopySet(t)
    local out = {}
    if type(t) == "table" then
        for k, v in pairs(t) do
            if v then out[k] = true end
        end
    end
    return out
end

-- Show When Empty or Hide When Empty: the opposite of what cat does by default when empty
function Model.SeedEmpty(p, cat, win)
    if not ns.SetCategoryEmptyRule then return end
    local hides
    if win and ns.InWindow then hides = ns.InWindow(win, ns.HidesWhenEmpty, cat) else hides = ns.HidesWhenEmpty(cat) end
    p.emptyOK = true
    p.emptyWant = hides and "show" or "hide"
    p.empty = p.key ~= nil and ns.CategoryEmptyRule(p.key) == p.emptyWant
end

local function CopyFlags(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v == true end
    return out
end

-- the fields the editor writes, lists copied
function Model.CopyState(o)
    return { name = o.name, icon = o.icon, rule = o.rule, prio = o.prio, block = CopySet(o.block),
             groupBy = o.groupBy, protect = o.protect, perChar = o.perChar, white = CopySet(o.white),
             sort = o.sort, color = o.color, empty = o.empty, hide = o.hide, sw = CopyFlags(o.sw), layout = o.layout }
end

-- a group header: its name (written on Save), color and this window's group-by
function Model.PendingGroup(mgr, group, win)
    if not mgr:GetGroupMembers(group)[1] then return nil end
    local p = { group = group, name = mgr:GroupDisplayName(group), nameOK = true, gbOK = win ~= nil,
                block = {}, white = {}, switches = {}, sw = {}, rule = "", iconOK = ns.SetGroupIcon ~= nil }
    p.icon = ns.GroupIcon and ns.GroupIcon(group)
    for _, i in ipairs(mgr:GetGroupMembers(group)) do
        local c = mgr:GetCategories()[i]
        if c and not mgr:IsCategoryOff(c, win and win.key or "bags") then p.iconLent = c.icon; break end
    end
    if p.gbOK then p.groupBy = mgr:OwnGroupBy(win, nil, group) end
    if ns.CategoryColor then
        local r, g, b = ns.CategoryColor("group:" .. group)
        if r then p.color = { r = r, g = g, b = b } end
    end
    p.colorOK = ns.SetCategoryColor ~= nil
    p.orig = Model.CopyState(p)
    return p
end

local function SameColor(a, b)
    if not (a and b) then return a == b end
    return a.r == b.r and a.g == b.g and a.b == b.b
end

-- any category by key, equipment sets and other addons' categories too
local function FindCat(mgr, key)
    local idx, cat = mgr:IndexOf(key)
    if idx then return idx, cat end
    for i, c in ipairs(mgr:GetCategories()) do
        if c._defaultName == key then return i, c end
    end
end

-- seed (new category only): { name, icon }; win: the window whose group-by it edits
function Model.Pending(mgr, key, seed, win)
    if key == nil and seed and seed.group then return Model.PendingGroup(mgr, seed.group, win) end
    local p
    if key == nil then
        p = { name = seed and seed.name or "", icon = seed and seed.icon or DEFAULT_ICON, rule = "",
              prio = NewPrio(), block = {}, user = true, ruled = true, prioOK = true, gbOK = win ~= nil,
              protOK = ns.CanProtectCategory ~= nil and ns.CanProtectCategory({}), protect = false,
              whiteOK = true, blackOK = true, white = {}, sortOK = ns.SetCategorySort ~= nil,
              nameOK = true, iconOK = true, noteOK = true, switches = {}, sw = {} }
        Model.SeedEmpty(p, {}, win)
    else
        local idx, cat = FindCat(mgr, key)
        if not idx then return nil end
        p = { key = key, name = cat.name or "", icon = cat.icon,
              rule = ns.RuleCats.ShownText(mgr, cat.rule or cat.defaultRule or ""),
              prio = mgr:GetPriority(idx) or NewPrio(), block = CopySet(mgr:BlockedSet(key)),
              user = cat.isUserCreated and true or false, prioOK = ns.RuleCats.CanSetPriority(cat),
              gv = cat.gv, gbOK = win ~= nil and mgr:CanSetGroupBy(cat), defaultRule = cat.defaultRule }
        p.ruled = p.user or p.defaultRule ~= nil
        if p.gbOK then p.groupBy = mgr:OwnGroupBy(win, cat) end
        p.protOK = ns.CanProtectCategory ~= nil and ns.CanProtectCategory(cat)
        p.protect = p.protOK and ns.CategoryProtects(key) or false
        local lists = mgr:CanAssignToCategory(idx)
        p.gearOK = lists and key ~= mgr.JUNK_KEY
        p.perChar = p.gearOK and mgr:IsCategoryPerCharacter(key) or false
        p.whiteOK, p.blackOK = lists, lists and not cat.isCatchAll
        p.white = {}
        if lists then
            for _, id in ipairs(mgr:AssignedItems(key)) do p.white[id] = true end
        end
        p.sortOK = ns.SetCategorySort ~= nil and not (cat.isPinned or cat.isRecent or cat.isVirtual)
        p.sort = p.sortOK and ns.CategorySort(key) or nil
        if ns.CategoryColor then
            local r, g, b = ns.CategoryColor(key)
            if r then p.color = { r = r, g = g, b = b } end
        end
        Model.SeedEmpty(p, cat, win)
        local bank = win ~= nil and win.key ~= "bags"
        local wp = bank and ns.BankProfile or ns._bagsInternals.BP()
        if cat.isPinned or (cat.isRecent and not bank) then
            p.hideKey = cat.isPinned and "bagHidePinnedInCategories" or "bagHideRecentInCategories"
            p.hideProfile = wp
            p.hide = p.hideProfile[p.hideKey] == true
        end
        local named = not (cat.isEquipSet or cat.isVirtual)
        p.nameOK, p.iconOK, p.noteOK = named, named, not cat.isVirtual
        if cat.isEquipSet then
            p.nameTip = EllesmereUI.L("Named by the equipment manager. Rename the set there.")
        elseif cat.isVirtual then
            p.nameTip = EllesmereUI.L("Named by the addon that adds it.")
        end
        p.switches, p.sw = ns.ViewSwitches and ns.ViewSwitches(cat, win) or {}, {}
        for _, sw in ipairs(p.switches) do p.sw[sw.key] = sw.get() end
        if cat.isSetGear and not cat.isEquipSet and ns.SetGearLayout then
            p.layoutOK, p.layoutProfile, p.layout = true, wp, ns.SetGearLayout(wp)
        end
    end
    p.colorOK = ns.SetCategoryColor ~= nil
    p.orig = Model.CopyState(p)
    return p
end

-- err (a parse error table or a message) or nil, rule; positions count in the untrimmed text.
function Model.RuleError(p)
    if not (p.user or p.defaultRule) then return nil, nil end
    if Trim(p.rule) == "" then
        if p.defaultRule then return EllesmereUI.L("Enter a rule, or reset it to the default.") end
        return nil, nil
    end
    local Rules = ns.Rules
    local ok, rule, err = pcall(Rules.Compile, p.rule, Rules.GRAMMAR)
    if not ok then return tostring(rule) end
    if not rule then return err end
    return nil, rule
end

local canonCache, canonN = {}, 0
local function CanonRule(text)
    if Trim(text or "") == "" then return nil end
    local c = canonCache[text]
    if c == nil then
        local ok, ast = pcall(ns.Rules.Parse, text)
        c = ok and ast and ns.Rules.ToText(ast) or false
        if canonN >= 200 then wipe(canonCache); canonN = 0 end
        canonCache[text], canonN = c, canonN + 1
    end
    return c or nil
end

-- Whether p is a built-in whose rule reads as its default.
function Model.IsDefault(p)
    return p.defaultRule ~= nil and Trim(p.rule) == p.defaultRule
end

-- Whether p's rule has a category: term naming p itself, by its pending name or its key.
function Model.NamesItself(p)
    local name = type(p.name) == "string" and ns.Rules.Lower(Trim(p.name))
    if not name or name == "" or type(p.rule) ~= "string" then return false end
    local key = p.key and p.key:lower()
    for _, v in ipairs(ns.Rules.TermValues(p.rule, "category")) do
        if v == name or v == key then return true end
    end
    return false
end

-- The name of another category whose rule means the same as p's, or nil.
function Model.SameRule(mgr, p)
    if not mgr or not p.ruled then return nil end
    local mine = CanonRule(ns.RuleCats.StoredText(mgr, p.rule))
    if not mine then return nil end
    for _, cat in ipairs(mgr:GetCategories()) do
        local rule = cat.rule or cat.defaultRule
        if rule and cat._defaultName ~= p.key and CanonRule(rule) == mine then return cat.name end
    end
end

-- ok, rule (nil for an empty rule) or false, err
function Model.Check(p)
    if Trim(p.name) == "" then return false, EllesmereUI.L("Enter a name.") end
    local err, rule = Model.RuleError(p)
    if err then return false, err end
    return true, rule
end

-- Writes p's changes since the last write; live, a broken rule or an empty name keeps the last good one
local ApplyNow
-- Only a new category, whitelist and per-character changes write account or roster data
local function TouchesAccount(p)
    local a = p.applied or p.orig
    if p.key == nil or not a then return true end
    if p.gearOK and p.perChar ~= a.perChar then return true end
    if p.whiteOK then
        local was = a.white or {}
        for id in pairs(p.white) do if not was[id] then return true end end
        for id in pairs(was) do if not p.white[id] then return true end end
    end
    return false
end

function Model.Apply(mgr, p, win, final)
    local lite = not final and not TouchesAccount(p)
    local before = Model.Snapshot(lite)
    local r1, r2 = ApplyNow(mgr, p, win, final)
    Model.Journal(p, before, lite)
    return r1, r2
end

local function ApplyGroup(mgr, p, win, final)
    local a = p.applied
    local group = p.group
    if not mgr:GetGroupMembers(group)[1] then return nil, EllesmereUI.L("This group no longer exists.") end
    if p.colorOK and not SameColor(p.color, a.color) then
        local c = p.color
        if c then ns.SetCategoryColor("group:" .. group, c.r, c.g, c.b) else ns.SetCategoryColor("group:" .. group, nil) end
        a.color = c
    end
    if p.iconOK and p.icon ~= a.icon then
        ns.SetGroupIcon(group, p.icon)
        a.icon = p.icon
    end
    if p.gbOK and win and p.groupBy ~= a.groupBy then
        mgr:SetGroupBy(win, nil, group, p.groupBy)
        a.groupBy, p.regroup = p.groupBy, true
    end
    local name = Trim(p.name)
    if final and name ~= "" and name ~= a.name then
        ns.RenameGroup(group, name)
        if mgr:GetGroupMembers(name)[1] then p.group = name end
        a.name = name
    end
    return p.group
end

function ApplyNow(mgr, p, win, final)
    local a = p.applied
    if not a then a = Model.CopyState(p.orig); p.applied = a end
    if p.group then return ApplyGroup(mgr, p, win, final) end
    local key, name = p.key, Trim(p.name)
    if key == nil then
        if name == "" then return nil end
        local idx = mgr:AddCustomCategory(name)
        local cat = idx and mgr:GetCategories()[idx]
        if not cat then return nil end
        key = cat._defaultName
        p.key, p.created, a.name = key, true, name
        if p.icon ~= nil then mgr:SetCategoryIcon(idx, p.icon) end
        a.icon = p.icon
    elseif not FindCat(mgr, key) then
        return nil, EllesmereUI.L("This category no longer exists.")
    end
    if p.ruled then
        local text = Trim(p.rule)
        if (text ~= Trim(a.rule) or (final and (tonumber(p.gv) or 0) > ns.Rules.GRAMMAR))
            and (final or not Model.RuleError(p)) then
            local okR, e = mgr:SetCategoryRule(key, text)
            if okR then a.rule = text elseif final then return nil, e end
        end
    end
    -- An auto-named group takes the new name only on Save, so no partial name can merge groups
    if p.nameOK and name ~= "" and name ~= a.name then
        ns.RenameCategoryByKey(key, name, true)
        a.name, p.regroupName = name, true
    end
    if final and p.regroupName then
        p.regroupName = nil
        ns.RegroupRenamed(key)
    end
    if p.iconOK and p.icon ~= nil and p.icon ~= a.icon then
        mgr:SetCategoryIcon(mgr:IndexOf(key), p.icon)
        a.icon = p.icon
    end
    Model.CommitLists(mgr, p, key)
    if p.prioOK and p.prio ~= a.prio then
        mgr:SetCategoryPriority(key, p.prio)
        a.prio = p.prio
    end
    if p.gbOK and win and p.groupBy ~= a.groupBy then
        local _, cat = mgr:IndexOf(key)
        mgr:SetGroupBy(win, cat, nil, p.groupBy)
        a.groupBy, p.regroup = p.groupBy, true
    end
    if p.protOK and p.protect ~= a.protect then
        ns.SetCategoryProtects(key, p.protect)
        a.protect = p.protect
    end
    if p.gearOK and p.perChar ~= a.perChar then
        mgr:SetCategoryPerCharacter(key, p.perChar)
        a.perChar = p.perChar
    end
    if p.colorOK and not SameColor(p.color, a.color) then
        local c = p.color
        if c then ns.SetCategoryColor(key, c.r, c.g, c.b) else ns.SetCategoryColor(key, nil) end
        a.color = c
    end
    if p.sortOK and p.sort ~= a.sort then
        ns.SetCategorySort(key, p.sort)
        a.sort = p.sort
    end
    if p.hideKey and p.hide ~= a.hide then
        p.hideProfile[p.hideKey] = p.hide
        a.hide = p.hide
    end
    if p.emptyOK and p.empty ~= a.empty then
        ns.SetCategoryEmptyRule(key, p.empty and p.emptyWant or nil)
        a.empty = p.empty
    end
    for _, sw in ipairs(p.switches or {}) do
        local v = p.sw[sw.key] == true
        if v ~= a.sw[sw.key] then
            sw.set(v)
            if sw.fx then sw.fx(v) end
            a.sw[sw.key] = v
        end
    end
    if p.layoutOK and p.layout ~= a.layout then
        ns.SetSetGearLayout(p.layoutProfile, p.layout)
        a.layout, p.regroup = p.layout, true
    end
    return key
end

-- Returns the category key, or nil and the error
function Model.Commit(mgr, p, win)
    local ok, err = Model.Check(p)
    if not ok then return nil, err end
    return Model.Apply(mgr, p, win, true)
end

-- The whitelist (items assigned to it) and the blacklist since the last write; an item is on one at most
function Model.CommitLists(mgr, p, key)
    local a = p.applied
    local on, off = {}, {}
    if p.blackOK then
        for id in pairs(p.block) do if not a.block[id] then on[#on + 1] = id end end
        for id in pairs(a.block) do if not p.block[id] then off[#off + 1] = id end end
        if off[1] then mgr:SetBlocked(key, off, false) end
    end
    local filed = false
    if p.whiteOK then
        for id in pairs(p.white) do
            if not a.white[id] then mgr:AssignItem(id, key); filed = true end
        end
        for id in pairs(a.white) do
            if not p.white[id] and mgr:GetAssignment(id) == key then mgr:UnassignItem(id); filed = true end
        end
    end
    if on[1] then mgr:SetBlocked(key, on, true) end
    if filed then mgr:FilingChanged() end
    a.block, a.white = CopySet(p.block), CopySet(p.white)
end

-- What the editor may write, as it was when it opened: the category list, its maps, the item filing in every character
local SNAP_PROFILE = { "bagCategoryState", "bagCategoryOrder", "bagUserCategories", "bagVisualOrder", "bagVisualOrderKeyed",
    "bagCategoryBlock", "bagCategorySort", "bagEmptyRule", "bagCategoryColor", "bagCategoryProtect",
    "bagGroupIcon", "bagCategoryGroupBy", "bagGroupGroupBy", "bagHidePinnedInCategories", "bagHideRecentInCategories",
    "bagPinnedInOneBag", "bagRecentInOneBag", "bagShowRecentClear", "bagRecentNewOnly",
    "bagRecentShowGained", "bagSplitSetGearBySet", "bagSetSectionsSeparate" }
local SNAP_BANK = { "bagCategoryGroupBy", "bagGroupGroupBy", "bagHidePinnedInCategories", "bagPinnedInOneBag",
    "bagSplitSetGearBySet", "bagSetSectionsSeparate" }
local SNAP_ACCOUNT = { "bagItemAssignments", "bagJunkPrev", "bagCategoriesPerCharacter", "bagUserCatSeq" }

local function Deep(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Deep(x) end
    return out
end

local function CopyKeys(from, keys, to)
    for _, k in ipairs(keys) do to[k] = Deep(from[k]) end
    return to
end

-- lite: without the account and roster data
function Model.Snapshot(lite)
    local bp, db = ns._bagsInternals.BP(), _G.EllesmereUIDB or {}
    local snap = { profile = CopyKeys(bp, SNAP_PROFILE, {}), account = lite and {} or CopyKeys(db, SNAP_ACCOUNT, {}), roster = {}, wins = {} }
    if type(bp.bankOverrides) == "table" then snap.bank = CopyKeys(bp.bankOverrides, SNAP_BANK, {}) end
    for guid, c in pairs(not lite and EllesmereUI.Chars and EllesmereUI.Chars() or {}) do
        if type(c) == "table" then snap.roster[guid] = { Deep(c.bagItemAssign) } end
    end
    for k, win in pairs(ns.Windows or {}) do snap.wins[k] = { group = win.group, order = Deep(win.visualOrder) } end
    return snap
end

local function IsList(t)
    local n = #t
    if n == 0 then return false end
    local c = 0
    for _ in pairs(t) do c = c + 1 end
    return c == n
end

local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Leaf changes from a to b as { path, old, new }; a list counts as one value
local function Diff(a, b, path, out)
    if type(a) == "table" and type(b) == "table" and not IsList(a) and not IsList(b) then
        for k, v in pairs(a) do
            path[#path + 1] = k; Diff(v, b[k], path, out); path[#path] = nil
        end
        for k, v in pairs(b) do
            if a[k] == nil then
                path[#path + 1] = k; Diff(nil, v, path, out); path[#path] = nil
            end
        end
    elseif not Same(a, b) then
        local copy = {}
        for i, k in ipairs(path) do copy[i] = k end
        out[#out + 1] = { copy, Deep(a), Deep(b) }
    end
end

local function GetAt(t, path)
    for _, k in ipairs(path) do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    return t
end

local function SetAt(t, path, v)
    for i = 1, #path - 1 do
        local k = path[i]
        if type(t[k]) ~= "table" then t[k] = {} end
        t = t[k]
    end
    t[path[#path]] = Deep(v)
end

-- Records what the editor's own write changed since before (a Snapshot)
function Model.Journal(p, before, lite)
    local j = p.journal or {}
    p.journal = j
    Diff(before, Model.Snapshot(lite), {}, j)
end

-- Puts back everything snap holds, then rebuilds the category list and repaints
function Model.Restore(mgr, snap)
    local bp, db = ns._bagsInternals.BP(), _G.EllesmereUIDB
    CopyKeys(snap.profile, SNAP_PROFILE, bp)
    if db then CopyKeys(snap.account, SNAP_ACCOUNT, db) end
    if type(bp.bankOverrides) == "table" then CopyKeys(snap.bank or {}, SNAP_BANK, bp.bankOverrides) end
    for guid, c in pairs(EllesmereUI.Chars and EllesmereUI.Chars() or {}) do
        local saved = snap.roster[guid]
        if type(c) == "table" then c.bagItemAssign = saved and Deep(saved[1]) or nil end
    end
    for k, win in pairs(ns.Windows or {}) do
        local w = snap.wins[k]
        if w then win.group, win.visualOrder = w.group, Deep(w.order) end
        if win.pools then wipe(win.pools.resortCats); wipe(win.pools.resortGroups) end
    end
    if ns.ItemLists then ns.ItemLists.Sync() end
    mgr:InitCategories()
    mgr:FilingChanged()
    mgr:OnJunkChanged()
end

-- The undo record of the list edits made through the popup's own list editor (ns.ItemLists.Undo)
function Model.ListSession(p)
    p.lists = p.lists or {}
    return p.lists
end

-- The open Edit popup's draft; a list rename while it is open maps its rule, live writes and undo record
Model.open = nil

local function MapRules(v, map, key)
    if type(v) == "string" then return key == "rule" and ns.Rules.MapValues(v, "list", map) or v end
    if type(v) == "table" then
        for k, x in pairs(v) do v[k] = MapRules(x, map, k) end
    end
    return v
end

-- Runs while the old name still parses; returns Model.onDraftRule when the draft's rule changed
local function MapApplied(p, map)
    for _, e in ipairs(p.journal or {}) do
        local key = e[1][#e[1]]
        e[2], e[3] = MapRules(e[2], map, key), MapRules(e[3], map, key)
    end
    local a = p.applied
    if a and type(a.rule) == "string" then a.rule = ns.Rules.MapValues(a.rule, "list", map) end
end

-- Model.rolling: a closed editor whose Rollback waits for combat's end
function Model.ListRenaming(map)
    if Model.rolling and Model.rolling ~= Model.open then MapApplied(Model.rolling, map) end
    local p = Model.open
    if not p then return nil end
    MapApplied(p, map)
    if type(p.rule) ~= "string" then return nil end
    local text = ns.Rules.MapValues(p.rule, "list", map)
    if text == p.rule then return nil end
    p.rule = text
    return Model.onDraftRule
end

-- Undoes the editor's own writes (p.journal, p.lists); a value changed again since, in the bags or the panel, stays
function Model.Rollback(mgr, p)
    if not (p.applied or (p.lists and next(p.lists))) then return false end
    local protect = p.key and p.protOK and p.applied and p.applied.protect ~= p.orig.protect
    if protect and p.created then ns.SetCategoryProtects(p.key, false) end
    local now, j = Model.Snapshot(), p.journal or {}
    for i = #j, 1, -1 do
        local e = j[i]
        if Same(GetAt(now, e[1]), e[3]) then SetAt(now, e[1], e[2]) end
    end
    Model.Restore(mgr, now)
    local a = p.applied
    if a then
        for _, sw in ipairs(p.switches or {}) do
            if sw.fx and a.sw[sw.key] ~= p.orig.sw[sw.key] then sw.fx(sw.get()) end
        end
        if p.layoutOK and a.layout ~= p.orig.layout then ns.SetGearLayoutChanged() end
    end
    if p.created and p.key then
        local idx = mgr:IndexOf(p.key)
        if idx then
            mgr:RemoveCustomCategory(idx)
        else
            -- The restored list no longer has it: what was filed into it meanwhile goes too
            mgr:ForgetCategoryData(p.key)
            mgr:FilingChanged()
        end
    elseif protect then
        ns.SetCategoryProtects(p.key, p.orig.protect)
    end
    if p.lists and ns.ItemLists then ns.ItemLists.Undo(p.lists) end
    p.applied, p.lists, p.journal = nil, nil, nil
    if p.created then p.key, p.created = nil, nil end
    return true
end

-- an item onto one list of p (white or the blacklist), and off the other
function Model.SetListed(p, id, white, on)
    if white then
        p.white[id] = on or nil
        if on then p.block[id] = nil end
    else
        p.block[id] = on or nil
        if on then p.white[id] = nil end
    end
end

local function Distance(a, b)
    local la, lb = #a, #b
    local prev, cur = {}, {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        cur[0] = i
        local ca = a:byte(i)
        for j = 1, lb do
            local cost = ca == b:byte(j) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev, cur = cur, prev
    end
    return prev[lb]
end

-- The closest keyword to word: the shortest that starts with it, else one at most 2 edits away.
function Model.Suggest(word)
    local Rules = ns.Rules
    if type(word) ~= "string" or word == "" then return nil end
    word = word:lower()
    local best, bestLen, near, nearD
    for e in Rules.Keywords() do
        local id = e.id
        if id ~= word then
            if id:sub(1, #word) == word then
                if not bestLen or #id < bestLen then best, bestLen = id, #id end
            elseif not best then
                local d = Distance(word, id)
                if d <= 2 and d < #word and (not nearD or d < nearD) then near, nearD = id, d end
            end
        end
    end
    return best or near
end

function Model.ErrorText(err, text)
    if type(err) == "string" then return err end
    if type(err) ~= "table" then return EllesmereUI.L("This rule cannot be read.") end
    local pos, len, code = tonumber(err.pos) or 1, tonumber(err.len) or 0, err.code
    text = type(text) == "string" and text or ""
    local snippet = len > 0 and text:sub(pos, pos + len - 1) or ""
    local body = text:match("^(.-)%s*$") or ""
    if code == "unknown_kw" then
        local word = tostring(err.arg or snippet)
        local guess = Model.Suggest(word)
        if guess then
            return EllesmereUI.Lf("Unknown keyword '%1$s' at %2$d - did you mean '%3$s'?", word, pos, guess)
        end
        return EllesmereUI.Lf("Unknown keyword '%1$s' at %2$d.", word, pos)
    elseif code == "unexpected" then
        local exp = err.expected and err.expected[1]
        if pos > #body then
            if exp == "value" or exp == "number" then return EllesmereUI.L("A value is missing at the end of the rule.") end
            return EllesmereUI.L("The rule ends too early.")
        end
        if exp == ":" then return EllesmereUI.Lf("Expected ':' and a value at %1$d.", pos) end
        if exp == ")" then return EllesmereUI.Lf("Expected ')' at %1$d.", pos) end
        return EllesmereUI.Lf("Unexpected '%1$s' at %2$d.", err.arg or snippet, pos)
    elseif code == "unclosed" then
        if err.arg then return EllesmereUI.Lf("Missing closing quote for the text at %1$d.", pos) end
        return EllesmereUI.Lf("Missing ')' for the '(' at %1$d.", pos)
    elseif code == "since" or code == "unavailable" then
        return EllesmereUI.Lf("'%1$s' is not available on this client (at %2$d).", tostring(err.arg or snippet), pos)
    elseif code == "unit" then
        return EllesmereUI.Lf("'%1$s' is not a unit this keyword takes (at %2$d).", tostring(err.arg), pos)
    elseif code == "bad_value" then
        local vals = type(err.expected) == "table" and err.expected or nil
        if vals and #vals > 0 then
            local list = {}
            for i = 1, math.min(#vals, 8) do list[i] = tostring(vals[i]):lower() end
            return EllesmereUI.Lf("'%1$s' is not a valid value at %2$d. Use one of: %3$s",
                snippet, pos, table.concat(list, ", "))
        end
        return EllesmereUI.Lf("'%1$s' is not a valid value at %2$d.", snippet, pos)
    elseif code == "bare_value" then
        local field = type(err.expected) == "table" and err.expected[1]
        if field then
            return EllesmereUI.Lf("'%1$s' needs its keyword: write %2$s:%1$s (at %3$d).", tostring(err.arg), field, pos)
        end
        return EllesmereUI.Lf("Unknown keyword '%1$s' at %2$d.", tostring(err.arg), pos)
    elseif code == "eq_op" then
        return EllesmereUI.Lf("Use '%1$s:' for equals and 'not %1$s:' for not equal (at %2$d).", tostring(err.arg), pos)
    elseif code == "ref_kind" then
        local field = type(err.expected) == "table" and err.expected[1] or "?"
        return EllesmereUI.Lf("'%1$s' cannot be compared with '%2$s' (at %3$d).", tostring(field), tostring(err.arg), pos)
    elseif code == "bad_factor" then
        return EllesmereUI.Lf("'%1$s' is not a factor; use a number above 0 and up to 1000, such as 2, 1.5 or 1/3 (at %2$d).", tostring(err.arg or snippet), pos)
    elseif code == "no_compare" then
        return EllesmereUI.Lf("'%1$s' cannot be compared; use '%1$s:' and a value (at %2$d).", tostring(err.arg), pos)
    elseif code == "too_deep" then
        return EllesmereUI.Lf("Too many nested groups at %1$d.", pos)
    elseif code == "too_long" then
        return EllesmereUI.Lf("The rule is longer than %1$d characters.", ns.Rules.MAX_LEN)
    end
    return EllesmereUI.Lf("This rule cannot be read at %1$d.", pos)
end

-- WoW edit boxes return a typed "|" as "||"; the grammar wants one.
function Model.Unescape(s)
    return type(s) == "string" and (s:gsub("||", "|")) or ""
end

function Model.Escape(s)
    return type(s) == "string" and (s:gsub("|", "||")) or ""
end

function Model.UnfinishedText() return EllesmereUI.L("Complete or remove the unfinished condition.") end

-- nil when the editor may switch from mode cur to mode k, else the reason it may not
function Model.ModeBlock(cur, k, rule, builderBad)
    if k == cur then return nil end
    if k == "text" then
        if builderBad then return Model.UnfinishedText() end
        return nil
    end
    if Trim(rule) == "" then return nil end
    local Rules, BM = ns.Rules, ns.RuleBuilderModel
    local ok, ast = pcall(Rules.Parse, rule)
    if not ok or not ast then return EllesmereUI.L("Fix the rule text first.") end
    if not BM.FromAST(ast) or #Rules.ToText(ast) > Rules.MAX_LEN then
        return EllesmereUI.L("This rule is too complex for the visual builder: edit as text.")
    end
    return nil
end

-- Sets item.catIdx (where win files it now), item.junk and item.junkShown (junk the shown Junk takes) on each item.
function Model.Classify(mgr, items, win)
    local _, junkCat = mgr:IndexOf(mgr.JUNK_KEY)
    local junkShown = junkCat ~= nil and not mgr:IsCategoryOff(junkCat, win and win.key or "bags")
    mgr:PassIn(win, function()
        for i = 1, #items do
            local it = items[i]
            it.catIdx = mgr:ClassifyItem(it.link, it.itemID, it.bag, it.slot, it.quality, nil, it.info)
            it.junk = mgr:IsJunk(it.itemID, it.quality) and true or false
            it.junkShown = it.junk and junkShown
        end
    end)
end

-- One preview entry per item link; a link matches when any of its stacks does
local function ItemKey(it) return it.link or it.itemID end

local function CountMatches(items, rule, block, ctx, mark)
    local Rules = ns.Rules
    local n, seen = 0, {}
    for i = 1, #items do
        local it = items[i]
        local m = false
        if rule and not it.junkShown and not (it.itemID and block and block[it.itemID]) then
            m = Rules.Match(rule, Rules.Context(ctx, it.link, it.itemID, it.bag, it.slot, it.quality, nil, it.info)) == true
        end
        if mark then it.match = m end
        local key = ItemKey(it)
        if m and not seen[key] then
            seen[key] = true
            n = n + 1
        end
    end
    return n
end

-- Sets item.match and item.shown (one item per link, a match first); returns the matching links. Shown junk is left out.
function Model.Match(items, rule, block, ctx)
    local n = CountMatches(items, rule, block, ctx, true)
    local seen = {}
    for pass = 1, 2 do
        for i = 1, #items do
            local it = items[i]
            if it.match == (pass == 1) then
                local key = ItemKey(it)
                it.shown = not seen[key]
                seen[key] = true
            end
        end
    end
    return n
end

function Model.Count(items, rule, block, ctx)
    return CountMatches(items, rule, block, ctx, false)
end
