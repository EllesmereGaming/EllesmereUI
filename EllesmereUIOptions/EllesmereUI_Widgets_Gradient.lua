if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Widgets_Gradient.lua
--  The gradient swatch and the gradient picker: one swatch that shows a
--  setting's gradient as it is drawn and, clicked, opens the color picker with
--  a header of its own (the two stops on the ramp, swap and direction, and the
--  selected stop's mode chips). Loads right after EllesmereUI_Widgets_Color.lua,
--  whose popup it runs its session in.
--  The key helpers (KeySnapshot, CopyGradientKeys, SameGradientKeys,
--  GradientPickerKeys, GradientEndModes) are pure and defined at load, so an
--  options file may capture them at load. The swatch and the picker are
--  DEFERRED: that body runs on the first EllesmereUI:EnsureLoaded() call.
--
--  A view over the settings a gradient already has: nothing is stored here and
--  no setting is renamed or moved. A swatch entry (a multiSwatch row's, or one
--  handed to BuildInlineSwatches) becomes a gradient swatch by carrying
--  gradientPicker; its own getValue / setValue / hasAlpha stay the END color
--  as picked (getValue: the stored color, also while an End mode is on):
--
--    { tooltip = "Gradient", hasAlpha = true,
--      getValue = function() return r, g, b, a end,        -- the picked end color
--      setValue = function(r, g, b, a) ... end,
--      disabled = fn, disabledTooltip = ...,               -- as on any swatch: reasons
--                                                          -- other than "it is off"
--      gradientPicker = {
--          enabled    = function() return bool end,
--          setEnabled = function(on) ... end,
--          dir        = function() return "HORIZONTAL" | "VERTICAL" end,
--          setDir     = function(dir) ... end,
--          start      = function() return r, g, b, a end,  -- the color it starts from,
--                                                          -- as drawn (a class color too)
--          setStart   = function(r, g, b, a) ... end,      -- writes the custom start color
--                                                          -- and selects Custom; nil: Start
--                                                          -- cannot be picked here
--          startLocked = function() return bool end,   -- true: not now (a mode that
--                                                          -- picks the start color itself;
--                                                          -- no Start chips then)
--          startHasAlpha = bool,
--          startNote  = string or function,                -- Start's tooltip (why it shows
--                                                          -- a color that was not picked)
--          startModes = { entry, ... },                    -- Start's chips after Custom: the
--                                                          -- row's own plain color modes
--          startCustom = function() return r, g, b, a end, -- the row's own picked start color
--                                                          -- as stored (the Custom chip writes
--                                                          -- it through setStart); required
--                                                          -- with startModes
--          endModes   = { entry, ..., clear = fn },        -- End's chips after Custom
--                                                          -- (EllesmereUI.GradientEndModes);
--                                                          -- clear(): the Custom chip, the
--                                                          -- End mode unset
--          captureStart = true,                            -- Start is a setting of this slot
--                                                          -- that no other swatch edits
--          noOff      = true,                              -- the row's own control turns the
--                                                          -- gradient on and off (no other
--                                                          -- swatch of the list does)
--          snapshot   = function() return restore end,     -- restore(): everything the
--                                                          -- setters above and the chips can
--                                                          -- change (mode keys too), put back
--                                                          -- exactly (Cancel)
--      } }
--
--  A chip entry: { id = "class", label = "Class", on = fn() -> bool (the stop
--  follows it now), set = fn() (selects it: writes, repaints), color = fn() ->
--  r, g, b[, a] (the color as drawn for the player), follows = string or fn
--  (its tooltip line, "Follows each unit's class color") }.
--
--  Off is the swatch dimmed. As with a row's other swatches, a click on a
--  dimmed one only turns it on (with the colors it has); a click on a lit one
--  opens the picker, whose Cancel puts back what was there when it opened.
--  The picker has no Off: while the gradient is on, the list's other swatches
--  dim, and a click on one turns it off (EllesmereUI.GradientSibling). A
--  gradient swatch with no other swatch in its list needs an off switch of its
--  own beside it (the Mini Frames border cog). The settings search finds the
--  swatch as "Gradient" under its row (EllesmereUI._RegisterGradientSearch,
--  which the swatch builders call).
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI

