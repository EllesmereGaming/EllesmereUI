if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)
local Model = ns.RuleEditorModel
local DEFAULT_ICON, NewPrio, Trim, MapCaret = Model.DEFAULT_ICON, Model.NewPrio, Model.Trim, Model.MapCaret

local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local EDIT_W, EDIT_H = 640, 530
local PAD, CELL, COLS, PREVIEW_ROWS, VISUAL_ROWS = 20, 34, 17, 8, 3
-- a settings row's height; the rule area's preview offset; the built-in note's room
local BAND, RULE_PREVIEW, NOTE_H, LIST_PAGE = 32, 152, 116, 12
local BUILDER_TOP, BUILDER_H, VISUAL_EXTRA = 40, 270, 241
local BAG_KEYS = { "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4", "ReagentBag" }
local E = { items = {}, ctx = {}, cells = {} }

local function Mgr() return _G.EUI_CategoryManager end
local curWin
I.OnSetWindow(function(v) curWin = v end)

local function PrioLabels()
    if not E.prioLabels then E.prioLabels = Model.PrioLabels() end
    return E.prioLabels
end

local function PaintIcon(tex, icon)
    if ns.IconIsAtlas(icon) then
        tex:SetAtlas(icon)
    else
        tex:SetTexture(EUI.ClientIcon(icon or DEFAULT_ICON))
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

function ns.MakeRuleBox(parent, w, h, maxLetters)
    local box = CreateFrame("EditBox", nil, parent)
    EUI.PanelPP.Size(box, w, h)
    box:SetAutoFocus(false)
    box:SetFont(EUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 13, "")
    box:SetTextColor(1, 1, 1, 1)
    box:SetTextInsets(8, 8, 0, 0)
    box:SetMaxLetters(maxLetters)
    EUI.SolidTex(box, "BACKGROUND", 0.10, 0.10, 0.11, 0.9):SetAllPoints()
    box._brd = EUI.MakeRoundedBorder(box, 1, 1, 1, 0.12)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

local UI = {}
ns.RuleUI = UI

function UI.Label(parent, text, size, a)
    local fs = EUI.MakeFont(parent, size or 13, nil, 1, 1, 1, a or 0.6)
    fs:SetText(text)
    return fs
end
local Label = UI.Label

function UI.Button(parent, text, green, point, rel, relPoint, x, y)
    local c = { 1, 1, 1, 0.75, 1, 1, 1, 1, 1, 1, 1, 0.25, 1, 1, 1, 0.5 }
    if green then
        local G = EUI.ELLESMERE_GREEN
        c = { G.r, G.g, G.b, 0.9, G.r, G.g, G.b, 1, G.r, G.g, G.b, 0.5, G.r, G.g, G.b, 0.9 }
    end
    local b = EUI.MakePopupButton(parent, point, rel, relPoint, x, y, unpack(c))
    b._lbl:SetText(text)
    return b
end

function UI.DropTarget(parent, onDrop, tip)
    local drop = CreateFrame("Button", nil, parent)
    drop:SetSize(150, 24)
    EUI.SolidTex(drop, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
    EUI.MakeRoundedBorder(drop, 1, 1, 1, 0.15)
    Label(drop, EllesmereUI.L("+ drop an item here"), 12, 0.6):SetPoint("CENTER")
    drop:SetScript("OnReceiveDrag", onDrop)
    drop:SetScript("OnClick", onDrop)
    if tip then
        drop:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, tip) end)
        drop:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    end
    return drop
end

local function ItemCellEnter(self)
    if not self.itemID then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:AddLine(self.hint, 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function ItemCellClick(self, button)
    if self.onDrop and GetCursorInfo() then return self.onDrop() end
    if button ~= "RightButton" or not self.itemID then return end
    self.onRemove(self.itemID)
end

-- An item icon: right-click calls onRemove(itemID); with onDrop it also takes a dropped item
function UI.ItemCell(parent, size, hint, onRemove, onDrop)
    local c = CreateFrame("Button", nil, parent)
    c:SetSize(size, size)
    if onDrop then c:RegisterForClicks("LeftButtonUp", "RightButtonUp") else c:RegisterForClicks("RightButtonUp") end
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetAllPoints()
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.hint, c.onRemove, c.onDrop = hint, onRemove, onDrop
    c:SetScript("OnEnter", ItemCellEnter)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", ItemCellClick)
    if onDrop then c:SetScript("OnReceiveDrag", onDrop) end
    return c
end

-- Drag by the top 44 px, above the first row of controls
function UI.Movable(popup)
    popup:SetMovable(true)
    popup:SetClampedToScreen(true)
    local drag = CreateFrame("Frame", nil, popup)
    drag:SetPoint("TOPLEFT")
    drag:SetPoint("TOPRIGHT")
    drag:SetHeight(44)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() popup:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        popup:StopMovingOrSizing()
        -- Keeps the named frame out of Blizzard's layout cache, so each session opens centered.
        popup:SetUserPlaced(false)
    end)
    return drag
end

