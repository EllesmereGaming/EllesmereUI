if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Visibility.lua
--  the customization panel: the header cog slides it out left of the bags.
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

-- The window the panel opens beside; on the bank, WP() reads and writes through EUI_Bags_Sync.lua
local PW
local function PanelWin() return PW or ns.Windows.bags end
local function OnBank() return PanelWin().key ~= "bags" end
local function WP() return OnBank() and ns.BankProfile or BP() end
local function PanelCtx() return PanelWin(), OnBank(), WP() end

-- the bank sync sections the bank panel's blocks follow, by section header
local SYNC_ORDER = { { "cats", "categories", "Categories" }, { "topbar", "extras", "Top Bar Icons" },
    { "free", "extras", "Free Slots" } }
local SYNC_OF_SECTION = {}
for _, s in ipairs(SYNC_ORDER) do SYNC_OF_SECTION[s[1]] = s[2] end
local function FollowsBags(section) return OnBank() and ns.IsBankSynced(section) end
local function SyncTip(section, tip)
    if not FollowsBags(section) then return tip end
    local line = EllesmereUI.L("Also changes the Bags.")
    return tip and (tip .. "\n" .. line) or line
end
local function SyncLabel(section)
    for _, s in ipairs(ns.SYNC_SECTIONS) do
        if s.key == section then return EllesmereUI.L(s.label) end
    end
    return section
