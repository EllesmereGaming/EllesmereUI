if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SetupWizard_Windows.lua
--
--  The setup wizard's last step, Pick your window skinning (order 6; the
--  wizard core is EllesmereUI_SetupWizard.lua). Two cards on the style cards'
--  shell (EllesmereUI.BuildStyleCards): EllesmereUI windows or Blizzard's own.
--  Each card shows the same Character window, drawn once in its skin with the
--  same measures, so only the skin tells them apart: the EllesmereUI shell
--  (the window engine's backdrop, top bar, border atlas, close glyph, flat
--  tabs with the accent underline) against Blizzard's own frame (its nine
--  slice art, portrait, red close button, inset and bottom tabs, each piece
--  validated and drawn as the client ships it, so WoW Forever shows its own).
--
--  The pick lives in the wizard's state (state.windows) until Finish; the
--  side that fits the picked style is preselected and follows the Style step
--  until a card here is clicked (EllesmereUI or WoW Forever skin their
--  windows, Blizzard Style and Classic WoW UI keep Blizzard's). Shown only
--  while Blizzard Skins+ is loaded and kept on the Modules step, and never for
--  a new profile (state.newProfile): the window choices are the account's, one
--  set per look, and the style's apply brings the picked look's. Finish runs
--  the apply after the style's (which swaps the window skins to the new
--  look): Blizzard Skins+' EllesmereUI.SetAllBlizzWindowSkins sets every card
--  at once. Frames are built once, at the step's first show; nothing is
--  registered, hooked or animated.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local EUI_HOST_ADDON = ...
if type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil then return end
local W = EllesmereUI._SetupWizard
if not W then return end

local BS_FOLDER = "EllesmereUIBlizzardSkin"
local IS_FOREVER = EllesmereUI.IS_FOREVER == true

-- Card measures in panel units (the step area is ctx.W x ctx.H). The card is
-- its stage plus CARD_EXTRA_H (title, tag, caption, button); its IN USE
-- badge sits above it, inside CARDS_TOP; the footnote under the row.
local CARD_W_MAX, STAGE_H_MAX, STAGE_H_MIN = 400, 248, 150
local CARD_GAP, SIDE_PAD = 16, 20
local CARD_EXTRA_H = 180
local CARDS_TOP = 28
local FOOT_H, FOOT_PAD = 48, 8

-- The side that fits a whole-UI style: the EllesmereUI and WoW Forever looks
-- skin their windows, Blizzard Style and Classic WoW UI keep Blizzard's.
local function NaturalSide(style)
    if style == "blizzard" or style == "classic" then return "blizzard" end
    return "eui"
end

-- True once a card was clicked this run: from then on the pick no longer
-- follows the Style step. Reset by init (each run of the wizard).
local picked = false

local function AtlasOK(name)
    return name and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) and true or false
end

-- A one-line text that must stay inside maxW: its face kept, its size cut
-- (down to minSize) for a long translation, then held to the width.
local function FitLine(fs, size, minSize, maxW)
    if not fs then return end
    local face, _, flags = fs:GetFont()
    if not face then return end
    fs:SetFont(face, size, flags or "")
    local w = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth()
    if w and w > maxW then
        fs:SetFont(face, math.max(minSize, math.floor(size * maxW / w)), flags or "")
    end
    fs:SetWidth(maxW)
    fs:SetWordWrap(false)
end

