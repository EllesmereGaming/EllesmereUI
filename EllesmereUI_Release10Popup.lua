if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Release10Popup.lua
--
--  One-time login popup announcing EllesmereUI 10.0's two new systems to
--  EXISTING users -- people who already had EllesmereUI installed before this
--  version: the Appearance section (every look setting in one place, with six
--  built-in themes a click applies) and Relaxed Animations (calm motion, off
--  by default). Two cards on the style cards' shell (EllesmereUI.BuildStyleCards),
--  each with a live stage:
--    Appearance: a small interface (a unit frame, four action buttons, a cast
--      bar, a tooltip) crossfading through the six themes, drawn by the
--      suite's own border and corner painters, the themes' names in a row
--      under it with the one showing lit;
--    Relaxed Animations: a dropdown unrolling, a nameplate's bar gliding and
--      gold counting up and back down, one at a time, at the engine's own
--      timings (EllesmereUI_Motion.lua), in step with the theme changes.
--  The stages play only while the popup shows. Browse Themes opens
--  Appearance > Theme. In place of a button the Relaxed Animations card holds
--  the Motion tab's own Relaxed list (EllesmereUI.BuildVisOptsCBDropdown over
--  Motion.CATEGORIES, with a Check All row on top): each pick applies at once,
--  no reload, and the card is IN USE while any kind plays. The list is an
--  options widget, so the popup's first show loads the options addon
--  (EllesmereUI:EnsureLoaded, the work a first /eui does) and waits for combat
--  to end. Under the cards, the release video's link to copy
--  (EllesmereUI.RELEASE10_VIDEO_URL, EllesmereUI_VideoGuides.lua), read at
--  every show and left out while it is empty. Got It and Escape just close.
--
--  NEW users never see it. The new-vs-existing guarantee mirrors the earlier
--  announcement popups: at the parent ADDON_LOADED, EllesmereUIDB still
--  reflects ONLY the previous session's data, because child addons have not
--  initialized their per-profile DBs yet this session. So a profile that
--  already carries `addons` data can only have come from a prior version = an
--  existing or upgrade user. A nil DB, or a DB with no prior addon data, is a
--  fresh install: we stamp it at login so it never fires later either.
--
--  RETIRED on both clients by the Simple Loot Council announcement
--  (EllesmereUI_SLCPopup.lua, 10.2): its decision answers "done", and the
--  preview (EllesmereUI.ShowRelease10IntroPopup) still works. Never on the
--  12.2 PTR, where the one-time PTR warning is the login popup.
--
--  Fires once, at PLAYER_LOGIN. Guarded by EllesmereUIDB.release10IntroShown.
--  Only the newest announcement stays live (EllesmereUI_KickTrackerPopup.lua
--  and the 12.1 launch video's login trigger are switched off), so users
--  upgrading across several versions never see two intro popups back to back.
-------------------------------------------------------------------------------

local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

-- Suite-only: a single-module standalone build has no Appearance section.
-- Deriving this from the host addon name (the `...` vararg) is rename-immune.
local EUI_HOST_ADDON = ...
local IS_STANDALONE = type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil
if IS_STANDALONE then return end

local PP = EllesmereUI.PanelPP
local APPEARANCE_KEY = EllesmereUI.APPEARANCE_KEY
local PAGE_THEME, PAGE_MOTION = "Theme", "Motion"

local function L(s) return EllesmereUI.L(s) end

local POPUP_W, TOP_PAD, CARDS_GAP = 680, 30, 32
-- The Relaxed list's Check All row.
local ALL_KEY = "_all"
local CARD_W, CARD_H, STAGE_H = 300, 320, 150
-- The cards' stage: the card less the shell's side margins
-- (EllesmereUI_StyleCards.lua: CARD_W - MOCK_W).
local STAGE_W = CARD_W - 26
local ST_PAD = 14
local WHITE = "Interface\\Buttons\\WHITE8X8"
local NO_ROOTS = {}
-- Both stages: a little lighter than the shell's own, so a theme's black
-- borders read on it.
local STAGE_R, STAGE_G, STAGE_B = 0.072, 0.067, 0.062

-------------------------------------------------------------------------------
--  Conflict-check handoff
--  For existing users the addon-conflict check auto-runs ~2s after load (gated
--  in EllesmereUI.lua on EllesmereUIDB.firstInstallPopupShown). We raise a
--  pending flag so that check defers while our popup is open, then trigger it
--  here on dismiss -- so the two popups never stack.
-------------------------------------------------------------------------------
local function ReleaseConflictCheck()
    EllesmereUI._release10IntroPending = nil
    if EllesmereUIDB and EllesmereUIDB.firstInstallPopupShown and EllesmereUI._RunConflictCheck then
        C_Timer.After(0.3, EllesmereUI._RunConflictCheck)
    end
end

-------------------------------------------------------------------------------
--  Stage helpers
-------------------------------------------------------------------------------
local function Text(parent, font, size, flags, r, g, b, a)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(font, size, flags or "")
    fs:SetTextColor(r or 1, g or 1, b or 1, a or 1)
    return fs
end

local function StageFill(stage)
    local t = stage:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetAllPoints()
    t:SetColorTexture(STAGE_R, STAGE_G, STAGE_B, 1)
end

-- A demo's label (a category's own name).
local function StageLabel(stage, font, text, x, y)
    local fs = Text(stage, font, 10, "", 1, 1, 1, 0.45)
    PP.Point(fs, "TOPLEFT", stage, "TOPLEFT", x, y)
    fs:SetText(L(text))