-------------------------------------------------------------------------------
--  EllesmereUI.KeySnapshot(t, onRestore, key, ...) -> restore
--  The listed keys of t as they stand. restore() puts them back exactly: an
--  unset key is unset again, and a color table is the same table with the
--  values it had, whether a setter replaced it or wrote into it. Then
--  onRestore() runs (the caller's repaint). For a gradient swatch's snapshot.
-------------------------------------------------------------------------------
-- What each restore captured, for SnapHolds (weak: a dropped restore goes).
local snapOf = setmetatable({}, { __mode = "k" })

-- True when the keys of a KeySnapshot restore still hold what it captured
-- (a color table by content). Not a KeySnapshot restore: false.
local function SnapHolds(restore)
    local s = restore and snapOf[restore]
    if not s then return false end
    for i = 1, s.n do
        local v, c = s.t[s.keys[i]], s.copies[i]
        if c then
            if type(v) ~= "table" then return false end
            for k, x in pairs(c) do if v[k] ~= x then return false end end
            for k in pairs(v) do if c[k] == nil then return false end end
        elseif v ~= s.vals[i] then
            return false
        end
    end
    return true
end

function EllesmereUI.KeySnapshot(t, onRestore, ...)
    local n = select("#", ...)
    local keys, vals, copies = { ... }, {}, {}
    for i = 1, n do
        local v = t[keys[i]]
        vals[i] = v
        if type(v) == "table" then
            local c = {}
            for k, x in pairs(v) do c[k] = x end
            copies[i] = c
        end
    end
    local function restore()
        for i = 1, n do
            local v, c = vals[i], copies[i]
            if c then
                for k in pairs(v) do v[k] = nil end
                for k, x in pairs(c) do v[k] = x end
            end
            t[keys[i]] = v
        end
        if onRestore then onRestore() end
    end
    snapOf[restore] = { t = t, n = n, keys = keys, vals = vals, copies = copies }
    return restore
end

--- An undo record (_UndoBegin's own, a slot's _undoRecord) over KeySnapshots:
--- snapshot() takes one before a step's first write and one after its last.
--- For a write into several keys of a table too large to diff (EllesmereUIDB).
function EllesmereUI._KeyUndoRecord(snapshot)
    return {
        new = function() return {} end,
        open = function(rec) if rec.old == nil then rec.old = snapshot() or false end end,
        close = function(rec)
            rec.new = snapshot() or false
            return rec.old and not SnapHolds(rec.old) or false
        end,
        holds = function(rec, side) return SnapHolds(rec[side]) end,
        apply = function(rec, side) if rec[side] then rec[side]() end end,
    }
end

-------------------------------------------------------------------------------
--  EllesmereUI.CopyGradientKeys(src, dst, prefix) / SameGradientKeys(a, b, prefix)
--  The Gradient an Apply to All link carries with the color it copies, kept as
--  <prefix>GradientEnabled / Dir / Color / EndMode (unset = off; the end color
--  copied as a new table), and the link's synced test (two gradients off are
--  the same).
-------------------------------------------------------------------------------
function EllesmereUI.CopyGradientKeys(src, dst, prefix)
    local c = src[prefix .. "GradientColor"]
    dst[prefix .. "GradientEnabled"] = src[prefix .. "GradientEnabled"]
    dst[prefix .. "GradientDir"] = src[prefix .. "GradientDir"]
    dst[prefix .. "GradientColor"] = c and { r = c.r, g = c.g, b = c.b, a = c.a } or nil
    dst[prefix .. "GradientEndMode"] = src[prefix .. "GradientEndMode"]
end
function EllesmereUI.SameGradientKeys(a, b, prefix)
    local on = a[prefix .. "GradientEnabled"] or false
    if on ~= (b[prefix .. "GradientEnabled"] or false) then return false end
    if not on then return true end
    if (a[prefix .. "GradientDir"] or "HORIZONTAL") ~= (b[prefix .. "GradientDir"] or "HORIZONTAL") then return false end
    if a[prefix .. "GradientEndMode"] ~= b[prefix .. "GradientEndMode"] then return false end
    local ca, cb = a[prefix .. "GradientColor"], b[prefix .. "GradientColor"]
    return (ca and ca.r or 0.20) == (cb and cb.r or 0.20) and (ca and ca.g or 0.20) == (cb and cb.g or 0.20)
        and (ca and ca.b or 0.80) == (cb and cb.b or 0.80) and (ca and ca.a or 1) == (cb and cb.a or 1)
end