-- A popup the mouse clicks through, so an item can be picked up from the bags and dropped on it
function UI.Shell(name, w, h, dimAlpha, onEscape)
    local dimmer, popup = EUI.BuildPopupShell(name, {
        w = w, h = h, bump = 1, strata = "FULLSCREEN", onEscape = onEscape, dimAlpha = dimAlpha,
    })
    dimmer:EnableMouse(false)
    dimmer:EnableMouseWheel(false)
    EUI._popupFrames[#EUI._popupFrames + 1] = { popup = popup, dimmer = dimmer }
    EUI.PopupTakeKeys(popup, dimmer)
    local title = EUI.MakeFont(popup, 16, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -18)
    return dimmer, popup, title
end

local function RefreshWindows(regroup)
    if regroup then ns.Hold.ReleaseAll() end
    ns.AllowShrink()
    ns.EachWindowFrame("RefreshInventory")
    if ns.RepaintVisibility then ns.RepaintVisibility() end
end

-- One repaint per frame however many fields change in it
local function QueueRefresh(regroup)
    if regroup then E.regroup = true end
    if E.refreshQueued then return end
    E.refreshQueued = true
    C_Timer.After(0, function()
        E.refreshQueued = false
        local rg = E.regroup
        E.regroup = nil
        RefreshWindows(rg)
    end)
end

-- Writes the draft as it changes; a close without Save puts back the state the editor opened on
local function ApplyLive()
    local p, mgr = E.p, Mgr()
    if not (p and mgr) or E.opening or InCombatLockdown() then return end
    local gb
    if p.applied then gb = p.applied.groupBy else gb = p.orig.groupBy end
    if Model.Apply(mgr, p, E.win, false) then
        QueueRefresh(p.applied.groupBy ~= gb)
    end
end

-- Typing waits for a pause
local function ApplySoon()
    if E.opening then return end
    E.liveSeq = (E.liveSeq or 0) + 1
    local seq = E.liveSeq
    C_Timer.After(0.3, function()
        if E.liveSeq == seq then ApplyLive() end
    end)
end

local function RollBack(p)
    local mgr = Mgr()
    if not (mgr and (p.applied or (p.lists and next(p.lists)))) then return end
    local function Run()
        if Model.rolling == p then Model.rolling = nil end
        if Model.Rollback(mgr, p) then RefreshWindows(p.regroup) end
    end
    if not InCombatLockdown() then return Run() end
    Model.rolling = p
    EllesmereUI.CombatQueue.Defer("bagsRuleEditorRollback", Run)
end

local function Close()
    if not E.dimmer then return end
    local p = E.p
    E.p, E.opts, Model.open = nil, nil, nil
    E.liveSeq = (E.liveSeq or 0) + 1
    E.dimmer:Hide()
    E.nameBox:ClearFocus()
    E.ruleBox:ClearFocus()
    if E.builder then E.builder:ClearFocus() end
    GameTooltip:Hide()
    if E.pickHandle then EUI.CloseIconPicker(E.pickHandle) end
    local picker = E.colorPicker
    if picker and picker:IsShown() then picker:Hide() end
    E.pickHandle, E.colorPicker = nil, nil
    if p and not p.saved then RollBack(p) end
end

function ns.CategoryMoveLocked()
    return E.p ~= nil and E.dimmer ~= nil and E.dimmer:IsShown()
end
-- true (and says why) while the Edit popup is open: its Cancel restores whole lists a move would change
function ns.CategoryMoveBlocked()
    if not ns.CategoryMoveLocked() then return false end
    if UIErrorsFrame then UIErrorsFrame:AddMessage(EllesmereUI.L("Close the Edit window to move categories."), 1, 0.1, 0.1) end
    return true
end

local function SetSaveEnabled(on)
    E.save:SetEnabled(on)
    E.save:SetAlpha(on and 1 or 0.4)
end

-- x of text's character at pos in the rule box and the room there; nil when text overflows the box
local function TextX(text, pos)
    local m = E.measure
    m:SetText(Model.Escape(text))
    local avail = E.ruleBox:GetWidth() - 16
    if m:GetStringWidth() > avail then return nil end
    m:SetText(Model.Escape(text:sub(1, pos - 1)))
    return m:GetStringWidth(), avail
end

local function ShowUnderline(text, err)
    local u, box, m = E.underline, E.ruleBox, E.measure
    u:Hide()
    if type(err) ~= "table" or not err.pos then return end
    local x, avail = TextX(text, err.pos)
    if not x then return end
    m:SetText(Model.Escape(text:sub(err.pos, err.pos + math.max((err.len or 1), 1) - 1)))
    local w = math.max(m:GetStringWidth(), 6)
    u:ClearAllPoints()
    u:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 8 + x, 5)
    u:SetSize(math.min(w, avail - x), 2)
    u:Show()
end

local function BracketMark(i)
    local t = E.brk[i]
    if not t then
        t = E.ruleBox:CreateTexture(nil, "BACKGROUND", nil, 2)
        E.brk[i] = t
    end
    return t
end

local function ShowBrackets()
    local box, p = E.ruleBox, E.p
    E.brk = E.brk or {}
    for _, t in ipairs(E.brk) do t:Hide() end
    if not p or not box:HasFocus() then return end
    local text = Model.Unescape(box:GetText())
    local a, b = Model.BracketPair(text, MapCaret(box:GetText(), box:GetCursorPosition()))
    if not a then return end
    local m = E.measure
    local G = EUI.ELLESMERE_GREEN
    for i, pos in ipairs({ a, b }) do
        if pos then
            local x = TextX(text, pos)
            if not x then return end
            m:SetText(text:sub(pos, pos))
            local t = BracketMark(i)
            t:ClearAllPoints()
            t:SetPoint("LEFT", box, "LEFT", 8 + x - 1, 0)
            t:SetSize(m:GetStringWidth() + 2, 18)
            if b then t:SetColorTexture(G.r, G.g, G.b, 0.45) else t:SetColorTexture(0.9, 0.2, 0.2, 0.55) end
            t:Show()
        end
    end
end

local function Validate()
    local p = E.p
    if not p then return end
    local ruleErr, rule = Model.RuleError(p)
    E.rule = rule
    if not ruleErr and E.builderBad and E.mode == "visual" then
        ruleErr = Model.UnfinishedText()
    end
    if E.modeRefresh then E.modeRefresh() end
    if ruleErr then
        E.errLine:SetText(Model.ErrorText(ruleErr, p.rule))
        E.errLine:SetTextColor(1, 0.35, 0.35, 1)
        E.ruleBox._brd:SetColor(0.9, 0.2, 0.2, 0.9)
        ShowUnderline(p.rule, ruleErr)
    else
        local same = Model.SameRule(Mgr(), p)
        if same then
            E.errLine:SetText(EllesmereUI.Lf("Same rule as %1$s", same))
            E.errLine:SetTextColor(1, 0.82, 0.3, 1)
        elseif Model.NamesItself(p) then
            E.errLine:SetText(EllesmereUI.L("A rule can't use its own category; that condition never matches."))
            E.errLine:SetTextColor(1, 0.82, 0.3, 1)
        elseif Model.IsDefault(p) then
            E.errLine:SetText(EllesmereUI.L("Default rule"))
            E.errLine:SetTextColor(1, 1, 1, 0.4)
        elseif (tonumber(p.gv) or 0) > ns.Rules.GRAMMAR then
            E.errLine:SetText(EllesmereUI.L("Imported for a newer version; Save to activate it here."))
            E.errLine:SetTextColor(1, 1, 1, 0.4)
        elseif E.mode == "visual" then
            E.errLine:SetText("")
        else
            E.errLine:SetText(EllesmereUI.L("Example: binding:boe ilvl>=600 not has:equipset"))
            E.errLine:SetTextColor(1, 1, 1, 0.4)
        end
        E.ruleBox._brd:SetColor(1, 1, 1, 0.12)
        E.underline:Hide()
    end
    E.reset:SetShown(p.defaultRule ~= nil and not Model.IsDefault(p))
    SetSaveEnabled(not ruleErr and Trim(p.name) ~= "")
end

local function AddBag(bag, n)
    local items = E.items
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.hyperlink then
            n = n + 1
            local it = items[n]
            if not it then
                it = {}
                items[n] = it
            end
            it.link, it.itemID, it.bag, it.slot = info.hyperlink, info.itemID, bag, slot
            it.quality, it.info, it.icon = info.quality, info, info.iconFileID
        end
    end
    return n
end