end

-- A looping group on a holder frame of its own (a clip that hides while shut
-- cannot own it): its steps in order, each { seconds, onPlay, onUpdate(p),
-- smoothing }. Every step's onPlay lands the state the step before it moved
-- toward (the last OnUpdate is not always at 1).
local function Loop(stage, steps)
    local holder = CreateFrame("Frame", nil, stage)
    holder:SetSize(1, 1)
    holder:SetPoint("TOPLEFT")
    local ag = holder:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    for i, st in ipairs(steps) do
        local a = ag:CreateAnimation("Animation")
        a:SetOrder(i)
        a:SetDuration(st[1])
        if st[2] then a:SetScript("OnPlay", st[2]) end
        if st[3] then
            a:SetSmoothing(st[4] or "OUT")
            local fn = st[3]
            a:SetScript("OnUpdate", function(self) fn(self:GetSmoothProgress() or 0) end)
        end
    end
    -- Plays only while its stage shows.
    stage:HookScript("OnShow", function() ag:Play() end)
    stage:HookScript("OnHide", function() ag:Stop() end)
    return ag
end

-- The game's own name for a spell (both clients), else the English one.
local function SpellText(id, fallback)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if type(name) ~= "string" or name == "" then return fallback end
    return name
end

-------------------------------------------------------------------------------
--  Appearance stage: the six built-in themes on one small interface. Two
--  copies of it share the stage: the one showing, and the next theme painted
--  on the other at alpha 0 while the first holds, then a crossfade. Each
--  theme's look follows the theme table in EUI_Appearance_Themes.lua (the
--  options addon, not loaded at login): Clean is the modules' own default
--  look (square, 1 px black, flat bars); a textured style's size is a border
--  step, the one its pick sets (Pixels) or the step a 1 px border becomes
--  (Shadow).
-------------------------------------------------------------------------------
local THEME_ORDER = { "clean", "soft", "pixels", "night", "class", "bold" }
local THEME_NAMES = {
    clean = "Clean", soft = "Soft", pixels = "Pixels", night = "Nightfall", class = "Class", bold = "Bold",
}
local BLACK = { 0, 0, 0 }
local LOOKS = {
    clean  = { style = "solid",  size = 1, color = BLACK, radius = 0 },
    soft   = { style = "shadow", size = 1, color = BLACK, radius = 8, texture = "glass" },
    pixels = { style = "pixels", size = 2, color = { 0.57, 0.57, 0.57 }, radius = 0, texture = "pixels-fill" },
    night  = { style = "solid",  size = 1, color = BLACK, winColor = { 0.1, 0.1, 0.1 }, radius = 4,
               texture = "matte", dark = true },
    class  = { style = "solid",  size = 1, color = "class", radius = 0, texture = "glass" },
    bold   = { style = "solid",  size = 3, color = BLACK, radius = 0, texture = "plating" },
}
local HOLD, FADE = 3.4, 0.6      -- seconds a theme shows, seconds of its crossfade
local UF_W, UF_HP, UF_PW = 127, 20, 6
local ICON, ICON_GAP, ICON_ZOOM = 28, 5, 0.08
local ICON_FILES = { "Spell_Holy_HolyBolt", "Spell_Holy_FlashHeal", "Spell_Holy_SearingLight", "Spell_Holy_Heal" }
local CAST_H = 13
local TIP_X = ST_PAD + UF_W + 14
local TIP_W, TIP_H = STAGE_W - TIP_X - ST_PAD, 87
local CAST_SPELL, TIP_SPELL = 19750, 20473
-- The names' row: its top, the gap between names, its side margin, an unlit
-- name's alpha.
local STRIP_Y, STRIP_GAP, STRIP_PAD, STRIP_DIM = -124, 9, 8, 0.32

local function LookRGB(c)
    if c == "class" then return EllesmereUI.GetPlayerClassColor() end
    return c[1], c[2], c[3]
end

local function Border(bdr, look, color)
    local r, g, b = LookRGB(color or look.color)
    EllesmereUI.ApplyBorderStyle(bdr, look.size, r, g, b, 1, look.style)
end

local function BarTexture(key)
    local f = key and EllesmereUI.BAR_TEXTURE_FILES[key]
    return f and (EllesmereUI.MEDIA_PATH .. "textures\\" .. f) or WHITE
end

local function NewBar(parent, w, h, fill)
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