-------------------------------------------------------------------------------
--  EllesmereUI.GradientPickerKeys(getTable, onKey, dirKey, apply, extra, getWriteTable) -> gradientPicker
--  The enabled / setEnabled / dir / setDir of a gradient kept as t[onKey] and
--  t[dirKey] in the table getTable() returns (nil: nothing is read or written);
--  apply() repaints after a write. extra: the entry's other fields (start,
--  setStart, snapshot, ...), which is the table returned. getWriteTable
--  (optional): the table the writes go to, where it differs from the one read
--  (a write that first turns its owner's own settings on).
-------------------------------------------------------------------------------
function EllesmereUI.GradientPickerKeys(getTable, onKey, dirKey, apply, extra, getWriteTable)
    local gp = extra or {}
    local getW = getWriteTable or getTable
    gp.enabled = function()
        local t = getTable()
        return (t and t[onKey]) and true or false
    end
    gp.setEnabled = function(on)
        local t = getW(); if not t then return end
        t[onKey] = on and true or false
        apply()
    end
    gp.dir = function()
        local t = getTable()
        return t and t[dirKey] or "HORIZONTAL"
    end
    gp.setDir = function(dir)
        local t = getW(); if not t then return end
        t[dirKey] = dir
        apply()
    end
    return gp
end

-------------------------------------------------------------------------------
--  EllesmereUI.GradientEndModes(getTable, key, apply, ids, getWriteTable, follows, colors)
--    -> endModes, setEndMode
--  The End stop's chips of a gradient whose end color can follow a mode, kept
--  as t[key] (the site's <x>GradientEndMode) in the table getTable() returns:
--  unset = the picked end color (the gradient as it always was); "class" /
--  "power" / "accent" = that color with the picked color's alpha (the runtime
--  resolves it through EllesmereUI.GradientEndColor). ids: the modes offered,
--  in the chips' order (unknown ids are skipped). apply() repaints after a
--  write. getWriteTable (optional): the table writes go to, as in
--  GradientPickerKeys. follows (optional): { [id] = string or fn }, a chip's
--  tooltip line in place of the default (an element that is not a unit's:
--  "Follows your class color"). colors (optional): { [id] = fn -> r, g, b },
--  a chip's color where the element draws another than the player's (a bar
--  whose power type is its own: the spec's, a Power Type override). endModes:
--  the gradientPicker's endModes list (entries labeled "Class" / "Power" /
--  "Accent", each color the player's unless colors names one),
--  with endModes.clear() for its Custom chip (the key unset). setEndMode(id or
--  nil) writes the key and repaints. Nothing is written until a chip is picked.
-------------------------------------------------------------------------------
local END_MODE_LABELS = { class = "Class", power = "Power", accent = "Accent" }
local END_MODE_FOLLOWS = {
    class = "Follows each unit's class color",
    power = "Follows each unit's power color",
    accent = "Follows the accent color",
}
function EllesmereUI.GradientEndModes(getTable, key, apply, ids, getWriteTable, follows, colors)
    local getW = getWriteTable or getTable
    local function setEndMode(id)
        local t = getW(); if not t then return end
        t[key] = id
        apply()
    end
    local list = {}
    for i = 1, #ids do
        local id = ids[i]
        if END_MODE_LABELS[id] then
            list[#list + 1] = {
                id = id,
                label = END_MODE_LABELS[id],
                on = function()
                    local t = getTable()
                    return t ~= nil and t[key] == id
                end,
                set = function() setEndMode(id) end,
                -- The element's own color for the mode, else the player's (nil
                -- when none is found).
                color = (colors and colors[id]) or function() return EllesmereUI.GradientEndColor(id) end,
                follows = (follows and follows[id]) or END_MODE_FOLLOWS[id],
            }
        end
    end
    list.clear = function() setEndMode(nil) end
    return list, setEndMode
end

-------------------------------------------------------------------------------
--  The picker's header: Start and End stops on the ramp's ends, swap and
--  direction as glyph buttons right of it, and a row of the selected stop's
--  mode chips. Built on the first session and kept; each session hands it its
--  own table of handlers (header._session).
-------------------------------------------------------------------------------
EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = function()
-- Page reuse: the swatch goes through the options frame pool
-- (EllesmereUI_FramePool.lua), as the color swatch does; the picker's header is
-- built once on the color picker popup, which is no pool host.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolGen = EllesmereUI._Pool.Gen
local PoolIsIdle = EllesmereUI._Pool.IsIdle
local PP = EllesmereUI.PanelPP
local MakeFont = EllesmereUI.MakeFont
local ELLESMERE_GREEN = EllesmereUI.ELLESMERE_GREEN
local TEXT_DIM_A = EllesmereUI.TEXT_DIM_A
local ShowWidgetTooltip = EllesmereUI.ShowWidgetTooltip
local HideWidgetTooltip = EllesmereUI.HideWidgetTooltip
local WI = EllesmereUI._widgetInternals
local PrebuildStandIn = WI.PrebuildStandIn

local DIR_VALUES = { HORIZONTAL = "Horizontal", VERTICAL = "Vertical" }
local DIR_ORDER = { "HORIZONTAL", "VERTICAL" }
-- Glyphs: swap, and the direction the ramp runs (start to end).
local ICONS = EllesmereUI.MEDIA_PATH .. "icons/"
local ICON_SWAP = ICONS .. "sync.png"
local ICON_DIR = { HORIZONTAL = ICONS .. "eui-arrow-right.png", VERTICAL = ICONS .. "eui-arrow-up3.png" }

-- Two colors every paint reuses: SetGradient reads them as it is called.
local paintFrom, paintTo = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 1)
local function PaintGradient(tex, dir, sr, sg, sb, sa, er, eg, eb, ea)
    paintFrom:SetRGBA(sr or 0, sg or 0, sb or 0, sa or 1)
    paintTo:SetRGBA(er or 0, eg or 0, eb or 0, ea or 1)
    tex:SetColorTexture(1, 1, 1, 1)
    tex:SetGradient(dir == "VERTICAL" and "VERTICAL" or "HORIZONTAL", paintFrom, paintTo)
end

local function IsOn(gp)
    return gp.noOff or (gp.enabled() and true or false)
end

-- Start can be picked in this picker right now.
local function CanStart(gp)
    return gp.setStart ~= nil and not (gp.startLocked and gp.startLocked())
end

-- The entry of a chip list that is on now; nil: Custom.
local function ActiveEntry(list)
    if not list then return nil end
    for i = 1, #list do
        local e = list[i]
        if e.on() then return e end
    end
    return nil
end
local function FindEntry(list, id)
    if not list or id == nil then return nil end
    for i = 1, #list do
        if list[i].id == id then return list[i] end
    end
    return nil
end
-- A stop's chips besides Custom (Start's only while Start can be picked), or nil.
local function ModesOf(gp, which)
    local list
    if which == "start" then
        if not CanStart(gp) then return nil end
        list = gp.startModes
    else
        list = gp.endModes
    end
    if list and #list > 0 then return list end
    return nil
end
-- The end color as drawn: the End mode's color with the picked alpha, else the
-- picked color.
local function EndShown(gp, sc)
    local r, g, b, a = sc.getValue()
    local e = ActiveEntry(gp.endModes)
    if e then
        local mr, mg, mb = e.color()
        if mr then return mr, mg, mb, a end
    end
    return r, g, b, a
end
-- The start color as stored (what its Custom chip writes back).
local function StartOwn(gp)
    return (gp.startCustom or gp.start)()
end
local function FollowsText(e)
    local f = e.follows
    if type(f) == "function" then f = f() end
    return f
end
-- The dimmed color area's tooltip while the selected stop follows a mode.
local function LockTip()
    return EllesmereUI.DisabledTooltip("Custom Color")
end

local STOP_SZ = 26
local ICON_SZ, ICON_GAP = 20, 4
local CHIP_H, CHIP_GAP, CHIP_PAD = 18, 4, 9
local ROW_GAP, HEADER_PAD = 8, 14
-- The header: the stops' row, and the chip row when either stop has modes.
local HEADER_H = STOP_SZ + HEADER_PAD
local HEADER_H_MODES = STOP_SZ + ROW_GAP + CHIP_H + HEADER_PAD
-- The color area's height in a gradient session (a plain session keeps 200).
local PAD_H = 140
local header