-------------------------------------------------------------------------------
--  The window art. One Character window per card, WIN_W x WIN_H in its own
--  units, scaled to fit the card's stage; both cards share every measure.
-------------------------------------------------------------------------------
local WIN_W, WIN_H = 340, 214
-- Blizzard's art beyond the window's box: the portrait corner (left), the
-- right corners, the top corners, and the bottom tabs hanging below.
local OV_L, OV_R, OV_T, OV_B = 13, 4, 16, 34
local ART_W, ART_H = WIN_W + OV_L + OV_R, WIN_H + OV_T + OV_B
local ART_PAD_X, ART_PAD_Y = 24, 20
local HEAD_Y = -37                    -- the level and class line under the title bar
local LIST_TOP, LIST_PAD = -62, 8     -- the item list: below the portrait, 8 in from the sides and bottom
local ROW_H, ROW_GAP, ROW_PAD = 42, 3, 4
local ICON = 34
local TAB_W = 96
local TAB_GAP = { eui = 3, blizzard = 8 }   -- Blizzard's tab caps reach past the tab
local SELECTED_ROW = 2
local ICON_PATH = "Interface\\Icons\\"
-- Three equipped items, each name in its quality color; widths of the name,
-- the line under it and the value on the right.
local ROWS = {
    { icon = "INV_Helmet_03", r = 0.64, g = 0.21, b = 0.93, name = 128, sub = 70, val = 26 },
    { icon = "INV_Sword_04",  r = 0.00, g = 0.44, b = 0.87, name = 104, sub = 88, val = 26 },
    { icon = "INV_Shield_06", r = 0.12, g = 1.00, b = 0.00, name = 142, sub = 60, val = 22 },
}
local ILVL_R, ILVL_G, ILVL_B = 0.70, 0.50, 1.00
-- The window engine's tab block (EUI_BlizzardSkin_WindowEngine.lua).
local TAB_BG_R, TAB_BG_G, TAB_BG_B = 0.068, 0.056, 0.052
local GOLD_R, GOLD_G, GOLD_B = 1, 0.82, 0
local STOCK_EDGE_R, STOCK_EDGE_G, STOCK_EDGE_B = 0x6b / 255, 0x55 / 255, 0x30 / 255

local function Tex(parent, layer, sub, r, g, b, a)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    if r then t:SetColorTexture(r, g, b, a) end
    return t
end

-- A text-free line (the mocks' stand-in for a line of text).
local function Line(parent, point, rel, relPoint, x, y, w, h, r, g, b, a)
    local t = Tex(parent, "ARTWORK", 1, r, g, b, a)
    t:SetSize(w, h)
    t:SetPoint(point, rel, relPoint, x, y)
    return t
end

-- Blizzard's own nine slice layout on a frame of ours (the util creates the
-- pieces as textures on that frame). false when the client lacks the layout.
local function NineSlice(frame, layoutName)
    local util = NineSliceUtil
    if not (util and util.GetLayout and util.ApplyLayoutByName and util.GetLayout(layoutName)) then return false end
    return (pcall(util.ApplyLayoutByName, frame, layoutName))
end

-- The game's own tab names (its translations), as the Character window's tabs.
local function TabLabels()
    local L = EllesmereUI.L
    local third
    if IS_FOREVER then third = _G.SKILLS or L("Skills") else third = _G.CURRENCY or L("Currency") end
    return {
        _G.CHARACTER or L("Character"),
        _G.REPUTATION or L("Reputation"),
        third,
    }
end

local function ClassRGB()
    return EllesmereUI.GetPlayerClassColor()
end

