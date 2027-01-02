if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_LoadoutDialog_Options.lua  --  The loadout dialog
--  (retail)
--
--  Adds or edits one saved loadout. ns.ShowLoadoutDialog(nil, onSaved) adds
--  one, and an id edits that one. The Runes row is hidden while the Omnium
--  Folio is locked. Edit keeps the saved runes then, and Add saves none.
-------------------------------------------------------------------------------
local ADDON_NAME = "EllesmereUIAuraBuffReminders"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]
local LM = ns and ns.Loadouts
if not LM or not LM.Saved or EllesmereUI.IS_FOREVER == true then return end

local SL = LM.Saved
local PP = EllesmereUI.PanelPP
local DIM = EllesmereUI.COLOR_CODES.DIM

local POPUP_W, LABEL_X, CTRL_X, SIDE = 640, 28, 144, 28
local CTRL_W = POPUP_W - CTRL_X - SIDE
local ROW_GAP, BTN_W, BTN_H = 18, 140, 30
local CTRL_H = 34
local CHIP, CHIP_GAP, CHIP_MAX = 20, 4, 8
local NONE, NEW = "__none__", "__new__"

local REFUSALS = {
    combat = "Cannot save gear in combat.",
    full = "The Equipment Manager is full.",
    nochar = "Your character's data is not ready yet. Try again in a moment.",
    empty = "Pick talents or a gear set.",
    gone = "That loadout no longer exists.",
}

local d -- built on first use
-- What is picked in the dialog now. talent is a key of d.talentInfo or NONE,
-- runes is "use", "none" or "keep", and gear is NEW, NONE or a set name.
local state = {}

local function Font(parent, size, r, g, b, a)
    return EllesmereUI.MakeFont(parent, size, nil, r, g, b, a)
end

-- One size up from the shared widget, keeping its face and flags.
local function Resize(fs, size)
    if not fs or not fs.GetFont then return end
    local face, _, flags = fs:GetFont()
    if face then fs:SetFont(face, size, flags or "") end
end

-- Refills in place, and the list keeps its menu options.
local function Refill(values, order)
    for k in pairs(values) do
        if k ~= "_menuOpts" and k ~= "_noLoc" then values[k] = nil end
    end
    for i = #order, 1, -1 do order[i] = nil end
end

local function FolioUnlocked() return LM.FolioUnlocked() and true or false end

local function TalentPick()
    return state.talent ~= NONE and d.talentInfo[state.talent] or nil
end

-- The name a loadout gets when the box is empty, or nil when the picks don't
-- give one.
local function PickedName()
    local t = TalentPick()
    if t then return t.name end
    if state.gear ~= NEW and state.gear ~= NONE then return state.gear end
end

local function SetError(why)
    d.errorFS:SetText(why and (EllesmereUI.COLOR_CODES.BAD .. EllesmereUI.L(REFUSALS[why] or why) .. "|r") or "")
end

local function Close()
    if d then d.editBox:ClearFocus() d.dimmer:Hide() end
end

