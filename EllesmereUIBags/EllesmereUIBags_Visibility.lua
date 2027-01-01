if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Visibility.lua
--  the customization panel: the header cog slides it out beside the bags.
--  sidebar views, categories, coins, currencies and free slots, each with a
--  toggle, drag order and a cog menu (bagHideCoins, bagVisOpen, bagSidebarOrder)
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local ns = select(2, ...)
local I = ns._bagsInternals
if not I then return end  -- a bags file didn't load

local BP, CurrencyOrder, SetFont = I.BP, I.CurrencyOrder, ns.SetBagFont
local ARROW = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-left.png"

-- the season's currencies the menu always lists (any the game doesn't know are left out)
-- SEASON UPDATE: the new season's currencies (crests, coffer key shards and keys, the season's coins)
local CURRENCIES = {
    3316,  -- voidlight marl
    3418,  -- nebulous voidcore
    3442, 3443, 3444, 3445, 3446,  -- adventurer to myth mistcrest
    3310,  -- coffer key shards
    3028,  -- restored coffer key
    3465,  -- venomblight manaflux
    3448,  -- corrosive coin
    1166,  -- timewarped badge
    1792,  -- honor
    1602,  -- conquest
    2123,  -- bloody tokens
    1900, 1901,  -- arena points, honor points (forever)
}

-- a negative id is a custom currency: an item, counted in the bags and bank
local function Info(id)
    if id < 0 then
        local item = -id
        local name = C_Item.GetItemNameByID(item)
        if not name then C_Item.RequestLoadItemDataByID(item) end
        return { name = name or ("item:" .. item), iconFileID = C_Item.GetItemIconByID(item) or 134400,
                 quantity = C_Item.GetItemCount(item, true) }
    end
    local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(id)
    if info and info.name and info.name ~= "" then return info end
end

-------------------------------------------------------------------------------
--  coins: hidden ones go, the rest close up from the right
-------------------------------------------------------------------------------
local COINS = { "copper", "silver", "gold" }  -- right to left
local SUFFIX = { gold = "GoldButton", silver = "SilverButton", copper = "CopperButton" }
local MONEY = "EUI_BagMoneyFrame"

local function AnyHidden()
    local h = BP().bagHideCoins
    return type(h) == "table" and next(h) ~= nil
end

function ns.ApplyCoins(name)
    local frame = _G[name]
    if not frame then return end
    local hide = AnyHidden() and BP().bagHideCoins
    -- the template's own anchors, kept to put back
    if not frame._coinPts then
        if not hide then return end
        frame._coinPts = {}
        for _, k in ipairs(COINS) do
            local b = _G[name .. SUFFIX[k]]
            frame._coinPts[k] = b and { b:GetPoint(1) }
        end
    end
    if not hide then
        if frame._coinsMoved then
            frame._coinsMoved = nil
            for _, k in ipairs(COINS) do
                local b, pt = _G[name .. SUFFIX[k]], frame._coinPts[k]
                if b and pt and pt[1] then b:ClearAllPoints(); b:SetPoint(unpack(pt)) end
            end
            MoneyFrame_UpdateMoney(frame)
        end
        return
    end
    frame._coinsMoved = true
    local prev, w = nil, 0
    for _, k in ipairs(COINS) do
        local b = _G[name .. SUFFIX[k]]
        if b then
            if hide[k] then
                b:Hide()
            elseif b:IsShown() then
                b:ClearAllPoints()
                if prev then
                    b:SetPoint("RIGHT", prev, "LEFT", -4, 0)
                else
                    local pt = frame._coinPts.copper
                    b:SetPoint(pt[1], pt[2], pt[3], pt[4], pt[5])
                end
                w = w + b:GetWidth() + (prev and 4 or 0)
                prev = b
            end
        end
    end
    frame:SetWidth(math.max(w, 1))
end

-- blizzard repaints the coins on every money change: hide them again after
local hooked = false
local function Hook()
    if hooked then return end
    hooked = true
    hooksecurefunc("MoneyFrame_Update", function(frame)
        local name = type(frame) == "string" and frame or (frame and frame.GetName and frame:GetName())
        if name == MONEY and AnyHidden() then ns.ApplyCoins(MONEY) end
    end)
end

-------------------------------------------------------------------------------
--  currency tab headers: which header each currency sits under, in the tab's
--  order. collapsed headers open for the scan and close again after
-------------------------------------------------------------------------------
local function TabHeaders()
    local at, order = {}, {}
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize) then return at, order end
    local closed, i = {}, 1
    while i <= C_CurrencyInfo.GetCurrencyListSize() do
        local info = C_CurrencyInfo.GetCurrencyListInfo(i)
        if info and info.isHeader and not info.isHeaderExpanded then
            closed[#closed + 1] = i
            C_CurrencyInfo.ExpandCurrencyList(i, true)
        end
        i = i + 1
    end
    local head
    for j = 1, C_CurrencyInfo.GetCurrencyListSize() do
        local info = C_CurrencyInfo.GetCurrencyListInfo(j)
        if info and info.isHeader then
            head = info.name
            if not order[head] then order[head] = j end
        elseif info and head then
            local link = C_CurrencyInfo.GetCurrencyListLink(j)
            local id = link and C_CurrencyInfo.GetCurrencyIDFromLink(link)
            if id then at[id] = { head = head, pos = j } end
        end
    end
    for k = #closed, 1, -1 do C_CurrencyInfo.ExpandCurrencyList(closed[k], false) end
    return at, order
end

-------------------------------------------------------------------------------
--  the panel: the bags' header and sidebar look
-------------------------------------------------------------------------------
local panel, clip
local rows, heads, subs, divs = {}, {}, {}, {}
local editing  -- the category whose name is being typed
-- the cog's settings, slid open under its row: menuOpen is that row's menuKey,
-- menuShown how far open (0-1) and menuTarget where it's heading. subOpen: the
-- nested lists (Sort By, Add to Group...) opened inside it, by their text
local menuOpen, menuShown, menuTarget, subOpen = nil, 0, 0, {}
local opts, nOpt, menuClip = {}, 0, nil
-- the last paint's settings: full height, its bottom in the body (rows under it
-- hang off it) and the body's height without it, so the slide only resizes
local menuFull, menuBase, bodyRest = 0, nil, 0
local NO_LIST = {}
local OPT_H, MENU_TIME = 20, 0.15
local SEC_H, W, OUT = 24, 230, 2  -- OUT: gap to the bags
-- rows as tall and as far apart as the category sidebar's
local ROW_H = I.SIDEBAR_BTN_H or 26
local ROW_STEP = ROW_H + (I.SIDEBAR_PAD or 2)
local SLIDE = 0.3  -- seconds
local tabAt, tabOrder = {}, {}
local tabsDue = true  -- the panel showed since the last scan: CurrencyList scans again
local Paint  -- below

-- the sidebar drag's pieces, its green and sizes
local GREEN = EUI.ELLESMERE_GREEN or { r = 0.047, g = 0.824, b = 0.616 }
local ghost, insertLine, groupHL

local function Ghost()
    if ghost then return ghost end
    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:SetSize(W, ROW_H)
    ghost:SetAlpha(0.7)
    ghost:SetScale(0.5)
    ghost:EnableMouse(false)
    local bg = ghost:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.08, 0.08, 0.08, 0.9)
    ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.icon:SetSize(16, 16)
    ghost.icon:SetPoint("LEFT", 8, 0)
    ghost.label = ghost:CreateFontString(nil, "OVERLAY")
    SetFont(ghost.label, 11)
    ghost.label:SetPoint("LEFT", ghost.icon, "RIGHT", 6, 0)
    ghost.label:SetTextColor(1, 1, 1)
    ghost:Hide()
    return ghost
end

local function InsertLine()
    if insertLine then return insertLine end
    insertLine = panel.body:CreateTexture(nil, "OVERLAY", nil, 7)
    insertLine:SetColorTexture(GREEN.r, GREEN.g, GREEN.b, 0.9)
    insertLine:SetHeight((EUI.PP and EUI.PP.mult or 1) * 2)
    insertLine:Hide()
    return insertLine
end

local function GroupHL()
    if groupHL then return groupHL end
    local hl = CreateFrame("Frame", nil, panel.body)
    hl:SetFrameLevel(panel.body:GetFrameLevel() + 10)
    local bg = hl:CreateTexture(nil, "OVERLAY", nil, 6)
    bg:SetAllPoints()
    bg:SetColorTexture(GREEN.r, GREEN.g, GREEN.b, 0.15)
    local px = EUI.PP and EUI.PP.mult or 1
    local function Line(p1, p2, w, h)
        local t = hl:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetColorTexture(GREEN.r, GREEN.g, GREEN.b, 0.6)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    Line("TOPLEFT", "TOPRIGHT", nil, px)
    Line("BOTTOMLEFT", "BOTTOMRIGHT", nil, px)
    Line("TOPLEFT", "BOTTOMLEFT", px, nil)
    Line("TOPRIGHT", "BOTTOMRIGHT", px, nil)
    hl:Hide()
    groupHL = hl
    return hl
end

local function HideDragMarks()
    if ghost then ghost:Hide() end
    if insertLine then insertLine:Hide() end
    if groupHL then groupHL:Hide() end
end

-- the copy at the cursor, shown with a row's icon and name
local function ShowGhost(icon, atlas, label)
    local g = Ghost()
    if atlas then
        g.icon:SetAtlas(icon or "")
        g.icon:SetTexCoord(0, 1, 0, 1)
    else
        g.icon:SetTexture(EllesmereUI.ClientIcon(icon or 134400))
        g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    g.label:SetText(label or "")
    g:Show()
end

local function MoveGhost()
    local cx, cy = GetCursorPosition()
    local sc = UIParent:GetEffectiveScale() * ghost:GetScale()
    ghost:ClearAllPoints()
    ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
end

-------------------------------------------------------------------------------
--  dragging the bags section's rows: the sidebar's top order, with the
--  sidebar drag's look (the row fades, a copy follows the cursor, a line marks
--  where it would land). the order changes on release
-------------------------------------------------------------------------------
local drag          -- { key, from, to, keys = the order before the drag }
local dragEndAt     -- GetTime() of the last drop: its click is no toggle
local bagSlots      -- the section as last painted: top, and each key's height
local bankSlots     -- the Bank Views section, the same way