local function BuildHeader(popup)
    local h = CreateFrame("Frame", nil, popup)
    h:SetFrameLevel(popup:GetFrameLevel() + 2)
    h:Hide()

    -- A stop: a click selects it (the selected one has the accent outline); it
    -- names itself on hover, with what it follows while on a mode.
    local function MakeStop(which)
        local b = CreateFrame("Button", nil, h)
        b:SetSize(STOP_SZ, STOP_SZ)
        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        b._tex = tex
        b._brd = EllesmereUI.MakeRoundedBorder(b, 1, 1, 1, 0.35, tex)
        b:SetScript("OnClick", function()
            local s = h._session
            if s then s.Select(which) end
        end)
        b:SetScript("OnEnter", function(self)
            local s = h._session
            local tip = s and s.StopTip(which)
            if tip then ShowWidgetTooltip(self, tip) end
        end)
        b:SetScript("OnLeave", function() HideWidgetTooltip() end)
        return b
    end
    h.startBtn = MakeStop("start")
    h.startBtn:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
    h.endBtn = MakeStop("end")

    -- Swap and Direction: glyph buttons right of the ramp, centered on the stops.
    local function MakeIcon(tip, onClick)
        local b = CreateFrame("Button", nil, h)
        b:SetSize(ICON_SZ, ICON_SZ)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
        icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
        b._icon = icon
        EllesmereUI.SetGlyphAlpha(b, 0.4)
        b:SetScript("OnEnter", function(self)
            EllesmereUI.SetGlyphAlpha(self, 0.7)
            ShowWidgetTooltip(self, tip())
        end)
        b:SetScript("OnLeave", function(self)
            EllesmereUI.SetGlyphAlpha(self, 0.4)
            HideWidgetTooltip()
        end)
        b:SetScript("OnClick", function(self)
            local s = h._session
            if not s then return end
            onClick(s)
            -- The tooltip follows the click (the direction's names the new one).
            if self:IsMouseOver() then ShowWidgetTooltip(self, tip()) end
        end)
        return b
    end
    local dirBtn = MakeIcon(function()
        local s = h._session
        local dir = s and s.Dir() or "HORIZONTAL"
        return EllesmereUI.L("Gradient Direction") .. ": " .. EllesmereUI.L(DIR_VALUES[dir])
    end, function(s) s.ToggleDir() end)
    dirBtn:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -(STOP_SZ - ICON_SZ) / 2)
    local swap = MakeIcon(function() return "Swap the start and end colors" end, function(s) s.Swap() end)
    swap._icon:SetTexture(ICON_SWAP)
    swap:SetPoint("RIGHT", dirBtn, "LEFT", -ICON_GAP, 0)
    h.dir, h.swap = dirBtn, swap

    local ramp = CreateFrame("Frame", nil, h)
    ramp:SetPoint("TOPLEFT", h.startBtn, "TOPRIGHT", 8, 0)
    ramp:SetPoint("BOTTOMRIGHT", h.endBtn, "BOTTOMLEFT", -8, 0)
    local rampTex = ramp:CreateTexture(nil, "ARTWORK")
    rampTex:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(ramp, 1, 1, 1, 0.12, rampTex)
    h.ramp, h.rampTex = ramp, rampTex

    -- Row 2: the selected stop's chips, Custom first. Pills pooled by index.
    local chipRow = CreateFrame("Frame", nil, h)
    chipRow:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -(STOP_SZ + ROW_GAP))
    chipRow:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -(STOP_SZ + ROW_GAP))
    chipRow:SetHeight(CHIP_H)
    chipRow:Hide()
    local chips = {}
    h.chipRow, h.chips = chipRow, chips

    local function PaintChip(c)
        if c._active then
            c._brd:SetColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            c._brd:SetWidth(2)
            c._fs:SetAlpha(0.95)
        else
            c._brd:SetColor(1, 1, 1, c._hover and 0.45 or 0.2)
            c._brd:SetWidth(1)
            c._fs:SetAlpha(c._hover and 0.8 or TEXT_DIM_A)
        end
    end
    local function Chip(i)
        local c = chips[i]
        if c then return c end
        c = CreateFrame("Button", nil, chipRow)
        c:SetHeight(CHIP_H)
        if i == 1 then
            c:SetPoint("LEFT", chipRow, "LEFT", 0, 0)
        else
            c:SetPoint("LEFT", chips[i - 1], "RIGHT", CHIP_GAP, 0)
        end
        local fs = MakeFont(c, 10, nil, 1, 1, 1)
        fs:SetPoint("CENTER", c, "CENTER", 0, 0)
        c._fs = fs
        c._brd = EllesmereUI.MakeRoundedBorder(c, 1, 1, 1, 0.2)
        c:SetScript("OnEnter", function(self)
            self._hover = true
            PaintChip(self)
            local tip = self._entry and FollowsText(self._entry)
            if tip then ShowWidgetTooltip(self, tip) end
        end)
        c:SetScript("OnLeave", function(self)
            self._hover = false
            PaintChip(self)
            HideWidgetTooltip()
        end)
        c:SetScript("OnClick", function(self)
            local s = h._session
            if s then s.Pick(self._entry) end
        end)
        chips[i] = c
        return c
    end
    -- Chip i for entry (false: Custom), lit when active.
    local function DressChip(i, entry, active)
        local c = Chip(i)
        c._entry, c._active = entry, active
        c._fs:SetText(EllesmereUI.L(entry and (entry.label or entry.id) or "Custom"))
        c:SetWidth(math.floor((c._fs:GetStringWidth() or 0) + 0.5) + CHIP_PAD * 2)
        PaintChip(c)
        c:Show()
    end

    -- The stops and the ramp alone (every step of a color drag); the ramp runs
    -- the way the gradient does.
    function h.PaintColors(s)
        local sr, sg, sb, sa = s.Start()
        local er, eg, eb, ea = s.End()
        h.startBtn._tex:SetColorTexture(sr or 0, sg or 0, sb or 0, sa or 1)
        h.endBtn._tex:SetColorTexture(er or 0, eg or 0, eb or 0, ea or 1)
        PaintGradient(rampTex, s.Dir(), sr, sg, sb, sa, er, eg, eb, ea)
    end

    -- Everything: which stop is under edit, swap, the direction and the chips.
    function h.Refresh(s)
        h.PaintColors(s)
        local sel = s.Selected()
        local ar, ag, ab = ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b
        local on, off = h.endBtn._brd, h.startBtn._brd
        if sel == "start" then on, off = off, on end
        on:SetColor(ar, ag, ab, 1); on:SetWidth(2)
        off:SetColor(1, 1, 1, 0.35); off:SetWidth(1)
        -- The End stop closes the ramp left of the glyphs that show.
        local canSwap = s.CanSwap()
        swap:SetShown(canSwap)
        h.endBtn:ClearAllPoints()
        h.endBtn:SetPoint("RIGHT", canSwap and swap or dirBtn, "LEFT", -10, 0)
        dirBtn._icon:SetTexture(ICON_DIR[s.Dir()])
        -- The chip row stays for the whole session while either stop has modes
        -- (a stop without any shows it empty), so the popup never jumps.
        local n = 0
        local reserve = s.Reserve()
        chipRow:SetShown(reserve)
        if reserve then
            local list = s.ModesOf(sel)
            if list then
                local active = s.ActiveOf(sel)
                n = 1
                DressChip(1, false, active == nil)
                for i = 1, #list do
                    n = n + 1
                    DressChip(n, list[i], active == list[i])
                end
            end
        end
        for i = n + 1, #chips do
            local c = chips[i]
            c:Hide()
            c._entry, c._active, c._hover = nil, nil, nil
        end
    end

    return h
