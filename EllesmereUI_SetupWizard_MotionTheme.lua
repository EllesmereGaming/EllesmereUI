if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SetupWizard_MotionTheme.lua -- the setup wizard's Motion and
--  Theme steps. The core (EllesmereUI_SetupWizard.lua) owns the shell, the
--  step order, Back / Next and Finish; a step registers through
--  EllesmereUI._SetupWizard.Register and writes only its own field of the
--  wizard's state.
--
--  Motion (step 3) is the Appearance Motion tab's hero: the same two big
--  cards, Instant and Relaxed, their live showcases and the checkbox list of
--  kinds under each (EllesmereUI._BuildMotionHero, EUI_Appearance_Options.lua),
--  without the tab's heading (the wizard titles the step), over a store that
--  holds the picks in state.motion (key -> true while that kind is on the
--  Relaxed side) until Finish. Preselected: every kind on Relaxed on WoW
--  Forever, none on retail (owner pick); picks saved before the wizard shows
--  as saved.
--
--  Theme (step 4) is the Theme tab's cards and previews for the six built-in
--  themes (EllesmereUI._BuildThemeCards, EUI_Appearance_Theme.lua), Clean
--  preselected, with one line under them while the Style step's pick is a
--  stock look (a theme there changes only bar textures and Dark Mode).
--
--  Both steps need the options addon (needsOptions: the core loads it before
--  either builds and before Finish). Nothing here writes saved data before
--  Finish. Each step is built once, the first time it shows, into a box of
--  ours centered in the step area; the showcases' loops play only while their
--  card shows, and a hidden step runs nothing.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

-- Suite-only, as the wizard is: a single-module standalone build has no
-- wizard. Deriving this from the host addon name (the `...` vararg) is
-- rename-immune.
local EUI_HOST_ADDON = ...
local IS_STANDALONE = type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil
if IS_STANDALONE then return end

local W = EllesmereUI._SetupWizard
if not W then return end

-- The card shell's gap between two cards (EllesmereUI_StyleCards.lua
-- CARD_GAP) and the room its badge takes over a picked card's top edge (a
-- 13 px line, 6 above the card).
local SHELL_GAP = 16
local BADGE_PAD = 22

-- The Theme step's cards: three to a row, wider than the tab's (more room
-- for each line), shorter (no tag line: each stage hangs closer under its
-- title).
local THEME_CARD_W, THEME_CARD_H, THEME_ROW_GAP, THEME_PER_ROW = 264, 216, 26, 3
local THEME_STAGE_DROP = 10
-- The line under the cards: one line, its font shrunk to fit down to
-- NOTE_MIN, else two lines at NOTE_MIN (NOTE_H holds two).
local NOTE_GAP, NOTE_H, NOTE_SIZE, NOTE_MIN = 8, 28, 13, 11
-- The Style step's stock looks, named as their cards name them.
local STOCK_NAMES = { blizzard = "Blizzard Style", classic = "Classic WoW UI", forever = "WoW Forever" }

local function Changed(ctx)
    if ctx and ctx.Changed then ctx.Changed() end
end

local function IsForever(ctx)
    if ctx and ctx.IS_FOREVER ~= nil then return ctx.IS_FOREVER == true end
    return EllesmereUI.IS_FOREVER == true
end

-- A box of ours for the step's content, centered in the step area. The core
-- builds a step on its hidden host, then calls handle.refresh on every show
-- of the step (the first included): each step repaints from the state there.
local function NewBox(host)
    local box = CreateFrame("Frame", nil, host)
    box:SetFrameLevel(host:GetFrameLevel() + 1)
    box:SetPoint("CENTER", host, "CENTER", 0, 0)
    return box
end

