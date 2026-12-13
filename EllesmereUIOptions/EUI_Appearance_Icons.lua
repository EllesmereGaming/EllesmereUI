if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Icons.lua -- Appearance > Icons. It registers nothing: the
--  Appearance module (EUI_Appearance_Options.lua) dispatches its builder.
--  The look engine (EUI_Appearance_Looks.lua, EllesmereUI._Looks) draws the
--  style banner, the ICON LOOK rows with their note and the Per module line;
--  this page orders them and owns its preview (Looks.RegisterPreview). Every
--  icon module's look arrives through its adapter
--  (EUI_Appearance_Adapters_*.lua). Contract: .tools/appearance-tab/STAGE2_CONTRACT.md.
--
--  This file also holds the preview kit the three look tabs share
--  (Looks.PreviewKit; the Bars and Windows page files load after it).
-------------------------------------------------------------------------------
local TAB = "icons"
local Looks = EllesmereUI._Looks

-- Options page pool (EllesmereUI_FramePool.lua). The preview host is a plain
-- frame of the engine's, so the samples made on it are plain frames, made
-- once a session.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-------------------------------------------------------------------------------
--  The preview kit (Looks.PreviewKit). A preview is a row of groups, each a
--  label over a few samples drawn by the page (never module code). A group
--  stands for the module(s) in its folders set: it paints that module's own
--  values (Looks.Rows), in stock art while the module renders another style,
--  and hides while no such module is loaded. A group repaints only when what
--  it shows changed (Key); nothing runs while the panel is closed.
-------------------------------------------------------------------------------
local PK = {}
Looks.PreviewKit = PK

-- The stock art the samples of a module on another style wear: a plain
-- 2 px border in the stock frames' brown, slightly rounded.
local STOCK_R, STOCK_G, STOCK_B = 0x6b / 255, 0x55 / 255, 0x30 / 255
PK.STOCK_RADIUS = 3
PK.WHITE = "Interface\\Buttons\\WHITE8X8"
-- A group's caption: 12 pt at 0.8 (10 pt at 0.7 until 2026-11-30, the dev's
-- feedback: hard to read), on a line of LABEL_H, its samples below it.
local CAPTION_SIZE, CAPTION_A = 12, 0.8
local LABEL_H = 18

-- The line shown while no group shows. The host draws no background: it
-- sits in the page's content header, whose tint and divider every module's
-- preview shares. Returns that line.
function PK.Host(host)
    local empty = EllesmereUI.MakeFont(host, 12, nil, 1, 1, 1, 0.45)
    empty:SetPoint("CENTER", host, "CENTER", 0, 0)
    empty:SetText(EllesmereUI.L("No module uses this look."))
    empty:Hide()
    return empty
end

-- A group: text (translated), folders (a set of addon folders), ids (an
-- optional list of lower case words, one of which the adapter id holds).
-- The label's hover: a (custom) module names its own values and why the
-- tab's controls leave them (Looks.CustomTip, read from the rows at hover).
local function LabelEnter(hit)
    local grp = hit._grp
    local tab = grp and grp.tab
    if not tab then return end
    local r = PK.Find(Looks.Rows(tab), grp)
    if r and r.state == "differs" then EllesmereUI.ShowWidgetTooltip(hit, Looks.CustomTip(tab, r)) end
end
local function LabelLeave() EllesmereUI.HideWidgetTooltip() end

function PK.Group(host, text, folders, ids)
    local f = CreateFrame("Frame", nil, host)
    f:SetFrameLevel(host:GetFrameLevel() + 2)
    f:SetSize(10, 10)
    local lbl = EllesmereUI.MakeFont(f, CAPTION_SIZE, nil, 1, 1, 1, CAPTION_A)
    lbl:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetWordWrap(false)
    -- Over the label, taking the mouse only while the label is (custom).
    local hit = CreateFrame("Frame", nil, f)
    hit:SetPoint("TOPLEFT", lbl, "TOPLEFT", 0, 0)
    hit:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 0, 0)
    hit:EnableMouse(false)
    hit:SetScript("OnEnter", LabelEnter)
    hit:SetScript("OnLeave", LabelLeave)
    local grp = { frame = f, label = lbl, hit = hit, text = text, folders = folders, ids = ids, w = 10, h = LABEL_H, vals = {} }
    hit._grp = grp
    return grp