-- The rows of equipped items, the same on both windows; skin paints them.
local function DrawList(win, skin, teal)
    local list = CreateFrame("Frame", nil, win)
    list:SetFrameLevel(win:GetFrameLevel() + 1)
    list:SetPoint("TOPLEFT", win, "TOPLEFT", LIST_PAD, LIST_TOP)
    list:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -LIST_PAD, LIST_PAD)
    local stock = skin == "blizzard"
    if stock then
        -- Blizzard's inset: its marble fill under its own nine slice.
        local bg = Tex(list, "BACKGROUND", -5)
        bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Marble", "REPEAT", "REPEAT")
        bg:SetHorizTile(true)
        bg:SetVertTile(true)
        bg:SetAllPoints(list)
        local inset = CreateFrame("Frame", nil, list)
        inset:SetAllPoints(list)
        inset:SetFrameLevel(list:GetFrameLevel())
        if not NineSlice(inset, "InsetFrameTemplate") then
            EllesmereUI.MakeBorder(inset, 0, 0, 0, 0.6, EllesmereUI.PanelPP)
        end
    end
    -- Blizzard's rounded icon frame needs its mask (an unmasked icon pokes
    -- out of its corners); without both the icon is square with an edge.
    local roundOK = stock and AtlasOK("UI-HUD-ActionBar-IconFrame") and AtlasOK("UI-HUD-ActionBar-IconFrame-Mask")
    for i, row in ipairs(ROWS) do
        local y = -ROW_PAD - (i - 1) * (ROW_H + ROW_GAP)
        local selected = (i == SELECTED_ROW)
        local rowF = CreateFrame("Frame", nil, list)
        rowF:SetFrameLevel(list:GetFrameLevel() + 1)
        rowF:SetPoint("TOPLEFT", list, "TOPLEFT", ROW_PAD, y)
        rowF:SetPoint("TOPRIGHT", list, "TOPRIGHT", -ROW_PAD, y)
        rowF:SetHeight(ROW_H)
        if not stock then
            -- The window engine's list row: a faint block, the selected one
            -- washed in the accent with the accent bar on its left edge.
            local rb = Tex(rowF, "BACKGROUND", 1)
            rb:SetAllPoints(rowF)
            if selected then
                rb:SetColorTexture(teal.r, teal.g, teal.b, 0.12)
                local bar = Tex(rowF, "ARTWORK", 2, teal.r, teal.g, teal.b, 0.95)
                bar:SetPoint("TOPLEFT", rowF, "TOPLEFT", 0, 0)
                bar:SetPoint("BOTTOMLEFT", rowF, "BOTTOMLEFT", 0, 0)
                bar:SetWidth(2)
            else
                rb:SetColorTexture(1, 1, 1, 0.03)
            end
        elseif selected then
            local hl = Tex(rowF, "BACKGROUND", 1, GOLD_R, GOLD_G, GOLD_B, 0.12)
            hl:SetAllPoints(rowF)
        end

        local icon = Tex(rowF, "ARTWORK", 0)
        icon:SetSize(ICON, ICON)
        icon:SetPoint("LEFT", rowF, "LEFT", 4, 0)
        local under = Tex(rowF, "BACKGROUND", 2, 0, 0, 0, 1)
        icon:SetTexture(ICON_PATH .. row.icon)
        if roundOK then
            -- Blizzard's rounded icon frame over the masked icon and its
            -- backing (the action button's 46 x 45 frame on a 45 icon).
            under:SetAllPoints(icon)
            local mask = rowF:CreateMaskTexture()
            mask:SetAtlas("UI-HUD-ActionBar-IconFrame-Mask")
            mask:SetAllPoints(icon)
            icon:AddMaskTexture(mask)
            under:AddMaskTexture(mask)
            local fr = Tex(rowF, "OVERLAY", 0)
            fr:SetAtlas("UI-HUD-ActionBar-IconFrame")
            fr:SetSize(ICON * 46 / 45, ICON)
            fr:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, 0)
        elseif stock then
            under:SetAllPoints(icon)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            local edge = CreateFrame("Frame", nil, rowF)
            edge:SetAllPoints(icon)
            edge:SetFrameLevel(rowF:GetFrameLevel() + 1)
            EllesmereUI.MakeBorder(edge, STOCK_EDGE_R, STOCK_EDGE_G, STOCK_EDGE_B, 1, EllesmereUI.PanelPP)
        else
            -- The window engine's square icon: cropped, on a 1 unit black edge.
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            under:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
            under:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        end

        local tx = 4 + ICON + 10
        Line(rowF, "TOPLEFT", rowF, "TOPLEFT", tx, -11, row.name, 7, row.r, row.g, row.b, stock and 0.95 or 0.9)
        if stock then
            Line(rowF, "TOPLEFT", rowF, "TOPLEFT", tx, -25, row.sub, 5, 1, 1, 1, 0.8)
            Line(rowF, "RIGHT", rowF, "RIGHT", -10, 0, row.val, 7, 1, 1, 1, 0.9)
        else
            Line(rowF, "TOPLEFT", rowF, "TOPLEFT", tx, -25, row.sub, 5, 1, 1, 1, selected and 0.55 or 0.4)
            Line(rowF, "RIGHT", rowF, "RIGHT", -10, 0, row.val, 7, 1, 1, 1, 0.6)
        end
    end