-- The opener's items when it is a live bank (the bank it shows), else the bags'; returns the window they show in
local function GatherItems()
    local n, win = 0, E.win
    if win and win.key == "bank" and win.source:Live() then
        for _, b in ipairs(win.source:AllContainers()) do n = AddBag(b, n) end
    else
        local BI = Enum.BagIndex
        for _, k in ipairs(BAG_KEYS) do
            if BI[k] then n = AddBag(BI[k], n) end
        end
        win = ns.Windows.bags
    end
    local items = E.items
    for i = #items, n + 1, -1 do items[i] = nil end
    return win
end

local function CellEnter(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(self.link)
    GameTooltip:Show()
end
local function CellLeave() GameTooltip:Hide() end

local function PreviewCell(i)
    local c = E.cells[i]
    if c then return c end
    c = CreateFrame("Button", nil, E.child)
    c:SetSize(CELL - 4, CELL - 4)
    EUI.SolidTex(c, "BACKGROUND", 0, 0, 0, 0.5):SetAllPoints()
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetPoint("TOPLEFT", 1, -1)
    c.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.badge = c:CreateTexture(nil, "OVERLAY")
    c.badge:SetSize(13, 13)
    c.badge:SetPoint("BOTTOMRIGHT", -1, 1)
    c:SetScript("OnEnter", CellEnter)
    c:SetScript("OnLeave", CellLeave)
    E.cells[i] = c
    return c
end

local function EnsureItems(mgr)
    if not E.stale then return end
    E.stale = false
    Model.Classify(mgr, E.items, GatherItems())
end

local ApplySize, Layout

local function RunPreview()
    E.queued = false
    local p, mgr = E.p, Mgr()
    if not p or not p.ruled or not mgr or not E.dimmer:IsShown() then return end
    local items = E.items
    EnsureItems(mgr)
    local n = Model.Match(items, E.rule, p.block, E.ctx)
    E.countLbl:SetText(EllesmereUI.Lf("Matches: %1$d", n))
    local cats = mgr:GetCategories()
    local shown = 0
    for pass = 1, 2 do
        local want = pass == 1
        for i = 1, #items do
            local it = items[i]
            if it.match == want and it.shown then
                shown = shown + 1
                local c = PreviewCell(shown)
                c:SetPoint("TOPLEFT", ((shown - 1) % COLS) * CELL, -math.floor((shown - 1) / COLS) * CELL)
                c.icon:SetTexture(it.icon or DEFAULT_ICON)
                c.icon:SetDesaturated(not want)
                c:SetAlpha(want and 1 or 0.35)
                local cat = it.catIdx and cats[it.catIdx]
                if cat then
                    PaintIcon(c.badge, cat.icon)
                    c.badge:Show()
                else
                    c.badge:Hide()
                end
                c.link = it.link
                c:Show()
            end
        end
    end
    for i = shown + 1, #E.cells do
        E.cells[i]:Hide()
        E.cells[i].link = nil
    end
    local rows = math.max(1, math.ceil(shown / COLS))
    E.child:SetHeight(rows * CELL)
    if rows ~= E.rows then
        E.rows = rows
        ApplySize()
    end
    if E.updateThumb then E.updateThumb() end
end

local function SchedulePreview(reclassify)
    if reclassify then E.stale = true end
    if E.queued then return end
    E.queued = true
    C_Timer.After(0, RunPreview)
end

local LayoutLists

local function ListAdd(white, id)
    local p = E.p
    if not p or not id then return end
    Model.SetListed(p, id, white, true)
    LayoutLists()
    SchedulePreview()
    ApplyLive()
end

local function ListDrop(row)
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID then return false end
    ClearCursor()
    ListAdd(row.white, itemID)
    return true
end

local function ListRemove(row, itemID)
    if not E.p then return end
    Model.SetListed(E.p, itemID, row.white, false)
    GameTooltip:Hide()
    LayoutLists()
    SchedulePreview()
    ApplyLive()
end

local function ListAsk(row)
    if not ns.AskItemIDs then return end
    ns.AskItemIDs(row.white and EllesmereUI.L("Whitelist") or EllesmereUI.L("Blacklist"), function(ids)
        for _, id in ipairs(ids) do ListAdd(row.white, id) end
    end)
end

local function Hover(b, tip)
    b:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, tip) end)
    b:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
end

-- a list's row: a page of item icons (a right-click takes one off), the page switch, and + to add
local function BuildListRow(popup, white)
    local row = CreateFrame("Frame", nil, popup)
    row:SetSize(EDIT_W - PAD * 2, 24)
    row:SetFrameLevel(popup:GetFrameLevel() + 5)
    row.white, row.cells, row.page = white, {}, 0
    row.lbl = Label(row, white and EllesmereUI.L("Whitelist:") or EllesmereUI.L("Blacklist:"))
    row.lbl:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.drop = function() ListDrop(row) end
    row.remove = function(itemID) ListRemove(row, itemID) end
    local more = CreateFrame("Button", nil, row)
    more:SetSize(36, 24)
    more.text = Label(more, "", 12)
    more.text:SetPoint("CENTER")
    more:SetScript("OnClick", function()
        row.page = row.page + 1
        LayoutLists()
    end)
    Hover(more, EllesmereUI.L("Shows the next items."))
    row.more = more
    local add = CreateFrame("Button", nil, row)
    add:SetSize(24, 24)
    EUI.SolidTex(add, "BACKGROUND", 1, 1, 1, 0.05):SetAllPoints()
    EUI.MakeRoundedBorder(add, 1, 1, 1, 0.15)
    Label(add, "+", 14, 0.7):SetPoint("CENTER")
    add:SetScript("OnReceiveDrag", row.drop)
    add:SetScript("OnClick", function() if not ListDrop(row) then ListAsk(row) end end)
    Hover(add, white and EllesmereUI.L("Items this category always takes. Drop an item here, or click to add item IDs.")
        or EllesmereUI.L("Items this category never takes. Drop an item here, or click to add item IDs."))
    row.add = add
    return row
end

