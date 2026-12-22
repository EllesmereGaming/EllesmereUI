if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_LoadoutPrompt.lua  --  Loadout Manager prompt
--  The window that asks before a swap, on entry anywhere. A raid whose
--  bosses need different loadouts gets a table, a row to click for each.
--  Every other place has one loadout, shown as a line per part (spec,
--  loadout, gear set, runes) above Not now and a Swap button. Both clients.
--  EUI_AuraBuffReminders_Loadouts.lua decides when to ask.
-------------------------------------------------------------------------------
local _, ns = ...
local P = {}
ns.LoadoutPrompt = P

local PICKER_W, PAD = 360, 16
local FACT_W = 90 -- the labels' column
local TABLE_W, CELL_PAD, ICON = 720, 8, 26
local COLUMNS = {
    { key = "name", w = 190 },
    { key = "bosses", w = 138 },
    { key = "talents", w = 106 },
    { key = "gear", w = 106 },
    { key = "runes", w = 148 },
}
local function ChipStyle(size, gap, width)
    return { size = size, step = size + gap, gap = gap, perLine = math.floor((width + gap) / (size + gap)) }
end
local FACT_CHIPS = ChipStyle(20, 4, PICKER_W - PAD * 2 - FACT_W)
local ROW_CHIPS = ChipStyle(16, 3, COLUMNS[#COLUMNS].w - CELL_PAD * 2)
local picker, pickerOpts, tableRows, factRows, runeChips = nil, nil, {}, {}, {}

local function Font(parent, size, r, g, b, a)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(EllesmereUI.EXPRESSWAY, size, "")
    fs:SetTextColor(r, g, b, a or 1)
    fs:SetWordWrap(true)
    return fs
end

-- why is "user" for Not now, "escape", "combat", or nil when the engine
-- closes it. Nil runs no callback.
local function Close(why)
    if not picker or not picker:IsShown() then return end
    local opts = pickerOpts
    pickerOpts = nil
    picker:Hide()
    if why and opts and opts.onDismiss then opts.onDismiss(why) end
end

local CUT_OFF = { "_name", "_talents", "_gear" }

local function RowEnter(row)
    row._hover:Show()
end

local function RowLeave(row)
    row._hover:Hide()
    EllesmereUI.HideWidgetTooltip()
end

local function Cell(row, size, shade, x, w)
    local fs = Font(row, size, shade, shade, shade)
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(w)
    fs:SetJustifyH("LEFT")
    return fs
end

local function Row(i)
    local row = tableRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, picker._table)
    row._hover = row:CreateTexture(nil, "BACKGROUND")
    row._hover:SetPoint("TOPLEFT", 1, -1)
    row._hover:SetPoint("BOTTOMRIGHT", -1, 1)
    row._line = row:CreateTexture(nil, "ARTWORK")
    row._line:SetColorTexture(1, 1, 1, 0.12)
    row._line:SetHeight(1)
    row._line:SetPoint("TOPLEFT")
    row._line:SetPoint("TOPRIGHT")
    row._icon = row:CreateTexture(nil, "ARTWORK")
    row._icon:SetSize(ICON, ICON)
    row._icon:SetPoint("LEFT", CELL_PAD, 0)
    row._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local x = 0
    for _, column in ipairs(COLUMNS) do
        local w = column.w - CELL_PAD * 2
        if column.key == "name" then
            row._name = Cell(row, 13, 1, 0, w - ICON - CELL_PAD)
            row._spec = Cell(row, 11, 0.75, 0, w - ICON - CELL_PAD)
            row._spec:ClearAllPoints()
            row._spec:SetPoint("TOPLEFT", row._name, "BOTTOMLEFT", 0, -3)
        else
            row["_" .. column.key] = Cell(row, 12, 0.9, x + CELL_PAD, w)
        end
        x = x + column.w
    end
    row._bosses:SetSpacing(2)
    for _, key in ipairs(CUT_OFF) do row[key]:SetWordWrap(false) end
    row._spec:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        RowEnter(self)
        local full = {}
        for _, key in ipairs(CUT_OFF) do
            if self[key]:IsTruncated() then full[#full + 1] = self[key]._full end
        end
        if #full > 0 then EllesmereUI.ShowWidgetTooltip(self, table.concat(full, "\n")) end
    end)
    row:SetScript("OnLeave", RowLeave)
    row:SetScript("OnClick", function(self)
        local opts, index = pickerOpts, self._index
        RowLeave(self)
        Close(nil)
        if opts and opts.onPick then opts.onPick(index) end
    end)
    tableRows[i] = row
    return row
end

local function Fact(i)
    local fact = factRows[i]
    if fact then return fact end
    fact = { label = Font(picker, 11, 0.66, 0.66, 0.68), value = Font(picker, 13, 1, 1, 1) }
    fact.label:SetJustifyH("LEFT")
    fact.label:SetWidth(FACT_W - 8)
    fact.value:SetJustifyH("LEFT")
    fact.value:SetWidth(PICKER_W - PAD * 2 - FACT_W)
    factRows[i] = fact
    return fact
end

-- A rune's icon, with a red border when another rune is on in its place.
local function RuneChip(i)
    local chip = runeChips[i]
    if chip then return chip end
    chip = CreateFrame("Frame", nil, picker)
    chip._runeChip = true
    chip:SetFrameLevel(picker:GetFrameLevel() + 10) -- above the table's rows
    chip.border = chip:CreateTexture(nil, "BACKGROUND")
    chip.border:SetPoint("TOPLEFT", -1, 1)
    chip.border:SetPoint("BOTTOMRIGHT", 1, -1)
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetAllPoints()
    chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    chip:EnableMouse(true)
    chip:SetMouseClickEnabled(false) -- a click picks the row underneath
    chip:SetScript("OnEnter", function(self)
        if self.row then RowEnter(self.row) end
        EllesmereUI.ShowWidgetTooltip(self, self.tip)
    end)
    chip:SetScript("OnLeave", function(self)
        if self.row then RowLeave(self.row) else EllesmereUI.HideWidgetTooltip() end
    end)
    runeChips[i] = chip
    return chip
end

local function RunesHeight(runes, style)
    return math.ceil(#runes / style.perLine) * style.step - style.gap
end

-- Lays out Folio.Describe's list from x, y. used is how many icons this
-- window already shows, and row the table row they sit on.
local function LayoutRunes(runes, x, y, style, used, row)
    for i, rune in ipairs(runes) do
        local chip = RuneChip(used + i)
        local column, line = (i - 1) % style.perLine, math.floor((i - 1) / style.perLine)
        chip.row = row
        chip:SetSize(style.size, style.size)
        chip:SetPoint("TOPLEFT", x + column * style.step, -(y + line * style.step))
        chip.icon:SetTexture(rune.icon)
        chip.tip = rune.name
        if rune.differs then
            chip.border:SetColorTexture(1, 0.3, 0.3, 1)
            chip.tip = rune.name .. "\n|cffff4d4d" .. EllesmereUI.Lf("Now: %s", rune.currentName or "?") .. "|r"
        else
            chip.border:SetColorTexture(0, 0, 0, 0.6)
        end
        chip:Show()
    end
end

local function Rule()
    local t = picker:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(1, 1, 1, 0.12)
    t:SetHeight(1)
    return t
end

local function EnsurePicker()
    if picker then return picker end
    picker = CreateFrame("Frame", "EUILoadoutPrompt", UIParent)
    picker:SetFrameStrata("FULLSCREEN_DIALOG") -- above the options window
    picker:SetWidth(PICKER_W)
    picker:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    picker:EnableMouse(true)
    picker:SetClampedToScreen(true)
    picker:Hide()
    local bg = picker:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.077, 0.068, 0.058, 0.96)
    EllesmereUI.MakeRoundedBorder(picker, 1, 1, 1, 0.15, bg)

    picker._title = Font(picker, 16, 1, 1, 1)
    picker._title:SetPoint("TOPLEFT", PAD, -PAD)
    picker._title:SetJustifyH("LEFT")
    picker._sub = Font(picker, 12, 0.75, 0.75, 0.75)
    picker._sub:SetJustifyH("RIGHT")

    picker._later = EllesmereUI.MakePopupButton(picker, "BOTTOM", picker, "BOTTOM", 0, 13,
        1, 1, 1, 0.7,  1, 1, 1, 0.9,  1, 1, 1, 0.5,  1, 1, 1, 0.6)
    picker._later._lbl:SetText(EllesmereUI.L("Not now"))
    picker._later:SetScript("OnClick", function() Close("user") end)
    local eg = EllesmereUI.ELLESMERE_GREEN
    picker._go = EllesmereUI.MakePopupButton(picker, "BOTTOMRIGHT", picker, "BOTTOMRIGHT", -PAD, 13,
        eg.r, eg.g, eg.b, 0.9,  eg.r, eg.g, eg.b, 1,  eg.r, eg.g, eg.b, 0.9,  eg.r, eg.g, eg.b, 1)
    picker._go:SetScript("OnClick", function()
        local opts = pickerOpts
        Close(nil)
        if opts and opts.onPick then opts.onPick(1) end
    end)
    picker._rules = { Rule(), Rule() }

    -- Close empties pickerOpts first, so only a hide from outside, such
    -- as Escape, counts here.
    picker:SetScript("OnHide", function(self)
        -- Alt+Z and cinematics hide UIParent and the picker with it,
        -- but that closes nothing.
        if self:IsShown() then return end
        local opts = pickerOpts
        pickerOpts = nil
        if opts and opts.onDismiss then opts.onDismiss("escape") end
    end)
    EllesmereUI.RegisterEscapeClose(picker)
    picker:RegisterEvent("PLAYER_REGEN_DISABLED")
    picker:SetScript("OnEvent", function() Close("combat") end)
    return picker
end

-- The title with the place beside it. Returns where the rest starts.
local function LayoutHeader(f, width)
    f:SetWidth(width)
    f._sub:SetPoint("BOTTOMRIGHT", f._title, "BOTTOMLEFT", width - PAD * 2, 0)
    f._sub:SetWidth(width - PAD * 2 - f._title:GetStringWidth() - 12)
    return PAD + f._title:GetStringHeight() + 10
end

-- One loadout: a line per fact ({ label, value } or { label, icons }), Not
-- now and the button that swaps. Returns the window's height.
local function LayoutFacts(f, opts)
    local y = LayoutHeader(f, PICKER_W)
    f._rules[1]:SetPoint("TOPLEFT", PAD, -y)
    f._rules[1]:SetPoint("TOPRIGHT", -PAD, -y)
    y = y + 10
    for i, fact in ipairs(opts.facts) do
        local row = Fact(i)
        row.label:SetText(fact.label)
        row.value:SetText(fact.value or "")
        row.label:SetPoint("TOPLEFT", PAD, -(y + (fact.icons and 4 or 2)))
        row.value:SetPoint("TOPLEFT", PAD + FACT_W, -y)
        row.label:Show()
        row.value:Show()
        local h
        if fact.icons then
            LayoutRunes(fact.icons, PAD + FACT_W, y, FACT_CHIPS, 0)
            h = RunesHeight(fact.icons, FACT_CHIPS)
        else
            h = math.max(row.value:GetStringHeight(), 14)
        end
        y = y + h + 8
    end
    for i = #opts.facts + 1, #factRows do
        factRows[i].label:Hide()
        factRows[i].value:Hide()
    end
    f._rules[2]:SetPoint("TOPLEFT", PAD, -y)
    f._rules[2]:SetPoint("TOPRIGHT", -PAD, -y)
    f._go._lbl:SetText(opts.confirmText or "")
    f._later:ClearAllPoints()
    f._later:SetPoint("RIGHT", f._go, "LEFT", -8, 0)
    return y + 14 + 27 + 13
end

local function EnsureTable(f)
    if f._table then return f._table end
    local t = CreateFrame("Frame", nil, f)
    t:SetWidth(TABLE_W - PAD * 2)
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)
    EllesmereUI.MakeRoundedBorder(t, 1, 1, 1, 0.25, bg)
    local captions = { EllesmereUI.L("Loadout"), EllesmereUI.L("Bosses"), EllesmereUI.L("Talents"),
        EllesmereUI.L("Gear Set"), EllesmereUI.L("Runes") }
    local x = 0
    for i, column in ipairs(COLUMNS) do
        local caption = Font(t, 11, 0.66, 0.66, 0.68)
        caption:SetPoint("TOPLEFT", x + CELL_PAD, -7)
        caption:SetText(captions[i])
        x = x + column.w
    end
    f._table = t
    return t
