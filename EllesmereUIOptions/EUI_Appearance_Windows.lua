if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Windows.lua -- Appearance > Windows. It registers nothing:
--  the Appearance module (EUI_Appearance_Options.lua) dispatches its builder.
--  The look engine (EUI_Appearance_Looks.lua, EllesmereUI._Looks) draws the
--  style banner, the WINDOW LOOK rows with their note and the Per module
--  line; this page orders them, owns its preview (Looks.RegisterPreview, the
--  kit in EUI_Appearance_Icons.lua) and puts the Chat and Minimap texture
--  cards (EUI_Textures_Options.lua) and the square-by-design note inside the
--  Per module line. Contract: .tools/appearance-tab/STAGE2_CONTRACT.md.
-------------------------------------------------------------------------------
local TAB = "windows"
local Looks = EllesmereUI._Looks
local PK = Looks.PreviewKit

-- Options page pool (EllesmereUI_FramePool.lua). The preview host is a plain
-- frame of the engine's, so the samples made on it are plain frames, made
-- once a session.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The Textures cards this tab shows (the bar texture cards are on Bars).
local WINDOW_TEXTURE_CARDS = {
    EllesmereUIChat    = true,
    EllesmereUIMinimap = true,
}

-------------------------------------------------------------------------------
--  The Windows preview: a tooltip, a popup, a skinned window, a chat window
--  and the quest tracker. Each window: a background with a border frame,
--  rounded as the modules round their windows, and a few lines of text. The
--  Blizzard Skins+ samples find their adapter by its id (tooltip, popup,
--  skin).
-------------------------------------------------------------------------------
local WIN_CTLS = { "radius", "borderStyle", "borderSize", "borderColor" }
local pvWin = { groups = {} }
local NO_ROOTS = {}
local BG_R, BG_G, BG_B, BG_A = 0.051, 0.043, 0.035, 0.95
local STOCK_BG_R, STOCK_BG_G, STOCK_BG_B, STOCK_BG_A = 0.094, 0.07, 0.04, 0.92

local function ClassRGB(token)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c then return c.r, c.g, c.b end
    return 0.8, 0.8, 0.8
end