local function LayoutList(row, x)
    local p = E.p
    local ids = {}
    for id in pairs(row.white and p.white or p.block) do ids[#ids + 1] = id end
    table.sort(ids)
    local pages = math.max(1, math.ceil(#ids / LIST_PAGE))
    if row.page >= pages then row.page = 0 end
    local first = row.page * LIST_PAGE
    local prev
    for i = 1, LIST_PAGE do
        local id = ids[first + i]
        local c = row.cells[i]
        if id and not c then
            c = UI.ItemCell(row, 24, EllesmereUI.L("Right-click to remove it from the list."), row.remove, row.drop)
            row.cells[i] = c
        end
        if c then
            c.itemID = id
            if id then
                c.icon:SetTexture(C_Item.GetItemIconByID(id) or DEFAULT_ICON)
                c:ClearAllPoints()
                if prev then c:SetPoint("LEFT", prev, "RIGHT", 4, 0) else c:SetPoint("LEFT", row, "LEFT", x, 0) end
                c:Show()
                prev = c
            else
                c:Hide()
            end
        end
    end
    row.more:SetShown(pages > 1)
    row.more.text:SetText((row.page + 1) .. "/" .. pages)
    row.more:ClearAllPoints()
    row.more:SetPoint("LEFT", prev or row, prev and "RIGHT" or "LEFT", prev and 4 or x, 0)
    row.add:ClearAllPoints()
    row.add:SetPoint("LEFT", pages > 1 and row.more or prev or row, (pages > 1 or prev) and "RIGHT" or "LEFT",
        (pages > 1 or prev) and 6 or x, 0)
end

function LayoutLists()
    local p = E.p
    if not p then return end
    local x = math.max(E.whiteRow.lbl:GetStringWidth(), E.blackRow.lbl:GetStringWidth()) + 10
    if p.whiteOK then LayoutList(E.whiteRow, x) end
    if p.blackOK then LayoutList(E.blackRow, x) end
end

local function Save()
    local p, opts, mgr = E.p, E.opts or {}, Mgr()
    if not p or not mgr or ns.CategoryEditBlocked() then return end
    local key, err = Model.Commit(mgr, p, E.win)
    if not key then
        if err then
            E.errLine:SetText(Model.ErrorText(err, p.rule))
            E.errLine:SetTextColor(1, 0.35, 0.35, 1)
        end
        return
    end
    p.saved = true
    local onSave = opts.onSave
    Close()
    RefreshWindows(p.regroup)
    if onSave then onSave(key) end
end

local function PickIcon()
    local p = E.p
    if not p then return end
    local lead, atlas
    if p.key then lead, atlas = ns.CategoryIconLead(p.key) end
    local cur = p.icon or p.iconLent
    E.pickHandle = EUI.ShowIconPicker({
        title = EllesmereUI.L("Change Icon"),
        current = ns.IconIsAtlas(cur) and cur or EUI.ClientIcon(cur),
        lead = lead or {},
        atlas = atlas,
        customID = true,
        onPick = function(icon)
            if not E.p then return end
            icon = ns.NormalizePickedIcon(icon, atlas)
            E.p.icon = icon
            PaintIcon(E.iconTex, icon)
            ApplyLive()
        end,
    })
end

function ns.LiftMenu(dd, popup)
    dd:HookScript("OnClick", function(self)
        local m = self._ddMenu
        if not m or not popup then return end
        local parent = m:GetParent() or UIParent
        m:SetScale(popup:GetEffectiveScale() / parent:GetEffectiveScale())
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        m:SetFrameLevel(popup:GetFrameLevel() + 40)
    end)
    return dd
end

local function BuildDD(popup, values, order, get, set)
    local dd = EUI.BuildDropdownControl(popup, 130, popup:GetFrameLevel() + 5, values, order, get, set)
    dd._draft = true
    return ns.LiftMenu(dd, popup)
end

local function BuildPriority(popup)
    return BuildDD(popup, PrioLabels(), { 1, 2, 3, 4, 5 },
        function() return E.p and E.p.prio or NewPrio() end,
        function(v) if E.p then E.p.prio = v; ApplyLive() end end)
end

local function BuildSort(popup)
    return BuildDD(popup, ns.SortLabels(), ns.SORT_MODES,
        function() return E.p and E.p.sort or "default" end,
        function(v) if E.p then E.p.sort = v ~= "default" and v or nil; ApplyLive() end end)
end

local function PaintSwatch()
    local c = E.p and E.p.color
    E.swatchFill:SetColorTexture(c and c.r or 1, c and c.g or 1, c and c.b or 1, 1)
end

-- the name's color, as a draft: cancel puts the color it opened on back
local function PickColor()
    local p = E.p
    if not p or InCombatLockdown() then return end
    EUI:EnsureLoaded()
    if not EUI.ShowColorPicker then return end
    local was = p.color
    local function Set(c)
        if E.p ~= p then return end
        p.color = c
        PaintSwatch()
        ApplyLive()
    end
    EUI:ShowColorPicker({
        r = was and was.r or 1, g = was and was.g or 1, b = was and was.b or 1,
        hasOpacity = false,
        swatchFunc = function()
            local picker = EUI._colorPickerPopup
            if picker then
                local r, g, b = picker:GetColorRGB()
                Set({ r = r, g = g, b = b })
            end
        end,
        cancelFunc = function() Set(was) end,
        reset = { color = function() return 1, 1, 1 end, onReset = function() Set(nil) end },
    }, E.swatch)
    E.colorPicker = EUI._colorPickerPopup
end

local function BuildSwatch(popup, anchor)
    local b = CreateFrame("Button", nil, popup)
    b:SetSize(18, 18)
    b:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    E.swatchFill = b:CreateTexture(nil, "ARTWORK")
    E.swatchFill:SetAllPoints()
    EUI.MakeRoundedBorder(b, 1, 1, 1, 0.4, E.swatchFill)
    b:SetScript("OnClick", function(_, button)
        if button ~= "RightButton" then return PickColor() end
        if E.p then
            E.p.color = nil
            PaintSwatch()
            ApplyLive()
        end
    end)
    b:SetScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("The color of its name. Right-click to reset it."))
    end)
    b:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    return b
end

local function BuildGroupBy(popup)
    local values, order = Model.GroupByChoices()
    return BuildDD(popup, values, order,
        function() return E.p and E.p.groupBy or "default" end,
        function(v) if E.p then E.p.groupBy = v ~= "default" and v or nil; ApplyLive() end end)
end

-- a checkbox for the draft's boolean field (b.get, b.set and b.tip can be swapped)
local function BuildCheck(popup, label, field, tip)
    local b = CreateFrame("Button", nil, popup)
    b:SetHeight(20)
    b:SetFrameLevel(popup:GetFrameLevel() + 5)
    local box, _, _, apply = EUI.BuildCheckboxControl(b, b:GetFrameLevel() + 1, EUI.PP)
    box:SetPoint("LEFT", b, "LEFT", 0, 0)
    b._lbl = Label(b, label)
    b._lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
    b.get = function() return E.p ~= nil and E.p[field] == true end
    b.set = function() E.p[field] = not E.p[field] end
    b.tip = tip
    local hover = false
    function b.Paint()
        apply(b.get(), hover)
        b:SetWidth(26 + b._lbl:GetStringWidth())
    end
    b:SetScript("OnClick", function()
        if not E.p then return end
        b.set()
        b.Paint()
        ApplyLive()
    end)
    b:SetScript("OnEnter", function(self)
        hover = true
        b.Paint()
        local text = b.tip and b.tip()
        if text then EUI.ShowWidgetTooltip(self, text) end
    end)
    b:SetScript("OnLeave", function()
        hover = false
        b.Paint()
        EUI.HideWidgetTooltip()
    end)
    return b
end

local SUG_W, SUG_ROW_H = 240, 20

local function SuggestShown()
    return E.sug ~= nil and E.sug.frame:IsShown()
end

local function HideSuggest()
    local S = E.sug
    if not S then return end
    S.frame:Hide()
    S.list, S.sel = nil, 0
end

local function SuggestRow(i)
    local S = E.sug
    local row = S.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, S.frame)
    row:SetSize(SUG_W - 2, SUG_ROW_H)
    row:SetPoint("TOPLEFT", S.frame, "TOPLEFT", 1, -1 - (i - 1) * SUG_ROW_H)
    row.hl = EUI.SolidTex(row, "BACKGROUND", 1, 1, 1, 0.14)
    row.hl:SetAllPoints()
    row.name = EUI.MakeFont(row, 12, nil, 1, 1, 1, 1)
    row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.count = EUI.MakeFont(row, 12, nil, 1, 1, 1, 0.5)
    row.count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    S.rows[i] = row
    return row