end

-------------------------------------------------------------------------------
--  One picker session, opened from a gradient swatch.
-------------------------------------------------------------------------------
local function OpenPicker(swatch, parentFrame, sc, UpdateSwatch)
    local gp = sc.gradientPicker
    local popup = WI.ColorPickerPopup()
    if not header then header = BuildHeader(popup) end
    local h = header

    -- The dress the picker opens on (page reuse can dress this swatch again
    -- for another use while it is open) and the slot it writes for (Spec
    -- Overrides): as the color swatch keeps them.
    local openGen = PoolGen(swatch)
    local function SameDress() return PoolGen(swatch) == openGen and not PoolIsIdle(swatch) end
    local openSlot = EllesmereUI._SOAttribution(parentFrame, {})

    -- What Cancel puts back: the caller's exact snapshot, else the values read
    -- here, through the setters (modes included).
    local restore = gp.snapshot and gp.snapshot()
    local wasDir = gp.dir()
    local eR, eG, eB, eA = sc.getValue()
    local sR, sG, sB, sA
    if gp.setStart then sR, sG, sB, sA = StartOwn(gp) end
    local startWas, endWas = ActiveEntry(gp.startModes), ActiveEntry(gp.endModes)
    local changed, startTouched = false, false
    -- The chip row for the whole session while either stop has modes.
    local reserve = ModesOf(gp, "start") ~= nil or ModesOf(gp, "end") ~= nil

    -- Undo: one step per opening, a diff of the module profile. Undo and redo
    -- write its keys back, then a snapshot of what they left is restored at
    -- once: the same values again and the caller's own repaint. Without a
    -- snapshot the writes stay barriers. A module with no profile of its own
    -- (keys in EllesmereUIDB) records the opening as two snapshots instead:
    -- before its first write and after its last. Only for a KeySnapshot
    -- (SnapHolds can read it); any other snapshot keeps the barrier.
    local undoGroup = {}
    local undoAfter = gp.snapshot and function()
        local r = gp.snapshot()
        if r then r() end
    end
    local undoOwn = restore and snapOf[restore] and EllesmereUI._KeyUndoRecord(gp.snapshot)
    local function UndoBegin(same)
        local u = undoAfter and same and EllesmereUI._UndoBegin(parentFrame, nil, undoAfter, "diff", nil, undoGroup, true, undoOwn)
        if u and u.fresh then
            -- After the element's own name (a manager page, a module popup).
            local tag = EllesmereUI.L("Gradient")
            u.labelTag = u.labelTag and (u.labelTag .. ", " .. tag) or tag
        elseif u then
            -- A later write of the opening: its first one proved the keys
            -- live in the root, so back at the start is no barrier.
            u.quiet = true
        end
        return u
    end

    local function Write(fn, ...)
        local same = SameDress()
        local u = UndoBegin(same)
        fn(...)
        changed = true
        EllesmereUI._NotifySettingWrite(same and parentFrame or nil, openSlot)
        EllesmereUI._settingsChanged = true
        if u then EllesmereUI._UndoEnd(u) end
        if same and SameDress() then UpdateSwatch() end
    end

    local sel = "end"
    -- The mode a stop follows now (nil: its picked color).
    local function StopEntry(which)
        local list = ModesOf(gp, which)
        return list and ActiveEntry(list) or nil
    end

    local S = {}
    function S.Selected() return sel end
    function S.Start() return gp.start() end
    function S.End() return EndShown(gp, sc) end
    function S.CanSwap() return CanStart(gp) end
    function S.Dir() return gp.dir() == "VERTICAL" and "VERTICAL" or "HORIZONTAL" end
    function S.Reserve() return reserve end
    function S.ModesOf(which) return ModesOf(gp, which) end
    function S.ActiveOf(which) return StopEntry(which) end
    function S.StopTip(which)
        local tip = EllesmereUI.L(which == "start" and "Start color" or "End color")
        local extra
        local e = StopEntry(which)
        if e then
            extra = FollowsText(e)
        elseif which == "start" then
            extra = gp.startNote
            if type(extra) == "function" then extra = extra() end
        end
        -- Each part translated before the join (the joined text is no catalog key).
        if extra then tip = tip .. "\n" .. EllesmereUI.L(extra) end
        return tip
    end

    -- A discrete change (direction, swap, a chip): the page's own refresh
    -- re-reads every widget that follows it (the swatch's dimming, the row's
    -- mode swatches, a dropdown that shows the same setting).
    local function AfterChange()
        if h._session == S then h.Refresh(S) end
        EllesmereUI:RefreshPage()
    end

    -- The color area on a stop: its color as drawn, locked while the stop
    -- follows a mode (its Custom chip wakes it).
    local function EditColor(which)
        local r, g, b, a, hasA
        if which == "start" then
            r, g, b, a = gp.start(); hasA = gp.startHasAlpha
        else
            r, g, b, a = EndShown(gp, sc); hasA = sc.hasAlpha
        end
        popup:SetEditColor(r or 0, g or 0, b or 0, a or 1, hasA)
        popup:SetEditLocked(StopEntry(which) and LockTip() or nil)
    end

    function S.Select(which)
        if which == sel or (which == "start" and not CanStart(gp)) then return end
        -- A value still being typed goes to the stop it was typed for: the
        -- popup commits it before the swap, while sel is still that stop.
        EditColor(which)
        sel = which
        h.Refresh(S)
    end

    function S.SetDir(key)
        key = key == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
        if S.Dir() == key then return end
        Write(gp.setDir, key)
        AfterChange()
    end
    function S.ToggleDir()
        S.SetDir(S.Dir() == "VERTICAL" and "HORIZONTAL" or "VERTICAL")
    end

    -- A chip of the selected stop (entry false: Custom). Start's Custom writes
    -- its own picked color back (setStart selects Custom); End's unsets the End
    -- mode and keeps the picked end color. The chip that is on does nothing.
    function S.Pick(entry)
        local list = ModesOf(gp, sel)
        if not list or (StopEntry(sel) or false) == entry then return end
        -- A value still being typed goes to the color it was typed for first.
        popup:CommitTyping()
        if sel == "start" then
            startTouched = true
            if entry then Write(entry.set) else Write(gp.setStart, StartOwn(gp)) end
        elseif entry then
            Write(entry.set)
        elseif list.clear then
            Write(list.clear)
        end
        EditColor(sel)
        AfterChange()
    end

    -- Swap: the stops trade colors and modes. A mode moves to the other stop
    -- when that stop offers it; otherwise its color as drawn moves, picked.
    function S.Swap()
        if not CanStart(gp) then return end
        popup:CommitTyping()
        local sEntry, eEntry = StopEntry("start"), StopEntry("end")
        local sr, sg, sb, sa = StartOwn(gp)
        local er, eg, eb, ea = sc.getValue()
        sr, sg, sb, sa = sr or 0, sg or 0, sb or 0, sa or 1
        er, eg, eb, ea = er or 0, eg or 0, eb or 0, ea or 1
        local toStart = eEntry and FindEntry(ModesOf(gp, "start"), eEntry.id)
        local toEnd = sEntry and FindEntry(ModesOf(gp, "end"), sEntry.id)
        if eEntry and not toStart then
            local mr, mg, mb = eEntry.color()
            if mr then er, eg, eb = mr, mg, mb end
        end
        if sEntry and not toEnd then
            local dr, dg, db = gp.start()
            if dr then sr, sg, sb = dr, dg, db end
        end
        -- Each stop keeps its own opacity unless both have one to swap.
        local both = gp.startHasAlpha and sc.hasAlpha
        startTouched = true
        Write(gp.setStart, er, eg, eb, gp.startHasAlpha and (both and ea or sa) or 1)
        if toStart then Write(toStart.set) end
        Write(sc.setValue, sr, sg, sb, sc.hasAlpha and (both and sa or ea) or 1)
        if toEnd then
            Write(toEnd.set)
        elseif eEntry and gp.endModes.clear then
            Write(gp.endModes.clear)
        end
        EditColor(sel)
        AfterChange()
    end

    -- A write only for a color that differs from the stop's: OK confirms by
    -- firing the callback once more, and a Start that shows a class color must
    -- not become a picked color because it was looked at.
    local function Differs(r, g, b, a, hasA, cr, cg, cb, ca)
        return math.abs(r - (cr or 0)) > 0.0005 or math.abs(g - (cg or 0)) > 0.0005
            or math.abs(b - (cb or 0)) > 0.0005 or (hasA and math.abs(a - (ca or 1)) > 0.0005) or false
    end
    local function OnColorChanged()
        -- A stop that follows a mode takes no color (its area is locked).
        if StopEntry(sel) then return end
        local r, g, b = popup:GetColorRGB()
        local a = popup:GetColorAlpha()
        if sel == "start" then
            if not Differs(r, g, b, a, gp.startHasAlpha, gp.start()) then return end
            startTouched = true
            Write(gp.setStart, r, g, b, gp.startHasAlpha and a or 1)
        else
            if not Differs(r, g, b, a, sc.hasAlpha, sc.getValue()) then return end
            Write(sc.setValue, r, g, b, sc.hasAlpha and a or 1)
        end
        if h._session == S then h.PaintColors(S) end
    end

    local function Cancel()
        if h._session == S then h._session = nil end
        if not changed then return end
        changed = false
        local same = SameDress()
        local u = UndoBegin(same)
        if restore then
            restore()
        else
            sc.setValue(eR, eG, eB, eA)
            if startTouched then
                gp.setStart(sR, sG, sB, sA)
                if startWas then startWas.set() end
            end
            if ActiveEntry(gp.endModes) ~= endWas then
                if endWas then endWas.set() elseif gp.endModes.clear then gp.endModes.clear() end
            end
            if gp.dir() ~= wasDir then gp.setDir(wasDir) end
        end
        EllesmereUI._NotifySettingWrite(same and parentFrame or nil, openSlot)
        EllesmereUI._settingsChanged = true
        -- Back where the opening started: the step goes without a barrier.
        if u then
            u.quiet = true
            EllesmereUI._UndoEnd(u)
        end
        if same and SameDress() then UpdateSwatch() end
    end

    local r, g, b, a = EndShown(gp, sc)
    h._session = nil
    popup:Open({
        r = r or 0, g = g or 0, b = b or 0, opacity = a or 1,
        hasOpacity = sc.hasAlpha,
        swatchFunc = OnColorChanged,
        cancelFunc = Cancel,
        header = h, headerHeight = reserve and HEADER_H_MODES or HEADER_H,
        padHeight = PAD_H,
        -- One height for the session: the Opacity room while either stop has alpha.
        opacityRoom = sc.hasAlpha or (CanStart(gp) and gp.startHasAlpha) or nil,
        title = EllesmereUI.L("Gradient Picker"),
    }, swatch)
    -- After Open: opening over another session cancels that one first, and
    -- each Open starts with the color area live.
    h._session = S
    h.Refresh(S)
    if StopEntry("end") then popup:SetEditLocked(LockTip()) end