end

-- Three tabs hanging below the window, the first selected.
local function DrawTabs(win, skin, teal, font)
    local labels = TabLabels()
    local stock = skin == "blizzard"
    local gap = TAB_GAP[skin]
    local prev
    for i = 1, #labels do
        local sel = (i == 1)
        local tab = CreateFrame("Frame", nil, win)
        -- Under the window's own art, as Blizzard's bottom tabs sit.
        tab:SetFrameLevel(win:GetFrameLevel())
        if prev then
            tab:SetPoint("TOPLEFT", prev, "TOPRIGHT", gap, 0)
        elseif stock then
            tab:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 11, 2)
        else
            tab:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 11, -1)
        end
        local label = tab:CreateFontString(nil, "OVERLAY")
        if stock then
            tab:SetSize(TAB_W, 32)
            local pre = sel and "uiframe-activetab-" or "uiframe-tab-"
            if AtlasOK(pre .. "left") and AtlasOK(pre .. "right") and AtlasOK("_" .. pre .. "center") then
                local l = Tex(tab, "BACKGROUND", 0)
                l:SetAtlas(pre .. "left", true)
                l:SetPoint("TOPLEFT", tab, "TOPLEFT", sel and -1 or -3, 0)
                local r = Tex(tab, "BACKGROUND", 0)
                r:SetAtlas(pre .. "right", true)
                r:SetPoint("TOPRIGHT", tab, "TOPRIGHT", sel and 8 or 7, 0)
                local m = Tex(tab, "BACKGROUND", 0)
                m:SetHorizTile(true)
                m:SetAtlas("_" .. pre .. "center", true)
                m:SetPoint("TOPLEFT", l, "TOPRIGHT", 0, 0)
                m:SetPoint("TOPRIGHT", r, "TOPLEFT", 0, 0)
            else
                local fill = Tex(tab, "BACKGROUND", 0, 0.12, 0.09, 0.05, 1)
                fill:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, -4)
                fill:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 4)
            end
            local fo = sel and _G.GameFontHighlightSmall or _G.GameFontNormalSmall
            if fo then
                label:SetFontObject(fo)
            else
                label:SetFont(STANDARD_TEXT_FONT or font, 10, "")
                if sel then label:SetTextColor(1, 1, 1, 1) else label:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 1) end
            end
            label:SetPoint("CENTER", tab, "CENTER", 0, 2)
        else
            -- The window engine's tab: a flat block, its label at half
            -- strength, the selected one full with the accent underline.
            tab:SetSize(TAB_W, 26)
            local bg = Tex(tab, "BACKGROUND", 0, TAB_BG_R, TAB_BG_G, TAB_BG_B, 1)
            bg:SetAllPoints(tab)
            if sel then
                local wash = Tex(tab, "ARTWORK", -6, 1, 1, 1, 0.02)
                wash:SetAllPoints(tab)
                wash:SetBlendMode("ADD")
                local under = Tex(tab, "OVERLAY", 6, teal.r, teal.g, teal.b, 1)
                under:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
                under:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
                under:SetHeight(2)
            end
            label:SetFont(font, 11, "")
            label:SetTextColor(1, 1, 1, sel and 1 or 0.5)
            label:SetPoint("CENTER", tab, "CENTER", 0, 0)
        end
        label:SetWidth(TAB_W - 14)
        label:SetWordWrap(false)
        label:SetText(labels[i])
        prev = tab
    end
end