end

local function PaintSuggestSel()
    local S = E.sug
    for i = 1, #S.rows do S.rows[i].hl:SetShown(i == S.sel) end
end

local function SuggestCount(test)
    local p = E.p
    if not test or not p then return nil end
    local Rules = ns.Rules
    local ok, rule = pcall(Rules.Compile, test, Rules.GRAMMAR)
    if not ok or not rule then return nil end
    return Model.Count(E.items, rule, p.block, E.ctx)
end

local function UpdateSuggest()
    local S, box, p = E.sug, E.ruleBox, E.p
    S.queued = false
    local mgr = Mgr()
    if not p or not p.user or not mgr or not E.dimmer:IsShown() or not box:HasFocus() then return HideSuggest() end
    local list = Model.Candidates(box:GetText(), box:GetCursorPosition())
    if #list == 0 then return HideSuggest() end
    EnsureItems(mgr)
    S.list = list
    local labels = S.labels
    local same = S.frame:IsShown() and #labels == #list
    for i = 1, #list do
        if labels[i] ~= list[i].label then
            same = false
            labels[i] = list[i].label
        end
    end
    for i = #labels, #list + 1, -1 do labels[i] = nil end
    if not same then S.sel = list[1].kind == "op" and 0 or 1 end
    for i = 1, #list do
        local row = SuggestRow(i)
        local n = SuggestCount(list[i].test)
        row.name:SetText(list[i].label)
        row.count:SetText(n and tostring(n) or "")
        row:Show()
    end
    for i = #list + 1, #S.rows do S.rows[i]:Hide() end
    PaintSuggestSel()
    S.frame:SetSize(SUG_W, #list * SUG_ROW_H + 2)
    local x = math.max(0, math.min(S.x or 0, box:GetWidth() - SUG_W))
    S.frame:ClearAllPoints()
    S.frame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", x, -2)
    S.frame:Show()
end

local function QueueSuggest()
    local S = E.sug
    if not S or S.queued then return end
    S.queued = true
    C_Timer.After(0, UpdateSuggest)
end

local function AcceptSuggest()
    local S, box = E.sug, E.ruleBox
    local c = S.list and S.list[S.sel > 0 and S.sel or 1]
    if not c then return end
    HideSuggest()
    local text, caret = Model.Accept(box:GetText(), box:GetCursorPosition(), c)
    box:SetText(text)
    box:SetCursorPosition(caret)
end

local function BuildSuggest(box, dimmer, popup)
    local f = CreateFrame("Frame", nil, popup)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    EUI.SolidTex(f, "BACKGROUND", 0.08, 0.08, 0.09, 0.98):SetAllPoints()
    EUI.MakeRoundedBorder(f, 1, 1, 1, 0.2)
    f:Hide()
    E.sug = { frame = f, rows = {}, sel = 0, labels = {} }
    box:SetScript("OnCursorChanged", function(_, x)
        E.sug.x = x
        if E.sug.armed then QueueSuggest() end
        ShowBrackets()
    end)
    box:SetScript("OnEscapePressed", function(self)
        if SuggestShown() then HideSuggest() else self:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function(self)
        if SuggestShown() and E.sug.sel > 0 then
            AcceptSuggest()
        else
            HideSuggest()
            self:ClearFocus()
        end
    end)
    box:SetScript("OnTabPressed", function()
        if SuggestShown() then AcceptSuggest() end
    end)
    box:SetScript("OnArrowPressed", function(_, key)
        local S = E.sug
        if not SuggestShown() or (key ~= "UP" and key ~= "DOWN") then return end
        local n = #S.list
        local d = key == "DOWN" and 1 or -1
        S.sel = S.sel == 0 and (d == 1 and 1 or n) or (S.sel - 1 + d) % n + 1
        PaintSuggestSel()
    end)
    local function Disarm()
        E.sug.armed = false
        HideSuggest()
    end
    box:SetScript("OnEditFocusLost", Disarm)
    box:HookScript("OnEditFocusLost", ShowBrackets)
    dimmer:HookScript("OnHide", Disarm)
end

-- The preview grows with its rows up to a cap, then scrolls
function ApplySize()
    local p = E.p
    local visual = E.mode == "visual"
    local rows = math.min(E.rows or 1, visual and VISUAL_ROWS or PREVIEW_ROWS)
    local top = (E.top or 0) + RULE_PREVIEW + (visual and VISUAL_EXTRA or 0)
    EUI.PanelPP.Size(E.popup, EDIT_W, p and p.ruled and top + rows * CELL + 64 or (E.top or 0) + NOTE_H)
end

local function ModeBlock(k)
    local p = E.p
    if not p then return nil end
    return Model.ModeBlock(E.mode or "text", k, p.rule, E.builderBad)
end

local function ApplyMode()
    local p = E.p
    local visual = E.mode == "visual"
    local dy = visual and VISUAL_EXTRA or 0
    E.ruleLbl:SetShown(not visual)
    E.ruleBox:SetShown(not visual)
    if E.builder then E.builder.frame:SetShown(visual) end
    E.errLine:SetPoint("TOPLEFT", visual and E.builder.frame or E.ruleBox, "BOTTOMLEFT", 0, -6)
    local top = (E.top or 0) + RULE_PREVIEW + dy
    E.countLbl:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -(top - 22))
    E.sf:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -top)
    ApplySize()
    Validate()
end

local function OnBuilderChange(ast, ok)
    local p = E.p
    if not p or E.mode ~= "visual" then return end
    E.builderBad = not ok
    if ok then p.rule = ast and ns.Rules.ToText(ast) or "" end
    Validate()
    SchedulePreview()
    ApplySoon()
end

