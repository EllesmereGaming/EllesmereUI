if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local Rules = ns.Rules
if not Rules then return end

local Lists = {}
ns.ItemLists = Lists

Lists.NAME_MAX = 40
Lists.ITEMS_MAX = 1000

local NAMES, BY_ITEM = {}, {}

local function Store()
    local db = EllesmereUIDB
    if type(db) ~= "table" then return {} end
    if type(db.bagItemLists) ~= "table" then db.bagItemLists = {} end
    return db.bagItemLists
end

function Lists.All() return Store() end

function Lists.Find(name)
    if type(name) ~= "string" then return nil end
    local want = name:lower()
    for i, l in ipairs(Store()) do
        if type(l.name) == "string" and l.name:lower() == want then return l, i end
    end
end

function Lists.CleanName(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("[%c|\"]", ""):match("^%s*(.-)%s*$")
    if #s > Lists.NAME_MAX then s = s:sub(1, Lists.NAME_MAX):gsub("[\128-\255]+$", "") end
    if s == "" then return nil end
    return s
end

-- item ID -> set of the lowercased names of the lists holding it
local function Reindex()
    wipe(BY_ITEM)
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" and type(l.items) == "table" then
            local key = l.name:lower()
            for id in pairs(l.items) do
                local set = BY_ITEM[id]
                if not set then set = {}; BY_ITEM[id] = set end
                set[key] = true
            end
        end
    end
end

function Lists.Sync()
    wipe(NAMES)
    for _, l in ipairs(Store()) do
        if type(l.name) == "string" then NAMES[#NAMES + 1] = l.name end
    end
    Reindex()
    Rules.FlushCompiled()
    Rules.Notify("lists")
end

-- Returns the list, or nil and "bad_name" / "taken"
function Lists.Create(name)
    name = Lists.CleanName(name)
    if not name then return nil, "bad_name" end
    if Lists.Find(name) then return nil, "taken" end
    local l = { name = name, items = {} }
    local store = Store()
    store[#store + 1] = l
    Lists.Sync()
    return l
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

-- The list names a rule tests, lowercased
function Lists.NamesIn(rule)
    return Rules.TermValues(rule, "list")
end

local function ItemID(ctx)
    return ctx.itemID or (ctx.link and tonumber(ctx.link:match("item:(%d+)")))
end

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
local W, H, PAD, CELL = 460, 330, 20, 32
local DEFAULT_ICON = 134400
local U = { cells = {} }

local function Label(parent, text, size, a)
    local fs = EUI.MakeFont(parent, size or 13, nil, 1, 1, 1, a or 0.6)
    fs:SetText(text)
    return fs
end

local function Button(parent, text, ...)
    local b = EUI.MakePopupButton(parent, ...)
    b:SetSize(90, 27)
    b._lbl:SetText(text)
    return b
end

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

local function CellEnter(self)
    if not self.itemID then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:AddLine(EllesmereUI.L("Right-click to remove it from the list."), 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function CellClick(self, button)
    if GetCursorInfo() then return DropItem() end
    if button ~= "RightButton" or not self.itemID or not U.cur then return end
    Lists.SetItem(U.cur, self.itemID, nil)
    GameTooltip:Hide()
    Layout()
end

local function Cell(i)
    local c = U.cells[i]
    if c then return c end
    c = CreateFrame("Button", nil, U.child)
    c:SetSize(CELL - 4, CELL - 4)
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetAllPoints()
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c:SetScript("OnEnter", CellEnter)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", CellClick)
    c:SetScript("OnReceiveDrag", DropItem)
    U.cells[i] = c
    return c
end

function Layout()
    local l = U.cur and Lists.Find(U.cur)
    local ids = {}
    for id in pairs(l and l.items or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local cols = math.floor((W - 2 * PAD) / CELL)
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
        U.status:SetText(EllesmereUI.Lf("%1$d items", #ids))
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
        message = EllesmereUI.Lf("Delete '%1$s'? Rules that use it stop matching until you edit them.", name),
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
    local dimmer, popup = EUI.BuildPopupShell("EUIBagsItemLists", {
        w = W, h = H, bump = 1, strata = "FULLSCREEN", onEscape = Close, dimAlpha = 0,
    })
    dimmer:EnableMouse(false)
    dimmer:EnableMouseWheel(false)
    dimmer:SetFrameLevel(owner:GetFrameLevel() + 50)
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    U.dimmer, U.popup = dimmer, popup
    EUI._popupFrames[#EUI._popupFrames + 1] = { popup = popup, dimmer = dimmer }
    EUI.PopupTakeKeys(popup, dimmer)
    ownerDimmer:HookScript("OnHide", Close)

    local title = EUI.MakeFont(popup, 16, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -18)
    title:SetText(EllesmereUI.L("Item Lists"))

    U.values, U.order = {}, {}
    U.dd = EUI.BuildDropdownControl(popup, 200, popup:GetFrameLevel() + 5, U.values, U.order,
        function() return U.cur end,
        function(v) U.cur = v; Layout() end)
    ns.LiftMenu(U.dd, popup)
    U.dd:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -52)
    local W1 = { 1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5 }
    U.del = Button(popup, EllesmereUI.L("Delete"), "TOPRIGHT", popup, "TOPRIGHT", -PAD, -50, unpack(W1))
    U.del:SetScript("OnClick", DeleteList)
    local new = Button(popup, EllesmereUI.L("New..."), "RIGHT", U.del, "LEFT", -8, 0, unpack(W1))
    new:SetScript("OnClick", NewList)

    local sf = CreateFrame("ScrollFrame", nil, popup)
    sf:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -92)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 96)
    EUI.SolidTex(sf, "BACKGROUND", 0, 0, 0, 0.25):SetAllPoints()
    U.child = CreateFrame("Button", nil, sf)
    U.child:SetSize(W - 2 * PAD, CELL)
    U.child:SetScript("OnReceiveDrag", DropItem)
    U.child:SetScript("OnClick", DropItem)
    sf:SetScrollChild(U.child)
    U.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = CELL, child = U.child })

    U.status = Label(popup, "", 12)
    U.status:SetPoint("TOPLEFT", sf, "BOTTOMLEFT", 0, -8)

    local drop = CreateFrame("Button", nil, popup)
    drop:SetSize(150, 24)
    drop:SetPoint("TOPRIGHT", sf, "BOTTOMRIGHT", 0, -6)
    EUI.SolidTex(drop, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
    EUI.MakeRoundedBorder(drop, 1, 1, 1, 0.15)
    Label(drop, EllesmereUI.L("+ drop an item here"), 12, 0.6):SetPoint("CENTER")
    drop:SetScript("OnReceiveDrag", DropItem)
    drop:SetScript("OnClick", DropItem)
    U.drop = drop

    local G = EUI.ELLESMERE_GREEN
    local done = EUI.MakePopupButton(popup, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 18,
        G.r, G.g, G.b, 0.9, G.r, G.g, G.b, 1, G.r, G.g, G.b, 0.5, G.r, G.g, G.b, 0.9)
    done._lbl:SetText(EllesmereUI.L("Done"))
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
