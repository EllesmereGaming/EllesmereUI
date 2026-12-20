if EUI_CLIENT_BLOCKED then return end
local ns = select(2, ...)
local Model = ns.RuleEditorModel
local DEFAULT_ICON, NewPrio, Trim, MapCaret = Model.DEFAULT_ICON, Model.NewPrio, Model.Trim, Model.MapCaret

local I = ns._bagsInternals
if not I or I.broken then return end

local EUI = EllesmereUI
local EDIT_W, EDIT_H, H_BUILTIN = 640, 530, 236
local PAD, CELL, COLS, PREVIEW_TOP, PREVIEW_ROWS, VISUAL_ROWS = 20, 34, 17, 262, 10, 5
local MAX_BLOCKED = 10
local BUILDER_TOP, BUILDER_H, VISUAL_EXTRA = 40, 270, 241
local BAG_KEYS = { "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4", "ReagentBag" }
local E = { items = {}, ctx = {}, cells = {}, blockCells = {} }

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

local function Close()
    if not E.dimmer then return end
    E.dimmer:Hide()
    E.nameBox:ClearFocus()
    E.ruleBox:ClearFocus()
    if E.builder then E.builder:ClearFocus() end
    GameTooltip:Hide()
    if E.pickHandle then EUI.CloseIconPicker(E.pickHandle) end
    E.p, E.opts, E.pickHandle = nil, nil, nil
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

local ApplySize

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

local LayoutBlocked

local function Unblock(itemID)
    if not E.p then return end
    E.p.block[itemID] = nil
    GameTooltip:Hide()
    LayoutBlocked()
    SchedulePreview()
end

local function DropBlocked()
    local p = E.p
    local kind, itemID = GetCursorInfo()
    if not p or kind ~= "item" or not itemID then return end
    p.block[itemID] = true
    ClearCursor()
    LayoutBlocked()
    SchedulePreview()
end

