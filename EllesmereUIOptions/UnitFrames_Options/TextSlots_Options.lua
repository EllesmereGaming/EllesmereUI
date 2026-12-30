if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local ns = EllesmereUI._ModuleNS["EllesmereUIUnitFrames"]
if not ns then return end

local MOVE_KEYS = { "X", "Y", "WidthPct", "ClassColor", "ColorR", "ColorG", "ColorB",
    "NameFormat", "TargetSep", "TargetPrefix", "TargetSepColor", "TargetSepClassColor", "CustomFormat" }

-- False for content a slot keeps to itself: "none", and "custom", whose format
-- is stored per slot, so several slots may use it and none is picked for them.
function ns.UF_IsUniqueContent(v)
    return v ~= "none" and v ~= "custom"
end

-- Custom text popup for any text slot. prefix names the slot's keys
-- (<prefix>CustomFormat, ClassColor, ColorR/G/B); db is the unit's settings;
-- onSave runs after the format is stored and selects Custom for the slot.
-- undo: as TextTags.EditPopup's (the save as one step).
function ns.UFO_EditCustomText(prefix, db, unit, onSave, undo)
    local key = prefix .. "CustomFormat"
    -- The preview in the slot's text color, as the unit preview shows it.
    local color
    -- Power Colored: the page's unit while it exists (boss1 for Boss),
    -- else the player, as the unit preview shows it.
    local function PowerColor()
        local u = unit == "boss" and "boss1" or unit
        local r, g, b = EllesmereUI.ResolveUnitPowerColor((u and UnitExists(u)) and u or "player")
        return r and { r = r, g = g, b = b }
    end
    if prefix == "powerText" then
        -- The power text's own keys: Power Colored, else powerTextColor.
        local pc = db.powerPercentTextPowerColor and PowerColor()
        color = pc or (not db.powerPercentTextPowerColor and db.powerTextColor) or { r = 1, g = 1, b = 1 }
    elseif db[prefix .. "PowerColor"] then
        -- The text bar's Power Colored. Fixed for the popup: the bar uses it
        -- only while the format holds a power tag.
        color = PowerColor()
    elseif db[prefix .. "ClassColor"] then
        if unit == "player" then
            local _, cls = UnitClass("player")
            color = cls and EllesmereUI.GetClassColor(cls)
        else
            color = { r = 0.9, g = 0.3, b = 0.3 }
        end
    else
        color = { r = db[prefix .. "ColorR"] or 1, g = db[prefix .. "ColorG"] or 1, b = db[prefix .. "ColorB"] or 1 }
    end
    EllesmereUI.TextTags.EditPopup({
        cat = ns.UF_TextTags, color = color, onSave = onSave, undo = undo,
        tagNotes = { hp = EllesmereUI.L("shows DEAD or OFFLINE") },
        get = function() return db[key] end,
        set = function(txt) db[key] = txt end,
    })
end

-- A copy of a slot's dropdown values whose Custom entry is an action that
-- opens the popup (edit), its pencil at full alpha while getValue() is
-- "custom". The menu reads the alpha when it is built, so a selection has
-- to rebuild it (page rebuild or _invalidateMenu).
function ns.UFO_CustomTextValues(values, getValue, edit)
    return EllesmereUI.TextTags.MenuValues(values, edit,
        { selected = function() return getValue() == "custom" end })
end

-- For a dropdown whose selection keeps the page: rebuilds the given regions'
-- menus once the list has closed, for Custom's pencil to follow the selection.
-- The widget refresh is the menu's own deferred one, which Custom's popup path
-- never reaches: without it color swatches and cogs keep the previous state.
function ns.UFO_RefreshMenus(...)
    local n, rgns = select("#", ...), { ... }
    C_Timer.After(0, function()
        for i = 1, n do
            local dd = rgns[i] and rgns[i]._control
            if dd and dd._invalidateMenu then dd._invalidateMenu() end
        end
        local rl = EllesmereUI._widgetRefreshList
        if rl then for ri = 1, #rl do rl[ri]() end end
    end)