end

-------------------------------------------------------------------------------
--  The row's other swatches while its gradient is on. The gradient swatch
--  shows the whole gradient, so the row's other colors are not what is drawn:
--  they dim as an unselected mode swatch does, and a click on one turns the
--  gradient off and picks that swatch (its own first click), never a picker
--  over a color the bar is not drawing. The swatch builders call these for
--  every other entry of a list that holds a gradient that can be off.
--  EllesmereUI.GradientOf(swatches) -> that gradient entry, or nil.
--  EllesmereUI.GradientSibling(parentFrame, swatch, sc, gsc, undo) -> the sibling's
--  alpha function (wraps its click; call after the entry's own onClick is set).
--  sc.offOnly (optional fn): while it answers true, a click with the gradient
--  on only turns the gradient off, never the swatch's own click: for a row
--  whose color mode is a dropdown, where the swatch is not a mode of its own
--  (the Raid & Party Frames health fill under Class Color).
-------------------------------------------------------------------------------
-- The row draws the gradient: on, and its swatch not greyed for another reason.
local function GradientShown(gsc)
    if not gsc.gradientPicker.enabled() then return false end
    local d = gsc.disabled
    if type(d) == "function" then d = d() end
    return not d
end

local function SetGradientOn(gsc, parentFrame, on)
    local snap = EllesmereUI._SOAttribution(parentFrame)
    gsc.gradientPicker.setEnabled(on)
    EllesmereUI._NotifySettingWrite(parentFrame, snap)
    EllesmereUI._settingsChanged = true
end

function EllesmereUI.GradientOf(swatches)
    for i = 1, #swatches do
        local sc = swatches[i]
        if sc.gradientPicker and not sc.gradientPicker.noOff then return sc end
    end
end

-- undo (optional): a hand-built sibling records its click as a swatch step over
-- itself and the gradient, as the builders do; they leave it nil (they wrap it).
function EllesmereUI.GradientSibling(parentFrame, swatch, sc, gsc, undo)
    local own = swatch:GetScript("OnClick")
    local ownAlpha = sc.refreshAlpha
    local offOnly = sc.offOnly
    local function click(self, ...)
        if GradientShown(gsc) then
            -- Already the row's color under the gradient (or a swatch that is
            -- no mode of its own): this click only turns the gradient off.
            -- Otherwise its own click selects it too.
            local selected = not ownAlpha or ownAlpha() >= 0.99 or (offOnly and offOnly())
            SetGradientOn(gsc, parentFrame, false)
            if selected or not own then
                EllesmereUI:RefreshPage()
                return
            end
        end
        if own then return own(self, ...) end
    end
    local function alpha()
        if GradientShown(gsc) then return 0.3 end
        return ownAlpha and ownAlpha() or 1
    end
    local undoClick = undo and EllesmereUI._UndoSwatchClick
    swatch:SetScript("OnClick", undoClick
        and undoClick(parentFrame, { { refreshAlpha = alpha }, gsc }, 1, click) or click)
    return alpha