function LayoutBlocked()
    local ids = {}
    for id in pairs(E.p.block) do ids[#ids + 1] = id end
    table.sort(ids)
    local prev
    for i = 1, MAX_BLOCKED do
        local b = E.blockCells[i]
        local id = ids[i]
        if id and not b then
            b = UI.ItemCell(E.ruleArea, 24, EllesmereUI.L("Right-click to stop ignoring it."), Unblock)
            E.blockCells[i] = b
        end
        if b then
            b.itemID = id
            if id then
                b.icon:SetTexture(C_Item.GetItemIconByID(id) or DEFAULT_ICON)
                b:ClearAllPoints()
                b:SetPoint("LEFT", prev or E.blockLbl, "RIGHT", prev and 4 or 10, 0)
                b:Show()
                prev = b
            else
                b:Hide()
            end
        end
    end
    E.blockMore:SetShown(#ids > MAX_BLOCKED)
    E.blockMore:SetText("+" .. (#ids - MAX_BLOCKED))
    E.blockMore:ClearAllPoints()
    E.blockMore:SetPoint("LEFT", prev or E.blockLbl, "RIGHT", 6, 0)
    E.drop:ClearAllPoints()
    E.drop:SetPoint("LEFT", #ids > MAX_BLOCKED and E.blockMore or prev or E.blockLbl, "RIGHT", prev and 8 or 10, 0)
end

local function Save()
    local p, opts, mgr = E.p, E.opts or {}, Mgr()
    if not p or not mgr or ns.CategoryEditBlocked() then return end
    local regroup = p.gbOK and p.groupBy ~= p.orig.groupBy
    local key, err = Model.Commit(mgr, p, E.win)
    if not key then
        if err then
            E.errLine:SetText(Model.ErrorText(err, p.rule))
            E.errLine:SetTextColor(1, 0.35, 0.35, 1)
        end
        return
    end
    local onSave = opts.onSave
    Close()
    if regroup then
        ns.Hold.ReleaseAll()
    end
    ns.EachWindowFrame("RefreshInventory")
    if onSave then onSave(key) end
end

local function PickIcon()
    local p = E.p
    if not p then return end
    local lead, atlas
    if p.key then lead, atlas = ns.CategoryIconLead(p.key) end
    E.pickHandle = EUI.ShowIconPicker({
        title = EllesmereUI.L("Change Icon"),
        current = ns.IconIsAtlas(p.icon) and p.icon or EUI.ClientIcon(p.icon),
        lead = lead or {},
        atlas = atlas,
        customID = true,
        onPick = function(icon)
            if not E.p then return end
            icon = ns.NormalizePickedIcon(icon, atlas)
            E.p.icon = icon
            PaintIcon(E.iconTex, icon)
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
        function(v) if E.p then E.p.prio = v end end)
end

local function BuildGroupBy(popup)
    local values, order = Model.GroupByChoices()
    return BuildDD(popup, values, order,
        function() return E.p and E.p.groupBy or "default" end,
        function(v) if E.p then E.p.groupBy = v ~= "default" and v or nil end end)
end

local function BuildProtect(popup)
    local b = CreateFrame("Button", nil, popup)
    b:SetHeight(20)
    b:SetFrameLevel(popup:GetFrameLevel() + 5)
    local box, _, _, apply = EUI.BuildCheckboxControl(b, b:GetFrameLevel() + 1, EUI.PP)
    box:SetPoint("LEFT", b, "LEFT", 0, 0)
    b._lbl = Label(b, EllesmereUI.L("Protect Its Items"))
    b._lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
    local hover = false
    function b.Paint()
        apply(E.p ~= nil and E.p.protect == true, hover)
        b:SetWidth(26 + b._lbl:GetStringWidth())
    end
    b:SetScript("OnClick", function()
        if not E.p then return end
        E.p.protect = not E.p.protect
        b.Paint()
    end)
    b:SetScript("OnEnter", function(self)
        hover = true
        b.Paint()
        EUI.ShowWidgetTooltip(self, ns.ProtectCategoryTip())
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
    local top = PREVIEW_TOP + (visual and VISUAL_EXTRA or 0)
    EUI.PanelPP.Size(E.popup, EDIT_W, p and p.ruled and top + rows * CELL + 64 or H_BUILTIN)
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
    E.blockLbl:SetPoint("TOPLEFT", E.ruleArea, "TOPLEFT", PAD, -116 - dy)
    E.countLbl:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -(PREVIEW_TOP - 22) - dy)
    E.sf:SetPoint("TOPLEFT", E.popup, "TOPLEFT", PAD, -PREVIEW_TOP - dy)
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
end

local function Build()
    local dimmer, popup
    dimmer, popup, E.title = UI.Shell("EUIBagsRuleEditor", EDIT_W, EDIT_H, 0.2, Close)
    E.dimmer, E.popup = dimmer, popup

    UI.Movable(popup)

    local iconBtn = CreateFrame("Button", nil, popup)
    iconBtn:SetSize(30, 30)
    iconBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -50)
    EUI.SolidTex(iconBtn, "BACKGROUND", 0, 0, 0, 0.5):SetAllPoints()
    E.iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    E.iconTex:SetPoint("TOPLEFT", 1, -1)
    E.iconTex:SetPoint("BOTTOMRIGHT", -1, 1)
    iconBtn:SetScript("OnClick", PickIcon)
    iconBtn:SetScript("OnEnter", function(self) EUI.ShowWidgetTooltip(self, EllesmereUI.L("Change Icon")) end)
    iconBtn:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)

    local nameLbl = Label(popup, EllesmereUI.L("Name"))
    nameLbl:SetPoint("LEFT", iconBtn, "RIGHT", 12, 0)
    E.nameBox = ns.MakeRuleBox(popup, 200, 28, 30)
    E.nameBox:SetPoint("LEFT", nameLbl, "RIGHT", 8, 0)
    E.nameBox:SetPoint("RIGHT", popup, "TOPRIGHT", -(PAD + 130 + 8 + 60 + 16), -65)
    E.nameBox:SetScript("OnTextChanged", function(self)
        if E.p then
            E.p.name = self:GetText()
            Validate()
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
    E.groupByDD:SetPoint("RIGHT", popup, "TOPRIGHT", -PAD, -104)
    E.groupByLbl = Label(popup, EllesmereUI.L("Group By"))
    E.groupByLbl:SetPoint("RIGHT", E.groupByDD, "LEFT", -8, 0)
    E.protect = BuildProtect(popup)

    E.builtinNote = Label(popup, EllesmereUI.L("Built-in categories match items by fixed rules: only their name, icon, priority and grouping change here."), 12, 0.5)
    E.builtinNote:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -134)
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

    E.blockLbl = Label(ruleArea, EllesmereUI.L("Blacklist:"))
    E.blockLbl:SetPoint("TOPLEFT", ruleArea, "TOPLEFT", PAD, -116)
    E.blockMore = Label(ruleArea, "", 12)
    E.drop = UI.DropTarget(ruleArea, DropBlocked, EllesmereUI.L("Drop an item here to keep it out of this category."))

    E.countLbl = Label(ruleArea, "", 13, 0.8)
    E.countLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -(PREVIEW_TOP - 22))
    local sf = CreateFrame("ScrollFrame", nil, ruleArea)
    sf:SetPoint("TOPLEFT", popup, "TOPLEFT", PAD, -PREVIEW_TOP)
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
        ns.ShowItemLists(E.popup, E.dimmer, function()
            if not (E.dimmer:IsShown() and E.p) then return end
            if E.mode == "visual" and E.builder then E.builder:Layout() end
            Validate()
            SchedulePreview()
        end)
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
    dimmer:HookScript("OnHide", function() ev:UnregisterEvent("BAG_UPDATE_DELAYED") end)
    dimmer:Hide()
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
    local p = Model.Pending(mgr, catKey, opts, curWin)
    if not p then return end
    if not E.dimmer then Build() end
    E.p, E.opts, E.win = p, opts, curWin

    E.title:SetText(catKey and EllesmereUI.L("Edit Category") or EllesmereUI.L("New Category"))
    PaintIcon(E.iconTex, p.icon)
    E.nameBox:SetText(p.name)
    p.name = E.nameBox:GetText()
    p.orig.name = p.name
    E.prioLbl:SetShown(p.prioOK)
    E.prioDD:SetShown(p.prioOK)
    if E.prioDD._refreshLabel then E.prioDD._refreshLabel() end
    E.groupByLbl:SetShown(p.gbOK)
    E.groupByDD:SetShown(p.gbOK)
    if E.groupByDD._refreshLabel then E.groupByDD._refreshLabel() end
    E.protect:SetShown(p.protOK)
    E.protect:ClearAllPoints()
    -- ruled: right of the Text / Visual switch on the same row
    E.protect:SetPoint("LEFT", E.popup, "TOPLEFT", p.ruled and 240 or PAD, -104)
    E.protect.Paint()
    E.ruleArea:SetShown(p.ruled)
    E.builtinNote:SetShown(not p.ruled)
    E.blockLbl:SetShown(p.user)
    E.drop:SetShown(p.user)
    if not p.user then
        E.blockMore:Hide()
        for _, b in ipairs(E.blockCells) do b:Hide() end
    end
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
    E.dimmer:SetFrameLevel(100)
    E.dimmer:Show()
    Validate()
    if p.ruled then
        if p.user then LayoutBlocked() end
        E.countLbl:SetText("")
        SchedulePreview(true)
        if catKey then E.ruleBox:SetFocus() else E.nameBox:SetFocus() end
        if opts.visual then SetMode("visual") end
    end
end

function ns.AddRuleMenuEntries(root, cat)
    local key = cat._defaultName
    root:CreateButton(EllesmereUI.L("Edit Category..."), ns.WinLater(function() ns.OpenRuleEditor(key) end))
    if ns.RuleCats.CanSetPriority(cat) then
        local sub = root:CreateButton(EllesmereUI.L("Priority"))
        local labels = PrioLabels()
        for v = 1, 5 do
            sub:CreateRadio(labels[v], function()
                local mgr = Mgr()
                local i = mgr and mgr:IndexOf(key)
                return i ~= nil and mgr:GetPriority(i) == v
            end, function()
                local mgr = Mgr()
                if mgr and not ns.CategoryEditBlocked() then mgr:SetCategoryPriority(key, v) end
            end)
        end
    end
end