end
PK.LABEL_H = LABEL_H
PK.CAPTION_SIZE, PK.CAPTION_A = CAPTION_SIZE, CAPTION_A

local function IdMatches(id, words)
    if not words then return true end
    id = tostring(id):lower()
    for i = 1, #words do
        if id:find(words[i], 1, true) then return true end
    end
    return false
end

-- The Looks.Rows entry a group paints: the first in adapter order.
function PK.Find(rows, grp)
    for i = 1, #rows do
        local d = rows[i].def
        if grp.folders[d.folder] and IdMatches(d.id, grp.ids) then return rows[i] end
    end
    return nil
end

-- What a group shows for one control: its module's own most common value; a
-- control its adapter does not have stays at the look's default (the look
-- never reaches it); else the look's shown value.
function PK.Value(tab, r, ctl)
    local v = r.values[ctl]
    if v ~= nil then return v end
    if not (r.def.controls and r.def.controls[ctl]) then return Looks.DefaultValue(ctl) end
    return Looks.Shown(tab, ctl)
end

-- Every control of ctls into out (the group's own table), out returned.
function PK.Values(tab, r, ctls, out)
    for i = 1, #ctls do out[ctls[i]] = PK.Value(tab, r, ctls[i]) end
    return out
end

-- A color value as r, g, b, a (class and accent read live).
function PK.RGBA(v)
    if type(v) ~= "table" then return 0, 0, 0, 1 end
    if v.mode == "class" then
        local r, g, b = EllesmereUI.GetPlayerClassColor()
        return r, g, b, 1
    elseif v.mode == "accent" then
        local EG = EllesmereUI.ELLESMERE_GREEN
        return EG.r, EG.g, EG.b, 1
    end
    return v.r or 0, v.g or 0, v.b or 0, v.a == nil and 1 or v.a
end

-- The active profile's Dark Mode palette, read only: a read never makes the
-- table (EllesmereUI.GetDarkModeDB makes it, for the setters); a field it
-- lacks is EllesmereUI.DEFAULT_DARK_MODE's. The Bars preview, its Dark Mode
-- cog and the Theme tab's cards read it.
local NO_DM = {}
function PK.DarkPalette()
    local db = EllesmereUIDB
    local profs = db and db.profiles
    local p = profs and profs[db.activeProfile or "Default"]
    if p then return p.darkMode or NO_DM end
    return (db and db.darkMode) or NO_DM
end

-- The palette's fill and background as part of a sample's paint key.
function PK.DarkKey()
    local d = PK.DarkPalette()
    return ("dark:%s:%s:%s:%s:%s:%s:%s:%s"):format(tostring(d.fillR), tostring(d.fillG), tostring(d.fillB),
        tostring(d.fillA), tostring(d.bgR), tostring(d.bgG), tostring(d.bgB), tostring(d.bgA))
end

-- The paint key of a group: its state and every value it shows (the class
-- and accent colors too, which change without a value change). A module in
-- stock art shows none of the shape controls' values. One scratch list for
-- every key (wiped per call: only the joined string is kept).
local keyParts = {}
function PK.Key(tab, r, ctls, extra)
    local parts = keyParts
    wipe(parts)
    parts[1], parts[2], parts[3] = r.state or "", r.styleLabel or "", extra or ""
    local live, stock = false, r.state == "style"
    for i = 1, #ctls do
        local ctl = ctls[i]
        if not (stock and Looks.CONTROLS[ctl].shape) then
            local v = PK.Value(tab, r, ctl)
            parts[#parts + 1] = tostring(Looks.ValueKey(ctl, v))
            if type(v) == "table" and (v.mode == "class" or v.mode == "accent" or v.endMode == "class") then live = true end
        end
    end
    if live then
        local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
        local EG = EllesmereUI.ELLESMERE_GREEN
        parts[#parts + 1] = ("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f"):format(cr, cg, cb, EG.r, EG.g, EG.b)
    end
    return table.concat(parts, "|")
end

-- A caption with a colored tag after the name: fmt is a translated format
-- whose %1$s is the name and leads in every locale ("%1$s (custom)"), so
-- the color code rides the name's end and only the tag takes it; the name
-- keeps the caption color (owner 2026-11-30, the dev's feedback: a whole
-- caption in another color read as a different kind of caption).
local STYLE_CODE = EllesmereUI.HexColor(1, 0.8, 0.18)
local CUSTOM_CODE = EllesmereUI.HexColor(0.91, 0.69, 0.29)
PK.CUSTOM_CODE = CUSTOM_CODE
function PK.TaggedText(code, fmt, name, ...)
    return EllesmereUI.Lf(fmt, name .. code, ...) .. "|r"
end

-- The label: the module's name; with its style while it keeps that style's
-- art; marked (custom) while its own value differs from the look, its hover
-- then naming those values.
function PK.PaintLabel(grp, r)
    local lbl = grp.label
    if grp.hit then grp.hit:EnableMouse(r.state == "differs") end
    if r.state == "style" then
        lbl:SetText(PK.TaggedText(STYLE_CODE, "%1$s (%2$s)", grp.text, r.styleLabel or ""))
    elseif r.state == "differs" then
        lbl:SetText(PK.TaggedText(CUSTOM_CODE, "%1$s (custom)", grp.text))
    else
        lbl:SetText(grp.text)
    end
    lbl:SetTextColor(1, 1, 1, CAPTION_A)
end

-- A border as the modules draw it (EllesmereUI.ApplyBorderStyle on bdr):
-- style key, size in pixels (0 hides it), a color value (gradient included).
function PK.Border(bdr, style, px, color)
    style = style or "solid"
    px = math.max(0, math.floor((tonumber(px) or 0) + 0.5))
    local r, g, b, a = PK.RGBA(color)
    local step = px > 0 and EllesmereUI.BorderPxStep(px, style) or 0
    EllesmereUI.ApplyBorderStyle(bdr, step, r, g, b, a, style,
        nil, nil, nil, nil, nil, nil, nil, px > 0 and px or nil)
    if px > 0 and type(color) == "table" and color.mode == "gradient" then
        local paint = EllesmereUI.GetBorderGradientPainter(style)
        if paint then
            local er, eg, eb = color.er or 1, color.eg or 1, color.eb or 1
            if color.endMode == "class" then er, eg, eb = EllesmereUI.GetPlayerClassColor() end
            paint(bdr, r, g, b, er, eg, eb, a, color.dir or "HORIZONTAL")
        end
    end
end

function PK.StockBorder(bdr)
    EllesmereUI.ApplyBorderStyle(bdr, 2, STOCK_R, STOCK_G, STOCK_B, 1, "solid",
        nil, nil, nil, nil, nil, nil, nil, 2)
end

-- A bar texture key as a file (None and an unknown key: a flat fill).
function PK.TexturePath(key)
    local cat = Looks.TextureList()
    return (key and cat.lookup[key]) or PK.WHITE
end

-- Spreads the shown groups across the host (side pads, equal gaps), each on
-- the host's middle line. A group is as wide as its samples or its label.
-- A group with grp.fit (fit(grp, f) -> drawn width, height: its samples
-- drawn at f times their size, the Icons preview's real sizes) shrinks its
-- samples while the row would not fit the host (owner 2026-11-30, the dev's
-- feedback: real sizes, scaled down only when needed); the largest f that
-- fits is used, down to MIN_FIT. Only while the row still does not fit
-- (style names, long languages) is every label cut to its samples' width.
-- PK.ROW_PAD: the settings rows' inset from the content's sides (the header
-- and the scroll content share one width), so a preview laid out with it
-- starts and ends where the rows below do (owner 2026-11-30: Icons, Text and
-- Colors).
PK.ROW_PAD = EllesmereUI.CONTENT_PAD
local MIN_GAP = 8
local MIN_FIT = 0.5
PK.MIN_FIT = MIN_FIT

-- The shown groups' widths with the fit groups' samples at f (grp.w is
-- their width at 1).
local function RowWidth(groups, f)
    local total = 0
    for i = 1, #groups do
        local grp = groups[i]
        if grp.on then
            local w = grp.fit and grp.w * f or grp.w
            total = total + math.max(w, grp.lw)
        end
    end
    return total
end

function PK.Layout(host, groups, pad)
    local PP = EllesmereUI.PanelPP
    local n, fits = 0, false
    for i = 1, #groups do
        local grp = groups[i]
        if grp.on then
            local lbl = grp.label
            local lw = (lbl.GetUnboundedStringWidth and lbl:GetUnboundedStringWidth()) or lbl:GetStringWidth()
            grp.lw = math.ceil(lw or 0)
            n = n + 1
            if grp.fit then fits = true end
        end
    end
    if n == 0 then return 0 end
    local W = host:GetWidth()
    local avail = W - 2 * pad - MIN_GAP * (n - 1)
    local f = 1
    if fits and RowWidth(groups, 1) > avail then
        if RowWidth(groups, MIN_FIT) > avail then
            f = MIN_FIT
        else
            local lo, hi = MIN_FIT, 1
            for _ = 1, 10 do
                local mid = (lo + hi) / 2
                if RowWidth(groups, mid) > avail then hi = mid else lo = mid end
            end
            f = lo
        end
    end
    local natural, tallest = 0, 0
    for i = 1, #groups do
        local grp = groups[i]
        if grp.on then
            if grp.fit then
                grp.dw, grp.dh = grp.fit(grp, f)
            else
                grp.dw, grp.dh = grp.w, grp.h
            end
            natural = natural + math.max(grp.dw, grp.lw)
            if grp.dh > tallest then tallest = grp.dh end
        end
    end
    local tight = natural > avail
    local total = 0
    for i = 1, #groups do
        local grp = groups[i]
        if grp.on then
            grp.fw = tight and grp.dw or math.max(grp.dw, grp.lw)
            -- 0: the label as wide as its text.
            grp.label:SetWidth((tight and grp.lw > grp.dw) and grp.dw or 0)
            PP.Size(grp.frame, grp.fw, grp.dh)
            total = total + grp.fw
        end
    end
    local gap = n > 1 and math.max(MIN_GAP, (W - 2 * pad - total) / (n - 1)) or 0
    local x = n > 1 and pad or math.floor((W - total) / 2)
    -- Every group hangs from one top line, the tallest group's centred in the
    -- host, so the labels line up whatever each group's height (tester
    -- feedback 2026-11-30: a shorter group, centred on its own height, sat
    -- lower in the Icons, Bars and Text previews).
    local top = math.floor(tallest / 2 + 0.5)
    for i = 1, #groups do
        local grp = groups[i]
        if grp.on then
            grp.frame:ClearAllPoints()
            PP.Point(grp.frame, "TOPLEFT", host, "LEFT", math.floor(x + 0.5), top)
            x = x + grp.fw + gap
        end
    end
    return n
end

-- One paint pass over a preview's groups: each finds its row, shows or
-- hides, and repaints through paintGroup(grp, r, values, stock) only when its
-- key moved. A key is kept only once painted on a shown host (a hidden one
-- may not lay out its borders yet). Then the empty line, and the layout when
-- a group came, went or repainted, or the host's width moved. pad: the
-- layout's side pad (24 unless given).
function PK.PaintAll(host, pv, tab, ctls, paintGroup, extraKey, pad)
    local rows = Looks.Rows(tab)
    local any, moved = false, false
    for i = 1, #pv.groups do
        local grp = pv.groups[i]
        grp.tab = tab
        local r = PK.Find(rows, grp)
        local on = r ~= nil
        if on ~= grp.on then moved = true end
        grp.on = on
        grp.frame:SetShown(on)
        if r then
            any = true
            local key = PK.Key(tab, r, ctls, extraKey and extraKey(grp, r))
            if key ~= grp.key then
                PK.PaintLabel(grp, r)
                paintGroup(grp, r, PK.Values(tab, r, ctls, grp.vals), r.state == "style")
                grp.key = host:IsVisible() and key or nil
                moved = true
            end
        end
    end
    pv.empty:SetShown(not any)
    local w = host:GetWidth()
    if moved or w ~= pv.laidW then
        pv.laidW = w
        PK.Layout(host, pv.groups, pad or 24)
    end
end

-------------------------------------------------------------------------------
--  The Icons preview: Action Bars, Cooldown Manager, the auras, Battle Res
--  and Bloodlust, AuraBuff Reminders. Each icon: its art, a shape mask and
--  the shape's border art (mask shapes), and a border frame the border
--  styles draw on; rounded the way the modules round their icons.
-------------------------------------------------------------------------------
local ICON_CTLS = { "radius", "crop", "borderStyle", "borderSize", "borderColor", "shape" }
local ICON_ZOOM = 0.08
local ICON_GAP = 4
local ICONS_H = 100   -- the preview's height
-- The largest icon the preview's height holds under a caption.
local ICON_CAP = ICONS_H - LABEL_H - 8
local I = "Interface\\Icons\\"
local pvIcons = { groups = {} }

-- The module's own icon size (owner 2026-11-30, the dev's feedback: the
-- preview's icons at the size they show on screen, scaled down only when
-- the row would not fit), read from the instances of the group's row: its
-- first instance's size in the UI's units, else the spec's own size.
local function FirstTbl(r)
    local insts = Looks.Instances(r.def)
    local inst = insts[1]
    return inst and inst.tbl
end
local SIZE_OF = {
    actionbars = function(t)
        local w = tonumber(t.buttonWidth)
        return (w and w > 0) and w or 45
    end,
    cdm = function(t) return tonumber(t.iconSize) or 36 end,
    ufauras = function(t) return tonumber(t.buffSize) or 22 end,
    nameplates = function(t) return tonumber(t.debuffIconSize) or 26 end,
    battleres = function(t) return tonumber(t.iconSize) or 40 end,
    aurabuffreminders = function(t) return 40 * (tonumber(t.scale) or 1) end,
}
-- The size in the preview's own units (the panel has a scale of its own).
local function WantSize(grp, r)
    local fn = SIZE_OF[r.def.id]
    local t = fn and FirstTbl(r)
    local size = (t and fn(t)) or grp.size
    local hostScale = grp.frame:GetEffectiveScale()
    if hostScale and hostScale > 0 then size = size * UIParent:GetEffectiveScale() / hostScale end
    return math.max(12, math.min(ICON_CAP, math.floor(size + 0.5)))
end

local function IconSpecs()
    return {
        { text = EllesmereUI.L("Action Bars"), folders = { EllesmereUIActionBars = true }, size = 36,
          files = { "Spell_Holy_HolyBolt", "Spell_Holy_FlashHeal", "Spell_Holy_SealOfMight", "Spell_Holy_DivineIntervention" },
          texts = { "1", "2", "3", "4" } },
        { text = EllesmereUI.L("Cooldown Manager"), folders = { EllesmereUICooldownManager = true }, size = 34,
          files = { "Spell_Holy_SealOfWrath", "Spell_Holy_Excorcism_02", "Spell_Holy_Renew" },
          big = { [2] = "12" }, dim = { [2] = true } },
        { text = EllesmereUI.L("Auras"), folders = { EllesmereUIUnitFrames = true, EllesmereUIRaidFrames = true, EllesmereUINameplates = true },
          size = 24,
          files = { "Spell_Holy_GreaterBlessingofKings", "Spell_Nature_Regeneration", "Spell_Holy_PowerWordShield", "Spell_Shadow_ShadowWordPain" } },
        { text = EllesmereUI.L("Battle Res") .. " / " .. EllesmereUI.L("Bloodlust"), folders = { EllesmereUIQoL = true }, size = 34,
          files = { "Spell_Nature_Reincarnation", "Spell_Nature_Bloodlust" },
          texts = { "2" }, big = { [2] = "34" } },
        { text = EllesmereUI.L("AuraBuff Reminders"), folders = { EllesmereUIAuraBuffReminders = true }, size = 38,
          files = { "Spell_Holy_WordFortitude", "Spell_Holy_MagicalSentry" } },
    }
end

local PaintIcon   -- below

-- The group's width and height with its icons at size.
local function IconGroupSize(grp, size)
    local n = #grp.icons
    return n * size + (n - 1) * ICON_GAP, LABEL_H + size
end

-- The kit's fit: the icons drawn at f times the module's size (painted
-- again only when the drawn size or the paint moved).
local function FitIconGroup(grp, f)
    local size = math.max(8, math.floor(grp.want * f + 0.5))
    if size ~= grp.drawn or grp.dirty then
        grp.drawn, grp.dirty = size, false
        local PP = EllesmereUI.PanelPP
        for i, ic in ipairs(grp.icons) do
            ic.f:ClearAllPoints()
            PP.Point(ic.f, "LEFT", grp.frame, "TOPLEFT", (i - 1) * (size + ICON_GAP), -LABEL_H - size / 2)
            PaintIcon(ic, size, grp.vals, grp.stock)
        end
    end
    return IconGroupSize(grp, size)
end

local function BuildIcons(host)
    local PP = EllesmereUI.PanelPP
    pvIcons.empty = PK.Host(host)
    for _, spec in ipairs(IconSpecs()) do
        local grp = PK.Group(host, spec.text, spec.folders)
        grp.size, grp.want, grp.icons, grp.fit = spec.size, spec.size, {}, FitIconGroup
        for i, file in ipairs(spec.files) do
            local f = CreateFrame("Frame", nil, grp.frame)
            f:SetFrameLevel(grp.frame:GetFrameLevel() + 1)
            PP.Size(f, spec.size, spec.size)
            PP.Point(f, "LEFT", grp.frame, "TOPLEFT", (i - 1) * (spec.size + ICON_GAP), -LABEL_H - spec.size / 2)
            local t = f:CreateTexture(nil, "ARTWORK")
            t:SetAllPoints(f)
            t:SetTexture(I .. file)
            if spec.dim and spec.dim[i] then
                t:SetDesaturated(true)
                t:SetVertexColor(0.6, 0.6, 0.6)
            end
            local m = f:CreateMaskTexture()
            m:SetAllPoints(f)
            local sb = f:CreateTexture(nil, "OVERLAY", nil, 2)
            sb:SetAllPoints(f)
            sb:Hide()
            local bdr = CreateFrame("Frame", nil, f)
            bdr:SetAllPoints(f)
            bdr:SetFrameLevel(f:GetFrameLevel() + 2)
            local ic = { f = f, t = t, m = m, sb = sb, bdr = bdr }
            local small = spec.texts and spec.texts[i]
            if small then
                local fs = EllesmereUI.MakeFont(bdr, 9, "OUTLINE", 1, 1, 1, 1)
                fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
                fs:SetText(small)
                ic.small = fs
            end
            local big = spec.big and spec.big[i]
            if big then
                local fs = EllesmereUI.MakeFont(bdr, 13, "OUTLINE", 1, 1, 1, 1)
                fs:SetPoint("CENTER", f, "CENTER", 0, 0)
                fs:SetText(big)
                ic.big = fs
            end
            grp.icons[i] = ic
        end
        grp.w, grp.h = IconGroupSize(grp, spec.size)
        pvIcons.groups[#pvIcons.groups + 1] = grp
    end
end

-- An icon text at its share of the icon (the keybind and stack counts a
-- quarter of it, the cooldown about two fifths), written on a change only.
local function SizeIconText(fs, px)
    if not fs then return end
    local path, cur, flags = fs:GetFont()
    if path and cur ~= px then fs:SetFont(path, px, flags or "OUTLINE") end
end

function PaintIcon(ic, size, v, stock)
    local PP = EllesmereUI.PanelPP
    SizeIconText(ic.small, math.max(8, math.floor(size * 0.25 + 0.5)))
    SizeIconText(ic.big, math.max(10, math.floor(size * 0.38 + 0.5)))
    local shape = stock and "none" or (v.shape or "none")
    local mask = EllesmereUI.SHAPE_MASKS[shape]
    local h = shape == "cropped" and EllesmereUI.CropHeight(size, v.crop) or size
    PP.Size(ic.f, size, h)
    if shape == "cropped" then
        ic.t:SetTexCoord(EllesmereUI.CropTexCoords(ICON_ZOOM, v.crop))
    elseif mask then
        -- The whole icon in the mask's opening, as the modules draw it: the
        -- coords reach past the art by the mask's inset on each side.
        local visible = (128 - 2 * (EllesmereUI.SHAPE_INSETS[shape] or 17)) / 128
        local e = (1 / visible - 1) * 0.5
        ic.t:SetTexCoord(-e, 1 + e, -e, 1 + e)
    else
        ic.t:SetTexCoord(ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
    end
    if mask then
        -- A mask shape draws its own border art in the border color.
        EllesmereUI.PreviewAuraCorners(ic.f, ic.t, nil, ic.bdr, 0)
        PK.Border(ic.bdr, "solid", 0, v.borderColor)
        ic.m:SetTexture(mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        if not ic.masked then
            ic.t:AddMaskTexture(ic.m)
            ic.masked = true
        end
        ic.sb:SetTexture(EllesmereUI.SHAPE_BORDERS[shape])
        ic.sb:SetVertexColor(PK.RGBA(v.borderColor))
        ic.sb:SetShown((tonumber(v.borderSize) or 0) > 0)
        return
    end
    if ic.masked then
        ic.t:RemoveMaskTexture(ic.m)
        ic.masked = false
    end
    ic.sb:Hide()
    if stock then
        PK.StockBorder(ic.bdr)
        EllesmereUI.PreviewAuraCorners(ic.f, ic.t, nil, ic.bdr, PK.STOCK_RADIUS, "solid", 2)
    else
        PK.Border(ic.bdr, v.borderStyle, v.borderSize, v.borderColor)
        EllesmereUI.PreviewAuraCorners(ic.f, ic.t, nil, ic.bdr, tonumber(v.radius) or 0,
            v.borderStyle or "solid", tonumber(v.borderSize) or 0)
    end
end

-- The paint keeps the values and marks the group; the layout's fit draws it
-- at the size the row allows (FitIconGroup).
local function PaintIconGroup(grp, r, v, stock)
    grp.stock, grp.dirty = stock, true
    grp.w, grp.h = IconGroupSize(grp, grp.want)
end

-- The module's size is part of the group's key (read with it).
local function IconExtraKey(grp, r)
    grp.want = WantSize(grp, r)
    return grp.want
end

Looks.RegisterPreview(TAB, {
    height = ICONS_H,
    build = BuildIcons,
    paint = function(host) PK.PaintAll(host, pvIcons, TAB, ICON_CTLS, PaintIconGroup, IconExtraKey, PK.ROW_PAD) end,
})

function _G._EUI_BuildAppearanceIconsPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset

    parent._showRowDivider = true

    y = Looks.BuildStyleBanner(parent, y, TAB)
    y = Looks.BuildPreview(parent, y, TAB)
    y = Looks.BuildLookRows(parent, y, TAB)
    y = Looks.BuildPerModule(parent, y, W, TAB)
    -- The active theme (EUI_Appearance_Theme.lua).
    y = _G._EUI_BuildAppearanceThemeFooter(parent, y)

    -- Framework contract: return the positive total content height.
    return math.abs(y)
end