local function EnsureBuilder()
    if not E.builder then
        local B = ns.RuleBuilder.Attach(E.ruleArea, OnBuilderChange, E.popup, EDIT_W - PAD * 2, BUILDER_H)
        B.frame:SetPoint("TOPLEFT", E.ruleArea, "TOPLEFT", PAD, -BUILDER_TOP)
        E.builder = B
    end
    return E.builder
end

local function SetMode(k)
    local p = E.p
    if not p or k == E.mode or ModeBlock(k) then return end
    if k == "visual" then
        local ast = Trim(p.rule) ~= "" and ns.Rules.Parse(p.rule) or nil
        local B = EnsureBuilder()
        if not B or not B:SetAST(ast) then return end
        HideSuggest()
        E.ruleBox:ClearFocus()
        E.mode = "visual"
        p.rule = ast and ns.Rules.ToText(ast) or ""
    else
        E.builder:ClearFocus()
        E.mode = "text"
        E.ruleBox:SetText(Model.Escape(p.rule))
    end
    E.builderBad = false
    ApplyMode()
    SchedulePreview()
end

local function ResetRule()
    local p = E.p
    if not (p and p.defaultRule) then return end
    E.sug.armed = false
    HideSuggest()
    E.ruleBox:SetText(Model.Escape(p.defaultRule))
    p.rule = p.defaultRule
    if E.mode == "visual" then
        E.builderBad = not E.builder:SetAST(ns.Rules.Parse(p.rule))
    end
    Validate()
    SchedulePreview()
    ApplyLive()
end

-- a list rename rewrote the draft's rule
function Model.onDraftRule()
    local p = E.p
    if not (p and E.dimmer and E.dimmer:IsShown()) then return end
    if E.mode == "visual" and E.builder then
        E.builderBad = not E.builder:SetAST(ns.Rules.Parse(p.rule))
    else
        E.ruleBox:SetText(Model.Escape(p.rule))
    end
    Validate()
    SchedulePreview()
end