end

-- "Apply to: All" of a text slot (prefix, showing content on every frame): the
-- cog rows only some contents read -- Name Format, the Name > Target separator,
-- the Target prefix and their Indicator Color. A row the content does not read
-- stays each frame's own, like the format of a slot that is not Custom.
local function ReadRows(src, prefix, content)
    local sep, pre = content == "nametotarget", content == "targetname"
    return ns.UF_ContentShowsName(content, src[prefix .. "CustomFormat"]), sep, pre, sep or pre
end
function ns.UFO_CopyTextRows(src, dst, prefix, content)
    local name, sep, pre, color = ReadRows(src, prefix, content)
    if name then dst[prefix .. "NameFormat"] = src[prefix .. "NameFormat"] end
    if sep then dst[prefix .. "TargetSep"] = src[prefix .. "TargetSep"] end
    if pre then dst[prefix .. "TargetPrefix"] = src[prefix .. "TargetPrefix"] end
    if color then
        local c = src[prefix .. "TargetSepColor"]
        dst[prefix .. "TargetSepColor"] = c and CopyTable(c)
        dst[prefix .. "TargetSepClassColor"] = src[prefix .. "TargetSepClassColor"]
    end
end
function ns.UFO_TextRowsMatch(src, dst, prefix, content)
    local name, sep, pre, color = ReadRows(src, prefix, content)
    local function Same(suffix, default)
        return (dst[prefix .. suffix] or default) == (src[prefix .. suffix] or default)
    end
    if name and not Same("NameFormat", "full") then return false end
    if sep and not Same("TargetSep", ">") then return false end
    if pre and not Same("TargetPrefix", "T:") then return false end
    if color then
        if not Same("TargetSepClassColor", false) then return false end
        local a, b = src[prefix .. "TargetSepColor"] or {}, dst[prefix .. "TargetSepColor"] or {}
        if not src[prefix .. "TargetSepClassColor"]
            and ((a.r or 1) ~= (b.r or 1) or (a.g or 1) ~= (b.g or 1) or (a.b or 1) ~= (b.b or 1)) then
            return false
        end
    end
    return true
end

-- The power text cog (Main and Boss): Show % for the preset formats in pctOff's
-- complement; Custom writes its own %, so it keeps only the Name Format, and
-- only while the format shows a name.
local PCT_TIP = "This option is only available for formats that display a percentage."
function ns.UFO_PowerTextCog(get, set, pctOff, setShowPct)
    local rows = ns.UF_NameFormatRows("powerText", "perpp", get, set, {
        { type="toggle", label="Show %",
          disabled=function() return get("powerTextFormat", "perpp") == "custom" end,
          disabledTooltip=PCT_TIP,
          get=function() return get("powerShowPercent", true) ~= false end,
          set=setShowPct },
    }, "powerTextFormat")
    return {
        title = "Power Text", rows = rows,
        disabled = function()
            local fmt = get("powerTextFormat", "perpp")
            if fmt == "custom" then
                return not ns.UF_ContentShowsName(fmt, get("powerTextCustomFormat"))
            end
            return pctOff[fmt] == true
        end,
        disabledTooltip = function()
            if get("powerTextFormat", "perpp") == "custom" then
                return "This option only applies when the text shows a name."
            end
            return PCT_TIP
        end,
    }
end

-- The popup writes the format directly, so Spec Overrides needs an accessor:
-- on a Custom slot, or one holding a format an override may switch back to.
function ns.UFO_AddCustomFormatAccessor(rgn, label, prefix, content, getDB, apply)
    local fk = prefix .. "CustomFormat"
    local ck = prefix == "powerText" and "powerTextFormat" or prefix .. "Content"
    if content ~= "custom" and type(getDB()[fk]) ~= "string" then return end
    EllesmereUI.TextTags.AddFormatAccessor(rgn, label,
        function() return getDB()[fk] end,
        function(v) getDB()[fk] = v; apply() end,
        function() return getDB()[ck] == "custom" end)
end