end

-------------------------------------------------------------------------------
--  BuildGradientSwatch(parentFrame, baseLevel, sc, overrideSize)
--  The swatch of a gradient entry (sc.gradientPicker, see the top of the file).
--  Returns swatch (Button), UpdateSwatch (function); the caller positions it,
--  as with BuildColorSwatch. sc gains a refreshAlpha that dims the swatch while
--  the gradient is off, unless it brings one of its own.
-------------------------------------------------------------------------------
local function BuildGradientSwatch(parentFrame, baseLevel, sc, overrideSize)
    -- Search prebuild on an absorber row: the swatch indexes nothing, so none is built.
    local standIn = PrebuildStandIn(parentFrame)
    if standIn then return standIn, standIn end
    local gp = sc.gradientPicker

    local swatch = CreateFrame("Button", nil, parentFrame)
    local size = overrideSize or 24
    PP.Size(swatch, size, size)
    swatch:SetFrameLevel(baseLevel)

    local fill = swatch:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()

    -- The gradient as drawn: the end color an End mode gives it too.
    local function UpdateSwatch()
        local sr, sg, sb, sa = gp.start()
        local er, eg, eb, ea = EndShown(gp, sc)
        PaintGradient(fill, gp.dir(), sr, sg, sb, sa, er, eg, eb, ea)
    end
    UpdateSwatch()

    -- The rounded outline builds lazily on first show, or now if already visible.
    local borderBuilt = false
    local function BuildBorder()
        if borderBuilt then return end
        borderBuilt = true
        EllesmereUI.MakeRoundedBorder(swatch, 1, 1, 1, 1, fill)
    end
    swatch:HookScript("OnShow", BuildBorder)
    if swatch:IsVisible() then BuildBorder() end

    -- The row's swatch convention: a click on a dimmed (off) one only turns it
    -- on; the picker opens on a lit one.
    -- Turning it on is an undo step of its own: undo turns it off again.
    local function ReplayOn(on) gp.setEnabled(on) end
    swatch:SetScript("OnClick", function()
        if not IsOn(gp) then
            local u = EllesmereUI._UndoBegin(parentFrame, gp.enabled, ReplayOn, "toggle")
            SetGradientOn(sc, parentFrame, true)
            if u then
                local tag = EllesmereUI.L("Gradient")
                u.labelTag = u.labelTag and (u.labelTag .. ", " .. tag) or tag
                EllesmereUI._UndoEnd(u)
            end
            EllesmereUI:RefreshPage()
            return
        end
        OpenPicker(swatch, parentFrame, sc, UpdateSwatch)
    end)

    if sc.refreshAlpha == nil and not gp.noOff then
        sc.refreshAlpha = function() return gp.enabled() and 1 or 0.3 end
    end

    -- Spec Overrides capture: the gradient's settings belong to the slot the
    -- swatch sits in (AddCaptureAccessor dedupes by getter, so an end color a
    -- multiSwatch row already listed joins once). cmpGate: Compare Profiles
    -- (EUI_Profiles_Compare.lua) skips these while the gradient is off in both
    -- profiles, since nothing of it shows then.
    if EllesmereUI.AddCaptureAccessor and not parentFrame._noCapture then
        local function Notified(fn)
            return function(...)
                local snap = EllesmereUI._SOAttribution(parentFrame)
                fn(...)
                EllesmereUI._NotifySettingWrite(parentFrame, snap)
                EllesmereUI._settingsChanged = true
            end
        end
        -- A multiSwatch half listed the end color before this swatch was
        -- built; that entry wins the dedupe below, so it gets the gate.
        local cc = parentFrame._captureCfg
        for _, a in ipairs(cc and (cc.accessors or { cc }) or {}) do
            if a.getValue == sc.getValue then a.cmpGate = gp.enabled end
        end
        for _, acc in ipairs(EllesmereUI._GradientCaptureAccessors(sc, Notified)) do
            EllesmereUI.AddCaptureAccessor(parentFrame, acc)
        end
    end

    return swatch, UpdateSwatch
