if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Options.lua -- the Appearance section (sidebar row under
--  Global Settings, EllesmereUI.APPEARANCE_KEY): Style, Motion, Theme, Icons,
--  Glows, Bars, Windows, Text, Colors. Style, Glows, Fonts, Numbers, Colors and
--  the Textures cards were Global Settings pages and keep their builders and
--  their keys (old links land here through EllesmereUI._ResolveMovedPage); Text
--  is the fonts page with the Numbers section above the module font cards.
--  Motion is Relaxed Animations as two big cards, Instant and Relaxed, each
--  showing its motion live, over the same two saved keys (EllesmereUI_Motion.lua). Theme is the click-to-apply
--  themes (EUI_Appearance_Theme.lua over the theme engine,
--  EUI_Appearance_Themes.lua). Icons, Bars and Windows are the look tabs
--  (EUI_Appearance_Icons/Bars/Windows.lua over the look engine,
--  EUI_Appearance_Looks.lua). Every builder is looked up when its tab builds,
--  so the page files may load after this one.
-------------------------------------------------------------------------------

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local APPEARANCE_KEY = EllesmereUI.APPEARANCE_KEY
local PAGE_STYLE   = "Style"
local PAGE_MOTION  = "Motion"
local PAGE_THEME   = "Theme"
local PAGE_ICONS   = "Icons"
local PAGE_GLOWS   = "Glows"
local PAGE_BARS    = "Bars"
local PAGE_WINDOWS = "Windows"
local PAGE_TEXT    = "Text"
local PAGE_COLORS  = "Colors"
-- The pages whose preview is the look engine's (Looks.RegisterPreview key).
local PREVIEW_TABS = {
    [PAGE_ICONS] = "icons", [PAGE_BARS] = "bars", [PAGE_WINDOWS] = "windows",
    [PAGE_TEXT] = "text", [PAGE_COLORS] = "colors",
}

-------------------------------------------------------------------------------
--  Motion: the card showcases. Each card's stage plays the same three kinds of
--  motion on a loop: at once on Instant, as Relaxed plays them on Relaxed (the
--  engine's own timings, EllesmereUI_Motion.lua):
--    a dropdown whose list unrolls from its top edge (Menus & Popups: a clip
--      grows while the rows stay put);
--    the Quest Details window opening out of the quest tracker behind a clip
--      edge that travels away from the tracker, and closing back behind it
--      (Windows: M.Reveal / M.Conceal; nothing on the window moves);
--    a nameplate's health bar taking damage and healing (Bar Fill: the
--      game's own status bar interpolation, M.ease);
--    gold gained and spent, under the nameplate (Counting Numbers: the count
--      up and back down, its text held still as the bags footer's gold is,
--      EllesmereUI.HoldCountText).
--  The loops play only while their card shows.
-------------------------------------------------------------------------------
local MENU_ROWS = { "Quality", "Item Level", "Name", "Type" }
local DD_W, DD_H, MENU_ROW_H = 132, 22, 16
local MENU_H = #MENU_ROWS * MENU_ROW_H + 4
-- The engine's durations (EllesmereUI_Motion.lua: UNROLL_DUR, REVEAL_DUR,
-- CONCEAL_DUR, COUNT_DUR).
local UNROLL_DUR, REVEAL_DUR, CONCEAL_DUR, COUNT_DUR = 0.20, 0.28, 0.24, 0.7
-- The stage: two rows of demos, each under a small label.
local SHOW_PAD, SHOW_COL2, SHOW_ROW2 = 14, 186, -134
local NP_W, NP_H = 150, 12
local QT_W, QD_W, QW_H, QW_GAP = 118, 196, 92, 6
local LINE_A = 0.5

-- A demo's label (a category's own name).
local function ShowLabel(stage, font, text, x, y)
    local fs = stage:CreateFontString(nil, "OVERLAY")
    fs:SetFont(font, 10, "")
    fs:SetTextColor(1, 1, 1, 0.45)
    fs:SetPoint("TOPLEFT", stage, "TOPLEFT", x, y)
    fs:SetText(EllesmereUI.L(text))
end

-- A line of light (a line of text stood in for).
local function LightLine(parent, PP, w, h, x, y, r, g, b, a)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(r, g, b, a)
    PP.Size(t, w, h)
    PP.Point(t, "TOPLEFT", parent, "TOPLEFT", x, y)
    return t
end

-- A looping group on a holder frame of its own (a clip that hides while shut
-- cannot own it): its steps in order, each { seconds, onPlay, onUpdate(p) }.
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
            a:SetSmoothing("OUT")
            local fn = st[3]
            a:SetScript("OnUpdate", function(self) fn(self:GetSmoothProgress() or 0) end)
        end
    end
    return ag
end