local function BuildScene(stage, font)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local scene = CreateFrame("Frame", nil, stage)
    scene:SetFrameLevel(stage:GetFrameLevel() + 1)
    scene:SetAllPoints(stage)
    local s = { frame = scene, icons = {} }

    -- The unit frame: health with a name and a percentage, power under it.
    s.hp = NewBar(scene, UF_W, UF_HP, 0.82)
    PP.Point(s.hp.bar, "TOPLEFT", scene, "TOPLEFT", ST_PAD, -ST_PAD)
    s.pw = NewBar(scene, UF_W, UF_PW, 0.64)
    PP.Point(s.pw.bar, "TOPLEFT", s.hp.bar, "BOTTOMLEFT", 0, 0)
    local name = Text(s.hp.bdr, font, 11, "OUTLINE")
    name:SetPoint("LEFT", s.hp.bar, "LEFT", 6, 0)
    name:SetText("Ellesmere")
    local pct = Text(s.hp.bdr, font, 11, "OUTLINE")
    pct:SetPoint("RIGHT", s.hp.bar, "RIGHT", -6, 0)
    pct:SetText("82%")

    -- Four action buttons with their keybinds.
    for i, file in ipairs(ICON_FILES) do
        local f = CreateFrame("Frame", nil, scene)
        f:SetFrameLevel(scene:GetFrameLevel() + 1)
        PP.Size(f, ICON, ICON)
        PP.Point(f, "TOPLEFT", s.pw.bar, "BOTTOMLEFT", (i - 1) * (ICON + ICON_GAP), -10)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints(f)
        t:SetTexture("Interface\\Icons\\" .. file)
        t:SetTexCoord(ICON_ZOOM, 1 - ICON_ZOOM, ICON_ZOOM, 1 - ICON_ZOOM)
        local bdr = CreateFrame("Frame", nil, f)
        bdr:SetAllPoints(f)
        bdr:SetFrameLevel(f:GetFrameLevel() + 2)
        local key = Text(bdr, font, 10, "OUTLINE", 1, 1, 1, 0.9)
        key:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
        key:SetText(tostring(i))
        s.icons[i] = { f = f, t = t, bdr = bdr }
    end

    -- The cast bar, as wide as the buttons' row.
    s.cast = NewBar(scene, UF_W, CAST_H, 0.58)
    PP.Point(s.cast.bar, "TOPLEFT", s.icons[1].f, "BOTTOMLEFT", 0, -10)
    local spell = Text(s.cast.bdr, font, 9, "OUTLINE")
    spell:SetPoint("CENTER", s.cast.bar, "CENTER", 0, 0)
    spell:SetText(SpellText(CAST_SPELL, "Flash of Light"))

    -- The tooltip: a title, a short line, then the text as lines of light.
    local tip = CreateFrame("Frame", nil, scene)
    tip:SetFrameLevel(scene:GetFrameLevel() + 1)
    PP.Size(tip, TIP_W, TIP_H)
    PP.Point(tip, "TOPLEFT", scene, "TOPLEFT", TIP_X, -ST_PAD)
    local tbg = tip:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints(tip)
    tbg:SetColorTexture(0.030, 0.026, 0.022, 0.96)
    local tbdr = CreateFrame("Frame", nil, tip)
    tbdr:SetAllPoints(tip)
    tbdr:SetFrameLevel(tip:GetFrameLevel() + 2)
    local tt = Text(tip, font, 11, "OUTLINE", EG.r, EG.g, EG.b, 1)
    tt:SetPoint("TOPLEFT", tip, "TOPLEFT", 8, -8)
    tt:SetWidth(TIP_W - 16)
    tt:SetJustifyH("LEFT")
    tt:SetWordWrap(false)
    tt:SetText(SpellText(TIP_SPELL, "Holy Shock"))
    local LINES = { { 52, 0.65, -26 }, { 86, 0.40, -40 }, { 80, 0.40, -50 }, { 88, 0.40, -60 }, { 50, 0.40, -70 } }
    for _, ln in ipairs(LINES) do
        local tx = tip:CreateTexture(nil, "ARTWORK")
        tx:SetColorTexture(1, 1, 1, ln[2])
        PP.Size(tx, ln[1], 2)
        PP.Point(tx, "TOPLEFT", tip, "TOPLEFT", 8, ln[3])
    end
    s.tip = { frame = tip, bdr = tbdr, textures = { tbg } }
    return s
end

local function PaintBar(piece, look, tex, r, g, b, a, br, bg, bb, ba)
    local bar = piece.bar
    bar:SetStatusBarTexture(tex)
    bar:SetStatusBarColor(r, g, b, a)
    piece.bg:SetColorTexture(br, bg, bb, ba)
    piece.textures[2] = bar:GetStatusBarTexture()
    Border(piece.bdr, look)
    EllesmereUI.RoundCorners(bar, look.radius, { style = look.style,
        border = piece.bdr, roots = NO_ROOTS, textures = piece.textures })
end

local function PaintScene(s, look)
    for i = 1, #s.icons do
        local ic = s.icons[i]
        Border(ic.bdr, look)
        EllesmereUI.PreviewAuraCorners(ic.f, ic.t, nil, ic.bdr, look.radius, look.style, 1)
    end
    local tex = BarTexture(look.texture)
    if look.dark then
        local D = EllesmereUI.DEFAULT_DARK_MODE
        PaintBar(s.hp, look, tex, D.fillR, D.fillG, D.fillB, D.fillA, D.bgR, D.bgG, D.bgB, D.bgA)
    else
        local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
        PaintBar(s.hp, look, tex, cr, cg, cb, 1, 0.035, 0.035, 0.035, 1)
    end
    PaintBar(s.pw, look, tex, 0.25, 0.5, 0.88, 1, 0.03, 0.03, 0.03, 1)
    PaintBar(s.cast, look, tex, 1, 0.7, 0, 1, 0.035, 0.035, 0.035, 1)
    local w = s.tip
    Border(w.bdr, look, look.winColor)
    EllesmereUI.RoundCorners(w.frame, look.radius, { style = look.style,
        border = w.bdr, roots = NO_ROOTS, textures = w.textures })
end