end

EllesmereUI.BuildGradientSwatch = BuildGradientSwatch

-- The settings a gradient swatch adds to its slot, in order. notified wraps
-- each setter (the live slot's write notice); the Compare Profiles row pass
-- (EllesmereUI._PrebuildCapture) reads them without building the swatch.
function EllesmereUI._GradientCaptureAccessors(sc, notified)
    local gp = sc.gradientPicker
    notified = notified or function(fn) return fn end
    local out = {}
    out[#out + 1] = {
        type = "colorpicker", text = "Gradient End Color", hasAlpha = sc.hasAlpha,
        getValue = sc.getValue, setValue = notified(sc.setValue), cmpGate = gp.enabled,
    }
    if gp.captureStart and gp.setStart then
        out[#out + 1] = {
            type = "colorpicker", text = "Gradient Start Color", hasAlpha = gp.startHasAlpha,
            getValue = gp.start, setValue = notified(gp.setStart), cmpGate = gp.enabled,
        }
    end
    if not gp.noOff then
        out[#out + 1] = {
            type = "toggle", text = "Enable Gradient",
            getValue = gp.enabled, setValue = notified(gp.setEnabled),
        }
        out[#out + 1] = {
            type = "dropdown", text = "Gradient Direction",
            values = DIR_VALUES, order = DIR_ORDER,
            getValue = gp.dir, setValue = notified(gp.setDir), cmpGate = gp.enabled,
        }
    end
    -- The End mode: "custom" is the key unset, both ways.
    local list = gp.endModes
    if list and #list > 0 then
        local values, order = { custom = "Custom" }, { "custom" }
        for i = 1, #list do
            local e = list[i]
            values[e.id] = e.label or e.id
            order[#order + 1] = e.id
        end
        out[#out + 1] = {
            type = "dropdown", text = "Gradient End Color Mode",
            values = values, order = order, cmpGate = gp.enabled,
            getValue = function()
                local e = ActiveEntry(list)
                return e and e.id or "custom"
            end,
            setValue = notified(function(v)
                local e = v ~= "custom" and FindEntry(list, v) or nil
                if e then e.set() elseif list.clear then list.clear() end
            end),
        }
    end
    return out
end
end  -- end deferred init