end
local function PaintStrip()
    local names = {}
    for _, s in ipairs(SYNC_ORDER) do
        if FollowsBags(s[2]) then names[#names + 1] = EllesmereUI.L(s[3]) end
    end
    local strip, on = panel.strip, names[1] ~= nil
    strip:SetShown(on)
    if on then strip.text:SetText(EllesmereUI.Lf("Follows the Bags: %1$s", table.concat(names, ", "))) end
    panel.scroll:SetPoint("TOPLEFT", on and strip or panel.header, "BOTTOMLEFT", 0, 0)
end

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

local function DragStep()
    MoveGhost()
    local to = DropIndex(drag, bagSlots)
    if to ~= drag.to then
        drag.to = to
        Paint()
    end
end

local function StartDrag(key)
    if Dragging() or not ns.ViewToggles then return end
    local keys = {}
    for i, t in ipairs(ns.ViewToggles()) do
        keys[i] = t.key
        if t.key == key then drag = { key = key, from = i, to = i } end
    end
    if not drag then return end
    drag.keys = keys
    for _, t in ipairs(ns.ViewToggles()) do
        if t.key == key then ShowGhost(t.icon, t.atlas, t.label) end
    end
    panel:SetScript("OnUpdate", DragStep)
    Paint()
end

local function StopDrag(drop)
    if not drag then return end
    local keys, before = DragOrder(drag), drag.keys
    drag = nil
    panel:SetScript("OnUpdate", nil)
    HideDragMarks()
    dragEndAt = GetTime()
    local changed = false
    for i = 1, #keys do
        if keys[i] ~= before[i] then changed = true end
    end
    if drop and changed and ns.SetSidebarTopOrder then ns.SetSidebarTopOrder(keys) end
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

-- the rows: { idx, cat, group, header, member, first, last }
local function CategoryRows()
    local CM = _G.EUI_CategoryManager
    local list = {}
    if not CM then return list end
    local cats, done = CM:GetCategories(), {}
    for i, c in ipairs(cats) do
        if c.isPinned or c.isRecent or c.isVirtual or c.isEquipSet then
            -- not listed here
        elseif OnBank() and (c.isReagentBag or c.isSpecialBag or c.isKeyring) then
            -- bag-only: the bank never files items there
        elseif c.groupName then
            local g = c.groupName
            if not done[g] then
                done[g] = true
                local all = CM:GetGroupMembers(g)
                local members = {}
                for _, mi in ipairs(all) do
                    if not cats[mi].isEquipSet then members[#members + 1] = mi end
                end
                local first = members[1] or i
                list[#list + 1] = { header = true, group = g, idx = first, cat = cats[first],
                    first = first, last = all[#all] or first }
                for _, mi in ipairs(members) do
                    list[#list + 1] = { idx = mi, cat = cats[mi], group = g, member = true }
                end
            end
        else
            list[#list + 1] = { idx = i, cat = c }
        end
    end
    return list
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
        if d.group then return nil end
        if d.target >= src.first and d.target <= src.last + 1 then return nil end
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
    ShowGhost(r.cat.icon, r.cat.isAtlas, r.header and _G.EUI_CategoryManager:GroupDisplayName(r.group) or r.cat.name)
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

-- a category turned on or off (Enabled Categories)
-- why a category can't be turned off
local function LockReason(c)
    if c.isCatchAll then
        return EllesmereUI.L("Holds every item no other category takes, and the items of the categories you turn off, so it always stays on.")
    end
    if c.isReagentBag then
        return EllesmereUI.L("Shows what's in your reagent bag. Turning it off would hide those items, so it always stays on.")
    end
    if c.isSpecialBag then
        return EllesmereUI.L("Shows what's in this bag. Turning it off would hide those items, so it always stays on.")
    end
    return EllesmereUI.L("This category always stays on.")
end

local function ToggleCategory(key)
    local p = BP()
    -- the keyring's own switch: off by default, so it has no Show In value
    if key == "Keyring" then
        p.bagShowKeyring = not p.bagShowKeyring
        if EUI_Bags:IsVisible() and EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
        return
    end
    -- the box is this window's: ticking it also undoes Hide on This Character
    local CM = _G.EUI_CategoryManager
    local winKey = PanelWin().key
    local charHidden = CM and CM:IsHiddenOnCharacter(key)
    local on = not charHidden and ns.CategoryShownIn(key, winKey)
    if charHidden then CM:SetHiddenOnCharacter(key, false) end
    ns.SetCategoryShownIn(key, winKey, not on)
    if EUI_Bags:IsVisible() and EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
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
    EllesmereUI:ShowColorPicker({
        r = wr or 1, g = wg or 1, b = wb or 1,
        hasOpacity = false,
        swatchFunc = function()
            local popup = EllesmereUI._colorPickerPopup
            if popup then ns.SetCategoryColor(key, popup:GetColorRGB()) end
        end,
        cancelFunc = function() ns.SetCategoryColor(key, wr, wg, wb) end,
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
-- a button with entries of its own is a nested list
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

-- the open menu's divider lines. reached through the entries' methods: the
-- panel paint is at lua's upvalue limit
local MenuLines = { n = 0, H = 9 }
-- the entries, dividers only between them: none first, last or twice in a row
function Rec:Tidy()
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

-- an item on or off a list; on one list it comes off the other
local function SetListed(key, id, white, on)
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
    CM:FilingChanged()
    if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    ns.RefreshOpenBank()
    Paint()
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
        onConfirm = function(text) onIDs(ParseIDs(text)) end,
    })
end
local function AskIDs(key, white)
    AskItemIDs(white and "Whitelist" or "Blacklist", function(ids)
        for _, id in ipairs(ids) do SetListed(key, id, white, true) end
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
nameWait:SetScript("OnEvent", function(self, _, id)
    if asked[id] ~= "wait" then return end
    asked[id] = true
    waiting = waiting - 1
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
    local function Drop(id) SetListed(key, id, white, true) end
    sub.drop = Drop
    local add = sub:CreateButton(EllesmereUI.L("Add Item IDs"), function() AskIDs(key, white) end)
    add.keep, add.drop = true, Drop
    for _, id in ipairs(ids) do
        local name = GetName(id)
        if not name then AskName(id) end
        local icon = GetIcon(id)
        local e = sub:CreateButton((icon and "|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t " or "")
            .. (name or "?") .. "  " .. EllesmereUI.COLOR_CODES.DIM .. id .. "|r")
        e.itemID, e.keep = id, true
        e.remove = function() SetListed(key, id, white, false) end
    end
end

-- a custom category's rules (profile bagCategoryRules, by key, like the
-- categories; the category manager checks them): every one set must hold
local function Rules(key)
    local all = BP().bagCategoryRules
    return all and all[key] or NO_LIST
end
local function SetRule(key, field, v)
    local p = BP()
    local all = p.bagCategoryRules or {}
    p.bagCategoryRules = all
    local r = all[key] or {}
    all[key] = r
    r[field] = v
    if field == "classID" then r.subClassID = nil end
    if next(r) == nil then all[key] = nil end
    if next(all) == nil then p.bagCategoryRules = nil end
    _G.EUI_CategoryManager:FilingChanged()
    if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    ns.RefreshOpenBank()
    Paint()
end

local function AskRule(key, field, title, numeric)
    local cur = Rules(key)[field]
    EllesmereUI:ShowInputPopup({
        title = title,
        message = numeric and EllesmereUI.L("Item level:") or EllesmereUI.L("Text the item's name contains:"),
        placeholder = cur and tostring(cur) or (numeric and "600" or ""),
        confirmText = "Set",
        maxLetters = numeric and 4 or 40,
        validate = function(text)
            text = strtrim(text or "")
            if numeric and not tonumber(text) then return EllesmereUI.L("Enter a number") end
            if text == "" then return EllesmereUI.L("Enter some text") end
        end,
        onConfirm = function(text)
            text = strtrim(text)
            SetRule(key, field, numeric and math.floor(tonumber(text)) or text)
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
}
local function Tint(kind, text, pale) return "|c" .. RULE_COLORS[kind][pale and 2 or 1] .. text .. "|r" end

-- the rules as a nested entry: each rule shows its value, and its x clears it
local function AddRules(root, key)
    local r = Rules(key)
    local n = 0
    for _ in pairs(r) do n = n + 1 end
    if r.subClassID then n = n - 1 end
    local sub = root:CreateButton(EllesmereUI.L("Rules") .. Dim(n))
    sub.openKey = "rules"
    local function Clear(field) return function() SetRule(key, field, nil) end end

    local e = sub:CreateButton(Tint("ilvl", EllesmereUI.L("Item Level At Least")) .. (r.ilvlMin and Dim(r.ilvlMin) or ""),
        function() AskRule(key, "ilvlMin", EllesmereUI.L("Item Level At Least"), true) end)
    e.keep, e.remove = true, r.ilvlMin and Clear("ilvlMin") or nil
    e = sub:CreateButton(Tint("ilvl", EllesmereUI.L("Item Level At Most")) .. (r.ilvlMax and Dim(r.ilvlMax) or ""),
        function() AskRule(key, "ilvlMax", EllesmereUI.L("Item Level At Most"), true) end)
    e.keep, e.remove = true, r.ilvlMax and Clear("ilvlMax") or nil

    -- quality: any of the ticked ones
    local qn = 0
    for _ in pairs(r.quality or NO_LIST) do qn = qn + 1 end
    local q = sub:CreateButton(Tint("quality", EllesmereUI.L("Quality")) .. (qn > 0 and Dim(qn) or ""))
    q.openKey, q.remove = "r.quality", r.quality and Clear("quality") or nil
    local function QIs(v) return r.quality and r.quality[v] or false end
    local function QSet(v)
        local set = {}
        for k in pairs(r.quality or NO_LIST) do set[k] = true end
        set[v] = not set[v] or nil
        SetRule(key, "quality", next(set) and set or nil)
    end
    for v = 0, 7 do
        local name = _G["ITEM_QUALITY" .. v .. "_DESC"]
        if name then
            local hex = select(4, C_Item.GetItemQualityColor(v))
            q:CreateCheckbox(hex and ("|c" .. hex .. name .. "|r") or name, QIs, QSet, v)
        end
    end

    -- one-of lists: a click on the picked one lets go of it
    local function OneOf(field, label, items, kind)
        local cur = r[field]
        local curName
        for _, it in ipairs(items) do if it.id == cur then curName = it.name end end
        local s = sub:CreateButton(Tint(kind, label) .. (curName and Dim(curName) or ""))
        s.openKey, s.remove = "r." .. field, cur ~= nil and Clear(field) or nil
        local function Is(v) return r[field] == v end
        local function Set(v) SetRule(key, field, r[field] ~= v and v or nil) end
        for _, it in ipairs(items) do s:CreateRadio(Tint(kind, it.name, true), Is, Set, it.id) end
    end
    OneOf("bind", EllesmereUI.L("Binding"), {
        { id = "boe", name = EllesmereUI.L("Bind on Equip") },
        { id = "warbound", name = EllesmereUI.L("Warbound") },
    }, "bind")
    -- forever's items are all vanilla's
    if not EllesmereUI.IS_FOREVER then
        OneOf("expansion", EllesmereUI.L("Expansion"), ExpList(), "expansion")
    end

    -- type: a class, then any of it or one subclass
    local cls, curName = ClassList(), nil
    for _, c in ipairs(cls) do
        if c.id == r.classID then
            curName = c.name
            for _, s in ipairs(c.subs) do if s.id == r.subClassID then curName = s.name end end
        end
    end
    local t = sub:CreateButton(Tint("type", EllesmereUI.L("Item Type")) .. (curName and Dim(curName) or ""))
    t.openKey, t.remove = "r.type", r.classID and Clear("classID") or nil
    for _, c in ipairs(cls) do
        local ce = t:CreateButton(Tint("type", c.name, true) .. (r.classID == c.id and Dim("*") or ""))
        ce.openKey = "r.type." .. c.id
        local function Is(s) return r.classID == c.id and r.subClassID == (s or nil) end
        local function Set(s)
            if Is(s) then SetRule(key, "classID", nil); return end
            SetRule(key, "classID", c.id)
            if s then SetRule(key, "subClassID", s) end
        end
        ce:CreateRadio(Tint("type", EllesmereUI.L("Any"), true), function() return Is(false) end, function() Set(false) end)
        for _, s in ipairs(c.subs) do ce:CreateRadio(Tint("type", s.name, true), Is, Set, s.id) end
    end

    e = sub:CreateButton(Tint("name", EllesmereUI.L("Name Contains")) .. (r.name and Dim(r.name) or ""),
        function() AskRule(key, "name", EllesmereUI.L("Name Contains")) end)
    e.keep, e.remove = true, r.name and Clear("name") or nil
end

-- pinned and recent items' own switches (they were on the options page)
local function Refresh()
    if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    ns.RefreshOpenBank()
    Paint()
end
local function Switch(root, text, get, set, tip)
    local e = root:CreateCheckbox(text, get, function() set(not get()); Refresh() end)
    e.tip = tip
    return e
end
local function AddPinnedOptions(root)
    local p = WP()
    Switch(root, EllesmereUI.L("Show in OneBag/MultiBag"),
        function() return p.bagPinnedInOneBag ~= false end,
        function(v) p.bagPinnedInOneBag = v end, SyncTip("categories"))
    Switch(root, EllesmereUI.L("Hide Items in Their Categories"),
        function() return p.bagHidePinnedInCategories == true end,
        function(v) p.bagHidePinnedInCategories = v end,
        SyncTip("categories", EllesmereUI.L("Pinned items also leave Recent Items.")))
    if p.bagPinnedInOneBag ~= false then
        Switch(root, EllesmereUI.L("Dim Items in OneBag/MultiBag"),
            function() return p.bagDimPinnedInOneBag == true end,
            function(v) p.bagDimPinnedInOneBag = v end, SyncTip("categories"))
    end
    -- account-wide, on unless turned off: only the off state is stored
    Switch(root, EllesmereUI.L("Pins per Character"),
        function() return not (EllesmereUIDB and EllesmereUIDB.bagPinsPerCharacter == false) end,
        function(v)
            if not EllesmereUIDB then return end
            if v then EllesmereUIDB.bagPinsPerCharacter = nil else EllesmereUIDB.bagPinsPerCharacter = false end
        end,
        EllesmereUI.L("Each character keeps its own pinned items."))
end
-- item set gear's switches (they were on the options page)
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
        EllesmereUI.L("Gear in several sets goes to the first one.")
            .. (OnBank() and ("\n" .. EllesmereUI.L("Also changes the Bags.")) or ""))
    if p.bagSplitSetGearBySet ~= true then return end
    if not OnBank() then
        Switch(root, EllesmereUI.L("Separate Sets in Bags"),
            function() return p.bagSetSectionsSeparate == true end,
            function(v) p.bagSetSectionsSeparate = v end)
    end
    if OnBank() or not ns.IsBankSynced("categories") then
        Switch(root, EllesmereUI.IS_FOREVER and EllesmereUI.L("Separate Sets in Bank") or EllesmereUI.L("Separate Sets in Bank & Warband Bank"),
            function() return ns.BankGet("bagSetSectionsSeparate") == true end,
            function(v) ns.BankSet("bagSetSectionsSeparate", v) end, SyncTip("categories"))
    end
end

-- the reagent bag's switches (they were on the options page; its items' icon
-- is a look, back on the options page's EXTRAS)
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
    Switch(root, EllesmereUI.L("Show Clear Button"),
        function() return p.bagShowRecentClear == true end,
        function(v) p.bagShowRecentClear = v end)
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

-- slot sub-headers in the gear categories (they were on the options page);
-- Compact Slot Groups only under the Grid display
local function AddSlotGroupOptions(root)
    local p = BP()
    local dc = p.bagDisabledCategories
    local armorOff = dc and dc["Armor"] == true
    local function Relayout(key)
        return function(v)
            p[key] = v and true or false
            EUI_Bags:ResetLayoutWidths()
        end
    end
    local bySlot = Switch(root, EllesmereUI.L("Group Gear by Slot"), function() return p.bagArmoryGroupBySlot == true end,
        Relayout("bagArmoryGroupBySlot"),
        EllesmereUI.L("Adds equip-slot sub-headers to The Armory, Weapons / Trinkets, Armor and Item Set Gear."))
    bySlot.off = armorOff
    bySlot.offTip = EllesmereUI.DisabledTooltip("Armor")
    local mode = p.bagDisplayMode
    if mode == "list" or mode == "compact" then return end
    local compact = Switch(root, EllesmereUI.L("Compact Slot Groups"), function() return p.bagCompactArmorySlotGroups == true end,
        Relayout("bagCompactArmorySlotGroups"), EllesmereUI.L("Places smaller slot groups side by side."))
    compact.off = armorOff or p.bagArmoryGroupBySlot ~= true
    compact.offTip = EllesmereUI.DisabledTooltip(armorOff and "Armor" or "Group Gear by Slot")
end

-- the cog's entries: rename, change icon (not a group's), color, then the
-- rest of the sidebar's own entries for it (ns.AddCategoryMenu)
local function FillMenu(root, row)
    local key, name, group = row.menuKey, row.menuName, row.menuGroup
    local CM = _G.EUI_CategoryManager
    -- the sort icon's options, the slot count's
    if key == "topbar:sort" or key == "free:count" then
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
        local p = BP()
        Switch(root, EllesmereUI.L("Nest by Expansion"), function() return p.bagNestByExpansion == true end,
            function(v) p.bagNestByExpansion = v end, EllesmereUI.L("Groups each category's items by expansion."))
        AddSlotGroupOptions(root)
        return
    end
    do
        root:CreateButton(EllesmereUI.L("Rename"), function() StartRename(key, name) end)
        if group then
            AddColorEntries(root, key, row)
            local first = CM:GetGroupMembers(group)[1]
            if first and ns.AddCategoryMenu then ns.AddCategoryMenu(root, first, true) end
            return
        end
        root:CreateButton(EllesmereUI.L("Change Icon"), function()
            if ns.AskCategoryIcon then ns.AskCategoryIcon(key) end
        end)
        if key:match("^Custom_%d+$") then
            local dup = root:CreateButton(EllesmereUI.L("Duplicate"), function()
                for i, c in ipairs(CM:GetCategories()) do
                    if c._defaultName == key then
                        CM:DuplicateCustomCategory(i)
                        Refresh()
                        break
                    end
                end
            end)
            dup.tip = EllesmereUI.L("A copy with the same icon, color, sort, rules and blacklist. Its items stay here.")
        end
        AddColorEntries(root, key, row)
        for i, c in ipairs(CM:GetCategories()) do
            if c._defaultName == key then
                if c.isPinned then AddPinnedOptions(root) end
                if c.isRecent and not OnBank() then AddRecentOptions(root) end
                if c.isSetGear and not c.isEquipSet then AddSetGearOptions(root) end
                if c.isReagentBag and not OnBank() then AddReagentOptions(root) end
                -- the opposite of what it does by default when empty
                if ns.SetCategoryEmptyRule and not (c.isPinned or c.isRecent) then
                    local hides = ns.HidesWhenEmpty(c)
                    local want = hides and "show" or "hide"
                    local function On() return ns.CategoryEmptyRule(key) == want end
                    -- the setter refreshes the bags itself
                    local e = root:CreateCheckbox(hides and EllesmereUI.L("Show When Empty") or EllesmereUI.L("Hide When Empty"),
                        On, function() ns.SetCategoryEmptyRule(key, not On() and want or nil) end)
                    e.tip = hides and EllesmereUI.L("Keeps this category in the sidebar while it holds nothing.")
                        or EllesmereUI.L("Takes this category out of the sidebar while it holds nothing.")
                end
                -- off on this character only (its own list): show a category on some characters
                if CM:CanDisableCategory(c) then
                    local function Hidden() return CM:IsHiddenOnCharacter(key) end
                    local h = root:CreateCheckbox(EllesmereUI.L("Hide on This Character"), Hidden, function()
                        CM:SetHiddenOnCharacter(key, not Hidden())
                        Refresh()
                    end)
                    h.tip = EllesmereUI.L("Turns this category off on this character only. Your other characters keep it.")
                    local winKey = PanelWin().key
                    local function Off() return not ns.CategoryShownIn(key, winKey) end
                    local hw = root:CreateCheckbox(EllesmereUI.L("Hide in This Window"), Off, function()
                        ns.SetCategoryShownIn(key, winKey, Off())
                        Refresh()
                    end)
                    hw.tip = OnBank() and EllesmereUI.L("Turns this category off in the bank. The bags keep it.")
                        or EllesmereUI.L("Turns this category off in the bags. The bank keeps it.")
                end
                -- sort by: normal categories only
                if ns.SetCategorySort and not (c.isPinned or c.isRecent or c.isVirtual) then
                    local sub = root:CreateButton(EllesmereUI.L("Sort By"))
                    local function Is(mode) return ns.CategorySort(key) == mode end
                    local function Set(mode) ns.SetCategorySort(key, mode) end
                    sub:CreateRadio(Tint("default", EllesmereUI.L("Default")), function() return ns.CategorySort(key) == nil end,
                        function() Set(nil) end)
                    sub:CreateRadio(Tint("name", EllesmereUI.L("Name")), Is, Set, "name")
                    sub:CreateRadio(Tint("quality", EllesmereUI.L("Quality")), Is, Set, "quality")
                    sub:CreateRadio(Tint("ilvl", EllesmereUI.L("Item Level")), Is, Set, "ilvl")
                    sub:CreateRadio(Tint("count", EllesmereUI.L("Stack Size")), Is, Set, "count")
                end
                -- item lists and rules: their own block
                root:CreateDivider()
                -- item lists: categories items can be filed in (not the catch-all's blacklist)
                if CM:CanAssignToCategory(i) then
                    AddList(root, key, true)
                    if not c.isCatchAll then AddList(root, key, false) end
                    -- the lists end their block
                    root:CreateDivider()
                end
                if key:match("^Custom_%d+$") then AddRules(root, key) end
                if ns.AddCategoryMenu then ns.AddCategoryMenu(root, i, false) end
                break
            end
        end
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
        if e and e.remove then ns.InWindow(PanelWin(), e.remove) end
    end)
    o:SetScript("OnEnter", function(self)
        local e = self.entry
        if not (e and e.off) then self.hl:SetColorTexture(1, 1, 1, 0.06) end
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
        ns.InWindow(PanelWin(), e.drop, id)
        ClearCursor()
        return true
    end
    o:SetScript("OnReceiveDrag", TakeDrop)
    o:SetScript("OnClick", function(self)
        local e = self.entry
        if not e or TakeDrop(self) or e.off then return end
        if e.remove and not (e.fn or e.set or e.list[1]) then return end
        if e.list[1] then
            local k = e.openKey or e.text
            subOpen[k] = not subOpen[k] or nil
        elseif e.set then
            ns.InWindow(PanelWin(), e.set, e.data)
        else
            if not e.keep then CloseMenu() end
            if e.fn then ns.InWindow(PanelWin(), e.fn) end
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
        -- a locked row says why it stays on; some rows say what they do
        if self.lockTip and EUI.ShowWidgetTooltip then EUI.ShowWidgetTooltip(self, self.lockTip) end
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
            target = CM:FirstOnMember(self.menuGroup, PanelWin().key)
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
    h.arrow = h:CreateTexture(nil, "OVERLAY")
    h.arrow:SetSize(12, 12)
    h.arrow:SetPoint("RIGHT", -10, 0)
    h.arrow:SetTexture(ARROW)
    h.arrow:SetAlpha(0.4)
    local link = CreateFrame("Button", nil, h)
    link:SetSize(12, 12)
    link:SetPoint("RIGHT", h.arrow, "LEFT", -6, 0)
    link.icon = link:CreateTexture(nil, "OVERLAY")
    link.icon:SetAllPoints()
    link.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\linked.png")
    link.icon:SetAlpha(0.5)
    link:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    link:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(0.9)
        EUI.ShowWidgetTooltip(self, EllesmereUI.Lf("Follows the Bags (%1$s). Right-click to give the bank its own settings.",
            SyncLabel(self.section)))
    end)
    link:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.5)
        EUI.HideWidgetTooltip()
    end)
    link:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            local head = self:GetParent()
            head:GetScript("OnClick")(head, button)
            return
        end
        if not self.section then return end
        EUI.HideWidgetTooltip()
        ns.SetBankSectionSynced(self.section, false)
        if EllesmereUI.InvalidateModulePageCache then EllesmereUI:InvalidateModulePageCache("EllesmereUIBags") end
        if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage(true) end
    end)
    link:Hide()
    h.link = link
    function h:SyncChip(key)
        local s = SYNC_OF_SECTION[key]
        self.link.section = s and FollowsBags(s) and s or nil
        self.link:SetShown(self.link.section ~= nil)
    end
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

-------------------------------------------------------------------------------
--  new category: a section at the top with the sidebar popup's fields laid
--  out in the panel: a name, an icon (the suite's icon picker: its own icons
--  first, then the game's, and a Custom Icon ID) and Create
-------------------------------------------------------------------------------
local NC_ICON = 32
local NC_H = 140
local form
local Changed  -- below

-- a bare texture name from the game's list is a file under Interface\Icons
local function IconPath(v)
    if type(v) == "string" and not v:find("\\", 1, true) then return "Interface\\Icons\\" .. v end
    return v
end

-- the icon button shows the pick, the question mark while there is none
local function PaintIcon()
    form.icon:SetTexture(form.sel ~= nil and IconPath(form.sel) or 134400)
end

-- an open picker of this form's goes with it (its pick would land on a reset form)
local function NCClosePicker()
    if form and form.picker then
        EllesmereUI.CloseIconPicker(form.picker)
        form.picker = nil
    end
end

local function NCReset()
    NCClosePicker()
    form.edit:SetText("")
    form.edit:ClearFocus()
    form.sel = nil
    PaintIcon()
end

local function NCCreate()
    local name = strtrim(form.edit:GetText() or "")
    if name == "" then
        -- the name box flashes red
        form.editBrd:SetColor(0.9, 0.15, 0.15, 0.9)
        C_Timer.After(0.7, function() form.editBrd:SetColor(1, 1, 1, 0.25) end)
        form.edit:SetFocus()
        return
    end
    local CM = _G.EUI_CategoryManager
    local idx = CM:AddCustomCategory(name)
    -- no pick: the question mark (AddCustomCategory's own plus sign reads as "add")
    if idx then CM:SetCategoryIcon(idx, form.sel ~= nil and IconPath(form.sel) or 134400) end
    NCReset()
    local p = BP()
    if type(p.bagVisOpen) ~= "table" then p.bagVisOpen = {} end
    p.bagVisOpen.newcat = false
    Changed()
end

local function Form()
    if form then return form end
    local f = CreateFrame("Frame", nil, panel.body)
    f:SetHeight(NC_H)
    form = f
    local function Label(text, anchor, yOff)
        local l = f:CreateFontString(nil, "OVERLAY")
        SetFont(l, 10)
        l:SetHeight(12)  -- fixed, so the button below sits at a known depth
        l:SetTextColor(0.7, 0.7, 0.7)
        if anchor then l:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOff) else l:SetPoint("TOPLEFT", 12, -4) end
        l:SetText(text)
        return l
    end
    local nameLbl = Label(EllesmereUI.L("Name"))
    local e = CreateFrame("EditBox", nil, f)
    e:SetHeight(22)
    e:SetPoint("TOPLEFT", nameLbl, "BOTTOMLEFT", 0, -4)
    e:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    e:SetAutoFocus(false)
    SetFont(e, 11)
    e:SetTextColor(1, 1, 1)
    e:SetTextInsets(6, 6, 0, 0)
    e:SetMaxLetters(30)
    local ebg = e:CreateTexture(nil, "BACKGROUND")
    ebg:SetAllPoints()
    ebg:SetColorTexture(0, 0, 0, 0.4)
    f.editBrd = EUI.MakeBorder(e, 1, 1, 1, 0.25, EUI.PP)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", NCCreate)
    f.edit = e
    local iconLbl = Label(EllesmereUI.L("Icon"), e, -8)

    -- the icon: a click opens the suite's icon picker (one at a time)
    local ib = CreateFrame("Button", nil, f)
    ib:SetSize(NC_ICON, NC_ICON)
    ib:SetPoint("TOPLEFT", iconLbl, "BOTTOMLEFT", 0, -4)
    ib:RegisterForClicks("LeftButtonUp")
    local ibg = ib:CreateTexture(nil, "BACKGROUND")
    ibg:SetAllPoints()
    ibg:SetColorTexture(0, 0, 0, 0.5)
    f.icon = ib:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 1, -1)
    f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ibrd = EUI.MakeBorder(ib, 0, 0, 0, 1, EUI.PP)
    ib:SetScript("OnEnter", function(self)
        ibrd:SetColor(1, 1, 1, 0.5)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Change Icon"))
    end)
    ib:SetScript("OnLeave", function()
        ibrd:SetColor(0, 0, 0, 1)
        EUI.HideWidgetTooltip()
    end)
    ib:SetScript("OnClick", function()
        f.edit:ClearFocus()
        f.picker = EllesmereUI.ShowIconPicker({
            title = EllesmereUI.L("New Category"),
            current = f.sel,
            lead = ns.NEW_CATEGORY_ICONS,
            customID = true,
            onPick = function(icon)
                f.picker = nil
                f.sel = icon
                PaintIcon()
            end,
        })
    end)

    -- create: the suite's popup button, centred in the panel
    local create = EllesmereUI.MakePopupButton(f, "TOP", f, "TOP", 0, 0,
        1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5)
    create:ClearAllPoints()
    create:SetHeight(22)
    create:SetPoint("TOP", f, "TOP", 0, -(66 + NC_ICON + 12))
    -- its own label in the bags font at the name's and icon's size (the popup
    -- button's label keeps the suite's)
    create._lbl:SetText("")
    local cl = create:CreateFontString(nil, "OVERLAY")
    SetFont(cl, 10)
    cl:SetPoint("CENTER")
    cl:SetText(EllesmereUI.L("Create"))
    cl:SetAlpha(0.75)
    create:HookScript("OnEnter", function() cl:SetAlpha(1) end)
    create:HookScript("OnLeave", function() cl:SetAlpha(0.75) end)
    create:SetScript("OnClick", NCCreate)
    f.create = create
    return f
end

-- a currency tab header inside the currencies section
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

local OFF_AT_START = { Housing = true, ["Quest Items"] = true }

-- categories: seeded order and groups, and this window's show state as a fresh profile has them
function RESETS.cats(p)
    local CM = _G.EUI_CategoryManager
    if not CM then return end
    local before = {}
    for i, c in ipairs(CM:GetCategories()) do before[i] = c._defaultName end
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
    p.bagDisabledCategories = nil
    local winKey = PanelWin().key
    local names = {}
    for name in pairs(p.bagCategoryState) do names[name] = true end
    for name in pairs(OFF_AT_START) do names[name] = true end
    for name in pairs(names) do ns.SetCategoryShownIn(name, winKey, not OFF_AT_START[name]) end
    if not OnBank() then p.bagShowKeyring = nil end
    CM:ForgetHiddenOnCharacters()
    EUI_Bags.InvalidateSetCategories()
    local now = {}
    for i, c in ipairs(CM:GetCategories()) do now[c._defaultName] = i end
    local vo = p.bagVisualOrder
    if type(vo) == "table" then
        local moved = {}
        for k, v in pairs(vo) do
            local name = type(k) == "number" and before[k]
            if name then
                if now[name] then moved[now[name]] = v end
            else
                moved[k] = v
            end
        end
        p.bagVisualOrder = moved
    end
    if CM.SaveState then CM:SaveState() end
end

function RESETS.money(p)
    p.bagHideCoins = nil
    ns.ApplyCoins(MONEY)
    if _G.EUI_BankFrame and _G.EUI_BankFrame.UpdateFooterGold then _G.EUI_BankFrame:UpdateFooterGold() end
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

function ns.CanResetSection(key) return RESETS[key] ~= nil and not (key == "free" and OnBank()) end

function ns.AskResetSection(key, name)
    local message = EllesmereUI.Lf("Reset the %1$s section to its default settings?", name or key)
    if key == "cats" then
        message = message .. "\n\n" .. (OnBank() and EllesmereUI.L("In the bank: which categories show.")
            or EllesmereUI.L("In the bags: which categories show."))
            .. " " .. EllesmereUI.L("In both windows: the category order and groups, and every character's hidden categories.")
    end
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Reset to Default"),
        message = message,
        confirmText = "Reset",
        cancelText = "Cancel",
        onConfirm = function()
            RESETS[key](BP())
            Changed()
        end,
    })
end

-------------------------------------------------------------------------------
--  top bar icons and the slot count: moved here from the bags options page
-------------------------------------------------------------------------------
-- the slot count's forms (bagSlotCountFormat), Used / Total unless set
local SLOT_COUNT_FORMATS = {
    { "used_total", "Used / Total" }, { "free_total", "Free / Total" }, { "free", "Free" },
}
local function SlotCountFormat()
    local v = WP().bagSlotCountFormat
    return (v == "free_total" or v == "free") and v or "used_total"
end
function ns.SlotCountLabel()
    local fmt = SlotCountFormat()
    for _, f in ipairs(SLOT_COUNT_FORMATS) do
        if f[1] == fmt then return EllesmereUI.L(f[2]) end
    end
end

-- Bag Top Bar Icons: on unless set false
local BANK_TOP_ICONS = { bagShowBagsIcon = true, bagShowSortIcon = true, bagShowKeyringIcon = true }
local function SetTopIcon(key, v)
    local p = WP()
    p[key] = v and true or false
    if OnBank() then
        local f = PanelWin().frame
        if f.SyncHeaderIcons then f:SyncHeaderIcons() end
        if ns.IsBankSynced("extras") and EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() end
        if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage() end
        return
    end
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
        local bank = _G.EUI_BankFrame
        if BANK_TOP_ICONS[key] and bank and bank._bagsBtn and ns.IsBankSynced("extras") then bank:SyncHeaderIcons() end
    end
    if EllesmereUI.RefreshPage then EllesmereUI:RefreshPage() end
end

function ns.TopBarRows()
    local p, bank = WP(), OnBank()
    local list = {
        { "bagShowBagsIcon", EllesmereUI.L("Bags Icon"), "bag-main", true,
          bank and EllesmereUI.L("Opens the window of your bank bags.") or EllesmereUI.L("Opens the window of your equipped bags.") },
        { "bagShowBankIcon", EllesmereUI.L("Bank Icon"), "Banker", true,
          EllesmereUI.L("Away from a banker, opens the bank you saved on this character.") },
        { "bagShowJunkIcon", EllesmereUI.L("Junk Icon"), "Interface\\AddOns\\EllesmereUIBags\\Media\\gold.png", false,
          EllesmereUI.L("The Junk Marker: a coin to mark junk, a Junk category, and Sell Junk at merchants.") },
        { "bagShowProtectIcon", EllesmereUI.L("Protected Items"), (ns.ProtectLock()), true,
          EllesmereUI.L("Protects items from being sold, destroyed, traded or mailed by mistake.") },
        { "bagShowQuickIcon", EllesmereUI.L("Quick Actions Icon"), "cursor_cast_64", true,
          EllesmereUI.L("Dims every item but the ones a spell you know works on. A click casts it.") },
        { "bagShowSortIcon", EllesmereUI.L("Sort Icon"), "Interface\\AddOns\\EllesmereUIBags\\Media\\clean-up.png", false,
          bank and EllesmereUI.L("Sorts the bank.") or EllesmereUI.L("Sorts your bags.") },
    }
    -- the bank shows its bags window on WoW Forever only
    if bank and not EllesmereUI.IS_FOREVER then table.remove(list, 1) end
    if EllesmereUI.IS_FOREVER then
        list[#list + 1] = { "bagShowKeyringIcon", EllesmereUI.L("Keyring Icon"), "Interface\\Icons\\INV_Misc_Key_14", false,
            EllesmereUI.L("Opens your keyring above the icon.") }
    end
    local rows = {}
    for _, e in ipairs(list) do
        local key = e[1]
        if OnBank() and not BANK_TOP_ICONS[key] then
            -- not on the bank's header
        else
        -- protect, quick actions and the keyring are off unless set; the rest on unless set off
        local on
        if key == "bagShowProtectIcon" or key == "bagShowQuickIcon" or key == "bagShowKeyringIcon" then on = p[key] == true else on = p[key] ~= false end
        -- the media icons are drawn whole, not cropped like item icons
        rows[#rows + 1] = { label = e[2], icon = e[3], atlas = e[4], on = on, tip = SyncTip("extras", e[5]), whole = e[3]:find("Media") ~= nil,
            key = key == "bagShowSortIcon" and "topbar:sort" or nil,
            toggle = function() SetTopIcon(key, not on) end }
        end
    end
    return rows
end

-- Hide Empty (on unless set false)
function ns.ToggleHideEmpty()
    local p = WP()
    p.bagHideEmptyCategories = p.bagHideEmptyCategories == false
    Refresh()
end

-- Hide 'Add Category' Tab (off unless set true)
function ns.ToggleHideAddCategory()
    local p = WP()
    p.bagHideAddCategory = p.bagHideAddCategory ~= true
    Refresh()
end

function ns.ToggleShowPinned()
    local p = WP()
    p.bagShowPinnedItems = p.bagShowPinnedItems == false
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
    elseif key == "free:count" then
        -- this window's slot count: its form, where it shows, and WoW Forever's fifth bag apart
        local wp = WP()
        local function Is(v) return SlotCountFormat() == v end
        local function Set(v) wp.bagSlotCountFormat = v; Refresh() end
        for _, f in ipairs(SLOT_COUNT_FORMATS) do root:CreateRadio(EllesmereUI.L(f[2]), Is, Set, f[1]) end
        root:CreateDivider()
        Switch(root, EllesmereUI.L("Show in Footer"), function() return wp.bagSlotCountInFooter == true end,
            function(v) wp.bagSlotCountInFooter = v and true or false end,
            SyncTip("extras", EllesmereUI.L("Moves the slot count to the bottom-left of the gold bar, including separate reagent or fifth bag counts.")))
        if EllesmereUI.IS_FOREVER and not OnBank() then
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
    if _G.EUI_BankFrame and _G.EUI_BankFrame.UpdateFooterGold then _G.EUI_BankFrame:UpdateFooterGold() end
    Changed()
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
    Paint()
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

-- out of Paint, which is near Lua 5.1's 60 upvalues per function
local function HideSpares(nRow, nHead, nSub, nDiv)
    for i = nRow + 1, #rows do rows[i]:Hide() end
    for i = nOpt + 1, #opts do opts[i]:Hide() end
    for i = nHead + 1, #heads do heads[i]:Hide() end
    for i = nSub + 1, #subs do subs[i]:Hide() end
    for i = nDiv + 1, #divs do divs[i]:Hide() end
end

Paint = function()
    if not (panel and panel:IsVisible()) then return end
    -- the title bar matches the bags' header
    local win, bank, wp = PanelCtx()
    local wf = win.frame
    panel.header:SetHeight(wf.Header and wf.Header:GetHeight() or 35)
    -- and the footer bar the bags' footer (it grows with wrapped currency rows)
    panel.footer:SetHeight(wf.Footer and wf.Footer:GetHeight() or I.FOOTER_H or 28)
    ns.ApplyWindowBackground(panel.bg, panel.bgOverlay, win)
    panel.PaintStrip()
    local r, g, b = EUI.GetAccentColor()
    local altQty = ns.OfflineAltFooter and ns.InWindow(win, ns.OfflineAltFooter)
    local hide = BP().bagHideCoins or {}
    local opened = type(BP().bagVisOpen) == "table" and BP().bagVisOpen or {}
    -- one screen pixel at the panel's own scale, so every line is 1px
    local px = EUI.PP.perfect / panel:GetEffectiveScale()
    panel.sep:SetHeight(px)
    panel.footer.sep:SetHeight(px)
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
    -- curID and curHead (a currency row, dragged within its header)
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
        ns.InWindow(win, FillMenu, root, row)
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
                    o.label:SetTextColor(del and 1 or 0.85, del and 0.35 or 0.85, del and 0.35 or 0.85, e.off and 0.35 or 1)
                    local nested = e.list[1] ~= nil
                    o.arrow:SetShown(nested)
                    o.arrow:SetAlpha(e.off and 0.15 or 0.4)
                    o.x:SetShown(e.remove ~= nil)
                    o.x:SetPoint("RIGHT", nested and -28 or -13, 0)
                    local open = nested and not e.off and subOpen[e.openKey or e.text]
                    o.arrow:SetRotation(open and math.pi / 2 or math.pi)
                    if e.set then
                        local on = e.isSel and e.isSel(e.data)
                        if on then o.mark:SetColorTexture(r, g, b, 1) else o.mark:SetColorTexture(1, 1, 1, 0.15) end
                        o.mark:Show()
                    else
                        o.mark:Hide()
                    end
                    o.hl:SetColorTexture(1, 1, 1, o:IsMouseOver() and not e.off and 0.06 or 0)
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
    local function Section(key, text, sub, bright)
        if panel.query then
            Unwind()
            if key == "newcat" then return false end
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
        h.label:SetTextColor(bright and 1 or 0.5, bright and 1 or 0.5, bright and 1 or 0.5, bright and 0.9 or 1)
        h.sub:SetText(sub or "")
        h:SyncChip(key)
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

    -- new category, the first section (white: it makes something)
    if Section("newcat", EllesmereUI.L("New Category"), nil, true) then
        local f = Form()
        if not f.shown then
            f.shown = true
            NCReset()
        end
        At(f, y)
        f:Show()
        y = y - NC_H
    elseif form then
        form:Hide()
        form.shown = false
        form.edit:ClearFocus()
        NCClosePicker()
    end

    bagSlots = nil
    if ns.ViewToggles and not bank and Section("bags", EllesmereUI.L("Bags"), EllesmereUI.L("Drag to Move")) then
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
        if drag and drag.to ~= drag.from then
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
    elseif drag then
        -- the section closed under the drag
        drag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    -- the header's icons (Bag Top Bar Icons); sort's menu has sort to bottom
    if ns.TopBarRows and Section("topbar", EllesmereUI.L("Top Bar Icons")) then
        for _, t in ipairs(ns.TopBarRows()) do
            Put(t.label, t.icon, t.on, nil, function()
                t.toggle()
                Paint()
            end, t.whole, t.atlas, false, nil, { menuKey = t.key, menuName = t.label, tip = t.tip })
        end
    end

    catSlots = nil
    if Section("cats", EllesmereUI.L("Categories"), EllesmereUI.L("Drag to Move")) then
        local CM = _G.EUI_CategoryManager
        local winKey = PanelWin().key
        local d = cdrag and cdrag.drop
        local src = cdrag and cdrag.src
        local function noop() end
        catSlots = {}
        -- the switch every category's show / hide when empty overrides
        local was = nRow
        Put(EllesmereUI.L("Hide Empty"), 133633, wp.bagHideEmptyCategories ~= false, nil,
            ns.ToggleHideEmpty, nil, nil, false, nil,
            { tip = panel.SyncTip("categories", EllesmereUI.L("Takes empty categories out of the sidebar. A category's own Show When Empty or Hide When Empty wins.")) })
        -- the sidebar's Add Category tab, with the tab's own icon (it was on the options page)
        Put(EllesmereUI.L("Hide 'Add Category' Tab"), 134400, wp.bagHideAddCategory == true, nil,
            ns.ToggleHideAddCategory, nil, nil, false, nil, { tip = panel.SyncTip("categories") })
        -- the bank has no views section: its pinned items' switch and options sit here
        if bank then
            for _, c in ipairs(CM:GetCategories()) do
                if c.isPinned then
                    Put(c.name, c.icon or 134400, wp.bagShowPinnedItems ~= false, nil, ns.ToggleShowPinned,
                        nil, c.isAtlas, false, nil, { menuKey = c._defaultName, menuName = c.name, tip = panel.SyncTip("categories") })
                    break
                end
            end
        end
        LineUnder(was)
        local list = CategoryRows()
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
                    Put(gname, c.icon or 134400, true, nil, noop, nil, c.isAtlas, false, nil,
                        { keep = true, nobox = true, fade = fade, catRow = row, menuKey = "group:" .. row.group,
                          menuName = gname, menuGroup = row.group })
                else
                    local can = CM:CanDisableCategory(c) or c.isKeyring
                    local key = c._defaultName
                    local indent = row.member and INDENT or 0
                    Put(c.name, c.icon or 134400, not CM:IsCategoryOff(c, winKey), nil,
                        can and function() ToggleCategory(key) end or noop, nil, c.isAtlas, not can,
                        nil, { keep = true, indent = indent, fade = fade, catRow = row, menuKey = key, menuName = c.name,
                               lockTip = not can and LockReason(c) or nil })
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
    elseif cdrag then
        cdrag = nil
        panel:SetScript("OnUpdate", nil)
        HideDragMarks()
    end

    if not bank and Section("money", EllesmereUI.L("Money")) then
        Put(EllesmereUI.L("Gold"), COIN_ICONS.gold, not hide.gold, nil, function() ToggleCoin("gold") end, true)
        Put(EllesmereUI.L("Silver"), COIN_ICONS.silver, not hide.silver, nil, function() ToggleCoin("silver") end, true)
        Put(EllesmereUI.L("Copper"), COIN_ICONS.copper, not hide.copper, nil, function() ToggleCoin("copper") end, true)
    end

    -- the window's slot count (the bags' box shows or hides it; its menu sets the form), then
    -- the bag types equipped now, each with its free / total slots (the bags only)
    if ns.FreeSlotTypes and Section("free", EllesmereUI.L("Free Slots")) then
        local was = nRow
        if bank then
            Put(EllesmereUI.L("Slot Count Format"), "bag-main", true, ns.SlotCountLabel(), nil, nil, true, false, nil,
                { nobox = true, menuKey = "free:count", menuName = EllesmereUI.L("Slot Count Format") })
        else
            Put(EllesmereUI.L("Slot Count"), "bag-main", BP().bagHideSlotCount ~= true, ns.SlotCountLabel(), ns.ToggleSlotCount,
                nil, true, false, nil, { menuKey = "free:count", menuName = EllesmereUI.L("Slot Count Format") })
            LineUnder(was)
            local shown = BP().bagFreeSlots or NO_OPT
            for _, t in ipairs(ns.FreeSlotTypes()) do
                Put(t.label, t.icon, shown[t.key] == true, t.free .. " / " .. t.total, function() ToggleFree(t.key) end)
            end
        end
    end

    curSlots = nil
    if not bank and Section("currencies", EllesmereUI.L("Currencies"), EllesmereUI.L("Drag to Move")) then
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
    HideSpares(nRow, nHead, nSub, nDiv)
    panel.body:SetHeight(-y + 6)
    bodyRest = -y + 6 - menuH
    panel.scroll:Clamp()
    -- through the panel: Paint is at Lua 5.1's 60 upvalues
    panel.placeFocus()
end

-------------------------------------------------------------------------------
--  slide: the panel's offset inside the clip frame, 0 = out, W + OUT = tucked
--  behind the bags. the OnUpdate only runs while it moves, and only with
--  relaxed animations' windows on; off, it lands at once
-------------------------------------------------------------------------------
local slideFrom, slideTo, slideT, slideTime = 0, 0, 0, SLIDE
local side, placed = "left", nil
local function Place(x)
    x = EUI.PP.Snap(x)  -- whole pixels, or the text shakes as it moves
    placed = x
    local at = side == "right" and OUT - x or x
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", clip, "TOPLEFT", at, 0)
    panel:SetPoint("BOTTOMLEFT", clip, "BOTTOMLEFT", at, 0)
end
-- the window's left, or its right when the left has no room for the panel
local function Anchor(win)
    local wf = win.frame
    local l, r = wf:GetLeft(), wf:GetRight()
    local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / wf:GetEffectiveScale()
    side = (l and r and l < W + OUT and screen - r > l) and "right" or "left"
    clip:ClearAllPoints()
    if side == "right" then
        clip:SetPoint("TOPLEFT", wf, "TOPRIGHT", 0, 0)
        clip:SetPoint("BOTTOMLEFT", wf, "BOTTOMRIGHT", 0, 0)
    else
        clip:SetPoint("TOPRIGHT", wf, "TOPLEFT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", wf, "BOTTOMLEFT", 0, 0)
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
    local cur = placed or (W + OUT)
    if open then
        if not panel:IsShown() then
            Anchor(PanelWin())
            cur = W + OUT
            Place(cur)
            panel:Show()
        end
    elseif not panel:IsShown() then
        return
    else
        editing = nil
        CloseMenu(true)
        for _, row in ipairs(rows) do row.edit:ClearFocus() end
        if form then form.edit:ClearFocus() end
        StopDrag(false)
        StopCatDrag(false)
        StopCurDrag(false)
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

local SEARCH_MIN = 70
local function SetTitle()
    local win = PanelWin()
    local name = win.spec.title and win.spec.title() or EllesmereUI.L("Bags")
    local title = panel.title
    title:SetWidth(0)
    title:SetText(EllesmereUI.Lf("Customization - %1$s", name))
    title:SetWidth(math.min(title:GetStringWidth() + 1, W - 24 - SEARCH_MIN))
end

local function OpenBankOptions()
    EllesmereUI:NavigateToElementSettings("EllesmereUIBags", "Bank", nil, nil, "Use Bag Settings For")
end

local function Build()
    if panel then return end
    -- the window the panel slides through: left of the bags, their height
    local wf = PanelWin().frame
    clip = CreateFrame("Frame", nil, wf)
    clip._win = PanelWin()
    Anchor(PanelWin())
    clip:SetWidth(W + OUT)
    clip:SetClipsChildren(true)
    panel = CreateFrame("Frame", nil, clip)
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
    title:SetWordWrap(false)
    title:SetJustifyH("LEFT")
    local sep = header:CreateTexture(nil, "ARTWORK")
    sep:SetPoint("BOTTOMLEFT")
    sep:SetPoint("BOTTOMRIGHT")
    sep:SetColorTexture(0.15, 0.15, 0.15, 1)
    panel.header, panel.sep, panel.title = header, sep, title
    SetTitle()
    local strip = CreateFrame("Button", nil, panel)
    strip:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    strip:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
    strip:SetHeight(18)
    strip.text = strip:CreateFontString(nil, "OVERLAY")
    SetFont(strip.text, 9)
    strip.text:SetPoint("LEFT", 8, 0)
    strip.text:SetPoint("RIGHT", -8, 0)
    strip.text:SetJustifyH("LEFT")
    strip.text:SetWordWrap(false)
    strip.text:SetTextColor(0.6, 0.6, 0.6)
    strip:SetScript("OnEnter", function(self)
        self.text:SetTextColor(GREEN.r, GREEN.g, GREEN.b)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Click to choose them in Use Bag Settings For on the Bank page."))
    end)
    strip:SetScript("OnLeave", function(self)
        self.text:SetTextColor(0.6, 0.6, 0.6)
        EUI.HideWidgetTooltip()
    end)
    strip:SetScript("OnClick", OpenBankOptions)
    strip:Hide()
    panel.strip = strip
    -- reached through the panel: the paint is at lua's upvalue limit
    panel.PaintStrip, panel.SyncTip = PaintStrip, SyncTip
    -- search: filters the rows by name while it holds text (panel.query)
    local search = CreateFrame("EditBox", nil, header)
    search:SetHeight(20)
    search:SetPoint("LEFT", title, "RIGHT", 8, 0)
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
    -- a row's text against the search: markup stripped, plain lower-case find
    function panel.match(text)
        local t = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            :gsub("|A.-|a", ""):gsub("|T.-|t", ""):lower()
        return t:find(panel.query, 1, true) ~= nil
    end
    -- said when nothing matches
    panel.none = panel:CreateFontString(nil, "OVERLAY")
    SetFont(panel.none, 10)
    panel.none:SetTextColor(0.5, 0.5, 0.5)
    panel.none:SetText(EllesmereUI.L("No Matches"))
    panel.none:Hide()
    -- the footer bar: the bags footer's tint and top line, nothing in it
    local footer = CreateFrame("Frame", nil, panel)
    footer:SetPoint("BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", 0, 0)
    footer:SetHeight(I.FOOTER_H or 28)
    footer.bg = footer:CreateTexture(nil, "BACKGROUND", nil, 1)
    footer.bg:SetAllPoints()
    footer.bg:SetColorTexture(0, 0, 0, 0.35)
    footer.sep = footer:CreateTexture(nil, "ARTWORK")
    footer.sep:SetPoint("TOPLEFT")
    footer.sep:SetPoint("TOPRIGHT")
    footer.sep:SetColorTexture(0.15, 0.15, 0.15, 1)
    -- forever: the coin box on the bottom row, like the bags footer
    if forever then ns.SkinForeverBagFooter(footer, footer.bg, footer.sep) end
    panel.footer = footer
    -- the body between them: the sidebar's tint, scrolls with the wheel when it
    -- runs past a short bags window
    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -1, 0)
    local bbg = scroll:CreateTexture(nil, "BACKGROUND", nil, 2)
    bbg:SetAllPoints()
    if forever then bbg:SetColorTexture(0.10, 0.065, 0.035, 0.45) else bbg:SetColorTexture(0, 0, 0, 0.25) end
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(W - 2, 1)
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
    panel.none:SetPoint("TOP", scroll, "TOP", 0, -16)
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
        if self:IsShown() and not PanelWin().frame:IsShown() then
            clip.reopen = slideTo == 0
            clip:SetScript("OnUpdate", nil)
            self:Hide()
            Place(slideTo)
        end
    end)
    clip:SetScript("OnShow", function(self)
        if not self.reopen then return end
        self.reopen = nil
        panel:Show()
    end)
    EllesmereUI.RegisterEscapeClose(panel)
