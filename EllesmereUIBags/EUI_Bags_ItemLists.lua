if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local Rules = ns.Rules

local Lists = {}
ns.ItemLists = Lists

Lists.NAME_MAX = 40
Lists.ITEMS_MAX = 1000
Lists.MAX = 50

local NAMES, BY_ITEM, NONE = {}, {}, {}

-- The saved lists; the saved key is made only once a list is (create)
local function Store(create)
    local db = EllesmereUIDB
    if type(db) ~= "table" then return NONE end
    if type(db.bagItemLists) ~= "table" then
        if not create then return NONE end
        db.bagItemLists = {}
    end
    return db.bagItemLists
end

function Lists.Find(name)
    if type(name) ~= "string" then return nil end
    local want = Rules.Lower(name)
    for i, l in ipairs(Store()) do
        if type(l.name) == "string" and Rules.Lower(l.name) == want then return l, i end
    end
end

function Lists.CleanName(s)
    if type(s) ~= "string" then return nil end
    local Model = ns.RuleEditorModel
    s = Model.Trim(Model.Utf8Cut(Model.Trim((s:gsub("[%c|\"]", ""))), Lists.NAME_MAX))
    if s == "" then return nil end
    return s
end

-- item ID -> set of the lowercased names of the lists holding it
local function Reindex()
    wipe(BY_ITEM)
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" and type(l.items) == "table" then
            local key = Rules.Lower(l.name)
            for id in pairs(l.items) do
                local set = BY_ITEM[id]
                if not set then set = {}; BY_ITEM[id] = set end
                set[key] = true
            end
        end
    end
end

function Lists.Sync()
    local had = #NAMES > 0
    wipe(NAMES)
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" then NAMES[#NAMES + 1] = l.name end
    end
    Reindex()
    if not had and #NAMES == 0 then return end
    Rules.FlushCompiled()
    Rules.Notify("lists")
end