-- Level settings are shared by the unit, and edited from its level-text cogs.
function ns.UF_CoreTextRows(prefix, contentDefault, get, set, rows)
    rows = ns.UF_NameFormatRows(prefix, contentDefault, get, set, rows)
    local content = get(prefix .. "Content", contentDefault)
    local parsed = content == "custom"
        and EllesmereUI.TextTags.Parse(ns.UF_TextTags, get(prefix .. "CustomFormat"))
    local hasLevel = content == "level" or content == "levelname" or content == "namelevel"
        or (parsed and parsed.has.level)
    if not hasLevel then return rows end
    rows[#rows + 1] = { type="toggle", label="Level Text: Difficulty Color",
            get=function() return get("levelDifficultyColor", false) == true end,
        set=function(v)
            set("levelDifficultyColor", v)
            ns._UFO_OptEnv.UpdatePreview()
        end }
    rows[#rows + 1] = { type="toggle", label="Level Text: Include Friendly",
            disabled=function() return get("levelDifficultyColor", false) ~= true end,
        disabledTooltip="Level Text: Difficulty Color",
        get=function() return get("levelDifficultyColorFriendly", false) == true end,
        set=function(v)
            set("levelDifficultyColorFriendly", v)
            ns._UFO_OptEnv.UpdatePreview()
        end }
    rows[#rows + 1] = { type="toggle", label="Level Text: Classification",
        tooltip="Adds + for elites, R for rares, and R+ for rare elites.",
        get=function() return get("levelClassification", false) == true end,
        set=function(v) set("levelClassification", v or nil) end }
    return rows
end