local function Build()
    local dimmer, popup
    dimmer, popup, E.title = UI.Shell("EUIBagsRuleEditor", EDIT_W, EDIT_H, 0.2, Close)
    E.dimmer, E.popup = dimmer, popup

    UI.Movable(popup)

    local iconBtn = CreateFrame("Button", nil, popup)
    E.iconBtn = iconBtn
    iconBtn:SetSize(30, 30)
    iconBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -50)
    EUI.SolidTex(iconBtn, "BACKGROUND", 0, 0, 0, 0.5):SetAllPoints()
    E.iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    E.iconTex:SetPoint("TOPLEFT", 1, -1)
    E.iconTex:SetPoint("BOTTOMRIGHT", -1, 1)
    iconBtn:SetScript("OnClick", PickIcon)
    iconBtn:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, EllesmereUI.L("Change Icon")) end)
    iconBtn:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)

    E.swatch = BuildSwatch(popup, iconBtn)
    local nameLbl = Label(popup, EllesmereUI.L("Name"))
    nameLbl:SetPoint("LEFT", E.swatch, "RIGHT", 12, 0)
    E.nameBox = ns.MakeRuleBox(popup, 200, 28, 30)
    E.nameBox:SetPoint("LEFT", nameLbl, "RIGHT", 8, 0)
    E.nameBox:SetPoint("RIGHT", popup, "TOPRIGHT", -(PAD + 130 + 8 + 60 + 16), -65)
    E.nameLock = CreateFrame("Frame", nil, popup)
    E.nameLock:SetAllPoints(E.nameBox)
    E.nameLock:SetFrameLevel(E.nameBox:GetFrameLevel() + 5)
    E.nameLock:EnableMouse(true)
    E.nameLock:SetScript("OnEnter", function(self)
        if E.p and E.p.nameTip then EUI.ShowWidgetTooltip(self, E.p.nameTip) end
    end)
    E.nameLock:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    E.nameLock:Hide()
    E.nameBox:SetScript("OnTextChanged", function(self)
        if E.p then
            E.p.name = self:GetText()
            Validate()
            ApplySoon()
        end
    end)

    E.prioDD = BuildPriority(popup)
    E.prioDD:SetPoint("RIGHT", popup, "TOPRIGHT", -PAD, -65)
    E.prioLbl = Label(popup, EllesmereUI.L("Priority"))
    E.prioLbl:SetPoint("RIGHT", E.prioDD, "LEFT", -8, 0)
    E.prioDD:HookScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Higher priority wins. With equal priority, your own categories beat built-in ones, and an older category beats a newer one."))
    end)
    E.prioDD:HookScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    E.groupByDD = BuildGroupBy(popup)
    E.groupByLbl = Label(popup, EllesmereUI.L("Group By"))
    E.groupByLbl:SetPoint("RIGHT", E.groupByDD, "LEFT", -8, 0)
    E.sortDD = BuildSort(popup)
    E.sortLbl = Label(popup, EllesmereUI.L("Sort By"))
    E.sortLbl:SetPoint("RIGHT", E.sortDD, "LEFT", -8, 0)
    E.protect = BuildCheck(popup, EllesmereUI.L("Protect Its Items"), "protect", ns.ProtectCategoryTip)
    E.gear = BuildCheck(popup, EllesmereUI.L("Keep Gear per Character"), "perChar", function()
        return EllesmereUI.L("Weapons and armor you assign to this category are kept per character. Other items stay shared.")
    end)
    E.empty = BuildCheck(popup, "", "empty", function()
        return E.p and E.p.emptyWant == "show" and EllesmereUI.L("Keeps this category showing while it holds nothing.")
            or EllesmereUI.L("Takes this category out while it holds nothing.")
    end)
    E.hide = BuildCheck(popup, EllesmereUI.L("Hide Items in Their Categories"), "hide", function()
        if E.p and E.p.hideKey == "bagHideRecentInCategories" then
            return EllesmereUI.L("Recent items show only under Recent Items until they stop being recent.")
        end
        local bank = E.win and E.win.key ~= "bags"
        local tip = bank and EllesmereUI.L("Pinned items show only under Pinned Items. With Show in All Bank Tabs on, All Bank Tabs keeps them in their tabs, dimmed.")
            or EllesmereUI.L("Pinned items show only under Pinned Items, and leave Recent Items too. With Show in All Bags on, All Bags keeps them in their bags, dimmed.")
        return ns.SyncTip and ns.SyncTip("categories", tip, bank) or tip
    end)
    E.switchBtns = {}
    local layoutLabels = { _noLoc = true }
    local layoutOrder = {}
    for i, l in ipairs(ns.SET_LAYOUTS or {}) do layoutLabels[l[1]], layoutOrder[i] = EllesmereUI.L(l[2]), l[1] end
    E.layoutDD = BuildDD(popup, layoutLabels, layoutOrder,
        function() return E.p and E.p.layout or "one" end,
        function(v) if E.p then E.p.layout = v; ApplyLive() end end)
    E.layoutLbl = Label(popup, EllesmereUI.L("Item Set Gear"))
    E.layoutDD:SetPoint("LEFT", E.layoutLbl, "RIGHT", 8, 0)
    E.layoutDD:HookScript("OnEnter", function(self)
        local tip = EllesmereUI.L("Gear in several sets goes to the first one.")
        EUI.ShowWidgetTooltip(self, ns.SyncTip and ns.SyncTip("categories", tip, E.win and E.win.key ~= "bags") or tip)
    end)
    E.layoutDD:HookScript("OnLeave", function() EUI.HideWidgetTooltip() end)
    E.whiteRow = BuildListRow(popup, true)
    E.blackRow = BuildListRow(popup, false)

    E.builtinNote = Label(popup, EllesmereUI.L("Built-in categories match items by fixed rules."), 12, 0.5)
    E.builtinNote:SetWidth(EDIT_W - PAD * 2)
    E.builtinNote:SetJustifyH("LEFT")

    local ruleArea = CreateFrame("Frame", nil, popup)
    ruleArea:SetPoint("TOPLEFT", popup, "TOPLEFT", 0, -88)
    ruleArea:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", 0, 60)
    E.ruleArea = ruleArea

    local modeLabels = { text = EllesmereUI.L("Text"), visual = EllesmereUI.L("Visual") }
    local mode, _, modeRefresh = EUI.BuildSegmentedControl({
        parent = ruleArea, keys = { "text", "visual" }, labels = modeLabels, autoWidth = true, height = 28,
        square = true, undo = false,
        getChecked = function(k) return (E.mode or "text") == k end,
        onToggle = function(k) SetMode(k) end,
        isDisabled = function(k) return ModeBlock(k) ~= nil end,
        disabledTip = function(k) return ModeBlock(k) end,
    })
    mode:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD + 50, -2)
    mode:SetFrameLevel(ruleArea:GetFrameLevel() + 5)
    Label(ruleArea, EllesmereUI.L("Editor")):SetPoint("LEFT", mode, "LEFT", -50, 0)
    E.modeRefresh = modeRefresh

    local ruleLbl = Label(ruleArea, EllesmereUI.L("Rule"))
    ruleLbl:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD, -48)
    E.ruleLbl = ruleLbl
    E.ruleBox = ns.MakeRuleBox(ruleArea, EDIT_W - PAD * 2 - 50, 28, ns.Rules.MAX_LEN)
    E.ruleBox:SetPoint("LEFT", ruleLbl, "LEFT", 50, 0)
    E.ruleBox:SetScript("OnTextChanged", function(self, userInput)
        if not E.p then return end
        E.p.rule = Model.Unescape(self:GetText())
        Validate()
        SchedulePreview()
        ApplySoon()
        if userInput then E.sug.armed = true end
        if E.sug.armed then QueueSuggest() end
    end)
    BuildSuggest(E.ruleBox, dimmer, popup)
    E.underline = E.ruleBox:CreateTexture(nil, "OVERLAY")
    E.underline:SetColorTexture(1, 0.3, 0.3, 0.9)
    E.underline:Hide()
    E.measure = E.ruleBox:CreateFontString(nil, "OVERLAY")
    E.measure:SetFont(EUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 13, "")
    E.measure:SetAlpha(0)

    E.errLine = Label(ruleArea, "", 12)
    E.errLine:SetPoint("TOPLEFT", E.ruleBox, "BOTTOMLEFT", 0, -6)
    E.errLine:SetPoint("RIGHT", ruleArea, "RIGHT", -PAD, 0)
    E.errLine:SetJustifyH("LEFT")
    E.errLine:SetWordWrap(false)

    E.reset = UI.Button(ruleArea, EllesmereUI.L("Reset to Default"), false, "TOPLEFT", E.errLine, "BOTTOMLEFT", 0, -8)
    E.reset:SetScript("OnClick", ResetRule)
    E.reset:Hide()

    E.countLbl = Label(ruleArea, "", 13, 0.8)
    local sf = CreateFrame("ScrollFrame", nil, ruleArea)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 64)
    E.sf = sf
    E.child = CreateFrame("Frame", nil, sf)
    E.child:SetSize(COLS * CELL, CELL)
    sf:SetScrollChild(E.child)
    E.updateThumb = EUI.AttachSmoothScrollbar(sf, { step = CELL, child = E.child })

    E.save = UI.Button(popup, EllesmereUI.L("Save"), true, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -PAD, 18)
    E.save:SetScript("OnClick", Save)
    E.cancel = UI.Button(popup, EllesmereUI.L("Cancel"), false, "RIGHT", E.save, "LEFT", -12, 0)
    E.cancel:SetScript("OnClick", Close)
    E.export = UI.Button(popup, EllesmereUI.L("Export"), false, "BOTTOMLEFT", popup, "BOTTOMLEFT", PAD, 18)
    E.export:SetScript("OnClick", function()
        local key = E.p and E.p.key
        if key then ns.ShowRuleCatExport({ key }, E.win) end
    end)
    E.lists = UI.Button(popup, EllesmereUI.L("Lists..."), false, "BOTTOMLEFT", popup, "BOTTOMLEFT", PAD, 18)
    E.lists:SetScript("OnClick", function()
        if not E.p then return end
        ns.ShowItemLists(E.popup, E.dimmer, function()
            if not (E.dimmer:IsShown() and E.p) then return end
            if E.mode == "visual" and E.builder then E.builder:Layout() end
            Validate()
            SchedulePreview()
        end, nil, Model.ListSession(E.p))
    end)
    E.lists:SetScript("OnEnter", function(self)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Named item lists that rules can test with the list field."))
    end)
    E.lists:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)

    local function OnDataChanged()
        if E.dimmer:IsShown() and E.p and E.p.ruled then SchedulePreview(true) end
        if SuggestShown() then QueueSuggest() end
    end
    ns.Rules.OnChanged(OnDataChanged)
    local ev = CreateFrame("Frame")
    ev:SetScript("OnEvent", OnDataChanged)
    dimmer:HookScript("OnShow", function() ev:RegisterEvent("BAG_UPDATE_DELAYED") end)
    dimmer:HookScript("OnHide", function()
        ev:UnregisterEvent("BAG_UPDATE_DELAYED")
        if E.p then Close() end
    end)
    dimmer:Hide()
end