-- The level and class line under the title bar, and the item level on the right.
local function DrawHeader(win, skin, x)
    local cr, cg, cb = ClassRGB()
    local a = (skin == "blizzard") and 0.85 or 0.55
    local lvl = Line(win, "TOPLEFT", win, "TOPLEFT", x, HEAD_Y, 52, 6, 1, 1, 1, a)
    Line(win, "LEFT", lvl, "RIGHT", 6, 0, 58, 6, cr, cg, cb, 0.9)
    Line(win, "TOPRIGHT", win, "TOPRIGHT", -14, HEAD_Y, 36, 6, ILVL_R, ILVL_G, ILVL_B, 0.9)
end

local function TitleText(parent, skin, font)
    local L = EllesmereUI.L
    local fs = parent:CreateFontString(nil, "OVERLAY")
    if skin == "blizzard" and _G.GameFontNormal then
        fs:SetFontObject(_G.GameFontNormal)
    elseif skin == "blizzard" then
        fs:SetFont(STANDARD_TEXT_FONT or font, 12, "")
        fs:SetTextColor(GOLD_R, GOLD_G, GOLD_B, 1)
    else
        fs:SetFont(font, 13, "")
        fs:SetTextColor(1, 1, 1, 0.95)
    end
    fs:SetWordWrap(false)
    fs:SetText(_G.CHARACTER or L("Character"))
    return fs
end

-- The EllesmereUI window: the window engine's shell (WSkin.Shell) in
-- miniature -- its backdrop texture under the dark wash, the black top bar,
-- the border atlas over everything, the close glyph -- with the list rows,
-- square icons and flat tabs it gives the window's content.
local function DrawEUIWindow(win, teal, font)
    local bg = Tex(win, "BACKGROUND", -8)
    bg:SetTexture(EllesmereUI.MEDIA_PATH .. "modern_blizz.png")
    bg:SetAllPoints(win)
    local wash = Tex(win, "BACKGROUND", -7, 0, 0, 0, 0.62)
    wash:SetAllPoints(win)
    local top = Tex(win, "BACKGROUND", -5, 0, 0, 0, 0.5)
    top:SetPoint("TOPLEFT", win, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", win, "TOPRIGHT", 0, 0)
    top:SetHeight(25)

    local over = CreateFrame("Frame", nil, win)
    over:SetAllPoints(win)
    over:SetFrameLevel(win:GetFrameLevel() + 6)
    if AtlasOK("AdventureMap_TopBorder") then
        local edge = Tex(over, "OVERLAY", 7)
        edge:SetAtlas("AdventureMap_TopBorder")
        edge:SetAllPoints(over)
    else
        EllesmereUI.MakeBorder(over, 0.2, 0.2, 0.2, 1, EllesmereUI.PanelPP)
    end
    if AtlasOK("uitools-icon-close") then
        local x = Tex(over, "OVERLAY", 6)
        x:SetAtlas("uitools-icon-close")
        x:SetSize(14, 14)
        x:SetPoint("CENTER", over, "TOPRIGHT", -13, -12.5)
        x:SetVertexColor(1, 1, 1, 0.75)
    end
    local title = TitleText(over, "eui", font)
    title:SetWidth(WIN_W - 80)
    title:SetPoint("CENTER", over, "TOP", 0, -12.5)

    DrawHeader(win, "eui", 14)
    DrawList(win, "eui", teal)
    DrawTabs(win, "eui", teal, font)
end

-- Blizzard's own window: the portrait frame's nine slice art (the client's
-- own, so WoW Forever draws its own), the rock fill and title streaks, the
-- player's portrait in its ring, the red close button, the inset list and
-- the bottom tabs. A missing piece falls back to a plain stand-in.
local function DrawBlizzWindow(win, teal, font)
    local back = Tex(win, "BACKGROUND", -8, 0.06, 0.05, 0.04, 1)
    back:SetPoint("TOPLEFT", win, "TOPLEFT", 4, -4)
    back:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -4, 4)
    local rock = Tex(win, "BACKGROUND", -6)
    rock:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
    rock:SetHorizTile(true)
    rock:SetVertTile(true)
    rock:SetPoint("TOPLEFT", win, "TOPLEFT", 2, -21)
    rock:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -2, 2)
    local STREAKS = "_UI-Frame-TopTileStreaks"
    if AtlasOK(STREAKS) then
        local st = Tex(win, "BORDER", 0)
        st:SetHorizTile(true)
        st:SetAtlas(STREAKS, true)
        st:SetPoint("TOPLEFT", win, "TOPLEFT", 6, -21)
        st:SetPoint("TOPRIGHT", win, "TOPRIGHT", -2, -21)
    end

    local edge = CreateFrame("Frame", nil, win)
    edge:SetAllPoints(win)
    edge:SetFrameLevel(win:GetFrameLevel() + 3)
    if not NineSlice(edge, "PortraitFrameTemplate") then
        EllesmereUI.MakeBorder(edge, STOCK_EDGE_R, STOCK_EDGE_G, STOCK_EDGE_B, 1, EllesmereUI.PanelPP)
    end

    -- Above the nine slice, as Blizzard's portrait container and title sit.
    local top = CreateFrame("Frame", nil, win)
    top:SetAllPoints(win)
    top:SetFrameLevel(win:GetFrameLevel() + 5)
    local portrait = Tex(top, "OVERLAY", 0)
    portrait:SetSize(62, 62)
    portrait:SetPoint("TOPLEFT", win, "TOPLEFT", -5, 7)
    if not (SetPortraitTexture and pcall(SetPortraitTexture, portrait, "player")) then
        portrait:SetColorTexture(0.1, 0.08, 0.05, 1)
    end
    local mask = top:CreateMaskTexture()
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetPoint("TOPLEFT", portrait, "TOPLEFT", 2, 0)
    mask:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -2, 4)
    portrait:AddMaskTexture(mask)
    if AtlasOK("RedButton-Exit") then
        local close = Tex(top, "OVERLAY", 1)
        close:SetAtlas("RedButton-Exit")
        close:SetSize(24, 24)
        close:SetPoint("TOPRIGHT", win, "TOPRIGHT", 1, 0)
    end
    local title = TitleText(top, "blizzard", font)
    title:SetPoint("TOPLEFT", win, "TOPLEFT", 58, -6)
    title:SetPoint("TOPRIGHT", win, "TOPRIGHT", -24, -6)

    DrawHeader(win, "blizzard", 66)
    DrawList(win, "blizzard", teal)
    DrawTabs(win, "blizzard", teal, font)
