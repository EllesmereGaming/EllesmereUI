if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Theme.lua -- Appearance > Theme: a large preview of the
--  active look in the content header, then the theme cards (My Custom Setup,
--  Clean, Soft, Pixels, Nightfall, Class, Bold), each a small preview of its
--  look, its name and line, the active one in the accent and the rest light
--  gray, Edited with Reset, over the theme engine (EllesmereUI._Themes, EUI_Appearance_Themes.lua;
--  contract .tools/appearance-tab/STAGE3_CONTRACT.md). The Appearance shell
--  (EUI_Appearance_Options.lua) calls the builder when the tab builds.
--
--  The page reads and writes no saved data itself: a card click is the
--  engine's Switch, Reset its Reset, the theme in use's button (Save as My
--  Custom Setup, after a confirm) its Adopt, and everything shown comes from
--  Themes.State() (read on panel draw only, never in the search prebuild).
--  The cards sit on a plain host made once a session (the look tabs' preview
--  host pattern): built once, placed on every page build, repainted only where
--  what a card shows changed. Nothing here runs while the panel is closed.
--
--  It also builds the line the Icons, Bars and Windows tabs end with, naming
--  the active theme (_G._EUI_BuildAppearanceThemeFooter), and the built-in
--  themes' cards for the setup wizard's Theme step (EllesmereUI._BuildThemeCards).
-------------------------------------------------------------------------------
local Looks = EllesmereUI._Looks

-- Options page pool (EllesmereUI_FramePool.lua). The cards host is made with
-- no parent, so the cards and previews built on it are plain frames, made
-- once a session.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local CUSTOM = "custom"
local TAB_LIST = { "icons", "bars", "windows" }

-- The cards: the shared card shell at its own width, shorter, in two rows.
local CARD_H, STAGE_H, ROW_GAP, TOP_PAD = 248, 76, 34, 26
local HOST_H = TOP_PAD + 2 * CARD_H + ROW_GAP + 6
-- A stage's drop below its card's title: the shell's tag line gap (3), the
-- tag's 11 px line and the stage's own gap (12).
local STAGE_DROP = 3 + 11 + 12

-- The cards' names as the search lists them (English keys; Themes.Info gives
-- the translated names).
local SEARCH_NAMES = {
    custom = "My Custom Setup", clean = "Clean", soft = "Soft", pixels = "Pixels",
    night = "Nightfall", class = "Class", bold = "Bold",
}

-- The Edited tag's amber (the look tabs' "own look" label color).
local EDIT_R, EDIT_G, EDIT_B = 0.91, 0.69, 0.29

-- Session state: the host, the card handles, each card's preview pieces and
-- its last painted key, the Reset links, the look tabs' last line.
local page = { minis = {}, keys = {}, links = {}, shown = {}, keyParts = {} }
-- A built-in theme's look for the previews, made once per UI scale (code
-- constants; a textured style's own border size is in pixels at that scale).
local themeLooks = {}

local function Text(v)
    if type(v) == "function" then return v() or "" end
    return v or ""
end

-------------------------------------------------------------------------------
--  The looks a preview draws: per tab, a value per control in the look
--  engine's unit, and whether its bars are dark.
-------------------------------------------------------------------------------
-- A control a theme leaves to its border style (Soft, Pixels): the style's
-- own size and color, as each module's Border Style pick sets them.
local function StyleLeft(t)
    local style = t.borderStyle or "solid"
    if t.borderSize == nil then
        t.borderSize = EllesmereUI.BorderLegacyPx(EllesmereUI.GetBorderDefaultSize(nil, style) or 1, style)
    end
    if t.borderColor == nil then
        local c = EllesmereUI.GetBorderStyleSelectDefaults(style)
        t.borderColor = { mode = "custom", r = c.r, g = c.g, b = c.b, a = 1 }
    end
end

local LEFT_TO_STYLE = { borderSize = true, borderColor = true }

local function ThemeLook(id)
    local mult = EllesmereUI.PP and EllesmereUI.PP.mult
    local look = themeLooks[id]
    if look and look.mult == mult then return look end
    local Themes = EllesmereUI._Themes
    look = { dark = Themes.Dark(id) and true or false, mult = mult }
    for _, tab in ipairs(TAB_LIST) do
        local t = {}
        for _, ctl in ipairs(Looks.TABS[tab].ctls) do
            local v = (id ~= "clean") and Themes.Value(id, tab, ctl) or nil
            -- Clean is each module's default; a control a theme leaves alone
            -- shows the look's default (its style's own for size and color).
            if v == nil and (id == "clean" or not LEFT_TO_STYLE[ctl]) then v = Looks.DefaultValue(ctl) end
            t[ctl] = v
        end
        StyleLeft(t)
        look[tab] = t
    end
    themeLooks[id] = look
    return look
end

local function AnyDark()
    for _, p in ipairs(EllesmereUI._darkModeToggles) do
        local ok, on = pcall(p.isOn)
        if ok and on then return true end
    end
    return false
end

-- My Custom Setup while it is the active look: the value most modules use per
-- control (what the look tabs show), copied, so the card keeps showing it
-- after a theme takes over this session.
local function LiveLook()
    local look = { dark = AnyDark(), profile = EllesmereUI.GetActiveProfileName() }
    for _, tab in ipairs(TAB_LIST) do
        local t = {}
        for _, ctl in ipairs(Looks.TABS[tab].ctls) do
            t[ctl] = EllesmereUI.Lite.DeepCopy(Looks.Shown(tab, ctl))
        end
        look[tab] = t
    end
    return look
end