-- The themes' names in a row under the interface, the one showing in the
-- accent color with a line under it. When the row does not fit the stage (a
-- long language), the names share one spot and only the one showing is seen.
local function BuildStrip(stage, font)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local strip = { names = {}, lines = {}, widths = {}, from = 1, to = 1, p = 0 }
    for i, id in ipairs(THEME_ORDER) do
        local fs = Text(stage, font, 10, "")
        fs:SetText(L(THEME_NAMES[id]))
        local ln = stage:CreateTexture(nil, "OVERLAY")
        ln:SetColorTexture(EG.r, EG.g, EG.b, 1)
        PP.Point(ln, "TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
        PP.Point(ln, "TOPRIGHT", fs, "BOTTOMRIGHT", 0, -3)
        PP.Height(ln, 2)
        strip.names[i], strip.lines[i] = fs, ln
    end

    -- from fading out and to fading in, p of the way.
    function strip.Paint(from, to, p)
        strip.from, strip.to, strip.p = from, to, p
        local ER, EGr, EB = EG.r, EG.g, EG.b
        for i, fs in ipairs(strip.names) do
            local w = (i == from and 1 - p or 0) + (i == to and p or 0)
            local a = strip.single and w or (STRIP_DIM + (1 - STRIP_DIM) * w)
            fs:SetTextColor(1 + (ER - 1) * w, 1 + (EGr - 1) * w, 1 + (EB - 1) * w, a)
            strip.lines[i]:SetAlpha(0.9 * w)
        end
    end

    function strip.Layout()
        local total, widths = 0, strip.widths
        for i, fs in ipairs(strip.names) do
            widths[i] = math.ceil(fs:GetStringWidth() or 0)
            total = total + widths[i]
        end
        total = total + STRIP_GAP * (#strip.names - 1)
        strip.single = total > STAGE_W - 2 * STRIP_PAD
        local x = math.floor((STAGE_W - total) / 2)
        for i, fs in ipairs(strip.names) do
            fs:ClearAllPoints()
            if strip.single then
                PP.Point(fs, "TOP", stage, "TOP", 0, STRIP_Y)
            else
                PP.Point(fs, "TOPLEFT", stage, "TOPLEFT", x, STRIP_Y)
                x = x + widths[i] + STRIP_GAP
            end
        end
        strip.Paint(strip.from, strip.to, strip.p)
    end
    return strip
end

local function DrawThemes(stage, font)
    StageFill(stage)
    local a, b = BuildScene(stage, font), BuildScene(stage, font)
    local strip = BuildStrip(stage, font)
    local N = #THEME_ORDER
    local cur, nxt, idx = a, b, 1
    -- The first theme is painted now and again at the first hold, once the
    -- stage is surely shown (a hidden one may not lay out its borders yet).
    local pending, painted = false, false
    PaintScene(a, LOOKS[THEME_ORDER[1]])
    b.frame:SetAlpha(0)
    strip.Paint(1, 1, 0)
    local ag = Loop(stage, {
        -- Hold: the crossfade before it lands, then the next theme is
        -- painted on the hidden copy.
        { HOLD, function()
              if pending then
                  pending = false
                  cur, nxt = nxt, cur
                  idx = idx % N + 1
              end
              if not painted then
                  painted = true
                  PaintScene(cur, LOOKS[THEME_ORDER[idx]])
              end
              cur.frame:SetAlpha(1)
              nxt.frame:SetAlpha(0)
              strip.Paint(idx, idx, 0)
              PaintScene(nxt, LOOKS[THEME_ORDER[idx % N + 1]])
          end },
        { FADE, function() pending = true end, function(p)
              cur.frame:SetAlpha(1 - p)
              nxt.frame:SetAlpha(p)
              strip.Paint(idx, idx % N + 1, p)
          end, "IN_OUT" },
    })
    return ag, strip
end

-------------------------------------------------------------------------------
--  Relaxed Animations stage: three kinds of motion, one at a time, on an 8 s
--  timeline that keeps step with the theme stage's 4 s changes (both start
--  as the popup shows), so nothing here moves during a crossfade there:
--    a dropdown's list unrolls from its top edge (Menus & Popups: a clip
--      grows while the rows stay put);
--    a nameplate's bar glides on a hit and a heal (Bar Fill: the game's own
--      interpolation; the percentage reads the new value at once, as a
--      plate's does);
--    gold counts up on a sale and back down on a purchase (Counting Numbers:
--      its text held still while it counts, as the bags footer's gold is,
--      EllesmereUI.HoldCountText).
-------------------------------------------------------------------------------
local MENU_ROWS = { "Quality", "Item Level", "Name", "Type" }
local DD_W, DD_H, MENU_ROW_H = 118, 22, 16
local MENU_H = #MENU_ROWS * MENU_ROW_H + 4
local MO_Y, MO_COL2 = -20, 148
local NP_W, NP_H = 112, 11
local GOLD_FROM, GOLD_GAIN = 12345, 250
-- The engine's own timings (EllesmereUI_Motion.lua: UNROLL_DUR, COUNT_DUR).
local UNROLL_DUR, COUNT_DUR = 0.20, 0.7