-- 1. The dropdown: shut, open (unrolling on Relaxed), held open, shut again.
local function DrawMenuMock(stage, PP, MakeBorder, font, relaxed, r, g, b)
    local L = EllesmereUI.L
    ShowLabel(stage, font, "Menus & Popups", SHOW_PAD, -10)
    local dd = CreateFrame("Frame", nil, stage)
    dd:SetFrameLevel(stage:GetFrameLevel() + 2)
    PP.Size(dd, DD_W, DD_H)
    PP.Point(dd, "TOPLEFT", stage, "TOPLEFT", SHOW_PAD, -26)
    local dbg = dd:CreateTexture(nil, "BACKGROUND")
    dbg:SetAllPoints()
    dbg:SetColorTexture(0.075, 0.072, 0.07, 1)
    MakeBorder(dd, 1, 1, 1, 0.18, PP)
    local dtx = dd:CreateFontString(nil, "OVERLAY")
    dtx:SetFont(font, 11, "")
    dtx:SetTextColor(1, 1, 1, 0.9)
    PP.Point(dtx, "LEFT", dd, "LEFT", 8, 0)
    dtx:SetText(L("Item Level"))
    local caret = dd:CreateTexture(nil, "OVERLAY")
    caret:SetTexture(EllesmereUI.MEDIA_PATH .. "icons/eui-arrow.png")
    PP.Size(caret, 12, 12)
    PP.Point(caret, "RIGHT", dd, "RIGHT", -6, 0)
    caret:SetAlpha(0.6)

    -- The list sits under a clip of its own: the unroll grows the clip, so the
    -- words never move.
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
    mbg:SetColorTexture(0.09, 0.086, 0.082, 1)
    MakeBorder(menu, 1, 1, 1, 0.14, PP)
    for i, name in ipairs(MENU_ROWS) do
        local top = -2 - (i - 1) * MENU_ROW_H
        if i == 2 then
            local hl = menu:CreateTexture(nil, "ARTWORK")
            hl:SetColorTexture(r, g, b, 0.16)
            PP.Point(hl, "TOPLEFT", menu, "TOPLEFT", 1, top)
            PP.Size(hl, DD_W - 2, MENU_ROW_H)
        end
        local fs = menu:CreateFontString(nil, "OVERLAY")
        fs:SetFont(font, 11, "")
        fs:SetTextColor(1, 1, 1, i == 2 and 1 or 0.7)
        PP.Point(fs, "LEFT", menu, "TOPLEFT", 8, top - MENU_ROW_H / 2)
        fs:SetText(L(name))
    end
    clip:Hide()

    return Loop(stage, {
        { 0.9, function() clip:Hide() end },
        { relaxed and UNROLL_DUR or 0.01, function()
              if relaxed then
                  clip:SetHeight(2)
                  menu:SetAlpha(0.35)
              else
                  PP.Size(clip, DD_W, MENU_H)
                  menu:SetAlpha(1)
              end
              clip:Show()
          end,
          relaxed and function(p)
              clip:SetHeight(math.floor(2 + (MENU_H - 2) * p + 0.5))
              menu:SetAlpha(math.min(1, 0.35 + 1.3 * p))
          end or nil },
        { 1.6, function()
              PP.Size(clip, DD_W, MENU_H)
              menu:SetAlpha(1)
          end },
    })
end