-- Keep the unit-frame settings and inline controls; only the list changes.
function ns.UFO_BuildTextSlots(W, parent, y, opts)
    local header, headerH = W:SectionHeader(parent, "CORE TEXT POSITIONS", y)
    y = y - headerH
    parent._ufTextHeader = header
    local slots, order, values = opts.slots, {}, {}
    local byKey, cells, targets = {}, {}, {}
    local textValues = CopyTable(opts.values)
    -- Remove in the house BAD red with the close X at the row's right edge: 12px,
    -- at the list delete buttons' 0.75 alpha; both brighten on hover.
    textValues.none = "Remove"
    textValues._menuOpts = {
        icon = function(key)
            if key == "none" then return "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png" end
        end,
        iconSize = function() return 12 end,
        iconClearScroll = true,
        iconColor = function() return 1, 0.35, 0.35, 0.75 end,
        labelColor = function(key)
            if key == "none" then return 1, 0.35, 0.35, 0.8 end
        end,
    }
    local function Notify(key)
        ns._ufTextNotify = { unit = opts.unit, key = key }
    end
    -- Add, Move and a content pick write more than one key (a pick clears
    -- another slot showing the same unique content): one undo step over every
    -- key of the unit's settings they change (undo writes them back, applies).
    -- fmt names the change: Add/Move the text's position before (from) and
    -- after (to), a content pick the slot's content.
    local undoAt
    local function UndoAt()
        return EllesmereUI.L(undoAt and values[undoAt] or "None")
    end
    local function WithUndo(frame, fmt, fn, a, b, from, to)
        undoAt = from
        local u = frame and EllesmereUI._UndoBegin(frame, nil, opts.apply, "diff", fmt, nil, opts.db)
        fn(a, b)
        undoAt = to
        if u then EllesmereUI._UndoEnd(u) end
        undoAt = nil
    end
    local addFrame
    -- Hold to Peek builds this page under the other profile: a text only the
    -- active profile has keeps its cell there (struck, EllesmereUI.CompareInA).
    local CIA = EllesmereUI.CompareInA
    for i = 1, #slots do
        local s = slots[i]
        order[i], values[s.key], byKey[s.key] = s.key, s.position, s
        if textValues.custom then
            -- Custom is an action entry: it opens the format popup, and a saved
            -- format selects it for the slot (a selection rebuilds the page). The
            -- save is one undo step on the dropdown's row (btn); rawSet, as a
            -- content step of its own would copy the root after the template.
            s.cfg.values = ns.UFO_CustomTextValues(textValues, s.cfg.getValue, function(btn)
                ns.UFO_EditCustomText(s.key, opts.db(), opts.unit, function()
                    Notify(s.key)
                    s.rawSet("custom")
                end, { frame = btn, deep = opts.db, after = opts.apply })
            end)
        else
            s.cfg.values = textValues
        end
        -- Compare Profiles: a slot set to Remove shows nothing in that profile
        s.cfg.cmpGone = function(v) return v == "none" end
        if s.cfg.getValue() ~= "none" or (CIA and (CIA(s.cfg.getValue) or "none") ~= "none") then
            cells[#cells + 1] = s
        end
        -- The content pick as one diff step on the slot's row (s.rgn, set by
        -- Finish); the dropdown's own step hands over to it. Add calls rawSet.
        local rawSet = s.cfg.setValue
        local function Content()
            local t = textValues[s.cfg.getValue()]
            if type(t) == "table" then t = t.text end
            return type(t) == "string" and EllesmereUI.L(t) or nil
        end
        s.rawSet = rawSet
        s.cfg.setValue = function(v) WithUndo(s.rgn, Content, rawSet, v) end
    end
    local function Assigned(key)
        local s = byKey[key]
        return s and s.cfg.getValue() ~= "none"
    end
    local function Kept(key) return Assigned(key) or (CIA and CIA(Assigned, key)) or false end
    local function Full()
        for i = 1, #slots do
            if not Assigned(slots[i].key) then return false end
        end
        return true
    end
    local function Candidate()
        for i = 1, #opts.contentOrder do
            local v = opts.contentOrder[i]
            if v ~= "---" and ns.UF_IsUniqueContent(v) then
                local used = false
                for j = 1, #slots do
                    if slots[j].cfg.getValue() == v then used = true; break end
                end
                if not used then return v end
            end
        end
    end
    local function Add(key)
        local v = Candidate()
        if Assigned(key) or not byKey[key] or not v then
            EllesmereUI:RefreshPage(true); return
        end
        Notify(key)
        WithUndo(addFrame, UndoAt, byKey[key].rawSet, v, nil, nil, key)
    end
    local function MoveWrite(source, dest)
        local db = opts.db()
        local content = byKey[source].cfg.getValue()
        local size = db[source .. "Size"] or db.textSize or 12
        for i = 1, #MOVE_KEYS do
            local suffix = MOVE_KEYS[i]
            -- The format moves only with Custom; otherwise the destination keeps its own.
            if suffix ~= "CustomFormat" or content == "custom" then
                local v = db[source .. suffix]
                if type(v) == "table" then v = CopyTable(v) end
                db[dest .. suffix] = v
            end
        end
        db[dest .. "Size"] = size
        if dest == "extraText" then
            db.extraTextAlign = source == "rightText" and "right" or source == "centerText" and "center" or "left"
        end
        db[dest .. "Content"], db[source .. "Content"] = content, "none"
        Notify(dest)
        opts.apply()
        EllesmereUI:RefreshPage(true)
    end
    -- A pick that moves nothing only resyncs the page (no undo step).
    local function Move(source, dest, frame)
        if source == dest then return end
        if not Assigned(source) or not byKey[dest] or Assigned(dest) then
            EllesmereUI:RefreshPage(true); return
        end
        WithUndo(frame, UndoAt, MoveWrite, source, dest, source, dest)
    end

    local addOpen
    local addCfg = { type="button", text="+ Add Text Slot", width=220,
        onClick=function() if addOpen then addOpen() end end,
        disabled=function() return Full() or Candidate() == nil end,
        -- Whole sentences: shown as they are, not inside the requirement wrapper.
        disabledTooltip=function()
            if Full() then return "Every text position is full." end
            return "Every text is already shown."
        end,
        rawTooltip=true }
    cells[#cells + 1] = addCfg
    local function Config(c)
        if not c then return EllesmereUI.BlankRowCfg() end
        return c.cfg or c
    end
    local firstRow
    local function Finish(row, side, cell)
        if not cell then return end
        firstRow = firstRow or row
        local rgn = row[side]
        if cell == addCfg then
            -- Compare Profiles (never Spec Overrides): the positions this
            -- profile leaves free; the other profile's texts there mark this row,
            -- an import picks the text there (a Custom one with its template).
            local accs = {}
            for i = 1, #slots do
                local s = slots[i]
                if not Kept(s.key) then
                    local get = s.cfg.getValue
                    accs[#accs + 1] = { type = "dropdown", text = s.position, values = textValues,
                        order = s.cfg.order, cmpWhole = true, undoAfter = opts.apply,
                        cmpShown = function() return Assigned(s.key) end,
                        getValue = function()
                            local v = get()
                            if v == "custom" then return v, opts.db()[s.key .. "CustomFormat"] end
                            return v ~= "none" and v or nil
                        end,
                        setValue = function(v, fmt)
                            if v == "custom" then opts.db()[s.key .. "CustomFormat"] = fmt end
                            s.rawSet(v or "none")
                        end }
                end
            end
            rgn._cmpCfg = #accs > 0 and { type = "multi", text = "Core Text Positions", accessors = accs } or nil
            if not EllesmereUI._prebuilding then
                addFrame = rgn._control
                addOpen = EllesmereUI.AttachButtonMenu(rgn._control, { width=220,
                    order=order, values=values, setValue=Add,
                    itemDisabled=function(v) return Assigned(v) or Candidate() == nil end })
            end
            return
        end
        if not cell.key then return end
        targets[cell.key] = { row=row, side=side }
        cell.rgn = rgn
        local function FormatAccessor()
            if cell.cfg.values and cell.cfg.values.custom then
                ns.UFO_AddCustomFormatAccessor(rgn, cell.position, cell.key, cell.cfg.getValue(), opts.db, opts.apply)
            end
        end
        -- A hidden build: the slot's cogs, for search and Compare Profiles, and its template
        if EllesmereUI._prebuilding then
            pcall(cell.decorate, rgn)
            FormatAccessor()
            return
        end
        EllesmereUI.BuildRowLabelMenu(rgn, { order=order, values=values,
            getValue=function() return cell.key end,
            setValue=function(v) Move(cell.key, v, rgn) end,
            itemDisabled=function(v)
                if not Assigned(cell.key) then return true end
                if v ~= cell.key and Assigned(v) then return true end
            end,
            tooltip="Choose this text's slot position." })
        cell.decorate(rgn)
        FormatAccessor()
        local pending = ns._ufTextNotify
        if pending and pending.unit == opts.unit and pending.key == cell.key then
            ns._ufTextNotify = nil
            -- The slot read now, while this build's cell is its dress.
            local snap = EllesmereUI._SOAttribution(rgn)
            EllesmereUI._NotifySettingWrite(rgn, snap)
        end
    end
    for i = 1, #cells, 2 do
        local row, h = W:DualRow(parent, y, Config(cells[i]), Config(cells[i + 1]))
        y = y - h
        Finish(row, "_leftRegion", cells[i])
        Finish(row, "_rightRegion", cells[i + 1])
    end
    parent._ufTextCells = targets
    if not EllesmereUI._prebuilding then
        -- Presets/spec changes can alter the list while the page is cached.
        local saved = {}
        for i = 1, #slots do saved[i] = slots[i].cfg.getValue() end
        ns._ufTextChecks = ns._ufTextChecks or {}
        ns._ufTextChecks[opts.page] = function()
            local db = opts.liveDB()
            for i = 1, #slots do
                if (db[slots[i].key .. "Content"] or slots[i].default) ~= saved[i] then return true end
            end
            return false
        end
    end
    return y, firstRow
end

function ns.UFO_TextClickTarget(parent, key, section, fallback)
    local c = parent._ufTextCells and parent._ufTextCells[key]
    return { section=c and parent._ufTextHeader or section, target=c and c.row or fallback,
        slotSide=c and (c.side == "_leftRegion" and "left" or "right") or nil }
end