end

-- The window centered in its stage at the largest scale that keeps the
-- whole art box (overhangs included) inside the stage's padding.
local function DrawWindowArt(stage, skin, stageW, stageH, teal, font)
    local s = math.min((stageW - 2 * ART_PAD_X) / ART_W, (stageH - 2 * ART_PAD_Y) / ART_H)
    if stage.SetClipsChildren then stage:SetClipsChildren(true) end
    local win = CreateFrame("Frame", nil, stage)
    win:SetFrameLevel(stage:GetFrameLevel() + 1)
    win:SetScale(s)
    win:SetSize(WIN_W, WIN_H)
    -- Offsets in the window's own units: the art box's center on the stage's.
    win:SetPoint("CENTER", stage, "CENTER", (OV_L - OV_R) / 2, (OV_B - OV_T) / 2)
    if skin == "blizzard" then
        DrawBlizzWindow(win, teal, font)
    else
        DrawEUIWindow(win, teal, font)
    end
    return win, s
end

-------------------------------------------------------------------------------
--  The step
-------------------------------------------------------------------------------
local function Available(state)
    if state and state.newProfile then return false end
    if not EllesmereUI.SetAllBlizzWindowSkins then return false end
    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(BS_FOLDER)) then return false end
    return not (state and state.modules and state.modules[BS_FOLDER] == false)
end