-- below the name: one row each for sort and group by, the checkboxes and each list, when shown
function Layout(p)
    local popup, y = E.popup, -88
    E.groupByLbl:SetShown(p.gbOK)
    E.groupByDD:SetShown(p.gbOK)
    E.sortLbl:SetShown(p.sortOK)
    E.sortDD:SetShown(p.sortOK)
    if p.gbOK or p.sortOK then
        E.groupByDD:ClearAllPoints()
        E.groupByDD:SetPoint("RIGHT", popup, "TOPRIGHT", -PAD, y - BAND / 2)
        E.sortDD:ClearAllPoints()
        if p.gbOK then
            E.sortDD:SetPoint("RIGHT", E.groupByLbl, "LEFT", -24, 0)
        else
            E.sortDD:SetPoint("RIGHT", popup, "TOPRIGHT", -PAD, y - BAND / 2)
        end
        if E.groupByDD._refreshLabel then E.groupByDD._refreshLabel() end
        if E.sortDD._refreshLabel then E.sortDD._refreshLabel() end
        y = y - BAND
    end
    E.layoutLbl:SetShown(p.layoutOK == true)
    E.layoutDD:SetShown(p.layoutOK == true)
    if p.layoutOK then
        E.layoutLbl:ClearAllPoints()
        E.layoutLbl:SetPoint("LEFT", popup, "TOPLEFT", PAD, y - BAND / 2)
        if E.layoutDD._refreshLabel then E.layoutDD._refreshLabel() end
        y = y - BAND
    end
    local checks = { { E.protect, p.protOK }, { E.gear, p.gearOK }, { E.empty, p.emptyOK }, { E.hide, p.hideKey ~= nil } }
    for _, b in ipairs(E.switchBtns) do b:Hide() end
    for i, sw in ipairs(p.switches or {}) do
        local b = E.switchBtns[i] or BuildCheck(popup, "")
        E.switchBtns[i] = b
        b._lbl:SetText(sw.label)
        b.get = function() return E.p ~= nil and E.p.sw[sw.key] == true end
        b.set = function() E.p.sw[sw.key] = not (E.p.sw[sw.key] == true) end
        b.tip = function() return sw.tip end
        checks[#checks + 1] = { b, true }
    end
    -- the checkboxes flow left to right and wrap to a new row
    local prev, rowW, maxW = nil, 0, EDIT_W - PAD * 2
    for _, c in ipairs(checks) do
        local b, on = c[1], c[2] == true
        b:SetShown(on)
        b:ClearAllPoints()
        if on then
            b.Paint()
            local w = b:GetWidth()
            if prev and rowW + 20 + w <= maxW then
                b:SetPoint("LEFT", prev, "RIGHT", 20, 0)
                rowW = rowW + 20 + w
            else
                if prev then y = y - BAND end
                b:SetPoint("LEFT", popup, "TOPLEFT", PAD, y - BAND / 2)
                rowW = w
            end
            prev = b
        end
    end
    if prev then y = y - BAND end
    for _, r in ipairs({ { E.whiteRow, p.whiteOK }, { E.blackRow, p.blackOK } }) do
        local row, on = r[1], r[2] == true
        row:SetShown(on)
        row.page = 0
        if on then
            row:ClearAllPoints()
            row:SetPoint("LEFT", popup, "TOPLEFT", PAD, y - BAND / 2)
            y = y - BAND
        end
    end
    LayoutLists()
    E.top = -y
    E.ruleArea:SetPoint("TOPLEFT", popup, "TOPLEFT", 0, y)
    E.builtinNote:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, y - 14)
end

-- catKey nil: a new category. opts: name, icon, onSave(key), visual (open in the builder).
function ns.OpenRuleEditor(catKey, opts)
    opts = opts or {}
    if ns.CategoryEditBlocked() then return end
    local mgr = Mgr()
    if not mgr then return end
    if not (EUI.BuildDropdownControl and EUI.BuildVisOptsCBDropdown and EUI.BuildSegmentedControl) then
        if not EUI.EnsureOptionsLoaded() then return end
        EUI:EnsureLoaded()
        if not (EUI.BuildDropdownControl and EUI.BuildVisOptsCBDropdown and EUI.BuildSegmentedControl) then return end
    end
    if E.p then Close() end
    local p = Model.Pending(mgr, catKey, opts, curWin)
    if not p then return end
    if not E.dimmer then Build() end
    E.p, E.opts, E.win, E.opening = p, opts, curWin, true
    Model.open = p

    if p.group then
        E.title:SetText(EllesmereUI.L("Edit Group"))
    else
        E.title:SetText(catKey and EllesmereUI.L("Edit Category") or EllesmereUI.L("New Category"))
    end
    E.iconBtn:SetShown(p.iconOK == true)
    E.swatch:ClearAllPoints()
    if p.iconOK then
        E.swatch:SetPoint("LEFT", E.iconBtn, "RIGHT", 10, 0)
    else
        E.swatch:SetPoint("LEFT", E.popup, "TOPLEFT", PAD, -65)
    end
    local nameLocked = not p.nameOK
    E.nameBox:ClearFocus()
    E.nameBox:SetEnabled(not nameLocked)
    E.nameBox:SetAlpha(nameLocked and 0.5 or 1)
    E.nameLock:SetShown(nameLocked)
    PaintIcon(E.iconTex, p.icon or p.iconLent)
    E.nameBox:SetText(p.name)
    p.name = E.nameBox:GetText()
    p.orig.name = p.name
    E.prioLbl:SetShown(p.prioOK)
    E.prioDD:SetShown(p.prioOK)
    if E.prioDD._refreshLabel then E.prioDD._refreshLabel() end
    PaintSwatch()
    E.empty._lbl:SetText(p.emptyWant == "show" and EllesmereUI.L("Show When Empty") or EllesmereUI.L("Hide When Empty"))
    Layout(p)
    E.ruleArea:SetShown(p.ruled)
    E.builtinNote:SetShown(not p.ruled and p.noteOK == true)
    E.mode, E.builderBad = "text", false
    ApplyMode()
    E.save._resetAnim()
    E.cancel._resetAnim()
    E.export._resetAnim()
    E.reset._resetAnim()
    E.export:SetShown(p.user and catKey ~= nil)
    E.lists:SetShown(p.ruled)
    E.lists:ClearAllPoints()
    if E.export:IsShown() then
        E.lists:SetPoint("LEFT", E.export, "RIGHT", 12, 0)
    else
        E.lists:SetPoint("BOTTOMLEFT", E.popup, "BOTTOMLEFT", PAD, 18)
    end
    E.ruleBox:SetText(Model.Escape(p.rule))
    E.opening = nil
    E.dimmer:SetFrameLevel(100)
    E.dimmer:Show()
    Validate()
    if p.ruled then
        E.countLbl:SetText("")
        SchedulePreview(true)
        if catKey then E.ruleBox:SetFocus() else E.nameBox:SetFocus() end
        if opts.visual then SetMode("visual") end
    end
end

function ns.AddRuleMenuEntries(root, cat)
    local key = cat._defaultName
    root:CreateButton(EllesmereUI.L("Edit Category..."), ns.WinLater(function() ns.OpenRuleEditor(key) end))
end