-- My Custom Setup before this session has shown it: square, a 1 px border in
-- the accent, flat bars (it stands for the player's own look).
local standIn
local function StandIn()
    if standIn then return standIn end
    standIn = { dark = false }
    for _, tab in ipairs(TAB_LIST) do
        local t = {}
        for _, ctl in ipairs(Looks.TABS[tab].ctls) do t[ctl] = Looks.DefaultValue(ctl) end
        t.borderColor = { mode = "accent" }
        standIn[tab] = t
    end
    return standIn
end

local function LookOf(id, st)
    if id ~= CUSTOM then return ThemeLook(id) end
    if st.active == CUSTOM then
        page.customSeen = LiveLook()
        return page.customSeen
    end
    local seen = page.customSeen
    if seen and seen.profile == EllesmereUI.GetActiveProfileName() then return seen end
    return StandIn()
end

-------------------------------------------------------------------------------
--  The preview on each card's stage: three icons (the Icons look), a health
--  and a power bar (the Bars look, Dark Mode on the health bar) and a small
--  window (the Windows look). Built once with its card; painted only when
--  its key moved.
-------------------------------------------------------------------------------
local ICON, ICON_GAP, PAD = 24, 5, 10
local ICON_ZOOM = 0.08
local ICON_FILES = { "Spell_Holy_HolyBolt", "Spell_Holy_FlashHeal", "Spell_Nature_Regeneration" }
local BAR_W = 3 * ICON + 2 * ICON_GAP
local WIN_W, WIN_H = 72, 56
local NO_ROOTS = {}

local function NewBar(m, stage, y, h, fill)
    local PP = EllesmereUI.PanelPP
    local bar = CreateFrame("StatusBar", nil, stage)
    bar:SetFrameLevel(stage:GetFrameLevel() + 1)
    PP.Size(bar, BAR_W, h)
    PP.Point(bar, "TOPLEFT", stage, "TOPLEFT", PAD, y)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(fill)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    local bdr = CreateFrame("Frame", nil, bar)
    bdr:SetAllPoints(bar)
    bdr:SetFrameLevel(bar:GetFrameLevel() + 2)
    local piece = { bar = bar, bg = bg, bdr = bdr, textures = { bg } }
    m.bars[#m.bars + 1] = piece
    return piece
end

local function BuildMini(stage)
    local PP = EllesmereUI.PanelPP
    local m = { icons = {}, bars = {} }
    for i, file in ipairs(ICON_FILES) do
        local f = CreateFrame("Frame", nil, stage)
        f:SetFrameLevel(stage:GetFrameLevel() + 1)
        PP.Size(f, ICON, ICON)
        PP.Point(f, "TOPLEFT", stage, "TOPLEFT", PAD + (i - 1) * (ICON + ICON_GAP), -PAD)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints(f)
        t:SetTexture("Interface\\Icons\\" .. file)
        local bdr = CreateFrame("Frame", nil, f)
        bdr:SetAllPoints(f)
        bdr:SetFrameLevel(f:GetFrameLevel() + 2)
        m.icons[i] = { f = f, t = t, bdr = bdr }
    end
    m.health = NewBar(m, stage, -44, 13, 0.74)
    m.power = NewBar(m, stage, -60, 5, 0.6)

    local win = CreateFrame("Frame", nil, stage)
    win:SetFrameLevel(stage:GetFrameLevel() + 1)
    PP.Size(win, WIN_W, WIN_H)
    PP.Point(win, "TOPRIGHT", stage, "TOPRIGHT", -PAD, -PAD)
    local wbg = win:CreateTexture(nil, "BACKGROUND")
    wbg:SetAllPoints(win)
    wbg:SetColorTexture(0.051, 0.043, 0.035, 0.95)
    local wbdr = CreateFrame("Frame", nil, win)
    wbdr:SetAllPoints(win)
    wbdr:SetFrameLevel(win:GetFrameLevel() + 2)
    -- A title and two lines of text, as bars of light.
    local LINES = { { 34, 3, 0.85, -10 }, { 52, 2, 0.45, -20 }, { 42, 2, 0.45, -27 }, { 48, 2, 0.45, -34 } }
    for _, ln in ipairs(LINES) do
        local tx = win:CreateTexture(nil, "ARTWORK")
        tx:SetColorTexture(1, 1, 1, ln[3])
        PP.Size(tx, ln[1], ln[2])
        PP.Point(tx, "TOPLEFT", win, "TOPLEFT", 9, ln[4])
    end
    m.win = { frame = win, bg = wbg, bdr = wbdr, textures = { wbg } }
    return m
end

-- An icon square or cropped (a mask shape draws square here), rounded and
-- bordered the way the modules draw their icons (ic.size, else a card's).
local function PaintIcon(PK, ic, v)
    local PP = EllesmereUI.PanelPP
    local size = ic.size or ICON
    if v.shape == "cropped" then
        PP.Size(ic.f, size, EllesmereUI.CropHeight(size, v.crop))
        ic.t:SetTexCoord(EllesmereUI.CropTexCoords(ICON_ZOOM, v.crop))
    else
        PP.Size(ic.f, size, size)
        ic.t:SetTexCoord(ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
    end
    PK.Border(ic.bdr, v.borderStyle, v.borderSize, v.borderColor)
    EllesmereUI.PreviewAuraCorners(ic.f, ic.t, nil, ic.bdr, tonumber(v.radius) or 0,
        v.borderStyle or "solid", tonumber(v.borderSize) or 0)
end

local function PaintBar(PK, piece, v, tex, r, g, b, a, br, bgG, bb, ba)
    local bar = piece.bar
    bar:SetStatusBarTexture(tex)
    bar:SetStatusBarColor(r, g, b, a)
    piece.bg:SetColorTexture(br, bgG, bb, ba)
    piece.textures[2] = bar:GetStatusBarTexture()
    PK.Border(piece.bdr, v.borderStyle, v.borderSize, v.borderColor)
    EllesmereUI.RoundCorners(bar, tonumber(v.radius) or 0, { style = v.borderStyle or "solid",
        border = piece.bdr, roots = NO_ROOTS, textures = piece.textures })
end

local function DrawMini(m, look)
    local PK = Looks.PreviewKit
    for i = 1, #m.icons do PaintIcon(PK, m.icons[i], look.icons) end
    local bv = look.bars
    local tex = PK.TexturePath(bv.texture)
    local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
    if look.dark then
        -- The active profile's palette, read only (the preview kit's reader).
        local d, D = PK.DarkPalette(), EllesmereUI.DEFAULT_DARK_MODE
        PaintBar(PK, m.health, bv, tex, d.fillR or D.fillR, d.fillG or D.fillG, d.fillB or D.fillB, d.fillA or D.fillA,
            d.bgR or D.bgR, d.bgG or D.bgG, d.bgB or D.bgB, d.bgA or D.bgA)
    else
        PaintBar(PK, m.health, bv, tex, cr, cg, cb, 1, 0.063, 0.063, 0.063, 1)
    end
    PaintBar(PK, m.power, bv, tex, 0.25, 0.5, 0.88, 1, 0.063, 0.063, 0.063, 1)
    local wv, w = look.windows, m.win
    PK.Border(w.bdr, wv.borderStyle, wv.borderSize, wv.borderColor)
    EllesmereUI.RoundCorners(w.frame, tonumber(wv.radius) or 0, { style = wv.borderStyle or "solid",
        border = w.bdr, roots = NO_ROOTS, textures = w.textures })
end

-- What a preview shows: every value, Dark Mode, the bar texture's file, and
-- the live colors a value names (class, accent) or the dark palette uses.
local function MiniKey(look)
    local parts = page.keyParts
    wipe(parts)
    local live = false
    for _, tab in ipairs(TAB_LIST) do
        local t = look[tab]
        for _, ctl in ipairs(Looks.TABS[tab].ctls) do
            local v = t[ctl]
            parts[#parts + 1] = tostring(Looks.ValueKey(ctl, v))
            if type(v) == "table" and (v.mode == "class" or v.mode == "accent" or v.endMode == "class") then live = true end
        end
    end
    parts[#parts + 1] = Looks.PreviewKit.TexturePath(look.bars.texture)
    local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
    parts[#parts + 1] = ("%.3f,%.3f,%.3f"):format(cr, cg, cb)
    if live then
        local EG = EllesmereUI.ELLESMERE_GREEN
        parts[#parts + 1] = ("%.3f,%.3f,%.3f"):format(EG.r, EG.g, EG.b)
    end
    if look.dark then parts[#parts + 1] = Looks.PreviewKit.DarkKey() end
    return table.concat(parts, "|")
end

-- cs: the card set the preview belongs to (this tab's page, or a caller's set
-- from EllesmereUI._BuildThemeCards): its minis, painted keys and host.
local function PaintCardPreview(id, st, cs)
    cs = cs or page
    local m = cs.minis[id]
    if not m then return end
    local look = LookOf(id, st)
    local key = MiniKey(look)
    if key == cs.keys[id] then return end
    DrawMini(m, look)
    -- Kept only once painted on a shown host (a hidden one may not lay out
    -- its borders yet).
    cs.keys[id] = cs.host:IsVisible() and key or nil
end

-------------------------------------------------------------------------------
--  The large preview: the active look on a unit frame, raid cells, action
--  buttons, a cast bar, a nameplate and a tooltip (the board's stage), in the
--  page's content header like every module's preview (the header draws the
--  shared tint and divider; the preview draws no background of its own).
--  Built once a session on a host of its own, placed on every header build,
--  painted from the same look a card draws, only when its key moved. A module
--  on another style gets a caption under its piece (a theme's corners and
--  borders skip it there).
-------------------------------------------------------------------------------
local BIG_H = 150
local BIG_ICON, BIG_ICON_GAP = 40, 7
local BIG_ICONS = { "Spell_Holy_HolyBolt", "Spell_Holy_FlashHeal", "Spell_Holy_SearingLight", "Spell_Holy_Heal" }
-- Raid cells: sample classes (their class colors) with their names.
local BIG_CELLS = { "PRIEST", "WARRIOR", "MAGE", "DRUID", "HUNTER" }
local BIG_CELL_NAMES = { "Anduin", "Varian", "Jaina", "Malfurion", "Rexxar" }
local UF_W, UF_HP, UF_PW = 236, 30, 7
local CELL_W, CELL_H, CELL_GAP = 43, 28, 5
-- The cast bar spans the action buttons' row.
local CAST_W, CAST_H = #BIG_ICONS * BIG_ICON + (#BIG_ICONS - 1) * BIG_ICON_GAP, 16
local NP_W, NP_H = 160, 13
local TIP_W, TIP_H = 190, 82
-- The game's own names for the cast and the tooltip (both clients).
local CAST_SPELL, TIP_SPELL = 19750, 20473

local function BigBar(parent, w, h, fill)
    local PP = EllesmereUI.PanelPP
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetFrameLevel(parent:GetFrameLevel() + 1)
    PP.Size(bar, w, h)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(fill)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    local bdr = CreateFrame("Frame", nil, bar)
    bdr:SetAllPoints(bar)
    bdr:SetFrameLevel(bar:GetFrameLevel() + 2)
    return { bar = bar, bg = bg, bdr = bdr, textures = { bg } }
end

local function BigText(parent, size, r, g, b, a)
    local fs = EllesmereUI.MakeFont(parent, size, "OUTLINE", r or 1, g or 1, b or 1, a or 1)
    return fs
end

local function SpellText(id, fallback)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if type(name) ~= "string" or name == "" then return fallback end
    return name
end

-- One column per piece group, spaced evenly across the stage, each under a
-- caption naming what it shows, as the other Appearance previews' groups
-- (owner 2026-11-30, the dev's feedback: the Theme preview had none).
local function BigHeads()
    return {
        EllesmereUI.L("Unit Frames") .. " / " .. EllesmereUI.L("Raid & Party Frames"),
        EllesmereUI.L("Action Bars"),
        EllesmereUI.L("Nameplates"),
        EllesmereUI.L("Tooltip"),
    }
end

local function BuildBig(host)
    local PP = EllesmereUI.PanelPP
    local PK = Looks.PreviewKit
    local b = { cells = {}, icons = {}, captions = {} }
    local cols = {}
    for i, text in ipairs(BigHeads()) do
        local c = CreateFrame("Frame", nil, host)
        c:SetFrameLevel(host:GetFrameLevel() + 1)
        cols[i] = c
        local head = EllesmereUI.MakeFont(c, PK.CAPTION_SIZE, nil, 1, 1, 1, PK.CAPTION_A)
        head:SetPoint("TOPLEFT", c, "TOPLEFT", 0, PK.LABEL_H)
        head:SetJustifyH("LEFT")
        head:SetWordWrap(false)
        head:SetText(text)
    end
    b.cols = cols

    -- 1: the unit frame and the raid cells
    local c1 = cols[1]
    PP.Size(c1, UF_W, UF_HP + UF_PW + 10 + CELL_H + 16)
    b.hp = BigBar(c1, UF_W, UF_HP, 0.82)
    PP.Point(b.hp.bar, "TOPLEFT", c1, "TOPLEFT", 0, 0)
    b.pw = BigBar(c1, UF_W, UF_PW, 0.64)
    PP.Point(b.pw.bar, "TOPLEFT", b.hp.bar, "BOTTOMLEFT", 0, 0)
    local nm = BigText(b.hp.bdr, 12)
    nm:SetPoint("LEFT", b.hp.bar, "LEFT", 9, 0)
    nm:SetText("Ellesmere")
    local pc = BigText(b.hp.bdr, 12)
    pc:SetPoint("RIGHT", b.hp.bar, "RIGHT", -9, 0)
    pc:SetText("82%")
    for i, cls in ipairs(BIG_CELLS) do
        local cell = BigBar(c1, CELL_W, CELL_H, 1)
        PP.Point(cell.bar, "TOPLEFT", b.pw.bar, "BOTTOMLEFT", (i - 1) * (CELL_W + CELL_GAP), -10)
        local t = BigText(cell.bdr, 9)
        t:SetPoint("BOTTOM", cell.bar, "BOTTOM", 0, 2)
        t:SetText(BIG_CELL_NAMES[i])
        cell.class = cls
        b.cells[i] = cell
    end
    b.captions.uf = BigText(c1, 9, 1, 1, 1, 0.8)
    b.captions.uf:SetPoint("TOPLEFT", b.cells[1].bar, "BOTTOMLEFT", 0, -5)

    -- 2: the action buttons and the cast bar
    local c2 = cols[2]
    local rowW = #BIG_ICONS * BIG_ICON + (#BIG_ICONS - 1) * BIG_ICON_GAP
    PP.Size(c2, math.max(rowW, CAST_W), BIG_ICON + 10 + CAST_H + 16)
    for i, file in ipairs(BIG_ICONS) do
        local f = CreateFrame("Frame", nil, c2)
        f:SetFrameLevel(c2:GetFrameLevel() + 1)
        PP.Point(f, "TOPLEFT", c2, "TOPLEFT", (i - 1) * (BIG_ICON + BIG_ICON_GAP), 0)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints(f)
        t:SetTexture("Interface\\Icons\\" .. file)
        local bdr = CreateFrame("Frame", nil, f)
        bdr:SetAllPoints(f)
        bdr:SetFrameLevel(f:GetFrameLevel() + 2)
        local key = BigText(bdr, 10)
        key:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -2)
        key:SetText(tostring(i))
        b.icons[i] = { f = f, t = t, bdr = bdr, size = BIG_ICON }
    end
    b.cast = BigBar(c2, CAST_W, CAST_H, 0.58)
    PP.Point(b.cast.bar, "TOPLEFT", c2, "TOPLEFT", 0, -(BIG_ICON + 10))
    b.castText = BigText(b.cast.bdr, 10)
    b.castText:SetPoint("CENTER", b.cast.bar, "CENTER", 0, 0)
    b.captions.ab = BigText(c2, 9, 1, 1, 1, 0.8)
    b.captions.ab:SetPoint("TOPLEFT", b.cast.bar, "BOTTOMLEFT", 0, -5)

    -- 3: the nameplate
    local c3 = cols[3]
    PP.Size(c3, NP_W, 14 + 6 + NP_H + 6 + 14)
    local npName = BigText(c3, 12)
    npName:SetPoint("TOP", c3, "TOP", 0, 0)
    npName:SetText(EllesmereUI.L("Training Dummy"))
    b.np = BigBar(c3, NP_W, NP_H, 0.71)
    PP.Point(b.np.bar, "TOP", c3, "TOP", 0, -20)
    local npPct = BigText(c3, 12)
    npPct:SetPoint("TOP", b.np.bar, "BOTTOM", 0, -6)
    npPct:SetText("71%")

    -- 4: the tooltip (a title, then three lines as bars of light)
    local c4 = cols[4]
    PP.Size(c4, TIP_W, TIP_H)
    local tbg = c4:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints(c4)
    tbg:SetColorTexture(0.051, 0.043, 0.035, 0.95)
    local tbdr = CreateFrame("Frame", nil, c4)
    tbdr:SetAllPoints(c4)
    tbdr:SetFrameLevel(c4:GetFrameLevel() + 2)
    b.tipTitle = BigText(c4, 12)
    b.tipTitle:SetPoint("TOPLEFT", c4, "TOPLEFT", 12, -10)
    for i, w in ipairs({ 120, 140, 90 }) do
        local tx = c4:CreateTexture(nil, "ARTWORK")
        tx:SetColorTexture(1, 1, 1, 0.45)
        PP.Size(tx, w, 3)
        PP.Point(tx, "TOPLEFT", c4, "TOPLEFT", 12, -32 - (i - 1) * 14)
    end
    b.tip = { frame = c4, bg = tbg, bdr = tbdr, textures = { tbg } }
    return b
end

-- The columns' places on the stage: spaced evenly across its width, each
-- hanging from one top line under its caption (the tallest column and its
-- caption centred on the stage's height), so the captions line up.
local function PlaceBig(b, w)
    local PP = EllesmereUI.PanelPP
    local labelH = Looks.PreviewKit.LABEL_H
    local total, tallest = 0, 0
    for i = 1, 4 do
        total = total + b.cols[i]:GetWidth()
        tallest = math.max(tallest, b.cols[i]:GetHeight())
    end
    local gap = math.max(12, (w - total) / 5)
    local top = math.floor((BIG_H - labelH - tallest) / 2 + 0.5) + labelH
    local x = gap
    for i = 1, 4 do
        local c = b.cols[i]
        c:ClearAllPoints()
        PP.Point(c, "TOPLEFT", page.bigHost, "TOPLEFT", math.floor(x + 0.5), -top)
        x = x + c:GetWidth() + gap
    end
end

-- The caption of a module on another style ("Unit Frames - Blizzard Style"):
-- only the style in the style color, as the look previews' captions.
local STYLE_CODE = EllesmereUI.HexColor(1, 0.8, 0.18)
local function BigCaption(fs, label, mods)
    for _, m in ipairs(mods) do
        if m.label == label then
            fs:SetText(label .. " - " .. STYLE_CODE .. table.concat(m.styles, ", ") .. "|r")
            fs:Show()
            return label .. "=" .. table.concat(m.styles, ",")
        end
    end
    fs:SetText("")
    fs:Hide()
    return ""
end

local StockModules   -- defined with the style note below

local function DrawBig(b, look, mods)
    local PK = Looks.PreviewKit
    local iv, bv, wv = look.icons, look.bars, look.windows
    for i = 1, #b.icons do PaintIcon(PK, b.icons[i], iv) end
    local tex = PK.TexturePath(bv.texture)
    local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
    local d, D = PK.DarkPalette(), EllesmereUI.DEFAULT_DARK_MODE
    local function Fill(piece, r, g, bb)
        if look.dark then
            PaintBar(PK, piece, bv, tex, d.fillR or D.fillR, d.fillG or D.fillG, d.fillB or D.fillB, d.fillA or D.fillA,
                d.bgR or D.bgR, d.bgG or D.bgG, d.bgB or D.bgB, d.bgA or D.bgA)
        else
            PaintBar(PK, piece, bv, tex, r, g, bb, 1, 0.063, 0.063, 0.063, 1)
        end
    end
    Fill(b.hp, cr, cg, cb)
    PaintBar(PK, b.pw, bv, tex, 0.25, 0.5, 0.88, 1, 0.043, 0.043, 0.043, 1)
    for _, cell in ipairs(b.cells) do
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cell.class]
        Fill(cell, c and c.r or 0.7, c and c.g or 0.7, c and c.b or 0.7)
    end
    PaintBar(PK, b.cast, bv, tex, 1, 0.7, 0, 1, 0.063, 0.063, 0.063, 1)
    PaintBar(PK, b.np, bv, tex, 0.78, 0.18, 0.18, 1, 0.063, 0.063, 0.063, 1)
    b.castText:SetText(SpellText(CAST_SPELL, "Flash of Light") .. " 0.8")
    b.tipTitle:SetText(SpellText(TIP_SPELL, "Holy Shock"))
    local EG = EllesmereUI.ELLESMERE_GREEN
    b.tipTitle:SetTextColor(EG.r, EG.g, EG.b, 1)
    PK.Border(b.tip.bdr, wv.borderStyle, wv.borderSize, wv.borderColor)
    EllesmereUI.RoundCorners(b.tip.frame, tonumber(wv.radius) or 0, { style = wv.borderStyle or "solid",
        border = b.tip.bdr, roots = NO_ROOTS, textures = b.tip.textures })
    BigCaption(b.captions.uf, EllesmereUI.L("Unit Frames"), mods)
    BigCaption(b.captions.ab, EllesmereUI.L("Action Bars"), mods)
end

-- Repainted only when the look, the captions or the accent moved.
local function PaintBig(st)
    local b = page.big
    if not b then return end
    local look = LookOf(st.active, st)
    local mods = StockModules()
    local cap = {}
    for _, m in ipairs(mods) do cap[#cap + 1] = m.label .. "=" .. table.concat(m.styles, ",") end
    local EG = EllesmereUI.ELLESMERE_GREEN
    local key = MiniKey(look) .. "|" .. table.concat(cap, ";") .. ("|%.3f,%.3f,%.3f"):format(EG.r, EG.g, EG.b)
    if key == page.bigKey then return end
    DrawBig(b, look, mods)
    page.bigKey = page.bigHost:IsVisible() and key or nil
end

-- The content header's builder (the shell's getHeaderBuilder hands it back
-- when a cached page's header was dropped): the host fills the header, then
-- the preview paints from the themes' state.
local function ThemeHeader(header, width)
    local PP = EllesmereUI.PanelPP
    local host = page.bigHost
    if not host then
        host = CreateFrame("Frame")
        host._searchIgnore = true
        page.bigHost = host
    end
    host:Hide()
    host:SetParent(header)
    EllesmereUI._Pool.Attach(header, host)
    host:ClearAllPoints()
    PP.Size(host, width, BIG_H)
    PP.Point(host, "TOPLEFT", header, "TOPLEFT", 0, 0)
    host:SetFrameLevel(header:GetFrameLevel() + 2)
    host:Show()
    if not page.big then page.big = BuildBig(host) end
    if page.bigW ~= width then
        page.bigW = width
        PlaceBig(page.big, width)
    end
    PaintBig(EllesmereUI._Themes.State())
    return BIG_H
end
_G._EUI_AppearanceThemeHeader = ThemeHeader

-------------------------------------------------------------------------------
--  The cards
-------------------------------------------------------------------------------
-- Save as My Custom Setup on the theme in use: asked first, since the setup
-- saved there (shown as its card) is replaced.
local function AskAdopt(id)
    local name = EllesmereUI._Themes.Info(id)
    local msg = page.customSaved
        and EllesmereUI.L("Your current look becomes My Custom Setup, replacing the setup saved there.")
        or EllesmereUI.L("Your current look becomes My Custom Setup.")
    if page.activeEdited then
        msg = msg .. " " .. EllesmereUI.Lf("Your changes to %1$s move with it, and %2$s goes back to its built-in look.", name, name)
    end
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Save as My Custom Setup?"),
        message = msg,
        confirmText = EllesmereUI.L("Save"),
        cancelText = EllesmereUI.L("Cancel"),
        onConfirm = function() EllesmereUI._Themes.Adopt(id) end,
    })
end

-- A switch or reset writes across modules with no undo step: the panel's Undo
-- stops there instead of reverting an older change under it. rep: the
-- engine's report (nil when it refused); a click that changed nothing keeps
-- the history as it is.
local function EndUndo(rep)
    if rep and rep.changed then EllesmereUI._UndoBarrier(page.host) end
end

-- A click on a card: the engine switches (it refuses in combat and while an
-- override is edited, with its own red line) and repaints the page. The theme
-- in use offers Save as My Custom Setup instead (its card is pickable only
-- then).
local function Pick(id)
    if id == page.active and id ~= CUSTOM then
        if page.adoptable then AskAdopt(id) end
        return
    end
    if id == page.active and not (id == CUSTOM and page.customPick) then return end
    local _, rep = EllesmereUI._Themes.Switch(id)
    EndUndo(rep)
end

-- Reset drops a theme's own changes for good: asked first.
local function AskReset(id)
    local name = EllesmereUI._Themes.Info(id)
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.Lf("Reset %1$s?", name),
        message = EllesmereUI.L("Your own changes to this theme are dropped. Where it is in use, its own values are set again."),
        confirmText = EllesmereUI.L("Reset"),
        cancelText = EllesmereUI.L("Cancel"),
        onConfirm = function()
            local _, rep = EllesmereUI._Themes.Reset(id)
            EndUndo(rep)
        end,
    })
end

local function BuildCards(host)
    local Themes = EllesmereUI._Themes
    local PP = EllesmereUI.PanelPP
    local TEAL = EllesmereUI.THEME_PRESETS["EllesmereUI"]
    local defs, buttons = {}, {}
    for _, id in ipairs(Themes.ORDER) do
        local name, desc = Themes.Info(id)
        defs[#defs + 1] = { key = id, r = TEAL.r, g = TEAL.g, b = TEAL.b, title = name, tag = "", caption = desc,
            draw = function(stage) page.minis[id] = BuildMini(stage) end }
        buttons[id] = (id == CUSTOM) and EllesmereUI.L("Switch Back") or EllesmereUI.L("Use Theme")
    end
    -- The card in use wears the accent, the rest light gray.
    local handles = EllesmereUI.BuildStyleCards(host, -TOP_PAD, {
        defs = defs, buttonText = buttons, badgeSize = 13,
        cardH = CARD_H, stageH = STAGE_H, perRow = 4, rowGap = ROW_GAP,
        stateColors = true, onPick = Pick,
    })
    if not handles then return end
    page.handles = handles
    page.placedN = #Themes.ORDER
    -- Edited: the tag line under the name, with Reset beside it, the two
    -- centered together. Each stage (and the caption under it) hangs from the
    -- title instead of the tag line, so neither that shift nor an empty tag
    -- moves the preview off the card's center line.
    for id, h in pairs(handles) do
        h.stage:ClearAllPoints()
        PP.Point(h.stage, "TOP", h.title, "BOTTOM", 0, -STAGE_DROP)
        if id ~= CUSTOM then
            local link = EllesmereUI.BuildAccentLink(h.card, EllesmereUI.L("Reset"), function() AskReset(id) end,
                { size = 11, color = { 1, 1, 1 }, tip = EllesmereUI.L("Drops your own changes to this theme.") })
            if link then
                h.tag:ClearAllPoints()
                PP.Point(h.tag, "TOP", h.title, "BOTTOM", -(link:GetWidth() + 6) / 2, -3)
                PP.Point(link, "LEFT", h.tag, "RIGHT", 6, 0)
                link:Hide()
                page.links[id] = link
            end
        end
    end
end

-- Every card from Themes.State(): My Custom Setup shown or hidden (the rest
-- placed again when that changes), the active card in use, Edited with
-- Reset, each preview where what it shows changed.
local function Repaint()
    local Themes = EllesmereUI._Themes
    local handles = page.handles
    if not handles then return end
    local st = Themes.State()
    page.active = st.active
    page.customPick = st.customPick
    -- A setup of the player's is saved beside the theme in use (its card shows).
    page.customSaved = st.showCustom and st.active ~= CUSTOM
    page.activeEdited = st.active ~= CUSTOM and st.edited[st.active] == true
    -- The theme in use can become My Custom Setup, unless it is Clean as built
    -- (the defaults: nothing of the player's to keep).
    page.adoptable = st.active ~= CUSTOM and (st.active ~= "clean" or page.activeEdited)
    local shown = page.shown
    wipe(shown)
    for _, id in ipairs(Themes.ORDER) do
        local h = handles[id]
        if h then
            local on = (id ~= CUSTOM) or st.showCustom
            h.card:SetShown(on and true or false)
            if on then shown[#shown + 1] = h.card end
        end
    end
    if #shown ~= page.placedN then
        page.placedN = #shown
        EllesmereUI.PlaceStyleCards(page.host, -TOP_PAD, shown,
            { perRow = math.ceil(#shown / 2), cardH = CARD_H, rowGap = ROW_GAP })
    end
    for _, id in ipairs(Themes.ORDER) do
        local h = handles[id]
        if h then
            -- My Custom Setup with modules still on a theme (or a leftover to
            -- try again) stays clickable: its button switches them back. The
            -- theme in use keeps its IN USE badge and accent, and its button
            -- saves it as My Custom Setup.
            local inUse = st.active == id and not (id == CUSTOM and st.customPick)
            local adopt = inUse and id ~= CUSTOM and page.adoptable
            local label
            if adopt then
                label = EllesmereUI.L("Save as My Custom Setup")
            elseif inUse then
                label = EllesmereUI.L("In Use")
            end
            h:SetState(inUse, (not inUse) or adopt, label)
            local edited = (id ~= CUSTOM) and st.edited[id] == true
            -- The tag line is the Edited mark: amber, whatever color the
            -- card's state gave it.
            h.tag:SetTextColor(EDIT_R, EDIT_G, EDIT_B, 1)
            h.tag:SetText(edited and EllesmereUI.L("EDITED") or "")
            local link = page.links[id]
            if link then link:SetShown(edited) end
            PaintCardPreview(id, st)
        end
    end
    PaintBig(st)
end

-- The cards host on this build's page: made once, placed on every build,
-- repainted on every page refresh while it shows here.
local function BuildCardsHost(parent, y)
    local PP = EllesmereUI.PanelPP
    local host = page.host
    if not host then
        host = CreateFrame("Frame")
        host._searchIgnore = true  -- the inline search never hides it
        page.host = host
    end
    host:Hide()
    host:SetParent(parent)
    -- On a kept page wrapper the host rides it as an attachment: the
    -- wrapper's next dress hides it and never moves it to the graveyard.
    EllesmereUI._Pool.Attach(parent, host)
    host:ClearAllPoints()
    PP.Size(host, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, HOST_H)
    PP.Point(host, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
    host:SetFrameLevel(parent:GetFrameLevel() + 2)
    host:Show()
    if not page.handles then BuildCards(host) end
    Repaint()
    -- A cached page's refresh runs before the shell's restore hook marks the
    -- themes' state stale (EllesmereUI_Panel.lua runs the refresh list first),
    -- and a write on another tab of the section that bumps neither generation
    -- (a module's own texture card on Bars or Windows) leaves the memo
    -- standing: each refresh derives it again. This tab refreshes after a
    -- switch, a reset, a panel show or a return to it, never per frame.
    EllesmereUI.RegisterWidgetRefresh(function()
        if host:GetParent() == parent and host:IsShown() then
            EllesmereUI._Themes.Invalidate()
            Repaint()
        end
    end)
end

-------------------------------------------------------------------------------
--  The built-in themes' cards for a caller of its own (the setup wizard's
--  Theme step, EllesmereUI_SetupWizard_MotionTheme.lua): this tab's cards and
--  previews, on the caller's host, picked through the caller's opts.isPicked(id)
--  and opts.onPick(id). No switch, no record, no Edited tag, no Reset and no My
--  Custom Setup: nothing here reads or writes saved data. opts (all but the
--  two callbacks optional): topY (the first row's tops below the host's top),
--  cardW, cardH, rowGap, perRow (3), stageDrop (a stage's drop below its
--  card's title), buttonText (the button's word), pickedText (its word on the
--  picked card), pickedPickable (true: the picked card's button stays lit; a
--  click there picks it again), badgeText (the badge over the picked card in
--  place of the card shell's "IN USE"), badgeKey (the card that wears the
--  badge in place of the picked one: the card shell's badgeKey). Built once
--  per call (the caller keeps the set); returns
--  { handles, Repaint() }, or nil without the card shell. Repaint sets each
--  card's state from isPicked and paints a preview only where what it shows
--  moved (the tab's memo, per set).
-------------------------------------------------------------------------------
function EllesmereUI._BuildThemeCards(host, opts)
    opts = opts or {}
    local Themes = EllesmereUI._Themes
    local PP = EllesmereUI.PanelPP
    local TEAL = EllesmereUI.THEME_PRESETS["EllesmereUI"]
    local cs = { host = host, minis = {}, keys = {}, ids = {} }
    local defs = {}
    for _, id in ipairs(Themes.ORDER) do
        if id ~= CUSTOM then
            local name, desc = Themes.Info(id)
            cs.ids[#cs.ids + 1] = id
            defs[#defs + 1] = { key = id, r = TEAL.r, g = TEAL.g, b = TEAL.b, title = name, tag = "", caption = desc,
                draw = function(stage) cs.minis[id] = BuildMini(stage) end }
        end
    end
    -- The card picked wears the accent, the rest light gray (the tab's look).
    local handles = EllesmereUI.BuildStyleCards(host, opts.topY or -TOP_PAD, {
        defs = defs, buttonText = opts.buttonText or "Use Theme", badgeSize = 13, badgeText = opts.badgeText,
        badgeKey = opts.badgeKey,
        cardW = opts.cardW, cardH = opts.cardH or CARD_H, stageH = STAGE_H,
        perRow = opts.perRow or 3, rowGap = opts.rowGap or ROW_GAP,
        stateColors = true,
        onPick = function(id) if opts.onPick then opts.onPick(id) end end,
    })
    if not handles then return nil end
    cs.handles = handles
    -- Each stage hangs from its card's title, as on the tab (no tag line here).
    local drop = opts.stageDrop or STAGE_DROP
    for _, h in pairs(handles) do
        h.stage:ClearAllPoints()
        PP.Point(h.stage, "TOP", h.title, "BOTTOM", 0, -drop)
    end
    local keepPickable = opts.pickedPickable == true
    function cs.Repaint()
        for _, id in ipairs(cs.ids) do
            local h = handles[id]
            local on = (opts.isPicked and opts.isPicked(id)) and true or false
            h:SetState(on, keepPickable or not on, on and opts.pickedText or nil)
            PaintCardPreview(id, nil, cs)
        end
    end
    cs.Repaint()
    return cs
end

-------------------------------------------------------------------------------
--  The style note: the modules a theme's corners and borders skip (a module
--  that renders another style; latched for the session, so a build-time
--  decision), with Open Style; while they are most of the modules, a warning
--  line in its place.
-------------------------------------------------------------------------------
local function OpenStyle()
    EllesmereUI:NavigateToElementSettings(EllesmereUI.APPEARANCE_KEY, "Style")
end

-- The theme-owned modules on the three look tabs, each with the styles it
-- renders other than EllesmereUI Style; and how many such modules are loaded.
-- (Declared above, for the large preview's captions.)
function StockModules()
    local mods, byLabel, loaded, seenLoaded = {}, {}, 0, {}
    for _, tab in ipairs(TAB_LIST) do
        for _, def in ipairs(Looks.Adapters(tab)) do
            if def.profile and def.theme ~= false and Looks.Available(def) then
                local lbl = Text(def.label)
                if not seenLoaded[lbl] then
                    seenLoaded[lbl] = true
                    loaded = loaded + 1
                end
                -- Adapters that share a label merge into one module.
                local m = byLabel[lbl]
                local had = m and #m.styles or 0
                if not m then m = { label = lbl, styles = {}, seen = {} } end
                Looks.StockStyles(def, m.styles, m.seen)
                if #m.styles > had and not byLabel[lbl] then
                    byLabel[lbl] = m
                    mods[#mods + 1] = m
                end
            end
        end
    end
    return mods, loaded
end

-- More than half of the loaded theme-owned modules render another style: the
-- page warns in one centred line in place of the banner (owner 2026-11-30).
local function MostOnOtherStyles(mods, loaded)
    return loaded > 0 and #mods * 2 > loaded
end

-- The banner naming the modules on another style while they are not most of
-- them (mods: StockModules' list), or nil when none is.
local function BannerText(mods)
    if #mods == 0 then return nil end
    local one
    for _, m in ipairs(mods) do
        for _, s in ipairs(m.styles) do
            if one == nil then one = s elseif one ~= s then one = false end
        end
    end
    -- Bar Texture reaches every style; a style that keeps its own textures
    -- per look takes the theme's into its EllesmereUI Style slot instead.
    local names, s = {}, nil
    if one then
        for i, m in ipairs(mods) do names[i] = m.label end
        if #mods == 1 then s = EllesmereUI.Lf("%1$s uses %2$s, so a theme's corners and borders skip it.", names[1], one)
        else s = EllesmereUI.Lf("%1$s use %2$s, so a theme's corners and borders skip them.", table.concat(names, ", "), one) end
    else
        for i, m in ipairs(mods) do names[i] = m.label .. " (" .. table.concat(m.styles, ", ") .. ")" end
        if #mods == 1 then s = EllesmereUI.Lf("%1$s uses another style, so a theme's corners and borders skip it.", names[1])
        else s = EllesmereUI.Lf("%1$s use other styles, so a theme's corners and borders skip them.", table.concat(names, ", ")) end
    end
    return s .. " " .. EllesmereUI.L("Bar textures and Dark Mode still apply; a style that keeps its own bar textures saves a theme's for EllesmereUI Style.")
end

-------------------------------------------------------------------------------
--  The page
-------------------------------------------------------------------------------
-- The cards are frames the search never indexes: each theme is found by its
-- name here (both passes; a second registration is a no-op).
local function RegisterSearch()
    local Themes = EllesmereUI._Themes
    for _, id in ipairs(Themes.ORDER) do
        local en = SEARCH_NAMES[id]
        if en then
            local name, desc = Themes.Info(id)
            EllesmereUI._RegisterSearchEntry(en, name ~= en and name or nil, desc,
                EllesmereUI._buildingModule, EllesmereUI._buildingPage, nil)
        end
    end
end

function _G._EUI_BuildAppearanceThemePage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    RegisterSearch()

    local mods, loaded = StockModules()
    if MostOnOtherStyles(mods, loaded) then
        -- One centred warning line right above the section title.
        y = EllesmereUI.BuildNoteRow(parent, y,
            EllesmereUI._IS_STANDALONE
                and EllesmereUI.L("This addon uses another style. Themes are made for EllesmereUI Style and change very little elsewhere.")
                or EllesmereUI.L("Most of your modules use another style. Themes are made for EllesmereUI Style and change very little elsewhere."),
            { warn = true })
    else
        local banner = BannerText(mods)
        if banner then
            -- The shared banner row (it advances alone in the search prebuild).
            y = EllesmereUI.BuildNoteRow(parent, y, banner,
                { banner = true, button = { text = "Open Style", onClick = OpenStyle } })
            y = y - 10
        end
    end

    -- The large preview of the active look, in the content header (painted
    -- with the cards; the search prebuild stubs the header call).
    EllesmereUI:SetContentHeader(ThemeHeader)
    local live = not EllesmereUI._prebuilding and EllesmereUI.PlaceStyleCards ~= nil

    _, h = W:SectionHeader(parent, "THEMES", y);  y = y - h
    -- The card shell lives in the parent (EllesmereUI_StyleCards.lua): a stale
    -- parent without it gets no cards, as the Style and Motion pages do.
    if live then BuildCardsHost(parent, y) end
    y = y - HOST_H

    y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("Click a theme to use it. Your own setup stays in My Custom Setup, one click away, and each theme keeps the changes you make to it."))
    y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("To keep the theme in use as your own setup, click Save as My Custom Setup on its card."))
    y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("Tooltips, popups, window skins, fonts and colors are not part of a theme: switching themes leaves them as they are."))

    -- Framework contract: return the positive total content height.
    return math.abs(y)
end

-------------------------------------------------------------------------------
--  The look tabs' last line: the active theme (Icons, Bars and Windows call
--  it), read again on every page refresh (BuildNoteRow with a text function;
--  never in the search prebuild). Like the cards, each read derives the state
--  again (a cached tab's refresh runs before its restore hook marks it stale).
--  A slider drag or an open color picker on a look tab writes, flushes and
--  refreshes the page every frame: the line keeps its text until the drag
--  ends or the picker closes, whose own refresh reads it again.
-------------------------------------------------------------------------------
local function FooterText()
    if page.footer and (EllesmereUI._sliderDragging or EllesmereUI._colorPickerOpen) then return page.footer end
    local Themes = EllesmereUI._Themes
    Themes.Invalidate()
    local st = Themes.State()
    page.footer = EllesmereUI.Lf("Theme: %1$s. Changes on this tab stay with the active theme.",
        Themes.Label(st.active, st.edited[st.active]))
    return page.footer
end

function _G._EUI_BuildAppearanceThemeFooter(parent, y)
    return EllesmereUI.BuildNoteRow(parent, y, FooterText)
end
