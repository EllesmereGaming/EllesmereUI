if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)

-- An import reads at most STRING_MAX characters, MAX categories, LISTS_MAX lists and IDS_MAX item IDs in all.
local Share = { TAG = "BagCat", MAX = 50, NAME_MAX = 30, ICON_MAX = 200, RAW_NAME_MAX = 256, GV_MAX = 1000,
                ITEMS_MAX = 1000, STRING_MAX = 200000, LISTS_MAX = 20, IDS_MAX = 10000 }

local Utf8Cut, Trim = ns.RuleEditorModel.Utf8Cut, ns.RuleEditorModel.Trim

-- A whole number that fits a 32-bit signed int, above 0
function Share.WholeID(v)
    return type(v) == "number" and v > 0 and v < 2147483648 and v == math.floor(v)
end

function Share.CleanName(s)
    if type(s) ~= "string" then return nil end
    if #s > Share.RAW_NAME_MAX then s = s:sub(1, Share.RAW_NAME_MAX) end
    s = s:gsub("|[TAK].-|[tak]", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|[rn]", ""):gsub("[%c|]", "")
    s = Trim((Utf8Cut(s, Share.NAME_MAX)))
    if s == "" then return nil end
    return s
end

-- "Name (2)", "Name (3)", ...: the first free one, the base shortened to stay within NAME_MAX.
function Share.UniqueName(name, taken)
    if not taken[name] then return name end
    for i = 2, 10000 do
        local suffix = " (" .. i .. ")"
        local base = Trim((Utf8Cut(name, Share.NAME_MAX - #suffix)))
        local cand = base .. suffix
        if not taken[cand] then return cand end
    end
    return name
end

function Share.CleanIcon(icon)
    if type(icon) == "number" then
        if Share.WholeID(icon) then return icon end
    elseif type(icon) == "string" then
        if icon ~= "" and #icon <= Share.ICON_MAX and not icon:find("[%c|]") then return icon end
    end
    return nil
end

local function SortedIDs(list)
    if #list == 0 then return nil end
    table.sort(list)
    return list
end

-- budget: { left = n } shared by one import, spent per kept ID
local function CleanIDs(list, budget)
    local out, seen = {}, {}
    if type(list) ~= "table" then return out end
    local max = Share.ITEMS_MAX
    if budget and budget.left < max then max = budget.left end
    for _, id in ipairs(list) do
        if #out >= max then break end
        if Share.WholeID(id) and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if budget then budget.left = budget.left - #out end
    return out
end

local function FindUserCat(mgr, key)
    local i, cat = mgr:IndexOf(key)
    if cat and cat.isUserCreated then return cat, i end
end

-- keys nil: every user category; group-by is win's. Returns the share string, or nil when none is exported.
function Share.Export(keys, win)
    local mgr, Rules = _G.EUI_CategoryManager, ns.Rules
    if not mgr or not EllesmereUI.EncodeShareString then return nil end
    local cats = {}
    if keys then
        for _, key in ipairs(keys) do
            local cat = FindUserCat(mgr, key)
            if cat then cats[#cats + 1] = cat end
        end
    else
        for _, cat in ipairs(mgr:GetCategories()) do
            if cat.isUserCreated then cats[#cats + 1] = cat end
        end
    end
    if #cats == 0 then return nil end
    local gv, out, lists, listSeen = Rules.GRAMMAR, {}, {}, {}
    local IL = ns.ItemLists
    local function CustomName(word)
        local _, c = mgr:RuleCategory(word)
        return c and c.isUserCreated and c.name or nil
    end
    for i, cat in ipairs(cats) do
        local rule = type(cat.rule) == "string" and Rules.MapValues(cat.rule, "category", CustomName) or nil
        if rule and (tonumber(cat.gv) or 0) > gv then gv = tonumber(cat.gv) end
        local ignore = {}
        for id in pairs(mgr:BlockedSet(cat._defaultName) or {}) do ignore[#ignore + 1] = id end
        ignore = CleanIDs(ignore)
        out[i] = { name = cat.name, icon = Share.CleanIcon(cat.icon), rule = rule,
                   prio = cat.prio, groupBy = win and mgr:OwnGroupBy(win, cat) or nil,
                   items = SortedIDs(mgr:AssignedItems(cat._defaultName)), ignore = SortedIDs(ignore) }
        for _, lname in ipairs(rule and IL.NamesIn(rule) or {}) do
            local l = IL.Find(lname)
            if l and not listSeen[l] then
                listSeen[l] = true
                local ids = {}
                for id in pairs(type(l.items) == "table" and l.items or {}) do ids[#ids + 1] = id end
                lists[#lists + 1] = { name = l.name, items = SortedIDs(ids) }
            end
        end
    end
    return EllesmereUI.EncodeShareString(Share.TAG, { gv = gv, categories = out, lists = lists[1] and lists or nil })
end

local function Decode(str)
    if type(str) ~= "string" or #str > Share.STRING_MAX or not EllesmereUI.DecodeShareString then return nil end
    local ok, data = pcall(EllesmereUI.DecodeShareString, Share.TAG, str)
    if not ok or type(data) ~= "table" or type(data.categories) ~= "table" then return nil end
    local gv = data.gv
    if type(gv) ~= "number" or gv < 1 or gv > Share.GV_MAX or gv ~= math.floor(gv) then return nil end
    return data.categories, gv, type(data.lists) == "table" and data.lists or nil
end

-- byName: lowercased shared name -> key of the category this import made from it
local function ImportRule(mgr, key, name, rule, gv, problems, byName)
    local Rules = ns.Rules
    if rule == nil then return end
    if type(rule) ~= "string" then
        problems[#problems + 1] = { name = name, code = "bad_rule" }
        return
    end
    if not rule:find("%S") then return end
    if #rule > Rules.MAX_LEN then
        problems[#problems + 1] = { name = name, code = "too_long" }
        return
    end
    if gv > Rules.GRAMMAR then
        mgr:SetInertRule(key, rule, gv)
        problems[#problems + 1] = { name = name, code = "newer_grammar" }
        return
    end
    rule = Rules.MapValues(rule, "category", function(word) return byName[word] end)
    local ok, err = mgr:SetCategoryRule(key, rule)
    if ok then return end
    mgr:SetInertRule(key, rule, Rules.GRAMMAR)
    problems[#problems + 1] = { name = name, code = type(err) == "table" and tostring(err.code) or "bad_rule" }
end

-- Returns added, problems ({name, code}) and renamed ({from, to}); group-by goes to win.
function Share.Import(str, win)
    local mgr = _G.EUI_CategoryManager
    local added, problems, renamed = {}, {}, {}
    local list, gv, itemLists = Decode(str)
    if not list or not mgr then
        problems[1] = { code = "bad_string" }
        return added, problems, renamed
    end
    local IL = ns.ItemLists
    local budget, merge = { left = Share.IDS_MAX }, {}
    for i, e in ipairs(itemLists or {}) do
        if i > Share.LISTS_MAX then break end
        local name = type(e) == "table" and IL.CleanName(e.name)
        if name then merge[#merge + 1] = { name = name, ids = CleanIDs(e.items, budget) } end
    end
    IL.Merge(merge)
    local SavedPrio = mgr.SavedPrio
    local taken, made, byName = {}, {}, {}
    for _, c in ipairs(mgr:GetCategories()) do
        if type(c.name) == "string" then taken[c.name] = true end
    end
    for i, e in ipairs(list) do
        if i > Share.MAX then
            problems[#problems + 1] = { code = "too_many" }
            break
        end
        local name = type(e) == "table" and Share.CleanName(e.name)
        if not name then
            problems[#problems + 1] = { code = "bad_name" }
        else
            local shared = ns.Rules.Lower(name)
            local unique = Share.UniqueName(name, taken)
            if unique ~= name then renamed[#renamed + 1] = { from = name, to = unique } end
            name = unique
            taken[name] = true
            local idx = mgr:AddCustomCategory(name)
            local cat = idx and mgr:GetCategories()[idx]
            if not cat then
                problems[#problems + 1] = { name = name, code = "add_failed" }
                break
            end
            local key = cat._defaultName
            byName[shared] = byName[shared] or key:lower()
            made[#made + 1] = { key = key, name = name, e = e }
            local icon = Share.CleanIcon(e.icon)
            if icon then mgr:SetCategoryIcon(idx, icon) end
            local prio = SavedPrio(e.prio)
            if prio then mgr:SetCategoryPriority(key, prio) end
            local gb = ns.GroupBy.Valid(e.groupBy)
            if gb and win then mgr:SetGroupBy(win, cat, nil, gb) end
            mgr:SetBlocked(key, CleanIDs(e.ignore, budget), true)
            local kept = 0
            for _, id in ipairs(CleanIDs(e.items, budget)) do
                if mgr:GetAssignment(id) == nil then mgr:AssignItem(id, key) else kept = kept + 1 end
            end
            if kept > 0 then problems[#problems + 1] = { name = name, code = "assigned_elsewhere", n = kept } end
        end
    end
    for _, m in ipairs(made) do
        ImportRule(mgr, m.key, m.name, m.e.rule, gv, problems, byName)
        added[#added + 1] = { key = m.key }
    end
    return added, problems, renamed
end

function Share.ProblemText(code, n)
    if code == "assigned_elsewhere" then
        return EllesmereUI.Lf("%1$d items are already in another category and were left there.", n or 0)
    elseif code == "bad_string" then
        return EllesmereUI.L("This is not a bag categories string. Make sure you copied the whole string.")
    elseif code == "too_many" then
        return EllesmereUI.Lf("Only the first %1$d categories were imported.", Share.MAX)
    elseif code == "bad_name" then
        return EllesmereUI.L("A category without a valid name was skipped.")
    elseif code == "too_long" then
        return EllesmereUI.L("The rule is too long and was left out.")
    elseif code == "add_failed" then
        return EllesmereUI.L("The category could not be added; the rest of the import stopped.")
    elseif code == "newer_grammar" then
        return EllesmereUI.L("The rule needs a newer EllesmereUI. It is kept but does nothing until you save it in the editor.")
    end
    return EllesmereUI.L("The rule cannot be read. It is kept but does nothing until you fix it in the editor.")
end

function Share.Summary(added, problems, renamed)
    local lines = { EllesmereUI.Lf("%1$d categories added.", #added) }
    for _, r in ipairs(renamed or {}) do lines[#lines + 1] = r.from .. " -> " .. r.to end
    for _, p in ipairs(problems) do
        local text = Share.ProblemText(p.code, p.n) .. " (" .. tostring(p.code) .. ")"
        lines[#lines + 1] = p.name and (p.name .. ": " .. text) or text
    end
    return table.concat(lines, "\n")
end

local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local curWin, importWin
I.OnSetWindow(function(v) curWin = v end)

function ns.ShowRuleCatExport(keys, win)
    local str = Share.Export(keys, win)
    if not str then
        EUI.PrintError(EllesmereUI.L("There are no categories to export."))
        return
    end
    EUI:ShowCopyPopup(EllesmereUI.L("Export Categories"),
        EllesmereUI.L("Copy the string below and share it") .. "\n"
            .. EllesmereUI.L("Item and set names in rules match only in the same game language."),
        str, { keep = "bagCategories" })
end

local function RunImport(str)
    if ns.CategoryEditBlocked() then return end
    local added, problems, renamed = Share.Import(str, importWin)
    if #added > 0 then ns.EachWindowFrame("RefreshInventory") end
    EUI:ShowInfoPopup({ title = EllesmereUI.L("Import Categories"), content = Share.Summary(added, problems, renamed) })
end

-- Group-by of the imported categories goes to the current window.
function ns.ShowRuleCatImport()
    if ns.CategoryEditBlocked() then return end
    if not _G.EUI_CategoryManager then return end
    importWin = curWin
    EUI:ShowImportPopup(RunImport, EllesmereUI.L("Import Categories"),
        EllesmereUI.L("Paste a bag categories string below"),
        { confirmLabel = EllesmereUI.L("Import"), rawPaste = true, keep = "bagCategories" })
end