-- The box at the size of what it holds, scaled down only when that would
-- not fit the step area (it fits at the step area's design size).
local function FitBox(box, ctx, w, h)
    local PP = (ctx and ctx.PP) or EllesmereUI.PanelPP
    PP.Size(box, w, h)
    local s = math.min(1, ((ctx and ctx.W) or w) / w, ((ctx and ctx.H) or h) / h)
    box:SetScale(s)
end

-------------------------------------------------------------------------------
--  Motion
-------------------------------------------------------------------------------
-- The hero's store over the wizard's picks: the engine's four calls, reading
-- and writing state.motion only (a key the engine does not know is ignored,
-- as the engine ignores it).
local function MotionStore(state)
    local known = {}
    for _, c in ipairs(EllesmereUI.Motion.CATEGORIES) do known[c.key] = true end
    local store = {}
    function store.IsOn(key) return state.motion[key] == true end
    function store.SetCategory(key, on)
        if known[key] then state.motion[key] = on and true or false end
    end
    function store.SetAll(on)
        for key in pairs(known) do state.motion[key] = on and true or false end
    end
    function store.AllOn()
        for key in pairs(known) do
            if state.motion[key] ~= true then return false end
        end
        return true
    end
    return store
end

W.Register({
    key = "motion",
    order = 3,
    title = "Pick your motion",
    subtitle = "How the interface moves: instant, the way the game does, or relaxed, one kind of motion at a time.",
    needsOptions = true,
    available = function() return true end,

    -- Picks saved before the wizard (read only) stay as they are; with none,
    -- the client's preselection: Relaxed on WoW Forever, Instant on retail.
    init = function(state, ctx)
        local Motion = EllesmereUI.Motion
        local picks, saved = {}, false
        for _, c in ipairs(Motion.CATEGORIES) do
            local on = Motion.IsOn(c.key) == true
            picks[c.key] = on
            if on then saved = true end
        end
        if not saved then
            local relaxed = IsForever(ctx)
            for key in pairs(picks) do picks[key] = relaxed end
        end
        state.motion = picks
    end,

    build = function(host, state, ctx)
        local handle = {}
        local Build = EllesmereUI._BuildMotionHero
        if not Build then return handle end
        local box = NewBox(host)
        local hero
        hero = Build(box, {
            store = MotionStore(state),
            heading = false,
            cardsTop = BADGE_PAD,
            -- The picked side's button reads Selected and stays lit, and its
            -- badge SELECTED (nothing is in use before Finish), as the Style
            -- step's cards. English: the card shell translates.
            inUseText = "Selected",
            badgeText = "SELECTED",
            inUsePickable = true,
            onPick = function()
                hero.refresh()
                Changed(ctx)
            end,
            onChanged = function() Changed(ctx) end,
        })
        if not hero then return handle end
        FitBox(box, ctx, hero.blockW, BADGE_PAD + hero.blockH)
        hero.refresh()
        function handle.refresh() hero.refresh() end
        return handle
    end,

    -- Every kind on Relaxed: one SetAll. Some: every kind off, then those on.
    -- None: nothing is written (a fresh install already moves instantly);
    -- picks saved before the wizard go off.
    apply = function(state)
        local Motion = EllesmereUI.Motion
        local picks = state.motion or {}
        local n, total = 0, 0
        for _, c in ipairs(Motion.CATEGORIES) do
            total = total + 1
            if picks[c.key] then n = n + 1 end
        end
        if n == 0 then
            for _, c in ipairs(Motion.CATEGORIES) do
                if Motion.IsOn(c.key) then
                    Motion.SetAll(false)
                    return
                end
            end
            return
        end
        if n == total then
            Motion.SetAll(true)
            return
        end
        Motion.SetAll(false)
        for _, c in ipairs(Motion.CATEGORIES) do
            if picks[c.key] then Motion.SetCategory(c.key, true) end
        end
    end,
})

-------------------------------------------------------------------------------
--  Theme
-------------------------------------------------------------------------------
-- The theme at Finish. The Style step's apply ran first in the same Finish
-- (EllesmereUI.BlizzStyle.ApplyAll), so every module's PROFILE now names the
-- picked look while each module still RENDERS the look it latched at load.
-- The theme engine's style gates ask the rendered look (BlizzStyle.Get, which
-- reads BlizzStyle.Active: a theme's corners and borders skip a module on
-- another style, and the Tracking Bars texture skips Blizzard Style), while
-- its bar texture routing asks the profile (BlizzStyle.ProfileStyle). Left
-- so, a stock pick would take the theme's corners and borders over the stock
-- look's own values. So the switch runs with Active answering from the
-- profile, the look the Finish reload renders: the result is the Theme tab's
-- after that reload. The engine's own Active is back right after, also when
-- the switch raises.
local function ProfileActive(key)
    local s = EllesmereUI.BlizzStyle.ProfileStyle(key)
    -- Active's answer for the WoW Forever variant is Blizzard Style.
    if s == "forever" then return "blizzard" end
    if s == "blizzard" or s == "classic" then return s end
    return "eui"
end