local function DrawMotion(stage, MakeBorder, font)
    StageFill(stage)
    local EG = EllesmereUI.ELLESMERE_GREEN

    -- 1. The dropdown; its list sits under a clip of its own, so the unroll
    -- grows the clip and the words never move.
    StageLabel(stage, font, "Menus & Popups", ST_PAD, MO_Y)
    local dd = CreateFrame("Frame", nil, stage)
    dd:SetFrameLevel(stage:GetFrameLevel() + 2)
    PP.Size(dd, DD_W, DD_H)
    PP.Point(dd, "TOPLEFT", stage, "TOPLEFT", ST_PAD, MO_Y - 16)
    local dbg = dd:CreateTexture(nil, "BACKGROUND")
    dbg:SetAllPoints()
    dbg:SetColorTexture(0.045, 0.042, 0.040, 1)
    MakeBorder(dd, 1, 1, 1, 0.18, PP)
    local dtx = Text(dd, font, 11, "", 1, 1, 1, 0.9)
    PP.Point(dtx, "LEFT", dd, "LEFT", 8, 0)
    dtx:SetText(EllesmereUI.L("Item Level"))
    local caret = dd:CreateTexture(nil, "OVERLAY")
    caret:SetTexture(EllesmereUI.MEDIA_PATH .. "icons/eui-arrow.png")
    PP.Size(caret, 12, 12)
    PP.Point(caret, "RIGHT", dd, "RIGHT", -6, 0)
    caret:SetAlpha(0.6)

    local clip = CreateFrame("Frame", nil, stage)
    clip:SetFrameLevel(stage:GetFrameLevel() + 3)
    clip:SetClipsChildren(true)
    PP.Point(clip, "TOP", dd, "BOTTOM", 0, -2)
    PP.Size(clip, DD_W, MENU_H)
    local menu = CreateFrame("Frame", nil, clip)
    menu:SetFrameLevel(clip:GetFrameLevel() + 1)
    PP.Size(menu, DD_W, MENU_H)
    PP.Point(menu, "TOPLEFT", clip, "TOPLEFT", 0, 0)
    local mbg = menu:CreateTexture(nil, "BACKGROUND")
    mbg:SetAllPoints()
    mbg:SetColorTexture(0.040, 0.038, 0.036, 1)
    MakeBorder(menu, 1, 1, 1, 0.16, PP)
    for i, row in ipairs(MENU_ROWS) do
        local top = -2 - (i - 1) * MENU_ROW_H
        if i == 2 then
            local hl = menu:CreateTexture(nil, "ARTWORK")
            hl:SetColorTexture(EG.r, EG.g, EG.b, 0.16)
            PP.Point(hl, "TOPLEFT", menu, "TOPLEFT", 1, top)
            PP.Size(hl, DD_W - 2, MENU_ROW_H)
        end
        local fs = Text(menu, font, 11, "", 1, 1, 1, i == 2 and 1 or 0.7)
        PP.Point(fs, "LEFT", menu, "TOPLEFT", 8, top - MENU_ROW_H / 2)
        fs:SetText(L(row))
    end
    clip:Hide()

    -- 2. The nameplate.
    StageLabel(stage, font, "Bar Fill", MO_COL2, MO_Y)
    local npName = Text(stage, font, 11, "OUTLINE", 1, 1, 1, 0.9)
    PP.Point(npName, "TOPLEFT", stage, "TOPLEFT", MO_COL2, MO_Y - 16)
    npName:SetText(EllesmereUI.L("Training Dummy"))
    local bar = CreateFrame("StatusBar", nil, stage)
    bar:SetFrameLevel(stage:GetFrameLevel() + 2)
    PP.Size(bar, NP_W, NP_H)
    PP.Point(bar, "TOPLEFT", stage, "TOPLEFT", MO_COL2, MO_Y - 32)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(0.78, 0.18, 0.18, 1)
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(86)
    local bbg = bar:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints()
    bbg:SetColorTexture(0.035, 0.035, 0.035, 1)
    MakeBorder(bar, 0, 0, 0, 1, PP)
    local pct = Text(stage, font, 11, "OUTLINE", 1, 1, 1, 0.9)
    PP.Point(pct, "TOP", bar, "BOTTOM", 0, -5)
    pct:SetText("86%")
    local SBI = Enum and Enum.StatusBarInterpolation
    local ease = SBI and SBI.ExponentialEaseOut
    local function To(v)
        if ease then bar:SetValue(v, ease) else bar:SetValue(v) end
        pct:SetText(v .. "%")
    end

    -- 3. The gold, a tag beside its coin naming each change.
    StageLabel(stage, font, "Counting Numbers", MO_COL2, MO_Y - 72)
    local gold = Text(stage, font, 13, "OUTLINE", 1, 1, 1, 0.9)
    PP.Point(gold, "TOPLEFT", stage, "TOPLEFT", MO_COL2, MO_Y - 88)
    local coin = stage:CreateTexture(nil, "OVERLAY")
    coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    PP.Size(coin, 12, 12)
    PP.Point(coin, "LEFT", gold, "RIGHT", 3, 0)
    local tag = Text(stage, font, 11, "OUTLINE")
    PP.Point(tag, "LEFT", coin, "RIGHT", 6, 0)
    local function Fmt(v) return (BreakUpLargeNumbers or tostring)(v) end
    gold:SetText(Fmt(GOLD_FROM))
    tag:Hide()

    -- One change: the tag at once, the amount counting from where it was.
    local function Change(from, to)
        local gain = to > from
        tag:SetText((gain and "+" or "-") .. Fmt(math.abs(to - from)))
        if gain then tag:SetTextColor(0.3, 0.9, 0.4, 0.9) else tag:SetTextColor(0.95, 0.35, 0.35, 0.9) end
        tag:Show()
        EllesmereUI.HoldCountText(gold, Fmt(to), Fmt(from))
        EllesmereUI.WriteCountText(gold, Fmt(from))
    end
    local function Counting(from, to)
        return function(p)
            EllesmereUI.WriteCountText(gold, Fmt(math.floor(from + (to - from) * p + 0.5)))
        end
    end
    -- The count's end: its last write, then the box back to the text's own.
    local function Land(v)
        gold:SetText(Fmt(v))
        EllesmereUI.ReleaseCountText(gold)
    end

    -- The timeline (the theme stage crossfades at 3.4-4.0 s and 7.4-8.0 s).
    local up = GOLD_FROM + GOLD_GAIN
    return Loop(stage, {
        { 0.6, function() clip:Hide(); Land(GOLD_FROM); tag:Hide() end },
        { UNROLL_DUR, function()
              clip:SetHeight(2)
              menu:SetAlpha(0.35)
              clip:Show()
          end,
          function(p)
              clip:SetHeight(math.floor(2 + (MENU_H - 2) * p + 0.5))
              menu:SetAlpha(math.min(1, 0.35 + 1.3 * p))
          end },
        { 1.4, function()
              PP.Size(clip, DD_W, MENU_H)
              menu:SetAlpha(1)
          end },
        { 0.4, function() clip:Hide() end },
        { 1.8, function() To(42) end },
        { COUNT_DUR, function() Change(GOLD_FROM, up) end, Counting(GOLD_FROM, up) },
        { 0.7, function() Land(up) end },
        { 0.8, function() To(86) end },
        { COUNT_DUR, function() Change(up, GOLD_FROM) end, Counting(up, GOLD_FROM) },
        { 0.7, function() Land(GOLD_FROM) end },
    })