-------------------------------------------------------------------------------
--  The pickers' lists, read again on each show
-------------------------------------------------------------------------------
-- Every spec's loadouts in the same order, then None. A saved pick that is
-- gone stays in the list as missing. Returns the pick for a new loadout,
-- which is your selected one if you have one.
local function FillTalents(lo)
    local values, order, info, icons = d.talentValues, d.talentOrder, d.talentInfo, d.talentIcons
    Refill(values, order)
    wipe(info)
    wipe(icons)
    local current = LM.GetCurrentSpecID()
    local selected = current and LM.ActiveTalentConfig(current)
    local divider = 0
    local function Divider()
        if #order == 0 then return end
        divider = divider + 1
        order[#order + 1] = "---" .. divider
    end
    local function Add(t, specID, note)
        local key = tostring(t.configID)
        info[key] = { configID = t.configID, specID = specID, name = t.name }
        icons[key] = ns.SpecIcon(specID)
        -- The menu's icon sits where a note would go, so the note is
        -- part of the text.
        values[key] = note and (t.name .. "  " .. DIM .. note .. "|r") or t.name
        order[#order + 1] = key
    end
    local active, pick
    for _, s in ipairs(LM.GetSpecList()) do
        local group = LM.ListTalentLoadoutsForSpec(s.id)
        if #group > 0 then
            Divider()
            if pick == nil or s.id == current then pick = tostring(group[1].configID) end
            for _, t in ipairs(group) do
                local mine = s.id == current and t.configID == selected
                if mine then active = tostring(t.configID) end
                Add(t, s.id, mine and EllesmereUI.L("(selected)") or nil)
            end
        end
    end
    if lo and lo.configID and not info[tostring(lo.configID)] then
        Divider()
        local key = tostring(lo.configID)
        local name = tostring(lo.talentName or lo.configID)
        info[key] = { configID = lo.configID, specID = lo.specID, name = name }
        -- Right after login an empty list proves nothing, so this
        -- waits for the game's lists.
        values[key] = LM.SavedTalentMissing(lo.configID)
            and (EllesmereUI.COLOR_CODES.BAD .. name .. " (" .. EllesmereUI.L("missing") .. ")|r") or name
        order[#order + 1] = key
    end
    Divider()
    values[NONE] = DIM .. EllesmereUI.L("None") .. "|r"
    order[#order + 1] = NONE
    return active or pick
end

-- A saved set that is gone stays in the list as missing.
local function FillGear(lo)
    local values, order, icons = d.gearValues, d.gearOrder, d.gearIcons
    Refill(values, order)
    wipe(icons)
    values[NEW] = EllesmereUI.L("Save what I'm wearing as a new set")
    order[1] = NEW
    order[2] = "---1"
    for _, set in ipairs(LM.ListEquipmentSets()) do
        values[set.name] = set.name
        icons[set.name] = set.icon
        order[#order + 1] = set.name
    end
    if lo and lo.gear and not values[lo.gear] then
        values[lo.gear] = LM.SavedGearMissing(lo.gear)
            and (EllesmereUI.COLOR_CODES.BAD .. lo.gear .. " (" .. EllesmereUI.L("missing") .. ")|r") or lo.gear
        order[#order + 1] = lo.gear
    end
    order[#order + 1] = "---2"
    values[NONE] = DIM .. EllesmereUI.L("None") .. "|r"
    order[#order + 1] = NONE
end

-------------------------------------------------------------------------------
--  Layout: the rows top down (the Runes row only while the Folio is open)
-------------------------------------------------------------------------------
local function PaintPlaceholder()
    d.placeholder:SetText(PickedName() or EllesmereUI.L("Loadout"))
    d.placeholder:SetShown((d.editBox:GetText() or "") == "")
end

local function PaintRadios()
    for key, r in pairs(d.radios) do r.apply(state.runes == key, r.btn:IsMouseOver()) end
end

local function PaintRunesNow()
    local list = ns.Folio.Describe(ns.Folio.Capture())
    for i = 1, CHIP_MAX do
        local chip = d.chips[i]
        local r = list[i]
        if r then
            chip.icon:SetTexture(r.icon)
            chip.tip = r.name
            chip:Show()
        else
            chip:Hide()
        end
    end
    d.runesNowFS:ClearAllPoints()
    if #list == 0 then
        d.runesNowFS:SetPoint("LEFT", d.runesStrip, "LEFT", 10, 0)
        d.runesNowFS:SetText(EllesmereUI.L("No runes chosen"))
    else
        d.runesNowFS:SetPoint("RIGHT", d.runesStrip, "RIGHT", -10, 0)
        d.runesNowFS:SetText(EllesmereUI.L("Your runes now"))
    end
end

local function Layout()
    local y = -66
    local function Place(row, h)
        row:ClearAllPoints()
        PP.Point(row, "TOPLEFT", d.popup, "TOPLEFT", 0, y)
        row:Show()
        y = y - h - ROW_GAP
    end
    Place(d.nameRow, CTRL_H)
    Place(d.talentRow, CTRL_H)
    if FolioUnlocked() then
        -- "Keep saved runes" only shows in Edit.
        local x = 0
        for _, key in ipairs({ "keep", "use", "none" }) do
            local r = d.radios[key]
            local shown = key ~= "keep" or state.editing ~= nil
            r.btn:SetShown(shown)
            if shown then
                r.btn:ClearAllPoints()
                r.btn:SetPoint("TOPLEFT", d.runesStrip, "BOTTOMLEFT", x, -10)
                x = x + r.btn:GetWidth() + 18
            end
        end
        Place(d.runesRow, CTRL_H + 34)
    else
        d.runesRow:Hide()
    end
    Place(d.gearRow, CTRL_H + 18)
    d.errorFS:ClearAllPoints()
    d.errorFS:SetPoint("TOPLEFT", d.popup, "TOPLEFT", CTRL_X, y + 4)
    y = y - 16
    PP.Height(d.popup, -y + BTN_H + 20)
end

-------------------------------------------------------------------------------
--  Save Loadout
-------------------------------------------------------------------------------
local function Save()
    SetError(nil)
    local talent = TalentPick()
    local gear = state.gear
    if not talent and gear == NONE then return SetError("empty") end
    local editing = state.editing
    if editing and not SL.Get(editing) then return SetError("gone") end

    local fields = {}
    if talent then
        fields.configID, fields.specID, fields.talentName = talent.configID, talent.specID, talent.name
    else
        fields.configID, fields.specID, fields.talentName = false, false, false
    end

    local text = strtrim(d.editBox:GetText() or "")
    local name = text ~= "" and text or PickedName()

    -- The row is hidden while the Folio is locked.
    local runes = FolioUnlocked() and state.runes or (editing and "keep" or "none")
    if runes == "use" then
        local now = ns.Folio.Capture()
        fields.runes = next(now) and now or false
    elseif runes == "none" then
        fields.runes = false
    end

    if gear == NEW then
        local setName, why = SL.SaveWorn(name or "", talent and talent.specID or nil)
        if not setName then return SetError(why or "combat") end
        fields.gear = setName
        name = name or setName
    elseif gear == NONE then
        fields.gear = false
    else
        fields.gear = gear
    end
    if name then fields.name = name end

    -- onSaved can pick the loadout for a place, and that belongs to the
    -- same undo step.
    local id = editing
    local onSaved = state.onSaved
    ns.Loadouts._UndoStep(editing and "Edit Loadout" or "Add Loadout", true, function()
        if editing then SL.Edit(editing, fields) else id = SL.Add(fields) end
        if id and onSaved then onSaved(id) end
    end)
    if not id then return SetError("nochar") end
    Close()
end

-------------------------------------------------------------------------------
--  Build (once)
-------------------------------------------------------------------------------
local function Label(row, text)
    local fs = Font(row, 15, 1, 1, 1, 0.53)
    fs:SetPoint("LEFT", row, "TOPLEFT", LABEL_X, -CTRL_H / 2)
    fs:SetText(EllesmereUI.L(text))
end

local function Row(h)
    local row = CreateFrame("Frame", nil, d.popup)
    PP.Size(row, POPUP_W, h)
    row:SetFrameLevel(d.popup:GetFrameLevel() + 2)
    return row
end

local function Build()
    if d then return end
    d = { talentValues = { _noLoc = true }, talentOrder = {}, talentInfo = {}, talentIcons = {},
          gearValues = { _noLoc = true }, gearOrder = {}, gearIcons = {}, radios = {}, chips = {} }
    d.dimmer, d.popup = EllesmereUI.BuildPopupShell("EUILoadoutDialog", {
        w = POPUP_W, h = 400, bump = 1, dimAlpha = 0.35, clamp = true,
        onEscape = Close, onDimmerDown = Close,
    })
    d.dimmer:Hide()
    EllesmereUI._popupFrames[#EllesmereUI._popupFrames + 1] = { popup = d.popup, dimmer = d.dimmer }
    local popup = d.popup

    d.title = Font(popup, 20, 1, 1, 1, 1)
    d.title:SetPoint("TOPLEFT", popup, "TOPLEFT", SIDE, -24)

    d.nameRow = Row(CTRL_H)
    Label(d.nameRow, "Name")
    local box = CreateFrame("Frame", nil, d.nameRow)
    PP.Size(box, CTRL_W, CTRL_H)
    PP.Point(box, "TOPLEFT", d.nameRow, "TOPLEFT", CTRL_X, 0)
    local boxBg = box:CreateTexture(nil, "BACKGROUND")
    boxBg:SetAllPoints()
    boxBg:SetColorTexture(0, 0, 0, 0.5)
    EllesmereUI.MakeRoundedBorder(box, 1, 1, 1, 0.2, boxBg)
    local eb = CreateFrame("EditBox", nil, box)
    eb:SetPoint("TOPLEFT", 12, -1)
    eb:SetPoint("BOTTOMRIGHT", -12, 1)
    eb:SetFont(EllesmereUI.EXPRESSWAY, 15, "")
    eb:SetTextColor(1, 1, 1, 0.9)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(40)
    d.placeholder = eb:CreateFontString(nil, "ARTWORK")
    d.placeholder:SetFont(EllesmereUI.EXPRESSWAY, 15, "")
    d.placeholder:SetTextColor(1, 1, 1, 0.3)
    d.placeholder:SetPoint("LEFT", eb, "LEFT", 0, 0)
    eb:SetScript("OnTextChanged", function() PaintPlaceholder() end)
    eb:SetScript("OnEnterPressed", function() Save() end)
    eb:SetScript("OnEscapePressed", function() Close() end)
    d.editBox = eb

    local level = popup:GetFrameLevel() + 4
    d.talentRow = Row(CTRL_H)
    Label(d.talentRow, "Talents")
    d.talentValues._menuOpts = { parent = popup, icon = ns.MenuIcons(d.talentIcons) }
    d.talentDD, d.talentLbl = EllesmereUI.BuildDropdownControl(d.talentRow, CTRL_W, level, d.talentValues, d.talentOrder,
        function() return state.talent end,
        function(v)
            state.talent = v
            PaintPlaceholder()
        end)
    PP.Size(d.talentDD, CTRL_W, CTRL_H)
    Resize(d.talentLbl, 15)
    PP.Point(d.talentDD, "TOPLEFT", d.talentRow, "TOPLEFT", CTRL_X, 0)
    d.talentDD._ttText = "The saved talent loadout this loadout loads. It sets the loadout's spec."

    d.runesRow = Row(CTRL_H + 34)
    Label(d.runesRow, "Runes")
    local strip = CreateFrame("Frame", nil, d.runesRow)
    PP.Size(strip, CTRL_W, CTRL_H)
    PP.Point(strip, "TOPLEFT", d.runesRow, "TOPLEFT", CTRL_X, 0)
    local stripBg = strip:CreateTexture(nil, "BACKGROUND")
    stripBg:SetAllPoints()
    stripBg:SetColorTexture(0, 0, 0, 0.3)
    EllesmereUI.MakeRoundedBorder(strip, 1, 1, 1, 0.12, stripBg)
    d.runesStrip = strip
    for i = 1, CHIP_MAX do
        local chip = CreateFrame("Frame", nil, strip)
        chip:SetSize(CHIP, CHIP)
        chip:SetPoint("LEFT", strip, "LEFT", 6 + (i - 1) * (CHIP + CHIP_GAP), 0)
        chip.icon = chip:CreateTexture(nil, "ARTWORK")
        chip.icon:SetAllPoints()
        chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", function(self) if self.tip then EllesmereUI.ShowWidgetTooltip(self, self.tip) end end)
        chip:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        d.chips[i] = chip
    end
    d.runesNowFS = Font(strip, 13, 1, 1, 1, 0.45)
    local function Radio(key, text)
        local btn = CreateFrame("Button", nil, d.runesRow)
        btn:SetFrameLevel(level)
        local cb, _, _, apply = EllesmereUI.BuildCheckboxControl(btn, level + 1)
        cb:SetPoint("LEFT", btn, "LEFT", 0, 0)
        local fs = Font(btn, 14, 1, 1, 1, 0.85)
        fs:SetPoint("LEFT", cb, "RIGHT", 6, 0)
        fs:SetText(EllesmereUI.L(text))
        btn:SetSize(18 + 6 + math.ceil(fs:GetStringWidth() or 100) + 2, 20)
        btn:SetScript("OnClick", function()
            state.runes = key
            PaintRadios()
        end)
        btn:SetScript("OnEnter", function() apply(state.runes == key, true) end)
        btn:SetScript("OnLeave", function() apply(state.runes == key, false) end)
        d.radios[key] = { btn = btn, apply = apply }
    end
    Radio("keep", "Keep saved runes")
    Radio("use", "Use the runes I have on")
    Radio("none", "No runes")

    d.gearRow = Row(CTRL_H + 18)
    Label(d.gearRow, "Gear Set")
    d.gearValues._menuOpts = { parent = popup, icon = ns.MenuIcons(d.gearIcons) }
    d.gearDD, d.gearLbl = EllesmereUI.BuildDropdownControl(d.gearRow, CTRL_W, level, d.gearValues, d.gearOrder,
        function() return state.gear end,
        function(v)
            state.gear = v
            d.gearHint:SetShown(v == NEW)
            PaintPlaceholder()
        end)
    PP.Size(d.gearDD, CTRL_W, CTRL_H)
    Resize(d.gearLbl, 15)
    PP.Point(d.gearDD, "TOPLEFT", d.gearRow, "TOPLEFT", CTRL_X, 0)
    d.gearDD._ttText = "The Equipment Manager set this loadout wears."
    d.gearHint = Font(d.gearRow, 13, 1, 1, 1, 0.45)
    d.gearHint:SetPoint("TOPLEFT", d.gearDD, "BOTTOMLEFT", 2, -5)
    d.gearHint:SetText(EllesmereUI.L("The set is named after the loadout."))

    d.errorFS = Font(popup, 13, 1, 1, 1, 1)
    d.errorFS:SetWidth(CTRL_W)
    d.errorFS:SetJustifyH("LEFT")

    local save = EllesmereUI.BuildPopupButton(popup, BTN_W, BTN_H, "Save Loadout", function() Save() end)
    save:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -SIDE, 18)
    local cancel = EllesmereUI.BuildPopupButton(popup, BTN_W, BTN_H, "Cancel", function() Close() end)
    cancel:SetPoint("RIGHT", save, "LEFT", -10, 0)
    d.save, d.cancel = save, cancel
    for _, btn in ipairs({ save, cancel }) do
        for _, r in ipairs({ btn:GetRegions() }) do
            if r:GetObjectType() == "FontString" then Resize(r, 14) end
        end
    end
    popup.CloseButton = cancel
end

-------------------------------------------------------------------------------
--  Entry point
-------------------------------------------------------------------------------
function ns.ShowLoadoutDialog(id, onSaved)
    local lo = id ~= nil and SL.Get(id) or nil
    if id ~= nil and not lo then return end
    Build()
    if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    wipe(state)
    state.editing = lo and lo.id or nil
    state.onSaved = onSaved
    local talentPick = FillTalents(lo)
    FillGear(lo)
    if lo then
        state.talent = lo.configID and tostring(lo.configID) or NONE
        state.gear = lo.gear or NONE
        state.runes = "keep"
    else
        state.talent = talentPick or NONE
        state.gear = SL.WornSet() or NEW
        state.runes = "use"
    end
    d.title:SetText(lo and EllesmereUI.L("Edit Loadout") or EllesmereUI.L("Add Loadout"))
    d.editBox:SetText(lo and tostring(lo.name) or "")
    d.talentDD._invalidateMenu()
    d.gearDD._invalidateMenu()
    d.gearHint:SetShown(state.gear == NEW)
    SetError(nil)
    PaintPlaceholder()
    PaintRunesNow()
    PaintRadios()
    Layout()
    -- The dimmer covers only the EllesmereUI window. We anchor to its
    -- click area, because the art around it has a shadow margin.
    local main = EllesmereUI._clickArea or EllesmereUI._mainFrame
    if main and main:IsVisible() then
        d.dimmer:ClearAllPoints()
        d.dimmer:SetAllPoints(main)
        d.popup:ClearAllPoints()
        d.popup:SetPoint("CENTER", main, "CENTER", 0, 0)
    end
    d.dimmer:Show()
end