end

-- Names that can be cut off keep the full text for the tooltip.
local function SetCell(fs, text)
    fs._full = text
    fs:SetText(text or "|cff808080-|r")
end

-- Fills one row and returns its height.
local function FillRow(row, c)
    local spec = c.spec or ""
    if c.current then
        spec = (spec ~= "" and spec .. " " or "") .. "|cff999999(" .. EllesmereUI.L("current") .. ")|r"
    end
    row._icon:SetShown(c.icon ~= nil)
    if c.icon then row._icon:SetTexture(c.icon) end
    SetCell(row._name, c.name or "?")
    row._name:SetPoint("LEFT", CELL_PAD * 2 + ICON, spec ~= "" and 7 or 0)
    row._spec:SetText(spec)
    SetCell(row._talents, c.talents)
    SetCell(row._gear, c.gear)
    row._bosses:SetText(c.bosses or "")
    row._runes:SetText(c.runes and "" or c.runesText or "|cff808080-|r")
    local runesH = c.runes and RunesHeight(c.runes, ROW_CHIPS) or row._runes:GetStringHeight()
    return math.max(ICON, row._bosses:GetStringHeight(), runesH) + 16
end

-- A row per choice. Each has name, bosses and, where the loadout has them,
-- spec, icon, talents, gear, runes (Folio.Describe's list) or runesText,
-- and current. Returns the window's height.
local function LayoutChoices(f, opts)
    for i = 1, #factRows do
        factRows[i].label:Hide()
        factRows[i].value:Hide()
    end
    local top = LayoutHeader(f, TABLE_W)
    local t = EnsureTable(f)
    t:SetPoint("TOPLEFT", PAD, -top)
    local r, g, b = EllesmereUI.GetAccentColor()
    local runesX = TABLE_W - PAD - COLUMNS[#COLUMNS].w + CELL_PAD
    local y, used = 26, 0
    for i, c in ipairs(opts.choices) do
        local row = Row(i)
        row._index = i
        row._hover:SetColorTexture(r, g, b, 0.25)
        row._hover:Hide()
        local h = FillRow(row, c)
        row:SetHeight(h)
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)
        row:Show()
        if c.runes then
            LayoutRunes(c.runes, runesX, top + y + math.floor((h - RunesHeight(c.runes, ROW_CHIPS)) / 2), ROW_CHIPS, used, row)
            used = used + #c.runes
        end
        y = y + h
    end
    for i = #opts.choices + 1, #tableRows do tableRows[i]:Hide() end
    t:SetHeight(y)
    t:Show()
    f._later:ClearAllPoints()
    f._later:SetPoint("BOTTOM", f, "BOTTOM", 0, 13)
    return top + y + 14 + 27 + 13
end

-- opts has title, subtitle, onPick(i), onDismiss(why), and either facts and
-- confirmText (one loadout) or choices (a table). A newer call replaces
-- an open one without a callback. Returns the handle Close takes, or false
-- in combat.
function P.Show(opts)
    Close(nil)
    if InCombatLockdown() then return false end
    local f = EnsurePicker()
    f._title:SetText(opts.title or "")
    f._sub:SetText(opts.subtitle or "")
    for i = 1, #runeChips do runeChips[i]:Hide() end
    local lines = opts.facts ~= nil
    f._go:SetShown(lines)
    f._rules[1]:SetShown(lines)
    f._rules[2]:SetShown(lines)
    if lines then
        for i = 1, #tableRows do tableRows[i]:Hide() end
        if f._table then f._table:Hide() end
        f:SetHeight(LayoutFacts(f, opts))
    else
        f:SetHeight(LayoutChoices(f, opts))
    end
    pickerOpts = opts
    f:Show()
    return opts
end

-- Closes it without a callback. With a handle, only if that one is open.
function P.Close(handle)
    if handle == nil or handle == pickerOpts then Close(nil) end
end