local function Add(name)
    name = Lists.CleanName(name)
    if not name then return nil, "bad_name" end
    if Lists.Find(name) then return nil, "taken" end
    if #Store() >= Lists.MAX then return nil, "too_many" end
    local l = { name = name, items = {} }
    local store = Store(true)
    store[#store + 1] = l
    return l
end

-- Returns the list, or nil and "bad_name" / "taken" / "too_many"
function Lists.Create(name)
    local l, err = Add(name)
    if l then Lists.Sync() end
    return l, err
end

function Lists.Delete(name)
    local _, i = Lists.Find(name)
    if not i then return end
    table.remove(Store(), i)
    Lists.Sync()
end

function Lists.All()
    local out = {}
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" then out[#out + 1] = l end
    end
    return out
end

function Lists.Count(l)
    local n = 0
    for _ in pairs(l and l.items or {}) do n = n + 1 end
    return n
end

function Lists.SetItem(name, itemID, on)
    local l = Lists.Find(name)
    if not l or type(itemID) ~= "number" then return end
    if type(l.items) ~= "table" then l.items = {} end
    if on and not l.items[itemID] and Lists.Count(l) >= Lists.ITEMS_MAX then return end
    l.items[itemID] = on and true or nil
    Reindex()
    Rules.Notify("lists")
end

-- "added", "have" (already in it) or "full"; nil when there is no such list
function Lists.AddItem(name, itemID)
    local l = Lists.Find(name)
    if not l or type(itemID) ~= "number" then return nil end
    if type(l.items) == "table" and l.items[itemID] then return "have" end
    if Lists.Count(l) >= Lists.ITEMS_MAX then return "full" end
    Lists.SetItem(l.name, itemID, true)
    return "added"
end

-- Returns the list, or nil and "missing" / "bad_name" / "taken"; this profile's rules follow the new name
function Lists.Rename(old, new)
    local l = Lists.Find(old)
    if not l then return nil, "missing" end
    new = Lists.CleanName(new)
    if not new then return nil, "bad_name" end
    local other = Lists.Find(new)
    if other and other ~= l then return nil, "taken" end
    local from = Rules.Lower(l.name)
    local CM = _G.EUI_CategoryManager
    -- the old name must still parse while the rules are mapped, the new one once they are set
    local redo = {}
    if CM and from ~= Rules.Lower(new) then
        local function Map(v) return v == from and new or nil end
        for _, c in ipairs(CM:GetCategories()) do
            local text = type(c.rule) == "string" and Rules.MapValues(c.rule, "list", Map)
            if text and text ~= c.rule then redo[#redo + 1] = { key = c._defaultName, text = text, gv = c.gv } end
        end
    end
    local redraw
    if from ~= Rules.Lower(new) then
        Lists.RenameInOtherProfiles(from, new)
        local Model = ns.RuleEditorModel
        redraw = Model and Model.ListRenaming(function(v) return v == from and new or nil end)
    end
    l.name = new
    Lists.Sync()
    for _, r in ipairs(redo) do
        if not CM:SetCategoryRule(r.key, r.text) then CM:SetInertRule(r.key, r.text, r.gv) end
    end
    if redraw then redraw() end
    return l
end

-- the lists are account-wide, so the other profiles' saved rules follow a rename too
function Lists.RenameInOtherProfiles(from, new)
    local db = EllesmereUIDB
    if type(db) ~= "table" or type(db.profiles) ~= "table" then return end
    local active = EllesmereUI._bagsDB and EllesmereUI._bagsDB.profile
    local function Map(v) return v == from and new or nil end
    local function Fix(t)
        if type(t) == "table" and type(t.rule) == "string" then t.rule = Rules.MapValues(t.rule, "list", Map) or t.rule end
    end
    for _, prof in pairs(db.profiles) do
        local bags = type(prof) == "table" and type(prof.addons) == "table" and prof.addons.EllesmereUIBags
        if type(bags) == "table" and bags ~= active then
            for _, uc in ipairs(type(bags.bagUserCategories) == "table" and bags.bagUserCategories or NONE) do Fix(uc) end
            for _, st in pairs(type(bags.bagCategoryState) == "table" and bags.bagCategoryState or NONE) do Fix(st) end
        end
    end
end

-- entries: { name = , ids = { itemID, ... } }; each joins the list of its name (made when missing), one sync for all
function Lists.Merge(entries)
    for _, e in ipairs(entries) do
        local l = Lists.Find(e.name) or Add(e.name)
        if l then
            if type(l.items) ~= "table" then l.items = {} end
            local n = Lists.Count(l)
            for _, id in ipairs(e.ids) do
                if n >= Lists.ITEMS_MAX then break end
                if type(id) == "number" and not l.items[id] then
                    l.items[id] = true
                    n = n + 1
                end
            end
        end
    end
    if #entries > 0 then Lists.Sync() end
end

-- A session (s, nil: none) keeps each touched list's before-image; Undo restores only what still reads as it left it
local function Rec(s, l)
    local r = s[l]
    if not r then r = { items = {} }; s[l] = r end
    return r
end

local function Has(l, id) return type(l.items) == "table" and l.items[id] == true end

-- on: Lists.AddItem's result; off: removes the item
function Lists.SessionItem(s, name, itemID, on)
    local l = Lists.Find(name)
    if not l or type(itemID) ~= "number" then return nil end
    local it = s and Rec(s, l).items
    if it and it[itemID] == nil then it[itemID] = { was = Has(l, itemID) } end
    local res
    if on then res = Lists.AddItem(l.name, itemID) else Lists.SetItem(l.name, itemID, nil) end
    if it then it[itemID].set = Has(l, itemID) end
    return res
end

function Lists.SessionCreate(s, name)
    local l, err = Lists.Create(name)
    if l and s then Rec(s, l).created = l.name end
    return l, err
end

function Lists.SessionDelete(s, name)
    local l, i = Lists.Find(name)
    if not l then return end
    if s then
        local r = Rec(s, l)
        r.deleted = r.deleted or i
    end
    Lists.Delete(l.name)
end

function Lists.SessionRename(s, old, new)
    local l = Lists.Find(old)
    local was = l and l.name
    local got, err = Lists.Rename(old, new)
    if got and s then
        local r = Rec(s, got)
        if r.nameWas == nil then r.nameWas = was end
        r.nameSet = got.name
    end
    return got, err
end

-- A list made in the session stays when something else gave it an item or renamed it
local function OwnOnly(l, r)
    if l.name ~= (r.nameSet or r.created) then return false end
    for id in pairs(type(l.items) == "table" and l.items or {}) do
        local it = r.items[id]
        if not (it and it.set) then return false end
    end
    return true
end

function Lists.Undo(s)
    local function At(l)
        for i, x in ipairs(Store()) do if x == l then return i end end
    end
    for l, r in pairs(s) do
        if r.created then
            local at = At(l)
            if not at or OwnOnly(l, r) then
                if at then table.remove(Store(), at) end
                s[l] = nil
            end
        end
    end
    local renames, back = {}, {}
    for l, r in pairs(s) do
        local at = At(l)
        for id, it in pairs(r.items) do
            if Has(l, id) == it.set then
                if type(l.items) ~= "table" then l.items = {} end
                l.items[id] = it.was or nil
            end
        end
        if r.deleted and not at then back[#back + 1] = l end
        if r.nameWas and l.name == r.nameSet then renames[#renames + 1] = { l, r.nameWas } end
    end
    table.sort(back, function(a, b) return s[a].deleted < s[b].deleted end)
    for _, l in ipairs(back) do
        if not Lists.Find(l.name) then
            local store = Store(true)
            table.insert(store, math.min(s[l].deleted, #store + 1), l)
        end
    end
    wipe(s)
    Lists.Sync()
    for _, x in ipairs(renames) do
        if At(x[1]) then Lists.Rename(x[1].name, x[2]) end
    end
end

-- The list names a rule tests, lowercased
function Lists.NamesIn(rule)
    return Rules.TermValues(rule, "list")
end

local ItemID = Rules.ItemID

Rules.Define({ id = "list", kind = "enum", values = NAMES, deps = { "lists" }, optional = true,
    label = EllesmereUI.L("Item List"),
    avail = function() return #NAMES > 0 end,
    get = function(ctx)
        local id = ItemID(ctx)
        if not id then return nil end
        return BY_ITEM[id] or false
    end,
    group = EllesmereUI.L("Item"), example = 'not list:"Raid Consumables"',
    help = EllesmereUI.L("Items in one of your item lists. Make lists in the Item Lists section of the customization panel, or with Lists... in the rule editor.") })

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    Lists.Sync()
end)
if EllesmereUIDB then Lists.Sync() end

local EUI = EllesmereUI
local LIST_W, LIST_H, PAD, CELL = 560, 330, 20, 32
local DEFAULT_ICON = 134400
local U = { cells = {} }

local Layout

local function SyncDropdown()
    wipe(U.values)
    wipe(U.order)
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" then
            U.values[l.name] = l.name
            U.order[#U.order + 1] = l.name
        end
    end
    if not (U.cur and Lists.Find(U.cur)) then U.cur = U.order[1] end
    U.dd._invalidateMenu()
end

local function DropItem()
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID or not U.cur then return end
    local res = Lists.SessionItem(U.session, U.cur, itemID, true)
    ClearCursor()
    Layout()
    if res == "full" then U.status:SetText(EllesmereUI.Lf("%1$s is full.", U.cur)) end
end

local function RemoveItem(itemID)
    if not U.cur then return end
    Lists.SessionItem(U.session, U.cur, itemID, false)
    GameTooltip:Hide()
    Layout()
end

local function Cell(i)
    local c = U.cells[i]
    if c then return c end
    c = ns.RuleUI.ItemCell(U.child, CELL - 4, EllesmereUI.L("Right-click to remove it from the list."), RemoveItem, DropItem)
    U.cells[i] = c
    return c
end

function Layout()
    local l = U.cur and Lists.Find(U.cur)
    local ids = {}
    for id in pairs(l and l.items or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local cols = math.floor((LIST_W - 2 * PAD) / CELL)
    for i = 1, math.max(#ids, #U.cells) do
        local id = ids[i]
        if id then
            local c = Cell(i)
            c.itemID = id
            c.icon:SetTexture(C_Item.GetItemIconByID(id) or DEFAULT_ICON)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", U.child, "TOPLEFT", ((i - 1) % cols) * CELL + 2, -math.floor((i - 1) / cols) * CELL - 2)
            c:Show()
        elseif U.cells[i] then
            U.cells[i]:Hide()
            U.cells[i].itemID = nil
        end
    end
    U.child:SetHeight(math.max(CELL, math.ceil(#ids / cols) * CELL))
    if U.updateThumb then U.updateThumb() end
    U.del:SetEnabled(l ~= nil)
    U.ren:SetEnabled(l ~= nil)
    U.drop:SetShown(l ~= nil)
    U.dd:SetShown(l ~= nil)
    if not l then
        U.status:SetText(EllesmereUI.L("No lists yet. Click New... to make one."))
    elseif #ids == 0 then
        U.status:SetText(EllesmereUI.L("Drop items here to add them to the list."))
    else
        U.status:SetText(EllesmereUI.Lf("Items: %1$d", #ids))
    end
end

-- s: the list editor session the write is recorded in (nil: none), as for the other Ask functions
function Lists.AskNew(onCreated, s)
    EllesmereUI:ShowInputPopup({
        title = EllesmereUI.L("New Item List"),
        message = EllesmereUI.L("Name of the list. Rules test it with the list field."),
        confirmText = EllesmereUI.L("Create"),
        maxLetters = Lists.NAME_MAX,
        validate = function(text)
            local name = Lists.CleanName(text)
            if not name then return EllesmereUI.L("Enter a name.") end
            if Lists.Find(name) then return EllesmereUI.L("A list with this name already exists.") end
            if #Store() >= Lists.MAX then return EllesmereUI.Lf("You can have up to %1$d lists.", Lists.MAX) end
        end,
        onConfirm = function(text)
            local l = Lists.SessionCreate(s, text)
            if l and onCreated then onCreated(l) end
        end,
    })
end

function Lists.AskRename(name, onDone, s)
    local cur = Lists.Find(name)
    if not cur then return end
    EllesmereUI:ShowInputPopup({
        title = EllesmereUI.L("Rename Item List"),
        message = EllesmereUI.Lf("Enter a new name for \"%1$s\":", cur.name),
        placeholder = cur.name,
        confirmText = EllesmereUI.L("Rename"),
        maxLetters = Lists.NAME_MAX,
        validate = function(text)
            local new = Lists.CleanName(text)
            if not new then return EllesmereUI.L("Enter a name.") end
            local other = Lists.Find(new)
            if other and other ~= cur then return EllesmereUI.L("A list with this name already exists.") end
        end,
        onConfirm = function(text)
            local l = Lists.SessionRename(s, cur.name, text)
            if l and onDone then onDone(l) end
        end,
    })
end

function Lists.AskDelete(name, onDone, s)
    local l = Lists.Find(name)
    if not l then return end
    name = l.name
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Delete Item List"),
        message = EllesmereUI.Lf("Delete \"%1$s\"? Rules that use it stop matching until you edit them.", name),
        confirmText = EllesmereUI.L("Delete"),
        cancelText = EllesmereUI.L("Cancel"),
        onConfirm = function()
            Lists.SessionDelete(s, name)
            if onDone then onDone() end
        end,
    })
end

local function ShowList(l)
    U.cur = l.name
    SyncDropdown()
    Layout()
end

local function NewList() Lists.AskNew(ShowList, U.session) end

local function RenameList()
    if U.cur then Lists.AskRename(U.cur, ShowList, U.session) end
end

local function Close()
    if not (U.dimmer and U.dimmer:IsShown()) then return end
    U.dimmer:Hide()
    if U.onClose then U.onClose() end
end

local function DeleteList()
    if not U.cur then return end
    Lists.AskDelete(U.cur, function()
        U.cur = nil
        Close()
    end, U.session)
end

local function OwnerHidden(self)
    if U.ownerDimmer == self then Close() end
end

local function Build()
    local UI = ns.RuleUI
    local dimmer, popup, title = UI.Shell("EUIBagsItemLists", LIST_W, LIST_H, 0, Close)
    U.dimmer, U.popup = dimmer, popup
    U.hooked = {}
    title:SetText(EllesmereUI.L("Item Lists"))
    UI.Movable(popup)

    U.values, U.order = {}, {}
    U.dd = EUI.BuildDropdownControl(popup, 200, popup:GetFrameLevel() + 5, U.values, U.order,
        function() return U.cur end,
        function(v) U.cur = v; Layout() end)
    U.dd._draft = true
    ns.LiftMenu(U.dd, popup)
    U.dd:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -52)
    U.del = UI.Button(popup, EllesmereUI.L("Delete"), false, "TOPRIGHT", popup, "TOPRIGHT", -PAD, -50)
    U.del:SetSize(90, 27)
    U.del:SetScript("OnClick", DeleteList)
    U.ren = UI.Button(popup, EllesmereUI.L("Rename..."), false, "RIGHT", U.del, "LEFT", -8, 0)
    U.ren:SetSize(90, 27)
    U.ren:SetScript("OnClick", RenameList)
    local new = UI.Button(popup, EllesmereUI.L("New..."), false, "RIGHT", U.ren, "LEFT", -8, 0)
    new:SetSize(90, 27)
    new:SetScript("OnClick", NewList)

    local sf = CreateFrame("ScrollFrame", nil, popup)
    sf:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -92)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 96)
    EUI.SolidTex(sf, "BACKGROUND", 0, 0, 0, 0.25):SetAllPoints()
    U.child = CreateFrame("Button", nil, sf)
    U.child:SetSize(LIST_W - 2 * PAD, CELL)
    U.child:SetScript("OnReceiveDrag", DropItem)
    U.child:SetScript("OnClick", DropItem)
    sf:SetScrollChild(U.child)
    U.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = CELL, child = U.child })

    U.status = UI.Label(popup, "", 12)
    U.status:SetPoint("TOPLEFT", sf, "BOTTOMLEFT", 0, -8)
    U.note = UI.Label(popup, EllesmereUI.L("Cancel in the Edit window undoes these list changes."), 12)
    U.note:SetPoint("TOPLEFT", U.status, "BOTTOMLEFT", 0, -6)
    U.note:SetWidth(LIST_W - 2 * PAD - 162)
    U.note:SetJustifyH("LEFT")

    U.drop = UI.DropTarget(popup, DropItem)
    U.drop:SetPoint("TOPRIGHT", sf, "BOTTOMRIGHT", 0, -6)

    local done = UI.Button(popup, EllesmereUI.L("Done"), true, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 18)
    done:SetScript("OnClick", Close)
    dimmer:Hide()
end

-- owner: the frame it opens over, closing with ownerDimmer; name: the list to show; session: for the owner's Cancel
function ns.ShowItemLists(owner, ownerDimmer, onClose, name, session)
    if InCombatLockdown() then return end
    if not EUI.BuildDropdownControl then
        if not EUI.EnsureOptionsLoaded() then return end
        EUI:EnsureLoaded()
        if not EUI.BuildDropdownControl then return end
    end
    if not U.dimmer then Build() end
    local delta = owner:GetFrameLevel() + 50 - U.dimmer:GetFrameLevel()
    if delta > 0 then
        -- children keep their own levels, so the whole tree moves or the popup covers its contents
        local seen = {}
        local function Shift(f)
            if seen[f] then return end
            seen[f] = true
            f:SetFrameLevel(f:GetFrameLevel() + delta)
            for _, c in ipairs({ f:GetChildren() }) do Shift(c) end
        end
        Shift(U.dimmer)
        Shift(U.popup)
    end
    if not U.hooked[ownerDimmer] then
        U.hooked[ownerDimmer] = true
        ownerDimmer:HookScript("OnHide", OwnerHidden)
    end
    U.ownerDimmer, U.onClose, U.session = ownerDimmer, onClose, session
    U.note:SetShown(session ~= nil)
    local l = name and Lists.Find(name)
    if l then U.cur = l.name end
    SyncDropdown()
    Layout()
    U.dimmer:Show()
end