-- 2. The quest tracker and its Quest Details window: a quest is clicked, the
-- window opens out of the tracker's right edge, stays a while, then closes back.
local function DrawQuestMock(stage, PP, MakeBorder, font, relaxed, r, g, b)
    ShowLabel(stage, font, "Windows", SHOW_PAD, SHOW_ROW2)
    local top = SHOW_ROW2 - 16
    local qt = CreateFrame("Frame", nil, stage)
    qt:SetFrameLevel(stage:GetFrameLevel() + 2)
    PP.Size(qt, QT_W, QW_H)
    PP.Point(qt, "TOPLEFT", stage, "TOPLEFT", SHOW_PAD, top)
    local qbg = qt:CreateTexture(nil, "BACKGROUND")
    qbg:SetAllPoints()
    qbg:SetColorTexture(0.075, 0.072, 0.07, 1)
    MakeBorder(qt, 1, 1, 1, 0.14, PP)
    -- Three quests: a title and an objective each; the second is the one clicked.
    local picked
    for i = 1, 3 do
        local y = -9 - (i - 1) * 27
        local tl = LightLine(qt, PP, i == 2 and 74 or (i == 1 and 86 or 64), 3, 9, y, 1, 0.82, 0.18, 0.85)
        LightLine(qt, PP, i == 3 and 58 or 80, 2, 15, y - 9, 1, 1, 1, LINE_A * 0.8)
        if i == 2 then picked = tl end
    end

    -- The window under a clip of its own, at its open spot: the clip's width
    -- grows from the tracker side, so nothing on the window moves.
    local clip = CreateFrame("Frame", nil, stage)
    clip:SetFrameLevel(stage:GetFrameLevel() + 2)
    clip:SetClipsChildren(true)
    PP.Point(clip, "TOPLEFT", qt, "TOPRIGHT", QW_GAP, 0)
    PP.Size(clip, QD_W, QW_H)
    local win = CreateFrame("Frame", nil, clip)
    win:SetFrameLevel(clip:GetFrameLevel() + 1)
    PP.Size(win, QD_W, QW_H)
    PP.Point(win, "TOPLEFT", clip, "TOPLEFT", 0, 0)
    local wbg = win:CreateTexture(nil, "BACKGROUND")
    wbg:SetAllPoints()
    wbg:SetColorTexture(0.09, 0.086, 0.082, 1)
    MakeBorder(win, 1, 1, 1, 0.16, PP)
    LightLine(win, PP, 96, 4, 11, -10, 1, 0.82, 0.18, 0.95)
    LightLine(win, PP, 170, 2, 11, -24, r, g, b, 0.6)
    for i, w in ipairs({ 168, 150, 162, 120, 140 }) do
        LightLine(win, PP, w, 2, 11, -34 - (i - 1) * 10, 1, 1, 1, LINE_A)
    end
    clip:Hide()

    local function Pick(on) picked:SetColorTexture(on and r or 1, on and g or 0.82, on and b or 0.18, on and 1 or 0.85) end
    return Loop(stage, {
        { 1.3, function() clip:Hide(); Pick(false) end },
        { relaxed and REVEAL_DUR or 0.01, function()
              Pick(true)
              if relaxed then clip:SetWidth(1) else PP.Size(clip, QD_W, QW_H) end
              clip:Show()
          end,
          relaxed and function(p) clip:SetWidth(math.max(1, math.floor(QD_W * p + 0.5))) end or nil },
        { 2.2, function() PP.Size(clip, QD_W, QW_H) end },
        { relaxed and CONCEAL_DUR or 0.01, function()
              if not relaxed then clip:Hide() end
          end,
          relaxed and function(p) clip:SetWidth(math.max(1, math.floor(QD_W * (1 - p) + 0.5))) end or nil },
    })
end

-- 3. A nameplate taking a hit and healing: the bar glides on Relaxed (the
-- game's own interpolation, as Bar Fill sets it), jumps on Instant; the
-- percentage reads the new value at once, as a plate's does.
local function DrawPlateMock(stage, PP, MakeBorder, font, relaxed)
    ShowLabel(stage, font, "Bar Fill", SHOW_COL2, -10)
    local name = stage:CreateFontString(nil, "OVERLAY")
    name:SetFont(font, 11, "OUTLINE")
    name:SetTextColor(1, 1, 1, 0.9)
    PP.Point(name, "TOPLEFT", stage, "TOPLEFT", SHOW_COL2, -30)
    name:SetText(EllesmereUI.L("Training Dummy"))
    local bar = CreateFrame("StatusBar", nil, stage)
    bar:SetFrameLevel(stage:GetFrameLevel() + 2)
    PP.Size(bar, NP_W, NP_H)
    PP.Point(bar, "TOPLEFT", stage, "TOPLEFT", SHOW_COL2, -46)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(0.78, 0.18, 0.18, 1)
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(86)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.063, 0.063, 0.063, 1)
    MakeBorder(bar, 0, 0, 0, 1, PP)
    local pct = stage:CreateFontString(nil, "OVERLAY")
    pct:SetFont(font, 11, "OUTLINE")
    pct:SetTextColor(1, 1, 1, 0.9)
    PP.Point(pct, "TOP", bar, "BOTTOM", 0, -5)
    pct:SetText("86%")
    local SBI = Enum and Enum.StatusBarInterpolation
    local ease = relaxed and SBI and SBI.ExponentialEaseOut or nil
    local function To(v)
        if ease then bar:SetValue(v, ease) else bar:SetValue(v) end
        pct:SetText(v .. "%")
    end
    return Loop(stage, {
        { 1.2, function() To(86) end },
        { 1.8, function() To(42) end },
        { 1.4, function() To(63) end },
    })
end