-- A window of w x h under the group's label; lines = { { text, r, g, b,
-- size }, ... } top to bottom.
local function NewWindow(grp, w, h, lines)
    local PP = EllesmereUI.PanelPP
    local win = CreateFrame("Frame", nil, grp.frame)
    win:SetFrameLevel(grp.frame:GetFrameLevel() + 1)
    PP.Size(win, w, h)
    PP.Point(win, "TOPLEFT", grp.frame, "TOPLEFT", 0, -PK.LABEL_H)
    local bg = win:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(win)
    bg:SetColorTexture(BG_R, BG_G, BG_B, BG_A)
    local bdr = CreateFrame("Frame", nil, win)
    bdr:SetAllPoints(win)
    bdr:SetFrameLevel(win:GetFrameLevel() + 2)
    local top = -8
    local texts = {}
    for i, ln in ipairs(lines) do
        local size = ln[5] or 10
        local fs = EllesmereUI.MakeFont(win, size, nil, ln[2] or 1, ln[3] or 1, ln[4] or 1, 0.85)
        fs:SetPoint("TOPLEFT", win, "TOPLEFT", 9, top)
        fs:SetPoint("RIGHT", win, "RIGHT", -9, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        fs:SetText(ln[1])
        texts[i] = fs
        top = top - size - 4
    end
    grp.win = { frame = win, bg = bg, bdr = bdr, textures = { bg } }
    grp.w, grp.h = w, PK.LABEL_H + h
    return win, texts
end

local function BuildWindows(host)
    pvWin.empty = PK.Host(host)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local function G(text, folders, ids)
        local grp = PK.Group(host, text, folders, ids)
        pvWin.groups[#pvWin.groups + 1] = grp
        return grp
    end
    local BS = { EllesmereUIBlizzardSkin = true }
    local spell = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(635)) or EllesmereUI.L("Tooltips")

    local _, tipTexts = NewWindow(G(EllesmereUI.L("Tooltips"), BS, { "tooltip" }), 150, 58, {
        { spell, EG.r, EG.g, EG.b, 11 }, { EllesmereUI.L("Instant") }, { EllesmereUI.L("Spell ID") .. " 635" } })
    -- The accent-colored pieces follow an accent change (the samples are
    -- built once a session).
    local title = tipTexts[1]
    EllesmereUI.RegAccent({ type = "callback", obj = title,
        fn = function(r, g, b) title:SetTextColor(r, g, b, 0.85) end })

    local pop = NewWindow(G(EllesmereUI.L("Blizzard Popups"), BS, { "popup" }), 158, 58, { { EllesmereUI.L("Reload Required"), 1, 1, 1, 11 } })
    local PP = EllesmereUI.PanelPP
    for i, text in ipairs({ EllesmereUI.L("Reload Now"), EllesmereUI.L("Later") }) do
        local b = CreateFrame("Frame", nil, pop)
        b:SetFrameLevel(pop:GetFrameLevel() + 1)
        PP.Size(b, 66, 18)
        PP.Point(b, "BOTTOMLEFT", pop, "BOTTOMLEFT", 9 + (i - 1) * 74, 9)
        local bt = b:CreateTexture(nil, "ARTWORK")
        bt:SetAllPoints(b)
        bt:SetColorTexture(1, 1, 1, 0.08)
        local fs = EllesmereUI.MakeFont(b, 9, nil, 1, 1, 1, 0.85)
        fs:SetPoint("CENTER", b, "CENTER", 0, 0)
        fs:SetText(text)
    end

    local cls = EllesmereUI._playerClass or select(2, UnitClass("player"))
    local cr, cg, cb = ClassRGB(cls)
    local skin = NewWindow(G(EllesmereUI.L("Window Skins"), BS, { "skin" }), 170, 58, {
        { EllesmereUI.L("Character"), 1, 1, 1, 11 }, { EllesmereUI.L("Item Level") .. " 284" },
        { (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls]) or "", cr, cg, cb } })
    local line = skin:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(EG.r, EG.g, EG.b, 0.5)
    EllesmereUI.RegAccent({ type = "solid", obj = line, a = 0.5 })
    PP.Size(line, 152, 1)
    PP.Point(line, "TOPLEFT", skin, "TOPLEFT", 9, -23)

    local name = EllesmereUI.WithSurname(UnitName("player")) or ""
    local mr, mg, mb = ClassRGB("MAGE")
    local hr, hg, hb = ClassRGB("HUNTER")
    NewWindow(G(EllesmereUI.L("Chat"), { EllesmereUIChat = true }), 160, 58, {
        { "[" .. EllesmereUI.L("Party") .. "] " .. name, cr, cg, cb },
        { "[" .. EllesmereUI.L("Raid") .. "] " .. ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE.MAGE) or ""), mr, mg, mb },
        { "[" .. EllesmereUI.L("Party") .. "] " .. ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE.HUNTER) or ""), hr, hg, hb } })

    NewWindow(G(EllesmereUI.L("Quest Tracker"), { EllesmereUIQuestTracker = true }), 148, 58, {
        { EllesmereUI.L("Quests"), 1, 0.82, 0.29, 11 }, { "0/1" }, { "3/8" } })

    NewWindow(G(EllesmereUI.L("Chat Bubbles"), BS, { "bubble" }), 110, 40, {
        { name, cr, cg, cb, 11 }, { "..." } })
end

