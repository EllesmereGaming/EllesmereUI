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
    help = EllesmereUI.L("Items in one of your item lists. Make lists with Lists... in the rule editor.") })

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    Lists.Sync()
end)
if EllesmereUIDB then Lists.Sync() end

local EUI = EllesmereUI
local LIST_W, LIST_H, PAD, CELL = 460, 330, 20, 32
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
    Lists.SetItem(U.cur, itemID, true)
    ClearCursor()
    Layout()
end

local function RemoveItem(itemID)
    if not U.cur then return end
    Lists.SetItem(U.cur, itemID, nil)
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

local function NewList()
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
            local l = Lists.Create(text)
            if not l then return end
            U.cur = l.name
            SyncDropdown()
            Layout()
        end,
    })
end

local function DeleteList()
    local name = U.cur
    if not name then return end
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Delete Item List"),
        message = EllesmereUI.Lf("Delete \"%1$s\"? Rules that use it stop matching until you edit them.", name),
        confirmText = EllesmereUI.L("Delete"),
        cancelText = EllesmereUI.L("Cancel"),
        onConfirm = function()
            Lists.Delete(name)
            U.cur = nil
            SyncDropdown()
            Layout()
        end,
    })
end

local function Close()
    if not (U.dimmer and U.dimmer:IsShown()) then return end
    U.dimmer:Hide()
    if U.onClose then U.onClose() end
end

local function Build(owner, ownerDimmer)
    local UI = ns.RuleUI
    local dimmer, popup, title = UI.Shell("EUIBagsItemLists", LIST_W, LIST_H, 0, Close)
    dimmer:SetFrameLevel(owner:GetFrameLevel() + 50)
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    U.dimmer, U.popup = dimmer, popup
    ownerDimmer:HookScript("OnHide", Close)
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
    local new = UI.Button(popup, EllesmereUI.L("New..."), false, "RIGHT", U.del, "LEFT", -8, 0)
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

    U.drop = UI.DropTarget(popup, DropItem)
    U.drop:SetPoint("TOPRIGHT", sf, "BOTTOMRIGHT", 0, -6)

    local done = UI.Button(popup, EllesmereUI.L("Done"), true, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 18)
    done:SetScript("OnClick", Close)
    dimmer:Hide()
end

-- owner: the popup the list editor opens over; it closes with ownerDimmer
function ns.ShowItemLists(owner, ownerDimmer, onClose)
    if InCombatLockdown() then return end
    if not U.dimmer then Build(owner, ownerDimmer) end
    U.onClose = onClose
    SyncDropdown()
    Layout()
    U.dimmer:Show()
end