end

-------------------------------------------------------------------------------
--  the cog button, in the header left of the alt button (the title layout
--  places it: ns.CustomizeButton)
-------------------------------------------------------------------------------
local buttons = {}
function ns.RepaintVisibility() Paint() end

-- the panel moves to win, shut: one panel, beside one window at a time
local function MoveTo(win)
    if PanelWin() == win then return end
    PW = win
    if not panel then return end
    clip:SetScript("OnUpdate", nil)
    panel:Hide()
    clip.reopen = nil
    clip:SetParent(win.frame)
    clip._win = win
    Anchor(win)
    slideTo = W + OUT
    Place(slideTo)
    SetTitle()
end

-- an options page's Open Customization row: its window opens first (the bank on its saved data); false when it cannot
function ns.OpenCustomization(key)
    local win = ns.Windows[key or "bags"]
    if not win then return false end
    if not win.frame:IsShown() then
        if win.key == "bags" then
            if ToggleAllBags then ToggleAllBags() end
        elseif ns.BankIconAvailable() then
            ns.ShowOfflineBank()
        end
        if not win.frame:IsShown() then return false end
    end
    MoveTo(win)
    Build()
    if not panel:IsShown() or slideTo > 0 then Slide(true) end
    return true
end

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

-- Click to Edit Anything's link to a setting of the panel: the panel opens
-- (the bags first) at section key, open, unfiltered and scrolled to, with the
-- section outlined, or only its row named by row (a label, or a currency's
-- id). No key: the panel opens as it was. False when the bags cannot open.
function ns.ShowCustomizationSection(key, row)
    if not ns.OpenCustomization() then return false end
    if not key then return true end
    local p = BP()
    if type(p.bagVisOpen) ~= "table" then p.bagVisOpen = {} end
    p.bagVisOpen[key] = true
    CloseMenu(true)
    if not focusHL then
        focusHL = CreateFrame("Frame", nil, panel.body)
        local c = EllesmereUI.ELLESMERE_GREEN
        EUI.PanelPP.CreateBorder(focusHL, c.r, c.g, c.b, 1, 1, "OVERLAY", 7)
        focusHL:Hide()
    end
    focus.key, focus.row = key, row
    -- the search box repaints as it clears; a filter would hide the section
    if panel.search:GetText() ~= "" then panel.search:SetText("") end
    Paint()
    local target, isRow = PlaceFocus()
    if target then
        -- a row keeps its section header in view above it
        local off = panel.body:GetTop() - target:GetTop()
        panel.scroll:SetVerticalScroll(math.max(off - (isRow and SEC_H or 0), 0))
        panel.scroll:Clamp()
        focusHL.t = 0
        focusHL:SetAlpha(0)
        focusHL:SetScript("OnUpdate", FadeFocus)
    end
    return true