local function PaintWindowGroup(grp, r, v, stock)
    local w = grp.win
    if stock then
        w.bg:SetColorTexture(STOCK_BG_R, STOCK_BG_G, STOCK_BG_B, STOCK_BG_A)
        PK.StockBorder(w.bdr)
        EllesmereUI.RoundCorners(w.frame, PK.STOCK_RADIUS + 1, { style = "solid", border = w.bdr,
            roots = NO_ROOTS, textures = w.textures })
        return
    end
    w.bg:SetColorTexture(BG_R, BG_G, BG_B, BG_A)
    local style = v.borderStyle
    -- A module with its own border (Window Skins) draws that one, not the look's.
    if r.def.ownBorder then
        local px, color
        style, px, color = r.def.ownBorder()
        if style then PK.Border(w.bdr, style, px, color) else PK.StockBorder(w.bdr) end
    else
        PK.Border(w.bdr, style, v.borderSize, v.borderColor)
    end
    EllesmereUI.RoundCorners(w.frame, tonumber(v.radius) or 0, { style = style or "solid",
        border = w.bdr, roots = NO_ROOTS, textures = w.textures })
end

-- The repaint key's part for a module's own border.
local function OwnBorderKey(grp, r)
    if not r.def.ownBorder then return nil end
    local style, px, color = r.def.ownBorder()
    if not style then return "default" end
    local key = style .. "/" .. tostring(px) .. "/" .. tostring(Looks.ValueKey("borderColor", color))
    -- Class / Accent: the live color, so a class color or accent change repaints.
    if type(color) == "table" and (color.mode == "class" or color.mode == "accent") then
        key = key .. ("/%.3f,%.3f,%.3f"):format(PK.RGBA(color))
    end
    return key
end

Looks.RegisterPreview(TAB, {
    height = 110,
    build = BuildWindows,
    paint = function(host) PK.PaintAll(host, pvWin, TAB, WIN_CTLS, PaintWindowGroup, OwnBorderKey) end,
})

-------------------------------------------------------------------------------
--  The Per module line's own part: each module's own texture cards, then the
--  windows no look rounds or borders.
-------------------------------------------------------------------------------
-- The windows of Blizzard Skins+ are named only where that module can be: the
-- suite, and its own standalone build.
local function NamesSkins()
    return not EllesmereUI._IS_STANDALONE or EllesmereUI.ModuleNS("EllesmereUIBlizzardSkin") ~= nil
end
local function PerModuleExtra(parent, y, W)
    if EllesmereUI._Offers("cards", TAB) then
        local _, h = W:SectionHeader(parent, EllesmereUI._IS_STANDALONE and "OWN TEXTURES" or "EACH MODULE'S OWN TEXTURES", y);  y = y - h
        y = _G._EUI_BuildTextureCards(parent, y, WINDOW_TEXTURE_CARDS)
    end
    -- Right-click menus round with the popups since 2026-11-30: WoW Forever has nothing left to name.
    if EllesmereUI.IS_FOREVER or not NamesSkins() then return y end
    return EllesmereUI.BuildNoteRow(parent, y, EllesmereUI._IS_STANDALONE
        and EllesmereUI.L("Stay square whatever is set: the Character Sheet, Inspect, Great Vault and Flag Carriers windows.")
        or EllesmereUI.L("Stay square whatever is set: the Character Sheet, Inspect, Great Vault and Flag Carriers windows, and Group Finder's own panels."))
end

function _G._EUI_BuildAppearanceWindowsPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset

    parent._showRowDivider = true

    y = Looks.BuildStyleBanner(parent, y, TAB,
        NamesSkins() and EllesmereUI.L("Tooltips, popups and window skins follow on every style.") or nil)
    y = Looks.BuildPreview(parent, y, TAB)
    y = Looks.BuildLookRows(parent, y, TAB)
    y = Looks.BuildPerModule(parent, y, W, TAB, PerModuleExtra)
    -- The active theme (EUI_Appearance_Theme.lua).
    y = Looks.BuildThemeFooter(parent, y)

    -- Framework contract: return the positive total content height.
    return math.abs(y)
end