end

-------------------------------------------------------------------------------
--  The popup: built at its first show and kept (a preview call shows the
--  same one again).
-------------------------------------------------------------------------------
local built

local function Build()
    local FONT = EllesmereUI._font or EllesmereUI.EXPRESSWAY
        or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN
    local b = { loops = {} }
    -- Dimmer eats clicks (no close on outside click). Escape = Got It. The
    -- height is set once the text is laid out (b.Layout).
    local Finish
    local dimmer, popup = EllesmereUI.BuildPopupShell("EUIRelease10Intro", {
        w = POPUP_W, h = 560, bump = 1.15,
        onEscape = function() Finish(nil) end,
    })
    b.dimmer = dimmer

    -- Eyebrow (the product name and version: no words to translate)
    local eyebrow = Text(popup, FONT, 13, "", EG.r, EG.g, EG.b, 0.9)
    PP.Point(eyebrow, "TOP", popup, "TOP", 0, -TOP_PAD)
    eyebrow:SetText("ELLESMEREUI 10.0")

    local title = Text(popup, FONT, 26, "")
    PP.Point(title, "TOP", eyebrow, "BOTTOM", 0, -6)
    title:SetText(EllesmereUI.L("Your UI, Restyled and Relaxed"))

    local desc = Text(popup, FONT, 14, "", 1, 1, 1, 0.5)
    desc:SetWidth(POPUP_W - 120)
    desc:SetJustifyH("CENTER")
    desc:SetWordWrap(true)
    PP.Point(desc, "TOP", title, "BOTTOM", 0, -10)
    desc:SetText(EllesmereUI.L("Two new systems that change how the whole suite looks and moves."))

    local cards
    cards = EllesmereUI.BuildStyleCards(popup, -200, {
        defs = {
            { key = "appearance", r = EG.r, g = EG.g, b = EG.b,
              title = "Appearance", tag = "SIX THEMES, ONE CLICK",
              caption = "Every look setting in one place. Pick a theme and the whole suite follows.",
              draw = function(stage, _, _, _, font)
                  local ag, strip = DrawThemes(stage, font)
                  b.loops[#b.loops + 1] = ag
                  b.strip = strip
              end },
            -- No button: the Relaxed list sits in its place (below).
            { key = "relaxed", r = EG.r, g = EG.g, b = EG.b, noButton = true,
              title = "Relaxed Animations", tag = "CALM, OPTIONAL MOTION",
              caption = "Menus unroll, bars glide and numbers count. Off by default: pick the kinds you want below.",
              draw = function(stage, _, MakeBorder, _, font)
                  b.loops[#b.loops + 1] = DrawMotion(stage, MakeBorder, font)
              end },
        },
        buttonText = { appearance = "Browse Themes" },
        cardW = CARD_W, cardH = CARD_H, stageH = STAGE_H,
        badgeSize = 12,
        onPick = function(key)
            if key == "appearance" then Finish(PAGE_THEME) end
        end,
    })
    if not cards then
        dimmer:Hide()
        return nil
    end

    -- The Relaxed list: the Motion tab's Relaxed side mirrored (a kind is
    -- checked while it plays), under a Check All row that turns every kind
    -- on, or off once all are on. Live: the engine saves each pick itself.
    local Motion = EllesmereUI.Motion
    local ddRefresh
    if Motion and EllesmereUI.BuildVisOptsCBDropdown then
        local items = { { key = ALL_KEY, label = "Check All", isAction = true,
            labelFn = function() return Motion.AllOn() and "Uncheck All" or "Check All" end,
            excludeFromSummaryFn = function() return true end } }
        for _, c in ipairs(Motion.CATEGORIES) do
            items[#items + 1] = { key = c.key, label = c.label, tooltip = c.tooltip }
        end
        local relaxedCard = cards.relaxed.card
        local dd
        dd, ddRefresh = EllesmereUI.BuildVisOptsCBDropdown(relaxedCard, CARD_W - 32, relaxedCard:GetFrameLevel() + 2, items,
            function(key) return Motion.IsOn(key) end,
            function(key, checked)
                if key == ALL_KEY then
                    Motion.SetAll(not Motion.AllOn())
                else
                    Motion.SetCategory(key, checked)
                end
                b.PaintRelaxed()
            end,
            nil, #items, nil, nil, nil, { emptyLabel = "Choose Animations" })
        PP.Point(dd, "BOTTOM", relaxedCard, "BOTTOM", 0, 16)
    end

    -- The card is IN USE while any kind of motion plays; the list reads the
    -- engine again (a change made elsewhere since the last show).
    function b.PaintRelaxed()
        cards.relaxed:SetState(Motion and Motion.IsOn() or false)
        if ddRefresh then ddRefresh() end
    end

    -- The release video's link to copy, under the cards (EllesmereUI_VideoGuides.lua:
    -- the URL is read at every show and the link left out while it is empty).
    local videoCap = Text(popup, FONT, 13, "", 1, 1, 1, 0.7)
    videoCap:SetJustifyH("CENTER")
    videoCap:SetText(EllesmereUI.L("Watch everything new in 10.0"))
    local video = EllesmereUI.BuildCopyLink and EllesmereUI.BuildCopyLink(popup, {
        width = 400, badge = true, font = FONT, onEscape = function() Finish(nil) end })
    if video then PP.Point(video.well, "TOP", videoCap, "BOTTOM", 0, -12) end
    function b.PaintVideo()
        local url = EllesmereUI.RELEASE10_VIDEO_URL
        local on = video ~= nil and type(url) == "string" and url ~= ""
        videoCap:SetShown(on)
        if video then
            video.well:SetShown(on); video.hint:SetShown(on); video.badge:SetShown(on)
            if on then video.SetURL(url) end
        end
        b.videoOn = on
    end

    local gotIt = EllesmereUI.MakeActionButton(popup, FONT, EllesmereUI.L("Got It"), 1, 1, 1,
        { w = 200, secondary = true, hoverA = 0.8 })
    gotIt:SetScript("OnClick", function() Finish(nil) end)

    local footnote = Text(popup, FONT, 12, "", 1, 1, 1, 0.35)
    footnote:SetWidth(POPUP_W - 90)
    footnote:SetJustifyH("CENTER")
    footnote:SetWordWrap(true)
    PP.Point(footnote, "TOP", gotIt, "BOTTOM", 0, -12)
    footnote:SetText(EllesmereUI.L("Both are under Appearance in /eui. Animations turn on at once, no reload needed."))

    -- Stamp + close; page = the Appearance tab to open, nil to just close.
    Finish = function(page)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.release10IntroShown = true
        dimmer:Hide()
        ReleaseConflictCheck()
        if not page then return end
        if InCombatLockdown() then
            EllesmereUI.PrintError(EllesmereUI.L("Cannot open options during combat. Appearance is right below Global Settings in /eui."))
            return
        end
        -- Carries the options first-open split, so the page still lands when
        -- the panel builds next frame.
        EllesmereUI:NavigateToElementSettings(APPEARANCE_KEY, page)
    end

    -- Height from the laid-out text: the eyebrow, title and description with
    -- their gaps, room for the IN USE badge above the cards, the cards, then
    -- the button and the footnote. A hidden or never-rendered font string
    -- reports its unwrapped height, so this runs once shown and again a frame
    -- later, when the strings have rendered (as the earlier announcements do).
    local cardList = { cards.appearance.card, cards.relaxed.card }
    local placeOpts = { cardW = CARD_W, cardH = CARD_H }
    function b.Layout()
        local textH = math.ceil(eyebrow:GetStringHeight() or 13) + 6 + math.ceil(title:GetStringHeight() or 26)
            + 10 + math.ceil(desc:GetStringHeight() or 17)
        local cardsTop = TOP_PAD + textH + CARDS_GAP
        EllesmereUI.PlaceStyleCards(popup, -cardsTop, cardList, placeOpts)
        local below = cardsTop + CARD_H + 24
        if b.videoOn then
            videoCap:ClearAllPoints()
            PP.Point(videoCap, "TOP", popup, "TOP", 0, -(below + 4))
            below = below + 4 + math.ceil(videoCap:GetStringHeight() or 13) + 12 + video.height + 22
        end
        gotIt:ClearAllPoints()
        PP.Point(gotIt, "TOP", popup, "TOP", 0, -below)
        local h = below + 38 + 12 + math.ceil(footnote:GetStringHeight() or 12) + 20
        PP.Size(popup, POPUP_W, h)
        EllesmereUI.ClampPopupToScreen(popup, POPUP_W, h)
        if b.strip then b.strip.Layout() end
    end

    -- Started by the show (the stages were already shown when their loops
    -- were made, so no OnShow started them); Play on a playing group does
    -- nothing.
    function b.Play()
        for i = 1, #b.loops do b.loops[i]:Play() end
    end
    return b
end

-- The first show waits for combat to end (loading an addon is refused in
-- combat), on a frame of its own registered only while it waits.
local combatWait

local function ShowRelease10Popup()
    if not (PP and EllesmereUI.ELLESMERE_GREEN and EllesmereUI.BuildStyleCards and EllesmereUI.MakeBorder) then
        ReleaseConflictCheck()
        return
    end
    if not built then
        if InCombatLockdown() then
            if not combatWait then
                combatWait = CreateFrame("Frame")
                combatWait:SetScript("OnEvent", function(self)
                    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                    ShowRelease10Popup()
                end)
            end
            combatWait:RegisterEvent("PLAYER_REGEN_ENABLED")
            return
        end
        -- The Relaxed list is an options widget: load the options surface
        -- (the work a first /eui does). Without it the card shows no list.
        EllesmereUI:EnsureLoaded()
        built = Build()
        if not built then
            ReleaseConflictCheck()
            return
        end
    end
    built.PaintRelaxed()
    built.PaintVideo()
    built.dimmer:Show()
    built.Layout()
    built.Play()
    C_Timer.After(0, function()
        if built.dimmer:IsShown() then built.Layout() end
    end)
end

EllesmereUI.ShowRelease10IntroPopup = ShowRelease10Popup

-------------------------------------------------------------------------------
--  Trigger: existing users only, once, at login
--
--  Decision is captured at the parent ADDON_LOADED, while EllesmereUIDB still
--  holds only the previous session's data:
--    "show" -> existing/upgrade user (a profile already carries addon data)
--    "new"  -> fresh install (nil DB, or DB with no prior addon data, or the
--              session the style picker itself is due); stamp at login so it
--              never fires later
--    "done" -> already shown before
-------------------------------------------------------------------------------
local _decision

local function ComputeDecision()
    -- 12.2 UNTAGGED [C_DamageMeter amounts]: on the 12.2 PTR the one-time PTR warning (the head of
    -- EllesmereUI._RunConflictCheck) is the login popup instead: this announcement never shows
    -- there and nothing is stamped, so the conflict check is not held. Delete with that warning.
    if EllesmereUI.IS_122 == true then return "ptr" end
    -- Retired on both clients by the Simple Loot Council announcement (EllesmereUI_SLCPopup.lua,
    -- 10.2): only the newest announcement stays live.
    do return "done" end
    -- A session the first-install picker owns is a fresh install whatever the
    -- profile store holds (the picker's loader runs first and seeds data).
    if EllesmereUI._firstInstallPending then return "new" end
    if not EllesmereUIDB then
        -- No SavedVariables at all -> brand-new first session.
        return "new"
    end
    if EllesmereUIDB.release10IntroShown then
        return "done"
    end
    -- The style picker is due this login (the session after the module
    -- picker): still a fresh install.
    if EllesmereUIDB.styleChoicePending then
        EllesmereUIDB.release10IntroShown = true
        return "new"
    end
    local profiles = EllesmereUIDB.profiles
    if type(profiles) == "table" then
        for _, prof in pairs(profiles) do
            if type(prof) == "table" and type(prof.addons) == "table" and next(prof.addons) then
                -- Data from a previous session = existing/upgrade user.
                return "show"
            end
        end
    end
    -- DB exists but carries no prior addon data -> treat as fresh, stamp now.
    EllesmereUIDB.release10IntroShown = true
    return "new"
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName ~= "EllesmereUI" then return end
        self:UnregisterEvent("ADDON_LOADED")
        _decision = ComputeDecision()
        if _decision == "show" then
            -- Hold the auto conflict check until our popup is dismissed.
            EllesmereUI._release10IntroPending = true
        end
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if _decision == "new" or EllesmereUI._firstInstallPending then
            -- Stamp brand-new users so the popup never fires in a later
            -- session. The picker's pending flag is the authority on "fresh",
            -- so a decision reached ahead of it still stands down here.
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB.release10IntroShown = true
            if EllesmereUI._release10IntroPending then ReleaseConflictCheck() end
            return
        end
        if _decision ~= "show" then return end
        local function TryShow()
            if EllesmereUIDB and EllesmereUIDB.release10IntroShown then
                ReleaseConflictCheck()
                return
            end
            -- Defer behind any older login announcement still pending or open
            -- (all retired today; the chain holds again if one is revived).
            if EllesmereUI._launchVideoIntroPending or EllesmereUI._kickTrackerIntroPending then
                C_Timer.After(0.4, TryShow)
                return
            end
            ShowRelease10Popup()
        end
        -- Shown once the loading screen is down: text built behind it is never
        -- laid out, so its lines would measure unwrapped. The 8 s fallback
        -- covers a client that never reports it.
        local function Go()
            if self._go == nil then return end
            self._go = nil
            self:UnregisterEvent("LOADING_SCREEN_DISABLED")
            C_Timer.After(0.5, TryShow)
        end
        self._go = Go
        self:RegisterEvent("LOADING_SCREEN_DISABLED")
        C_Timer.After(8, Go)
    elseif event == "LOADING_SCREEN_DISABLED" then
        if self._go then self._go() end
    end
end)

-------------------------------------------------------------------------------
--  Reset command: clears the one-time stamp so the announcement fires again
--  on the next /reload (testing aid, same as the earlier intro popups).
-------------------------------------------------------------------------------
SLASH_EUIRELEASE10INTRO1 = "/eui10intro"
SlashCmdList["EUIRELEASE10INTRO"] = function()
    if EllesmereUIDB then EllesmereUIDB.release10IntroShown = nil end
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. EllesmereUI.L("EllesmereUI:|r 10.0 announcement reset. It fires on your next /reload."))
end