end

function ns.CustomizeButton(header, win)
    win = win or ns.Windows.bags
    local button = buttons[win]
    if not button then
        button = ns.SmallIconButton(header, "Interface\\AddOns\\EllesmereUIBags\\Media\\customize.png", nil, function() return EllesmereUI.L("Customization") end, function()
            local moved = PanelWin() ~= win
            MoveTo(win)
            Build()
            Slide(moved or not panel:IsShown() or slideTo > 0)
        end)
        button.icon:SetVertexColor(1, 1, 1)
        buttons[win] = button
    end
    return button
end
-- Click to Edit Anything reads the brush (nil until built)
function ns.BuiltCustomizeButton() return buttons[ns.Windows.bags] end

-- every footer layout: one sync a frame later, once the footer has its new
-- height. a whole paint only while a section showing counts is open (free
-- slots, currencies) or a search lists every section, else the footer bar's
-- height alone (its OnShow catches up after a hide)
local syncDue = false
local function SyncPanel()
    syncDue = false
    if not (panel and panel:IsVisible()) then return end
    local open = BP().bagVisOpen
    if panel.query or (type(open) == "table" and (open.free or open.currencies)) then
        Paint()
    else
        local wf = PanelWin().frame
        panel.footer:SetHeight(wf.Footer and wf.Footer:GetHeight() or I.FOOTER_H or 28)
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