local function WithProfileStyles(fn)
    local BS = EllesmereUI.BlizzStyle
    if not (BS and BS.Active and BS.ProfileStyle) then return fn() end
    local active = BS.Active
    BS.Active = ProfileActive
    local ok, err = pcall(fn)
    BS.Active = active
    if not ok then error(err, 0) end
end
-- The new-user seeds that write through the Appearance controls run in the
-- same scope (EllesmereUI_SetupWizard.lua, the seed kit).
W.WithProfileStyles = WithProfileStyles

W.Register({
    key = "theme",
    order = 4,
    title = "Pick your theme",
    subtitle = "Corners, borders and bar textures for the EllesmereUI Style look. Fine-tune it later under Appearance.",
    needsOptions = true,
    available = function() return true end,

    init = function(state)
        state.theme = "clean"
    end,

    build = function(host, state, ctx)
        local handle = {}
        local Build = EllesmereUI._BuildThemeCards
        if not Build then return handle end
        local box = NewBox(host)
        local cs
        cs = Build(box, {
            topY = -BADGE_PAD,
            cardW = THEME_CARD_W, cardH = THEME_CARD_H, rowGap = THEME_ROW_GAP,
            perRow = THEME_PER_ROW, stageDrop = THEME_STAGE_DROP,
            buttonText = "Select",
            pickedText = "Selected",
            badgeText = "SELECTED",
            pickedPickable = true,
            isPicked = function(id) return state.theme == id end,
            onPick = function(id)
                state.theme = id
                cs.Repaint()
                Changed(ctx)
            end,
        })
        if not cs then return handle end

        local n = #cs.ids
        local rows = math.ceil(n / THEME_PER_ROW)
        local inRow = math.min(n, THEME_PER_ROW)
        local blockW = inRow * THEME_CARD_W + (inRow - 1) * SHELL_GAP
        local cardsH = BADGE_PAD + rows * THEME_CARD_H + (rows - 1) * THEME_ROW_GAP

        -- The line under the cards while the Style step's pick is a stock
        -- look; the box grows by it, so the step stays centered either way.
        local font = (ctx and ctx.font) or EllesmereUI.EXPRESSWAY
        local note = box:CreateFontString(nil, "OVERLAY")
        note:SetTextColor(1, 1, 1, 0.5)  -- the wizard's note look (W.NoteStyle)
        note:SetJustifyH("CENTER")
        note:SetJustifyV("MIDDLE")
        note:SetPoint("BOTTOM", box, "BOTTOM", 0, 0)
        note:SetWidth(blockW)
        note:SetHeight(NOTE_H)
        note:Hide()
        local noteFor = false
        local function PaintNote()
            local style = state.style
            local name = style and STOCK_NAMES[style]
            if (name and style or nil) == noteFor then return end
            noteFor = name and style or nil
            if not name then
                note:Hide()
                FitBox(box, ctx, blockW, cardsH)
                return
            end
            note:SetWordWrap(false)
            note:SetFont(font, NOTE_SIZE, "")
            note:SetText(EllesmereUI.Lf("Themes are made for EllesmereUI Style. With %1$s, a theme changes only bar textures and Dark Mode.",
                EllesmereUI.L(name)))
            local w = note.GetUnboundedStringWidth and note:GetUnboundedStringWidth() or note:GetStringWidth()
            if w and w > blockW then
                note:SetFont(font, math.max(NOTE_MIN, math.floor(NOTE_SIZE * blockW / w)), "")
                w = note.GetUnboundedStringWidth and note:GetUnboundedStringWidth() or note:GetStringWidth()
                if w and w > blockW then
                    note:SetFont(font, NOTE_MIN, "")
                    note:SetWordWrap(true)
                end
            end
            if note.SetMaxLines then note:SetMaxLines(2) end
            note:Show()
            FitBox(box, ctx, blockW, cardsH + NOTE_GAP + NOTE_H)
        end
        PaintNote()

        function handle.refresh()
            cs.Repaint()
            PaintNote()
        end
        return handle
    end,

    -- Clean is a fresh install's look: nothing to write. Another theme
    -- switches through the theme engine after the style (its own red line
    -- when it refuses: combat, an override being edited). The windows'
    -- Corner Radius 6 is a new-user seed, run after every step.
    apply = function(state)
        local id = state.theme
        local Themes = EllesmereUI._Themes
        if id ~= nil and id ~= "clean" and Themes and Themes.IsTheme(id) then
            WithProfileStyles(function() Themes.Switch(id) end)
        end
    end,
})