-- 4. Gold gained, then spent (a sale, a purchase), in the space under the
-- nameplate: the amount counts up and back down on Relaxed, jumps on Instant;
-- a tag beside the coin names the change. While a count runs its text is held
-- (the bags footer's gold: the leading digits and the coin stay still).
local GOLD_FROM, GOLD_GAIN = 12345, 250
local function DrawGoldMock(stage, PP, font, relaxed)
    local EUI = EllesmereUI
    ShowLabel(stage, font, "Counting Numbers", SHOW_COL2, -84)
    local gold = stage:CreateFontString(nil, "OVERLAY")
    gold:SetFont(font, 13, "OUTLINE")
    gold:SetTextColor(1, 1, 1, 0.9)
    PP.Point(gold, "TOPLEFT", stage, "TOPLEFT", SHOW_COL2, -101)
    local coin = stage:CreateTexture(nil, "OVERLAY")
    coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    PP.Size(coin, 12, 12)
    PP.Point(coin, "LEFT", gold, "RIGHT", 3, 0)
    local tag = stage:CreateFontString(nil, "OVERLAY")
    tag:SetFont(font, 11, "OUTLINE")
    PP.Point(tag, "LEFT", coin, "RIGHT", 6, 0)
    local function Fmt(v) return (BreakUpLargeNumbers or tostring)(v) end
    gold:SetText(Fmt(GOLD_FROM))
    tag:Hide()

    -- One change: the tag at once, the amount counting (Relaxed) or landing.
    local function Change(from, to)
        local gain = to > from
        tag:SetText((gain and "+" or "-") .. Fmt(math.abs(to - from)))
        if gain then tag:SetTextColor(0.3, 0.9, 0.4, 0.9) else tag:SetTextColor(0.95, 0.35, 0.35, 0.9) end
        tag:Show()
        if relaxed then
            EUI.HoldCountText(gold, Fmt(to), Fmt(from))
            EUI.WriteCountText(gold, Fmt(from))
        else
            gold:SetText(Fmt(to))
        end
    end
    local function Counting(from, to)
        return relaxed and function(p)
            EUI.WriteCountText(gold, Fmt(math.floor(from + (to - from) * p + 0.5)))
        end or nil
    end
    -- The count's end: its last write, then the box back to the text's own.
    local function Land(v)
        gold:SetText(Fmt(v))
        if relaxed then EUI.ReleaseCountText(gold) end
    end
    local up = GOLD_FROM + GOLD_GAIN
    return Loop(stage, {
        { 1.0, function() Land(GOLD_FROM); tag:Hide() end },
        { relaxed and COUNT_DUR or 0.01, function() Change(GOLD_FROM, up) end, Counting(GOLD_FROM, up) },
        { 1.6, function() Land(up) end },
        { relaxed and COUNT_DUR or 0.01, function() Change(up, GOLD_FROM) end, Counting(up, GOLD_FROM) },
        { 1.4, function() Land(GOLD_FROM) end },
    })
end

local function DrawShowcase(stage, PP, MakeBorder, font, relaxed)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local loops = {
        DrawMenuMock(stage, PP, MakeBorder, font, relaxed, EG.r, EG.g, EG.b),
        DrawPlateMock(stage, PP, MakeBorder, font, relaxed),
        DrawGoldMock(stage, PP, font, relaxed),
        DrawQuestMock(stage, PP, MakeBorder, font, relaxed, EG.r, EG.g, EG.b),
    }
    stage:SetScript("OnShow", function() for i = 1, #loops do loops[i]:Play() end end)
    stage:SetScript("OnHide", function() for i = 1, #loops do loops[i]:Stop() end end)
    if stage:IsVisible() then for i = 1, #loops do loops[i]:Play() end end
end

-------------------------------------------------------------------------------
--  Motion page: two big cards (Instant, Relaxed) whose button moves every kind
--  of motion to that side, and under each card a checkbox dropdown of the kinds
--  on it. A kind sits on exactly one side: unchecking it on one side checks it
--  on the other. Live, no reload; the engine saves the picks in its own two
--  keys (relaxedAnimations, relaxedAnimationsExcept), and nothing here reads or
--  writes saved data itself. The cards, the dropdowns and the heading sit on a
--  plain host made once a session (the Theme tab's host pattern): built once,
--  placed on every page build, repainted on every page refresh, so the loops'
--  animation groups are made once.
--
--  The hero (cards, showcases and lists) reads and writes its picks through a
--  store: { IsOn(key), SetCategory(key, on), SetAll(on), AllOn() }. The tab
--  passes none and gets the engine itself (EllesmereUI.Motion); the setup
--  wizard's Motion step (EllesmereUI_SetupWizard_MotionTheme.lua) builds a hero
--  of its own over a store that holds its picks until the wizard finishes
--  (EllesmereUI._BuildMotionHero).
-------------------------------------------------------------------------------
local INSTANT_R, INSTANT_G, INSTANT_B = 185 / 255, 200 / 255, 216 / 255
local RELAXED_TIP = "Adds subtle, fluid animations to interface elements and transitions for a smoother, more calming experience."
local MOTION_CARD_W, MOTION_STAGE_H = 400, 256
local MOTION_CARD_H = MOTION_STAGE_H + 180
local CARDS_TOP = 140
local DD_GAP, DD_ROW_H = 14, 30
local HERO_H = CARDS_TOP + MOTION_CARD_H + DD_GAP + DD_ROW_H + 24
-- The card shell's gap between two cards (EllesmereUI_StyleCards.lua CARD_GAP).
local SHELL_GAP = 16
local motion = {}   -- the session's host, its card handles and the dropdowns' repaint

-- opts (all optional; the tab passes none):
--   store      the picks' reader and writer (EllesmereUI.Motion)
--   heading    false: no eyebrow, title or description (a caller that titles
--              the cards itself); the cards then sit cardsTop below the top
--   cardsTop   the cards' tops below the host's top (CARDS_TOP)
--   inUseText  the button's word on the side every kind is on ("In Use");
--              false keeps the button's own word there
--   badgeText  the badge over that card (the card shell's "IN USE")
--   badgeKey   the side that wears the badge in place of the side in use
--              (the card shell's badgeKey)
--   inUsePickable  true: that side's button stays lit (a pick there moves
--              nothing); the tab dims it
--   onPick(side)  after a card's button moved every kind (the tab refreshes
--              its page)
--   onChanged()   after a list moved one kind
-- Returns the hero: { cards, refresh(), blockW, blockH } (blockW / blockH:
-- the two cards and their lists, from the cards' tops), or nil without the
-- card shell.
local function BuildMotionHero(host, opts)
    opts = opts or {}
    local PP = EllesmereUI.PanelPP
    local store = opts.store or EllesmereUI.Motion
    local CATEGORIES = EllesmereUI.Motion.CATEGORIES
    local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN

    if opts.heading ~= false then
        local eyebrow = host:CreateFontString(nil, "OVERLAY")
        eyebrow:SetFont(FONT, 13, "")
        eyebrow:SetTextColor(EG.r, EG.g, EG.b, 0.9)
        PP.Point(eyebrow, "TOP", host, "TOP", 0, -4)
        eyebrow:SetText(EllesmereUI.L("CHOOSE YOUR PACE"))

        local title = host:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 25, "")
        title:SetTextColor(1, 1, 1, 1)
        PP.Point(title, "TOP", eyebrow, "BOTTOM", 0, -6)
        title:SetText(EllesmereUI.L("How Your UI Moves"))

        local desc = host:CreateFontString(nil, "OVERLAY")
        desc:SetFont(FONT, 14, "")
        desc:SetTextColor(1, 1, 1, 0.5)
        desc:SetWidth(620)
        desc:SetJustifyH("CENTER")
        desc:SetWordWrap(true)
        PP.Point(desc, "TOP", title, "BOTTOM", 0, -10)
        desc:SetText(EllesmereUI.L("Relaxed adds calm fades, glides and count-ups to windows, bars and menus. Pick a side for everything, or move each kind of motion between the two lists. Changes apply at once."))
    end

    local cards = EllesmereUI.BuildStyleCards(host, -(opts.cardsTop or CARDS_TOP), {
        defs = {
            { key = "instant", r = INSTANT_R, g = INSTANT_G, b = INSTANT_B,
              title = "Instant", tag = "THE GAME'S PACE",
              caption = "Everything appears, changes and closes at once, the way the game does.",
              draw = function(stage, cPP, MakeBorder, _, font) DrawShowcase(stage, cPP, MakeBorder, font, false) end },
            { key = "relaxed", r = INSTANT_R, g = INSTANT_G, b = INSTANT_B,
              title = "Relaxed", tag = "CALM MOTION",
              caption = "Windows fade, bars glide, numbers count and menus unroll. Calm, and never in the way.",
              draw = function(stage, cPP, MakeBorder, _, font) DrawShowcase(stage, cPP, MakeBorder, font, true) end },
        },
        buttonText = "Use for Everything",
        -- The card in use wears the accent, the other light gray (as the
        -- Theme tab's cards); the big cards show each side's motion.
        stateColors = true,
        cardW = MOTION_CARD_W, cardH = MOTION_CARD_H, stageH = MOTION_STAGE_H,
        badgeSize = 13, badgeText = opts.badgeText, badgeKey = opts.badgeKey,
        onPick = function(side)
            store.SetAll(side == "relaxed")
            if opts.onPick then opts.onPick(side) else EllesmereUI:RefreshPage() end
        end,
    })
    if not cards then return nil end
    local hero = { cards = cards, blockW = 2 * MOTION_CARD_W + SHELL_GAP,
        blockH = MOTION_CARD_H + DD_GAP + DD_ROW_H }
    local inUseText = opts.inUseText
    if inUseText == nil then inUseText = "In Use" end
    local inUsePickable = opts.inUsePickable == true
    -- A side is IN USE while every kind is on it; its button then has
    -- nothing to move.
    local function AllOn(relaxed)
        for _, c in ipairs(CATEGORIES) do
            if store.IsOn(c.key) ~= relaxed then return false end
        end
        return true
    end
    local refreshers = {}
    local function RefreshMotion(skip)
        for side, handle in pairs(cards) do
            local inUse = AllOn(side == "relaxed")
            handle:SetState(inUse, inUsePickable or not inUse, inUse and inUseText or nil)
        end
        for _, fn in pairs(refreshers) do
            if fn ~= skip then fn() end
        end
    end
    hero.refresh = RefreshMotion

    local items = {}
    for _, c in ipairs(CATEGORIES) do
        items[#items + 1] = { key = c.key, label = c.label, tooltip = c.tooltip }
    end
    for side, handle in pairs(cards) do
        local relaxed = side == "relaxed"
        local slot = {}
        -- Checked = the kind is on this side; a click moves it to the
        -- side the click leaves it on, then the other list repaints
        -- (the clicked one repaints itself).
        local dd, ddRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            host, handle.card:GetWidth(), host:GetFrameLevel() + 3, items,
            function(key) return store.IsOn(key) == relaxed end,
            function(key, checked)
                store.SetCategory(key, checked == relaxed)
                RefreshMotion(slot.refresh)
                if opts.onChanged then opts.onChanged() end
            end,
            nil, #items, nil, nil, nil, { undo = true })
        PP.Point(dd, "TOP", handle.card, "BOTTOM", 0, -DD_GAP)
        slot.refresh = ddRefresh
        refreshers[side] = ddRefresh
    end
    return hero
end
EllesmereUI._BuildMotionHero = BuildMotionHero

local function BuildMotionPage(pageName, parent, yOffset)
    local PP = EllesmereUI.PanelPP
    local L = EllesmereUI.L
    local y = yOffset

    -- The cards are plain frames the search never indexes: the old row's name
    -- stays findable here.
    local label = "Relaxed Animations"
    local loc = L(label)
    EllesmereUI._RegisterSearchEntry(label, loc ~= label and loc or nil, RELAXED_TIP,
        EllesmereUI._buildingModule, EllesmereUI._buildingPage, nil)

    -- Sized host + single TOPLEFT point per the search framework's geometry
    -- contract; the search prebuild only needs the y advance.
    local hasHero = EllesmereUI.BuildStyleCards ~= nil
    if hasHero and not EllesmereUI._prebuilding then
        local host = motion.host
        if not host then
            host = CreateFrame("Frame")
            host._searchIgnore = true  -- the inline search never hides it
            motion.host = host
        end
        host:Hide()
        host:SetParent(parent)
        -- On a kept page wrapper the host rides it as an attachment: the
        -- wrapper's next dress hides it and never moves it to the graveyard.
        EllesmereUI._Pool.Attach(parent, host)
        host:ClearAllPoints()
        PP.Size(host, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, HERO_H)
        host:SetPoint("TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y - 20)
        host:SetFrameLevel(parent:GetFrameLevel() + 2)
        host:Show()
        if not motion.built then
            motion.built = true
            local hero = BuildMotionHero(host)
            if hero then motion.cards, motion.refresh = hero.cards, hero.refresh end
        end
        if motion.refresh then
            motion.refresh()
            -- A page refresh or a cached-page restore (a reset, a profile import)
            -- shows the sides as saved.
            EllesmereUI.RegisterWidgetRefresh(function()
                if host:GetParent() == parent and host:IsShown() then motion.refresh() end
            end)
        end
    end
    y = y - 20 - (hasHero and (HERO_H + 20) or 0)

    -- Animation Speed (owner 2026-11-30, the dev's feedback): one pace for
    -- every relaxed motion (EllesmereUI.Motion.SetSpeed, live).
    local W = EllesmereUI.Widgets
    parent._showRowDivider = true
    local _, h = W:DualRow(parent, y, {
        type = "dropdown", text = "Animation Speed",
        tooltip = "How long every relaxed fade, glide, unroll and count takes. Bar fills keep the game's own pace.",
        values = { slower = "Slower", normal = "Normal", faster = "Faster" },
        order = { "slower", "normal", "faster" },
        getValue = function() return EllesmereUI.Motion.Speed() end,
        setValue = function(v) EllesmereUI.Motion.SetSpeed(v) end,
    }, EllesmereUI.BlankRowCfg())
    y = y - h

    -- Framework contract: return the positive total content height.
    return math.abs(y)
end

-------------------------------------------------------------------------------
--  The section's pages (one dispatch for the search prebuild and the live
--  build: none of them owns state outside its page)
--  In a standalone build the pages its module has nothing on are not listed and
--  their files are not in the build (.tools/standalone/manifest.py), so those
--  builders are asked for behind a test.
-------------------------------------------------------------------------------
local BUILDERS = {
    [PAGE_STYLE]   = function(p, parent, y) return _G._EUI_BuildStylePage(p, parent, y) end,
    [PAGE_MOTION]  = BuildMotionPage,
    [PAGE_THEME]   = function(p, parent, y) return _G._EUI_BuildAppearanceThemePage and _G._EUI_BuildAppearanceThemePage(p, parent, y) end,
    [PAGE_ICONS]   = function(p, parent, y) return _G._EUI_BuildAppearanceIconsPage(p, parent, y) end,
    [PAGE_GLOWS]   = function(p, parent, y) return _G._EUI_BuildGlowsPage and _G._EUI_BuildGlowsPage(p, parent, y) end,
    [PAGE_BARS]    = function(p, parent, y) return _G._EUI_BuildAppearanceBarsPage and _G._EUI_BuildAppearanceBarsPage(p, parent, y) end,
    [PAGE_WINDOWS] = function(p, parent, y) return _G._EUI_BuildAppearanceWindowsPage and _G._EUI_BuildAppearanceWindowsPage(p, parent, y) end,
    [PAGE_TEXT]    = function(p, parent, y)
        return _G._EUI_BuildFontsPage(p, parent, y, _G._EUI_BuildNumberFormatSection)
    end,
    [PAGE_COLORS]  = function(p, parent, y) return _G._EUI_BuildColorsPage(p, parent, y) end,
}

-- The tabs, left to right. A standalone build lists the ones its module has
-- something on (EllesmereUI._Offers, EllesmereUI_Panel.lua), and its texts speak
-- of the one module (OWN_TEXTS, over the suite's below).
local PAGES = { PAGE_STYLE, PAGE_MOTION, PAGE_THEME, PAGE_ICONS, PAGE_GLOWS, PAGE_BARS, PAGE_WINDOWS, PAGE_TEXT, PAGE_COLORS }
local IS_STANDALONE = EllesmereUI._IS_STANDALONE
local OWN_TEXTS
if IS_STANDALONE then
    local OFFER = { [PAGE_STYLE] = "style", [PAGE_THEME] = "theme", [PAGE_ICONS] = "icons", [PAGE_GLOWS] = "glows",
        [PAGE_BARS] = "bars", [PAGE_WINDOWS] = "windows" }
    for i = #PAGES, 1, -1 do
        local what = OFFER[PAGES[i]]
        if what and not EllesmereUI._Offers(what) then table.remove(PAGES, i) end
    end
    OWN_TEXTS = {
        [PAGE_STYLE]   = "Pick the frame art first. The tabs after it shape the EllesmereUI Style look.",
        [PAGE_THEME]   = "Pick a theme for the EllesmereUI Style look. Fine-tune it on the tabs after this one.",
        [PAGE_ICONS]   = EllesmereUI._Offers("glows") and "The look of this addon's icons. Their glows have a tab of their own."
            or "The look of this addon's icons.",
        [PAGE_GLOWS]   = "This addon's glows: one template for the style, and each glow's own settings.",
        [PAGE_BARS]    = "The look of this addon's bars.",
        [PAGE_WINDOWS] = "The look of this addon's windows.",
        [PAGE_COLORS]  = "The accent, the settings window's theme and the colors this addon draws from.",
    }
    if not EllesmereUI._Offers("numbers") then OWN_TEXTS[PAGE_TEXT] = "Fonts and outlines." end
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end

    local config = {
        title       = "Appearance",
        description = IS_STANDALONE and "How this addon looks and moves."
            or "How every EllesmereUI module looks and moves: styles, motion, icons, glows, bars, windows, fonts and colors.",
        pages       = PAGES,
        _ownPages   = IS_STANDALONE,
        -- Nine tabs: closer together than other modules' (the tab bar's
        -- default room around a label is 30).
        tabPad      = 18,
        -- The line under the title, per tab (the boards' wording). Text and
        -- Colors add that they reach every style while a module is on another.
        pageDescriptions = {
            [PAGE_STYLE]   = "Pick each module's frame art first. The tabs after it shape the EllesmereUI Style look.",
            [PAGE_MOTION]  = "How the interface moves: instant, the way the game does, or relaxed, one kind of motion at a time.",
            [PAGE_THEME]   = "Pick a theme for the EllesmereUI Style look. Fine-tune icons, bars, windows, text and colors on their own tabs.",
            [PAGE_ICONS]   = "Every icon in the UI: action buttons, cooldowns, auras, reminders and trackers. Their glows have a tab of their own.",
            [PAGE_GLOWS]   = "Every glow in the UI: one template for the style, and each module's own glows.",
            [PAGE_BARS]    = "Health, power, cast, resource and tracking bars, meter rows, timers and the small bars around the UI.",
            [PAGE_WINDOWS] = "Anything with a background and a frame: tooltips, popups and the Game Menu, Blizzard's windows, chat, the tracker and meter windows.",
            [PAGE_TEXT]    = function()
                local s = EllesmereUI.L("Fonts, outlines and how numbers are written.")
                if EllesmereUI.BlizzStyle.AnyStock() then s = s .. " " .. EllesmereUI.L("Works on every style.") end
                return s
            end,
            [PAGE_COLORS]  = function()
                local s = EllesmereUI.L("The palette every module draws from: the accent, the settings window's theme, and class, power and class resource colors.")
                if EllesmereUI.BlizzStyle.AnyStock() then s = s .. " " .. EllesmereUI.L("Works on every style.") end
                return s
            end,
        },
        -- The previews (the Theme tab's, the look tabs', Text's and Colors')
        -- live in the content header; declaring their builders makes a cached
        -- page whose header was dropped rebuild with it.
        getHeaderBuilder = function(pageName)
            if pageName == PAGE_THEME then return _G._EUI_AppearanceThemeHeader end
            local tab = PREVIEW_TABS[pageName]
            if tab then return EllesmereUI._Looks.HeaderBuilder(tab) end
        end,
        buildPage   = function(pageName, parent, yOffset)
            -- A look tab's Undo lives while its tab shows: another tab drops it
            -- (a rebuild of the same tab keeps it). The themes' state is read
            -- again for the page (a setting may have changed elsewhere).
            if not EllesmereUI._prebuilding then
                EllesmereUI._Looks.PageShown(pageName)
                EllesmereUI._Themes.Invalidate()
            end
            local build = BUILDERS[pageName]
            if build then return build(pageName, parent, yOffset) end
        end,
        -- Leaving the section drops a look tab's Undo (the panel closing does
        -- too: EUI_Appearance_Looks.lua). The themes' state is read again on
        -- the way back, so a cached page's refresh (which runs before
        -- onPageCacheRestore) never reads a state from before a change made
        -- on another module's page.
        onModuleLeave = function()
            EllesmereUI._Looks.Drop()
            EllesmereUI._Themes.Invalidate()
        end,
        onPageCacheRestore = function(pageName)
            EllesmereUI._Looks.PageShown(pageName)
            EllesmereUI._Themes.Invalidate()
            if pageName == PAGE_GLOWS then
                -- Glow sites bind per-bar and per-spec tables at build time (CDM bars,
                -- tracking bars); a spec swap or bar change behind a cached page would
                -- leave rows writing into stale tables. Rebuild on every return.
                C_Timer.After(0, function()
                    if EllesmereUI:GetActiveModule() == APPEARANCE_KEY
                       and EllesmereUI:GetActivePage() == PAGE_GLOWS then
                        EllesmereUI:RefreshPage(true)
                    end
                end)
            end
        end,
        -- The Reset Settings tab: what the Global Settings reset did for these
        -- pages before they moved (2026-11-28), nothing more. These settings sit on
        -- the account.
        resetScope  = "account",
        -- Combat Text Size
        resetGame   = function() EllesmereUI.ResetCVar("WorldTextScale_v2") end,
        onReset     = function()
            -- Reset style/theme settings (accent color, custom theme, class-colored)
            EllesmereUI.ResetTheme()
            -- Reset all custom class, power, and resource colors to defaults: each
            -- profile holds its own
            if EllesmereUIDB then
                EllesmereUIDB.customColors = nil
                for _, profile in pairs(EllesmereUIDB.profiles or {}) do
                    profile.customColors = nil
                end
            end
            -- Reset fonts to defaults
            if EllesmereUIDB then
                EllesmereUIDB.fonts = nil
            end
            EllesmereUI.InvalidateFontCache()
            EllesmereUI.ApplyColorsToOUF()
            -- Reset the active profile's Number Format to defaults
            EllesmereUI.ResetNumberFormat()
            -- Relaxed Animations off again (live: every animation lands now),
            -- at the Normal speed
            EllesmereUI.Motion.SetEnabled(false)
            EllesmereUI.Motion.SetSpeed(nil)
        end,
    }
    if OWN_TEXTS then
        for page, text in pairs(OWN_TEXTS) do config.pageDescriptions[page] = text end
    end
    EllesmereUI:RegisterModule(APPEARANCE_KEY, config)

    -- A profile switch while the panel was closed: the pages read their values
    -- again on the next open (the Global Settings twin does the same).
    EllesmereUI:RegisterOnShow(function()
        if EllesmereUI:GetActiveModule() == APPEARANCE_KEY then
            EllesmereUI._Themes.Invalidate()
            -- Glows is built again, as on a return to its tab (onPageCacheRestore):
            -- its rows hold the bar tables of the spec they were built for.
            EllesmereUI:RefreshPage(EllesmereUI:GetActivePage() == PAGE_GLOWS)
        end
    end)
    -- Settings change while the panel is closed (a slash command, Unlock Mode,
    -- a module's own toggle): the themes' state is read again at the next open,
    -- whatever runs first then.
    EllesmereUI:RegisterOnHide(function() EllesmereUI._Themes.Invalidate() end)
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