local udrag         -- a currency row: { key = id, head, from, to, keys = the header's ids }
local curSlots      -- each currency header as last painted, like bagSlots
local StartCurDrag, StopCurDrag  -- below the currency list
local cdrag         -- a category row: { src = the dragged row, drop = where it would go, dkey }

local function Dragging() return drag or cdrag or udrag end

-- the keys with the dragged one (d.key) moved to where it would drop (d.to)
local function DragOrder(d)
    local out = {}
    for _, k in ipairs(d.keys) do
        if k ~= d.key then out[#out + 1] = k end
    end
    table.insert(out, math.min(d.to, #out + 1), d.key)
    return out
end

-- where the cursor would drop: after every other row whose middle is above it
local function DropIndex(d, slots)
    if not (slots and panel.body:GetTop()) then return d.to end
    local _, cy = GetCursorPosition()
    local at = panel.body:GetTop() - cy / panel.body:GetEffectiveScale() - slots.top
    local to, acc = 1, 0
    for _, k in ipairs(d.keys) do
        local h = slots.h[k] or ROW_STEP
        if k ~= d.key and at > acc + h / 2 then to = to + 1 end
        acc = acc + h
    end
    return to
end

-- the view list a drag reorders: the bags' (Bags) or the bank's (Bank Views,
-- keys "bank:..."): its rows, its order setter, and whether it is the bank's
local function DragSource(key)
    if ns.BankViewToggles and key:sub(1, 5) == "bank:" then
        return ns.BankViewToggles, ns.SetBankViewOrder, true
    end
    return ns.ViewToggles, ns.SetSidebarTopOrder, false
end

local function DragStep()
    MoveGhost()
    local to = DropIndex(drag, drag.bank and bankSlots or bagSlots)
    if to ~= drag.to then
        drag.to = to
        Paint()
    end
end

local function StartDrag(key)
    local toggles, _, bank = DragSource(key)
    if Dragging() or not toggles then return end
    local keys = {}
    for i, t in ipairs(toggles()) do
        keys[i] = t.key
        if t.key == key then drag = { key = key, from = i, to = i, bank = bank } end
    end
    if not drag then return end
    drag.keys = keys
    for _, t in ipairs(toggles()) do
        if t.key == key then ShowGhost(t.icon, t.atlas, t.label) end
    end
    panel:SetScript("OnUpdate", DragStep)
    Paint()
end

local function StopDrag(drop)
    if not drag then return end
    local keys, before = DragOrder(drag), drag.keys
    local _, setOrder = DragSource(drag.key)
    drag = nil
    panel:SetScript("OnUpdate", nil)
    HideDragMarks()
    dragEndAt = GetTime()
    local changed = false
    for i = 1, #keys do
        if keys[i] ~= before[i] then changed = true end
    end
    if drop and changed and setOrder then setOrder(keys) end
    Paint()
end

-------------------------------------------------------------------------------
--  the categories section: every category the sidebar lists (pinned and
--  recent are under bags), groups as headers with their members under them.
--  a row drags like the sidebar's, with its look: the row fades, a small copy
--  follows the cursor, a line marks where it would move to, and a bordered
--  highlight the row it would group with. the drop goes through the sidebar's
--  own (ns.DropCategory)
-------------------------------------------------------------------------------
local catSlots       -- the rows as they stand: { r, top, h } (cdrag: above Dragging)
local GROUP_ZONE = 6 -- either side of a row's middle: drops into a group
local INDENT = 12    -- a group member's indent

-- the rows: { idx, cat, group, header, member, first, last }, then the
-- categories turned off (Turned Off Categories lists them, out of the rows)
local function CategoryRows()
    local CM = _G.EUI_CategoryManager
    local list, off = {}, {}
    if not CM then return list, off end
    local cats, done = CM:GetCategories(), {}
    local dc = BP().bagDisabledCategories
    for i, c in ipairs(cats) do
        if c.isPinned or c.isRecent or c.isVirtual or c.isEquipSet then
            -- not listed here
        elseif CM:IsCategoryOff(c, dc) then
            off[#off + 1] = c
        elseif c.groupName then
            local g = c.groupName
            if not done[g] then
                done[g] = true
                local all = CM:GetGroupMembers(g)
                local members = {}
                for _, mi in ipairs(all) do
                    if not (cats[mi].isEquipSet or CM:IsCategoryOff(cats[mi], dc)) then members[#members + 1] = mi end
                end
                -- a group whose members are all turned off has no rows
                local first = members[1]
                if first then
                    list[#list + 1] = { header = true, group = g, idx = first, cat = cats[first],
                        first = first, last = members[#members] }
                    for _, mi in ipairs(members) do
                        list[#list + 1] = { idx = mi, cat = cats[mi], group = g, member = true }
                    end
                end
            end
        else
            list[#list + 1] = { idx = i, cat = c }
        end
    end
    return list, off
end

local function SameRow(a, b)
    return a and b and a.idx == b.idx and (a.header or false) == (b.header or false)
end

-- dropping src on r's middle groups them: a plain category with a plain one
-- (a new group), anything but a header into another group through its header
local function CanGroup(src, r)
    if src.header or SameRow(src, r) then return false end
    if src.cat.noGroup or r.cat.noGroup then return false end
    if r.header then return r.group ~= src.group end
    if r.member then return false end
    return not src.group
end

-- a drop in the gap before row k (k past the last: after it), or nil when it
-- changes nothing or can't go there
local function GapDrop(src, k)
    local s, prev = catSlots[k], catSlots[k - 1]
    local r = s and s.r
    local d = { mode = "insert", k = k }
    if not r then
        if not prev then return nil end
        d.target = (prev.r.header and prev.r.last or prev.r.idx) + 1
    elseif r.header then
        d.target, d.onHeader = r.first, true
    elseif r.member then
        d.target, d.group = r.idx, r.group
    else
        d.target = r.idx
    end
    if src.header then
        -- over its own header or under its last member it stays where it is (others
        -- can stand between its members in the saved order)
        if d.group or (r and r.group == src.group) or (prev and prev.r.group == src.group) then return nil end
        return d
    end
    if d.group and src.cat.noGroup then return nil end
    if d.group == src.group and (d.target == src.idx or d.target == src.idx + 1) then return nil end
    return d
end

local function CatDrop()
    if not (catSlots and panel.body:GetTop()) then return nil end
    local _, cy = GetCursorPosition()
    local at = panel.body:GetTop() - cy / panel.body:GetEffectiveScale()
    local src = cdrag.src
    for _, s in ipairs(catSlots) do
        if math.abs(at - (s.top + ROW_H / 2)) <= GROUP_ZONE then
            if CanGroup(src, s.r) then return { mode = "group", r = s.r } end
            break
        end
    end
    local k = #catSlots + 1
    for i, s in ipairs(catSlots) do
        if at < s.top + s.h / 2 then k = i; break end
    end
    return GapDrop(src, k)
end

local function CatStep()
    MoveGhost()
    local d = CatDrop()
    local key = d and (d.mode .. ":" .. (d.k or 0) .. ":" .. (d.r and d.r.idx or 0) .. ":" .. tostring(d.r and d.r.header)) or "none"
    if key ~= cdrag.dkey then
        cdrag.drop, cdrag.dkey = d, key
        Paint()
    end
end

local function StartCatDrag(r)
    if Dragging() then return end
    if r.cat.isJunk and not r.header then return end  -- junk stays last
    cdrag = { src = r, dkey = "none" }
    local CM = _G.EUI_CategoryManager
    local icon, isAtlas = r.cat.icon, r.cat.isAtlas
    if r.header then icon, isAtlas = CM:GroupIcon(r.group, r.cat) end
    ShowGhost(icon, isAtlas, r.header and CM:GroupDisplayName(r.group) or r.cat.name)
    panel:SetScript("OnUpdate", CatStep)
    Paint()
end

local function StopCatDrag(drop)
    if not cdrag then return end
    local c = cdrag
    cdrag = nil
    panel:SetScript("OnUpdate", nil)
    HideDragMarks()
    dragEndAt = GetTime()
    local d, s = c.drop, c.src
    if drop and d and ns.DropCategory then
        if d.mode == "group" then
            if d.r.header then
                ns.DropCategory(s.idx, false, "group", d.r.first, nil, true)
            else
                ns.DropCategory(s.idx, false, "group", d.r.idx, nil, false)
            end
        else
            ns.DropCategory(s.idx, s.header, "insert", d.target, d.group, d.onHeader)
        end
    end
    Paint()
end

-- why a category can't be turned off
local function LockReason(c)
    if c.isCatchAll then
        return EllesmereUI.L("Holds every item no other category takes, so it always stays on.")
    end
    if c.isReagentBag then
        return EllesmereUI.L("Shows what's in your reagent bag. Turning it off would hide those items, so it always stays on.")
    end
    if c.isSpecialBag then
        return EllesmereUI.L("Shows what's in this bag. Turning it off would hide those items, so it always stays on.")
    end
    return EllesmereUI.L("This category always stays on.")
end

-- a category turned on or off (Enabled Categories). the row's click repaints the panel
local function ToggleCategory(key)
    local p = BP()
    -- hidden on this character only: the box brings it back here
    local CM = _G.EUI_CategoryManager
    if CM and CM:IsHiddenOnCharacter(key) then
        CM:SetHiddenOnCharacter(key, false)
        EUI_Bags:RefreshInventory()
        ns.RefreshOpenBank()
        return
    end
    -- the keyring's own switch: off by default, so it isn't a bagDisabledCategories entry
    if key == "Keyring" then
        p.bagShowKeyring = not p.bagShowKeyring
        EUI_Bags:RefreshInventory()
        return
    end
    if type(p.bagDisabledCategories) ~= "table" then p.bagDisabledCategories = {} end
    p.bagDisabledCategories[key] = not p.bagDisabledCategories[key] or nil
    EUI_Bags:RefreshInventory()
    ns.RefreshOpenBank()
    if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage() end
end

-- rename: the row's name turns into a typing box (enter renames, escape or
-- the x cancels)
local function StartRename(key, name)
    editing = key
    Paint()
    for _, row in ipairs(rows) do
        if row:IsShown() and row.menuKey == key then
            row.edit:SetText(name or "")
            row.edit:SetFocus()
            row.edit:HighlightText()
        end
    end
end

-- the color picker for a category's (or group's) name. it lives in the options
-- addon, which the game won't load in combat. cancel puts the old color back
local function PickColor(key, anchor)
    if InCombatLockdown() then return end
    EllesmereUI:EnsureLoaded()
    if not EllesmereUI.ShowColorPicker then return end
    local wr, wg, wb = ns.CategoryColor(key)
    local asked = BP()  -- the same key can be another category in another profile
    EllesmereUI:ShowColorPicker({
        r = wr or 1, g = wg or 1, b = wb or 1,
        hasOpacity = false,
        swatchFunc = function()
            local popup = EllesmereUI._colorPickerPopup
            if popup and BP() == asked then ns.SetCategoryColor(key, popup:GetColorRGB()) end
        end,
        cancelFunc = function() if BP() == asked then ns.SetCategoryColor(key, wr, wg, wb) end end,
    }, anchor)
end

local function AddColorEntries(root, key, anchor)
    -- a frame later: the click that picked it is done with first
    root:CreateButton(EllesmereUI.L("Color"), function() C_Timer.After(0, function() PickColor(key, anchor) end) end)
    if ns.CategoryColor(key) then
        root:CreateButton(EllesmereUI.L("Reset Color"), function() ns.SetCategoryColor(key, nil) end)
    end
    -- every menu starts with these, so a line keeps them apart from its own settings
    root:CreateDivider()
end

-- the menu entries, recorded rather than shown: the same calls a context menu
-- takes (CreateButton, CreateRadio...), so the sidebar's own entries fill it too.
-- a button with entries of its own is a nested list; its fill(self), run when
-- it is drawn open, adds the ones a shut list need not build
local Rec = {}
local function NOOP() end
-- an unknown method (SetTooltip...) does nothing; fields (set, fn...) stay nil
local RecMeta = { __index = function(_, k)
    return Rec[k] or (type(k) == "string" and k:find("^%u") and NOOP) or nil
end }
local function NewRec() return setmetatable({ list = {} }, RecMeta) end
function Rec:CreateButton(text, fn)
    local e = NewRec()
    e.text, e.fn = text, fn
    self.list[#self.list + 1] = e
    return e
end
function Rec:CreateRadio(text, isSel, set, data)
    local e = self:CreateButton(text)
    e.isSel, e.set, e.data = isSel, set, data
    return e
end
Rec.CreateCheckbox = Rec.CreateRadio
function Rec:CreateDivider()
    local e = NewRec()
    e.divider = true
    self.list[#self.list + 1] = e
    return e
end

-- whether an entry opens a list of its own
function Rec:Nested() return self.fill ~= nil or self.list[1] ~= nil end

-- another recorded list's entries, after a divider
function Rec:Append(other)
    self:CreateDivider()
    for _, e in ipairs(other.list) do self.list[#self.list + 1] = e end
end

-- the open menu's divider lines. reached through the entries' methods: the
-- panel paint is at lua's upvalue limit
local MenuLines = { n = 0, H = 9 }
-- the entries, dividers only between them: none first, last or twice in a row
function Rec:Tidy()
    local fill = self.fill
    if fill then
        self.fill = nil
        fill(self)
    end
    local out = {}
    for _, e in ipairs(self.list) do
        if not e.divider or (#out > 0 and not out[#out].divider) then out[#out + 1] = e end
    end
    if #out > 0 and out[#out].divider then out[#out] = nil end
    return out
end
-- a line at my, indented like the entries at depth; gives the next row's y
function Rec:PutLine(parent, depth, my)
    local n = MenuLines.n + 1
    MenuLines.n = n
    local d = MenuLines[n]
    if not d then
        d = parent:CreateTexture(nil, "ARTWORK")
        d:SetHeight(1)
        d:SetColorTexture(1, 1, 1, 0.08)
        MenuLines[n] = d
    end
    d:ClearAllPoints()
    d:SetPoint("TOPLEFT", parent, "TOPLEFT", 34 + depth * 12, my - MenuLines.H / 2)
    d:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -13, my - MenuLines.H / 2)
    d:Show()
    return my - MenuLines.H
end
-- before and after a menu's lines are placed
function Rec:StartLines() MenuLines.n = 0 end
function Rec:EndLines()
    for i = MenuLines.n + 1, #MenuLines do MenuLines[i]:Hide() end
end

-- whitelist: the items assigned to a category (as a drag onto it does);
-- blacklist: the profile's bagCategoryBlock, the items that skip it
local function ListIDs(key, white)
    local ids
    if white then
        -- through the category manager: Keep Gear per Character files gear per character
        ids = _G.EUI_CategoryManager:AssignedItems(key)
    else
        ids = {}
        local blk = BP().bagCategoryBlock
        for id in pairs(blk and blk[key] or NO_LIST) do ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

-- where items file has changed: both windows and the panel follow
local function Refile()
    _G.EUI_CategoryManager:FilingChanged()
    ns.RepaintShared()
end

-- items on or off a list; on one list they come off the other
local function SetOneListed(key, id, white, on)
    local CM = _G.EUI_CategoryManager
    if not EllesmereUIDB then EllesmereUIDB = {} end
    local p = BP()
    local blk = p.bagCategoryBlock
    if white then
        if on then
            CM:AssignItem(id, key)
            if blk and blk[key] then
                blk[key][id] = nil
                if next(blk[key]) == nil then blk[key] = nil end
            end
        elseif CM:GetAssignment(id) == key then
            CM:UnassignItem(id)
        end
    elseif on then
        if not blk then blk = {}; p.bagCategoryBlock = blk end
        blk[key] = blk[key] or {}
        blk[key][id] = true
        if CM:GetAssignment(id) == key then CM:UnassignItem(id) end
    elseif blk and blk[key] then
        blk[key][id] = nil
        if next(blk[key]) == nil then blk[key] = nil end
    end
    if blk and next(blk) == nil then p.bagCategoryBlock = nil end
end
local function SetListed(key, ids, white, on)
    for _, id in ipairs(ids) do SetOneListed(key, id, white, on) end
    Refile()
end

-- typed ids and pasted item links (a link's color code has digits too)
local GetInstant = C_Item.GetItemInfoInstant
local function ParseIDs(text)
    local ids, seen = {}, {}
    text = text:gsub("|H[^|]-item:(%d+)[^|]*|h.-|h", " %1 ")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    for n in text:gmatch("%d+") do
        local id = tonumber(n)
        if id and not seen[id] and GetInstant(id) then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    return ids
end

-- the item IDs prompt (lists and custom currencies): onIDs gets the parsed ids
local function AskItemIDs(title, onIDs)
    EllesmereUI:ShowInputPopup({
        title = title,
        message = EllesmereUI.L("Item IDs or item links, separated by spaces or commas:"),
        placeholder = "12345, 67890",
        confirmText = "Add",
        maxLetters = 500,
        validate = function(text)
            if not ParseIDs(text)[1] then return EllesmereUI.L("No valid item IDs") end
        end,
        profileBound = true,
        outsidePanel = true,
        onConfirm = function(text) onIDs(ParseIDs(text)) end,
    })
end
local function AskIDs(key, white)
    AskItemIDs(white and "Whitelist" or "Blacklist", function(ids)
        SetListed(key, ids, white, true)
    end)
end

-- a name not loaded yet: asked for once a session, one repaint a frame when
-- the game sends the data of an item asked for (other items' data is ignored)
local GetName = C_Item.GetItemNameByID or function(id) return (C_Item.GetItemInfo(id)) end
local GetIcon = C_Item.GetItemIconByID
local nameWait = CreateFrame("Frame")
local asked, waiting, paintDue = {}, 0, false
local function PaintNames() paintDue = false; Paint() end
local function AskName(id)
    if asked[id] then return end
    asked[id] = "wait"
    waiting = waiting + 1
    nameWait:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    C_Item.RequestLoadItemDataByID(id)
end
nameWait:SetScript("OnEvent", function(self, _, id, ok)
    if asked[id] == "wait" then
        asked[id] = true
        waiting = waiting - 1
    elseif not (self.counting and ok) then
        return
    end
    -- the paint asks for it again while the count still misses data
    self.counting = nil
    if waiting <= 0 then self:UnregisterAllEvents() end
    if not paintDue then
        paintDue = true
        C_Timer.After(0, PaintNames)
    end
end)

-- a list as a nested entry: add, then each item (its x takes it off). an
-- item dropped on the list or its add entry goes on it
local function AddList(root, key, white)
    local ids = ListIDs(key, white)
    local sub = root:CreateButton((white and EllesmereUI.L("Whitelist") or EllesmereUI.L("Blacklist")) .. "  " .. EllesmereUI.COLOR_CODES.DIM .. #ids .. "|r")
    sub.openKey = white and "white" or "black"
    local function Drop(id) SetListed(key, { id }, white, true) end
    sub.drop = Drop
    sub.fill = function()
        local add = sub:CreateButton(EllesmereUI.L("Add Item IDs"), function() AskIDs(key, white) end)
        add.keep, add.drop = true, Drop
        for _, id in ipairs(ids) do
            local name = GetName(id)
            if not name then AskName(id) end
            local icon = GetIcon(id)
            local e = sub:CreateButton((icon and "|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t " or "")
                .. (name or "?") .. "  " .. EllesmereUI.COLOR_CODES.DIM .. id .. "|r")
            e.itemID, e.keep = id, true
            e.remove = function() SetListed(key, { id }, white, false) end
        end
    end
end

-- a custom category's rule set (profile bagCategoryRuleSets, by key, like the
-- categories; the category manager checks them): Must Match All (one rule),
-- Match Any Of and Must Not Match (lists of rules). A rule: every condition
-- set must hold
local function ReadSet(key)
    return _G.EUI_CategoryManager:RuleSet(key) or NO_LIST
end

-- a rule's names, the older single name as one that contains
local function Names(r)
    return r.names or (r.name and { { text = r.name } }) or NO_LIST
end

-- the rule at where ("all", or "any" / "none" with its index i) of a set
local function RuleAt(set, where, i)
    if where == "all" then
        set.all = set.all or {}
        return set.all
    end
    return set[where] and set[where][i]
end

-- changes a category's rule set: fn(set). the older single name becomes one
-- of its names. an empty rule in a list stays for its conditions
local function EditSet(key, fn)
    local set = CopyTable(ReadSet(key))
    local all = set.all
    if all and all.name then all.names, all.name = { { text = all.name } }, nil end
    fn(set)
    local function Tidy(r)
        if r.names and not r.names[1] then r.names = nil end
        if not r.names then r.namesAll = nil end
        if not r.classID then r.subClassID = nil end
        for _, field in ipairs({ "quality", "slots", "tracks" }) do
            if r[field] and next(r[field]) == nil then r[field] = nil end
        end
    end
    if set.all then
        Tidy(set.all)
        if next(set.all) == nil then set.all = nil end
    end
    for _, where in ipairs({ "any", "none" }) do
        local list = set[where]
        if list then
            for _, r in ipairs(list) do Tidy(r) end
            if not list[1] then set[where] = nil end
        end
    end
    _G.EUI_CategoryManager:SetRuleSet(key, set)
    Refile()
end

-- how a name matches, as the menu says it
local NAME_HOW = { "contains", "starts", "ends", "exact" }
local function HowText(how)
    if how == "starts" then return EllesmereUI.L("Starts With") end
    if how == "ends" then return EllesmereUI.L("Ends With") end
    if how == "exact" then return EllesmereUI.L("Exact") end
    return EllesmereUI.L("Contains")
end

-- a typed amount in copper: 1g50s, 50s or 20c in the client's letters too, or a
-- plain number of gold (nil: none of these)
function ns.ParseMoney(text)
    text = text:lower():gsub("%s", "")
    -- grouped digits (1,000 or 1.000)
    text = text:gsub("(%d)[,%.](%d%d%d)%f[%D]", "%1%2"):gsub("(%d)[,%.](%d%d%d)%f[%D]", "%1%2")
    if text:find("^%d+$") then return tonumber(text) * 10000 end
    local worth = { g = 10000, s = 100, c = 1 }
    worth[GOLD_AMOUNT_SYMBOL:lower()] = 10000
    worth[SILVER_AMOUNT_SYMBOL:lower()] = 100
    worth[COPPER_AMOUNT_SYMBOL:lower()] = 1
    local sum
    local rest = text:gsub("(%d+)([^%d]+)", function(n, unit)
        if not worth[unit] then return end
        sum = (sum or 0) + tonumber(n) * worth[unit]
        return ""
    end)
    return rest == "" and sum or nil
end
-- an amount as it is typed: 1g50s
function ns.TypedMoney(copper)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local text = (g > 0 and g .. GOLD_AMOUNT_SYMBOL or "") .. (s > 0 and s .. SILVER_AMOUNT_SYMBOL or "")
    return (c > 0 or text == "") and text .. c .. COPPER_AMOUNT_SYMBOL or text
end

-- asks for an item level (numeric), an amount of money (numeric "money") or a
-- name's text, then done(value, how).
-- initial: text it starts with, selected (a name's own when changing it).
-- how: a name's match type, picked in the popup with the text
local function AskValue(title, cur, numeric, done, initial, how)
    if numeric == "money" then
        EllesmereUI:ShowInputPopup({
            title = title,
            message = EllesmereUI.L("The vendor price of one item, or a number for gold:"),
            placeholder = ns.TypedMoney(cur or 15000),
            confirmText = "Set",
            maxLetters = 16,
            validate = function(text)
                if not ns.ParseMoney(text or "") then return EllesmereUI.Lf("Enter an amount such as %1$s", ns.TypedMoney(15000)) end
            end,
            profileBound = true,
            outsidePanel = true,
            onConfirm = function(text) done(ns.ParseMoney(text)) end,
        })
        return
    end
    local choices
    if how then
        choices = {}
        for i, h in ipairs(NAME_HOW) do choices[i] = { value = h, label = HowText(h) } end
    end
    EllesmereUI:ShowInputPopup({
        title = title,
        initialText = initial,
        selectText = initial ~= nil,
        choices = choices,
        choice = how,
        message = numeric and EllesmereUI.L("Item level:") or EllesmereUI.L("Text to look for in the item's name:"),
        placeholder = cur and tostring(cur) or (numeric and "600" or ""),
        confirmText = "Set",
        maxLetters = numeric and 4 or 40,
        validate = function(text)
            text = strtrim(text or "")
            if numeric and not tonumber(text) then return EllesmereUI.L("Enter a number") end
            if text == "" then return EllesmereUI.L("Enter some text") end
        end,
        profileBound = true,
        outsidePanel = true,
        onConfirm = function(text, _, picked)
            text = strtrim(text)
            done(numeric and math.floor(tonumber(text)) or text, picked)
        end,
    })
end

-- the game's item classes and their subclasses, and the expansions, for the
-- rules' lists (built once)
local ITEM_CLASSES = { 0, 1, 2, 3, 4, 5, 7, 8, 9, 12, 15, 16, 17, 19 }
local classList, expList
local function ClassList()
    if classList then return classList end
    classList = {}
    for _, c in ipairs(ITEM_CLASSES) do
        local name = C_Item.GetItemClassInfo(c)
        if name and name ~= "" then
            local subs = {}
            for s = 0, 30 do
                local sn = C_Item.GetItemSubClassInfo(c, s)
                if sn and sn ~= "" and sn ~= name then subs[#subs + 1] = { id = s, name = sn } end
            end
            classList[#classList + 1] = { id = c, name = name, subs = subs }
        end
    end
    return classList
end
local function ExpList()
    if expList then return expList end
    expList = {}
    for i = 0, 20 do
        local name = _G["EXPANSION_NAME" .. i]
        -- some builds have no global for the newest one yet
        if (not name or name == "") and i == 11 and _G.EXPANSION_NAME10 then name = EllesmereUI.L("Midnight") end
        if name and name ~= "" then expList[#expList + 1] = { id = i, name = name } end
    end
    return expList
end

local function Dim(v) return "  " .. EllesmereUI.COLOR_CODES.DIM .. v .. "|r" end
-- each rule (and sort) its own color, its choices a paler one
local RULE_COLORS = {
    ilvl = { "ff66c2ff", "ffb3e0ff" }, quality = { "ffc77dff", "ffe3c4ff" },
    bind = { "ff7ddc7d", "ffc4efc4" }, expansion = { "ffffa64d", "ffffd6ad" },
    type = { "ffffd94d", "fffff0b3" }, name = { "ff4dd9c7", "ffb3f0e8" },
    count = { "ffff7fae", "ffffc4da" }, default = { "ffb3b3b3", "ffd9d9d9" },
    slot = { "ff8c9eff", "ffc5ceff" }, set = { "ffb8e986", "ffdcf4c2" },
    track = { "ffff8a66", "ffffc9b8" }, collect = { "ffe69ad9", "fff3cdec" },
    price = { "ffd9b38c", "ffecd9c6" },
}
local function Tint(kind, text, pale) return "|c" .. RULE_COLORS[kind][pale and 2 or 1] .. text .. "|r" end

-- the upgrade tracks, lowest first (keys as EllesmereUI.GetUpgradeTrackKey answers them)
ns.TRACK_ORDER = { "Explorer", "Adventurer", "Veteran", "Champion", "Hero", "Myth" }

-- the words of a rule's slot, set, track, collection and price conditions
function ns.DescribeMore(r, parts)
    if r.slots then
        local s = {}
        for _, c in ipairs(ns.RuleSlotChoices()) do if r.slots[c[1]] then s[#s + 1] = c[2] end end
        if s[1] then parts[#parts + 1] = table.concat(s, "/") end
    end
    if r.inSet then parts[#parts + 1] = EllesmereUI.L("in an equipment set") end
    if r.tracks then
        local t = {}
        for _, k in ipairs(ns.TRACK_ORDER) do if r.tracks[k] then t[#t + 1] = EllesmereUI.L(k) end end
        if t[1] then parts[#parts + 1] = EllesmereUI.Lf("upgrade track %1$s", table.concat(t, "/")) end
    end
    if r.uncollected then parts[#parts + 1] = EllesmereUI.L("not collected yet") end
    if r.sellMin then parts[#parts + 1] = EllesmereUI.Lf("vendor price %1$s or more", GetMoneyString(r.sellMin)) end
    if r.sellMax then parts[#parts + 1] = EllesmereUI.Lf("vendor price %1$s or less", GetMoneyString(r.sellMax)) end
end

-- a rule in words, for its entry and the Rules tooltip
local function Describe(r)
    local parts = {}
    if r.ilvlMin then parts[#parts + 1] = EllesmereUI.Lf("item level %1$s or more", r.ilvlMin) end
    if r.ilvlMax then parts[#parts + 1] = EllesmereUI.Lf("item level %1$s or less", r.ilvlMax) end
    if r.quality then
        local q = {}
        for v = 0, 7 do
            if r.quality[v] and _G["ITEM_QUALITY" .. v .. "_DESC"] then q[#q + 1] = _G["ITEM_QUALITY" .. v .. "_DESC"] end
        end
        if q[1] then parts[#parts + 1] = table.concat(q, "/") end
    end
    if r.bind then
        parts[#parts + 1] = r.bind == "boe" and EllesmereUI.L("Bind on Equip") or EllesmereUI.L("Warbound")
    end
    if r.expansion == "current" then
        parts[#parts + 1] = EllesmereUI.L("Current Expansion")
    elseif r.expansion then
        for _, it in ipairs(ExpList()) do if it.id == r.expansion then parts[#parts + 1] = it.name end end
    end
    if r.classID then
        for _, c in ipairs(ClassList()) do
            if c.id == r.classID then
                local t = c.name
                for _, s in ipairs(c.subs) do if s.id == r.subClassID then t = s.name end end
                parts[#parts + 1] = t
            end
        end
    end
    ns.DescribeMore(r, parts)
    local names = Names(r)
    if names[1] then
        local t = {}
        for _, n in ipairs(names) do
            if n.how == "starts" then
                t[#t + 1] = EllesmereUI.Lf("name starts with %1$s", n.text)
            elseif n.how == "ends" then
                t[#t + 1] = EllesmereUI.Lf("name ends with %1$s", n.text)
            elseif n.how == "exact" then
                t[#t + 1] = EllesmereUI.Lf("name is %1$s", n.text)
            else
                t[#t + 1] = EllesmereUI.Lf("name contains %1$s", n.text)
            end
        end
        local join = r.namesAll and EllesmereUI.L("and") or EllesmereUI.L("or")
        parts[#parts + 1] = table.concat(t, " " .. join .. " ")
    end
    return parts[1] and table.concat(parts, ", ") or nil
end

-- how many conditions a rule holds (its type's subclass and its names'
-- any / every are part of another)
local function CountConditions(r)
    local n = 0
    for field in pairs(r) do
        if field ~= "subClassID" and field ~= "namesAll" then n = n + 1 end
    end
    return n
end

-- the Rules entry's tooltip: the whole set in words
local function Summary(set)
    local BULLET = "\n  \226\128\162 "
    local all = set.all and Describe(set.all)
    local function Listed(list)
        local out = {}
        for _, r in ipairs(list or NO_LIST) do out[#out + 1] = Describe(r) end
        return out
    end
    local any, none = Listed(set.any), Listed(set.none)
    if not (all or any[1]) then
        return EllesmereUI.L("Add a condition to Must Match All, or a rule to Match Any Of. Must Not Match alone files nothing.")
    end
    local text = EllesmereUI.L("Items go here when they match:")
    if all then text = text .. BULLET .. all end
    if any[1] then
        text = text .. "\n" .. EllesmereUI.L("Any one of these:") .. BULLET .. table.concat(any, BULLET)
    end
    if none[1] then
        text = text .. "\n" .. EllesmereUI.L("None of these:") .. BULLET .. table.concat(none, BULLET)
    end
    return text
end

-- a rule's conditions: the ones set (each shows its value, its x clears it),
-- then Add Condition with the rest. where / i: the rule in the set; pre: the
-- entries' open keys (an entry stays open when it moves out of Add Condition)
local function AddConditions(parent, key, where, i, r, pre)
    local function Edit(fn)
        EditSet(key, function(set)
            local c = RuleAt(set, where, i)
            if c then fn(c) end
        end)
    end
    local function Set(field, v)
        Edit(function(c)
            c[field] = v
            if field == "classID" then c.subClassID = nil end
        end)
    end
    local function Clear(field) return function() Set(field, nil) end end
    local add = NewRec()
    add.text, add.openKey = EllesmereUI.L("Add Condition"), pre .. ".add"
    local function To(on) return on and parent or add end

    local function Level(field, label)
        local e = To(r[field]):CreateButton(Tint("ilvl", label) .. (r[field] and Dim(r[field]) or ""),
            function() AskValue(label, r[field], true, function(v) Set(field, v) end) end)
        e.keep, e.remove = true, r[field] and Clear(field) or nil
    end
    Level("ilvlMin", EllesmereUI.L("Item Level At Least"))
    Level("ilvlMax", EllesmereUI.L("Item Level At Most"))

    -- check lists: any of the ticked ones. fill(add) lists them: add(text, value)
    local function AnyOf(field, label, kind, fill)
        local n = 0
        for _ in pairs(r[field] or NO_LIST) do n = n + 1 end
        local e = To(n > 0):CreateButton(Tint(kind, label) .. (n > 0 and Dim(n) or ""))
        e.openKey, e.remove = pre .. "." .. field, r[field] and Clear(field) or nil
        local function Is(v) return r[field] and r[field][v] or false end
        local function Pick(v)
            Edit(function(c)
                local on = c[field] or {}
                on[v] = not on[v] or nil
                c[field] = next(on) and on or nil
            end)
        end
        e.fill = function() fill(function(text, v) e:CreateCheckbox(text, Is, Pick, v) end) end
    end
    AnyOf("quality", EllesmereUI.L("Quality"), "quality", function(add)
        for v = 0, 7 do
            local name = _G["ITEM_QUALITY" .. v .. "_DESC"]
            if name then
                local hex = select(4, C_Item.GetItemQualityColor(v))
                add(hex and ("|c" .. hex .. name .. "|r") or name, v)
            end
        end
    end)

    -- one-of lists: a click on the picked one lets go of it
    local function OneOf(field, label, items, kind)
        local cur = r[field]
        local curName
        for _, it in ipairs(items) do if it.id == cur then curName = it.short or it.name end end
        local s = To(cur ~= nil):CreateButton(Tint(kind, label) .. (curName and Dim(curName) or ""))
        s.openKey, s.remove = pre .. "." .. field, cur ~= nil and Clear(field) or nil
        local function Is(v) return r[field] == v end
        local function Pick(v) Set(field, r[field] ~= v and v or nil) end
        s.fill = function()
            for _, it in ipairs(items) do s:CreateRadio(it.label or Tint(kind, it.name, true), Is, Pick, it.id) end
        end
    end
    -- WoW Forever has no warbound items: there only while a rule already asks for them
    OneOf("bind", EllesmereUI.L("Binding"), {
        { id = "boe", name = EllesmereUI.L("Bind on Equip") },
        (r.bind == "warbound" or not EllesmereUI.IS_FOREVER) and { id = "warbound", name = EllesmereUI.L("Warbound") } or nil,
    }, "bind")
    -- WoW Forever's items are all vanilla's: there only while a rule already has one
    -- Current Expansion follows the game to its next expansion (it shows which)
    if r.expansion or not EllesmereUI.IS_FOREVER then
        local now, nowName = _G.EUI_CategoryManager:CurrentExpansion(), nil
        for _, it in ipairs(ExpList()) do if it.id == now then nowName = it.name end end
        local current = EllesmereUI.L("Current Expansion")
        local items = { { id = "current", name = current, short = EllesmereUI.L("Current"),
            label = Tint("expansion", current, true) .. (nowName and Dim(nowName) or "") } }
        for _, it in ipairs(ExpList()) do items[#items + 1] = it end
        OneOf("expansion", EllesmereUI.L("Expansion"), items, "expansion")
    end

    -- type: a class, then any of it or one subclass
    local cls, curName = ClassList(), nil
    for _, c in ipairs(cls) do
        if c.id == r.classID then
            curName = c.name
            for _, s in ipairs(c.subs) do if s.id == r.subClassID then curName = s.name end end
        end
    end
    local t = To(r.classID ~= nil):CreateButton(Tint("type", EllesmereUI.L("Item Type")) .. (curName and Dim(curName) or ""))
    t.openKey, t.remove = pre .. ".type", r.classID and Clear("classID") or nil
    t.fill = function()
        for _, c in ipairs(cls) do
            local ce = t:CreateButton(Tint("type", c.name, true) .. (r.classID == c.id and Dim("*") or ""))
            ce.openKey = pre .. ".type." .. c.id
            local function Is(s) return r.classID == c.id and r.subClassID == (s or nil) end
            local function Pick(s)
                local off = Is(s)
                Edit(function(cc)
                    cc.classID = not off and c.id or nil
                    cc.subClassID = not off and s or nil
                end)
            end
            ce.fill = function()
                ce:CreateRadio(Tint("type", EllesmereUI.L("Any"), true), function() return Is(false) end, function() Pick(false) end)
                for _, s in ipairs(c.subs) do ce:CreateRadio(Tint("type", s.name, true), Is, Pick, s.id) end
            end
        end
    end

    AnyOf("slots", EllesmereUI.L("Equipment Slot"), "slot", function(add)
        for _, c in ipairs(ns.RuleSlotChoices()) do add(Tint("slot", c[2], true), c[1]) end
    end)
    -- one click sets it, its x clears it
    local function Flag(field, label, kind)
        local e = To(r[field]):CreateButton(Tint(kind, label), not r[field] and function() Set(field, true) end or nil)
        e.keep, e.remove = true, r[field] and Clear(field) or nil
    end
    Flag("inSet", EllesmereUI.L("In an Equipment Set"), "set")
    if r.tracks or not EllesmereUI.IS_FOREVER then
        AnyOf("tracks", EllesmereUI.L("Upgrade Track"), "track", function(add)
            for _, k in ipairs(ns.TRACK_ORDER) do add(Tint("track", EllesmereUI.L(k), true), k) end
        end)
    end
    Flag("uncollected", EllesmereUI.L("Not Collected Yet"), "collect")
    local function Price(field, label)
        local e = To(r[field]):CreateButton(Tint("price", label) .. (r[field] and "  " .. GetMoneyString(r[field]) or ""),
            function() AskValue(label, r[field], "money", function(v) Set(field, v) end) end)
        e.keep, e.remove = true, r[field] and Clear(field) or nil
    end
    Price("sellMin", EllesmereUI.L("Vendor Price At Least"))
    Price("sellMax", EllesmereUI.L("Vendor Price At Most"))

    -- names: each contains, starts or ends with its text; any of them, or every one
    local names = Names(r)
    local function AddName()
        AskValue(EllesmereUI.L("Add Name"), nil, false, function(text, how)
            Edit(function(c)
                c.names = c.names or {}
                c.names[#c.names + 1] = { text = text, how = how ~= "contains" and how or nil }
            end)
        end, nil, "contains")
    end
    if not names[1] then
        local e = add:CreateButton(Tint("name", EllesmereUI.L("Name")), AddName)
        e.keep = true
    else
        local ne = parent:CreateButton(Tint("name", EllesmereUI.L("Name")) .. Dim(#names))
        ne.openKey, ne.remove = pre .. ".names", Clear("names")
        if names[2] then
            ne:CreateRadio(EllesmereUI.L("Any Name Matches"), function() return not r.namesAll end,
                function() Set("namesAll", nil) end)
            ne:CreateRadio(EllesmereUI.L("Every Name Matches"), function() return r.namesAll == true end,
                function() Set("namesAll", true) end)
        end
        for j, n in ipairs(names) do
            local e = ne:CreateButton(Tint("name", n.text, true) .. Dim(HowText(n.how)))
            e.openKey = pre .. ".names." .. j
            e.remove = function() Edit(function(c) if c.names then table.remove(c.names, j) end end) end
            local function Is(how) return (n.how or "contains") == how end
            local function Pick(how)
                Edit(function(c)
                    if c.names[j] then c.names[j].how = how ~= "contains" and how or nil end
                end)
            end
            for _, how in ipairs(NAME_HOW) do e:CreateRadio(HowText(how), Is, Pick, how) end
            e:CreateDivider()
            local change = e:CreateButton(EllesmereUI.L("Change Text"), function()
                AskValue(EllesmereUI.L("Change Text"), nil, false, function(text, how)
                    Edit(function(c)
                        local m = c.names and c.names[j]
                        if m then m.text, m.how = text, how ~= "contains" and how or nil end
                    end)
                end, n.text, n.how or "contains")
            end)
            change.keep = true
        end
        local a = ne:CreateButton(EllesmereUI.L("Add Name"), AddName)
        a.keep = true
    end

    if add.list[1] then parent.list[#parent.list + 1] = add end
end

-- The rules taken off a list while its category's settings are open, in the
-- list's order: each leaves an Undo in its place until the settings close. For
-- this session only: { where, at = the rules before it, rule }. Another profile's
-- have no place in this one's lists
local undone = {}
function undone:Forget() for i = #self, 1, -1 do self[i] = nil end end

-- rule i of a list goes (by -1) or a rule comes in at place i (by 1): the open
-- entries and the Undos after it move along
function undone:Shift(where, i, by)
    local pat, moved = "^r%." .. where .. "%.(%d+)(.*)$", {}
    for k in pairs(subOpen) do
        local n, rest = k:match(pat)
        n = tonumber(n)
        if n and n >= i then
            subOpen[k] = nil
            if by > 0 or n > i then moved[#moved + 1] = "r." .. where .. "." .. (n + by) .. rest end
        end
    end
    for _, k in ipairs(moved) do subOpen[k] = true end
end

-- takes rule i off a list for good
function undone:Remove(key, where, i)
    EditSet(key, function(s)
        local rule = table.remove(s[where], i)
        if not rule then return end
        local spot = 1
        for j, u in ipairs(self) do
            if u.where == where then
                if u.at < i then spot = j + 1 else u.at = u.at - 1 end
            end
        end
        table.insert(self, spot, { where = where, at = i - 1, rule = rule })
        self:Shift(where, i, -1)
    end)
end

function undone:Restore(key, u)
    EditSet(key, function(s)
        local spot = tIndexOf(self, u)
        if not spot then return end
        table.remove(self, spot)
        for j = spot, #self do
            if self[j].where == u.where then self[j].at = self[j].at + 1 end
        end
        local list = s[u.where] or {}
        s[u.where] = list
        local i = math.min(u.at, #list) + 1
        self:Shift(u.where, i, 1)
        table.insert(list, i, u.rule)
    end)
end

-- the Undos that stand after rule `at` of a list
function undone:Put(sub, key, where, at)
    for _, u in ipairs(self) do
        if u.where == where and u.at == at then
            local e = sub:CreateButton(EllesmereUI.L("Undo"), function() self:Restore(key, u) end)
            e.keep = true
            e.tip = Describe(u.rule) or EllesmereUI.L("No conditions yet.")
        end
    end
end

-- Match Any Of or Must Not Match: its rules (a count; open, its conditions and
-- a move to the other list; its x removes it; its words on hover), then Add Rule
local function AddRuleList(root, key, set, where, label, other, moveLabel)
    local list = set[where] or NO_LIST
    local sub = root:CreateButton(label .. Dim(#list))
    sub.openKey = "r." .. where
    sub.fill = function()
        undone:Put(sub, key, where, 0)
        for i, r in ipairs(list) do
            local e = sub:CreateButton(EllesmereUI.Lf("Rule %1$s", i) .. Dim(CountConditions(r)))
            e.openKey = "r." .. where .. "." .. i
            e.tip = Describe(r) or EllesmereUI.L("No conditions yet.")
            e.remove = function() undone:Remove(key, where, i) end
            e.fill = function()
                AddConditions(e, key, where, i, r, e.openKey)
                e:CreateDivider()
                local m = e:CreateButton(moveLabel, function()
                    EditSet(key, function(s)
                        local moved = table.remove(s[where], i)
                        s[other] = s[other] or {}
                        s[other][#s[other] + 1] = moved
                        for _, u in ipairs(undone) do
                            if u.where == where and u.at >= i then u.at = u.at - 1 end
                        end
                        undone:Shift(where, i, -1)
                    end)
                end)
                m.keep = true
            end
            undone:Put(sub, key, where, i)
        end
        local add = sub:CreateButton(EllesmereUI.L("Add Rule"), function()
            EditSet(key, function(s)
                s[where] = s[where] or {}
                s[where][#s[where] + 1] = {}
                subOpen["r." .. where .. "." .. #s[where]] = true
            end)
        end)
        add.keep = true
    end
end

-- the open Rules entry's first line: how many of the items carried its rules
-- match, the first of their names on hover. The line only tells: no click
function ns.AddRuleCount(sub, key, set)
    local e = sub:CreateButton("")
    e.note = true
    if set == NO_LIST then
        e.text = EllesmereUI.L("No conditions yet.")
        return
    end
    local n, names, pending = _G.EUI_CategoryManager:CountRuleMatches(key, 8)
    if pending then
        nameWait.counting = true
        nameWait:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        e.text = EllesmereUI.L("Loading item data...")
        return
    end
    if n == 0 then
        e.text = EllesmereUI.L("Matches nothing you carry")
        return
    end
    e.text = n == 1 and EllesmereUI.L("Matches 1 item you carry") or EllesmereUI.Lf("Matches %1$s items you carry", n)
    if names and names[1] then
        e.tip = table.concat(names, "\n") .. (n > #names and "\n" .. EllesmereUI.Lf("and %1$s more", n - #names) or "")
    end
end

-- the rules as a nested entry: Must Match All, Match Any Of and Must Not
-- Match, each its own list. its tooltip says the whole set in words
local function AddRules(root, key)
    local set = ReadSet(key)
    local all = set.all or NO_LIST
    local n = CountConditions(all) + #(set.any or NO_LIST) + #(set.none or NO_LIST)
    local sub = root:CreateButton(EllesmereUI.L("Rules") .. Dim(n))
    sub.openKey, sub.tip = "rules", Summary(set)
    sub.fill = function()
        if undone.profile ~= BP() then undone:Forget() end
        undone.profile = BP()
        ns.AddRuleCount(sub, key, set)
        local allSub = sub:CreateButton(EllesmereUI.L("Must Match All") .. Dim(CountConditions(all)))
        allSub.openKey = "r.all.list"
        allSub.fill = function() AddConditions(allSub, key, "all", nil, all, "r.all") end
        AddRuleList(sub, key, set, "any", EllesmereUI.L("Match Any Of"), "none", EllesmereUI.L("Move to Must Not Match"))
        AddRuleList(sub, key, set, "none", EllesmereUI.L("Must Not Match"), "any", EllesmereUI.L("Move to Match Any Of"))
    end
end

-- While the panel is open, a bag item's tooltip lists its rule tags: what a
-- rule compares, one line per kind (a kind can hold several), then the
-- category it filed in and why, set apart. Hooked on the panel's first build
local function TagLine(tip, kind, label, tags)
    if tags[1] then tip:AddDoubleLine(Tint(kind, label), Tint(kind, table.concat(tags, ", "), true)) end
end
-- why an item is in a category no rule and no hand put it in
function ns.FiledReason(cat)
    if cat.isVirtual then return EllesmereUI.L("Added by another addon") end
    if cat.isSetGear then return EllesmereUI.L("In an Equipment Set") end
    if cat.isCatchAll then return EllesmereUI.L("No other category that is on takes it") end
    return EllesmereUI.L("Built-in Category")
end
local function ItemTags(tip)
    if not (panel and panel:IsShown()) then return end
    local owner = tip:GetOwner()
    if not (owner and owner._euiBagSlot and owner:IsVisible()) then return end
    local bag, slot = owner:GetParent():GetID(), owner:GetID()
    local link = C_Container.GetContainerItemLink(bag, slot)
    if not link then return end
    local _, _, quality, _, _, _, _, _, _, _, price, classID, subClassID, bindType = C_Item.GetItemInfo(link)
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    local exists = C_Item.DoesItemExist(loc)

    tip:AddLine(" ")
    tip:AddLine(EllesmereUI.L("Tags"), 1, 1, 1)
    if C_Item.IsEquippableItem(link) then
        local lvl = exists and C_Item.GetCurrentItemLevel(loc)
        if lvl then TagLine(tip, "ilvl", EllesmereUI.L("Item Level"), { tostring(lvl) }) end
    end
    local qName = quality and _G["ITEM_QUALITY" .. quality .. "_DESC"]
    if qName then TagLine(tip, "quality", EllesmereUI.L("Quality"), { qName }) end
    local bound, warbound = ns.ItemBinding(bindType, exists and loc, link)
    if warbound then
        TagLine(tip, "bind", EllesmereUI.L("Binding"), { EllesmereUI.L("Warbound") })
    elseif bindType == 2 and not bound then
        TagLine(tip, "bind", EllesmereUI.L("Binding"), { EllesmereUI.L("Bind on Equip") })
    end
    local stands, own = ns.ItemExpansion(link, bag > 5)
    if stands and not EllesmereUI.IS_FOREVER then
        local tags = {}
        if stands == _G.EUI_CategoryManager:CurrentExpansion() then tags[1] = EllesmereUI.L("Current") end
        for _, it in ipairs(ExpList()) do if it.id == own then tags[#tags + 1] = it.name end end
        TagLine(tip, "expansion", EllesmereUI.L("Expansion"), tags)
    end
    if classID then
        local tags = { C_Item.GetItemClassInfo(classID) }
        local sub = subClassID and C_Item.GetItemSubClassInfo(classID, subClassID)
        if sub and sub ~= "" and sub ~= tags[1] then tags[#tags + 1] = sub end
        TagLine(tip, "type", EllesmereUI.L("Item Type"), tags)
    end
    if C_Item.IsEquippableItem(link) then
        local order, slotName = ns.GetArmorySlotBucket({ itemLink = link })
        if order < 999 then TagLine(tip, "slot", EllesmereUI.L("Equipment Slot"), { slotName }) end
        local sets
        if EllesmereUI.IS_FOREVER then
            -- as the item filing: of the calls that go from an item to its set, one crashes
            -- that client, so none is made there
            local set = _G.EUI_CategoryManager:GetSetGearLookup()[bag * 1000 + slot]
            sets = set and C_EquipmentSet.GetEquipmentSetInfo(set)
        else
            local inSet, names = C_Container.GetContainerItemEquipmentSetInfo(bag, slot)
            sets = inSet and names
        end
        if sets then TagLine(tip, "set", EllesmereUI.L("Equipment Set"), { sets }) end
        local track = not EllesmereUI.IS_FOREVER and EllesmereUI.GetUpgradeTrackKey(link)
        if track then TagLine(tip, "track", EllesmereUI.L("Upgrade Track"), { EllesmereUI.L(track) }) end
    end
    if price and price > 0 then TagLine(tip, "price", EllesmereUI.L("Vendor Price"), { GetMoneyString(price) }) end

    -- the category it is in: by hand, by its rules (which list and rule), or built in
    local CM = _G.EUI_CategoryManager
    local cat = owner._drawnIn and CM:GetCategories()[owner._drawnIn]
    if not cat then return end
    local why, would, words
    local itemID = C_Item.GetItemInfoInstant(link)
    if itemID and CM:GetAssignment(itemID) == cat._defaultName then
        why = EllesmereUI.L("Assigned by hand")
    else
        local hit, rule = CM:RuleSetMatch(cat._defaultName, link, bag, slot)
        if hit then
            why = rule and EllesmereUI.Lf("Rule: Match Any Of, Rule %1$s", rule) or EllesmereUI.L("Rule: Must Match All")
            local set = CM:RuleSet(cat._defaultName)
            words = Describe(rule and set.any[rule] or set.all)
        else
            why = ns.FiledReason(cat)
        end
        if hit then would = CM:PriorityWouldTake(owner._drawnIn, link, itemID, bag, slot, quality) end
        if CM:HasPriority((cat.setAnchor or cat)._defaultName) then
            why = why .. " (" .. EllesmereUI.L("Priority") .. ")"
        end
    end
    -- the category in its color, else the accent
    local cr, cg, cb = ns.CategoryColor(cat._defaultName)
    if not cr then cr, cg, cb = EUI.GetAccentColor() end
    tip:AddLine(" ")
    tip:AddLine(EllesmereUI.Lf("Matches %1$s", EllesmereUI.HexColor(cr, cg, cb) .. cat.name .. "|r"), 1, 1, 1)
    tip:AddLine("   " .. why, 0.6, 0.6, 0.6)
    if words then tip:AddLine("   " .. words, 0.6, 0.6, 0.6, true) end
    if would then
        tip:AddLine("   " .. EllesmereUI.Lf("%1$s would take this with Priority on.", would.name), 0.6, 0.6, 0.6)
    end
end
local tagsHooked = false
local function HookItemTags()
    if tagsHooked or not (TooltipDataProcessor and Enum.TooltipDataType) then return end
    tagsHooked = true
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip)
        if tip == GameTooltip then ItemTags(tip) end
    end)
end

-- pinned and recent items' own switches
local function Refresh() ns.RepaintShared() end
local function Switch(root, text, get, set, tip)
    local e = root:CreateCheckbox(text, get, function() set(not get()); Refresh() end)
    e.tip = tip
    return e
end
-- only the bag window's Grid headers carry the Hide link
function ns.AddHideLinkSwitch(root, key)
    local p = BP()
    if p.bagDisplayMode == "list" or p.bagDisplayMode == "compact" then return end
    Switch(root, EllesmereUI.L("Hide 'Hide' Button"),
        function() return p[key] == true end,
        function(v) p[key] = v end)
end
local function AddPinnedOptions(root)
    local p = BP()
    Switch(root, EllesmereUI.L("Show in OneBag/MultiBag"),
        function() return p.bagPinnedInOneBag ~= false end,
        function(v) p.bagPinnedInOneBag = v end)
    Switch(root, EllesmereUI.L("Hide Items in Their Categories"),
        function() return p.bagHidePinnedInCategories == true end,
        function(v) p.bagHidePinnedInCategories = v end,
        EllesmereUI.L("Pinned items also leave Recent Items."))
    if p.bagPinnedInOneBag ~= false then
        Switch(root, EllesmereUI.L("Dim Items in OneBag/MultiBag"),
            function() return p.bagDimPinnedInOneBag == true end,
            function(v) p.bagDimPinnedInOneBag = v end)
    end
    ns.AddHideLinkSwitch(root, "bagHidePinnedHideLink")
    -- account-wide, on unless turned off: only the off state is stored
    Switch(root, EllesmereUI.L("Pins per Character"),
        function() return not (EllesmereUIDB and EllesmereUIDB.bagPinsPerCharacter == false) end,
        function(v)
            if not EllesmereUIDB then return end
            if v then EllesmereUIDB.bagPinsPerCharacter = nil else EllesmereUIDB.bagPinsPerCharacter = false end
            EUI_CategoryManager:OnJunkChanged()
        end,
        EllesmereUI.L("Each character keeps its own pinned items."))
end
-- item set gear's switches
local function AddSetGearOptions(root)
    local p = BP()
    Switch(root, EllesmereUI.L("Split Set Gear by Set"),
        function() return p.bagSplitSetGearBySet == true end,
        function(v)
            p.bagSplitSetGearBySet = v
            -- the set categories come and go, so the views re-resolve by key
            if EUI_Bags.InvalidateSetCategories then
                EUI_Bags.InvalidateSetCategories()
            else
                _G.EUI_CategoryManager:OnEquipmentSetsChanged()
            end
            if EUI_Bags.UpdateSetEventRegistration then EUI_Bags.UpdateSetEventRegistration() end
        end,
        EllesmereUI.L("Gear in several sets goes to the first one."))
    if p.bagSplitSetGearBySet ~= true then return end
    Switch(root, EllesmereUI.L("Separate Sets in Bags"),
        function() return p.bagSetSectionsSeparate == true end,
        function(v) p.bagSetSectionsSeparate = v end)
    Switch(root, EllesmereUI.IS_FOREVER and EllesmereUI.L("Separate Sets in Bank") or EllesmereUI.L("Separate Sets in Bank & Warbank"),
        function() return p.bankSetSectionsSeparate ~= false end,
        function(v) p.bankSetSectionsSeparate = v end)
end

-- the reagent bag's switches (its items' icon is a look: the options page's EXTRAS)
local function AddReagentOptions(root)
    local p = BP()
    if not EllesmereUI.IS_FOREVER then
        Switch(root, EllesmereUI.L("Separate Reagent Slots"),
            function() return p.bagSeparateReagentSlots == true end,
            function(v) p.bagSeparateReagentSlots = v end,
            EllesmereUI.L("Shows the reagent bag's slots in their own section."))
    end
    Switch(root, EllesmereUI.L("Categorize Reagent Bag Items"),
        function() return p.bagCategorizeReagents == true end,
        function(v) p.bagCategorizeReagents = v end,
        EllesmereUI.L("Files reagent bag items under their normal categories."))
end

local function AddRecentOptions(root)
    local p = BP()
    Switch(root, EllesmereUI.L("Show in OneBag/MultiBag"),
        function() return p.bagRecentInOneBag == true end,
        function(v) p.bagRecentInOneBag = v end)
    ns.AddHideLinkSwitch(root, "bagHideRecentHideLink")
    Switch(root, EllesmereUI.L("Show Clear Button"),
        function() return p.bagShowRecentClear == true end,
        function(v) p.bagShowRecentClear = v end)
    Switch(root, EllesmereUI.L("Hide When Empty"),
        function() return p.bagRecentHideEmpty == true end,
        function(v) p.bagRecentHideEmpty = v end,
        EllesmereUI.L("Shows Recent Items only while it has items."))
    Switch(root, EllesmereUI.L("New Items Only"),
        function() return p.bagRecentNewOnly == true end,
        function(v)
            p.bagRecentNewOnly = v
            if v and EUI_Bags.SeedRecentCopies then EUI_Bags.SeedRecentCopies() end
        end,
        EllesmereUI.L("Skips items you already carried, except gear, mail and trades."))
    Switch(root, EllesmereUI.L("Show Picked-Up Amount"),
        function() return p.bagRecentShowGained == true end,
        function(v)
            p.bagRecentShowGained = v
            -- sums stop while off: dropped, so a later switch-on starts clean
            if not v and EUI_Bags._recentGained then wipe(EUI_Bags._recentGained) end
            if v and EUI_Bags.SeedRecentCopies then EUI_Bags.SeedRecentCopies() end
        end,
        EllesmereUI.L("Shows one entry per item with the amount picked up."))
end

-- whether the bags or the bank draw the Grid display: they share its settings
function ns.GridShown()
    local p = BP()
    return (p.bagDisplayMode ~= "list" and p.bagDisplayMode ~= "compact") or ns.BankDisplayMode(p) == "grid"
end

-- the Group By row: its entries go in it, and closed it names what is on
local function GroupByRow(root)
    local e = root:CreateButton(EllesmereUI.L("Group By"))
    e.openKey = "groupby"
    local on = {}
    local function Note(v, label)
        if v then on[#on + 1] = label end
        e.text = EllesmereUI.L("Group By") .. Dim(#on == 0 and EllesmereUI.L("None")
            or #on == 4 and EllesmereUI.L("All") or table.concat(on, ", "))
    end
    return e, Note
end

-- Group By's Item Property: a choice of one. inherited: a group's or category's
-- Default (nil on All Items, which has None in its place)
local function AddItemProperty(root, inherited, Get, Set, offTip)
    local names = { none = EllesmereUI.L("None") }
    local choices = ns.ItemPropertyChoices()
    for _, c in ipairs(choices) do names[c[1]] = c[2] end
    local now = not offTip and Get() or nil
    local e = root:CreateButton(EllesmereUI.L("Item Property") .. (now and Dim(names[now]) or ""))
    e.openKey, e.tip = "property", EllesmereUI.L("Groups items by one thing they share, in place of Gear Slot.")
    if offTip then e.off, e.offTip = true, offTip; return end
    local function Is(v) return Get() == v end
    if inherited then
        e:CreateRadio(Tint("default", EllesmereUI.L("Default")) .. Dim(names[inherited]),
            function() return Get() == nil end, function() Set(nil) end)
    end
    e:CreateRadio(names.none, Is, Set, "none")
    for _, c in ipairs(choices) do e:CreateRadio(c[2], Is, Set, c[1]) end
    now = now or inherited
    return now ~= "none" and names[now] or nil
end

-- All Items' own settings: Group By, then the Grid display's Headers and Layout
local function AddAllItemsOptions(root)
    local p = BP()
    local grid = ns.GridShown()
    local dc = p.bagDisabledCategories
    local armorOff = dc and dc["Armor"] == true
    local function Relayout(key)
        return function(v)
            p[key] = v and true or false
            EUI_Bags:ResetLayoutWidths()
        end
    end
    local by, Note = GroupByRow(root)
    if grid then
        Switch(by, EllesmereUI.L("Category"), function() return p.bagSplitGroupsByCategory == true end,
            function(v) p.bagSplitGroupsByCategory = v end,
            EllesmereUI.L("Shows each category in a group as its own sub-section."))
        Note(p.bagSplitGroupsByCategory == true, EllesmereUI.L("Category"))
    end
    Switch(by, EllesmereUI.L("Expansion"), function() return p.bagNestByExpansion == true end,
        function(v) p.bagNestByExpansion = v end, EllesmereUI.L("Groups each category's items by expansion."))
    Note(p.bagNestByExpansion == true, EllesmereUI.L("Expansion"))
    local bySlot = Switch(by, EllesmereUI.L("Gear Slot"), function() return p.bagArmoryGroupBySlot == true end,
        Relayout("bagArmoryGroupBySlot"),
        EllesmereUI.L("Groups the built-in gear categories and item sets by equip slot. Other categories and groups turn it on in their own menu."))
    bySlot.off = armorOff
    bySlot.offTip = EllesmereUI.DisabledTooltip("Armor")
    Note(p.bagArmoryGroupBySlot == true and not armorOff, EllesmereUI.L("Gear Slot"))
    local prop = AddItemProperty(by, nil, function() return ns.ItemPropertyMode(p.bagItemProperty) or "none" end,
        function(v)
            p.bagItemProperty = v
            EUI_Bags:ResetLayoutWidths()
            Refresh()
        end)
    Note(prop ~= nil, prop)
    if not grid then return end

    local above, beside = EllesmereUI.L("Above Items"), EllesmereUI.L("Beside Items")
    local place = p.bagCategoryHeaders == "beside" and beside or above
    local heads = root:CreateButton(EllesmereUI.L("Headers") .. Dim(place))
    heads.openKey = "headers"
    -- one setting with a few choices: value, label, ...
    local function Pick(label, key, now, tip, ...)
        local e = heads:CreateButton(label .. Dim(now))
        e.openKey, e.tip = key, tip
        local function Is(v) return p[key] == v end
        local function Set(v)
            p[key] = v
            EUI_Bags:ResetLayoutWidths()
            Refresh()
        end
        for i = 1, select("#", ...), 2 do
            local v, text = select(i, ...)
            e:CreateRadio(text, Is, Set, v)
        end
    end
    Pick(EllesmereUI.L("Position"), "bagCategoryHeaders", place,
        EllesmereUI.L("Where a category's name goes in a group with Group By Category on. Beside Items uses a column at the left, and needs a window wide enough for it."),
        "above", above, "beside", beside)
    -- which headers show a count, and which an icon
    local words = { both = EllesmereUI.L("Group and Category"), group = EllesmereUI.L("Group"),
        category = EllesmereUI.L("Category"), none = EllesmereUI.L("None") }
    local function Which(label, key, tip)
        Pick(label, key, words[p[key]] or words.both, tip,
            "both", words.both, "group", words.group, "category", words.category, "none", words.none)
    end
    Which(EllesmereUI.L("Counts"), "bagHeaderCounts",
        EllesmereUI.L("Which headers show how many items they hold. Category covers the labels under it too. A collapsed header always shows its count."))
    Which(EllesmereUI.L("Icons"), "bagHeaderIcons",
        EllesmereUI.L("Which headers show their sidebar icon. A category outside a group follows Group."))

    local packed = ns.GetCompactSubSections() ~= nil
    local layout = root:CreateButton(EllesmereUI.L("Layout") .. Dim(packed and EllesmereUI.L("Compact") or EllesmereUI.L("Normal")))
    layout.openKey = "layout"
    Switch(layout, EllesmereUI.L("Compact Sub-Sections"), function() return ns.GetCompactSubSections() ~= nil end,
        function(v)
            ns.SetCompactSubSections(v)
            EUI_Bags:ResetLayoutWidths()
        end,
        EllesmereUI.L("Places small sub-sections side by side: a group's categories, expansions and equip slots."))
    Switch(layout, EllesmereUI.L("Fill Rows With Empty Slots"), function() return p.bagFillRowPads ~= false end,
        function(v) p.bagFillRowPads = v and true or false end,
        EllesmereUI.L("Fills the rest of each row with empty slots. Off, rows end at their last item."))
end

-- one Group by entry of a group's or category's menu: Default (what it
-- inherits), On or Off. offTip: grayed out, and why. Returns whether it is on
local function AddGroupBy(root, label, openKey, inherited, Get, Set, offTip)
    local function Word(v) return v and EllesmereUI.L("On") or EllesmereUI.L("Off") end
    local choice
    if not offTip then choice = Get() end
    local e = root:CreateButton(label .. (choice ~= nil and Dim(Word(choice)) or ""))
    e.openKey = openKey
    if offTip then e.off, e.offTip = true, offTip; return end
    local function Is(v) return Get() == v end
    e:CreateRadio(Tint("default", EllesmereUI.L("Default")) .. Dim(Word(inherited)),
        function() return Get() == nil end, function() Set(nil) end)
    e:CreateRadio(EllesmereUI.L("On"), Is, Set, true)
    e:CreateRadio(EllesmereUI.L("Off"), Is, Set, false)
    if choice == nil then return inherited end
    return choice
end

-- Group by Category, Expansion, Gear Slot and Item Property for a group (cat nil) or a
-- category. The List and Compact displays draw no categories inside a group
local function AddGroupByOptions(root, key, group, cat)
    local p = BP()
    local grid = ns.GridShown()
    local by, Note = GroupByRow(root)
    if not cat and grid then
        Note(AddGroupBy(by, EllesmereUI.L("Category"), "split", p.bagSplitGroupsByCategory == true,
            function() return ns.SplitGroupChoice(group) end, function(v) ns.SetSplitGroup(group, v) end), EllesmereUI.L("Category"))
    end
    -- a group drawn as one list, in the bags and in the bank, has no place for a category's own choice
    local offTip
    if cat and group and p.bagDisplayMode ~= "list" and ns.BankDisplayMode(p) ~= "list" and not (grid and ns.SplitGroup(group)) then
        offTip = grid and EllesmereUI.L("Turn on Group By Category for this category's group first.")
            or EllesmereUI.L("The Compact display shows this category's group as one list.")
    end
    local above
    if cat then above = ns.NestByExpansion(nil, group) else above = p.bagNestByExpansion == true end
    Note(AddGroupBy(by, EllesmereUI.L("Expansion"), "nest", above,
        function() return ns.NestByExpansionChoice(key) end, function(v) ns.SetNestByExpansion(key, v) end, offTip), EllesmereUI.L("Expansion"))
    -- gear slots: gear and custom categories, and groups with one
    local CM = _G.EUI_CategoryManager
    local function Fits(c) return c and (c.isUserCreated or ns.IsArmoryGearCategory(c)) end
    local fits = Fits(cat)
    if not cat then
        local cats = CM:GetCategories()
        for _, mi in ipairs(CM:GetGroupMembers(group)) do
            if Fits(cats[mi]) then fits = true; break end
        end
    end
    if fits then
        Note(AddGroupBy(by, EllesmereUI.L("Gear Slot"), "slot", ns.GroupByGearSlot(cat, group, true),
            function() return ns.GearSlotChoice(key) end, function(v) ns.SetGearSlot(key, v) end, offTip), EllesmereUI.L("Gear Slot"))
    end
    local propAbove = cat and group and ns.ItemPropertyChoice("group:" .. group) or ns.ItemPropertyMode(p.bagItemProperty) or "none"
    local prop = AddItemProperty(by, propAbove, function() return ns.ItemPropertyChoice(key) end,
        function(v) ns.SetItemProperty(key, v); Refresh() end, offTip)
    Note(prop ~= nil, prop)
    -- drawn as part of its group's list: nothing of its own to name
    if offTip then by.text = EllesmereUI.L("Group By") end
end

-- the cog's entries: rename, change icon (not a group's), color, then the
-- rest of the sidebar's own entries for it (ns.AddCategoryMenu)
local function FillMenu(root, row)
    local key, name, group = row.menuKey, row.menuName, row.menuGroup
    local CM = _G.EUI_CategoryManager
    -- the sort icon's options, gold tracking's, the slot count's
    if key == "topbar:sort" or key == "money:goldtrack" or key == "free:count" then
        ns.PanelRowMenu(root, key)
        return
    end
    -- a custom currency: only its remove
    local cur = tonumber(key:match("^currency:(%-%d+)$"))
    if cur then
        root:CreateButton(EllesmereUI.L("Remove"), function() ns.RemoveCustomCurrency(-cur) end)
        return
    end
    -- the all items view: a view, not a category, so only its own switches
    if key == "view:all" then
        AddAllItemsOptions(root)
        return
    end
    do
        -- one order for every menu, a divider between: name and look (root),
        -- how it shows, what it holds, then its group and Delete
        local view, items, last = NewRec(), NewRec(), NewRec()
        local function Finish()
            root:Append(view)
            root:Append(items)
            root:Append(last)
        end
        root:CreateButton(EllesmereUI.L("Rename"), function() StartRename(key, name) end)
        if group then
            root:CreateButton(EllesmereUI.L("Change Icon"), function() ns.AskGroupIcon(group) end)
            AddColorEntries(root, key, row)
            AddGroupByOptions(view, key, group)
            local first = CM:GetGroupMembers(group)[1]
            if first and ns.AddCategoryMenu then ns.AddCategoryMenu(last, first, true, view, items) end
            Finish()
            return
        end
        root:CreateButton(EllesmereUI.L("Change Icon"), function()
            if ns.AskCategoryIcon then ns.AskCategoryIcon(key) end
        end)
        if key:match("^Custom_%d+$") then
            local dup = root:CreateButton(EllesmereUI.L("Duplicate"), function()
                for i, c in ipairs(CM:GetCategories()) do
                    if c._defaultName == key then
                        ns.KeepSelections(function() CM:DuplicateCustomCategory(i) end)
                        Refresh()
                        break
                    end
                end
            end)
            dup.tip = EllesmereUI.L("A copy with the same icon, color, sort, rules and blacklist. Its items stay here.")
            local share = root:CreateButton(EllesmereUI.L("Share..."), function() ns.AskShareCategory(key) end)
            share.keep = true
            share.tip = EllesmereUI.L("Shows this category as text to copy: its name, icon, color, rules and Group By. Never its items.")
        end
        AddColorEntries(root, key, row)
        for i, c in ipairs(CM:GetCategories()) do
            if c._defaultName == key then
                if c.isPinned then AddPinnedOptions(view) end
                if c.isRecent then AddRecentOptions(view) end
                if c.isSetGear and not c.isEquipSet then AddSetGearOptions(view) end
                if c.isReagentBag then AddReagentOptions(view) end
                -- pinned and recent items never nest
                if not (c.isPinned or c.isRecent) then
                    AddGroupByOptions(view, key, c.groupName, c)
                end
                -- sort by: normal categories only
                if ns.SetCategorySort and not (c.isPinned or c.isRecent or c.isVirtual) then
                    local names = { name = EllesmereUI.L("Name"), quality = EllesmereUI.L("Quality"),
                        ilvl = EllesmereUI.L("Item Level"), count = EllesmereUI.L("Stack Size") }
                    local sub = view:CreateButton(EllesmereUI.L("Sort By") .. Dim(names[ns.CategorySort(key)] or EllesmereUI.L("Default")))
                    sub.openKey = "sort"
                    local function Is(mode) return ns.CategorySort(key) == mode end
                    local function Set(mode) ns.SetCategorySort(key, mode) end
                    sub:CreateRadio(Tint("default", EllesmereUI.L("Default")), function() return ns.CategorySort(key) == nil end,
                        function() Set(nil) end)
                    sub:CreateRadio(Tint("name", names.name), Is, Set, "name")
                    sub:CreateRadio(Tint("quality", names.quality), Is, Set, "quality")
                    sub:CreateRadio(Tint("ilvl", names.ilvl), Is, Set, "ilvl")
                    sub:CreateRadio(Tint("count", names.count), Is, Set, "count")
                end
                -- the opposite of what it does by default when empty
                if ns.SetCategoryEmptyRule and not (c.isPinned or c.isRecent) then
                    local hides = ns.HidesWhenEmpty(c)
                    local want = hides and "show" or "hide"
                    local function On() return ns.CategoryEmptyRule(key) == want end
                    -- the setter refreshes the bags itself
                    local e = view:CreateCheckbox(hides and EllesmereUI.L("Show When Empty") or EllesmereUI.L("Hide When Empty"),
                        On, function() ns.SetCategoryEmptyRule(key, not On() and want or nil) end)
                    e.tip = hides and EllesmereUI.L("Keeps this category in the sidebar while it holds nothing.")
                        or EllesmereUI.L("Takes this category out of the sidebar while it holds nothing.")
                end
                -- off on this character only (its own list): show a category on some characters
                if CM:CanDisableCategory(c) then
                    local function Hidden() return CM:IsHiddenOnCharacter(key) end
                    local h = view:CreateCheckbox(EllesmereUI.L("Hide on This Character"), Hidden, function()
                        CM:SetHiddenOnCharacter(key, not Hidden())
                        Refresh()
                    end)
                    h.tip = EllesmereUI.L("Turns this category off on this character only. Your other characters keep it.")
                end
                -- item lists: categories items can be filed in (not the catch-all's blacklist)
                if CM:CanAssignToCategory(i) then
                    AddList(items, key, true)
                    if not c.isCatchAll then AddList(items, key, false) end
                end
                if key:match("^Custom_%d+$") then AddRules(items, key) end
                if ns.AddCategoryMenu then ns.AddCategoryMenu(last, i, false, view, items) end
                if CM:CanDisableCategory(c) then
                    local function On() return CM:HasPriority(key) end
                    local adv = items:CreateButton(EllesmereUI.L("Advanced"))
                    adv.openKey = "advanced"
                    local e = adv:CreateCheckbox(EllesmereUI.L("Priority"), On, function()
                        CM:SetPriority(key, not On())
                        ns.RepaintShared()
                    end)
                    e.tip = EllesmereUI.L("Gets the first pick of the items that belong here, before other categories' rules. Items assigned by hand stay put.")
                end
                break
            end
        end
        Finish()
    end
end

-- eased: quick at first, settling at the end
local function MenuHeight()
    local t = menuShown
    return math.floor(menuFull * (1 - (1 - t) * (1 - t)) + 0.5)
end

-- one slide step: the rows under it follow its bottom, nothing is rebuilt
local function SlideMenu()
    if not (menuBase and panel and panel:IsShown()) then return Paint() end
    local h = MenuHeight()
    menuClip:SetHeight(math.max(h, 1))
    menuClip:SetShown(h > 0)
    panel.body:SetHeight(bodyRest + h)
    panel.scroll:Clamp()
end

-- relaxed animations (EllesmereUI_Motion.lua): seconds a slide of this category
-- takes at the picked animation speed, nil while it's off
local SPEEDS = { slower = 1.5, faster = 0.65 }
local function MotionTime(cat, seconds)
    local Motion = EUI.Motion
    if not Motion.IsOn(cat) then return nil end
    return seconds * (SPEEDS[Motion.Speed()] or 1)
end

-- the slide; closed, it lets go of its row
local animF = CreateFrame("Frame")
local function AnimateMenu()
    local time = MotionTime("folds", MENU_TIME)
    if not time then
        animF:SetScript("OnUpdate", nil)
        menuShown = menuTarget
        if menuTarget == 0 then menuOpen = nil end
        return Paint()
    end
    animF:SetScript("OnUpdate", function(self, elapsed)
        local step = elapsed / time
        if menuShown < menuTarget then
            menuShown = math.min(menuTarget, menuShown + step)
        else
            menuShown = math.max(menuTarget, menuShown - step)
        end
        if menuShown == menuTarget then
            self:SetScript("OnUpdate", nil)
            if menuTarget == 0 then menuOpen = nil end
            Paint()
        else
            SlideMenu()
        end
    end)
end

local function CloseMenu(now)
    undone:Forget()
    if not menuOpen then return end
    if now then
        animF:SetScript("OnUpdate", nil)
        menuOpen, menuShown, menuTarget = nil, 0, 0
    else
        menuTarget = 0
        AnimateMenu()
    end
end

-- the cog: opens its settings under the row (another row's close at once),
-- or closes them
local function RowMenu(row)
    local key = row.menuKey
    if menuOpen == key and menuTarget == 1 then
        CloseMenu()
        return
    end
    if menuOpen ~= key then
        animF:SetScript("OnUpdate", nil)
        menuOpen, menuShown = key, 0
        wipe(subOpen)
        undone:Forget()
        Paint()  -- builds it, still shut
    end
    menuTarget = 1
    AnimateMenu()
end

-- one entry's row inside the open settings
local function OptRow(i)
    if opts[i] then return opts[i] end
    local o = CreateFrame("Button", nil, menuClip)
    o:SetHeight(OPT_H)
    o.hl = o:CreateTexture(nil, "BACKGROUND", nil, 3)
    o.hl:SetAllPoints()
    o.hl:SetColorTexture(1, 1, 1, 0)
    o.label = o:CreateFontString(nil, "OVERLAY")
    SetFont(o.label, 10)
    o.label:SetJustifyH("LEFT")
    o.label:SetWordWrap(false)
    o.label:SetPoint("RIGHT", -30, 0)
    -- a radio's mark, and a nested list's arrow
    o.mark = o:CreateTexture(nil, "ARTWORK")
    o.mark:SetSize(10, 10)
    o.mark:SetPoint("RIGHT", -13, 0)
    o.arrow = o:CreateTexture(nil, "OVERLAY")
    o.arrow:SetSize(10, 10)
    o.arrow:SetPoint("RIGHT", -13, 0)
    o.arrow:SetTexture(ARROW)
    o.arrow:SetAlpha(0.4)
    o.x = CreateFrame("Button", nil, o)
    o.x:SetSize(10, 10)
    o.x:SetPoint("RIGHT", -13, 0)
    o.x.icon = o.x:CreateTexture(nil, "OVERLAY")
    o.x.icon:SetAllPoints()
    o.x.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
    o.x.icon:SetAlpha(0.4)
    o.x:SetScript("OnEnter", function(self) self.icon:SetAlpha(0.9) end)
    o.x:SetScript("OnLeave", function(self) self.icon:SetAlpha(0.4) end)
    o.x:SetScript("OnClick", function(self)
        local e = self:GetParent().entry
        if e and e.remove then e.remove() end
    end)
    o:SetScript("OnEnter", function(self)
        local e = self.entry
        if not (e and (e.off or e.note)) then self.hl:SetColorTexture(1, 1, 1, 0.06) end
        local id = e and e.itemID
        if id then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(id)
            GameTooltip:Show()
        elseif e and e.off and e.offTip then
            EUI.ShowWidgetTooltip(self, e.offTip)
        elseif e and e.tip then
            EUI.ShowWidgetTooltip(self, e.tip)
        end
    end)
    o:SetScript("OnLeave", function(self)
        self.hl:SetColorTexture(1, 1, 1, 0)
        GameTooltip:Hide()
        EUI.HideWidgetTooltip()
    end)
    -- an item on the cursor goes on the list it's dropped on
    local function TakeDrop(self)
        local e = self.entry
        local kind, id = GetCursorInfo()
        if not (e and e.drop and kind == "item" and id) then return end
        e.drop(id)
        ClearCursor()
        return true
    end
    o:SetScript("OnReceiveDrag", TakeDrop)
    o:SetScript("OnClick", function(self)
        local e = self.entry
        if not e or TakeDrop(self) or e.off or e.note then return end
        if e.remove and not (e.fn or e.set or e:Nested()) then return end
        if e:Nested() then
            local k = e.openKey or e.text
            subOpen[k] = not subOpen[k] or nil
        elseif e.set then
            e.set(e.data)
        else
            if not e.keep then CloseMenu() end
            if e.fn then e.fn() end
        end
        Paint()
    end)
    opts[i] = o
    return o
end

local function Row(i)
    if rows[i] then return rows[i] end
    local b = CreateFrame("Button", nil, panel.body)
    b:SetHeight(ROW_H)
    b.hl = b:CreateTexture(nil, "BACKGROUND", nil, 3)
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0)
    -- the dragged row: the sidebar's selected look
    b.dragBg = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    b.dragBg:SetAllPoints()
    b.dragBar = b:CreateTexture(nil, "OVERLAY")
    b.dragBar:SetWidth(2)
    b.dragBar:SetPoint("TOPLEFT")
    b.dragBar:SetPoint("BOTTOMLEFT")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", 12, 0)
    b.box = CreateFrame("Frame", nil, b)
    b.box:SetSize(14, 14)
    b.box:SetPoint("RIGHT", -10, 0)
    local boxBg = b.box:CreateTexture(nil, "BACKGROUND")
    boxBg:SetAllPoints()
    boxBg:SetColorTexture(0, 0, 0, 0.4)
    EUI.MakeBorder(b.box, 1, 1, 1, 0.25, EUI.PP)
    b.check = b.box:CreateTexture(nil, "ARTWORK")
    b.check:SetPoint("TOPLEFT", 2, -2)
    b.check:SetPoint("BOTTOMRIGHT", -2, 2)
    b.amount = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.amount, 10)
    b.amount:SetTextColor(0.5, 0.5, 0.5)
    b.amount:SetPoint("RIGHT", b.box, "LEFT", -8, 0)
    b.label = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.label, 11)
    b.label:SetJustifyH("LEFT")
    b.label:SetWordWrap(false)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.label:SetPoint("RIGHT", b.amount, "LEFT", -6, 0)
    -- the menu: a dim cog left of the box
    local dots = CreateFrame("Button", nil, b)
    dots:SetSize(16, ROW_H)
    dots:SetPoint("RIGHT", b.box, "LEFT", -6, 0)
    local cog = dots:CreateTexture(nil, "ARTWORK")
    cog:SetSize(16, 16)
    cog:SetPoint("CENTER")
    cog:SetTexture(EUI.COGS_ICON)
    cog:SetAlpha(0.3)
    dots:SetScript("OnEnter", function() if not Dragging() then cog:SetAlpha(0.8) end end)
    dots:SetScript("OnLeave", function()
        cog:SetAlpha(b.menuKey ~= nil and b.menuKey == menuOpen and 0.8 or 0.3)
    end)
    dots:SetScript("OnClick", function() RowMenu(b) end)
    b.dots, b.cog = dots, cog
    -- the rename box, over the name
    local e = CreateFrame("EditBox", nil, b)
    e:SetAutoFocus(false)
    e:SetHeight(18)
    e:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    e:SetPoint("RIGHT", dots, "LEFT", -22, 0)
    SetFont(e, 11)
    e:SetTextColor(1, 1, 1)
    e:SetTextInsets(4, 4, 0, 0)
    e:SetMaxLetters(40)
    local ebg = e:CreateTexture(nil, "BACKGROUND")
    ebg:SetAllPoints()
    ebg:SetColorTexture(0, 0, 0, 0.4)
    EUI.MakeBorder(e, 1, 1, 1, 0.25, EUI.PP)
    local function Stop()
        editing = nil
        e:ClearFocus()
        Paint()
    end
    e:SetScript("OnEnterPressed", function(self)
        local key, group, text = b.menuKey, b.menuGroup, self:GetText()
        Stop()
        if group then
            if ns.RenameGroup then ns.RenameGroup(group, text) end
        elseif ns.RenameCategory then
            ns.RenameCategory(key, text)
        end
    end)
    e:SetScript("OnEscapePressed", Stop)
    e:Hide()
    b.edit = e
    local x = CreateFrame("Button", nil, b)
    x:SetSize(12, 12)
    x:SetPoint("LEFT", e, "RIGHT", 6, 0)
    x.icon = x:CreateTexture(nil, "ARTWORK")
    x.icon:SetAllPoints()
    x.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
    x.icon:SetVertexColor(0.5, 0.5, 0.5)
    x:SetScript("OnEnter", function(self) self.icon:SetVertexColor(0.9, 0.9, 0.9) end)
    x:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.5, 0.5, 0.5) end)
    x:SetScript("OnClick", Stop)
    x:Hide()
    b.cancel = x
    -- no hover while a row is dragged: only its copy is lit
    b:SetScript("OnEnter", function(self)
        if Dragging() then return end
        self.hl:SetColorTexture(1, 1, 1, 0.06)
        -- a locked row says why it stays on; some rows say what they do. A name cut
        -- off stands above it in full
        local tip = self.lockTip
        if self.label:IsShown() and self.label:IsTruncated() then
            tip = "|cffffffff" .. self.label:GetText() .. "|r" .. (tip and "\n" .. tip or "")
        end
        if tip then EUI.ShowWidgetTooltip(self, tip) end
    end)
    b:SetScript("OnLeave", function(self)
        self.hl:SetColorTexture(1, 1, 1, 0)
        if EUI.HideWidgetTooltip then EUI.HideWidgetTooltip() end
    end)
    -- an item on the cursor goes in the row's category (a group's: its first
    -- member that's on), as on the bag sidebar
    local function TakeDrop(self)
        local kind, id = GetCursorInfo()
        if kind ~= "item" or not id then return end
        -- add currency: the dropped item becomes one
        if self.addDrop then
            ns.AddCustomCurrency({ id })
            ClearCursor()
            return true
        end
        if not self.menuKey then return end
        local CM = _G.EUI_CategoryManager
        local target
        if self.menuGroup then
            target = CM:FirstOnMember(self.menuGroup, BP().bagDisabledCategories)
        else
            for i, c in ipairs(CM:GetCategories()) do
                if c._defaultName == self.menuKey then target = i; break end
            end
        end
        if not (target and CM:CanAssignToCategory(target)) then return end
        CM:AssignItem(id, CM:GetCategories()[target]._defaultName)
        ClearCursor()
        if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
        ns.RefreshOpenBank()
        Paint()
        return true
    end
    b:SetScript("OnReceiveDrag", TakeDrop)
    b:SetScript("OnClick", function(self)
        if dragEndAt == GetTime() or TakeDrop(self) then return end
        -- a row with settings: its box toggles, the rest of it opens them
        if self.menuKey and not (self.box:IsShown() and self.box:IsMouseOver(4, -4, -4, 4)) then
            RowMenu(self)
            return
        end
        self.toggle()
        Paint()
    end)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self)
        -- a filtered list has gaps, so nothing moves while searching
        if panel.query then return end
        if menuOpen and (self.dragKey or self.catRow or self.curID) then CloseMenu(true); Paint() end
        if self.dragKey then StartDrag(self.dragKey)
        elseif self.catRow then StartCatDrag(self.catRow)
        elseif self.curID then StartCurDrag(self.curID, self.curHead) end
    end)
    b:SetScript("OnDragStop", function() StopDrag(true); StopCatDrag(true); StopCurDrag(true) end)
    rows[i] = b
    return b
end

-- a row's tag ("Custom") leaves when its name needs the room
function ns.FitRowTag(row)
    local left, right = row.label:GetLeft(), row.label:GetRight()
    if left and right and row.label:GetUnboundedStringWidth() > right - left then row.amount:SetText("") end
end

-- a section: the sidebar header's label, with an arrow that opens and closes it
local function Head(i)
    if heads[i] then return heads[i] end
    local h = CreateFrame("Button", nil, panel.body)
    h:SetHeight(SEC_H)
    h.hl = h:CreateTexture(nil, "BACKGROUND", nil, 3)
    h.hl:SetAllPoints()
    h.hl:SetColorTexture(1, 1, 1, 0)
    h.label = h:CreateFontString(nil, "OVERLAY")
    SetFont(h.label, 10)
    h.label:SetPoint("LEFT", 8, 0)
    h.label:SetTextColor(0.5, 0.5, 0.5)
    h.sub = h:CreateFontString(nil, "OVERLAY")
    SetFont(h.sub, 9)
    h.sub:SetPoint("LEFT", h.label, "RIGHT", 6, 0)
    h.sub:SetTextColor(0.35, 0.35, 0.35)
    h.sub:SetJustifyH("LEFT")
    h.sub:SetWordWrap(false)
    h.arrow = h:CreateTexture(nil, "OVERLAY")
    h.arrow:SetSize(12, 12)
    h.arrow:SetPoint("RIGHT", -10, 0)
    -- a long text ends at the arrow
    h.sub:SetPoint("RIGHT", h.arrow, "LEFT", -4, 0)
    h.arrow:SetTexture(ARROW)
    h.arrow:SetAlpha(0.4)
    h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    h:SetScript("OnEnter", function(self)
        self.hl:SetColorTexture(1, 1, 1, 0.04)
        self.arrow:SetAlpha(0.8)
        if ns.CanResetSection(self.key) then
            EUI.ShowWidgetTooltip(self, EllesmereUI.L("Right-click to reset this section to default."))
        end
    end)
    h:SetScript("OnLeave", function(self)
        self.hl:SetColorTexture(1, 1, 1, 0)
        self.arrow:SetAlpha(0.4)
        EUI.HideWidgetTooltip()
    end)
    h:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if ns.CanResetSection(self.key) then ns.AskResetSection(self.key, self.label:GetText()) end
            return
        end
        local p = BP()
        if type(p.bagVisOpen) ~= "table" then p.bagVisOpen = {} end
        p.bagVisOpen[self.key] = not self.open
        Paint()
    end)
    heads[i] = h
    return h
end

local Changed  -- below

-- a label inside a section, such as a currency tab
local function Sub(i)
    if subs[i] then return subs[i] end
    local f = CreateFrame("Frame", nil, panel.body)
    f:SetHeight(20)
    f.label = f:CreateFontString(nil, "OVERLAY")
    SetFont(f.label, 10)
    f.label:SetPoint("LEFT", 12, 0)
    f.label:SetTextColor(0.7, 0.7, 0.7)
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetPoint("LEFT", f.label, "RIGHT", 6, 0)
    f.line:SetPoint("RIGHT", -10, 0)
    f.line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
    subs[i] = f
    return f
end

-- the line between sections, the sidebar's grey
local function Div(i)
    if divs[i] then return divs[i] end
    local d = panel.body:CreateTexture(nil, "ARTWORK")
    d:SetColorTexture(0.15, 0.15, 0.15, 1)
    divs[i] = d
    return d
end

-- the footer and this panel again after a toggle
function Changed()
    if EUI_Bags:IsVisible() and EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
    ns.RefreshOpenBank()
    -- the panel's own boxes (the footer's layout repaints only a search, Free Slots and Currencies)
    if panel and panel:IsVisible() then Paint() end
    -- the options page, if it's open
    if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage() end
end

-------------------------------------------------------------------------------
--  reset to default: a section header's right-click, after a confirm
-------------------------------------------------------------------------------
local RESETS = {}

-- the bag views: order and which show
function RESETS.bags(p)
    p.bagSidebarOrder, p.bagHiddenViews = nil, nil
    -- their defaults as written (Recent Items is off on WoW Forever; a nil reads as on until a reload)
    p.bagShowPinnedItems, p.bagShowRecentItems = true, EllesmereUI.IS_FOREVER ~= true
end

-- categories: order, groups, on / off and Hide in All Items as a fresh profile has
-- them (the seeded groups and order, ns.BagSeedCategories; names, icons, colors, rules
-- and custom categories stay, and so do the item orders); the open view is
-- found again by key
function RESETS.cats(p)
    local CM = _G.EUI_CategoryManager
    if not CM then return end
    CM:KeepItemOrders()
    local groupsBefore = {}
    for _, name in ipairs(CM:GetGroupNames()) do groupsBefore[name] = true end
    if type(p.bagCategoryState) ~= "table" then p.bagCategoryState = {} end
    for _, st in pairs(p.bagCategoryState) do
        if type(st) == "table" then st.groupName, st.groupNameCustom = nil, nil end
    end
    for _, uc in ipairs(type(p.bagUserCategories) == "table" and p.bagUserCategories or {}) do
        if type(uc) == "table" then uc.groupName, uc.groupNameCustom = nil, nil end
    end
    local groups, order = ns.BagSeedCategories()
    for name, g in pairs(groups) do
        local st = p.bagCategoryState[name]
        if type(st) ~= "table" then st = {}; p.bagCategoryState[name] = st end
        st.groupName, st.groupNameCustom = g.groupName, g.groupNameCustom
    end
    p.bagCategoryOrder = order
    p.bagDisabledCategories = { ["Housing"] = true, ["Quest Items"] = true }
    p.bagShowKeyring = nil
    p.bagHiddenInAllItems = nil
    CM:ForgetHiddenOnCharacters()
    EUI_Bags.InvalidateSetCategories()
    CM:ForgetGoneGroups(groupsBefore)
    if CM.SaveState then CM:SaveState() end
end

-- the coins shown and the summary's Show Coins (written as its default); Gold Tracking
-- and History is the account's, shared with Data Bars, so it stays
function RESETS.money(p)
    p.bagHideCoins = nil
    p.bagGoldCoins = EllesmereUI.IS_FOREVER and "silver" or "gold"
    ns.ApplyCoins(MONEY)
end
-- free slots, and the slot count's settings written as their defaults
function RESETS.free(p)
    p.bagFreeSlots = nil
    p.bagSlotCountFormat, p.bagSlotCountInFooter, p.bagSeparateFifthSlot = "used_total", false, false
    p.bagHideSlotCount = false
end

-- currencies: back to the ones the game tracks, in its order (custom ones stay listed, off)
function RESETS.currencies(p)
    local co = CurrencyOrder()
    if not co then return end
    wipe(co)
    for i = 1, 20 do
        local info = C_CurrencyInfo.GetBackpackCurrencyInfo and C_CurrencyInfo.GetBackpackCurrencyInfo(i)
        if not info then break end
        co[info.currencyTypesID] = i
    end
    p.bagCurrencyMenuOrder = nil
end

-- the bank's views: order and which show
function RESETS.bankviews(p)
    p.bankViewOrder, p.bankHiddenViews = nil, nil
end

function ns.CanResetSection(key) return RESETS[key] ~= nil end

function ns.AskResetSection(key, name)
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Reset to Default"),
        message = EllesmereUI.Lf("Reset the %1$s section to its default settings?", name or key),
        confirmText = "Reset",
        cancelText = "Cancel",
        profileBound = true,
        onConfirm = function()
            RESETS[key](BP())
            Changed()
        end,
    })
end

-------------------------------------------------------------------------------
--  top bar icons and the slot count
-------------------------------------------------------------------------------
-- the slot count's forms (bagSlotCountFormat), Used / Total unless set
local SLOT_COUNT_FORMATS = {
    { "used_total", "Used / Total" }, { "free_total", "Free / Total" }, { "free", "Free" },
}
local function SlotCountFormat()
    local v = BP().bagSlotCountFormat
    return (v == "free_total" or v == "free") and v or "used_total"
end

-- Bag Top Bar Icons: on unless set false
local function SetTopIcon(key, v)
    local p = BP()
    p[key] = v and true or false
    if not EUI_Bags.SyncHeaderIcons then return end
    if key == "bagShowJunkIcon" or key == "bagShowProtectIcon" then
        -- the junk category exists only while the junk marker is on, and a
        -- protected grey leaves it only while protected items is on
        EUI_Bags.InvalidateSetCategories()
        EUI_Bags:SyncHeaderIcons()
        EUI_Bags:RefreshInventory()
        local bank = _G.EUI_BankFrame
        if bank then bank:RefreshBank() end
        _G.EUI_CategoryManager:OnJunkChanged()
    else
        EUI_Bags:SyncHeaderIcons()
    end
    if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage() end
end

function ns.TopBarRows()
    local p = BP()
    local list = {
        { "bagShowBagsIcon", EllesmereUI.L("Bags Icon"), "bag-main", true,
          EllesmereUI.L("Opens the window of your equipped bags.") },
        { "bagShowJunkIcon", EllesmereUI.L("Junk Icon"), "Interface\\AddOns\\EllesmereUIBags\\Media\\gold.png", false,
          EllesmereUI.L("The Junk Marker: a coin to mark junk, a Junk category, and Sell Junk at merchants.") },
        { "bagShowProtectIcon", EllesmereUI.L("Protected Items"), ns.PROTECT_ICON, false,
          EllesmereUI.L("Protects items from being sold, destroyed, traded or mailed by mistake.") },
        { "bagShowQuickIcon", EllesmereUI.L("Quick Actions Icon"), "cursor_cast_64", true,
          EllesmereUI.L("Dims every item but the ones a spell you know works on. A click casts it.") },
        { "bagShowSortIcon", EllesmereUI.L("Sort Icon"), "Interface\\AddOns\\EllesmereUIBags\\Media\\clean-up.png", false,
          EllesmereUI.L("Sorts your bags.") },
        { "bagShowSortLockIcon", EllesmereUI.L("Lock Item Positions"), "Interface\\AddOns\\EllesmereUIBags\\Media\\sort-lock.png", false,
          EllesmereUI.L("Keeps chosen items in their bag slots when you sort: click them in its mode, or Shift + middle-click them.") },
    }
    if EllesmereUI.IS_FOREVER then
        list[#list + 1] = { "bagShowKeyringIcon", EllesmereUI.L("Keyring Icon"), "Interface\\Icons\\INV_Misc_Key_14", false,
            EllesmereUI.L("Opens your keyring above the icon.") }
    end
    local rows = {}
    for _, e in ipairs(list) do
        local key = e[1]
        -- protect, quick actions, lock item positions and the keyring are off unless set; the rest on unless set off
        local on
        if key == "bagShowProtectIcon" or key == "bagShowQuickIcon" or key == "bagShowKeyringIcon"
           or key == "bagShowSortLockIcon" then on = p[key] == true else on = p[key] ~= false end
        -- the media icons are drawn whole, not cropped like item icons
        rows[#rows + 1] = { label = e[2], icon = e[3], atlas = e[4], on = on, tip = e[5], whole = e[3]:find("Media") ~= nil,
            key = key == "bagShowSortIcon" and "topbar:sort" or nil,
            toggle = function() SetTopIcon(key, not on) end }
    end
    return rows
end

-- Hide Empty (on unless set false)
function ns.ToggleHideEmpty()
    local p = BP()
    p.bagHideEmptyCategories = p.bagHideEmptyCategories == false
    Refresh()
end

-- Hide 'Add Category' Tab (off unless set true)
function ns.ToggleHideAddCategory()
    local p = BP()
    p.bagHideAddCategory = p.bagHideAddCategory ~= true
    Refresh()
end

-- Sort to Bottom: MultiBag and the bank sort through Blizzard, whose fill
-- direction is a real game setting shared with their Clean Up button; the
-- player's own value is kept on the way in and put back on the way out
local function SetSortToBottom(v)
    local p = BP()
    if v == (p.bagSortToBottom == true) then return end
    if C_Container.SetSortBagsRightToLeft and C_Container.GetSortBagsRightToLeft then
        if v then
            p.bagSortBlizzRTLWas = C_Container.GetSortBagsRightToLeft() and true or false
            C_Container.SetSortBagsRightToLeft(false)
        elseif p.bagSortBlizzRTLWas ~= nil then
            C_Container.SetSortBagsRightToLeft(p.bagSortBlizzRTLWas)
            p.bagSortBlizzRTLWas = nil
        end
    end
    p.bagSortToBottom = v
end

function ns.PanelRowMenu(root, key)
    local p = BP()
    if key == "topbar:sort" then
        local e = root:CreateCheckbox(EllesmereUI.L("Sort to Bottom"), function() return p.bagSortToBottom == true end,
            function() SetSortToBottom(p.bagSortToBottom ~= true) end)
        e.tip = EllesmereUI.L("Packs items into the last slots, leaving empty ones on top. Not for category views.")
    elseif key == "money:goldtrack" then
        -- the gold summary's coins and, on WoW Forever, whose characters it lists
        local GL = EllesmereUI.GetGoldLedger()
        local function Sub(text)
            local e = root:CreateButton(text)
            e.off, e.offTip = not GL.IsTracking(), EllesmereUI.DisabledTooltip("Gold Tracking and History")
            return e
        end
        local function Is(v) return p.bagGoldCoins == v end
        local function Set(v) p.bagGoldCoins = v end
        local coins = Sub(EllesmereUI.L("Show Coins"))
        coins:CreateRadio(EllesmereUI.L("Only Gold"), Is, Set, "gold")
        coins:CreateRadio(EllesmereUI.L("Gold and Silver"), Is, Set, "silver")
        coins:CreateRadio(EllesmereUI.L("Gold, Silver and Copper"), Is, Set, "copper")
        if EllesmereUI.IS_FOREVER then
            local function IsMode(v) return GL.FactionMode() == v end
            local factions = Sub(EllesmereUI.L("Factions"))
            factions:CreateRadio(EllesmereUI.L("My Faction"), IsMode, GL.SetFactionMode, "faction")
            factions:CreateRadio(EllesmereUI.L("All Factions"), IsMode, GL.SetFactionMode, "all")
        end
    elseif key == "free:count" then
        -- the bags' slot count: its form, where it shows, and WoW Forever's fifth bag apart
        local function Is(v) return SlotCountFormat() == v end
        local function Set(v) p.bagSlotCountFormat = v; Refresh() end
        for _, f in ipairs(SLOT_COUNT_FORMATS) do root:CreateRadio(EllesmereUI.L(f[2]), Is, Set, f[1]) end
        root:CreateDivider()
        Switch(root, EllesmereUI.L("Show in Footer"), function() return p.bagSlotCountInFooter == true end,
            function(v) p.bagSlotCountInFooter = v and true or false end,
            EllesmereUI.L("Moves the slot count to the bottom-left of the gold bar, including separate reagent or fifth bag counts."))
        if EllesmereUI.IS_FOREVER then
            Switch(root, EllesmereUI.L("Separate 5th Bag Slot Counter"), function() return p.bagSeparateFifthSlot == true end,
                function(v) p.bagSeparateFifthSlot = v and true or false end,
                EllesmereUI.L("Counts the fifth bag apart from your other bags."))
        end
    end
end

local function ToggleCoin(k)
    local p = BP()
    if type(p.bagHideCoins) ~= "table" then p.bagHideCoins = {} end
    p.bagHideCoins[k] = not p.bagHideCoins[k] or nil
    if AnyHidden() then Hook() end
    ns.ApplyCoins(MONEY)
    Changed()
end

-- the gold ledger's account-wide switch, by Data Bars' name for it; its menu: PanelRowMenu.
-- On ns for the panel's build, as below
function ns.GoldTrackingRow()
    local GL = EllesmereUI.GetGoldLedger()
    return GL.IsTracking(), function() GL.SetTracking(not GL.IsTracking()); Changed() end
end

-- the slot count in the bag window's top bar or footer (bagHideSlotCount). On ns:
-- the panel's build is at Lua 5.1's 60-upvalue limit, and ns is already one of them.
function ns.ToggleSlotCount()
    local p = BP()
    p.bagHideSlotCount = p.bagHideSlotCount ~= true
    Refresh()
end

-- a bag type's free slots in the footer (bagFreeSlots, by type key)
local function ToggleFree(key)
    local p = BP()
    if type(p.bagFreeSlots) ~= "table" then p.bagFreeSlots = {} end
    p.bagFreeSlots[key] = not p.bagFreeSlots[key] or nil
    if next(p.bagFreeSlots) == nil then p.bagFreeSlots = nil end
    Changed()
end

-- the footer's per character currency list: new ones go last
local function ToggleCurrency(id)
    local co = CurrencyOrder()
    if not co then return end
    if co[id] then
        co[id] = nil
    else
        local top = 0
        for _, o in pairs(co) do if type(o) == "number" and o > top then top = o end end
        co[id] = top + 1
    end
    Changed()
end

-- custom currencies: items (bagCustomCurrencies, item ids), kept in the
-- order table as negative ids
function ns.AskCustomCurrency()
    AskItemIDs(EllesmereUI.L("Add Currency"), ns.AddCustomCurrency)
end

-- adds items as custom currencies, shown in the footer
function ns.AddCustomCurrency(items)
    local p = BP()
    p.bagCustomCurrencies = type(p.bagCustomCurrencies) == "table" and p.bagCustomCurrencies or {}
    local list = p.bagCustomCurrencies
    local co = CurrencyOrder()
    for _, item in ipairs(items) do
        if not tContains(list, item) then list[#list + 1] = item end
        -- turned on in place (ToggleCurrency refreshes per call: one refresh for the whole paste)
        if co and not co[-item] then
            local top = 0
            for _, o in pairs(co) do if type(o) == "number" and o > top then top = o end end
            co[-item] = top + 1
        end
    end
    Changed()
end

function ns.RemoveCustomCurrency(item)
    local list = BP().bagCustomCurrencies
    if type(list) == "table" then tDeleteItem(list, item) end
    local co = CurrencyOrder()
    if co then co[-item] = nil end
    local mo = BP().bagCurrencyMenuOrder
    if type(mo) == "table" then mo[-item] = nil end
    Changed()
end

local COIN_ICONS = { gold = "Interface\\MoneyFrame\\UI-GoldIcon", silver = "Interface\\MoneyFrame\\UI-SilverIcon",
    copper = "Interface\\MoneyFrame\\UI-CopperIcon" }

-- the currencies to list: the season's, every one in the currency tab and any
-- other enabled one (retired ones too, so they can be turned off here), under
-- their currency tab headers in the tab's order
local function CurrencyList()
    -- the header scan expands and folds the currency list back: once per panel
    -- show, and only once the currencies are listed (an open section or a search)
    if tabsDue then
        tabsDue = false
        tabAt, tabOrder = TabHeaders()
    end
    local co = CurrencyOrder() or {}
    local vo = type(BP().bagCurrencyMenuOrder) == "table" and BP().bagCurrencyMenuOrder or {}
    local seen, list = {}, {}
    local function Add(id)
        if seen[id] then return end
        local info = Info(id)
        if not info then return end
        seen[id] = true
        local t = tabAt[id]
        local head = id < 0 and EllesmereUI.L("Custom") or (t and t.head) or EllesmereUI.L("Other")
        list[#list + 1] = { id = id, info = info, head = head,
            hpos = t and tabOrder[t.head] or math.huge, pos = t and t.pos or id,
            rank = vo[id] or math.huge }
    end
    for _, id in ipairs(CURRENCIES) do Add(id) end
    for id in pairs(tabAt) do Add(id) end
    -- custom ones stay listed while off, until removed
    local custom = BP().bagCustomCurrencies
    if type(custom) == "table" then
        for _, item in ipairs(custom) do Add(-item) end
    end
    for id, o in pairs(co) do
        if type(id) == "number" and type(o) == "number" then Add(id) end
    end
    table.sort(list, function(a, b)
        if a.hpos ~= b.hpos then return a.hpos < b.hpos end
        -- Custom and Other share hpos, and ranks count per header: Custom goes first
        if (a.id < 0) ~= (b.id < 0) then return a.id < 0 end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.pos < b.pos
    end)
    return list
end

-------------------------------------------------------------------------------
--  dragging a currency row: only within its header. the drop saves the
--  header's order (bagCurrencyMenuOrder, { [id] = rank }) and hands the
--  header's shown currencies their footer spots in that order
-------------------------------------------------------------------------------
local function CurStep()
    MoveGhost()
    local to = DropIndex(udrag, curSlots and curSlots[udrag.head])
    if to ~= udrag.to then
        udrag.to = to
        Paint()
    end
end

StartCurDrag = function(id, head)
    if Dragging() then return end
    local keys, from, name, icon = {}, nil, nil, nil
    for _, c in ipairs(CurrencyList()) do
        if c.head == head then
            keys[#keys + 1] = c.id
            if c.id == id then from, name, icon = #keys, c.info.name, c.info.iconFileID end
        end
    end
    if not from then return end
    udrag = { key = id, head = head, from = from, to = from, keys = keys }
    ShowGhost(icon, false, name)
    panel:SetScript("OnUpdate", CurStep)
    Paint()
end

StopCurDrag = function(drop)
    if not udrag then return end
    local ids, d = DragOrder(udrag), udrag
    udrag = nil
    panel:SetScript("OnUpdate", nil)
    HideDragMarks()
    dragEndAt = GetTime()
    if drop and d.to ~= d.from then
        local p = BP()
        if type(p.bagCurrencyMenuOrder) ~= "table" then p.bagCurrencyMenuOrder = {} end
        for i, id in ipairs(ids) do p.bagCurrencyMenuOrder[id] = i end
        -- the shown ones swap their footer spots among themselves
        local co = CurrencyOrder()
        if co then
            local spots = {}
            for _, id in ipairs(ids) do
                if type(co[id]) == "number" then spots[#spots + 1] = co[id] end
            end
            table.sort(spots)
            local n = 0
            for _, id in ipairs(ids) do
                if type(co[id]) == "number" then n = n + 1; co[id] = spots[n] end
            end
        end
        Changed()  -- repaints the panel
        return
    end
    Paint()
end

-- Click to Edit Anything's link into the panel (ns.ShowCustomizationSection):
-- the section it opened (a key of Paint's Section calls) and the row in it
-- (a label, or a currency's id), outlined as the options page outlines a
-- linked setting until the panel closes or the next link. Rows are pooled, so
-- every paint finds the outline's place again by those keys.
local focus = {}
local focusHL
local function PlaceFocus()
    local f = focusHL
    if not (f and focus.key) then return end
    local hi, head
    for i = 1, #heads do
        local h = heads[i]
        if h:IsShown() and h.key == focus.key then hi, head = i, h; break end
    end
    if not head then f:Hide(); return end
    local nextHead = heads[hi + 1]
    if nextHead and not nextHead:IsShown() then nextHead = nil end
    local row, want = nil, focus.row
    if want ~= nil then
        local wantL = type(want) == "string" and EllesmereUI.L(want) or nil
        local top, stop = head:GetTop(), nextHead and nextHead:GetTop()
        for i = 1, #rows do
            local r = rows[i]
            local rt = r:IsShown() and r:GetTop()
            if rt and top and rt < top and (not stop or rt > stop) then
                local text = r.label:GetText()
                if (type(want) == "number" and r.curID == want) or (wantL and (text == wantL or text == want)) then
                    row = r
                    break
                end
            end
        end
    end
    f:ClearAllPoints()
    if row then
        f:SetPoint("TOPLEFT", row, "TOPLEFT", 2, 0)
        f:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 0)
    else
        f:SetPoint("TOPLEFT", head, "TOPLEFT", 2, 0)
        f:SetPoint("BOTTOMRIGHT", nextHead or panel.body, nextHead and "TOPRIGHT" or "BOTTOMRIGHT", -2, 4)
    end
    f:SetFrameLevel(panel.body:GetFrameLevel() + 20)
    f:Show()
    return row or head, row ~= nil
end

Paint = function()
    if not (panel and panel:IsVisible()) then return end
    -- the title bar matches the bags' header
    panel.header:SetHeight(EUI_Bags.Header and EUI_Bags.Header:GetHeight() or 35)
    ns.ApplyWindowBackground(panel.bg, panel.bgOverlay)
    local r, g, b = EUI.GetAccentColor()
    local altQty = ns.OfflineAltFooter and ns.OfflineAltFooter()
    local hide = BP().bagHideCoins or {}
    local opened = type(BP().bagVisOpen) == "table" and BP().bagVisOpen or {}
    -- one screen pixel at the panel's own scale, so every line is 1px
    local px = EUI.PP.perfect / panel:GetEffectiveScale()
    panel.sep:SetHeight(px)
    local co = CurrencyOrder() or {}
    local y, nRow, nHead, nSub, nDiv = 0, 0, 0, 0, 0
    local menuH = 0
    nOpt = 0
    menuBase = nil
    if menuClip then menuClip:Hide() end
    if insertLine then insertLine:Hide() end
    if groupHL then groupHL:Hide() end

    -- coin: an icon with no border to crop. atlas: icon is an atlas name.
    -- locked: can't be switched off right now (the last bag view showing)
    -- dragKey: a bags row, dragged to reorder. opt: indent, nobox (no check
    -- box), fade (the dragged row), catRow (a categories row, dragged),
    -- menuKey and menuName (the category the cog renames or re-icons; menuGroup
    -- on a group's header), lockTip (why a locked row stays on),
    -- curID and curHead (a currency row, dragged within its header), tag (its
    -- amount is a word that gives way to a long name)
    local NO_OPT = {}
    -- a full-width frame at body y yy (under the open settings: off their bottom)
    local function At(f, yy)
        f:ClearAllPoints()
        if menuBase then
            f:SetPoint("TOPLEFT", menuClip, "BOTTOMLEFT", 0, yy - menuBase)
            f:SetPoint("TOPRIGHT", menuClip, "BOTTOMRIGHT", 0, yy - menuBase)
        else
            f:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 0, yy)
            f:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", 0, yy)
        end
    end
    -- the open settings under their row, as far open as the slide is
    local function PutMenu(row)
        if not menuClip then
            menuClip = CreateFrame("Frame", nil, panel.body)
            menuClip:SetClipsChildren(true)
            local bg = menuClip:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0, 0, 0, 0.25)
        end
        local root = NewRec()
        FillMenu(root, row)
        local my = 0
        local function Add(parent, depth)
            for _, e in ipairs(parent:Tidy()) do
                if e.divider then
                    my = e:PutLine(menuClip, depth, my)
                else
                    nOpt = nOpt + 1
                    local o = OptRow(nOpt)
                    o.entry = e
                    o:ClearAllPoints()
                    o:SetPoint("TOPLEFT", menuClip, "TOPLEFT", 0, my)
                    o:SetPoint("TOPRIGHT", menuClip, "TOPRIGHT", 0, my)
                    o.label:SetPoint("LEFT", 34 + depth * 12, 0)
                    o.label:SetText(e.text)
                    local del = e.text == EllesmereUI.L("Delete")
                    o.label:SetTextColor(del and 1 or 0.85, del and 0.35 or 0.85, del and 0.35 or 0.85, e.off and 0.35 or e.note and 0.6 or 1)
                    local nested = e:Nested()
                    o.arrow:SetShown(nested)
                    o.arrow:SetAlpha(e.off and 0.15 or 0.4)
                    o.x:SetShown(e.remove ~= nil)
                    o.x:SetPoint("RIGHT", nested and -28 or -13, 0)
                    o.label:SetPoint("RIGHT", (nested and e.remove) and -42 or -30, 0)
                    local open = nested and not e.off and subOpen[e.openKey or e.text]
                    o.arrow:SetRotation(open and math.pi / 2 or math.pi)
                    if e.set then
                        local on = e.isSel and e.isSel(e.data)
                        if on then o.mark:SetColorTexture(r, g, b, 1) else o.mark:SetColorTexture(1, 1, 1, 0.15) end
                        o.mark:Show()
                    else
                        o.mark:Hide()
                    end
                    o.hl:SetColorTexture(1, 1, 1, o:IsMouseOver() and not (e.off or e.note) and 0.06 or 0)
                    o:Show()
                    my = my - OPT_H
                    if open then Add(e, depth + 1) end
                end
            end
        end
        root:StartLines()
        Add(root, 0)
        root:EndLines()
        menuFull = -my + 4
        local h = MenuHeight()
        At(menuClip, y + 2)
        menuClip:SetHeight(math.max(h, 1))
        menuClip:SetShown(h > 0)
        menuBase = y + 2 - math.max(h, 1)
        y = y - h
        menuH = h
    end
    local function Put(text, icon, on, amount, toggle, coin, atlas, locked, dragKey, opt)
        opt = opt or NO_OPT
        if panel.query and not opt.keep and not panel.match(text) then return end
        nRow = nRow + 1
        local row = Row(nRow)
        row.icon:SetPoint("LEFT", 12 + (opt.indent or 0), 0)
        row.box:SetShown(not opt.nobox)
        -- the box and its fill gap in whole screen pixels at the panel's scale, so every
        -- box draws the same border and gap (14 and 2 at a fractional scale rounded per row)
        if row.boxPx ~= px then
            row.boxPx = px
            local n = math.floor(14 / px + 0.5)
            local k = math.max(1, math.floor(2 / px + 0.5))
            row.box:SetSize(n * px, n * px)
            row.check:SetPoint("TOPLEFT", k * px, -k * px)
            row.check:SetPoint("BOTTOMRIGHT", -k * px, k * px)
        end
        row.catRow = opt.catRow
        row.menuKey, row.menuName, row.menuGroup = opt.menuKey, opt.menuName, opt.menuGroup
        row.lockTip = (locked and opt.lockTip) or opt.tip
        row.addDrop = opt.addDrop
        local menu = opt.menuKey ~= nil
        row.dots:SetShown(menu)
        row.amount:SetPoint("RIGHT", menu and row.dots or row.box, "LEFT", menu and -2 or -8, 0)
        local typing = menu and editing == opt.menuKey
        row.label:SetShown(not typing)
        row.edit:SetShown(typing)
        row.cancel:SetShown(typing)
        At(row, y)
        -- retail icon ids swap for the client's own (forever has no midnight icons)
        if atlas then row.icon:SetAtlas(icon) else row.icon:SetTexture(EllesmereUI.ClientIcon(icon)) end
        if coin or atlas then row.icon:SetTexCoord(0, 1, 0, 1) else row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        row.label:SetText(text)
        local cr, cg, cb = ns.CategoryColor(opt.menuKey)
        row.label:SetTextColor(cr or 1, cg or 1, cb or 1, on and 1 or 0.6)
        row.amount:SetText(amount or "")
        if opt.tag then ns.FitRowTag(row) end
        row.check:SetColorTexture(r, g, b, locked and 0.4 or 1)
        row.check:SetShown(on)
        row.toggle = toggle
        row.dragKey = dragKey
        row.curID, row.curHead = opt.curID, opt.curHead
        row:SetAlpha(opt.fade and 0.3 or 1)
        -- a setting this character can't use: still changeable, its box dimmed
        row.box:SetAlpha(opt.dim and 0.35 or 1)
        row.icon:SetDesaturated(opt.dim == true)
        -- rows move under a still cursor, so the hover is set here too
        row.hl:SetColorTexture(1, 1, 1, (not Dragging() and row:IsMouseOver()) and 0.06 or 0)
        row:Show()
        y = y - ROW_STEP
        local mine = menu and menuOpen == opt.menuKey
        row.cog:SetAlpha((mine or (row.dots:IsMouseOver() and not Dragging())) and 0.8 or 0.3)
        if mine then PutMenu(row) end
    end
    -- while searching: a section that showed no rows is taken back
    local mark
    -- a line under the last row, icon to box, unless the search hid it (was: nRow before the Put)
    local function LineUnder(was)
        if nRow <= was then return end
        nDiv = nDiv + 1
        local d, row = Div(nDiv), rows[nRow]
        d:SetHeight(px)
        d:ClearAllPoints()
        d:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 12, -3)
        d:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", -10, -3)
        d:Show()
        y = y - 5
    end

    local function Unwind()
        if mark and nRow == mark.nRow then
            y, nHead, nDiv, nSub = mark.y, mark.nHead, mark.nDiv, mark.nSub
        end
        mark = nil
    end
    -- a section header; true while it's open (always, while searching)
    local function Section(key, text, sub)
        if panel.query then
            Unwind()
            mark = { y = y, nHead = nHead, nDiv = nDiv, nSub = nSub, nRow = nRow }
        end
        if nHead > 0 then
            nDiv = nDiv + 1
            local d = Div(nDiv)
            d:SetHeight(px)
            At(d, y - 3)
            d:Show()
            y = y - 6
        end
        nHead = nHead + 1
        local h = Head(nHead)
        h.key = key
        At(h, y)
        h.label:SetText(text)
        h.sub:SetText(sub or "")
        local open = opened[key]
        if open == nil then open = key == "money" end
        if panel.query then open = true end
        h.open = open
        -- down while open, right while closed
        h.arrow:SetRotation(open and math.pi / 2 or math.pi)
        h:Show()
        y = y - SEC_H
        return open
    end

    bagSlots = nil
    if ns.ViewToggles and Section("bags", EllesmereUI.L("Bags"), EllesmereUI.L("Drag to Move")) then
        local byKey, keys = {}, {}
        for i, t in ipairs(ns.ViewToggles()) do
            byKey[t.key], keys[i] = t, t.key
        end
        bagSlots = { top = -y, h = {}, at = {} }
        for _, k in ipairs(keys) do
            local t = byKey[k]
            local start = y
            Put(t.label, t.icon, t.on, nil, t.toggle, nil, t.atlas, not t.enabled, k,
                { fade = drag and drag.key == k, menuKey = t.catKey or (k == "all" and "view:all" or nil), menuName = t.label,
                  lockTip = EllesmereUI.L("One of All Items, OneBag and MultiBag always stays shown.") })
            bagSlots.h[k], bagSlots.at[k] = start - y, -start
        end
        -- the line in the gap it would land in (none where it is now)
        if drag and not drag.bank and drag.to ~= drag.from then
            local others = {}
            for _, k in ipairs(keys) do
                if k ~= drag.key then others[#others + 1] = k end
            end
            local before, lastKey = others[drag.to], keys[#keys]
            local at = before and bagSlots.at[before] or (bagSlots.at[lastKey] + bagSlots.h[lastKey])
            local line = InsertLine()
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 4, -at + 1)
            line:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", -4, -at + 1)
            line:Show()
        end
    elseif drag and not drag.bank then
        -- the section closed under the drag
        drag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    -- the bank's view rows: which show and their order
    bankSlots = nil
    if ns.BankViewToggles and Section("bankviews", EllesmereUI.L("Bank Views"), EllesmereUI.L("Drag to Move")) then
        local byKey, keys = {}, {}
        for i, t in ipairs(ns.BankViewToggles()) do
            byKey[t.key], keys[i] = t, t.key
        end
        bankSlots = { top = -y, h = {}, at = {} }
        for _, k in ipairs(keys) do
            local t = byKey[k]
            local start = y
            Put(t.label, t.icon, t.on, nil, t.toggle, nil, nil, not t.enabled, k,
                { fade = drag and drag.key == k, menuName = t.label,
                  lockTip = EllesmereUI.L("One of each bank's views always stays shown.") })
            bankSlots.h[k], bankSlots.at[k] = start - y, -start
        end
        if drag and drag.bank and drag.to ~= drag.from then
            local others = {}
            for _, k in ipairs(keys) do
                if k ~= drag.key then others[#others + 1] = k end
            end
            local before, lastKey = others[drag.to], keys[#keys]
            local at = before and bankSlots.at[before] or (bankSlots.at[lastKey] + bankSlots.h[lastKey])
            local line = InsertLine()
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 4, -at + 1)
            line:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", -4, -at + 1)
            line:Show()
        end
    elseif drag and drag.bank then
        drag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    -- the header's icons (Bag Top Bar Icons); sort's menu has sort to bottom
    if ns.TopBarRows and Section("topbar", EllesmereUI.L("Top Bar Icons")) then
        for _, t in ipairs(ns.TopBarRows()) do
            Put(t.label, t.icon, t.on, nil, t.toggle, t.whole, t.atlas, false, nil, { menuKey = t.key, menuName = t.label, tip = t.tip })
        end
    end

    -- the offline bank's row in the bags sidebar
    if ns.BankRowShown and ns.Offline and ns.Offline.Enabled() and Section("bank", EllesmereUI.L("Bank")) then
        Put(EllesmereUI.L("Bank"), 133784, ns.BankRowShown(), nil, ns.ToggleBankRow)
    end

    catSlots, panel.addRow = nil, nil
    local catList, parked = CategoryRows()
    if Section("cats", EllesmereUI.L("Categories"), EllesmereUI.L("Drag to Move")) then
        local CM = _G.EUI_CategoryManager
        local dc = BP().bagDisabledCategories
        local d = cdrag and cdrag.drop
        local src = cdrag and cdrag.src
        local function noop() end
        catSlots = {}
        -- the switch every category's show / hide when empty overrides
        local was = nRow
        Put(EllesmereUI.L("Hide Empty"), 133633, BP().bagHideEmptyCategories ~= false, nil,
            ns.ToggleHideEmpty, nil, nil, false, nil,
            { tip = EllesmereUI.L("Takes empty categories out of the sidebar. A category's own Show When Empty or Hide When Empty wins.") })
        -- the sidebar's Add Category tab, with the tab's own icon
        Put(EllesmereUI.L("Hide 'Add Category' Tab"), 134400, BP().bagHideAddCategory == true, nil,
            ns.ToggleHideAddCategory)
        LineUnder(was)
        local list = catList
        -- searching: a group shows with any member that matches, all its members when its name does
        local show
        if panel.query then
            show = {}
            local hit = {}
            for _, row in ipairs(list) do
                if row.header and panel.match(CM:GroupDisplayName(row.group)) then hit[row.group] = true end
            end
            for i, row in ipairs(list) do
                if not row.header and (panel.match(row.cat.name) or (row.group and hit[row.group])) then
                    show[i] = true
                    if row.group then hit[row.group] = true end
                end
            end
            for i, row in ipairs(list) do
                if row.header and hit[row.group] then show[i] = true end
            end
        end
        for i, row in ipairs(list) do
            if not show or show[i] then
                local start = y
                local c = row.cat
                -- the dragged row fades, and a dragged group's members with it
                local fade = src and (SameRow(src, row) or (src.header and row.group == src.group))
                if row.header then
                    local gname = CM:GroupDisplayName(row.group)
                    local icon, isAtlas = CM:GroupIcon(row.group, c)
                    Put(gname, icon or 134400, true, nil, noop, nil, isAtlas, false, nil,
                        { keep = true, nobox = true, fade = fade, catRow = row, menuKey = "group:" .. row.group,
                          menuName = gname, menuGroup = row.group })
                else
                    -- one that always stays on has no box: its row's hover says why
                    local can = CM:CanDisableCategory(c) or c.isKeyring
                    local key = c._defaultName
                    local indent = row.member and INDENT or 0
                    -- the user's own are tagged; every row's hover names its kind (a
                    -- white title), then what that means for it
                    local mine = c.isUserCreated
                    local tip = "|cffffffff" .. (mine and EllesmereUI.L("Custom Category")
                        or EllesmereUI.L("Built-in Category")) .. "|r\n"
                    if mine then
                        tip = tip .. EllesmereUI.L("Set what goes here in its Rules. Delete removes it for good.") .. "\n" .. ns.OffText(c)
                    elseif not can then
                        tip = tip .. LockReason(c)
                    elseif CM:CanDisableCategory(c) then
                        tip = tip .. EllesmereUI.L("Items are sorted here automatically. Delete only turns it off.") .. "\n" .. ns.OffText(c)
                    else
                        tip = tip .. EllesmereUI.L("Items are sorted here automatically.")
                    end
                    Put(c.name, c.icon or 134400, not CM:IsCategoryOff(c, dc), mine and EllesmereUI.L("Custom") or nil,
                        can and function() ToggleCategory(key) end or noop, nil, c.isAtlas, not can,
                        nil, { keep = true, indent = indent, fade = fade, catRow = row, menuKey = key, menuName = c.name,
                               nobox = not can, tip = tip, lockTip = tip, tag = mine })
                end
                catSlots[#catSlots + 1] = { r = row, top = -start, h = start - y, frame = rows[nRow] }
            end
        end
        -- the line in the gap it would move to, or the highlight on the row it would group with
        if d and d.mode == "group" then
            for _, s in ipairs(catSlots) do
                if SameRow(s.r, d.r) then
                    local hl = GroupHL()
                    hl:ClearAllPoints()
                    hl:SetPoint("TOPLEFT", s.frame, "TOPLEFT", 2, 0)
                    hl:SetPoint("BOTTOMRIGHT", s.frame, "BOTTOMRIGHT", -2, 0)
                    hl:Show()
                end
            end
        elseif d and catSlots[1] then
            local s, last = catSlots[d.k], catSlots[#catSlots]
            local at = s and s.top or (last.top + last.h)
            local line = InsertLine()
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 4 + (d.group and INDENT or 0), -at + 1)
            line:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", -4, -at + 1)
            line:Show()
        end
        -- the sidebar's Add Category: the same popup, beside this row
        if not panel.query then
            Put(EllesmereUI.L("Add Category"), "Interface\\PaperDollInfoFrame\\Character-Plus", false, nil,
                ns.TogglePanelNewCategory, true, nil, false, nil, { nobox = true })
            panel.addRow = rows[nRow]
            Put(EllesmereUI.L("Import Category"), "Interface\\PaperDollInfoFrame\\Character-Plus", false, nil,
                ns.AskImportCategory, true, nil, false, nil, { nobox = true,
                    tip = EllesmereUI.L("Adds a category from the text of another player's Share...") })
        end
    elseif cdrag then
        cdrag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    -- the categories turned off: out of the list above, back with a click (a
    -- grouped one names its group); the built-in ones, then the user's own, each
    -- under its label when it has any
    if parked[1] and Section("offcats", EllesmereUI.L("Turned Off Categories"), EllesmereUI.L("Check to Restore")) then
        local CM = _G.EUI_CategoryManager
        for _, mine in ipairs({ false, true }) do
            local labeled = false
            for _, c in ipairs(parked) do
                if (c.isUserCreated == true) == mine and (not panel.query or panel.match(c.name)) then
                    if not labeled then
                        labeled = true
                        nSub = nSub + 1
                        local f = Sub(nSub)
                        f.line:SetHeight(px)
                        At(f, y - 2)
                        f.label:SetText(mine and EllesmereUI.L("Custom Categories") or EllesmereUI.L("Built-in Categories"))
                        f:Show()
                        y = y - 22
                    end
                    local key = c._defaultName
                    Put(c.name, c.icon or 134400, false, c.groupName and CM:GroupDisplayName(c.groupName) or nil,
                        function() ToggleCategory(key) end, nil, c.isAtlas, false, nil, { menuKey = key, menuName = c.name })
                end
            end
        end
    end

    if Section("money", EllesmereUI.L("Money")) then
        Put(EllesmereUI.L("Gold"), COIN_ICONS.gold, not hide.gold, nil, function() ToggleCoin("gold") end, true)
        Put(EllesmereUI.L("Silver"), COIN_ICONS.silver, not hide.silver, nil, function() ToggleCoin("silver") end, true)
        Put(EllesmereUI.L("Copper"), COIN_ICONS.copper, not hide.copper, nil, function() ToggleCoin("copper") end, true)
        local on, toggle = ns.GoldTrackingRow()
        local name = EllesmereUI.L("Gold Tracking and History")
        Put(name, 133784, on, nil, toggle, nil, nil, false, nil, { menuKey = "money:goldtrack", menuName = name,
            tip = EllesmereUI.L("Shows gold from all your characters on hover.") })
    end

    -- the bags' slot count (its box shows or hides it; its menu sets the form), then
    -- the bag types equipped now, each with its free / total slots
    if ns.FreeSlotTypes and Section("free", EllesmereUI.L("Free Slots")) then
        local was = nRow
        local fmt = SlotCountFormat()
        for _, f in ipairs(SLOT_COUNT_FORMATS) do
            if f[1] == fmt then fmt = EllesmereUI.L(f[2]) end
        end
        Put(EllesmereUI.L("Slot Count"), "bag-main", BP().bagHideSlotCount ~= true, fmt, ns.ToggleSlotCount, nil, true, false, nil,
            { menuKey = "free:count", menuName = EllesmereUI.L("Slot Count Format") })
        LineUnder(was)
        local shown = BP().bagFreeSlots or NO_OPT
        for _, t in ipairs(ns.FreeSlotTypes()) do
            Put(t.label, t.icon, shown[t.key] == true, t.free .. " / " .. t.total, function() ToggleFree(t.key) end)
        end
    end

    curSlots = nil
    if Section("currencies", EllesmereUI.L("Currencies"), EllesmereUI.L("Drag to Move")) then
        local last
        curSlots = {}
        for _, c in ipairs(CurrencyList()) do
            if not panel.query or panel.match(c.info.name) then
                if c.head ~= last then
                    last = c.head
                    nSub = nSub + 1
                    local f = Sub(nSub)
                    f.line:SetHeight(px)
                    At(f, y - 2)
                    f.label:SetText(c.head)
                    f:Show()
                    y = y - 22
                    curSlots[c.head] = { top = -y, h = {}, at = {} }
                end
                local amount
                if altQty then amount = altQty[c.id] or "?" else amount = c.info.quantity end
                if type(amount) == "number" then amount = BreakUpLargeNumbers(amount) end
                local id = c.id
                local s, start = curSlots[c.head], y
                Put(c.info.name, c.info.iconFileID, co[id] ~= nil, amount, function() ToggleCurrency(id) end,
                    nil, nil, false, nil, { fade = udrag and udrag.key == id, curID = id, curHead = c.head,
                        menuKey = id < 0 and ("currency:" .. id) or nil, menuName = c.info.name })
                s.h[id], s.at[id], s.last = start - y, -start, id
            end
        end
        -- the line in the gap it would land in (none where it is now)
        local s = udrag and curSlots[udrag.head]
        if s and udrag.to ~= udrag.from then
            local others = {}
            for _, k in ipairs(udrag.keys) do
                if k ~= udrag.key then others[#others + 1] = k end
            end
            local before = others[udrag.to]
            local at = before and s.at[before] or (s.at[s.last] + s.h[s.last])
            local line = InsertLine()
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 4, -at + 1)
            line:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", -4, -at + 1)
            line:Show()
        end
        -- items as currencies, counted in the bags and bank
        if not panel.query then
            Put(EllesmereUI.L("Add Currency"), "Interface\\PaperDollInfoFrame\\Character-Plus", false, nil,
                ns.AskCustomCurrency, true, nil, false, nil, { nobox = true, addDrop = true,
                    tip = EllesmereUI.L("Adds an item to the footer as a currency, such as a token or a mark. You can also drop an item here.") })
        end
    elseif udrag then
        udrag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    Unwind()
    panel.none:SetShown(panel.query ~= nil and nRow == 0)
    for i = nRow + 1, #rows do rows[i]:Hide() end
    for i = nOpt + 1, #opts do opts[i]:Hide() end
    for i = nHead + 1, #heads do heads[i]:Hide() end
    for i = nSub + 1, #subs do subs[i]:Hide() end
    for i = nDiv + 1, #divs do divs[i]:Hide() end
    panel.body:SetHeight(-y + 6)
    bodyRest = -y + 6 - menuH
    panel.scroll:Clamp()
    -- through the panel: Paint is at Lua 5.1's 60 upvalues
    panel.placeFocus()
    ns.SyncPanelNewCategory()
end

-- the panel's Add Category row: the new category popup beside it, which stays
-- with the row as it moves (the frames under it are reused) and goes with it
function ns.TogglePanelNewCategory()
    ns.ToggleNewCategoryPopup(EUI_Bags, panel.addRow, "panel", clip.onRight)
end
function ns.SyncPanelNewCategory()
    local popup = EUI_Bags._newCatPopup
    if not (popup and popup:IsShown() and popup._key == "panel") then return end
    if panel.addRow then ns.PlaceNewCategoryPopup(popup, panel.addRow, clip.onRight) else popup:Hide() end
end

-------------------------------------------------------------------------------
--  slide: how far the panel is tucked behind the bags inside the clip frame,
--  0 = out, W + OUT = behind them. the OnUpdate only runs while it moves, and
--  only with relaxed animations' windows on; off, it lands at once
-------------------------------------------------------------------------------
local slideFrom, slideTo, slideT, slideTime = 0, 0, 0, SLIDE
-- nothing half done goes on: a name being typed, an open cog, a dragged row
function ns.EndPanelEdits()
    editing = nil
    CloseMenu(true)
    for _, row in ipairs(rows) do row.edit:ClearFocus() end
    StopDrag(false)
    StopCatDrag(false)
    StopCurDrag(false)
end
local function Place(x)
    x = EUI.PP.Snap(x)  -- whole pixels, or the text shakes as it moves
    panel:ClearAllPoints()
    if clip.onRight then
        panel:SetPoint("TOPRIGHT", clip, "TOPRIGHT", -x, 0)
        panel:SetPoint("BOTTOMRIGHT", clip, "BOTTOMRIGHT", -x, 0)
    else
        panel:SetPoint("TOPLEFT", clip, "TOPLEFT", x, 0)
        panel:SetPoint("BOTTOMLEFT", clip, "BOTTOMLEFT", x, 0)
    end
end
-- The clip frame's side: left of the bags, or right of them while the screen's
-- left has no room for the panel and their right has more. Asked as the panel
-- comes out, never while it is out
local function PickSide()
    local left, right = EUI_Bags:GetLeft(), EUI_Bags:GetRight()
    local onRight = false
    if left and right and left < W + OUT then
        local screen = UIParent:GetRight() * UIParent:GetEffectiveScale() / EUI_Bags:GetEffectiveScale()
        onRight = screen - right > left
    end
    if clip.onRight == onRight then return end
    clip.onRight = onRight
    clip:ClearAllPoints()
    if onRight then
        clip:SetPoint("TOPLEFT", EUI_Bags, "TOPRIGHT", 0, 0)
        clip:SetPoint("BOTTOMLEFT", EUI_Bags, "BOTTOMRIGHT", 0, 0)
    else
        clip:SetPoint("TOPRIGHT", EUI_Bags, "TOPLEFT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", EUI_Bags, "BOTTOMLEFT", 0, 0)
    end
end
local function SlideStep(_, elapsed)
    slideT = math.min(slideT + elapsed / slideTime, 1)
    -- ease in and out: starts and lands gently
    local e = slideT < 0.5 and 4 * slideT ^ 3 or 1 - (-2 * slideT + 2) ^ 3 / 2
    Place(slideFrom + (slideTo - slideFrom) * e)
    if slideT >= 1 then
        clip:SetScript("OnUpdate", nil)
        if slideTo > 0 then panel:Hide() end
    end
end
local function Slide(open)
    local cur = math.abs(select(4, panel:GetPoint(1)) or (W + OUT))
    if open then
        if not panel:IsShown() then cur = W + OUT; PickSide(); Place(cur); panel:Show() end
    elseif not panel:IsShown() then
        return
    else
        -- the new category popup, when a row of this panel opened it
        local pop = EUI_Bags._newCatPopup
        if pop and pop._key == "panel" then pop:Hide() end
        ns.EndPanelEdits()
    end
    slideFrom, slideTo, slideT = cur, open and 0 or (W + OUT), 0
    slideTime = MotionTime("windows", SLIDE)
    if slideTime then
        clip:SetScript("OnUpdate", SlideStep)
    else
        clip:SetScript("OnUpdate", nil)
        Place(slideTo)
        if not open then panel:Hide() end
    end
end

local function Build()
    if panel then return end
    -- the bronze frame takes room at both sides
    if ns.BagsForever() then W = 250 end
    -- the window the panel slides through: beside the bags (PickSide), their height
    clip = CreateFrame("Frame", nil, EUI_Bags)
    PickSide()
    clip:SetWidth(W + OUT)
    clip:SetClipsChildren(true)
    panel = CreateFrame("Frame", nil, clip)
    HookItemTags()
    panel:SetWidth(W)
    panel:EnableMouse(true)
    panel:Hide()
    Place(W + OUT)
    -- the bags window's background and border
    panel.bg = panel:CreateTexture(nil, "BACKGROUND", nil, 0)
    panel.bg:SetAllPoints()
    panel.bg:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    panel.bgOverlay = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
    panel.bgOverlay:SetAllPoints()
    panel.bgOverlay:SetColorTexture(0, 0, 0, 0.25)
    local forever = ns.SkinForeverBagWindow(panel, panel.bg, panel.bgOverlay, true, false)
    if not forever and EUI.PanelPP then
        EUI.PanelPP.CreateBorder(panel, 0.1, 0.1, 0.1, 1, 1, "OVERLAY", 7)
    end
    -- the title bar: the bags header's tint, title spot and bottom line
    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(35)
    local hbg = header:CreateTexture(nil, "BACKGROUND", nil, 2)
    hbg:SetAllPoints()
    hbg:SetColorTexture(0, 0, 0, 0.5)
    local title = header:CreateFontString(nil, "OVERLAY")
    SetFont(title, 13)
    title:SetPoint("LEFT", header, "LEFT", 8, 0)
    title:SetTextColor(1, 1, 1)
    title:SetText(EllesmereUI.L("Customization"))
    local sep = header:CreateTexture(nil, "ARTWORK")
    sep:SetPoint("BOTTOMLEFT")
    sep:SetPoint("BOTTOMRIGHT")
    sep:SetColorTexture(0.15, 0.15, 0.15, 1)
    panel.header, panel.sep, panel.titleText = header, sep, title
    -- the bronze bar is the title's own background and line
    hbg:SetShown(not forever)
    sep:SetShown(not forever)
    -- search: filters the rows by name while it holds text (panel.query)
    local search = CreateFrame("EditBox", nil, header)
    search:SetSize(110, 20)
    search:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    search:SetFont(EUI.GetFontPath("bags"), 11, EUI.GetFontOutlineFlag("bags"))
    search:SetAutoFocus(false)
    search:SetTextInsets(5, 5, 0, 0)
    search.bg = search:CreateTexture(nil, "BACKGROUND")
    search.bg:SetAllPoints()
    search.bg:SetColorTexture(0.02, 0.02, 0.02, 1)
    if not forever and EUI.PanelPP then EUI.PanelPP.CreateBorder(search, 0.25, 0.25, 0.25, 1, 1, "OVERLAY", 7) end
    local hint = search:CreateFontString(nil, "OVERLAY")
    SetFont(hint, 10)
    hint:SetPoint("LEFT", 5, 0)
    hint:SetText(EllesmereUI.L("Search..."))
    hint:SetTextColor(0.4, 0.4, 0.4)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function(self)
        local q = strtrim(self:GetText() or ""):lower()
        hint:SetShown(q == "")
        q = q ~= "" and q or nil
        if q == panel.query then return end
        panel.query = q
        panel.scroll:SetVerticalScroll(0)
        Paint()
    end)
    panel.search = search
    if forever then ns.LayoutForeverBagPanel(header, title, search, hint) end
    -- a row's text against the search: markup stripped, plain lower-case find
    function panel.match(text)
        local t = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            :gsub("|A.-|a", ""):gsub("|T.-|t", ""):lower()
        return t:find(panel.query, 1, true) ~= nil
    end
    -- said when nothing matches
    panel.none = panel:CreateFontString(nil, "OVERLAY")
    SetFont(panel.none, 10)
    panel.none:SetPoint("TOP", header, "BOTTOM", 0, -16)
    panel.none:SetTextColor(0.5, 0.5, 0.5)
    panel.none:SetText(EllesmereUI.L("No Matches"))
    panel.none:Hide()
    -- the body under it, down to the border: the sidebar's tint, scrolls with the
    -- wheel when it runs past a short bags window
    local inset = forever and ns.ForeverBagSidebarInset(panel) or 1
    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", inset - 1, 0)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -inset, inset)
    local bbg = scroll:CreateTexture(nil, "BACKGROUND", nil, 2)
    bbg:SetAllPoints()
    if forever then bbg:SetColorTexture(0.10, 0.065, 0.035, 0.45) else bbg:SetColorTexture(0, 0, 0, 0.25) end
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(W - 2 * inset, 1)
    scroll:SetScrollChild(body)
    function scroll:Clamp()
        local max = math.max(body:GetHeight() - self:GetHeight(), 0)
        self:SetVerticalScroll(math.min(math.max(self:GetVerticalScroll(), 0), max))
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(self:GetVerticalScroll() - delta * ROW_H * 2)
        self:Clamp()
    end)
    scroll:SetScript("OnSizeChanged", function(self) self:Clamp() end)
    panel.scroll, panel.body = scroll, body
    panel.placeFocus = PlaceFocus  -- a link's outline (ns.ShowCustomizationSection)
    panel:SetScript("OnShow", function()
        tabsDue = true
        Paint()
    end)
    -- a closed panel opens unfiltered, with no drag held over from before. closed
    -- with the bags it hides too, or the escape registry would count it as open
    -- and eat the next escape; it comes back with them, unless it was sliding
    -- shut (alt-z leaves the bags shown)
    panel:SetScript("OnHide", function(self)
        StopDrag(false)
        StopCatDrag(false)
        StopCurDrag(false)
        -- a link's outline lasts until the panel closes
        focus.key, focus.row = nil, nil
        if focusHL then focusHL:Hide() end
        search:SetText("")
        search:ClearFocus()
        if self:IsShown() and not EUI_Bags:IsShown() then
            clip.reopen = slideTo == 0
            clip:SetScript("OnUpdate", nil)
            self:Hide()
            Place(slideTo)
        end
    end)
    clip:SetScript("OnShow", function(self)
        if not self.reopen then return end
        self.reopen = nil
        PickSide()
        Place(slideTo)
        panel:Show()
    end)
    EllesmereUI.RegisterEscapeClose(panel)
end

-------------------------------------------------------------------------------
--  the brush, in the header left of the alt button (the title layout places it:
--  ns.CustomizeButton), in the forever style left of the search box. the bags and
--  the bank each have one; both open this panel, as the two windows share one
--  customization
-------------------------------------------------------------------------------
local buttons = {}
function ns.RepaintVisibility() Paint() end

-- Another profile is in use (EUI_Bags:OnProfileApplied): the panel lists it at
-- once, and nothing begun in the one before goes on in it, a New Category popup
-- of either window neither
function ns.PanelProfileApplied()
    for _, w in ipairs(ns.Windows) do
        if w._newCatPopup then w._newCatPopup:Hide() end
    end
    if not panel then return end
    ns.EndPanelEdits()
    Paint()
end

-- the Bags options page's Bags Customization row: the bags open first (the
-- panel lives on their window). Returns the panel, false when they cannot
function ns.OpenCustomization()
    if not EUI_Bags:IsShown() then
        if ToggleAllBags then ToggleAllBags() end
        if not EUI_Bags:IsShown() then return false end
    end
    Build()
    if not panel:IsShown() or slideTo > 0 then Slide(true) end
    return panel
end
-- true while the panel slides (that row's flash waits for it)
function ns.CustomizationSliding() return clip:GetScript("OnUpdate") ~= nil end

-- The outline fades in as the options page's does (to 0.5 in 0.3 s); its
-- OnUpdate runs only while it fades.
local function FadeFocus(self, elapsed)
    self.t = self.t + elapsed
    if self.t >= 0.3 then
        self:SetAlpha(0.5)
        self:SetScript("OnUpdate", nil)
        return
    end
    self:SetAlpha(0.5 * self.t / 0.3)
end

-- For a link into the open panel: section key open and the search cleared, as a
-- filter would hide it (the box repaints only for text it did not hold before)
local function OpenSection(key)
    local p = BP()
    if type(p.bagVisOpen) ~= "table" then p.bagVisOpen = {} end
    p.bagVisOpen[key] = true
    CloseMenu(true)
    panel.query = nil
    if panel.search:GetText() ~= "" then panel.search:SetText("") end
end
-- scrolls to a frame of the body, above: the room kept over it
local function ScrollTo(frame, above)
    panel.scroll:SetVerticalScroll(math.max(panel.body:GetTop() - frame:GetTop() - above, 0))
    panel.scroll:Clamp()
end

-- Click to Edit Anything's link to a setting of the panel: the panel opens
-- (the bags first) at section key, open, unfiltered and scrolled to, with the
-- section outlined, or only its row named by row (a label, or a currency's
-- id). No key: the panel opens as it was. False when the bags cannot open.
function ns.ShowCustomizationSection(key, row)
    if not ns.OpenCustomization() then return false end
    if not key then return true end
    OpenSection(key)
    if not focusHL then
        focusHL = CreateFrame("Frame", nil, panel.body)
        local c = EllesmereUI.ELLESMERE_GREEN
        EUI.PanelPP.CreateBorder(focusHL, c.r, c.g, c.b, 1, 1, "OVERLAY", 7)
        focusHL:Hide()
    end
    focus.key, focus.row = key, row
    Paint()
    local target, isRow = PlaceFocus()
    if target then
        -- a row keeps its section header in view above it
        ScrollTo(target, isRow and SEC_H or 0)
        focusHL.t = 0
        focusHL:SetAlpha(0)
        focusHL:SetScript("OnUpdate", FadeFocus)
    end
    return true
end

-- The panel at one category (by its key) or group ("group:" .. its name) with its
-- settings open: the side list's Customize..., and an imported category
function ns.ShowCustomizationFor(key)
    if not ns.OpenCustomization() then return false end
    local CM = _G.EUI_CategoryManager
    local section = "cats"
    for _, c in ipairs(CM:GetCategories()) do
        if c._defaultName == key then
            if c.isPinned or c.isRecent then
                section = "bags"
            elseif CM:IsCategoryOff(c, BP().bagDisabledCategories) then
                section = "offcats"
            end
        end
    end
    OpenSection(section)
    focus.key, focus.row = nil, nil
    if focusHL then focusHL:Hide() end
    -- open at once, not with the cog's slide: the scroll needs its full height
    wipe(subOpen)
    undone:Forget()
    menuOpen, menuShown, menuTarget = key, 1, 1
    Paint()
    for _, row in ipairs(rows) do
        if row:IsShown() and row.menuKey == key then ScrollTo(row, SEC_H); break end
    end
    return true
end

-- A category that goes takes its open settings along: a new one can get its key
function ns.CategoryGone(key)
    if menuOpen == key then CloseMenu(true) end
end

-- open and staying open: close it; else open it (the bank's opens the bags first)
local function ToggleCustomization()
    if panel and panel:IsShown() and slideTo == 0 then
        Slide(false)
    else
        ns.OpenCustomization()
    end
end

-- the forever style's: a round icon like the tools at the search box's other end
local function NewForeverBrush(header)
    local button = ns.NewHeaderMedallion("Interface\\AddOns\\EllesmereUIBags\\Media\\customize-brush.png", 17, header)
    button:SetPoint("CENTER", header, "TOPLEFT", header._foreverBrushX, header._foreverToolsY)
    button:SetScript("OnClick", ToggleCustomization)
    button:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Customization"))
    end)
    button:SetScript("OnLeave", function(self)
        self:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)
    return button
end

function ns.CustomizeButton(header)
    local button = buttons[header]
    if not button then
        if ns.BagsForever() then
            button = NewForeverBrush(header)
        else
            button = ns.SmallIconButton(header, "Interface\\AddOns\\EllesmereUIBags\\Media\\customize.png", nil,
                function() return EllesmereUI.L("Customization") end, ToggleCustomization)
            button.icon:SetVertexColor(1, 1, 1)
        end
        buttons[header] = button
    end
    return button
end
-- Click to Edit Anything reads a window's brush (win nil: the bags'; nil until built)
function ns.BuiltCustomizeButton(win) return buttons[(win or EUI_Bags).Header] end

-- every footer layout: a paint a frame later, only while a section showing counts
-- is open (free slots, currencies, a rule's matches) or a search lists every
-- section (the panel's OnShow catches up after a hide)
local syncDue = false
local function SyncPanel()
    syncDue = false
    if not (panel and panel:IsVisible()) then return end
    local open = BP().bagVisOpen
    if panel.query or (menuOpen and subOpen.rules) or (type(open) == "table" and (open.free or open.currencies)) then
        Paint()
    end
end
function ns.SyncVisibilityButton()
    if syncDue or not (panel and panel:IsVisible()) then return end
    syncDue = true
    C_Timer.After(0, SyncPanel)
end

-- coins hidden in a saved profile stay hidden from the first paint
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if AnyHidden() then Hook() end
end)