W.Register({
    key = "windows",
    order = 6,
    title = "Pick your window skinning",
    subtitle = "How the game's own windows look: your character sheet, talents, map, vendors and the rest.",
    available = Available,
    init = function(state)
        picked = false
        state.windows = NaturalSide(state.style)
    end,
    build = function(host, state, ctx)
        if not EllesmereUI.BuildStyleCards then return nil end
        local PP = (ctx and ctx.PP) or EllesmereUI.PanelPP
        local font = (ctx and ctx.font) or EllesmereUI.EXPRESSWAY
        local areaW, areaH = (ctx and ctx.W) or 880, (ctx and ctx.H) or 520
        local cardW = math.min(CARD_W_MAX, math.floor((areaW - CARD_GAP - 2 * SIDE_PAD) / 2))
        local stageH = math.max(STAGE_H_MIN, math.min(STAGE_H_MAX, areaH - CARDS_TOP - CARD_EXTRA_H - FOOT_H))
        -- BuildStyleCards' stage is its card less 26 units (13 a side).
        local stageW = cardW - 26
        local teal = EllesmereUI.THEME_PRESETS and EllesmereUI.THEME_PRESETS["EllesmereUI"]
            or EllesmereUI.ELLESMERE_GREEN
        local handles
        local function Repaint()
            if not handles then return end
            for key, h in pairs(handles) do
                h:SetState(state.windows == key, true)
            end
        end
        handles = EllesmereUI.BuildStyleCards(host, -CARDS_TOP, {
            defs = {
                { key = "eui", r = teal.r, g = teal.g, b = teal.b,
                  title = "EllesmereUI Windows", tag = "MODERN DARK THEME",
                  caption = "Every Blizzard window, from your character sheet to the vendor, in EllesmereUI's dark, flat look.",
                  draw = function(stage) DrawWindowArt(stage, "eui", stageW, stageH, teal, font) end },
                { key = "blizzard", r = GOLD_R, g = GOLD_G, b = GOLD_B,
                  title = "Blizzard's Own Windows", tag = "BLIZZARD ART",
                  caption = "Every window keeps Blizzard's own frames and art. The character sheet keeps EllesmereUI's extra details.",
                  draw = function(stage) DrawWindowArt(stage, "blizzard", stageW, stageH, teal, font) end },
            },
            buttonText = { eui = "Use EllesmereUI Windows", blizzard = "Use Blizzard's Windows" },
            -- The picked card wears the accent, the other light gray (as the
            -- Motion and Theme steps' cards).
            stateColors = true,
            cardW = cardW, cardH = stageH + CARD_EXTRA_H, stageH = stageH,
            -- DEFAULT over the side the Style step suggests; a click picks
            -- (and moves on, unless this is the last step).
            badgeSize = 13, badgeText = "DEFAULT",
            badgeKey = function() return NaturalSide(state.style) end,
            onPick = function(key)
                picked = true
                state.windows = key
                Repaint()
                if ctx and ctx.Changed then ctx.Changed() end
                if ctx and ctx.Advance then ctx.Advance() end
            end,
        })
        if not handles then return nil end
        -- A long translation of a card's title or tag shrinks to the card.
        for _, h in pairs(handles) do
            FitLine(h.title, 17, 12, cardW - 28)
            FitLine(h.tag, 11, 8, cardW - 28)
        end

        local foot = host:CreateFontString(nil, "OVERLAY")
        W.NoteStyle(foot, font)
        foot:SetWidth(areaW - 80)
        foot:SetWordWrap(true)
        if foot.SetMaxLines then foot:SetMaxLines(2) end
        PP.Point(foot, "BOTTOM", host, "BOTTOM", 0, FOOT_PAD)
        foot:SetText(EllesmereUI.L("Each window can still be set on its own later under Blizzard Skins+ > Window Skins."))

        Repaint()
        return {
            -- Until a card is clicked the pick follows the Style step.
            onShow = function()
                if not picked then state.windows = NaturalSide(state.style) end
                Repaint()
            end,
            refresh = Repaint,
        }
    end,
    apply = function(state)
        local setAll = EllesmereUI.SetAllBlizzWindowSkins
        if not setAll then return end
        local side = state.windows
        if not picked or (side ~= "eui" and side ~= "blizzard") then side = NaturalSide(state.style) end
        setAll(side == "eui")
    end,
})
