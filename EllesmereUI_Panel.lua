if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Panel.lua
--  The options panel shell: main frame, sidebar, header, tabs, content
--  area, inline search, module registration, page selection, show/hide
--  and the sidebar unlock tip. Loads right after EllesmereUI.lua.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
-- Private namespace shared with EllesmereUI.lua (module registry, sidebar model).
local _, EUI_NS = ...
EUI_NS = EUI_NS.__euiCoreNS or EUI_NS  -- standalone builds: the core's own table (EllesmereUI.lua)

local PP                  = EllesmereUI.PP
local PanelPP             = EllesmereUI.PanelPP
local MakeFont            = EllesmereUI.MakeFont
local SolidTex            = EllesmereUI.SolidTex
local lerp                = EllesmereUI.lerp
local RegAccent           = EllesmereUI.RegAccent
local ResetRowCounters    = EllesmereUI.ResetRowCounters
local ResolveFactionTheme = EllesmereUI._ResolveFactionTheme
local ELLESMERE_GREEN     = EllesmereUI.ELLESMERE_GREEN
local BORDER_COLOR        = EllesmereUI.BORDER_COLOR
local DARK_BG             = EllesmereUI.DARK_BG
local TEXT_DIM            = EllesmereUI.TEXT_DIM
local TEXT_SECTION        = EllesmereUI.TEXT_SECTION
local CONTENT_PAD         = EllesmereUI.CONTENT_PAD
local STYLE               = EllesmereUI._STYLE
local THEME_BG_FILES      = EllesmereUI._THEME_BG_FILES
local IS_STANDALONE       = EllesmereUI._IS_STANDALONE
local MEDIA_PATH          = EllesmereUI.MEDIA_PATH
local ICONS_PATH          = EllesmereUI.ICONS_PATH
local ADDON_ROSTER        = EllesmereUI.ADDON_ROSTER
local CLASS_ART_MAP       = EllesmereUI.CLASS_ART_MAP
local playerClass         = EllesmereUI._playerClass
local modules             = EUI_NS.modules
local _widgetRefreshList  = EllesmereUI._widgetRefreshList
local IsAddonLoaded       = C_AddOns.IsAddOnLoaded

-------------------------------------------------------------------------------
--  What the shared pages offer in a standalone build (one module): one row per
--  module, the ONE place that says it. EllesmereUI._Offers(what) asks for the
--  build's own module, EllesmereUI._Offers(what, item) for one word of a list.
--  In the suite everything is offered. A module with no row here is offered
--  everything too.
--    style, theme, glows       those Appearance tabs
--    icons, bars, windows      the look tabs: the controls the module's look
--                              adapter has (EUI_Appearance_Adapters_*.lua)
--    cards                     the look tabs that hold a texture card of it
--    samples                   the look tabs whose preview draws it
--    numbers, fullNumbers      Text: the value types it writes; the full-number tags
--    iconText                  Text: its entry of Outline Icon Text
--    power, resource           Colors: those palettes (every module has class colors)
--    darken                    Colors: the darkening it reads, where it has no Dark Mode
--    dark                      Bars: Dark Mode ("opacity": its two opacities too)
--    movers                    Unlock Mode; points, overlap: its two General rows
--    edit                      Click to Edit Anything
--    overrides, glyph          the Overrides tab; the tab bar's override button
--    gamepad                   Global Settings > Gamepad, its section
--    timers, swiftmend         those two General rows
--    spin                      Party Mode's Spinning targets
--    export                    Export Profile (else Full Export alone)
-------------------------------------------------------------------------------
do
    local own
    if IS_STANDALONE then
        local FV = EllesmereUI.IS_FOREVER == true
        local ICONS, ALL_ICONS = "radius borderColor borderStyle borderSize crop", "radius borderColor borderStyle borderSize shape crop"
        local BARS, ROUND_BARS = "radius borderStyle borderSize borderColor texture", "radius borderStyle borderSize borderColor texture corners"
        local WINDOW = "radius borderStyle borderSize borderColor"
        own = ({
            EllesmereUIActionBars = { style = true, theme = true, glows = true, icons = ALL_ICONS, bars = BARS,
                cards = "bars", samples = "icons", iconText = "actionBars", darken = "class", movers = true, points = true,
                overlap = true, edit = true, overrides = true, glyph = true, gamepad = "actionBars", swiftmend = true, spin = "actionBars",
                export = true },
            EllesmereUIUnitFrames = { style = true, theme = true, glows = true, icons = ALL_ICONS, bars = ROUND_BARS,
                cards = "bars", samples = "icons bars", numbers = "health power maxHealth absorb bossHealth", fullNumbers = true,
                iconText = "unitFrames", power = true, resource = true, dark = "opacity", movers = true, points = true,
                overlap = true, edit = true, overrides = true, glyph = true, gamepad = "unitFrames", timers = true,
                spin = "unitFrames", export = true },
            EllesmereUIRaidFrames = { style = true, theme = true, glows = true, icons = ICONS, bars = ROUND_BARS,
                cards = "bars", samples = "icons bars", numbers = "health power maxHealth absorb", fullNumbers = true,
                iconText = "raidFrames", power = true, dark = "opacity", movers = true, points = true, overlap = true,
                edit = true, overrides = true, glyph = true, timers = true, spin = "partyFrames raidFrames", export = true },
            EllesmereUINameplates = { style = true, theme = true, glows = true, icons = ICONS, bars = ROUND_BARS,
                cards = "bars", samples = "icons bars", numbers = "health maxHealth absorb", fullNumbers = true, power = true,
                darken = "class resource power", overrides = true, glyph = true, timers = true, export = true },
            EllesmereUICooldownManager = { style = true, theme = true, glows = true, icons = ALL_ICONS, bars = BARS,
                cards = "bars", samples = "icons", iconText = "cdm", darken = "class", movers = true, points = true,
                overlap = true, edit = true, overrides = true, glyph = true, timers = true, swiftmend = true, export = true },
            EllesmereUIResourceBars = { style = true, theme = true, icons = WINDOW, bars = ROUND_BARS, cards = "bars",
                samples = "bars", numbers = "health power maxHealth", fullNumbers = true, power = true, resource = true,
                dark = "plain", movers = true, points = true, overlap = true, edit = true, overrides = true, glyph = true,
                gamepad = "resourceBars", timers = true, spin = "resource power", export = true },
            EllesmereUIAuraBuffReminders = { theme = true, glows = true, icons = ALL_ICONS, samples = "icons", power = true,
                darken = "class power", movers = true, points = not FV, overlap = not FV, edit = true, overrides = true,
                timers = true, export = true },
            EllesmereUIBags = { style = FV, iconText = "bags", darken = "class", edit = true, export = true },
            EllesmereUIBlizzardSkin = EllesmereUI._FRIENDS_ONLY and { export = true } or { style = true, theme = true, bars = ROUND_BARS, windows = WINDOW,
                cards = not FV and "bars", samples = "windows", power = true, darken = "class power", movers = true,
                points = not FV, overlap = true, edit = true, overrides = true, export = true },
            EllesmereUIChat = { style = true, theme = true, windows = WINDOW, cards = "windows", samples = "windows",
                darken = "class", movers = true, overlap = true, edit = true, overrides = true, glyph = true, export = true },
            EllesmereUIDamageMeters = { style = true, theme = true, bars = BARS, windows = WINDOW, cards = "bars",
                samples = "bars", numbers = "meter", darken = "class", movers = true, points = true, overlap = true,
                edit = true, overrides = true, export = true },
            EllesmereUIDataBars = { theme = true, bars = BARS, cards = "bars", darken = "class", movers = true,
                points = true, overlap = true, edit = true, overrides = true, glyph = true, spin = "dataBars", export = true },
            EllesmereUIForeverEssentials = { style = true, bars = "borderStyle borderSize borderColor texture",
                windows = "borderStyle borderSize borderColor", numbers = "meter", darken = "class", movers = true,
                points = true, overlap = true, edit = true, overrides = true },
            EllesmereUIGroupFinder = { theme = true, windows = "borderColor", darken = "class", export = true },
            EllesmereUIMinimap = { style = true, darken = "class", movers = true, edit = true, overrides = true, glyph = true,
                export = true },
            EllesmereUIMythicTimer = { theme = true, glows = true, bars = BARS, cards = "bars", numbers = "meter",
                darken = "class", movers = true, points = true, overlap = true, edit = true, overrides = true, timers = true,
                export = true },
            EllesmereUIQoL = { theme = true, icons = not FV and ALL_ICONS, bars = BARS, cards = "bars",
                samples = not FV and "icons", darken = "class", movers = true, points = true, overlap = true, edit = true,
                overrides = true, spin = "waypointArrow", export = true },
            EllesmereUIQuestTracker = { style = true, theme = true, windows = WINDOW, samples = "windows", darken = "class",
                movers = true, edit = true, export = true },
            EllesmereUIQuickdraw = { export = true },
        })[(...)]
    end
    function EllesmereUI._Offers(what, item)
        if not own then return true end
        local v = own[what]
        if not item then return v and true or false end
        return type(v) == "string" and (" " .. v .. " "):find(" " .. item .. " ", 1, true) ~= nil
    end
    -- Nothing to move: /unlock (EllesmereUI.lua) stays free for other addons.
    if own and not own.movers then
        SLASH_EUIUNLOCK1, SlashCmdList.EUIUNLOCK = nil, nil
    end
end

-- The sidebar power button's confirm: switch a module on or off, reloading from
-- the click. Also a What's New card that offers to switch on a module that is
-- off (entry.enable, EUI_WhatsNew_Options.lua).
function EllesmereUI.ConfirmModuleToggle(folder, display)
    local enabled = IsAddonLoaded(folder)
    local action = enabled and "disable" or "enable"
    EllesmereUI:ShowConfirmPopup({
        title       = EllesmereUI.Lf("%1$s Module", enabled and EllesmereUI.L("Disable") or EllesmereUI.L("Enable")),
        message     = EllesmereUI.Lf("Are you sure you want to %1$s %2$s?", EllesmereUI.L(action), EllesmereUI.L(display)),
        confirmText = enabled and "Disable & Reload" or "Enable & Reload",
        cancelText  = "Cancel",
        reload      = true,
        onConfirm   = function()
            if folder == "EllesmereUIBags" and EllesmereUIDB then
                EllesmereUIDB.bagsUserChosen = true
            end
            if enabled then
                C_AddOns.DisableAddOn(folder)
            else
                C_AddOns.EnableAddOn(folder)
            end
        end,
    })
end

-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off. The
-- setter also puts it on the namespace for the popups (EllesmereUI_Popups.lua).
local M
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v; EUI_NS._motion = v end

-- ONE paste point for Ellesmere's Twitch channel (the footer's Twitch icon and
-- the EUI Legends page's donate link).
EllesmereUI.TWITCH_URL = "https://www.twitch.tv/ellesmere_gaming"

-- Sidebar nav states
local NAV_SELECTED_TEXT   = { r = STYLE.TEXT_WHITE_R, g = STYLE.TEXT_WHITE_G, b = STYLE.TEXT_WHITE_B, a = 1 }
local NAV_SELECTED_ICON_A = 1
local NAV_ENABLED_TEXT    = { r = STYLE.TEXT_WHITE_R, g = STYLE.TEXT_WHITE_G, b = STYLE.TEXT_WHITE_B, a = 0.6 }
local NAV_ENABLED_ICON_A  = 0.60
local NAV_DISABLED_TEXT   = { r = 1, g = 1, b = 1, a = 0.11 }
local NAV_DISABLED_ICON_A = 0.20
local NAV_HOVER_ENABLED_TEXT  = { r = 1, g = 1, b = 1, a = 0.86 }
local NAV_HOVER_DISABLED_TEXT = { r = 1, g = 1, b = 1, a = 0.39 }
-- The Click to Edit Anything row's icon art (media/icons/sidebar).
local EDIT_ICON_ON  = "click-to-edit-on.png"
local EDIT_ICON_OFF = "click-to-edit-off.png"

local BG_WIDTH, BG_HEIGHT = 1500, 1154
local CLICK_W, CLICK_H    = 1300, 946
local SIDEBAR_W  = 295
local HEADER_H   = 138      -- title + desc + banner glow + dark band for tabs
local TAB_BAR_H  = 40
local FOOTER_H   = 82

local mainFrame, bgFrame, clickArea, sidebar, contentFrame
local headerFrame, tabBar, scrollFrame, scrollChild, footerFrame, contentHeaderFrame

-- A close the player asks for (Escape, the window's X and Close buttons, the
-- toggle). It hides the window at once, also with Relaxed Animations on: only
-- the opening fades (owner 2026-11-30).
local function ClosePanel()
    if mainFrame and mainFrame:IsShown() then mainFrame:Hide() end
end
local sidebarButtons = {}
EUI_NS.sidebarButtons = sidebarButtons
local activeModule, activePage
local _lastPagePerModule = {}
local scrollTarget = 0
local isSmoothing = false
local smoothFrame
local UpdateScrollThumb
local suppressScrollRangeChanged = false
local lastHeaderPadded = false
local skipScrollChildReanchor = false
-- Relaxed Animations: lands the page fold now (EllesmereUI._PageFold, with the
-- page passes below); set at load, called only while the feature is on.
local PageFoldLand

local function ClearWidgetRefreshList()
    for i = 1, #_widgetRefreshList do _widgetRefreshList[i] = nil end
end

-- Snapshot/restore the refresh registry around off-screen widget builds (search-index
-- pre-build) so an unviewed page never leaks refresh closures into the displayed list.
function EllesmereUI._SnapshotAndClearWidgetRefreshList()
    local snap = {}
    for i = 1, #_widgetRefreshList do snap[i] = _widgetRefreshList[i] end
    ClearWidgetRefreshList()
    return snap
end
function EllesmereUI._RestoreWidgetRefreshList(snap)
    ClearWidgetRefreshList()
    for i = 1, #snap do _widgetRefreshList[i] = snap[i] end
end

-- The refresh RefreshPage put off while the panel was closed or folded to the
-- mini window (a forced pass, or the fast path's widget re-read): run once, for
-- the page then shown, when the panel shows again (the on-show callback ahead
-- of the module OnShow handlers, and the unfold).
local function RunDeferredRefresh()
    if EllesmereUI._pendingForceRefresh then
        EllesmereUI._pendingForceRefresh = nil
        -- the pass dresses every widget at its current value
        EllesmereUI._pendingFastRefresh = nil
        EllesmereUI:RefreshPage(true)
    elseif EllesmereUI._pendingFastRefresh then
        EllesmereUI._pendingFastRefresh = nil
        for i = 1, #_widgetRefreshList do _widgetRefreshList[i]() end
    end
end

-- Hide all children/regions of a frame without orphaning them
local HideAllChildren
do
    local _hideAllScratch = {}
    local function _packIntoScratch(...)
        local n = select("#", ...)
        for i = 1, n do _hideAllScratch[i] = select(i, ...) end
        return n
    end
    -- Hiders of the custom root frames modules parent to the scroll frame itself
    -- (beside the scroll child: manager pages, Profiles): every registered one runs.
    local _scrollRootHiders = {}
    function EllesmereUI._AddScrollRootHider(fn)
        for i = 1, #_scrollRootHiders do
            if _scrollRootHiders[i] == fn then return end
        end
        _scrollRootHiders[#_scrollRootHiders + 1] = fn
    end
    HideAllChildren = function(parent, keepSet)
        -- Pack children into reusable scratch table (one GetChildren call)
        local n = _packIntoScratch(parent:GetChildren())
        for i = 1, n do
            if not (keepSet and keepSet[_hideAllScratch[i]]) then _hideAllScratch[i]:Hide() end
            _hideAllScratch[i] = nil
        end
        n = _packIntoScratch(parent:GetRegions())
        for i = 1, n do
            if not (keepSet and keepSet[_hideAllScratch[i]]) then _hideAllScratch[i]:Hide() end
            _hideAllScratch[i] = nil
        end
        -- Also hide custom root frames parented to scrollFrame (bypass scroll child)
        for i = 1, #_scrollRootHiders do _scrollRootHiders[i]() end
        if EllesmereUI._hideScrollFrameRoots then
            EllesmereUI._hideScrollFrameRoots()
        end
    end
end

-- Page reuse (EllesmereUIOptions/EllesmereUI_FramePool.lua). The owners of the
-- pool's kept page wrappers and header roots, and the header roots' state: one
-- kept root per suite page (key "module::page"), its height when it was left,
-- and whether it must be dressed again before it shows (stale).
EUI_NS.wrapperOwner = EUI_NS.wrapperOwner or {}
EUI_NS.headerOwner = EUI_NS.headerOwner or {}
EUI_NS.hdr = EUI_NS.hdr or { roots = {}, isRoot = {}, height = {}, stale = {}, active = nil }

-- A kept header root's children and regions the pool does not manage (made by
-- builders that create without it) are dropped exactly as a header's children
-- always were, hidden and detached, when the header is cleared or invalidated:
-- code that tests GetParent() sees them gone, as before.
function EUI_NS.DropRootForeign(root)
    local managed = EUI_NS.PoolManaged
    local kids = { root:GetChildren() }
    for i = 1, #kids do
        local k = kids[i]
        if not (managed and managed(k)) then k:Hide(); k:SetParent(nil) end
    end
    local regs = { root:GetRegions() }
    for i = 1, #regs do
        local r = regs[i]
        if not (managed and managed(r)) then r:Hide(); r:SetParent(nil) end
    end
end

-- OnShow callbacks -- available immediately; mainFrame hooks in when created
local _onShowCallbacks = {}
function EllesmereUI:RegisterOnShow(fn)
    _onShowCallbacks[#_onShowCallbacks + 1] = fn
end

-- OnHide callbacks -- fired when the settings panel closes
local _onHideCallbacks = {}
function EllesmereUI:RegisterOnHide(fn)
    _onHideCallbacks[#_onHideCallbacks + 1] = fn
end

-- Ends an open color picker as its Cancel does. The picker writes into the
-- settings that are live, so whatever puts other values there (a profile
-- switch, an override session or layer) ends it first: its Cancel then still
-- reaches the settings it was opened on.
function EllesmereUI._EndColorPicker()
    local picker = EllesmereUI._colorPickerPopup
    if picker and picker:IsShown() then picker:Hide() end
end

-------------------------------------------------------------------------------
--  Tab helpers  (forward-declared, defined before CreateMainFrame uses them)
-------------------------------------------------------------------------------
local ClearTabs, CreateTabButton, BuildTabs, UpdateTabHighlight
local UpdateSidebarHighlight, ClearContent

-------------------------------------------------------------------------------
--  Build Main Frame
-------------------------------------------------------------------------------
local function BuildFrame()
    -----------------------------------------------------------------------
    --  Root frame + scaling
    -----------------------------------------------------------------------
    mainFrame = CreateFrame("Frame", "EllesmereUIFrame", UIParent)
    EllesmereUI._mainFrame = mainFrame
    mainFrame:SetSize(BG_WIDTH, BG_HEIGHT)
    mainFrame:SetPoint("CENTER")
    mainFrame:SetFrameStrata("DIALOG")
    mainFrame:SetFrameLevel(100)
    mainFrame:Hide()
    mainFrame:EnableMouse(false)
    mainFrame:SetMovable(true)
    mainFrame:SetScript("OnShow", function()
        -- Recalculate pixel-perfect base scale on every open so resolution / UIParent scale changes apply
        local physW2 = (GetPhysicalScreenSize())
        local baseScale2 = GetScreenWidth() / physW2
        local userScale2 = (EllesmereUIDB and EllesmereUIDB.panelScale) or 1.0
        mainFrame:SetScale(baseScale2 * userScale2)
        -- Re-sync PanelPP mult for the (possibly new) scale
        if EllesmereUI.PanelPP then EllesmereUI.PanelPP.UpdateMult() end
        -- The mini window was dragged and then closed: open with the panel on screen.
        if EllesmereUI._panelNudge then EllesmereUI._KeepPanelOnScreen() end
        -- Relaxed Animations: the window body fades in at the windows' pace
        -- (never mainFrame, whose alpha is the Window Opacity
        -- slider's). The panel's own surfaces all hang under the body.
        if M then M.Arrive(EllesmereUI._panelBody, "window") end
        -- Panel borders are resnapped by the tab-switch ResnapBordersUnder (active page only, ~2ms);
        -- a global ResnapAllBorders here costs ~74ms and is unnecessary, since non-panel borders have their own scale and resnap triggers.
        -- Each callback guarded: one that raises (another addon's) is reported and the rest still run.
        for _, fn in ipairs(_onShowCallbacks) do xpcall(fn, EUI_NS.ReportError) end
        -- Controller cursor: every open is one the player asked for (slash, button,
        -- binding, pause menu), so bring the gamepad pointer up.
        if EllesmereUI.PadNative() then EllesmereUI.RaiseGamePadCursor() end
    end)
    mainFrame:SetScript("OnHide", function()
        -- Before anything else on a close: an override session that a later
        -- OnHide hook ends still holds its own values here.
        EllesmereUI._EndColorPicker()
        -- Relaxed Animations: a page fold still gliding lands.
        if M then PageFoldLand() end
        -- Every close path (Escape, combat, the mini window's X) unfolds a collapsed
        -- window, so the next open is always the full panel. A parent hiding it
        -- (Alt-Z, a cinematic) leaves it shown: it stays folded and comes back as it was.
        if EllesmereUI._panelCollapsed and not mainFrame:IsShown() then
            EllesmereUI._SetPanelCollapsed(false)
        end
        -- Close the sidebar sync popup so it never lingers after the window is dismissed.
        EllesmereUI.CloseSyncPopup()
        if _onHideCallbacks then
            for _, fn in ipairs(_onHideCallbacks) do xpcall(fn, EUI_NS.ReportError) end
        end
        -- Built pages stay cached for the session: frames can never be freed, so
        -- dropping them on close would only turn every revisit into a rebuild.
    end)

    -- Pixel-perfect scale: make 1 WoW unit = 1 screen pixel
    local physW = (GetPhysicalScreenSize())
    local baseScale = GetScreenWidth() / physW
    local userScale = (EllesmereUIDB and EllesmereUIDB.panelScale) or 1.0
    mainFrame:SetScale(baseScale * userScale)
    -- Initialize PanelPP mult for the saved user scale
    if EllesmereUI.PanelPP then EllesmereUI.PanelPP.UpdateMult() end

    -- Escape closes an open dropdown or cog popup first (EUI_Options_Shortcuts.lua).
    EllesmereUI.RegisterEscapeClose(mainFrame, { onEscape = function()
        local step = EllesmereUI._PanelEscapeStep
        if step and step() then return end
        ClosePanel()
    end })

    -- Panel body: every surface of the window hangs under it (parent panel-owned
    -- frames to EllesmereUI._panelBody, not to mainFrame), so collapsing hides the
    -- whole window while mainFrame -- the open options session -- stays shown.
    local body = CreateFrame("Frame", nil, mainFrame)
    body:SetAllPoints(mainFrame)
    body:SetFrameLevel(mainFrame:GetFrameLevel())
    EllesmereUI._panelBody = body

    -----------------------------------------------------------------------
    --  Background texture  (dual-layer crossfade for smooth transitions)
    -----------------------------------------------------------------------
    bgFrame = CreateFrame("Frame", nil, body)
    bgFrame:SetAllPoints(mainFrame)
    bgFrame:SetFrameLevel(mainFrame:GetFrameLevel())
    bgFrame:EnableMouse(false)
    bgFrame:SetAlpha(1)  -- mainFrame controls overall window opacity

    -- Permanent base background: backdrop shadow (always visible behind everything)
    local bgBase = bgFrame:CreateTexture(nil, "BACKGROUND", nil, -1)
    bgBase:SetTexture(MEDIA_PATH .. "backgrounds\\eui-bg.png")
    bgBase:SetAllPoints()
    bgBase:SetAlpha(1)

    -- Two crossfade layers (A = current, B = incoming). Only the active layer holds a
    -- texture; the idle one is cleared after each transition to free GPU memory.
    local bgA = bgFrame:CreateTexture(nil, "BACKGROUND", nil, 0)
    bgA:SetAllPoints()
    bgA:SetAlpha(1)

    local bgB = bgFrame:CreateTexture(nil, "BACKGROUND", nil, 1)
    bgB:SetAllPoints()
    bgB:SetAlpha(0)

    -- Track which layer is "front" (the one fading in)
    local bgFront, bgBack = bgA, bgB
    local bgFadeProgress = 1  -- 1 = fully transitioned (front is fully visible)
    local BG_FADE_DURATION = 0.5

    -- Title-bar theme boxes (the collapse button's box and the collapsed mini
    -- window): one table, so they cost this function a single local. See tbox.Paint.
    local tbox = {}

    -- Accent hue via desaturate + vertex tint: base images are teal, so desaturating
    -- removes the hue and vertex color re-tints to the chosen accent. Horde/Alliance
    -- have dedicated background images and are used as-is (never desaturated/tinted).
    -- TintColor returns nil for those, else the vertex color of the desaturated art.
    function tbox.TintColor(theme, r, g, b)
        if theme == "EllesmereUI" or theme == "EllesmereUI Original" or theme == "EllesmereUI Forever"
           or theme == "Horde" or theme == "Alliance" or theme == "Midnight" or theme == "Dark"
           or theme == "Pixels" then
            -- These themes use their native bg as-is (or no bg for Dark)
            return nil
        end
        local minBright = 1.10
        local maxBright = 1.60
        local floor     = 0.08
        local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        local darkFactor = 1 - lum
        local bright = minBright + darkFactor * (maxBright - minBright)
        return math.min(floor + r * bright, 1), math.min(floor + g * bright, 1), math.min(floor + b * bright, 1)
    end
    local function ApplyBgTintToLayer(layer, theme, r, g, b)
        local fr, fg, fb = tbox.TintColor(theme, r, g, b)
        if fr then
            layer:SetDesaturated(true)
            layer:SetVertexColor(fr, fg, fb, 1)
        else
            layer:SetDesaturated(false)
            layer:SetVertexColor(1, 1, 1, 1)
        end
    end

    -- A color picked off the art (r, g, b), as the art shows it under the theme's tint.
    function tbox.Tinted(theme, tr, tg, tb, r, g, b)
        local fr, fg, fb = tbox.TintColor(theme, tr, tg, tb)
        if not fr then return r, g, b end
        local lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return lum * fr, lum * fg, lum * fb
    end

    -- Active theme and its color (the tint input), for painting outside a theme change.
    function tbox.Theme()
        local theme = ResolveFactionTheme(EllesmereUIDB and EllesmereUIDB.activeTheme or EllesmereUI.DEFAULT_THEME)
        return theme, EllesmereUI.ResolveThemeColor(theme)
    end

    -- Glyph cuts of EllesmereUI.RESIZE_ICON (texcoords), plus an optical nudge
    -- (x, y canvas units; y down): the expand arrow 1 toward its tail, the
    -- collapse arrow 1 right and 1 down. Field 7: size change from the art's
    -- glyph size (the collapse arrow 1 smaller).
    tbox.GLYPH = {
        collapse = { 5 / 30, 15 / 30, 16 / 30, 26 / 30, 1, 1, -1 }, -- down-left
        expand   = { 17 / 30, 27 / 30, 4 / 30, 14 / 30, -1, 1 },   -- up-right
    }

    -- Canvas distance from the painted close box to its copy (the collapse box).
    -- A multiple of 4 keeps the copy on the art's pixel grid at the 75% and 125%
    -- panel scales as well as at 100/150/200%, so its border matches the original.
    tbox.DX = 48

    -- A theme box is a copy of the close box painted into the theme art
    -- (EllesmereUI.THEME_CLOSE_BOX), cut from the same art: its border as four
    -- strips (top and bottom carry the corners; the open centre shows the art
    -- below), dx canvas units left of the painted box, plus an arrow glyph in the
    -- X's colors. owner holds the textures; canvas point (ox, oy) sits on
    -- anchor's TOPLEFT. With no glyph it is a hover glow instead: the border
    -- ring alone, additive, in owner's highlight layer.
    function tbox.New(owner, anchor, ox, oy, dx, glyph)
        local set = { anchor = anchor, ox = ox, oy = oy, dx = dx, glyph = glyph, alpha = 1, s = {} }
        for i = 1, 4 do
            local t = owner:CreateTexture(nil, glyph and "BACKGROUND" or "HIGHLIGHT")
            if not glyph then t:SetBlendMode("ADD") end
            set.s[i] = t
        end
        if glyph then
            local tc = tbox.GLYPH[glyph]
            local icon = EllesmereUI.RESIZE_ICON
            set.shadow = owner:CreateTexture(nil, "BORDER")
            set.base = owner:CreateTexture(nil, "BORDER")
            set.acc = owner:CreateTexture(nil, "BORDER")
            set.shadow:SetTexture(icon)
            set.base:SetTexture(icon)
            set.acc:SetTexture(icon)
            set.shadow:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
            set.base:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
            set.acc:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
            set.shadow:SetVertexColor(0, 0, 0, 1)
            local acc = set.acc
            RegAccent({ type = "callback", fn = function(r, g, b)
                acc:SetVertexColor(r, g, b, acc:GetAlpha())
            end })
        end
        return set
    end

    -- Draw order of a glyph set: strips at BACKGROUND stripSub, glyph pieces
    -- (rim, color, accent) at BORDER glyphSub, +2, +4.
    function tbox.Layer(set, stripSub, glyphSub)
        for i = 1, 4 do set.s[i]:SetDrawLayer("BACKGROUND", stripSub) end
        set.shadow:SetDrawLayer("BORDER", glyphSub)
        set.base:SetDrawLayer("BORDER", glyphSub + 2)
        set.acc:SetDrawLayer("BORDER", glyphSub + 4)
    end

    -- Show a set at alpha a (0 hides it). Texture alpha and vertex alpha are one
    -- channel, so every repaint ends here to put the set's alpha back.
    function tbox.Alpha(set, a)
        set.alpha = a
        local spec = set.spec
        local shown = a > 0 and spec ~= nil
        for i = 1, 4 do
            local t = set.s[i]
            t:SetShown(shown)
            t:SetAlpha(a)
        end
        if set.base then
            set.base:SetShown(shown)
            set.base:SetAlpha(a)
            local sh = shown and spec.sh or 0
            set.shadow:SetShown(sh > 0)
            set.shadow:SetAlpha(sh * a)
            local acc = shown and spec.acc or 0
            set.acc:SetShown(acc > 0)
            set.acc:SetAlpha(acc * a)
        end
    end

    -- Paint a set from the theme's art (tr, tg, tb = the theme color, the tint input).
    function tbox.Paint(set, theme, tr, tg, tb)
        local file = THEME_BG_FILES[theme] or THEME_BG_FILES["EllesmereUI"]
        local spec = EllesmereUI.THEME_CLOSE_BOX[file]
        set.spec = spec
        if spec then
            local path = MEDIA_PATH .. file
            -- A copy takes the whole tight rect at a 6 unit depth (halo, border and
            -- inner line, clear of the X); a glow takes just the border line, so the
            -- flat fill and the corners outside the rounded border never light up.
            local x, y, w, h, S = spec.x, spec.y, spec.w, spec.h, 6
            if not set.base then x, y, w, h, S = spec.bx, spec.by, spec.bw, spec.bh, spec.bd end
            local px, py = x - set.dx - set.ox, y - set.oy
            for i = 1, 4 do
                local sx, sy, sw, sh = 0, 0, w, S                          -- top
                if i == 2 then sy = h - S                                   -- bottom
                elseif i == 3 then sy, sw, sh = S, S, h - 2 * S             -- left
                elseif i == 4 then sx, sy, sw, sh = w - S, S, S, h - 2 * S  -- right
                end
                local t = set.s[i]
                t:SetTexture(path)
                t:SetTexCoord((x + sx) / BG_WIDTH, (x + sx + sw) / BG_WIDTH, (y + sy) / BG_HEIGHT, (y + sy + sh) / BG_HEIGHT)
                t:SetSize(sw, sh)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", set.anchor, "TOPLEFT", px + sx, -(py + sy))
                ApplyBgTintToLayer(t, theme, tr, tg, tb)
            end
            if set.base then
                local tc = tbox.GLYPH[set.glyph]
                local cx, cy = spec.gx - set.dx + tc[5] - set.ox, spec.gy + tc[6] - set.oy
                local gs = (spec.gs or 16) + (tc[7] or 0)   -- the rim is 2 units wider than the glyph
                set.shadow:SetSize(gs + 2, gs + 2)
                set.base:SetSize(gs, gs)
                set.acc:SetSize(gs, gs)
                set.shadow:ClearAllPoints()
                set.shadow:SetPoint("CENTER", set.anchor, "TOPLEFT", cx, -cy)
                set.base:ClearAllPoints()
                set.base:SetPoint("CENTER", set.anchor, "TOPLEFT", cx, -cy)
                set.acc:ClearAllPoints()
                set.acc:SetPoint("CENTER", set.anchor, "TOPLEFT", cx, -cy)
                local r, g, b = tbox.Tinted(theme, tr, tg, tb, spec.r, spec.g, spec.b)
                set.base:SetVertexColor(r, g, b, 1)
                set.acc:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            end
        end
        tbox.Alpha(set, set.alpha)
    end

    -- Hover glow and tooltip for a title-bar box's hit area: the box border again,
    -- additive, shown by the button's highlight layer and brighter while pressed.
    -- Painted on enter from the art in use, so it costs nothing until hovered.
    function tbox.Hover(btn, anchor, ox, oy, dx, tip)
        local glow = tbox.New(btn, anchor, ox, oy, dx)
        btn:SetScript("OnEnter", function(self)
            glow.alpha = 0.5
            tbox.Paint(glow, tbox.Theme())
            if tip then EllesmereUI.ShowWidgetTooltip(self, tip) end
        end)
        btn:SetScript("OnLeave", function()
            if tip then EllesmereUI.HideWidgetTooltip() end
        end)
        btn:SetScript("OnMouseDown", function() tbox.Alpha(glow, 0.85) end)
        btn:SetScript("OnMouseUp", function() tbox.Alpha(glow, 0.5) end)
    end

    -- The collapse box: a front/back pair on bgFrame that swaps and crossfades
    -- with the theme art it is cut from (ApplyThemeBG, bgFadeTicker).
    tbox.front = tbox.New(bgFrame, bgFrame, 0, 0, tbox.DX, "collapse")
    tbox.back = tbox.New(bgFrame, bgFrame, 0, 0, tbox.DX, "collapse")
    tbox.Layer(tbox.front, 4, 1)
    tbox.Layer(tbox.back, 3, 0)

    -- Background crossfade ticker: old stays solid, new fades in on top with the same
    -- ease-in-out curve as the accent transition, so both animations track visually.
    local bgFadeTicker = CreateFrame("Frame", nil, bgFrame)
    bgFadeTicker:Hide()
    bgFadeTicker:SetScript("OnUpdate", function(self, elapsed)
        bgFadeProgress = bgFadeProgress + elapsed / BG_FADE_DURATION
        -- The accent overlay sits above both layers, so it is driven here only while
        -- a theme that has one is entering (dir 1) or leaving (dir -1).
        local ov = bgFrame._accentOverlayDir and bgFrame._accentOverlay
        if bgFadeProgress >= 1 then
            bgFadeProgress = 1
            bgFront:SetAlpha(1)
            -- The collapse box pair is not occluded (its rect differs per art), so
            -- the outgoing one hides.
            tbox.Alpha(tbox.front, 1)
            tbox.Alpha(tbox.back, 0)
            -- bgBack stays solid behind bgFront (occluded, zero cost). NEVER clear it
            -- here (single-frame flash); the next ApplyThemeBG replaces its texture.
            if ov then
                if bgFrame._accentOverlayDir > 0 then
                    ov:SetAlpha(1)
                else
                    -- Faded out over the new theme: empty it so it holds no texture.
                    ov:Hide()
                    ov:SetTexture(nil)
                    bgFrame._accentOverlayPath = nil
                end
                bgFrame._accentOverlayDir = nil
            end
            self:Hide()
        else
            -- Ease-in-out: slow start, fast middle, slow end
            local t = bgFadeProgress
            t = t < 0.5 and (2 * t * t) or (1 - (-2 * t + 2) * (-2 * t + 2) / 2)
            bgBack:SetAlpha(1)
            bgFront:SetAlpha(t)
            tbox.Alpha(tbox.front, t)
            -- The outgoing box stays near solid until late, like bgBack: a plain
            -- 1 - t leaves both boxes part-transparent mid-fade and they dim.
            tbox.Alpha(tbox.back, 1 - t * t * t)
            if ov then
                local from = bgFrame._accentOverlayFrom
                if bgFrame._accentOverlayDir > 0 then
                    ov:SetAlpha(from + (1 - from) * t)
                else
                    ov:SetAlpha(from * (1 - t))
                end
            end
        end
    end)

    -- Accent overlay (EllesmereUI.THEME_ACCENT_OVERLAYS): one texture above the
    -- crossfade pair (BACKGROUND 2), on our own bgFrame, tinted with the live UI
    -- accent through a single RegAccent entry made when it is created. It is built
    -- on the first apply of a theme that has one; a theme without one fades it out
    -- and empties it, so it costs nothing while unused. faded = false (the panel's
    -- first build) shows it at once instead of fading it in.
    local function ApplyThemeAccentOverlay(theme, faded)
        local spec = EllesmereUI.THEME_ACCENT_OVERLAYS[theme]
        local ov = bgFrame._accentOverlay
        if not spec then
            if ov and ov:IsShown() then
                bgFrame._accentOverlayFrom = ov:GetAlpha()
                bgFrame._accentOverlayDir = -1
            end
            return
        end
        if not ov then
            ov = bgFrame:CreateTexture(nil, "BACKGROUND", nil, 2)
            bgFrame._accentOverlay = ov
            ov:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            -- A callback, not a "vertex" entry: on a texture the vertex alpha IS its
            -- alpha, and the vertex entry writes 1, which would stomp the crossfade
            -- (every theme pick re-applies the accent right after starting it).
            RegAccent({ type = "callback", fn = function(r, g, b)
                ov:SetVertexColor(r, g, b, ov:GetAlpha())
            end })
        end
        local path = MEDIA_PATH .. spec.file
        -- A re-pick (or a return mid fade-out) keeps the art and fades on from its alpha.
        if not (ov:IsShown() and bgFrame._accentOverlayPath == path) then
            ov:ClearAllPoints()
            ov:SetPoint("TOPLEFT", bgFrame, "TOPLEFT", spec.x, -spec.y)
            ov:SetSize(spec.w, spec.h)
            ov:SetTexture(path)
            bgFrame._accentOverlayPath = path
            ov:SetAlpha(0)
            ov:Show()
        end
        if faded then
            bgFrame._accentOverlayFrom = ov:GetAlpha()
            bgFrame._accentOverlayDir = 1
        else
            ov:SetAlpha(1)
            bgFrame._accentOverlayDir = nil
        end
    end

    --- Apply the full theme: crossfade to new background image + tint
    local function ApplyThemeBG(theme, r, g, b)
        theme = ResolveFactionTheme(theme)
        local file = THEME_BG_FILES[theme] or THEME_BG_FILES["EllesmereUI"]
        local newPath = MEDIA_PATH .. file

        -- Swap roles: old front becomes back, new incoming becomes front
        bgBack, bgFront = bgFront, bgBack

        -- New front layer gets the target texture + tint on top; this SetTexture is also
        -- the lazy cleanup of the previous transition's idle layer.
        bgFront:SetTexture(newPath)
        ApplyBgTintToLayer(bgFront, theme, r, g, b)
        bgFront:SetDrawLayer("BACKGROUND", 1)
        bgFront:SetAlpha(0)

        -- Old layer stays fully solid underneath
        bgBack:SetDrawLayer("BACKGROUND", 0)
        bgBack:SetAlpha(1)

        -- The collapse box is cut from the same art: its pair swaps the same way.
        tbox.front, tbox.back = tbox.back, tbox.front
        tbox.Layer(tbox.front, 4, 1)
        tbox.Layer(tbox.back, 3, 0)
        tbox.front.alpha = 0
        tbox.Paint(tbox.front, theme, r, g, b)
        tbox.Alpha(tbox.back, 1)
        -- A collapsed window shows the mini instead: it takes the new art at once.
        if EllesmereUI._panelCollapsed then tbox.SkinMini(theme, r, g, b) end

        -- Start crossfade (the accent overlay, if either theme has one, rides it)
        bgFadeProgress = 0
        ApplyThemeAccentOverlay(theme, true)
        bgFadeTicker:Show()

        -- The sidebar opacity slider's orientation follows the theme.
        if EllesmereUI._layoutOpacitySlider then EllesmereUI._layoutOpacitySlider() end
    end

    -- For tint-only updates (Custom Color picker dragging), update the front layer directly
    local function ApplyBgTint(r, g, b)
        local theme = ResolveFactionTheme((EllesmereUIDB or {}).activeTheme or EllesmereUI.DEFAULT_THEME)
        ApplyBgTintToLayer(bgFront, theme, r, g, b)
        tbox.Paint(tbox.front, theme, r, g, b)
        if EllesmereUI._panelCollapsed then tbox.SkinMini(theme, r, g, b) end
    end

    -- Apply initial theme at creation (no crossfade, just set correct texture + tint)
    -- Resolve theme color directly -- ELLESMERE_GREEN is the UI accent which may differ
    local _initTheme = ResolveFactionTheme((EllesmereUIDB or {}).activeTheme or EllesmereUI.DEFAULT_THEME)
    local _initFile = THEME_BG_FILES[_initTheme] or THEME_BG_FILES["EllesmereUI"]
    local _initR, _initG, _initB = EllesmereUI.ResolveThemeColor(_initTheme)
    bgA:SetTexture(MEDIA_PATH .. _initFile)
    ApplyBgTintToLayer(bgA, _initTheme, _initR, _initG, _initB)
    tbox.Paint(tbox.front, _initTheme, _initR, _initG, _initB)
    ApplyThemeAccentOverlay(_initTheme, false)
    EllesmereUI._bgTexture = bgA
    EllesmereUI._applyBgTint = ApplyBgTint
    EllesmereUI._applyThemeBG = ApplyThemeBG

    -----------------------------------------------------------------------
    --  Click area  (1300x946, centred)
    -----------------------------------------------------------------------
    clickArea = CreateFrame("Frame", "EllesmereUIClickArea", body)
    EllesmereUI._clickArea = clickArea
    clickArea:SetSize(CLICK_W, CLICK_H)
    clickArea:SetPoint("CENTER", mainFrame, "CENTER", 0, 0)
    clickArea:SetFrameLevel(mainFrame:GetFrameLevel() + 1)
    clickArea:EnableMouse(true)
    clickArea:SetMovable(true)
    clickArea:RegisterForDrag("LeftButton")
    -- No SetClampedToScreen: the whole window moves as one and drags freely off any edge.
    clickArea:SetScript("OnDragStart", function() mainFrame:StartMoving() end)
    clickArea:SetScript("OnDragStop",  function() mainFrame:StopMovingOrSizing() end)
    -- Shift + mouse wheel over any part of the panel without a wheel of its own (the
    -- header, the footer, the margins) scales it too; a plain wheel there does nothing.
    clickArea:EnableMouseWheel(true)
    clickArea:SetScript("OnMouseWheel", function(_, delta) EllesmereUI._ShiftWheelScale(delta) end)
    -- Controller cursor: the drag surface is not a stop; its children are.
    EllesmereUI.PadHint(clickArea, "nodepass")

    -----------------------------------------------------------------------
    --  Close button  (invisible hit area over background X graphic)
    -----------------------------------------------------------------------
    local closeBtn = CreateFrame("Button", nil, clickArea)
    closeBtn:SetSize(40, 40)
    closeBtn:SetPoint("TOPRIGHT", clickArea, "TOPRIGHT", -14, -11)
    closeBtn:SetFrameLevel(clickArea:GetFrameLevel() + 20)
    closeBtn:SetScript("OnClick", ClosePanel)
    tbox.Hover(closeBtn, bgFrame, 0, 0, 0)
    -- Controller cursor: its cancel press closes the window through this button.
    if EllesmereUI.PadCP() then mainFrame.CloseButton = closeBtn end

    -----------------------------------------------------------------------
    --  Collapse button  (hit area over tbox.front/back, left of the close X)
    --  and the mini window it folds the panel to
    -----------------------------------------------------------------------
    do
        local collapseBtn = CreateFrame("Button", nil, clickArea)
        collapseBtn:SetSize(40, 40)
        collapseBtn:SetPoint("TOPRIGHT", clickArea, "TOPRIGHT", -(tbox.DX + 14), -11)
        collapseBtn:SetFrameLevel(clickArea:GetFrameLevel() + 20)
        collapseBtn:SetScript("OnClick", function() EllesmereUI._SetPanelCollapsed(true) end)
        tbox.Hover(collapseBtn, bgFrame, 0, 0, tbox.DX, EllesmereUI.L("Collapse"))
    end

    -- Built on the first collapse. Every piece is a rect of art the panel already
    -- has loaded, drawn exactly where it sits on the panel, so nothing moves under
    -- the cursor: the bar is the panel's own top-right corner (its painted close
    -- box included) with its top rows flipped under it as the bottom edge, the
    -- expand box lands on the collapse box, and the badge is the painted logo
    -- emblem cut to a circle. No events and no OnUpdate.
    function tbox.BuildMini()
        local MX, MY = 1206, 98   -- canvas point of the mini window's top-left
        local W, H = 197, 76
        local MASK = MEDIA_PATH .. "portraits\\circle_mask.tga"
        local mini = CreateFrame("Frame", nil, mainFrame)
        mini:Hide()
        mini:SetSize(W, H)
        mini:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", MX, -MY)
        mini:SetFrameLevel(mainFrame:GetFrameLevel() + 2)
        -- Composed as one image before the panel opacity applies, so at reduced
        -- opacity the stacked pieces (bar, ring, badge) never show through each other.
        mini:SetFlattensRenderLayers(true)
        mini:EnableMouse(true)
        mini:RegisterForDrag("LeftButton")
        mini:SetScript("OnDragStart", function() mainFrame:StartMoving() end)
        mini:SetScript("OnDragStop", function()
            mainFrame:StopMovingOrSizing()
            EllesmereUI._panelNudge = true
        end)
        EllesmereUI._panelMini = mini

        -- Shadow: the panel shadow around the same corner (rows 24-135) and those
        -- rows flipped below, symmetric about the bar's middle; the cut end fades.
        local shadowFile = MEDIA_PATH .. "backgrounds\\eui-bg.png"
        local fadeFrom, fadeTo = CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 1)
        for half = 0, 1 do
            for piece = 0, 1 do
                local x0 = (piece == 0) and 1244 or 1314
                local x1 = (piece == 0) and 1314 or 1480
                local top, bot = 24 / BG_HEIGHT, 136 / BG_HEIGHT
                if half == 1 then top, bot = bot, top end
                local t = mini:CreateTexture(nil, "BACKGROUND", nil, -8)
                t:SetTexture(shadowFile)
                t:SetTexCoord(x0 / BG_WIDTH, x1 / BG_WIDTH, top, bot)
                t:SetSize(x1 - x0, 112)
                t:SetPoint("TOPLEFT", mini, "TOPLEFT", x0 - MX, (half == 0) and 74 or -38)
                if piece == 0 then t:SetGradient("HORIZONTAL", fadeFrom, fadeTo) end
            end
        end

        -- Bar: canvas 1244-1403 x 101-157, then rows 101-113 flipped as its bottom edge.
        local barTop = mini:CreateTexture(nil, "BACKGROUND", nil, 0)
        barTop:SetSize(159, 57)
        barTop:SetPoint("TOPLEFT", mini, "TOPLEFT", 1244 - MX, -(101 - MY))
        barTop:SetTexCoord(1244 / BG_WIDTH, 1403 / BG_WIDTH, 101 / BG_HEIGHT, 158 / BG_HEIGHT)
        local barCap = mini:CreateTexture(nil, "BACKGROUND", nil, 0)
        barCap:SetSize(159, 13)
        barCap:SetPoint("TOPLEFT", mini, "TOPLEFT", 1244 - MX, -(158 - MY))
        barCap:SetTexCoord(1244 / BG_WIDTH, 1403 / BG_WIDTH, 114 / BG_HEIGHT, 101 / BG_HEIGHT)
        local barOv = mini:CreateTexture(nil, "BACKGROUND", nil, 1)

        -- Expand box and its hit areas (the close X is the painted one in the bar).
        local expandBox = tbox.New(mini, mini, MX, MY, tbox.DX, "expand")
        tbox.Layer(expandBox, 2, 0)
        local expandBtn = CreateFrame("Button", nil, mini)
        expandBtn:SetSize(40, 40)
        expandBtn:SetPoint("TOPLEFT", mini, "TOPLEFT", (1346 - tbox.DX) - MX, -(115 - MY))
        expandBtn:SetFrameLevel(mini:GetFrameLevel() + 5)
        expandBtn:SetScript("OnClick", function() EllesmereUI._SetPanelCollapsed(false) end)
        tbox.Hover(expandBtn, mini, MX, MY, tbox.DX, EllesmereUI.L("Expand"))
        local miniClose = CreateFrame("Button", nil, mini)
        miniClose:SetSize(40, 40)
        miniClose:SetPoint("TOPLEFT", mini, "TOPLEFT", 1346 - MX, -(115 - MY))
        miniClose:SetFrameLevel(mini:GetFrameLevel() + 5)
        miniClose:SetScript("OnClick", function() EllesmereUI:Hide() end)
        tbox.Hover(miniClose, mini, MX, MY, 0)

        -- Badge: a thin ring (a disc 2 units wider behind it) and the emblem square.
        local ring = mini:CreateTexture(nil, "ARTWORK", nil, 0)
        ring:SetSize(H + 4, H + 4)
        ring:SetPoint("CENTER", mini, "TOPLEFT", H / 2, -H / 2)
        local ringMask = mini:CreateMaskTexture()
        ringMask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        ringMask:SetSize((H + 4) * 128 / 104, (H + 4) * 128 / 104)   -- mask circle = 104/128
        ringMask:SetPoint("CENTER", ring, "CENTER")
        ring:AddMaskTexture(ringMask)
        local badge = mini:CreateTexture(nil, "ARTWORK", nil, 1)
        badge:SetSize(H, H)
        badge:SetPoint("TOPLEFT", mini, "TOPLEFT", 0, 0)
        local badgeOv = mini:CreateTexture(nil, "ARTWORK", nil, 2)
        local badgeMask = mini:CreateMaskTexture()
        badgeMask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        badgeMask:SetSize(H * 128 / 104, H * 128 / 104)
        badgeMask:SetPoint("CENTER", badge, "CENTER")
        badge:AddMaskTexture(badgeMask)
        badgeOv:AddMaskTexture(badgeMask)

        -- A theme's accent overlay (EllesmereUI.THEME_ACCENT_OVERLAYS) cut to the
        -- canvas rect x0,y0 - x1,y1 with canvas point (ax, ay) on the mini's
        -- TOPLEFT; hidden when the theme has none or the rect misses it.
        local function CutOverlay(tex, ov, x0, y0, x1, y1, ax, ay)
            if ov then
                x0, y0 = math.max(x0, ov.x), math.max(y0, ov.y)
                x1, y1 = math.min(x1, ov.x + ov.w), math.min(y1, ov.y + ov.h)
            end
            if not ov or x1 <= x0 or y1 <= y0 then tex:Hide(); return end
            tex:SetTexture(MEDIA_PATH .. ov.file)
            tex:SetTexCoord((x0 - ov.x) / ov.w, (x1 - ov.x) / ov.w, (y0 - ov.y) / ov.h, (y1 - ov.y) / ov.h)
            tex:SetSize(x1 - x0, y1 - y0)
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", mini, "TOPLEFT", x0 - ax, -(y0 - ay))
            tex:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            tex:Show()
        end
        RegAccent({ type = "callback", fn = function(r, g, b)
            barOv:SetVertexColor(r, g, b, 1)
            badgeOv:SetVertexColor(r, g, b, 1)
        end })

        -- Re-skinned on each collapse (and on a theme change while collapsed).
        function tbox.SkinMini(theme, tr, tg, tb)
            local file = THEME_BG_FILES[theme] or THEME_BG_FILES["EllesmereUI"]
            local spec = EllesmereUI.THEME_CLOSE_BOX[file] or EllesmereUI.THEME_CLOSE_BOX[THEME_BG_FILES["EllesmereUI"]]
            local path = MEDIA_PATH .. file
            barTop:SetTexture(path)
            ApplyBgTintToLayer(barTop, theme, tr, tg, tb)
            barCap:SetTexture(path)
            ApplyBgTintToLayer(barCap, theme, tr, tg, tb)
            local ex, ey = spec.ex, spec.ey
            badge:SetTexture(path)
            badge:SetTexCoord(ex / BG_WIDTH, (ex + H) / BG_WIDTH, ey / BG_HEIGHT, (ey + H) / BG_HEIGHT)
            ApplyBgTintToLayer(badge, theme, tr, tg, tb)
            local rr, rg, rb = tbox.Tinted(theme, tr, tg, tb, spec.rr, spec.rg, spec.rb)
            ring:SetColorTexture(rr, rg, rb, 1)
            local ov = EllesmereUI.THEME_ACCENT_OVERLAYS[theme]
            CutOverlay(barOv, ov, 1244, 101, 1403, 158, MX, MY)
            CutOverlay(badgeOv, ov, ex, ey, ex + H, ey + H, ex, ey)
            tbox.Paint(expandBox, theme, tr, tg, tb)
        end
        return mini
    end

    -- Fold the window to the mini window (on) or back. mainFrame stays shown, so
    -- the options session goes on: no show/hide callback runs, and previews and
    -- editing sessions keep going. Popups that close on an outside click are
    -- closed by the click itself; the rest close here, and panel-owned surfaces
    -- parented outside the body follow through EllesmereUI:RegisterOnCollapse.
    function EllesmereUI._SetPanelCollapsed(on)
        local mini = EllesmereUI._panelMini
        local hooks = EllesmereUI._onCollapseCallbacks
        EllesmereUI.HideWidgetTooltip(true)
        if on then
            if EllesmereUI._panelCollapsed or not mainFrame:IsShown() then return end
            EllesmereUI._panelCollapsed = true
            EllesmereUI.CloseSyncPopup()
            -- Name/icon popups sit on UIParent with no click-off (the panel's own
            -- OnHide closes them for the same reason).
            if EllesmereUI._specOvNamePopup then EllesmereUI._specOvNamePopup:Hide() end
            local cond = EllesmereUI._CondOv
            if cond and cond._namePopup then cond._namePopup:Hide() end
            body:Hide()
            mini = mini or tbox.BuildMini()
            tbox.SkinMini(tbox.Theme())
            mini:Show()
            for i = 1, #hooks do hooks[i](true) end
        elseif EllesmereUI._panelCollapsed then
            EllesmereUI._panelCollapsed = nil
            mini:Hide()
            body:Show()
            -- Unfolded by a close (mainFrame's OnHide): the OnHide callbacks take it
            -- from here, and a deferred page rebuild waits for the next open.
            if not mainFrame:IsShown() then return end
            -- Dropped somewhere else: keep the unfolded panel on screen.
            if EllesmereUI._panelNudge then EllesmereUI._KeepPanelOnScreen() end
            -- Pages are only ever built or re-read on screen (RefreshPage defers while folded).
            RunDeferredRefresh()
            for i = 1, #hooks do hooks[i](false) end
        end
    end

    -- Shift the window so the panel itself (the click area, not the art's shadow
    -- margin) is on screen; a panel taller or wider than the screen keeps its top
    -- left corner. Runs once after the mini window was dragged.
    function EllesmereUI._KeepPanelOnScreen()
        EllesmereUI._panelNudge = nil
        local l, r, t, b = clickArea:GetLeft(), clickArea:GetRight(), clickArea:GetTop(), clickArea:GetBottom()
        local ml, mb = mainFrame:GetLeft(), mainFrame:GetBottom()
        if not (l and r and t and b and ml and mb) then return end
        local isv = issecretvalue
        if isv and (isv(l) or isv(r) or isv(t) or isv(b) or isv(ml) or isv(mb)) then return end
        local s = UIParent:GetEffectiveScale() / mainFrame:GetEffectiveScale()
        local sw, sh = UIParent:GetWidth() * s, UIParent:GetHeight() * s
        local dx, dy = 0, 0
        if r > sw then dx = sw - r end
        if l + dx < 0 then dx = -l end
        if b < 0 then dy = -b end
        if t + dy > sh then dy = sh - t end
        if dx ~= 0 or dy ~= 0 then
            mainFrame:ClearAllPoints()
            mainFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", ml + dx, mb + dy)
        end
    end
end

-- Relaxed Animations: the sidebar rows' hover looks ease in and out through the
-- engine's tween driver (M.Blend(row, "hover", from, to, apply), apply(row, v)
-- with v from 0, idle, to 1, hovered). v = 1 and v = 0 write exactly what the
-- rows' own hover and leave scripts write; the highlight layer, the selected
-- row and every refresh stay instant (UpdateSidebarHighlight settles a running
-- ease first). A nav row: its hover glow and edge indicator fade with v (back
-- at alpha 1, hidden, at 0), and the label's color mixes between its rest and
-- hover colors (a module that is not loaded has its own pair). The selected
-- row keeps its look: the glow stays hidden and the label is left alone.
local function NavHoverApply(btn, v)
    local glow, ind = btn._hoverGlow, btn._hoverIndicator
    local selected = btn._folder ~= nil and activeModule == btn._folder
    if selected or v <= 0 then
        if glow:IsShown() then glow:Hide() end
        if ind:IsShown() then ind:Hide() end
        glow:SetAlpha(1)
        ind:SetAlpha(1)
    else
        local a = v < 1 and v or 1
        glow:SetAlpha(a)
        ind:SetAlpha(a)
        if not glow:IsShown() then glow:Show() end
        if not ind:IsShown() then ind:Show() end
    end
    if selected then return end
    local rest, hot = NAV_ENABLED_TEXT, NAV_HOVER_ENABLED_TEXT
    if btn._loaded == false then rest, hot = NAV_DISABLED_TEXT, NAV_HOVER_DISABLED_TEXT end
    if v >= 1 then
        btn._label:SetTextColor(hot.r, hot.g, hot.b, hot.a)
    elseif v <= 0 then
        btn._label:SetTextColor(rest.r, rest.g, rest.b, rest.a)
    else
        btn._label:SetTextColor(rest.r + (hot.r - rest.r) * v, rest.g + (hot.g - rest.g) * v,
            rest.b + (hot.b - rest.b) * v, rest.a + (hot.a - rest.a) * v)
    end
end

-- A group header: its label and +/- lighten by up to 25% (its Paint, from the
-- accent color), the +/- fading in with it.
local function GroupHoverApply(row, v)
    local EG = ELLESMERE_GREEN
    local m = v >= 1 and 1.25 or (v <= 0 and 1 or 1 + 0.25 * v)
    local r, g, b = math.min(1, EG.r * m), math.min(1, EG.g * m), math.min(1, EG.b * m)
    row._label:SetTextColor(r, g, b, 1)
    local toggle = row._toggle
    toggle:SetVertexColor(r, g, b, 1)
    toggle:SetAlpha((v > 0 and v < 1) and v or 1)
    toggle:SetShown(v > 0)
end

local function BuildSidebar()
    -----------------------------------------------------------------------
    --  Sidebar
    -----------------------------------------------------------------------
    sidebar = CreateFrame("Frame", nil, clickArea)
    sidebar:SetSize(SIDEBAR_W, CLICK_H)
    sidebar:SetPoint("TOPLEFT", clickArea, "TOPLEFT", 0, 0)
    sidebar:SetFrameLevel(clickArea:GetFrameLevel() + 2)
    EllesmereUI._sidebar = sidebar

    -- Nav buttons -- start below the logo area with proper spacing
    local NAV_TOP     = -114   -- distance from sidebar top to first nav item
    local NAV_ROW_H   = 40    -- height per nav row (Unlock / Click to Edit / Global / Appearance / Patch Notes / Profiles)
    local NAV_ICON_W  = 45    -- the 52x37 icon art drawn at 52:37 (45:32 is the
    local NAV_ICON_H  = 32    -- nearest whole-pixel pair); even height centres on a 40px row
    local NAV_LEFT    = 20    -- left padding for icon
    local NAV_TXT_GAP = 10    -- gap between icon and label
    -- The fixed rows above the addon list: Unlock Mode, Click to Edit Anything,
    -- Global Settings, Appearance, Patch Notes, Profiles & Presets. A standalone
    -- build leaves out the first two where its module has nothing for them, and
    -- has a row to the full suite in the place of Patch Notes. navRows: the rows
    -- built so far (a row's slot is the count before it).
    local FIXED_NAV_ROWS = 6
    local navRows = 0

    -- Helper: create a 1px horizontal glow line on a sidebar button (TOP or BOTTOM edge)
    local function MakeNavEdgeLine(btn, edge)
        local g = btn:CreateTexture(nil, "BORDER")
        g:SetHeight(1)
        PanelPP.Point(g, edge .. "LEFT", btn, edge .. "LEFT", 0, 0)
        PanelPP.Point(g, edge .. "RIGHT", btn, edge .. "RIGHT", 0, 0)
        g:SetColorTexture(0.7, 0.7, 0.7, 1)
        g:SetGradient("HORIZONTAL", CreateColor(0.7, 0.7, 0.7, 0.5), CreateColor(0.7, 0.7, 0.7, 0))
        g:Hide()
        return g
    end

    -- Horizontal gradient glow on a sidebar button, anchored top+bottom so it scales
    -- with the row height (group headers and child rows differ).
    local function MakeNavGradient(btn, r, g, b, startA)
        local tex = btn:CreateTexture(nil, "BACKGROUND")
        tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
        tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
        tex:SetColorTexture(r, g, b, 1)
        tex:SetGradient("HORIZONTAL", CreateColor(r, g, b, startA), CreateColor(r, g, b, 0))
        tex:Hide()
        return tex
    end

    -- Helper: attach the shared decoration set to a sidebar nav button
    -- (active indicator, selection glow, top/bottom edge lines, hover glow, hover indicator)
    local function DecorateSidebarButton(btn)
        local EG = ELLESMERE_GREEN
        btn._indicator = SolidTex(btn, "ARTWORK", EG.r, EG.g, EG.b, 1)
        btn._indicator:SetWidth(3)
        btn._indicator:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 0)
        btn._indicator:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", -1, 0)
        btn._indicator:Hide()
        RegAccent({ type="solid", obj=btn._indicator, a=1 })

        btn._glow    = MakeNavGradient(btn, EG.r, EG.g, EG.b, 0.15)
        RegAccent({ type="gradient", obj=btn._glow, startA=0.15 })
        btn._glowTop = MakeNavEdgeLine(btn, "TOP")
        btn._glowBot = MakeNavEdgeLine(btn, "BOTTOM")

        local hR, hG, hB = 0.85, 0.95, 0.90
        btn._hoverGlow = MakeNavGradient(btn, hR, hG, hB, 0.03)
        btn._hoverIndicator = SolidTex(btn, "ARTWORK", hR, hG, hB, 0.25)
        btn._hoverIndicator:SetWidth(3)
        btn._hoverIndicator:SetPoint("TOPLEFT", btn, "TOPLEFT", -1, 0)
        btn._hoverIndicator:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", -1, 0)
        btn._hoverIndicator:Hide()
    end

    -------------------------------------------------------------------
    --  Unlock Mode button  (always top, not a module -- just triggers unlock)
    -------------------------------------------------------------------
    if EllesmereUI._Offers("movers") then
        navRows = navRows + 1
        local btn = CreateFrame("Button", nil, sidebar)
        btn:SetSize(SIDEBAR_W, NAV_ROW_H)
        btn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, NAV_TOP)
        btn:SetFrameLevel(sidebar:GetFrameLevel() + 1)

        DecorateSidebarButton(btn)

        -- Glow layer (behind icon): tinted version of the -on texture
        local iconGlow = btn:CreateTexture(nil, "ARTWORK", nil, 0)
        iconGlow:SetTexture(ICONS_PATH .. "sidebar\\unlockmode-ig-on.png")
        iconGlow:SetSize(NAV_ICON_W, NAV_ICON_H)
        iconGlow:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        iconGlow:SetDesaturated(true)
        iconGlow:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
        iconGlow:Hide()
        btn._iconGlow = iconGlow
        RegAccent({ type="vertex", obj=iconGlow })

        -- Icon layer (on top of glow): always the white off texture
        local icon = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetTexture(ICONS_PATH .. "sidebar\\unlockmode-ig.png")
        icon:SetSize(NAV_ICON_W, NAV_ICON_H)
        icon:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        btn._icon    = icon
        btn._iconOn  = ICONS_PATH .. "sidebar\\unlockmode-ig-on.png"
        btn._iconOff = ICONS_PATH .. "sidebar\\unlockmode-ig.png"

        local label = MakeFont(btn, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("LEFT", icon, "RIGHT", NAV_TXT_GAP, 0)
        label:SetText(EllesmereUI.L("Unlock Mode"))
        btn._label = label

        -- Always "loaded" appearance
        label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
        icon:SetDesaturated(false)
        icon:SetAlpha(NAV_ENABLED_ICON_A)

        local hlTex = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0)
        hlTex:SetAllPoints()
        btn:SetScript("OnEnter", function(self)
            hlTex:SetAlpha(0.06)
            if M and M.Blend(self, "hover", 0, 1, NavHoverApply) then return end
            self._hoverGlow:Show()
            self._hoverIndicator:Show()
            self._label:SetTextColor(NAV_HOVER_ENABLED_TEXT.r, NAV_HOVER_ENABLED_TEXT.g, NAV_HOVER_ENABLED_TEXT.b, NAV_HOVER_ENABLED_TEXT.a)
        end)
        btn:SetScript("OnLeave", function(self)
            hlTex:SetAlpha(0)
            if M and M.Blend(self, "hover", 1, 0, NavHoverApply) then return end
            self._hoverGlow:Hide()
            self._hoverIndicator:Hide()
            self._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
        end)
        btn:SetScript("OnClick", function()
            if EllesmereUI._openUnlockMode then
                EllesmereUI._unlockReturnModule = activeModule
                EllesmereUI._unlockReturnPage   = activePage
                C_Timer.After(0, EllesmereUI._openUnlockMode)
            end
        end)

        EllesmereUI._unlockSidebarBtn = btn

        -- One-time tutorial tip: play badge opening the Unlock Mode video guide, retired
        -- once clicked. VideoGuides owns all gating (its per-account seen map);
        -- nil-guarded for standalone builds.
        if EllesmereUI.VideoGuides and EllesmereUI.VideoGuides.AttachTip then
            btn._vgTip = EllesmereUI.VideoGuides.AttachTip(btn, "unlock_mode", {
                tooltip = "Video Guide: Unlock Mode",
                x = -12,
            })
        end
    end

    -------------------------------------------------------------------
    --  Click to Edit Anything button  (second, not a module -- turns the
    --  mode on or off through EllesmereUI._ClickToEditFromSidebar; the panel
    --  stays open, and the row wears the selected look while the mode is on)
    -------------------------------------------------------------------
    if EllesmereUI._Offers("edit") then
        local btn = CreateFrame("Button", nil, sidebar)
        btn:SetSize(SIDEBAR_W, NAV_ROW_H)
        btn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, NAV_TOP - NAV_ROW_H * navRows)
        navRows = navRows + 1
        btn:SetFrameLevel(sidebar:GetFrameLevel() + 1)

        DecorateSidebarButton(btn)

        local iconOn  = ICONS_PATH .. "sidebar\\" .. EDIT_ICON_ON
        local iconOff = ICONS_PATH .. "sidebar\\" .. EDIT_ICON_OFF

        -- Glow layer (behind icon): tinted version of the -on texture
        local iconGlow = btn:CreateTexture(nil, "ARTWORK", nil, 0)
        iconGlow:SetTexture(iconOn)
        iconGlow:SetSize(NAV_ICON_W, NAV_ICON_H)
        iconGlow:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        iconGlow:SetDesaturated(true)
        iconGlow:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
        iconGlow:Hide()
        btn._iconGlow = iconGlow
        RegAccent({ type="vertex", obj=iconGlow })

        -- Icon layer (on top of glow): always the white off texture
        local icon = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetTexture(iconOff)
        icon:SetSize(NAV_ICON_W, NAV_ICON_H)
        icon:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        btn._icon    = icon
        btn._iconOn  = iconOn
        btn._iconOff = iconOff

        local label = MakeFont(btn, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("LEFT", icon, "RIGHT", NAV_TXT_GAP, 0)
        label:SetText(EllesmereUI.L("Click to Edit Anything"))
        btn._label = label

        icon:SetDesaturated(false)

        -- Always "loaded"; while the mode is on, the selected row's look
        -- (its hover glow stays off then, as on a selected module row).
        -- Grey while Compare Profiles runs (btn._cmpLock: the reason).
        local function PaintRow()
            if M then M.Settle(btn) end
            local on = EllesmereUI._clickToEditActive == true
            btn._hoverGlow:Hide()
            btn._hoverIndicator:Hide()
            btn._indicator:SetShown(on)
            btn._glow:SetShown(on)
            btn._glowTop:SetShown(on)
            btn._glowBot:SetShown(on)
            iconGlow:SetShown(on)
            local lock = EllesmereUI.CompareEditLock and EllesmereUI.CompareEditLock() or nil
            btn._cmpLock = lock
            local c = on and NAV_SELECTED_TEXT or lock and NAV_DISABLED_TEXT or NAV_ENABLED_TEXT
            label:SetTextColor(c.r, c.g, c.b, c.a)
            icon:SetDesaturated(lock ~= nil)
            icon:SetAlpha(on and NAV_SELECTED_ICON_A or lock and 0.35 or NAV_ENABLED_ICON_A)
        end
        PaintRow()
        EllesmereUI._ClickToEditPaintRow = PaintRow

        local hlTex = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0)
        hlTex:SetAllPoints()
        btn:SetScript("OnEnter", function(self)
            if self._cmpLock then
                if EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(self, self._cmpLock) end
                return
            end
            hlTex:SetAlpha(0.06)
            if EllesmereUI._clickToEditActive then return end
            if M and M.Blend(self, "hover", 0, 1, NavHoverApply) then return end
            self._hoverGlow:Show()
            self._hoverIndicator:Show()
            self._label:SetTextColor(NAV_HOVER_ENABLED_TEXT.r, NAV_HOVER_ENABLED_TEXT.g, NAV_HOVER_ENABLED_TEXT.b, NAV_HOVER_ENABLED_TEXT.a)
        end)
        btn:SetScript("OnLeave", function(self)
            if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            hlTex:SetAlpha(0)
            if self._cmpLock or EllesmereUI._clickToEditActive then return end
            if M and M.Blend(self, "hover", 1, 0, NavHoverApply) then return end
            self._hoverGlow:Hide()
            self._hoverIndicator:Hide()
            self._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
        end)
        btn:SetScript("OnClick", function(self)
            if self._cmpLock then return end
            EllesmereUI._ClickToEditFromSidebar()
        end)

        EllesmereUI._clickToEditSidebarBtn = btn
    end

    -------------------------------------------------------------------
    --  Fixed module rows (Global Settings, Appearance, Patch Notes, Profiles &
    --  Presets): each opens one page set of ours, below the rows built before
    --  it; onClick runs before the module is selected.
    -------------------------------------------------------------------
    local function SidebarIcon(file) return ICONS_PATH .. "sidebar\\" .. file end
    local function MakeFixedModuleRow(folder, labelText, iconOn, iconOff, onClick)
        local btn = CreateFrame("Button", nil, sidebar)
        btn:SetSize(SIDEBAR_W, NAV_ROW_H)
        btn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, NAV_TOP - NAV_ROW_H * navRows)
        navRows = navRows + 1
        btn:SetFrameLevel(sidebar:GetFrameLevel() + 1)

        DecorateSidebarButton(btn)

        -- Glow layer (behind icon): tinted version of the -on texture
        local iconGlow = btn:CreateTexture(nil, "ARTWORK", nil, 0)
        iconGlow:SetTexture(iconOn)
        iconGlow:SetSize(NAV_ICON_W, NAV_ICON_H)
        iconGlow:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        iconGlow:SetDesaturated(true)
        iconGlow:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
        iconGlow:Hide()
        btn._iconGlow = iconGlow
        RegAccent({ type="vertex", obj=iconGlow })

        -- Icon layer (on top of glow): always the white off texture
        local icon = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        icon:SetTexture(iconOff)
        icon:SetSize(NAV_ICON_W, NAV_ICON_H)
        icon:SetPoint("LEFT", btn, "LEFT", NAV_LEFT, 0)
        btn._icon    = icon
        btn._iconOn  = iconOn
        btn._iconOff = iconOff

        local label = MakeFont(btn, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("LEFT", icon, "RIGHT", NAV_TXT_GAP, 0)
        label:SetText(labelText)
        btn._label = label

        -- Always "loaded": these pages are built in
        label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
        icon:SetDesaturated(false)
        icon:SetAlpha(NAV_ENABLED_ICON_A)
        btn._folder = folder
        btn._loaded = true

        local hlTex = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0)
        hlTex:SetAllPoints()
        btn:SetScript("OnEnter", function(self)
            if self._ovLocked then
                if EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, self._ovLocked == "compare" and EUI_NS.COMPARE_LOCK_TIP()
                        or "This module can't be overridden. Exit the override editing session to open it.")
                end
                return
            end
            hlTex:SetAlpha(0.06)
            if activeModule ~= self._folder then
                if M and M.Blend(self, "hover", 0, 1, NavHoverApply) then return end
                self._hoverGlow:Show()
                self._hoverIndicator:Show()
                self._label:SetTextColor(NAV_HOVER_ENABLED_TEXT.r, NAV_HOVER_ENABLED_TEXT.g, NAV_HOVER_ENABLED_TEXT.b, NAV_HOVER_ENABLED_TEXT.a)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            if self._ovLocked then return end
            hlTex:SetAlpha(0)
            if M and M.Blend(self, "hover", 1, 0, NavHoverApply) then return end
            self._hoverGlow:Hide()
            self._hoverIndicator:Hide()
            if activeModule ~= self._folder then
                self._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
            end
        end)
        btn:SetScript("OnClick", function(self)
            if self._ovLocked then return end
            if onClick then onClick(self) end
            if modules[self._folder] then
                EllesmereUI:SelectModule(self._folder)
            end
        end)

        sidebarButtons[folder] = btn
        return btn
    end

    MakeFixedModuleRow("_EUIGlobal", EllesmereUI.L("Global Settings"),
        SidebarIcon("settings-ig-on-2.png"), SidebarIcon("settings-ig-2.png"))

    -------------------------------------------------------------------
    --  Appearance, with a NEW badge beside its label until Appearance is
    --  first opened (EllesmereUIDB.appearanceNewSeen, set by SelectModule;
    --  /euiresethint shows it again). Built only while it shows.
    -------------------------------------------------------------------
    do
        local btn = MakeFixedModuleRow(EllesmereUI.APPEARANCE_KEY, EllesmereUI.L("Appearance"),
            SidebarIcon("appearance-on.png"), SidebarIcon("appearance-off.png"))
        local badge
        EllesmereUI._UpdateAppearanceNew = function()
            local show = not (EllesmereUIDB and EllesmereUIDB.appearanceNewSeen)
            if not badge then
                if not show then return end
                badge = CreateFrame("Frame", nil, btn)
                badge:SetFrameLevel(btn:GetFrameLevel() + 5)
                local txt = MakeFont(badge, 9, nil, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
                txt:SetText(EllesmereUI.L("NEW"))
                txt:SetPoint("CENTER", badge, "CENTER", 0, 0)
                badge:SetSize(math.ceil(txt:GetStringWidth()) + 10, 14)
                badge:SetPoint("LEFT", btn._label, "RIGHT", 8, 0)
                PanelPP.CreateBorder(badge, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 0.5, 1)
                RegAccent({ type = "callback", fn = function(r, g, b)
                    txt:SetTextColor(r, g, b, 1)
                    PanelPP.SetBorderColor(badge, r, g, b, 0.5)
                end })
            end
            badge:SetShown(show)
        end
        EllesmereUI._UpdateAppearanceNew()
    end

    -------------------------------------------------------------------
    --  Patch Notes (selects the _EUIPatchNotes module; its click consumes
    --  the new-patch reminder dot, which re-arms on the next version increase).
    --  A standalone build has no such module: a row there names the full suite
    --  and shows its address to copy.
    -------------------------------------------------------------------
    if IS_STANDALONE then
        MakeFixedModuleRow("_EUISuite", EllesmereUI.L("Full EUI Suite"),
            SidebarIcon("eui-legends-on.png"), SidebarIcon("eui-legends-off.png"), function()
                EllesmereUI:ShowCopyPopup(EllesmereUI.L("Full EUI Suite"),
                    EllesmereUI.L("This is one module of EllesmereUI: press Ctrl+C to copy the link to the full suite."),
                    "https://ellesmereui.com", { keep = "suiteLink" })
            end)
    else
        local btn = MakeFixedModuleRow("_EUIPatchNotes", EllesmereUI.L("Patch Notes"),
            SidebarIcon("notes-on.png"), SidebarIcon("notes-off.png"), function()
                if EllesmereUIDB and EllesmereUIDB.patchDotPending then
                    EllesmereUIDB.patchDotPending = nil
                    if EllesmereUI._UpdatePatchDot then EllesmereUI._UpdatePatchDot() end
                end
            end)

        -- Pulsing "new patch" dot: shown while patchDotPending is raised (version-increase
        -- stamp near EllesmereUI.VERSION) and patchDotDisabled is unset. Built lazily.
        local dot
        EllesmereUI._UpdatePatchDot = function()
            local show = EllesmereUIDB and EllesmereUIDB.patchDotPending
                and not EllesmereUIDB.patchDotDisabled and true or false
            if not dot then
                if not show then return end
                dot = CreateFrame("Frame", nil, btn)
                dot:SetFrameLevel(btn:GetFrameLevel() + 5)
                dot:SetSize(9, 9)
                dot:SetPoint("RIGHT", btn, "RIGHT", -14, 0)
                local t = dot:CreateTexture(nil, "OVERLAY")
                t:SetAllPoints()
                t:SetColorTexture(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
                EllesmereUI.RegAccent({ type = "solid", obj = t, a = 1 })
                -- Round: run the solid color through the portrait circle mask.
                local mask = dot:CreateMaskTexture()
                mask:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\portraits\\circle_mask.tga",
                    "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(t)
                t:AddMaskTexture(mask)
                local ag = dot:CreateAnimationGroup()
                ag:SetLooping("REPEAT")
                local a1 = ag:CreateAnimation("Alpha")
                a1:SetFromAlpha(1); a1:SetToAlpha(0.35)
                a1:SetDuration(0.7); a1:SetOrder(1); a1:SetSmoothing("IN_OUT")
                local a2 = ag:CreateAnimation("Alpha")
                a2:SetFromAlpha(0.35); a2:SetToAlpha(1)
                a2:SetDuration(0.7); a2:SetOrder(2); a2:SetSmoothing("IN_OUT")
                dot._ag = ag
            end
            dot:SetShown(show)
            if show then dot._ag:Play() else dot._ag:Stop() end
        end
        EllesmereUI._UpdatePatchDot()

        EllesmereUI._patchNotesSidebarBtn = btn
    end

    -- A standalone build has no presets (EUI__General_Options.lua).
    EllesmereUI._profilesSidebarBtn = MakeFixedModuleRow("_EUIProfiles",
        IS_STANDALONE and EllesmereUI.L("Profiles") or EllesmereUI.L("Profiles & Presets"),
        SidebarIcon("profiles-on.png"), SidebarIcon("profiles-off.png"))

    -- First addon starts below the fixed rows (Unlock, Click to Edit Anything,
    -- Global, Appearance, Patch Notes, Profiles & Presets; EUI Legends is a Global
    -- Settings tab)
    local ORIG_ADDON_NAV_TOP = NAV_TOP - NAV_ROW_H * navRows

    -----------------------------------------------------------------------
    --  Sidebar search bar (filters addon list by display name or page name)
    -----------------------------------------------------------------------
    local SB_TOP_PAD     = 13   -- gap between the last fixed row and the search bar
    local SB_H           = 28
    local SB_BOT_PAD     = 6
    local SB_SIDE_INSET  = 20
    local SB_TOTAL       = SB_TOP_PAD + SB_H + SB_BOT_PAD

    local sidebarSearchFrame = CreateFrame("Frame", nil, sidebar)
    sidebarSearchFrame:SetSize(SIDEBAR_W - SB_SIDE_INSET * 2, SB_H)
    sidebarSearchFrame:SetPoint("TOPLEFT", sidebar, "TOPLEFT", SB_SIDE_INSET + 2, ORIG_ADDON_NAV_TOP - SB_TOP_PAD)
    sidebarSearchFrame:SetFrameLevel(sidebar:GetFrameLevel() + 3)

    local sbBg = SolidTex(sidebarSearchFrame, "BACKGROUND",
        EllesmereUI.SL_INPUT_R, EllesmereUI.SL_INPUT_G, EllesmereUI.SL_INPUT_B, EllesmereUI.SL_INPUT_A + 0.10)
    sbBg:SetAllPoints()
    local sbBrd = EllesmereUI.MakeRoundedBorder(sidebarSearchFrame,
        EllesmereUI.BORDER_R, EllesmereUI.BORDER_G, EllesmereUI.BORDER_B, 0.10, sbBg)

    local sbEdit = CreateFrame("EditBox", nil, sidebarSearchFrame)
    sbEdit:SetAllPoints()
    sbEdit:SetAutoFocus(false)
    sbEdit:SetFont(EllesmereUI.EXPRESSWAY, 13, "")
    sbEdit:SetTextColor(1, 1, 1, 1)
    sbEdit:SetTextInsets(10, 24, 0, 0)
    sbEdit:SetMaxLetters(40)

    local sbPlaceholder = MakeFont(sidebarSearchFrame, 12, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.3)
    sbPlaceholder:SetPoint("LEFT", sidebarSearchFrame, "LEFT", 10, 0)
    sbPlaceholder:SetText(EllesmereUI.L("Search Features..."))

    local sbClearBtn = CreateFrame("Button", nil, sidebarSearchFrame)
    sbClearBtn:SetSize(20, 20)
    sbClearBtn:SetPoint("RIGHT", sidebarSearchFrame, "RIGHT", -4, 0)
    sbClearBtn:SetFrameLevel(sbEdit:GetFrameLevel() + 2)
    sbClearBtn:Hide()
    local sbClearLabel = MakeFont(sbClearBtn, 15, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.35)
    sbClearLabel:SetPoint("CENTER")
    sbClearLabel:SetText("x")
    sbClearBtn:SetScript("OnEnter", function() sbClearLabel:SetTextColor(1, 1, 1, 1) end)
    sbClearBtn:SetScript("OnLeave", function() sbClearLabel:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.35) end)
    sbClearBtn:SetScript("OnClick", function()
        sbEdit:SetText("")
        sbEdit:ClearFocus()
    end)

    local function _sbBorderHover(a) sbBrd:SetColor(EllesmereUI.BORDER_R, EllesmereUI.BORDER_G, EllesmereUI.BORDER_B, a) end
    sidebarSearchFrame:SetScript("OnEnter", function() _sbBorderHover(0.15) end)
    sidebarSearchFrame:SetScript("OnLeave", function() _sbBorderHover(0.10) end)
    sbEdit:SetScript("OnEditFocusGained", function() _sbBorderHover(0.15) end)
    sbEdit:SetScript("OnEditFocusLost", function() _sbBorderHover(0.10) end)
    sbEdit:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    sbEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    EllesmereUI._sidebarSearchBox = sbEdit
    EllesmereUI._sidebarSearchText = ""

    sbEdit:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        if text == "" then
            sbPlaceholder:Show()
            sbClearBtn:Hide()
        else
            sbPlaceholder:Hide()
            sbClearBtn:Show()
        end
        EllesmereUI._sidebarSearchText = text
        -- Deliberately NO sidebar filtering here: the global search results popup
        -- (EllesmereUI_GlobalSearch.lua) lists matches without reshuffling the nav.
    end)

    -- Addon scroll area sits below the search bar
    local ADDON_NAV_TOP = ORIG_ADDON_NAV_TOP - SB_TOTAL

    -----------------------------------------------------------------------
    --  Scrollable addon nav container
    --  The roster exceeds the space below ADDON_NAV_TOP, so addon
    --  buttons live in a ScrollFrame with smooth wheel scrolling and a thin right thumb.
    -----------------------------------------------------------------------
    -- 40px rows; one less per fixed row added (the fifth and sixth), one more per
    -- fixed row left out, so the viewport still ends at the same spot
    local ADDON_VISIBLE_ROWS    = 10 + FIXED_NAV_ROWS - navRows
    -- +30 = 20px viewport bonus plus 10px offsetting the SB_TOP_PAD bump, so growing the
    -- search-bar padding cannot shrink the viewport. ARROW_RESERVE = strip for the arrow.
    local ADDON_ARROW_RESERVE   = 24
    local ADDON_SCROLL_H        = ADDON_VISIBLE_ROWS * NAV_ROW_H - SB_TOTAL + 30 - ADDON_ARROW_RESERVE
    local ADDON_SCROLL_STEP     = 60   -- match the main content scroll
    local ADDON_SMOOTH_SPEED    = 12   -- match the main content scroll

    local addonScrollFrame = CreateFrame("ScrollFrame", nil, sidebar)
    addonScrollFrame:SetWidth(SIDEBAR_W)
    addonScrollFrame:SetHeight(ADDON_SCROLL_H)
    addonScrollFrame:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 0, ADDON_NAV_TOP)
    addonScrollFrame:SetFrameLevel(sidebar:GetFrameLevel() + 1)
    addonScrollFrame:EnableMouseWheel(true)
    addonScrollFrame:SetClipsChildren(true)

    local addonScrollChild = CreateFrame("Frame", nil, addonScrollFrame)
    addonScrollChild:SetWidth(SIDEBAR_W)
    -- Placeholder height; the button-build loop below sets the real value from
    -- cumulative GROUP_ROW_H / CHILD_ROW_H offsets.
    addonScrollChild:SetHeight(1)
    addonScrollFrame:SetScrollChild(addonScrollChild)

    EllesmereUI._addonScrollFrame = addonScrollFrame
    EllesmereUI._addonScrollChild = addonScrollChild

    -- Thin scrollbar thumb on the right edge of the scroll area
    local addonTrack = CreateFrame("Frame", nil, addonScrollFrame)
    addonTrack:SetWidth(3)
    addonTrack:SetPoint("TOPRIGHT", addonScrollFrame, "TOPRIGHT", -2, -2)
    addonTrack:SetPoint("BOTTOMRIGHT", addonScrollFrame, "BOTTOMRIGHT", -2, 2)
    addonTrack:SetFrameLevel(addonScrollFrame:GetFrameLevel() + 3)
    local addonTrackBg = SolidTex(addonTrack, "BACKGROUND", 1, 1, 1, 0.03)
    addonTrackBg:SetAllPoints()

    local addonThumb = SolidTex(addonTrack, "ARTWORK", 1, 1, 1, 0.25)
    addonThumb:SetPoint("TOP", addonTrack, "TOP", 0, 0)
    addonThumb:SetWidth(3)
    addonThumb:SetHeight(40)

    -- Scroll-to-bottom arrow below the viewport: dims at the bottom (or when the list
    -- does not scroll), click animates down. OnClick is wired below, once the
    -- smooth-scroll state locals exist. Alpha tiers live on the frame (ours to write).
    local arrowBtn = CreateFrame("Button", nil, sidebar)
    arrowBtn:SetSize(22, 19)
    arrowBtn:SetPoint("TOP", addonScrollFrame, "BOTTOM", 0, -5)
    arrowBtn:SetFrameLevel(sidebar:GetFrameLevel() + 5)
    arrowBtn:SetHitRectInsets(-12, -12, -6, -8)
    arrowBtn._aEnabled, arrowBtn._aDisabled, arrowBtn._aHover = 0.7, 0.2, 1.0
    arrowBtn._atBottom = false
    do
        local t = arrowBtn:CreateTexture(nil, "ARTWORK")
        t:SetTexture(ICONS_PATH .. "eui-arrow-down3.png")
        t:SetAllPoints()
    end
    arrowBtn:SetAlpha(arrowBtn._aEnabled)
    arrowBtn:SetScript("OnEnter", function(self)
        if not self._atBottom then self:SetAlpha(self._aHover) end
    end)
    arrowBtn:SetScript("OnLeave", function(self)
        self:SetAlpha(self._atBottom and self._aDisabled or self._aEnabled)
    end)
    EllesmereUI._addonScrollArrow = arrowBtn

    local function UpdateAddonThumb()
        local maxScroll = EllesmereUI.SafeScrollRange(addonScrollFrame) or 0
        -- A shorter list (a group collapsed) pulls the offset back into range.
        if (tonumber(addonScrollFrame:GetVerticalScroll()) or 0) > maxScroll then
            addonScrollFrame:SetVerticalScroll(math.max(0, maxScroll))
        end
        -- Arrow state: dimmed when nothing is below. Runs before the no-scroll return.
        do
            local cur = tonumber(addonScrollFrame:GetVerticalScroll()) or 0
            -- The wheel and the arrow rest on the last whole pixel, a little short of the range
            local scale = addonScrollFrame:GetEffectiveScale()
            local atBottom = (maxScroll <= 0.5) or (cur >= math.floor(maxScroll * scale) / scale - 0.5)
            arrowBtn._atBottom = atBottom
            if atBottom then
                arrowBtn:SetAlpha(arrowBtn._aDisabled)
            elseif arrowBtn:IsMouseOver() then
                arrowBtn:SetAlpha(arrowBtn._aHover)
            else
                arrowBtn:SetAlpha(arrowBtn._aEnabled)
            end
        end
        if maxScroll <= 0 then
            addonTrack:Hide()
            return
        end
        addonTrack:Show()
        local trackH = addonTrack:GetHeight()
        local visH = addonScrollFrame:GetHeight()
        local ratio = visH / (visH + maxScroll)
        local thumbH = math.max(30, trackH * ratio)
        addonThumb:SetHeight(thumbH)
        local scrollRatio = (tonumber(addonScrollFrame:GetVerticalScroll()) or 0) / maxScroll
        addonThumb:ClearAllPoints()
        addonThumb:SetPoint("TOP", addonTrack, "TOP", 0, -(scrollRatio * (trackH - thumbH)))
    end

    -- Smooth mouse-wheel scroll (lerp towards target)
    local addonScrollTarget = 0
    local addonIsSmoothing  = false
    local addonSmoothFrame  = CreateFrame("Frame")
    addonSmoothFrame:Hide()
    -- Pixel-snap the scroll offset in EFFECTIVE-PIXEL space (not raw WoW units), like the
    -- main content scroll. Rounding in the direction of travel keeps the lerp monotonic
    -- so it never bounces at settlement. Fractional offsets leave glyphs on sub-pixel
    -- positions and the rasterizer picks different pixels per frame: 1px scroll jitter.
    addonSmoothFrame:SetScript("OnUpdate", function(_, elapsed)
        local cur = addonScrollFrame:GetVerticalScroll()
        local maxScroll = EllesmereUI.SafeScrollRange(addonScrollFrame) or 0
        local scale = addonScrollFrame:GetEffectiveScale()
        -- Snap max down to a pixel boundary so target can't exceed it.
        maxScroll = math.floor(maxScroll * scale) / scale
        addonScrollTarget = math.max(0, math.min(maxScroll, addonScrollTarget))
        local diff = addonScrollTarget - cur
        if math.abs(diff) < 0.3 then
            addonScrollFrame:SetVerticalScroll(addonScrollTarget)
            UpdateAddonThumb()
            addonIsSmoothing = false
            addonSmoothFrame:Hide()
            return
        end
        local newScroll = cur + diff * math.min(1, ADDON_SMOOTH_SPEED * elapsed)
        newScroll = math.max(0, math.min(maxScroll, newScroll))
        if diff > 0 then
            newScroll = math.ceil(newScroll * scale) / scale
        else
            newScroll = math.floor(newScroll * scale) / scale
        end
        newScroll = math.max(0, math.min(maxScroll, newScroll))
        addonScrollFrame:SetVerticalScroll(newScroll)
        UpdateAddonThumb()
    end)

    addonScrollFrame:SetScript("OnMouseWheel", function(self, delta)
        if EllesmereUI._ShiftWheelScale(delta) then return end
        local maxScroll = EllesmereUI.SafeScrollRange(self) or 0
        if maxScroll <= 0 then return end
        local scale = self:GetEffectiveScale()
        maxScroll = math.floor(maxScroll * scale) / scale
        local base = addonIsSmoothing and addonScrollTarget or self:GetVerticalScroll()
        local target = math.max(0, math.min(maxScroll, base - delta * ADDON_SCROLL_STEP))
        -- Snap the resting target to a pixel boundary so settlement lands on an integer row offset.
        target = math.floor(target * scale + 0.5) / scale
        addonScrollTarget = math.min(target, maxScroll)
        if not addonIsSmoothing then
            addonIsSmoothing = true
            addonSmoothFrame:Show()
        end
    end)
    addonScrollFrame:SetScript("OnScrollRangeChanged", UpdateAddonThumb)
    addonScrollFrame:HookScript("OnSizeChanged", UpdateAddonThumb)
    -- Controller cursor: it scrolls the list itself to reach a row, so the thumb
    -- follows (the lerp already paints its own frames).
    if EllesmereUI.PadCP() then
        addonScrollFrame:HookScript("OnVerticalScroll", function()
            if not addonIsSmoothing and not addonTrack:GetScript("OnUpdate") then UpdateAddonThumb() end
        end)
    end

    -- Arrow click: smooth-animate to the bottom, reusing the wheel's scroll state.
    arrowBtn:SetScript("OnClick", function()
        local maxScroll = EllesmereUI.SafeScrollRange(addonScrollFrame) or 0
        if maxScroll <= 0 then return end
        local scale = addonScrollFrame:GetEffectiveScale()
        maxScroll = math.floor(maxScroll * scale) / scale
        addonScrollTarget = maxScroll
        if not addonIsSmoothing then
            addonIsSmoothing = true
            addonSmoothFrame:Show()
        end
    end)

    -- Click/drag the scrollbar track: a click jumps to that position, holding drags.
    -- The visible track is 3px, so a wider invisible hit rect is added.
    addonTrack:EnableMouse(true)
    addonTrack:SetHitRectInsets(-8, -2, 0, 0)
    local function _scrollToCursor()
        local maxScroll = EllesmereUI.SafeScrollRange(addonScrollFrame) or 0
        if maxScroll <= 0 then return end
        local trackH = addonTrack:GetHeight()
        local thumbH = addonThumb:GetHeight()
        local travel = math.max(1, trackH - thumbH)
        local _, cy = GetCursorPosition()
        local scale = addonTrack:GetEffectiveScale()
        local trackTop = addonTrack:GetTop() or 0
        -- Center the thumb on the cursor, then clamp to travel range.
        local offset = (trackTop - cy / scale) - thumbH / 2
        offset = math.max(0, math.min(travel, offset))
        local rawScroll = (offset / travel) * maxScroll
        -- Snap to an effective-pixel boundary so labels land on exact pixels.
        local s = addonScrollFrame:GetEffectiveScale()
        local newScroll = math.floor(rawScroll * s + 0.5) / s
        newScroll = math.max(0, math.min(maxScroll, newScroll))
        addonScrollTarget = newScroll
        addonScrollFrame:SetVerticalScroll(newScroll)
        UpdateAddonThumb()
    end
    addonTrack:SetScript("OnMouseDown", function(self)
        _scrollToCursor()
        addonIsSmoothing = false
        addonSmoothFrame:Hide()
        self:SetScript("OnUpdate", _scrollToCursor)
    end)
    addonTrack:SetScript("OnMouseUp", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    addonTrack:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    -- Controller cursor: a pointer-position control, never a stop.
    EllesmereUI.PadHint(addonTrack, "nodeignore")

    -- Grouped-sidebar row heights (groups = text-only headers, children = indented rows
    -- with label + power), sized to fit all addons without scrolling. On EllesmereUI so
    -- RefreshSidebarStates reads the same values.
    EllesmereUI.SIDEBAR_GROUP_ROW_H = 28
    EllesmereUI.SIDEBAR_CHILD_ROW_H = 28   -- includes 6px air gap between addons
    EllesmereUI.SIDEBAR_GROUP_GAP   = 10   -- extra vertical space between groups
    local GROUP_ROW_H    = EllesmereUI.SIDEBAR_GROUP_ROW_H
    local CHILD_ROW_H    = EllesmereUI.SIDEBAR_CHILD_ROW_H
    local CHILD_INDENT_X = NAV_LEFT + 16   -- label indent past the group label

    -- Register the addon-enable helper once (on EllesmereUI to avoid new upvalues).
    if not EllesmereUI._addonToggleInit then
        EllesmereUI._addonToggleInit = true
        EllesmereUI.IsAddonEnabled = function(name)
            if C_AddOns and C_AddOns.GetAddOnEnableState then
                return C_AddOns.GetAddOnEnableState(name) > 0
            end
            return true
        end
    end

    -- Create a group header row: the accent-colored label, then right after its
    -- text the quest tracker section headers' +/- art in the accent, shown only
    -- while the row is hovered. A click anywhere on the row collapses or
    -- expands the group; RefreshSidebarStates lays the rows out and sets the
    -- +/- for the saved state.
    local function CreateGroupHeader(group)
        local row = CreateFrame("Button", nil, addonScrollChild)
        row:SetSize(SIDEBAR_W, GROUP_ROW_H)
        row:SetFrameLevel(addonScrollChild:GetFrameLevel() + 1)

        local EG = ELLESMERE_GREEN
        -- The label takes its text's width (one anchor), so the +/- follows the text.
        local label = MakeFont(row, 15, nil, EG.r, EG.g, EG.b, 1)
        label:SetPoint("LEFT", row, "LEFT", NAV_LEFT, 0)
        label:SetWordWrap(false)
        label:SetMaxLines(1)
        label:SetText(EllesmereUI.L(group.label))

        local toggle = row:CreateTexture(nil, "ARTWORK")
        toggle:SetSize(14, 14)
        toggle:SetPoint("LEFT", label, "RIGHT", 4, 0)
        toggle:SetAtlas("ui-questtrackerbutton-secondary-collapse")
        toggle:SetDesaturated(true)
        toggle:SetVertexColor(EG.r, EG.g, EG.b, 1)
        toggle:Hide()

        -- Hovering the row shows the +/- and lightens it and the label by 25%.
        local cr, cg, cb = EG.r, EG.g, EG.b
        local function Paint(lit)
            local m = lit and 1.25 or 1
            local r, g, b = math.min(1, cr * m), math.min(1, cg * m), math.min(1, cb * m)
            label:SetTextColor(r, g, b, 1)
            toggle:SetVertexColor(r, g, b, 1)
            toggle:SetShown(lit)
        end
        RegAccent({ type="callback", fn = function(r, g, b)
            cr, cg, cb = r, g, b
            Paint(row:IsMouseOver())
        end })
        row:SetScript("OnEnter", function()
            if M and M.Blend(row, "hover", 0, 1, GroupHoverApply) then return end
            Paint(true)
        end)
        row:SetScript("OnLeave", function()
            if M and M.Blend(row, "hover", 1, 0, GroupHoverApply) then return end
            Paint(false)
        end)

        local key = group.key
        row:SetScript("OnClick", function() EUI_NS.ToggleSidebarGroup(key) end)

        row._isGroup = true
        row._label   = label
        row._toggle  = toggle
        return row
    end

    -- Create a child (addon) row: indented label + power on the right, no left icon.
    local function CreateAddonChildRow(info)
        local btn = CreateFrame("Button", nil, addonScrollChild)
        btn:SetSize(SIDEBAR_W, CHILD_ROW_H)
        btn:SetFrameLevel(addonScrollChild:GetFrameLevel() + 1)

        DecorateSidebarButton(btn)

        local label = MakeFont(btn, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("LEFT", btn, "LEFT", CHILD_INDENT_X, 0)
        label:SetText(EllesmereUI.L(info.display))
        btn._label = label

        -- One-time tutorial tip on the Cooldown Manager row: play badge in the indent
        -- gutter opening the CDM video guide, retired once clicked. VideoGuides owns all
        -- gating (its seen map); nil-guarded for standalone builds.
        if info.folder == "EllesmereUICooldownManager"
            and EllesmereUI.VideoGuides and EllesmereUI.VideoGuides.AttachTip then
            EllesmereUI.VideoGuides.AttachTip(btn, "cooldown_manager", {
                tooltip = "Video Guide: Cooldown Manager",
                point = "RIGHT", relPoint = "LEFT",
                x = CHILD_INDENT_X - 6,
            })
        end

        -- Download icon (shown for uninstalled addons)
        local dlIcon = btn:CreateTexture(nil, "ARTWORK")
        dlIcon:SetSize(18, 18)
        dlIcon:SetPoint("RIGHT", btn, "RIGHT", -14, 0)
        dlIcon:SetTexture(ICONS_PATH .. "eui-download.png")
        dlIcon:SetDesaturated(true)
        dlIcon:SetAlpha(0.6)
        dlIcon:Hide()
        btn._dlIcon = dlIcon

        -- Power toggle (hidden for comingSoon/maintenance/alwaysLoaded, and entirely in
        -- standalone builds: one module, which cannot toggle itself off).
        if not IS_STANDALONE and not info.comingSoon and not info.maintenance and not info.alwaysLoaded then
            local pwrBtn = CreateFrame("Button", nil, btn)
            pwrBtn:SetSize(13, 13)
            pwrBtn:SetPoint("RIGHT", btn, "RIGHT", -18, 0)
            pwrBtn:SetFrameLevel(btn:GetFrameLevel() + 5)
            local pwrTex = pwrBtn:CreateTexture(nil, "ARTWORK")
            pwrTex:SetAllPoints()
            pwrTex:SetTexture(ICONS_PATH .. "power.png")
            pwrTex:SetAlpha(0.75)
            pwrBtn._tex = pwrTex
            pwrBtn._folder = info.folder
            pwrBtn._display = info.display
            pwrBtn:SetScript("OnEnter", function(self)
                local enabled = IsAddonLoaded(self._folder)
                if enabled then
                    self._tex:SetVertexColor(0.824, 0.212, 0.212, 1)
                else
                    self._tex:SetVertexColor(0.212, 0.824, 0.325, 1)
                end
                if EllesmereUI.ShowWidgetTooltip then
                    -- Two literal formats, so the locale key list carries both.
                    local name = EllesmereUI.L(self._display)
                    EllesmereUI.ShowWidgetTooltip(self, enabled and EllesmereUI.Lf("Disable %1$s", name)
                        or EllesmereUI.Lf("Enable %1$s", name))
                end
            end)
            pwrBtn:SetScript("OnLeave", function(self)
                local enabled = IsAddonLoaded(self._folder)
                self._tex:SetVertexColor(1, 1, 1, enabled and 1 or 0.5)
                if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            end)
            pwrBtn:SetScript("OnClick", function(self)
                EllesmereUI.ConfirmModuleToggle(self._folder, self._display)
            end)
            btn._pwrBtn = pwrBtn
        end

        -- Sync icon (to the left of power button, hidden for exempt/single-profile).
        -- Also hidden entirely in standalone builds (no cross-module sync surface).
        if not IS_STANDALONE and not info.comingSoon and not info.maintenance and not info.plugin
           and not EllesmereUI._syncExempt[info.folder] then
            local syncBtn = CreateFrame("Button", nil, btn)
            syncBtn:SetSize(15, 15)
            if btn._pwrBtn then
                syncBtn:SetPoint("RIGHT", btn._pwrBtn, "LEFT", -8, 0)
            else
                syncBtn:SetPoint("RIGHT", btn, "RIGHT", -20, 0)
            end
            syncBtn:SetFrameLevel(btn:GetFrameLevel() + 5)
            local syncTex = syncBtn:CreateTexture(nil, "ARTWORK")
            syncTex:SetAllPoints()
            syncTex:SetTexture(EllesmereUI.SYNC_ICON)
            syncTex:SetVertexColor(1, 1, 1, 1)
            syncBtn._tex = syncTex
            -- syncFolder/syncDisplay let an entry drive the sync of a DIFFERENT profile
            -- folder (Dragon Riding lives in the BlizzardSkin entry); the loaded check
            -- still uses info.folder, only the sync state/group target is redirected.
            local syncFolder = info.syncFolder or info.folder
            syncBtn._folder = syncFolder
            syncBtn._display = info.syncDisplay or info.display
            local SYNC_ON_R, SYNC_ON_G, SYNC_ON_B = 0x32/255, 0xbc/255, 0x53/255
            local SYNC_HOVER_R = math.min(1, SYNC_ON_R * 1.25)
            local SYNC_HOVER_G = math.min(1, SYNC_ON_G * 1.25)
            local SYNC_HOVER_B = math.min(1, SYNC_ON_B * 1.25)
            local isGlobalOnly = EllesmereUI._syncGlobalOnly and EllesmereUI._syncGlobalOnly[info.folder]
            local function RefreshSyncState()
                -- Hide the sync icon for disabled modules (no live settings to sync);
                -- same loaded check as the power button so the two stay consistent.
                if not IsAddonLoaded(info.folder) then syncBtn:Hide(); return end
                -- Hide if only one profile exists
                local profCount = 0
                if EllesmereUIDB and EllesmereUIDB.profiles then
                    for _ in pairs(EllesmereUIDB.profiles) do
                        profCount = profCount + 1
                        if profCount > 1 then break end
                    end
                end
                if profCount <= 1 then syncBtn:Hide(); return end
                -- Green when the ACTIVE profile is a member of this module's sync group;
                -- dim white otherwise, including when a group exists without it.
                local activeProf = EllesmereUIDB and EllesmereUIDB.activeProfile or "Default"
                local activeSynced = isGlobalOnly or EllesmereUI.IsProfileSynced(syncFolder, activeProf)
                -- Check global hide settings
                if EllesmereUIDB then
                    if EllesmereUIDB.hideSyncIcons then
                        if EllesmereUIDB.hideSyncIconsOnlyFull then
                            if activeSynced then syncBtn:Hide(); return end
                        else
                            syncBtn:Hide(); return
                        end
                    end
                end
                syncBtn:Show()
                if activeSynced then
                    syncTex:SetVertexColor(SYNC_ON_R, SYNC_ON_G, SYNC_ON_B, 1)
                else
                    syncTex:SetVertexColor(1, 1, 1, 0.5)
                end
            end
            RefreshSyncState()
            syncBtn._refreshAlpha = RefreshSyncState
            -- Bulk-refresh registry (e.g. after profile deletion), keyed by folder so a
            -- sidebar rebuild overwrites the old closure instead of accumulating stale ones.
            if not EllesmereUI._syncRefreshFns then EllesmereUI._syncRefreshFns = {} end
            EllesmereUI._syncRefreshFns[info.folder] = RefreshSyncState
            syncBtn:SetScript("OnEnter", function(self)
                if isGlobalOnly then
                    self._tex:SetVertexColor(SYNC_HOVER_R, SYNC_HOVER_G, SYNC_HOVER_B, 1)
                    if EllesmereUI.ShowWidgetTooltip then
                        EllesmereUI.ShowWidgetTooltip(self, "No Profile Level Customizations")
                    end
                    return
                end
                local activeProf = EllesmereUIDB and EllesmereUIDB.activeProfile or "Default"
                local activeSynced = EllesmereUI.IsProfileSynced(self._folder, activeProf)
                if activeSynced then
                    self._tex:SetVertexColor(SYNC_HOVER_R, SYNC_HOVER_G, SYNC_HOVER_B, 1)
                else
                    self._tex:SetVertexColor(1, 1, 1, 1)
                end
                if EllesmereUI.ShowWidgetTooltip then
                    local tip = activeSynced and "Profile Synced"
                        or EllesmereUI.Lf("Sync %1$s", EllesmereUI.L(self._display))
                    EllesmereUI.ShowWidgetTooltip(self, tip)
                end
            end)
            syncBtn:SetScript("OnLeave", function(self)
                RefreshSyncState()
                if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            end)
            syncBtn:SetScript("OnClick", function(self)
                if isGlobalOnly then return end
                EllesmereUI.OpenSyncPopup(self._folder, self._display, self)
            end)
            btn._syncBtn = syncBtn
        end

        -- Bound the label to the leftmost right-side icon so long translated names
        -- ellipsize instead of overlapping the sync/power icons. The download icon always
        -- exists, so there is always a right anchor reserving the cluster's space.
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label:SetMaxLines(1)
        local rightEdge = btn._syncBtn or btn._pwrBtn or btn._dlIcon
        if rightEdge then
            label:SetPoint("RIGHT", rightEdge, "LEFT", -6, 0)
        end

        -- Default to unloaded appearance (refreshed each time panel opens)
        label:SetTextColor(NAV_DISABLED_TEXT.r, NAV_DISABLED_TEXT.g, NAV_DISABLED_TEXT.b, NAV_DISABLED_TEXT.a)
        btn._folder = info.folder
        btn._loaded = false
        btn._alwaysLoaded = info.alwaysLoaded or false
        btn._comingSoon = info.comingSoon or false
        btn._maintenance = info.maintenance or false

        local hlTex = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0)
        hlTex:SetAllPoints()
        btn:SetScript("OnEnter", function(self)
            if self._comingSoon then
                if EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, "Coming soon")
                end
                return
            end
            if self._maintenance then
                if EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, "In Maintenance")
                end
                return
            end
            if self._ovLocked then
                if EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, self._ovLocked == "compare" and EUI_NS.COMPARE_LOCK_TIP()
                        or "This module can't be overridden. Exit the override editing session to open it.")
                end
                return
            end
            if self._notEnabled then return end
            hlTex:SetAlpha(0.06)
            if activeModule ~= self._folder then
                if M and M.Blend(self, "hover", 0, 1, NavHoverApply) then return end
                self._hoverGlow:Show()
                self._hoverIndicator:Show()
                if self._loaded then
                    self._label:SetTextColor(NAV_HOVER_ENABLED_TEXT.r, NAV_HOVER_ENABLED_TEXT.g, NAV_HOVER_ENABLED_TEXT.b, NAV_HOVER_ENABLED_TEXT.a)
                else
                    self._label:SetTextColor(NAV_HOVER_DISABLED_TEXT.r, NAV_HOVER_DISABLED_TEXT.g, NAV_HOVER_DISABLED_TEXT.b, NAV_HOVER_DISABLED_TEXT.a)
                end
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            if self._comingSoon then return end
            if self._maintenance then return end
            if self._ovLocked then return end
            if self._notEnabled then return end
            hlTex:SetAlpha(0)
            if M and M.Blend(self, "hover", 1, 0, NavHoverApply) then return end
            self._hoverGlow:Hide()
            self._hoverIndicator:Hide()
            if activeModule ~= self._folder then
                if self._loaded then
                    self._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
                else
                    self._label:SetTextColor(NAV_DISABLED_TEXT.r, NAV_DISABLED_TEXT.g, NAV_DISABLED_TEXT.b, NAV_DISABLED_TEXT.a)
                end
            end
        end)
        btn:SetScript("OnClick", function(self)
            if self._comingSoon then return end
            if self._maintenance then return end
            if self._ovLocked then return end
            if self._notEnabled then return end
            if self._loaded and modules[self._folder] then
                EllesmereUI:SelectModule(self._folder)
            end
        end)

        return btn
    end

    -- Build the sidebar in group order; positions are assigned once and re-stacked by
    -- RefreshSidebarStates. Group/roster references go through
    -- the private EUI_NS model (one upvalue instead of one per name, keeps BuildSidebar well under the 60-upvalue cap);
    -- cumulative `_y` walks each row so group and child heights can differ.
    -- Outside addons' own groups and pages join the model first (see the Plugin API).
    EUI_NS.SyncExternal()
    local _y = 0
    local _groupHeaders = EUI_NS.sidebarGroupButtons
    local _infoByFolder = EUI_NS.navInfo
    local GROUP_GAP = EllesmereUI.SIDEBAR_GROUP_GAP
    for i, group in ipairs(EUI_NS.navGroups) do
        if i > 1 then _y = _y + GROUP_GAP end
        local header = CreateGroupHeader(group)
        header:SetPoint("TOPLEFT", addonScrollChild, "TOPLEFT", 0, -_y)
        _groupHeaders[group.key] = header
        _y = _y + GROUP_ROW_H
        for _, folder in ipairs(group.members) do
            local info = _infoByFolder[folder]
            if info then
                local btn = CreateAddonChildRow(info)
                btn:SetPoint("TOPLEFT", addonScrollChild, "TOPLEFT", 0, -_y)
                sidebarButtons[info.folder] = btn
                _y = _y + CHILD_ROW_H
            end
        end
    end
    -- Row factories for plugin sections registered after the panel is built
    -- (the plugin registry creates their header and rows on the fly; positions
    -- come from the next RefreshSidebarStates).
    EUI_NS.CreateSidebarGroupHeader = CreateGroupHeader
    EUI_NS.CreateSidebarChildRow    = CreateAddonChildRow
    -- The functions below are public: a local pairs means setfenv on them
    -- cannot swap in one that is handed the private button table.
    local pairs = pairs
    -- Lock/unlock excluded modules during an override editing session: their settings cannot be
    -- captured, so the row grays out and blocks clicks. Called from the session enter/exit paths in EUI_SpecOverrides_Session.lua.
    -- Compare Profiles locks the modules it cannot compare the same way (EUI_NS.CompareBlocks), never the one on screen.
    EllesmereUI.RefreshSidebarOverrideLocks = function()
        local active = EllesmereUI.SpecOverrides_EditSessionActive
            and EllesmereUI.SpecOverrides_EditSessionActive() or false
        for folder, btn in pairs(sidebarButtons) do
            local lock = (active and EllesmereUI.SpecOverrides_ModuleExcluded
                and EllesmereUI.SpecOverrides_ModuleExcluded(folder)) or false
            local cmp = not lock and folder ~= activeModule and EUI_NS.CompareBlocks(folder)
            if lock or cmp then
                -- Re-assert UNCONDITIONALLY: RefreshSidebarStates recolors every row by
                -- loaded state on module switches and would otherwise wash the lock out.
                btn._ovLocked = cmp and "compare" or true
                btn._label:SetTextColor(NAV_DISABLED_TEXT.r, NAV_DISABLED_TEXT.g, NAV_DISABLED_TEXT.b, NAV_DISABLED_TEXT.a)
                if btn._icon then
                    btn._icon:SetDesaturated(true)
                    btn._icon:SetAlpha(0.35)
                end
            elseif btn._ovLocked then
                btn._ovLocked = nil
                if btn._loaded then
                    local c = folder == activeModule and NAV_SELECTED_TEXT or NAV_ENABLED_TEXT
                    btn._label:SetTextColor(c.r, c.g, c.b, c.a)
                    if btn._icon then
                        btn._icon:SetDesaturated(false)
                        btn._icon:SetAlpha(NAV_ENABLED_ICON_A)
                    end
                end
            end
        end
    end
    -- Compare Profiles (EUI_Profiles_Compare.lua): rows that differ per module,
    -- a count pill left of the row's right-side icons (the label then ends
    -- at it) with a tooltip by tab; the same call numbers the tabs (ApplyTabCompare).
    -- counts = { [folder] = n }; details[folder] = { pages = { [page] = n },
    -- labels = { [page] = { row name, ... } }, extra = { line, ... } }. nil
    -- clears every row and tab.
    do
        -- Compare color (the fixed EUI green #0CD29D, not the theme accent):
        -- pills, marks, ghosts.
        EllesmereUI.COMPARE_RGB = { 12/255, 210/255, 157/255 }
        -- A pill: the house pill art (EllesmereUI.SetPillArt) on a pixel layer,
        -- so its round ends stay crisp at every Window Scale; a pill as wide as
        -- it is tall is a circle. pill:SetFill(r, g, b, a); pill:SetPillWidth(w),
        -- w >= h. Content goes on pill._top (above the art). frame: optional, a
        -- frame to dress as the pill (a pooled one).
        local function PillFit(L, k)
            local hp = math.floor(L.parent:GetHeight() * k + 0.5)
            if hp ~= L.hp then
                L.hp = hp
                EllesmereUI.SetPillArt(L.tex, hp)
            end
            if L.place then L.place(k) end
        end
        -- Levels are set once, as MakePixelLayer does: a later SetFrameLevel on
        -- the pill moves its children with it. No hook: a pooled pill frame is
        -- dressed again for other uses, its Lua fields cleared.
        function EllesmereUI.MakePill(parent, h, layer, sub, frame)
            local f = frame or CreateFrame("Frame", nil, parent)
            local L = EllesmereUI.MakePixelLayer(f, PillFit)
            L.tex = L._frame:CreateTexture(nil, layer or "ARTWORK", nil, sub or 1)
            L.tex:SetAllPoints(L._frame)
            local top = CreateFrame("Frame", nil, f)
            top:SetAllPoints(f)
            f._pxL, f._top = L, top
            top:SetFrameLevel(L._frame:GetFrameLevel() + 1)
            PanelPP.Size(f, h, h)
            function f:SetFill(R, G, B, A) L.tex:SetVertexColor(R, G, B, A or 1) end
            function f:SetPillWidth(w)
                PanelPP.Width(f, math.max(h, math.floor(w + 0.5)))
                L:Fit()
            end
            return f
        end
        -- A count or note: plain text in the fill's color, no shape (the
        -- client draws a string up to 1 px off its laid-out spot, which showed
        -- in any shape around it). pill._text is the font string.
        function EllesmereUI.MakeCountPill(parent, h, size, fill, frame)
            local p = EllesmereUI.MakePill(parent, h, nil, nil, frame)
            p:SetFill(fill[1], fill[2], fill[3], fill[4])
            local fs = MakeFont(p._top, size, nil, fill[1], fill[2], fill[3], 1)
            fs:SetJustifyH("LEFT")
            p._text = fs
            p._pxL.tex:Hide()
            fs:SetPoint("LEFT", p, "LEFT", 0, 0)
            function p:SetCount(text)
                fs:SetText(text)
                local w = fs:GetUnboundedStringWidth() or 0
                PanelPP.Width(p, math.ceil(w))
            end
            return p
        end
        -- Struck through: a value or entry that exists only in the active
        -- profile. Grey text with a 1 px line over the drawn text.
        -- SetStrike(fs, false) removes the line and restores the color.
        -- The state lives on the text, not on the line: the page pool hides or
        -- reparents regions it does not own. The line sits on a child frame one
        -- level up, since text draws over textures of its own frame's layer.
        EllesmereUI.STRIKE_TEXT = { 0.62, 0.65, 0.67, 0.8 }
        function EllesmereUI.SetStrike(fs, on)
            local ln = fs._euiStrike
            if not on then
                if ln then ln:Hide() end
                if fs._euiStruck then
                    fs._euiStruck = nil
                    local c = fs._euiStrikeWas
                    if c then fs:SetTextColor(c[1], c[2], c[3], c[4]) end
                end
                return
            end
            local owner = fs:GetParent()
            local holder = ln and ln:GetParent()
            if not (holder and holder:GetParent() == owner) then
                holder = CreateFrame("Frame", nil, owner)
                holder:SetAllPoints(owner)
                holder:EnableMouse(false)
                ln = holder:CreateTexture(nil, "OVERLAY", nil, 7)
                fs._euiStrike = ln
            end
            holder:SetFrameLevel(owner:GetFrameLevel() + 1)
            holder:Show()
            if not fs._euiStruck then
                fs._euiStrikeWas = { fs:GetTextColor() }
                fs._euiStruck = true
            end
            local c = EllesmereUI.STRIKE_TEXT
            fs:SetTextColor(c[1], c[2], c[3], c[4])
            ln:SetColorTexture(c[1], c[2], c[3], 0.85)
            local w, box = fs:GetUnboundedStringWidth() or 0, fs:GetWidth() or 0
            if box > 1 and w > box then w = box end
            local j = fs:GetJustifyH()
            local pt = (j == "RIGHT" or j == "CENTER") and j or "LEFT"
            ln:ClearAllPoints()
            ln:SetPoint(pt, fs, pt, 0, 0)
            ln:SetSize(math.max(1, w), PanelPP.mult or 1)
            ln:Show()
        end
        -- Diameter of every compare count circle (two digits fit at 11 px).
        EllesmereUI.COMPARE_COUNT_D = 20
        -- The count pill of the sidebar, tabs and menus: compare-color text on a soft fill.
        function EllesmereUI.MakeCompareCountPill(parent, frame)
            local c = EllesmereUI.COMPARE_RGB
            return EllesmereUI.MakeCountPill(parent, EllesmereUI.COMPARE_COUNT_D, 12,
                { c[1], c[2], c[3], 0.2 }, frame)
        end
        local function TabLabel(folder, page)
            return EllesmereUI.L(EUI_NS.GetTabLabel(folder, page))
        end
        -- The sidebar card's title and rows (EllesmereUI.ShowCompareList):
        -- a row per tab with a count, its selector entries (d.entries[page])
        -- under it, then d.extra as plain lines.
        local function SidebarRows(folder, d)
            local cfg = modules[folder]
            local title = d.title or EllesmereUI.L(cfg and cfg.title or folder)
            if d.list then return title, d.list end
            local rows = {}
            for _, page in ipairs(cfg and cfg.pages or {}) do
                local n = d.pages and d.pages[page]
                if n and n > 0 then
                    rows[#rows + 1] = { text = TabLabel(folder, page), n = n }
                    -- e.spells: of e.n, the Cooldown Manager spells whose settings differ (own line)
                    for _, e in ipairs(d.entries and d.entries[page] or {}) do
                        local sp = e.spells or 0
                        if e.only or e.n - sp > 0 then
                            rows[#rows + 1] = { text = e.text, n = e.only and e.n or (e.n - sp), only = e.only, sub = true }
                        end
                        if sp > 0 and not e.only then
                            rows[#rows + 1] = { text = EllesmereUI.Lf("%1$s: spells", e.text), n = sp, sub = true }
                        end
                    end
                end
            end
            for _, line in ipairs(d.extra or {}) do rows[#rows + 1] = { text = line } end
            return title, rows
        end
        -- Plain text of the same rows, without the compare card.
        local function SidebarTip(title, rows)
            local lines = { "|cffffffff" .. title .. "|r" }
            for _, r in ipairs(rows) do
                local t = r.only and (r.text .. ": " .. r.only) or r.n and (r.text .. ": " .. r.n) or r.text
                lines[#lines + 1] = (r.sub and "   " or "") .. t
            end
            return table.concat(lines, "\n")
        end
        -- A tab's tooltip: its rows by name, a repeated name (one per selector
        -- variant) once with its count, at most 12 lines.
        local function TabTip(names)
            local seen, order = {}, {}
            for _, n in ipairs(names or {}) do
                if not seen[n] then seen[n] = 0; order[#order + 1] = n end
                seen[n] = seen[n] + 1
            end
            local lines = {}
            for i, n in ipairs(order) do
                if i > 12 then
                    lines[#lines + 1] = EllesmereUI.Lf("and %1$d more", #order - 12)
                    break
                end
                lines[#lines + 1] = seen[n] > 1 and (n .. " (" .. seen[n] .. ")") or n
            end
            return table.concat(lines, "\n")
        end
        EUI_NS.ApplyTabCompare = function(btn)
            local d = EUI_NS._cmpDetails and activeModule and EUI_NS._cmpDetails[activeModule]
            local n = d and d.pages and d.pages[btn._name] or 0
            local fs = btn._cmpCount
            if n > 0 and not fs then
                fs = EllesmereUI.MakeCompareCountPill(btn)
                -- raised beside the tab's name, like an exponent
                fs:SetPoint("LEFT", btn._label, "RIGHT", 3, 5)
                btn._cmpCount = fs
            end
            if fs then
                if n > 0 then fs:SetCount(tostring(n)) end
                fs:SetShown(n > 0)
            end
            local note = d and d.notes and d.notes[btn._name]   -- what the page tells but does not count
            btn._cmpTip = n > 0 and (TabTip(d.labels and d.labels[btn._name]) .. (note and "\n\n" .. note or "")) or note or nil
            btn._cmpTipOpts = n > 0 and { justify = "LEFT", footer = n == 1 and EllesmereUI.L("1 setting differs")
                or EllesmereUI.Lf("%1$d settings differ", n) } or nil
        end
        EllesmereUI.SetCompareCounts = function(counts, details)
            EUI_NS._cmpDetails = counts and details or nil
            -- One column for every count: right of it the widest row end
            -- (sync, power, download icon or video tip) of any row.
            local colOff = 12
            local function RowEdge(btn)
                local tip = btn._vgTip
                return btn._syncBtn or btn._pwrBtn or (btn._dlIcon and btn._dlIcon:IsShown() and btn._dlIcon)
                    or (tip and tip:IsShown() and tip) or nil
            end
            local function Measure(btn)
                local edge, r = RowEdge(btn), btn:GetRight()
                local l = edge and edge:GetLeft()
                if l and r then colOff = math.max(colOff, math.floor(r - l + 0.5) + 4) end
            end
            for _, btn in pairs(sidebarButtons) do Measure(btn) end
            if EllesmereUI._unlockSidebarBtn then Measure(EllesmereUI._unlockSidebarBtn) end
            -- "_EUIUnlock": the Unlock Mode row (positions and anchors).
            local function ApplyRow(folder, btn)
                local n = counts and counts[folder] or 0
                local d = details and details[folder]
                local fs = btn._cmpCount
                if n > 0 and not fs then
                    fs = EllesmereUI.MakeCompareCountPill(btn)
                    btn._cmpCount = fs
                    -- Hover area over the count: motion only, clicks reach the row.
                    local hit = CreateFrame("Frame", nil, btn)
                    hit:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 4)
                    hit:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -4)
                    hit:SetFrameLevel(btn:GetFrameLevel() + 5)
                    hit:SetScript("OnEnter", function(self)
                        if btn._cmpRows and EllesmereUI.ShowCompareList then
                            EllesmereUI.ShowCompareList(self, btn._cmpTitle, btn._cmpRows)
                        elseif btn._cmpTip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, btn._cmpTip, { justify = "LEFT" })
                        end
                    end)
                    hit:SetScript("OnLeave", function()
                        if EllesmereUI.HideCompareList then EllesmereUI.HideCompareList() end
                        if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
                    end)
                    hit:SetMouseClickEnabled(false)
                    btn._cmpHit = hit
                    -- a 2px compare-color edge 3 px inside the row's left side (clear of the window's rim)
                    local c = EllesmereUI.COMPARE_RGB
                    local edge = btn:CreateTexture(nil, "OVERLAY", nil, 7)
                    edge:SetColorTexture(c[1], c[2], c[3], 0.95)
                    PanelPP.Point(edge, "TOPLEFT", btn, "TOPLEFT", 3, -4)
                    PanelPP.Point(edge, "BOTTOMLEFT", btn, "BOTTOMLEFT", 3, 4)
                    PanelPP.Width(edge, 2)
                    btn._cmpEdge = edge
                end
                if fs then
                    local on = n > 0
                    fs:ClearAllPoints()
                    fs:SetPoint("RIGHT", btn, "RIGHT", -colOff, 0)
                    if on then fs:SetCount(tostring(n)) end
                    fs:SetShown(on)
                    btn._cmpHit:SetShown(on)
                    btn._cmpEdge:SetShown(on)
                    btn._cmpTitle, btn._cmpRows, btn._cmpTip = nil, nil, nil
                    if on and d then
                        btn._cmpTitle, btn._cmpRows = SidebarRows(folder, d)
                        btn._cmpTip = SidebarTip(btn._cmpTitle, btn._cmpRows)
                    end
                    -- Only labels BuildSidebar right-anchored: a LEFT-only label
                    -- (Unlock Mode) given a RIGHT anchor would center between both.
                    local label = btn._label
                    local labelEdge = btn._syncBtn or btn._pwrBtn or btn._dlIcon
                    if label and labelEdge then
                        if on then
                            label:SetPoint("RIGHT", fs, "LEFT", -6, 0)
                        else
                            label:SetPoint("RIGHT", labelEdge, "LEFT", -6, 0)
                        end
                    end
                end
            end
            for folder, btn in pairs(sidebarButtons) do ApplyRow(folder, btn) end
            if EllesmereUI._unlockSidebarBtn then ApplyRow("_EUIUnlock", EllesmereUI._unlockSidebarBtn) end
            for _, tbtn in ipairs(tabBar and tabBar._tabButtons or {}) do EUI_NS.ApplyTabCompare(tbtn) end
        end
    end
    -- Refresh all sync icons (called from global settings toggle)
    EllesmereUI._refreshAllSyncIcons = function()
        for _, btn in pairs(sidebarButtons) do
            if btn._syncBtn and btn._syncBtn._refreshAlpha then
                btn._syncBtn._refreshAlpha()
            end
        end
    end
    addonScrollChild:SetHeight(_y)

    -- Class art (decorative, purely visual -- does not affect layout of any other element)
    do
        local artFile = CLASS_ART_MAP[playerClass] or "warrior.png"
        local classArt = sidebar:CreateTexture(nil, "BACKGROUND", nil, -1)
        classArt:SetTexture(ICONS_PATH .. "class-accent\\" .. artFile)
        classArt:SetSize(156, 145)
        -- In the middle of the addon list's viewport, behind its rows.
        classArt:SetPoint("CENTER", addonScrollFrame, "CENTER", 10, 0)
        classArt:SetAlpha(1)
    end

    -- Version text
    local versionText = MakeFont(sidebar, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    versionText:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 18, 18)
    versionText:SetText("v" .. (EllesmereUI.VERSION or "1.0"))
    versionText:SetAlpha(0.5)

    ---------------------------------------------------------------------------
    --  Build deferred opacity slider: vertical above versionText in the
    --  sidebar, or horizontal beside it under the EllesmereUI and EllesmereUI
    --  Forever themes (their art shares one frame layout).
    --  The orientation follows the theme live (ApplyThemeBG re-lays it out).
    ---------------------------------------------------------------------------
    do
        local SLIDER_H    = 60      -- vertical: track height
        local SLIDER_W    = 90      -- horizontal: track length
        local THUMB_W     = 14      -- thumb size across the track
        local THUMB_H     = 8       -- thumb size along the track (thin bar)
        local TRACK_W     = 2       -- thin track line
        local MIN_ALPHA   = 0.50
        local MAX_ALPHA   = 0.99
        local DEFAULT_A   = 0.99
        local horizontal  = false
        local currentAlpha = DEFAULT_A

        local opacityFrame = CreateFrame("Frame", nil, sidebar)
        opacityFrame:SetFrameLevel(sidebar:GetFrameLevel() + 5)

        -- Track background (thin line)
        local track = opacityFrame:CreateTexture(nil, "BACKGROUND")
        track:SetColorTexture(1, 1, 1, 0.10)

        -- Thumb (sits on top of track, hides the line behind it)
        local thumb = CreateFrame("Frame", nil, opacityFrame)
        thumb:SetFrameLevel(opacityFrame:GetFrameLevel() + 2)

        -- Thumb texture (ARTWORK layer, above track's BACKGROUND)
        local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
        thumbTex:SetAllPoints()
        thumbTex:SetColorTexture(1, 1, 1, 0.25)

        -- Solid blocker behind thumb to hide the track line
        local thumbBlocker = thumb:CreateTexture(nil, "BORDER")
        thumbBlocker:SetPoint("TOPLEFT", thumbTex, "TOPLEFT", 0, 0)
        thumbBlocker:SetPoint("BOTTOMRIGHT", thumbTex, "BOTTOMRIGHT", 0, 0)
        thumbBlocker:SetColorTexture(DARK_BG.r, DARK_BG.g, DARK_BG.b, 1)

        -- Click on track to jump AND begin dragging immediately
        local trackFrame = CreateFrame("Button", nil, opacityFrame)
        trackFrame:SetFrameLevel(opacityFrame:GetFrameLevel())

        -- Track length along the slider axis (falls back before the first layout pass)
        local function TrackLength()
            local len = horizontal and track:GetWidth() or track:GetHeight()
            if not len or len < 1 then len = horizontal and SLIDER_W or SLIDER_H end
            return len
        end

        local function SetOpacity(alpha)
            alpha = math.max(MIN_ALPHA, math.min(MAX_ALPHA, alpha))
            currentAlpha = alpha
            mainFrame:SetAlpha(alpha)
            -- Thumb position: MIN at the bottom / left end, MAX at the top / right end
            local frac = (alpha - MIN_ALPHA) / (MAX_ALPHA - MIN_ALPHA)
            local pos = frac * (TrackLength() - THUMB_H)
            thumb:ClearAllPoints()
            if horizontal then
                thumb:SetPoint("LEFT", track, "LEFT", pos, 0)
            else
                thumb:SetPoint("BOTTOM", track, "BOTTOM", 0, pos)
            end
        end

        -- Cursor position along the track as a 0..1 fraction (nil until the track has a size)
        local function CursorFrac()
            local cx, cy = GetCursorPosition()
            local len = horizontal and track:GetWidth() or track:GetHeight()
            if not len or len < 1 then return nil end
            local origin = horizontal and track:GetLeft() or track:GetBottom()
            if not origin then return nil end
            local cur = (horizontal and cx or cy) / opacityFrame:GetEffectiveScale()
            local frac = (cur - origin - THUMB_H / 2) / (len - THUMB_H)
            return math.max(0, math.min(1, frac))
        end

        -- Dragging (OnUpdate only while active); a click on the track jumps, then drags too
        local dragging = false
        local function StartDrag()
            dragging = true
            thumb:SetScript("OnUpdate", function()
                if not dragging then return end
                local frac = CursorFrac()
                if frac then SetOpacity(MIN_ALPHA + frac * (MAX_ALPHA - MIN_ALPHA)) end
            end)
        end
        local function StopDrag()
            dragging = false
            thumb:SetScript("OnUpdate", nil)
        end
        thumb:EnableMouse(true)
        thumb:SetScript("OnMouseDown", function(_, button)
            if button == "LeftButton" then StartDrag() end
        end)
        thumb:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" then StopDrag() end
        end)
        trackFrame:SetScript("OnMouseDown", function(_, button)
            if button ~= "LeftButton" then return end
            local frac = CursorFrac()
            if frac then SetOpacity(MIN_ALPHA + frac * (MAX_ALPHA - MIN_ALPHA)) end
            StartDrag()
        end)
        trackFrame:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" then StopDrag() end
        end)

        -- Mouse wheel on the whole area
        opacityFrame:EnableMouseWheel(true)
        opacityFrame:SetScript("OnMouseWheel", function(self, delta)
            if EllesmereUI._ShiftWheelScale(delta) then return end
            local cur = mainFrame:GetAlpha()
            SetOpacity(cur + delta * 0.05)
        end)

        -- Orientation from the active theme. Sizes resolve a frame after the
        -- anchors change, so the thumb is re-placed on the next frame.
        local function Layout()
            local theme = EllesmereUI.GetActiveTheme()
            horizontal = (theme == "EllesmereUI" or theme == "EllesmereUI Forever")
            opacityFrame:ClearAllPoints()
            track:ClearAllPoints()
            trackFrame:ClearAllPoints()
            if horizontal then
                opacityFrame:SetSize(SLIDER_W, THUMB_W + 4)
                opacityFrame:SetPoint("LEFT", versionText, "RIGHT", 10, 0)
                track:SetSize(SLIDER_W, TRACK_W)
                track:SetPoint("LEFT", opacityFrame, "LEFT", 0, 0)
                track:SetPoint("RIGHT", opacityFrame, "RIGHT", 0, 0)
                thumb:SetSize(THUMB_H, THUMB_W)
                trackFrame:SetPoint("TOPLEFT", track, "TOPLEFT", 0, THUMB_W / 2)
                trackFrame:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", 0, -(THUMB_W / 2))
            else
                opacityFrame:SetSize(THUMB_W + 12, SLIDER_H + 26)
                opacityFrame:SetPoint("BOTTOM", versionText, "TOP", 0, 16)
                track:SetSize(TRACK_W, SLIDER_H)
                track:SetPoint("TOP", opacityFrame, "TOP", 0, -16)
                track:SetPoint("BOTTOM", opacityFrame, "BOTTOM", 0, 0)
                thumb:SetSize(THUMB_W, THUMB_H)
                trackFrame:SetPoint("TOPLEFT", track, "TOPLEFT", -(THUMB_W / 2), 0)
                trackFrame:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", (THUMB_W / 2), 0)
            end
            C_Timer.After(0, function() SetOpacity(currentAlpha) end)
        end
        EllesmereUI._layoutOpacitySlider = Layout

        -- First layout; its deferred re-place applies DEFAULT_A once the track has a size.
        Layout()
    end

    -- CPU metric keys for the sidebar performance tracker
    local CPU_METRICS = {}
    if Enum and Enum.AddOnProfilerMetric then
        CPU_METRICS = {
            { key = "SessionAvg",   enum = Enum.AddOnProfilerMetric.SessionAverageTime,   label = "Session Avg"   },
            { key = "RecentAvg",    enum = Enum.AddOnProfilerMetric.RecentAverageTime,    label = "Recent Avg"    },
            { key = "EncounterAvg", enum = Enum.AddOnProfilerMetric.EncounterAverageTime, label = "Encounter Avg" },
            { key = "Last",         enum = Enum.AddOnProfilerMetric.LastTime,             label = "Last"          },
            { key = "Peak",         enum = Enum.AddOnProfilerMetric.PeakTime,             label = "Peak"          },
        }
    end

    local function GatherEUICPU()
        local cpuByKey = {}
        for _, m in ipairs(CPU_METRICS) do cpuByKey[m.key] = 0 end
        for _, info in ipairs(ADDON_ROSTER) do
            if IsAddonLoaded(info.folder) then
                if C_AddOnProfiler and C_AddOnProfiler.GetAddOnMetric then
                    for _, m in ipairs(CPU_METRICS) do
                        cpuByKey[m.key] = cpuByKey[m.key] + (C_AddOnProfiler.GetAddOnMetric(info.folder, m.enum) or 0)
                    end
                end
            end
        end
        return cpuByKey
    end

    -- Resource usage tracker (CPU for all EUI addons). Only ticks while the panel is
    -- visible: parented to sidebar, a descendant of mainFrame (hidden frames never tick).

    local resCpuText = MakeFont(sidebar, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    resCpuText:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -20, 18)
    resCpuText:SetJustifyH("RIGHT")
    resCpuText:SetAlpha(0.5)

    local resCpuLabel = MakeFont(sidebar, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    resCpuLabel:SetPoint("BOTTOMRIGHT", resCpuText, "TOPRIGHT", 0, 3)
    resCpuLabel:SetJustifyH("RIGHT")
    resCpuLabel:SetAlpha(0.5)
    resCpuLabel:SetText(EllesmereUI.L("CPU Usage:"))

    local resPerfLabel = MakeFont(sidebar, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    resPerfLabel:SetPoint("BOTTOMRIGHT", resCpuLabel, "TOPRIGHT", 0, 11)
    resPerfLabel:SetJustifyH("RIGHT")
    resPerfLabel:SetAlpha(0.5)
    resPerfLabel:SetText(EllesmereUI.L("All EUI Addons"))

    local resDivider = sidebar:CreateTexture(nil, "ARTWORK")
    resDivider:SetColorTexture(1, 1, 1, 0.15)
    resDivider:SetHeight(1)
    resDivider:SetPoint("BOTTOMRIGHT", resPerfLabel, "BOTTOMRIGHT", 0, -5)
    resDivider:SetPoint("BOTTOMLEFT", resPerfLabel, "BOTTOMLEFT", 0, -5)

    local RES_UPDATE_INTERVAL = 5
    local UpdateResourceText

    UpdateResourceText = function()
        local cpuByKey = GatherEUICPU()
        local cpuVal = cpuByKey["RecentAvg"] or 0
        if C_AddOnProfiler and C_AddOnProfiler.GetAddOnMetric then
            local fps = GetFramerate() or 0
            local pct = 0
            if fps > 0 then
                pct = cpuVal / (1000 / fps) * 100
            end
            resCpuText:SetText(EllesmereUI.COLOR_CODES.WHITE .. string.format("%.3f MS (%.1f%%)", cpuVal, pct) .. "|r")
        else
            resCpuText:SetText("|cffffffffN/A|r")
        end
    end

    local resUpdateFrame = CreateFrame("Frame", nil, sidebar)
    local resTicker
    resUpdateFrame:SetScript("OnShow", function()
        UpdateResourceText()
        if not resTicker then
            resTicker = C_Timer.NewTicker(RES_UPDATE_INTERVAL, UpdateResourceText)
        end
    end)
    resUpdateFrame:SetScript("OnHide", function()
        if resTicker then resTicker:Cancel(); resTicker = nil end
    end)
end

-- The public header API below iterates private tables; a local pairs means setfenv on it
-- cannot swap in one that is handed those tables.
local function BuildContent()
    local pairs = pairs
    -----------------------------------------------------------------------
    --  Right-side content region
    -----------------------------------------------------------------------
    local rightX = SIDEBAR_W
    local rightW = CLICK_W - SIDEBAR_W   -- 1030

    -- Header  (module title + description, sits over the banner artwork)
    headerFrame = CreateFrame("Frame", nil, clickArea)
    headerFrame:SetSize(rightW, HEADER_H)
    headerFrame:SetPoint("TOPLEFT", clickArea, "TOPLEFT", rightX, 0)
    headerFrame:SetFrameLevel(clickArea:GetFrameLevel() + 3)

    local headerTitle = MakeFont(headerFrame, 36, "", 1, 1, 1)
    headerTitle:SetPoint("TOPLEFT", headerFrame, "TOPLEFT", CONTENT_PAD, -35)
    headerFrame._title = headerTitle

    local headerDesc = MakeFont(headerFrame, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    headerDesc:SetPoint("TOPLEFT", headerTitle, "BOTTOMLEFT", 2, -12)
    headerDesc:SetWidth(rightW - CONTENT_PAD * 2)
    headerDesc:SetJustifyH("LEFT")
    headerFrame._desc = headerDesc

    -----------------------------------------------------------------------
    --  Tab bar  (sits below the header, above scrollable content)
    -----------------------------------------------------------------------
    tabBar = CreateFrame("Frame", nil, clickArea)
    tabBar:SetSize(rightW, TAB_BAR_H)
    tabBar:SetPoint("TOPLEFT", headerFrame, "BOTTOMLEFT", -9, 0)
    tabBar:SetFrameLevel(clickArea:GetFrameLevel() + 4)

    tabBar._tabButtons = {}
    EllesmereUI._tabBar = tabBar

    -----------------------------------------------------------------------
    --  Content header  (optional non-scrolling region above the scroll area)
    --  Modules call EllesmereUI:SetContentHeader(buildFunc) to populate it.
    --  buildFunc(frame, width) should build UI into frame and return height.
    -----------------------------------------------------------------------
    local contentBaseTop = HEADER_H + TAB_BAR_H
    local contentMaxH    = CLICK_H - contentBaseTop - FOOTER_H

    contentHeaderFrame = CreateFrame("Frame", nil, clickArea)
    PanelPP.Size(contentHeaderFrame, rightW, 1)
    PanelPP.Point(contentHeaderFrame, "TOPLEFT", clickArea, "TOPLEFT", rightX, -contentBaseTop)
    contentHeaderFrame:SetFrameLevel(clickArea:GetFrameLevel() + 4)
    contentHeaderFrame:EnableMouseWheel(true)
    contentHeaderFrame:SetScript("OnMouseWheel", function(_, delta)
        if scrollFrame then scrollFrame:GetScript("OnMouseWheel")(scrollFrame, delta) end
    end)
    contentHeaderFrame:SetClipsChildren(true)
    contentHeaderFrame:Hide()
    EllesmereUI._contentHeader = contentHeaderFrame
    local contentHeaderH = 0   -- current header height

    -- Subtle background tint (only visible when header is active)
    local contentHeaderBg = contentHeaderFrame:CreateTexture(nil, "BACKGROUND")
    contentHeaderBg:SetColorTexture(0, 0, 0, 0.1)
    PanelPP.DisablePixelSnap(contentHeaderBg)
    contentHeaderBg:SetAllPoints()

    -- 1px divider at the bottom edge of the content header
    local contentHeaderDiv = contentHeaderFrame:CreateTexture(nil, "OVERLAY")
    contentHeaderDiv:SetColorTexture(1, 1, 1, 0.06)
    PanelPP.DisablePixelSnap(contentHeaderDiv)
    PanelPP.Point(contentHeaderDiv, "BOTTOMLEFT", contentHeaderFrame, "BOTTOMLEFT", 0, 0)
    PanelPP.Point(contentHeaderDiv, "BOTTOMRIGHT", contentHeaderFrame, "BOTTOMRIGHT", 0, 0)
    contentHeaderDiv:SetHeight(1)

    local function ApplyContentLayout()
        local wasSuppressed = suppressScrollRangeChanged
        suppressScrollRangeChanged = true

        scrollFrame:ClearAllPoints()
        PanelPP.Point(scrollFrame, "TOPLEFT", clickArea, "TOPLEFT", rightX, -(contentBaseTop + contentHeaderH))
        -- Anchor bottom to footer top so WoW resolves height from both edges, avoiding
        -- the PanelPP.Point vs PanelPP.Height rounding mismatch (1px flicker at the
        -- scroll area's bottom edge when the content header height changes).
        if footerFrame then
            PanelPP.Point(scrollFrame, "BOTTOMRIGHT", footerFrame, "TOPRIGHT", 0, 0)
        else
            local newH = contentMaxH - contentHeaderH
            PanelPP.Height(scrollFrame, newH)
        end

        suppressScrollRangeChanged = wasSuppressed
        UpdateScrollThumb()
    end

    -- Compare strip: frame takes the module description's place in the
    -- header (full content width, height h, its top at the description's
    -- top) and the description fades out; nil removes it. Nothing below moves.
    local stripFrame
    function EllesmereUI.SetCompareStrip(frame, h)
        if stripFrame and stripFrame ~= frame then stripFrame:Hide() end
        stripFrame = frame
        headerDesc:SetAlpha(frame and 0 or 1)
        if frame then
            frame:SetParent(headerFrame)
            frame:SetFrameLevel(headerFrame:GetFrameLevel() + 5)
            PanelPP.Size(frame, rightW, h or 0)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", headerDesc, "TOPLEFT", -(CONTENT_PAD + 2), 0)
            frame:Show()
        end
    end

    -----------------------------------------------------------------------
    --  Scrollable content area
    -----------------------------------------------------------------------
    scrollFrame = CreateFrame("ScrollFrame", "EllesmereUIScrollFrame", clickArea)
    EllesmereUI._scrollFrame = scrollFrame
    PanelPP.Size(scrollFrame, rightW, contentMaxH)
    PanelPP.Point(scrollFrame, "TOPLEFT", clickArea, "TOPLEFT", rightX, -contentBaseTop)
    scrollFrame:SetFrameLevel(clickArea:GetFrameLevel() + 3)
    scrollFrame:EnableMouseWheel(true)
    -- Clip children to the viewport so off-screen widgets are skipped; without it every
    -- widget on the page renders each frame regardless of scroll position.
    scrollFrame:SetClipsChildren(true)

    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    PanelPP.Size(scrollChild, rightW, 1)
    scrollFrame:SetScrollChild(scrollChild)

    -- Thin scrollbar  (hidden when content fits)
    local scrollTrack = CreateFrame("Frame", nil, scrollFrame)
    scrollTrack:SetWidth(4)
    scrollTrack:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", -12, -4)
    scrollTrack:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", -12, 4)
    scrollTrack:SetFrameLevel(scrollFrame:GetFrameLevel() + 1)
    scrollTrack:Hide()

    local trackBg = SolidTex(scrollTrack, "BACKGROUND", 1, 1, 1, 0.02)
    trackBg:SetAllPoints()

    local scrollThumb = CreateFrame("Button", nil, scrollTrack)
    scrollThumb:SetWidth(4)
    scrollThumb:SetHeight(60)
    scrollThumb:SetPoint("TOP", scrollTrack, "TOP", 0, 0)
    scrollThumb:SetFrameLevel(scrollTrack:GetFrameLevel() + 1)
    scrollThumb:EnableMouse(true)
    -- Register for drag so the thumb captures drag events before clickArea
    scrollThumb:RegisterForDrag("LeftButton")
    scrollThumb:SetScript("OnDragStart", function() end)
    scrollThumb:SetScript("OnDragStop", function() end)

    -- Invisible wider hit area so the scrollbar is easier to grab
    local scrollHitArea = CreateFrame("Button", nil, scrollFrame)
    scrollHitArea:SetWidth(16)
    scrollHitArea:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", -6, -4)
    scrollHitArea:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", -6, 4)
    scrollHitArea:SetFrameLevel(scrollTrack:GetFrameLevel() + 2)
    scrollHitArea:EnableMouse(true)
    scrollHitArea:RegisterForDrag("LeftButton")
    scrollHitArea:SetScript("OnDragStart", function() end)
    scrollHitArea:SetScript("OnDragStop", function() end)

    local thumbTex = SolidTex(scrollThumb, "ARTWORK", 1, 1, 1, 0.27)
    thumbTex:SetAllPoints()

    local SCROLL_STEP = 60
    local SMOOTH_SPEED = 12   -- lerp speed (higher = snappier, 10-15 feels good)
    local isDragging = false
    local dragStartY, dragStartScroll

    -- Smooth scroll state
    scrollTarget = 0
    isSmoothing = false

    local function StopScrollDrag()
        if not isDragging then return end
        isDragging = false
        scrollThumb:SetScript("OnUpdate", nil)
    end

    UpdateScrollThumb = function()
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        if maxScroll <= 0 then
            scrollTrack:Hide()
            return
        end
        scrollTrack:Show()
        local trackH = scrollTrack:GetHeight()
        local visH   = scrollFrame:GetHeight()
        local visibleRatio = visH / (visH + maxScroll)
        local thumbH = math.max(30, trackH * visibleRatio)
        scrollThumb:SetHeight(thumbH)
        local scrollRatio = (tonumber(scrollFrame:GetVerticalScroll()) or 0) / maxScroll
        local maxThumbTravel = trackH - thumbH
        scrollThumb:ClearAllPoints()
        scrollThumb:SetPoint("TOP", scrollTrack, "TOP", 0, -(scrollRatio * maxThumbTravel))
    end

    -- Smooth scroll OnUpdate: lerp toward scrollTarget then stop
    smoothFrame = CreateFrame("Frame")
    smoothFrame:Hide()
    smoothFrame:SetScript("OnUpdate", function(_, elapsed)
        local cur = scrollFrame:GetVerticalScroll()
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        -- Snap max downward so we never try to scroll past a pixel-aligned boundary
        local scale = scrollFrame:GetEffectiveScale()
        maxScroll = math.floor(maxScroll * scale) / scale
        -- Re-clamp target in case scroll range changed
        scrollTarget = math.max(0, math.min(maxScroll, scrollTarget))
        local diff = scrollTarget - cur
        if math.abs(diff) < 0.3 then
            -- Close enough -- snap to target and stop
            scrollFrame:SetVerticalScroll(scrollTarget)
            UpdateScrollThumb()
            isSmoothing = false
            smoothFrame:Hide()
            return
        end
        local newScroll = cur + diff * math.min(1, SMOOTH_SPEED * elapsed)
        -- Clamp to valid range
        newScroll = math.max(0, math.min(maxScroll, newScroll))
        -- Round toward the target so the last frames approach monotonically, never bouncing
        if diff > 0 then
            newScroll = math.ceil(newScroll * scale) / scale
        else
            newScroll = math.floor(newScroll * scale) / scale
        end
        -- Re-clamp after rounding (ceil could push past max)
        newScroll = math.max(0, math.min(maxScroll, newScroll))
        scrollFrame:SetVerticalScroll(newScroll)
        UpdateScrollThumb()
    end)

    local function SmoothScrollTo(target)
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        local scale = scrollFrame:GetEffectiveScale()
        -- Snap max downward so target never exceeds a pixel-aligned boundary
        maxScroll = math.floor(maxScroll * scale) / scale
        scrollTarget = math.max(0, math.min(maxScroll, target))
        -- Snap target to pixel boundary so content is pixel-perfect at rest
        scrollTarget = math.floor(scrollTarget * scale + 0.5) / scale
        -- Re-clamp after snapping (rounding could push above max)
        scrollTarget = math.min(scrollTarget, maxScroll)
        if not isSmoothing then
            isSmoothing = true
            smoothFrame:Show()
        end
    end
    EllesmereUI.SmoothScrollTo = SmoothScrollTo

    -- Current content scroll offset: the in-flight target while animating, else the
    -- settled position. Lets callers capture and restore scroll across a page rebuild.
    function EllesmereUI.GetContentScroll()
        if isSmoothing then return scrollTarget or 0 end
        return (scrollFrame and tonumber(scrollFrame:GetVerticalScroll())) or 0
    end

    scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        if EllesmereUI._ShiftWheelScale(delta) then return end
        local maxScroll = EllesmereUI.SafeScrollRange(self)
        if maxScroll <= 0 then return end
        -- Accumulate on top of the current target (not current position) for responsive chained scrolls
        local base = isSmoothing and scrollTarget or self:GetVerticalScroll()
        SmoothScrollTo(base - delta * SCROLL_STEP)
    end)
    scrollFrame:SetScript("OnScrollRangeChanged", function(self)
        if suppressScrollRangeChanged then return end
        -- An offset past the new range would strand the view: the thumb hides
        -- and the wheel ignores a zero range, so pull it back in.
        local maxScroll = EllesmereUI.SafeScrollRange(self)
        if (tonumber(self:GetVerticalScroll()) or 0) > maxScroll then
            self:SetVerticalScroll(maxScroll)
            if scrollTarget > maxScroll then scrollTarget = maxScroll end
        end
        UpdateScrollThumb()
    end)

    local function ScrollThumbOnUpdate(self)
        -- Auto-release when mouse button is no longer held
        if not IsMouseButtonDown("LeftButton") then
            StopScrollDrag()
            return
        end
        -- Cancel any smooth animation during drag
        isSmoothing = false
        smoothFrame:Hide()
        local _, cursorY = GetCursorPosition()
        cursorY = cursorY / self:GetEffectiveScale()
        local deltaY = dragStartY - cursorY
        local trackH = scrollTrack:GetHeight()
        local maxThumbTravel = trackH - self:GetHeight()
        if maxThumbTravel <= 0 then return end
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        local newScroll = math.max(0, math.min(maxScroll, dragStartScroll + (deltaY / maxThumbTravel) * maxScroll))
        -- Snap to whole pixels to prevent sub-pixel widget jitter
        local scale = scrollFrame:GetEffectiveScale()
        newScroll = math.floor(newScroll * scale + 0.5) / scale
        scrollTarget = newScroll
        scrollFrame:SetVerticalScroll(newScroll)
        UpdateScrollThumb()
    end

    scrollThumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        isSmoothing = false
        smoothFrame:Hide()
        isDragging = true
        local _, cursorY = GetCursorPosition()
        dragStartY = cursorY / self:GetEffectiveScale()
        dragStartScroll = scrollFrame:GetVerticalScroll()
        self:SetScript("OnUpdate", ScrollThumbOnUpdate)
    end)
    scrollThumb:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        StopScrollDrag()
    end)

    -- Hit area: click to jump + drag (same as track click but with wider target)
    scrollHitArea:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        -- Cancel any smooth animation
        isSmoothing = false
        smoothFrame:Hide()
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        if maxScroll <= 0 then return end
        -- Jump to cursor position
        local _, cy = GetCursorPosition()
        cy = cy / scrollTrack:GetEffectiveScale()
        local top = scrollTrack:GetTop() or 0
        local trackH = scrollTrack:GetHeight()
        local thumbH = scrollThumb:GetHeight()
        if trackH <= thumbH then return end
        local frac = (top - cy - thumbH / 2) / (trackH - thumbH)
        frac = math.max(0, math.min(1, frac))
        local newScroll = frac * maxScroll
        local scale = scrollFrame:GetEffectiveScale()
        newScroll = math.floor(newScroll * scale + 0.5) / scale
        scrollTarget = newScroll
        scrollFrame:SetVerticalScroll(newScroll)
        UpdateScrollThumb()
        -- Begin dragging via thumb
        isDragging = true
        dragStartY = cy
        dragStartScroll = newScroll
        scrollThumb:SetScript("OnUpdate", ScrollThumbOnUpdate)
    end)
    scrollHitArea:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        StopScrollDrag()
    end)
    -- Controller cursor: pointer-position controls are never stops, and its own
    -- scrolling of the content moves the thumb (the lerp and drag paint their own).
    EllesmereUI.PadHint(scrollThumb, "nodeignore")
    EllesmereUI.PadHint(scrollHitArea, "nodeignore")
    if EllesmereUI.PadCP() then
        scrollFrame:HookScript("OnVerticalScroll", function()
            if not isSmoothing and not isDragging then UpdateScrollThumb() end
        end)
    end

    contentFrame = scrollChild

    -----------------------------------------------------------------------
    --  Content header API  (non-scrolling region above scroll area)
    -----------------------------------------------------------------------
    local _contentHeaderCache = {}   -- keyed by "module::page"
    local _chStash = CreateFrame("Frame")  -- hidden off-screen stash for cached header children
    _chStash:Hide()

    -- Page reuse: a suite page's header is built into its own kept root
    -- (EUI_NS.hdr, a frame of the page pool covering the header frame) that every
    -- later build dresses again; the roots are hidden here, never detached. Every
    -- other header (plugin and outside pages, every page while reuse is off) is
    -- built into the header frame itself and dropped or stashed as always.
    local function ClearContentHeaderInner()
        local H = EUI_NS.hdr
        local isRoot = H.isRoot
        local ch = { contentHeaderFrame:GetChildren() }
        for _, c in ipairs(ch) do
            c:Hide()
            if not isRoot[c] then c:SetParent(nil) end
        end
        local rg = { contentHeaderFrame:GetRegions() }
        for _, r in ipairs(rg) do
            if r ~= contentHeaderBg and r ~= contentHeaderDiv then r:Hide(); r:SetParent(nil) end
        end
        -- The root that showed is cleared like the header frame's own parts
        -- (stale until built again); a saved root keeps its parts. What still
        -- shows over it (an open popup) is pinned first, before the header
        -- collapses under it (Pool.Pin, EllesmereUI_FramePool.lua).
        local act = H.active
        if act then
            if EUI_NS.PoolPin then EUI_NS.PoolPin(act) end
            H.stale[isRoot[act]] = true
            EUI_NS.DropRootForeign(act)
            H.active = nil
        end
        contentHeaderFrame:Hide()
        contentHeaderFrame:SetHeight(1)
        contentHeaderH = 0
        ApplyContentLayout()
    end

    -- Cache the content header's children/regions, reparented to a hidden stash so
    -- ClearContentHeaderInner cannot destroy them while clearing for other pages.
    -- A kept root is only hidden, its height kept for the restore.
    local function SaveContentHeaderToCache(cacheKey)
        if not contentHeaderFrame:IsShown() then return false end
        local H = EUI_NS.hdr
        local root = H.roots[cacheKey]
        if root and H.active == root then
            root:Hide()
            -- what still shows over it stays put while the header collapses
            if EUI_NS.PoolPin then EUI_NS.PoolPin(root) end
            H.active = nil
            H.height[cacheKey] = contentHeaderH
            contentHeaderFrame:Hide()
            contentHeaderFrame:SetHeight(1)
            contentHeaderH = 0
            ApplyContentLayout()
            return true
        end
        local children = {}
        for _, c in ipairs({ contentHeaderFrame:GetChildren() }) do
            if not H.isRoot[c] then children[#children + 1] = c end
        end
        local regions = {}
        for _, r in ipairs({ contentHeaderFrame:GetRegions() }) do
            if r ~= contentHeaderBg and r ~= contentHeaderDiv then regions[#regions + 1] = r end
        end
        if #children == 0 and #regions == 0 then return false end
        -- Move children and regions to stash so ClearContentHeaderInner can't touch them
        for _, c in ipairs(children) do c:Hide(); c:SetParent(_chStash) end
        for _, r in ipairs(regions) do r:Hide(); r:SetParent(_chStash) end
        _contentHeaderCache[cacheKey] = {
            children = children,
            regions  = regions,
            height   = contentHeaderH,
        }
        contentHeaderFrame:Hide()
        contentHeaderFrame:SetHeight(1)
        contentHeaderH = 0
        ApplyContentLayout()
        return true
    end

    -- Restore a previously saved content header from cache. A kept root shows
    -- again with each part's own shown state; a stale one returns false, so the
    -- page and its header are built again together.
    local function RestoreContentHeaderFromCache(cacheKey)
        local H = EUI_NS.hdr
        local root = H.roots[cacheKey]
        if root and H.height[cacheKey] ~= nil then
            if H.stale[cacheKey] then return false end
            for _, c in ipairs({ contentHeaderFrame:GetChildren() }) do c:Hide() end
            for _, r in ipairs({ contentHeaderFrame:GetRegions() }) do
                if r ~= contentHeaderBg and r ~= contentHeaderDiv then r:Hide() end
            end
            root:Show()
            H.active = root
            contentHeaderFrame:Show()
            contentHeaderH = H.height[cacheKey]
            PanelPP.Height(contentHeaderFrame, contentHeaderH)
            ApplyContentLayout()
            return true
        end
        local entry = _contentHeaderCache[cacheKey]
        if not entry then return false end
        -- Hide any current header children first (without orphaning)
        local ch = { contentHeaderFrame:GetChildren() }
        for _, c in ipairs(ch) do c:Hide() end
        local rg = { contentHeaderFrame:GetRegions() }
        for _, r in ipairs(rg) do
            if r ~= contentHeaderBg and r ~= contentHeaderDiv then r:Hide() end
        end
        -- Reparent cached children and regions back to contentHeaderFrame and show
        for _, c in ipairs(entry.children) do c:SetParent(contentHeaderFrame); c:Show() end
        for _, r in ipairs(entry.regions) do r:SetParent(contentHeaderFrame); r:Show() end
        contentHeaderFrame:Show()
        contentHeaderH = entry.height
        PanelPP.Height(contentHeaderFrame, entry.height)
        ApplyContentLayout()
        return true
    end

    -- Stashed headers are dropped; kept roots are marked stale (the one showing
    -- stays until its next build dresses it again).
    local function InvalidateContentHeaderCache()
        for key, entry in pairs(_contentHeaderCache) do
            for _, c in ipairs(entry.children) do c:Hide(); c:SetParent(nil) end
            for _, r in ipairs(entry.regions) do r:Hide(); r:SetParent(nil) end
            _contentHeaderCache[key] = nil
        end
        -- (the stashed copies' parts are dropped at once, as above; the root that
        -- shows keeps its parts until its rebuild clears them)
        local H = EUI_NS.hdr
        for key, root in pairs(H.roots) do
            H.stale[key] = true
            if root ~= H.active then EUI_NS.DropRootForeign(root) end
        end
    end

    -- One page's header only (search-sensitive pages, EllesmereUI._InvalidateSearchSensitive).
    function EUI_NS.InvalidateHeaderKey(key)
        local entry = _contentHeaderCache[key]
        if entry then
            for _, c in ipairs(entry.children) do c:Hide(); c:SetParent(nil) end
            for _, r in ipairs(entry.regions) do r:Hide(); r:SetParent(nil) end
            _contentHeaderCache[key] = nil
        end
        local H = EUI_NS.hdr
        local root = H.roots[key]
        if root then
            H.stale[key] = true
            if root ~= H.active then EUI_NS.DropRootForeign(root) end
        end
    end

    function EllesmereUI:SetContentHeader(buildFunc)
        ClearContentHeaderInner()
        contentHeaderFrame:Show()
        -- A suite page under page reuse builds into its kept root: the header
        -- frame's size, and its frame level, so the builders' level math holds.
        local key = EUI_NS.HeaderReuseKey and EUI_NS.HeaderReuseKey()
        local target = contentHeaderFrame
        if key then
            local H = EUI_NS.hdr
            -- A saved root built again drops its old parts first, as above.
            if H.roots[key] then EUI_NS.DropRootForeign(H.roots[key]) end
            local root = EUI_NS.PoolKept(EUI_NS.headerOwner, key, "Frame", contentHeaderFrame)
            root:SetAllPoints(contentHeaderFrame)
            root:SetFrameLevel(contentHeaderFrame:GetFrameLevel())
            H.roots[key] = root
            H.isRoot[root] = key
            H.active = root
            target = root
        end
        local h = buildFunc(target, rightW) or 0
        contentHeaderH = h
        PanelPP.Height(contentHeaderFrame, h)
        if key then
            local H = EUI_NS.hdr
            H.height[key] = h
            H.stale[key] = nil
            -- dev mode: an idle pooled object left showing on the kept root
            if EUI_NS.PoolDevEndPass then EUI_NS.PoolDevEndPass(target, key) end
        end
        ApplyContentLayout()
    end

    function EllesmereUI:UpdateContentHeaderHeight(h)
        if not contentHeaderFrame:IsShown() then return end
        local oldActualH = contentHeaderFrame:GetHeight()
        -- Save scroll state BEFORE ApplyContentLayout, which may clobber it
        -- if WoW returns a stale scroll range after the resize.
        local savedScroll = scrollFrame and scrollFrame:GetVerticalScroll() or 0
        local savedTarget = scrollTarget
        contentHeaderH = h
        PanelPP.Height(contentHeaderFrame, h)
        -- Use the ACTUAL height change after PixelUtil snapping, not the requested
        -- delta: rounding to physical pixels at the frame's effective scale makes the
        -- real change differ from h-oldH by a sub-pixel amount (1px content shift).
        local newActualH = contentHeaderFrame:GetHeight()
        local delta = newActualH - oldActualH
        ApplyContentLayout()
        -- The scroll frame moved by |delta| px; scroll content the same to hold the viewport.
        if delta ~= 0 and scrollFrame then
            local adjusted = math.max(0, savedScroll + delta)
            scrollFrame:SetVerticalScroll(adjusted)
            if isSmoothing then
                scrollTarget = math.max(0, savedTarget + delta)
            else
                scrollTarget = adjusted
            end
            UpdateScrollThumb()
        end
    end

    -- Silent variant: resizes the header with no scroll compensation, for cosmetic
    -- height changes (buff icons toggled) that must not jump the scroll.
    function EllesmereUI:SetContentHeaderHeightSilent(h)
        if not contentHeaderFrame:IsShown() then return end
        contentHeaderH = h
        PanelPP.Height(contentHeaderFrame, h)
        ApplyContentLayout()
    end

    function EllesmereUI:ClearContentHeader()
        ClearContentHeaderInner()
    end

    -- Lightweight hide (no orphaning), for when the header is already cached.
    -- A kept root hidden this way is built again before it shows (stale), as a
    -- hidden header never reached the stash; its parts go as the next clear
    -- would have dropped them.
    function EllesmereUI:HideContentHeader()
        local H = EUI_NS.hdr
        local act = H.active
        if act then
            H.stale[H.isRoot[act]] = true
            EUI_NS.DropRootForeign(act)
            H.active = nil
        end
        local ch = { contentHeaderFrame:GetChildren() }
        for _, c in ipairs(ch) do c:Hide() end
        local rg = { contentHeaderFrame:GetRegions() }
        for _, r in ipairs(rg) do
            if r ~= contentHeaderBg and r ~= contentHeaderDiv then r:Hide() end
        end
        -- what still shows over the root stays put while the header collapses
        if act and EUI_NS.PoolPin then EUI_NS.PoolPin(act) end
        contentHeaderFrame:Hide()
        contentHeaderFrame:SetHeight(1)
        contentHeaderH = 0
        ApplyContentLayout()
    end

    -- Expose cache functions for SelectPage (outside CreateMainFrame scope)
    function EllesmereUI:SaveContentHeaderToCache(cacheKey)
        return SaveContentHeaderToCache(cacheKey)
    end
    function EllesmereUI:RestoreContentHeaderFromCache(cacheKey)
        return RestoreContentHeaderFromCache(cacheKey)
    end
    function EllesmereUI:InvalidateContentHeaderCache()
        InvalidateContentHeaderCache()
    end

    return rightW, rightX
end

local function BuildFooter(rightW, rightX)
    -----------------------------------------------------------------------
    --  Footer  (Reset to Defaults + Reload UI | Done)
    -----------------------------------------------------------------------
    footerFrame = CreateFrame("Frame", nil, clickArea)
    PanelPP.Size(footerFrame, rightW, FOOTER_H)
    PanelPP.Point(footerFrame, "BOTTOMLEFT", clickArea, "BOTTOMLEFT", rightX, 0)
    footerFrame:SetFrameLevel(clickArea:GetFrameLevel() + 5)

    -----------------------------------------------------------------------
    --  Footer button hover colors  (tweak these to adjust fade targets)
    -----------------------------------------------------------------------
    -- Reset to Defaults / Reload UI  (white, muted)
    local RS_TEXT_R,   RS_TEXT_G,   RS_TEXT_B,   RS_TEXT_A   = 1, 1, 1, .5
    local RS_TEXT_HR,  RS_TEXT_HG,  RS_TEXT_HB,  RS_TEXT_HA  = 1, 1, 1, .7
    local RS_BRD_R,   RS_BRD_G,   RS_BRD_B,   RS_BRD_A     = 1, 1, 1, .4
    local RS_BRD_HR,  RS_BRD_HG,  RS_BRD_HB,  RS_BRD_HA   = 1, 1, 1, .6

    -- Helper: build a footer button with fade hover
    local function MakeFooterBtn(parent, w, h, anchorPoint, anchorTo, anchorRel, ax, ay,
                                  textR, textG, textB, textA, textHR, textHG, textHB, textHA,
                                  brdR, brdG, brdB, brdA, brdHR, brdHG, brdHB, brdHA,
                                  label, onClick)
        local btn = CreateFrame("Button", nil, parent)
        PanelPP.Size(btn, w, h)
        PanelPP.Point(btn, anchorPoint, anchorTo, anchorRel, ax, ay)
        btn:SetFrameLevel(parent:GetFrameLevel() + 1)
        local bg = SolidTex(btn, "BACKGROUND", DARK_BG.r, DARK_BG.g, DARK_BG.b, .92)
        bg:SetAllPoints()
        local brd = EllesmereUI.MakeRoundedBorder(btn, brdR, brdG, brdB, brdA, bg)
        local lbl = MakeFont(btn, 13, nil, textR, textG, textB)
        lbl:SetAlpha(textA); lbl:SetPoint("CENTER"); lbl:SetText(EllesmereUI.L(label))
        btn._label = lbl
        do
            local FADE_DUR = 0.1
            local progress, target = 0, 0
            local function Apply(t)
                lbl:SetTextColor(lerp(textR, textHR, t), lerp(textG, textHG, t), lerp(textB, textHB, t), lerp(textA, textHA, t))
                brd:SetColor(lerp(brdR, brdHR, t), lerp(brdG, brdHG, t), lerp(brdB, brdHB, t), lerp(brdA, brdHA, t))
            end
            local function OnUpdate(self, elapsed)
                local dir = (target == 1) and 1 or -1
                progress = progress + dir * (elapsed / FADE_DUR)
                if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
                    progress = target; self:SetScript("OnUpdate", nil)
                end
                Apply(progress)
            end
            btn:SetScript("OnEnter", function(self) target = 1; self:SetScript("OnUpdate", OnUpdate) end)
            btn:SetScript("OnLeave", function(self) target = 0; self:SetScript("OnUpdate", OnUpdate) end)
        end
        btn:SetScript("OnClick", function() if onClick then onClick() end end)
        return btn
    end

    local FOOTER_BTN_W, FOOTER_BTN_H = 180, 36
    local FOOTER_BTN_GAP = 20   -- gap between Reset and Reload
    local DONE_BTN_W = 160      -- Done button width
    local FOOTER_PAD = 24       -- symmetric inset from left/right edges
    local FOOTER_Y   = 24       -- vertical offset from bottom

    -- Reset button  (left side, FOOTER_PAD from left edge). Plugin and other addons'
    -- pages only: the suite's own resets are on Global Settings' Reset Settings tab
    -- (EllesmereUI._ModuleResetGroups).
    local resetBtn = MakeFooterBtn(footerFrame, FOOTER_BTN_W, FOOTER_BTN_H,
        "BOTTOMLEFT", footerFrame, "BOTTOMLEFT", FOOTER_PAD, FOOTER_Y,
        RS_TEXT_R, RS_TEXT_G, RS_TEXT_B, RS_TEXT_A, RS_TEXT_HR, RS_TEXT_HG, RS_TEXT_HB, RS_TEXT_HA,
        RS_BRD_R, RS_BRD_G, RS_BRD_B, RS_BRD_A, RS_BRD_HR, RS_BRD_HG, RS_BRD_HB, RS_BRD_HA,
        "Reset", function()
            if not activeModule or not modules[activeModule] or not modules[activeModule].onReset then return end
            local config = modules[activeModule]
            local addonTitle = config.title or activeModule
            local msg = EllesmereUI.Lf("Are you sure you want to reset all %1$s settings to their defaults? This will reload your UI.", EllesmereUI.L(addonTitle))
            EllesmereUI:ShowConfirmPopup({
                title       = EllesmereUI.Lf("Reset %1$s", EllesmereUI.L(addonTitle)),
                message     = msg,
                confirmText = "Reset & Reload",
                cancelText  = "Cancel",
                reload      = true,
                onConfirm   = function()
                    config.onReset()
                end,
            })
        end)
    footerFrame._resetBtn = resetBtn

    -- Reload UI  (next to Reset, 40px gap, same white/muted style)
    local reloadBtn = MakeFooterBtn(footerFrame, FOOTER_BTN_W, FOOTER_BTN_H,
        "BOTTOMLEFT", resetBtn, "BOTTOMRIGHT", FOOTER_BTN_GAP, 0,
        RS_TEXT_R, RS_TEXT_G, RS_TEXT_B, RS_TEXT_A, RS_TEXT_HR, RS_TEXT_HG, RS_TEXT_HB, RS_TEXT_HA,
        RS_BRD_R, RS_BRD_G, RS_BRD_B, RS_BRD_A, RS_BRD_HR, RS_BRD_HG, RS_BRD_HB, RS_BRD_HA,
        "Reload UI", function() EllesmereUI.RequestReload(EllesmereUI.L("Reload UI"), EllesmereUI.L("Reload the UI now?")) end)
    footerFrame._reloadBtn = reloadBtn

    -- Per-module Reset visibility: suite pages and pages with no onReset hide Reset and
    -- slide Reload UI left into its slot. Called from SelectModule.
    EllesmereUI._UpdateResetButtonVisible = function(hasReset)
        local rb, rl = footerFrame._resetBtn, footerFrame._reloadBtn
        if not rb or not rl then return end
        rl:ClearAllPoints()
        if hasReset then
            rb:Show()
            rl:SetPoint("BOTTOMLEFT", rb, "BOTTOMRIGHT", FOOTER_BTN_GAP, 0)
        else
            rb:Hide()
            rl:SetPoint("BOTTOMLEFT", footerFrame, "BOTTOMLEFT", FOOTER_PAD, FOOTER_Y)
        end
    end

    -- Social icons  (to the left of Done button)
    do
        local SOCIAL_SIZE = 40
        local SOCIAL_GAP  = 12
        local SOCIAL_ALPHA = 0.35
        local SOCIAL_HOVER = 0.70
        local SOCIAL_FADE  = 0.1

        -- Reusable link popup (created once, shared by all social icons)
        local linkPopup, linkBackdrop
        local function HideLinkPopup()
            if linkPopup then linkPopup:Hide() end
            if linkBackdrop then linkBackdrop:Hide() end
        end
        local function ShowLinkPopup(url, anchorBtn)
            if not linkPopup then
                -- Controller cursor: overlay parent (UIParent unless a controller cursor is loaded).
                local overlayParent = EllesmereUI.OverlayParent()
                linkBackdrop = CreateFrame("Button", nil, overlayParent)
                linkBackdrop:SetFrameStrata("DIALOG")
                linkBackdrop:SetFrameLevel(499)
                linkBackdrop:SetAllPoints(UIParent)
                local bdTex = linkBackdrop:CreateTexture(nil, "BACKGROUND")
                bdTex:SetAllPoints()
                bdTex:SetColorTexture(0, 0, 0, 0.20)
                local fadeIn = linkBackdrop:CreateAnimationGroup()
                fadeIn:SetToFinalAlpha(true)
                local a = fadeIn:CreateAnimation("Alpha")
                a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.2)
                linkBackdrop._fadeIn = fadeIn
                linkBackdrop:RegisterForClicks("AnyUp")
                linkBackdrop:SetScript("OnClick", HideLinkPopup)
                linkBackdrop:Hide()

                linkPopup = CreateFrame("Frame", nil, overlayParent)
                linkPopup:SetFrameStrata("DIALOG")
                linkPopup:SetFrameLevel(500)
                linkPopup:SetSize(380, 72)
                local popFade = linkPopup:CreateAnimationGroup()
                popFade:SetToFinalAlpha(true)
                local pa = popFade:CreateAnimation("Alpha")
                pa:SetFromAlpha(0); pa:SetToAlpha(1); pa:SetDuration(0.2)
                linkPopup._fadeIn = popFade

                local bg = SolidTex(linkPopup, "BACKGROUND", DARK_BG.r, DARK_BG.g, DARK_BG.b, 0.97)
                bg:SetAllPoints()
                EllesmereUI.MakeRoundedBorder(linkPopup, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15, bg)

                local hint = MakeFont(linkPopup, 11, nil, TEXT_SECTION.r, TEXT_SECTION.g, TEXT_SECTION.b, TEXT_SECTION.a)
                hint:SetPoint("TOP", linkPopup, "TOP", 0, -10)
                hint:SetText(EllesmereUI.L("Press Ctrl+C to copy, then Escape to close"))

                local eb = CreateFrame("EditBox", nil, linkPopup)
                eb:SetSize(340, 26)
                eb:SetPoint("TOP", hint, "BOTTOM", 0, -8)
                eb:SetFontObject(GameFontHighlight)
                eb:SetAutoFocus(false)
                eb:SetJustifyH("CENTER")
                local ebBg = SolidTex(eb, "BACKGROUND", 0.112, 0.105, 0.098, 1)
                ebBg:SetPoint("TOPLEFT", -6, 4); ebBg:SetPoint("BOTTOMRIGHT", 6, -4)
                EllesmereUI.RoundBody(eb, ebBg)
                EllesmereUI.MakeRoundedBorder(eb, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.02)
                eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); HideLinkPopup() end)
                eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
                linkPopup:EnableMouse(true)
                linkPopup:SetScript("OnMouseDown", function() linkPopup._eb:SetFocus(); linkPopup._eb:HighlightText() end)
                linkPopup._eb = eb
                -- Controller cursor: the backdrop blocks what is under it without being a stop.
                EllesmereUI.TrackOverlay(linkBackdrop)
                EllesmereUI.TrackOverlay(linkPopup)
                EllesmereUI.PadHint(linkBackdrop, "nodepass")
                -- Controller cursor: its cancel press clicks the backdrop, which closes.
                if EllesmereUI.PadCP() then linkPopup.CloseButton = linkBackdrop end
            end
            linkPopup._eb:SetText(url)
            linkPopup:ClearAllPoints()
            linkPopup:SetPoint("BOTTOM", anchorBtn, "TOP", 0, 8)
            EllesmereUI._MarkPanelPrompt(linkBackdrop)
            EllesmereUI._MarkPanelPrompt(linkPopup)
            linkBackdrop:SetAlpha(0); linkBackdrop:Show(); linkBackdrop._fadeIn:Play()
            linkPopup:SetAlpha(0); linkPopup:Show(); linkPopup._fadeIn:Play()
            linkPopup._eb:SetFocus(); linkPopup._eb:HighlightText()
        end
        -- The same copy box for a link elsewhere in the panel (url, the frame it
        -- opens above): the EUI Legends page's Twitch link.
        EllesmereUI.ShowLinkPopup = ShowLinkPopup

        local socialDefs = {
            { icon = ICONS_PATH .. "twitch-2.png",  url = EllesmereUI.TWITCH_URL,                tooltip = "Twitch" },
            { icon = ICONS_PATH .. "discord-2.png", url = "https://discord.gg/FtCsUSC",             tooltip = "Discord" },
            { icon = ICONS_PATH .. "donate-3.png",  url = "https://www.patreon.com/ellesmere",       tooltip = "Patreon" },
            { icon = ICONS_PATH .. "paypal.png",    url = "https://www.paypal.biz/ellesmeregaming",  tooltip = "PayPal" },
        }

        -- Anchor: rightmost icon sits SOCIAL_GAP to the left of where Done starts
        -- Done is at BOTTOMRIGHT -FOOTER_PAD, so first icon anchor = Done left edge - gap
        local prevAnchor = nil
        for i = #socialDefs, 1, -1 do
            local def = socialDefs[i]
            local btn = CreateFrame("Button", nil, footerFrame)
            PanelPP.Size(btn, SOCIAL_SIZE, SOCIAL_SIZE)
            btn:SetFrameLevel(footerFrame:GetFrameLevel() + 1)
            if not prevAnchor then
                -- Rightmost icon: anchor relative to Done button position
                PanelPP.Point(btn, "BOTTOMRIGHT", footerFrame, "BOTTOMRIGHT",
                    -(FOOTER_PAD + DONE_BTN_W + SOCIAL_GAP + 15), FOOTER_Y + (FOOTER_BTN_H - SOCIAL_SIZE) / 2)
            else
                PanelPP.Point(btn, "RIGHT", prevAnchor, "LEFT", -SOCIAL_GAP, 0)
            end
            prevAnchor = btn

            local tex = btn:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints()
            tex:SetTexture(def.icon)
            tex:SetAlpha(SOCIAL_ALPHA)
            PanelPP.DisablePixelSnap(tex)

            local progress, target = 0, 0
            local function Apply(t)
                tex:SetAlpha(lerp(SOCIAL_ALPHA, SOCIAL_HOVER, t))
            end
            local function OnUpdate(self, elapsed)
                local dir = (target == 1) and 1 or -1
                progress = progress + dir * (elapsed / SOCIAL_FADE)
                if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
                    progress = target; self:SetScript("OnUpdate", nil)
                end
                Apply(progress)
            end
            btn:SetScript("OnEnter", function(self)
                target = 1; self:SetScript("OnUpdate", OnUpdate)
                if def.tooltip and EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, def.tooltip)
                end
            end)
            btn:SetScript("OnLeave", function(self)
                target = 0; self:SetScript("OnUpdate", OnUpdate)
                if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            end)
            btn:SetScript("OnClick", function() ShowLinkPopup(def.url, btn) end)
        end
    end

    -- Close  (right side, FOOTER_PAD from right edge, green, closes window)
    do
        local btn = CreateFrame("Button", nil, footerFrame)
        PanelPP.Size(btn, DONE_BTN_W, FOOTER_BTN_H)
        PanelPP.Point(btn, "BOTTOMRIGHT", footerFrame, "BOTTOMRIGHT", -FOOTER_PAD, FOOTER_Y)
        btn:SetFrameLevel(footerFrame:GetFrameLevel() + 1)
        local bg = SolidTex(btn, "BACKGROUND", DARK_BG.r, DARK_BG.g, DARK_BG.b, .92)
        bg:SetAllPoints()
        local brd = EllesmereUI.MakeRoundedBorder(btn, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 0.7, bg)
        local lbl = MakeFont(btn, 13, nil, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b)
        lbl:SetAlpha(0.7); lbl:SetPoint("CENTER"); lbl:SetText(EllesmereUI.L("Close"))
        -- Hover animation reads from ELLESMERE_GREEN live
        local FADE_DUR = 0.1
        local progress, target = 0, 0
        local function Apply(t)
            local EG = ELLESMERE_GREEN
            lbl:SetTextColor(EG.r, EG.g, EG.b, lerp(0.7, 1, t))
            brd:SetColor(EG.r, EG.g, EG.b, lerp(0.7, 1, t))
        end
        local function OnUpdate(self, elapsed)
            local dir = (target == 1) and 1 or -1
            progress = progress + dir * (elapsed / FADE_DUR)
            if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
                progress = target; self:SetScript("OnUpdate", nil)
            end
            Apply(progress)
        end
        btn:SetScript("OnEnter", function(self) target = 1; self:SetScript("OnUpdate", OnUpdate) end)
        btn:SetScript("OnLeave", function(self) target = 0; self:SetScript("OnUpdate", OnUpdate) end)
        btn:SetScript("OnClick", ClosePanel)
        -- Register for accent updates
        RegAccent({ type="callback", fn=function(r, g, b)
            lbl:SetTextColor(r, g, b, lerp(0.7, 1, progress))
            brd:SetColor(r, g, b, lerp(0.7, 1, progress))
        end })
    end
end

local function CreateMainFrame()
    if mainFrame then return mainFrame end
    -- Relaxed Animations: the open that builds the window and its first page
    -- shows it without a fade.
    if M then M.Quiet() end

    BuildFrame()
    BuildSidebar()
    local rightW, rightX = BuildContent()
    BuildFooter(rightW, rightX)

    return mainFrame
end

-------------------------------------------------------------------------------
--  Tab Bar helpers
-------------------------------------------------------------------------------
-- Display-only tab label overrides ([page identity] = shown label), registered by module options
-- files. Page IDENTITY stays the original string everywhere else (SelectPage, nav targets, unlock elements, spec overrides, saved state); only the tab text changes.
EllesmereUI.TAB_LABEL_OVERRIDES = EllesmereUI.TAB_LABEL_OVERRIDES or {}

-- A page's tab label (not localized): a suite module's own config.tabLabels[page] first,
-- so a label never lands on another module's page of the same name, then the shared
-- TAB_LABEL_OVERRIDES, else the page identity itself. tabLabels is suite-only (plugin
-- configs are ignored), and on EUI_NS, not EllesmereUI: a public slot would let any
-- addon relabel the suite's tabs.
function EUI_NS.GetTabLabel(folderName, page)
    local m = folderName and EUI_NS.IsSuiteKey(folderName) and modules[folderName]
    local own = m and type(m.tabLabels) == "table" and m.tabLabels[page]
    return own or EllesmereUI.TAB_LABEL_OVERRIDES[page] or page
end

-- The page that holds a saved override entry's row. A suite module lists the sections
-- whose rows are on another page in its config.movedSections: [page] = { [section] =
-- the page that holds them, or { page = that page, stay = { [row label] = true } } when
-- some rows are still on the first page }. Returns the page, and true when it is not the
-- entry's own (its section is then not a section of that page). Suite-only, as
-- tabLabels. The entry itself is only read.
function EUI_NS.EntryPage(folderName, page, section, label)
    local m = folderName and EUI_NS.IsSuiteKey(folderName) and modules[folderName]
    local moved = m and type(m.movedSections) == "table" and m.movedSections[page]
    local to = moved and moved[section]
    if type(to) == "table" then
        if to.stay and to.stay[label] then to = nil else to = to.page end
    end
    if to then return to, true end
    return page, false
end

-- Tab buttons are pooled by position (tabBar._tabPool) and re-labelled for each
-- module; tabBar._tabButtons lists the ones in use, in order.
ClearTabs = function()
    for _, btn in ipairs(tabBar._tabButtons) do btn:Hide() end
    wipe(tabBar._tabButtons)
end

-- Relaxed Animations: a tab's hover color eases in and out through the engine's
-- tween driver (M.Blend(btn, "hover", from, to, TabHoverApply), v from 0, idle,
-- to 1, hovered); v = 1 and v = 0 write exactly what the tab's own hover and
-- leave scripts write. The active tab, a disabled tab's reason and every dress
-- or highlight write stay instant (a dress settles a running ease first).
local function TabHoverApply(btn, v)
    if btn._tip or activePage == btn._name then return end
    local c = TEXT_DIM
    if v >= 1 then
        btn._label:SetTextColor(1, 1, 1, 0.86)
    elseif v <= 0 then
        btn._label:SetTextColor(c.r, c.g, c.b, c.a)
    else
        btn._label:SetTextColor(c.r + (1 - c.r) * v, c.g + (1 - c.g) * v, c.b + (1 - c.b) * v, c.a + (0.86 - c.a) * v)
    end
end

-- pad: the room around the label inside the tab (30 unless the module's
-- config.tabPad asks for less).
CreateTabButton = function(index, name, pad)
    local pool = tabBar._tabPool
    if not pool then pool = {}; tabBar._tabPool = pool end
    local btn = pool[index]
    if not btn then
        btn = CreateFrame("Button", nil, tabBar)
        btn:SetHeight(TAB_BAR_H)
        btn:SetFrameLevel(tabBar:GetFrameLevel() + 1)

        local label = MakeFont(btn, 16, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("CENTER", 0, 0)
        btn._label = label

        -- Teal underline for active tab
        local underline = SolidTex(btn, "ARTWORK", ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
        underline:SetPoint("BOTTOM", btn, "BOTTOM", 0, 0)
        btn._underline = underline
        RegAccent({ type="solid", obj=underline, a=1 })

        -- A disabled tab with a reason (btn._tip) shows it on hover; a disabled
        -- tab swallows its click.
        btn:SetScript("OnEnter", function(self)
            -- Compare Profiles: the rows that differ on this tab (ApplyTabCompare).
            if self._cmpTip and not self._tip and EllesmereUI.ShowWidgetTooltip then
                EllesmereUI.ShowWidgetTooltip(self, self._cmpTip, self._cmpTipOpts)
            end
            if self._tip then
                if EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(self, self._tip) end
            elseif activePage ~= self._name then
                if M and M.Blend(self, "hover", 0, 1, TabHoverApply) then return end
                self._label:SetTextColor(1, 1, 1, 0.86)
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if self._cmpTip and not self._tip and EllesmereUI.HideWidgetTooltip then
                EllesmereUI.HideWidgetTooltip()
            end
            if self._tip then
                if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
            elseif activePage ~= self._name then
                if M and M.Blend(self, "hover", 1, 0, TabHoverApply) then return end
                self._label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            end
        end)
        btn:SetScript("OnClick", function(self)
            if not self._disabled then EllesmereUI:SelectPage(self._name) end
        end)
        pool[index] = btn
    end

    -- Relaxed Animations: a hover ease ends first, so the dress below stands.
    if M then M.Settle(btn) end
    btn._name     = name
    btn._disabled = nil
    btn._tip      = nil
    btn._cmpLocked = nil
    local label = btn._label
    label:SetText(EllesmereUI.L(EUI_NS.GetTabLabel(activeModule, name)))
    label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    label:SetAlpha(1)

    local textW = label:GetStringWidth() or 60
    btn:SetWidth(textW + (pad or 30))
    btn._underline:SetSize(textW + 14, 2)
    btn._underline:Hide()
    if EUI_NS.ApplyTabCompare then EUI_NS.ApplyTabCompare(btn) end
    btn:ClearAllPoints()
    btn:Show()

    return btn
end

BuildTabs = function(pageNames, disabledPages, disabledTooltips)
    ClearTabs()
    local div = tabBar._tabDivider
    if div then div:Hide() end
    if not pageNames or #pageNames == 0 then tabBar:SetHeight(0.001); return end
    tabBar:SetHeight(TAB_BAR_H)
    local disabledSet = {}
    if disabledPages then
        for _, name in ipairs(disabledPages) do disabledSet[name] = true end
    end
    -- A suite module's config.tabDividerAfter = n draws a thin line after its
    -- nth tab. One texture, built once. Its config.tabPad sets the room around
    -- each label (Appearance: its tabs sit closer together).
    local cfg = activeModule and EUI_NS.IsSuiteKey(activeModule) and modules[activeModule]
    local divAfter = cfg and cfg.tabDividerAfter
    local tabPad = cfg and cfg.tabPad
    tabBar._tabPad = tabPad
    local xOff = CONTENT_PAD
    for i, name in ipairs(pageNames) do
        local btn = CreateTabButton(i, name, tabPad)
        btn:SetPoint("BOTTOMLEFT", tabBar, "BOTTOMLEFT", xOff, 0)
        xOff = xOff + btn:GetWidth() + 6
        tabBar._tabButtons[i] = btn
        -- Disable tab if in disabledPages list
        if disabledSet[name] then
            btn:EnableMouse(true)  -- keep mouse enabled for tooltip
            btn._label:SetAlpha(0.30)
            -- The tab's scripts show this reason on hover and swallow the click.
            btn._disabled = true
            btn._tip = disabledTooltips and disabledTooltips[name] or nil
        end
        if i == divAfter and i < #pageNames then
            if not div then
                div = tabBar:CreateTexture(nil, "ARTWORK")
                div:SetColorTexture(1, 1, 1, 0.15)
                PanelPP.DisablePixelSnap(div)
                tabBar._tabDivider = div
            end
            div:ClearAllPoints()
            PanelPP.Point(div, "LEFT", tabBar, "BOTTOMLEFT", xOff + 3, TAB_BAR_H / 2)
            div:SetSize(1, 16)
            div:Show()
            xOff = xOff + 12
        end
    end

    ---------------------------------------------------------------------------
    --  Inline search EditBox  (right-aligned in tab bar, always visible)
    ---------------------------------------------------------------------------
    if not tabBar._searchBox then
        local SEARCH_W, SEARCH_H = 210, 28
        local searchFrame = CreateFrame("Frame", nil, tabBar)
        searchFrame:SetSize(SEARCH_W, SEARCH_H)
        searchFrame:SetPoint("BOTTOMRIGHT", tabBar, "BOTTOMRIGHT", -10, (TAB_BAR_H - SEARCH_H) / 2 + 2)
        searchFrame:SetFrameLevel(tabBar:GetFrameLevel() + 2)

        local searchBg = SolidTex(searchFrame, "BACKGROUND", STYLE.SL_INPUT_R, STYLE.SL_INPUT_G, STYLE.SL_INPUT_B, STYLE.SL_INPUT_A + 0.10)
        searchBg:SetAllPoints()
        local searchBrd = EllesmereUI.MakeRoundedBorder(searchFrame, STYLE.BORDER_R, STYLE.BORDER_G, STYLE.BORDER_B, 0.10, searchBg)

        local editBox = CreateFrame("EditBox", nil, searchFrame)
        editBox:SetAllPoints()
        editBox:SetAutoFocus(false)
        editBox:SetFont(EllesmereUI.EXPRESSWAY, 13, "")
        editBox:SetTextColor(STYLE.TEXT_WHITE_R, STYLE.TEXT_WHITE_G, STYLE.TEXT_WHITE_B, 1)
        editBox:SetTextInsets(10, 24, 0, 0)
        editBox:SetMaxLetters(40)

        local placeholder = MakeFont(searchFrame, 12, nil, STYLE.TEXT_DIM_R, STYLE.TEXT_DIM_G, STYLE.TEXT_DIM_B, 0.3)
        placeholder:SetPoint("LEFT", searchFrame, "LEFT", 10, 0)
        placeholder:SetText(EllesmereUI.L("Search Module Settings..."))

        -- Clear button (X) on right side -- frame level above editBox so clicks register
        local clearBtn = CreateFrame("Button", nil, searchFrame)
        clearBtn:SetSize(20, 20)
        clearBtn:SetPoint("RIGHT", searchFrame, "RIGHT", -4, 0)
        clearBtn:SetFrameLevel(editBox:GetFrameLevel() + 2)
        clearBtn:Hide()
        local clearLabel = MakeFont(clearBtn, 15, nil, STYLE.TEXT_DIM_R, STYLE.TEXT_DIM_G, STYLE.TEXT_DIM_B, 0.35)
        clearLabel:SetPoint("CENTER")
        clearLabel:SetText("x")
        clearBtn:SetScript("OnEnter", function() clearLabel:SetTextColor(1, 1, 1, 1) end)
        clearBtn:SetScript("OnLeave", function() clearLabel:SetTextColor(STYLE.TEXT_DIM_R, STYLE.TEXT_DIM_G, STYLE.TEXT_DIM_B, 0.35) end)
        clearBtn:SetScript("OnClick", function()
            editBox:SetText("")
            editBox:ClearFocus()
        end)

        -- Disabled (a page the inline search cannot filter, SelectPage): greyed
        -- like a disabled option, under a blocker that takes the mouse and says why.
        local searchBlock = CreateFrame("Frame", nil, searchFrame)
        searchBlock:SetAllPoints()
        searchBlock:SetFrameLevel(clearBtn:GetFrameLevel() + 1)
        searchBlock:EnableMouse(true)
        searchBlock:Hide()
        searchBlock:SetScript("OnEnter", function()
            EllesmereUI.ShowWidgetTooltip(searchFrame, EllesmereUI.L("Search is not available on this page."))
        end)
        searchBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        tabBar._setSearchDisabled = function(off)
            -- Read live by the options' Ctrl+F (EUI_Options_Shortcuts.lua).
            tabBar._searchOff = off and true or false
            if off then editBox:ClearFocus() end
            searchFrame:SetAlpha(off and 0.3 or 1)
            searchBlock:SetShown(off)
        end

        -- Border hover effect
        searchFrame:SetScript("OnEnter", function() searchBrd:SetColor(STYLE.BORDER_R, STYLE.BORDER_G, STYLE.BORDER_B, 0.15) end)
        searchFrame:SetScript("OnLeave", function() searchBrd:SetColor(STYLE.BORDER_R, STYLE.BORDER_G, STYLE.BORDER_B, 0.10) end)
        editBox:SetScript("OnEditFocusGained", function() searchBrd:SetColor(STYLE.BORDER_R, STYLE.BORDER_G, STYLE.BORDER_B, 0.15) end)
        editBox:SetScript("OnEditFocusLost", function() searchBrd:SetColor(STYLE.BORDER_R, STYLE.BORDER_G, STYLE.BORDER_B, 0.10) end)

        local searchDebounceTimer
        editBox:SetScript("OnTextChanged", function(self, userInput)
            local text = self:GetText() or ""
            if text == "" then
                placeholder:Show()
                clearBtn:Hide()
            else
                placeholder:Hide()
                clearBtn:Show()
            end
            if searchDebounceTimer then searchDebounceTimer:Cancel(); searchDebounceTimer = nil end
            EllesmereUI:ApplyInlineSearch(text, true)
            if text ~= "" then
                searchDebounceTimer = C_Timer.NewTimer(0.5, function()
                    searchDebounceTimer = nil
                    EllesmereUI:ApplyInlineSearch(text)
                end)
            end
        end)

        editBox:SetScript("OnEscapePressed", function(self)
            self:SetText("")
            self:ClearFocus()
        end)

        editBox:SetScript("OnEnterPressed", function(self)
            self:ClearFocus()
        end)

        tabBar._searchBox = editBox
        tabBar._searchFrame = searchFrame

        -- Spec Override capture toggle (left of the search box). All look
        -- and behavior live in EUI_SpecOverrides_Popups.lua (SpecOverrides_SetupButton).
        if EllesmereUI.SpecOverrides_SetupButton then
            local soBtn = CreateFrame("Button", nil, tabBar)
            soBtn:SetSize(26, 26)
            soBtn:SetPoint("RIGHT", searchFrame, "LEFT", -10, 0)
            soBtn:SetFrameLevel(tabBar:GetFrameLevel() + 2)
            EllesmereUI.SpecOverrides_SetupButton(soBtn)
            tabBar._specOvBtn = soBtn
        end
        -- Conditional Overrides has no toolbar button: its cards render as a second section in the spec popup.
    end
    tabBar._searchFrame:Show()
    -- Clear search text when tabs are rebuilt (module switch)
    if tabBar._searchBox:GetText() ~= "" then
        tabBar._searchBox:SetText("")
    end

    -- Defer a relayout so GetStringWidth returns correct values after render
    tabBar:SetScript("OnUpdate", function(self)
        self:SetScript("OnUpdate", nil)
        local x, pad = CONTENT_PAD, self._tabPad or 30
        for _, b in ipairs(self._tabButtons) do
            local tw = b._label:GetStringWidth() or 60
            b:SetWidth(tw + pad)
            if b._underline then b._underline:SetWidth(tw + 14) end
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, 0)
            x = x + b:GetWidth() + 6
        end
    end)
end

-- Pages Compare Profiles cannot compare are locked while it runs
-- (EllesmereUI.CompareLocked, EUI_Profiles_Compare.lua), a link tab with the
-- page it opens. page nil: the module, locked when every page of it is.
-- EllesmereUI._navForced: undo opens a step's own page whatever is locked.
function EUI_NS.CompareBlocks(module, page)
    local Locked = EllesmereUI.CompareLocked
    if not Locked or EllesmereUI._navForced then return false end
    if Locked(module) then return true end
    local cfg = modules[module]
    if page then
        local link = cfg and cfg.pageLinks and cfg.pageLinks[page]
        if link then return Locked(link.module) or Locked(link.module, link.page) end
        return Locked(module, page)
    end
    local pages = cfg and cfg.pages
    if not (pages and pages[1]) then return false end
    for _, p in ipairs(pages) do
        if not Locked(module, p) then return false end
    end
    return true
end
-- The page a module opens on: its last one, else the first Compare can show.
function EUI_NS.CompareOpenPage(module, target, pages)
    if not (target and EUI_NS.CompareBlocks(module, target)) then return target end
    for _, p in ipairs(pages or {}) do
        if p ~= "Unlock Mode" and not EUI_NS.CompareBlocks(module, p) then return p end
    end
    return target
end
-- The page SelectModule opens the module on now, nil for an unknown one.
function EllesmereUI.ModuleOpenPage(folderName)
    local config = modules[folderName]
    if not config then return nil end
    local savedPage = _lastPagePerModule[folderName]
    -- Validate saved page still exists in this module's page list
    local validPage = nil
    if savedPage and config.pages then
        -- (no ipairs: a caller could swap it and be handed the page list)
        for i = 1, #config.pages do
            if config.pages[i] == savedPage then validPage = savedPage; break end
        end
    end
    return EUI_NS.CompareOpenPage(folderName, validPage or (config.pages and config.pages[1]), config.pages)
end
function EUI_NS.COMPARE_LOCK_TIP()
    return EllesmereUI.L("This page can't be compared. Close the comparison to open it.")
end
-- One tab's lock: as a disabled tab, with the reason; not the one on screen.
function EUI_NS.ApplyTabLock(btn, selectedName)
    local lock = btn._name ~= selectedName and activeModule and EUI_NS.CompareBlocks(activeModule, btn._name)
    if lock and not btn._disabled then
        btn._cmpLocked, btn._disabled, btn._tip = true, true, EUI_NS.COMPARE_LOCK_TIP()
        btn._label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        btn._label:SetAlpha(0.30)
        btn._underline:Hide()
    elseif btn._cmpLocked and not lock then
        btn._cmpLocked, btn._disabled, btn._tip = nil, nil, nil
        btn._label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        btn._label:SetAlpha(1)
    end
end
-- Compare Profiles started or ended.
function EllesmereUI.RefreshCompareLocks()
    if EllesmereUI.RefreshSidebarOverrideLocks then EllesmereUI.RefreshSidebarOverrideLocks() end
    if EllesmereUI._ClickToEditPaintRow then EllesmereUI._ClickToEditPaintRow() end
    if tabBar and tabBar._tabButtons and activePage then UpdateTabHighlight(activePage) end
end

UpdateTabHighlight = function(selectedName)
    for _, btn in ipairs(tabBar._tabButtons) do
        EUI_NS.ApplyTabLock(btn, selectedName)
        if btn._disabled then
            -- disabled tab: keep dimmed, no underline
        elseif btn._name == selectedName then
            btn._label:SetTextColor(1, 1, 1, 1)
            btn._underline:Show()
        else
            btn._label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            btn._underline:Hide()
        end
    end
end

-------------------------------------------------------------------------------
--  Inline Search  (filter sections on the current page)
-------------------------------------------------------------------------------
local _pageCache  -- forward declaration; initialized below in page-cache section
-- Pool of reusable highlight border frames (accent-colored, fade-in only)
local _searchHighlightPool = {}
local _searchHighlightsActive = {}

local function GetSearchHighlight()
    local hl = table.remove(_searchHighlightPool)
    if not hl then
        hl = CreateFrame("Frame")
        local c = ELLESMERE_GREEN
        local function MkEdge()
            local t = hl:CreateTexture(nil, "OVERLAY", nil, 7)
            t:SetColorTexture(c.r, c.g, c.b, 1)
            return t
        end
        hl._top = MkEdge()
        hl._bot = MkEdge()
        hl._lft = MkEdge()
        hl._rgt = MkEdge()
        hl._top:SetHeight(1)
        hl._top:SetPoint("TOPLEFT"); hl._top:SetPoint("TOPRIGHT")
        hl._bot:SetHeight(1)
        hl._bot:SetPoint("BOTTOMLEFT"); hl._bot:SetPoint("BOTTOMRIGHT")
        hl._lft:SetWidth(1)
        hl._lft:SetPoint("TOPLEFT", hl._top, "BOTTOMLEFT")
        hl._lft:SetPoint("BOTTOMLEFT", hl._bot, "TOPLEFT")
        hl._rgt:SetWidth(1)
        hl._rgt:SetPoint("TOPRIGHT", hl._top, "BOTTOMRIGHT")
        hl._rgt:SetPoint("BOTTOMRIGHT", hl._bot, "TOPRIGHT")
        -- A search-marked cog on the highlighted setting shows its notification
        -- dot only while this shows (EllesmereUI._SearchHighlightOn / Off,
        -- EllesmereUI_Widgets_RowAddons.lua): a hide, by a recycle or with its
        -- row, reports here.
        hl._euiSearchHL = true
        hl:SetScript("OnHide", function(self)
            if EllesmereUI._SearchHighlightOff then EllesmereUI._SearchHighlightOff(self:GetParent()) end
        end)
    end
    _searchHighlightsActive[#_searchHighlightsActive + 1] = hl
    return hl
end

-- detach: also take each highlight off the row it pulsed on (a page pass of the
-- page pool runs this first, so no highlight rides on a row it resets).
local function RecycleAllSearchHighlights(detach)
    for i = #_searchHighlightsActive, 1, -1 do
        local hl = _searchHighlightsActive[i]
        hl:Hide()
        hl:SetScript("OnUpdate", nil)
        hl:ClearAllPoints()
        if detach then hl:SetParent(nil) end
        _searchHighlightPool[#_searchHighlightPool + 1] = hl
        _searchHighlightsActive[i] = nil
    end
    if EllesmereUI._navHighlights then wipe(EllesmereUI._navHighlights) end
    -- An inline search run recycles without detaching, so a highlight it put
    -- back can still sit hidden on the row it pulsed on: a page pass takes
    -- those off too.
    if detach then
        for i = 1, #_searchHighlightPool do
            local hl = _searchHighlightPool[i]
            if hl:GetParent() then hl:SetParent(nil) end
        end
    end
end

local function PlaySearchHighlight(hl, targetFrame)
    hl:SetParent(targetFrame)
    hl:SetAllPoints(targetFrame)
    hl:SetFrameLevel(targetFrame:GetFrameLevel() + 5)
    hl:SetAlpha(0)
    hl:Show()
    local elapsed = 0
    hl:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.3 then
            self:SetAlpha(0.5)
            self:SetScript("OnUpdate", nil)
            return
        end
        self:SetAlpha(0.5 * (elapsed / 0.3))
    end)
    if EllesmereUI._SearchHighlightOn then EllesmereUI._SearchHighlightOn(targetFrame) end
end

EllesmereUI.PlaySearchHighlight = PlaySearchHighlight
EllesmereUI.GetSearchHighlight = GetSearchHighlight

-- Collect a wrapper's direct children sorted by original Y (top to bottom) into sections
-- { header=frame, members={frame,...} }: each child belongs to the nearest section header above
-- it, children before any header become leading orphans. Split column containers (_leftCol/_rightCol) are single blocks -- searched inside, never re-anchored per child.
local function CollectAllChildren(wrapper)
    local children = { wrapper:GetChildren() }
    -- Objects the page pool parked (idle, hidden) are not part of the page.
    local isIdle = EUI_NS.PoolIsIdle
    if isIdle then
        for i = #children, 1, -1 do
            if isIdle(children[i]) then table.remove(children, i) end
        end
    end
    -- Save original anchor info on first encounter so we can restore later.
    for _, child in ipairs(children) do
        if not child._origAnchor then
            local point, rel, relPoint, x, y = child:GetPoint(1)
            if point then
                child._origAnchor = { point, rel, relPoint, x, y }
            end
        end
        -- For split containers, build a searchable label from all children inside
        if child._leftCol or child._rightCol then
            if not child._splitSearchLabels then
                local labels = {}
                local labelsLoc = {}
                local function GatherLabels(col)
                    if not col then return end
                    local subs = { col:GetChildren() }
                    for _, sub in ipairs(subs) do
                        -- (a parked object keeps its last dress's labels)
                        if not (isIdle and isIdle(sub)) then
                            if sub._sectionName then labels[#labels + 1] = sub._sectionName; labelsLoc[#labelsLoc + 1] = sub._sectionNameLoc or sub._sectionName end
                            if sub._labelText then labels[#labels + 1] = sub._labelText; labelsLoc[#labelsLoc + 1] = sub._labelTextLoc or sub._labelText end
                        end
                    end
                end
                GatherLabels(child._leftCol)
                GatherLabels(child._rightCol)
                child._splitSearchLabels = table.concat(labels, " ")
                -- Bilingual search: localized variant, only stored when it differs (nil on English).
                local _loc = table.concat(labelsLoc, " ")
                if _loc ~= child._splitSearchLabels then child._splitSearchLabelsLoc = _loc end
            end
        end
    end
    table.sort(children, function(a, b)
        local ay = a._origAnchor and a._origAnchor[5] or 0
        local by = b._origAnchor and b._origAnchor[5] or 0
        return ay > by  -- y offsets are negative, so higher (less negative) = higher on page
    end)

    local sections = {}       -- { { header=frame, members={frame,...} }, ... }
    local orphans  = {}       -- children before any section header
    local current  = nil      -- current section entry

    for _, child in ipairs(children) do
        if child._searchIgnore then
            -- Managed outside the inline search (e.g. party sync overlays); never
            -- collect it so the search can't re-anchor or hide/show it.
        elseif child._isSectionHeader then
            current = { header = child, members = {} }
            sections[#sections + 1] = current
        elseif current then
            current.members[#current.members + 1] = child
        else
            orphans[#orphans + 1] = child
        end
    end
    return sections, orphans
end

-- A row outside every section (a manager page's sidebar toggle) a deep link
-- can highlight: the page names it by its English label as it builds it,
-- under "<module>::<page>". Kept weakly; a frame a later render left hidden
-- is never highlighted (the deep link checks IsVisible).
function EllesmereUI._NavTarget(pageKey, text, frame)
    local all = EllesmereUI._navTargets
    if not all then all = {}; EllesmereUI._navTargets = all end
    local t = all[pageKey]
    if not t then t = setmetatable({}, { __mode = "v" }); all[pageKey] = t end
    t[text] = frame
end

function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
    -- Set right before the call by a link that also opens the setting's checkbox
    -- list: the key of the row to flash in it. Taken here, so it never outlives
    -- its own link.
    local openRow = EUI_NS.navOpenRow
    EUI_NS.navOpenRow = nil
    moduleName, pageName = EllesmereUI._ResolveMovedPage(moduleName, pageName, sectionName)
    -- A page showing one section at a time opens on the one named.
    if not preSelectFn and type(sectionName) == "string" then
        local cfg = modules[moduleName]
        if cfg and cfg.selectSection then preSelectFn = cfg.selectSection(pageName, sectionName) end
    end
    -- For split rows (DualRow etc.), narrow a deep-link highlight to the half/slot whose own
    -- label matches instead of pulsing the whole row; returns that child region, or nil to fall
    -- back to the full row. Inline, not a file-scope local: the main chunk is at the 200-local cap.
    local function ResolveHighlightSlot(row, text, exactOnly)
        if not text or not row.GetChildren then return nil end
        local locText = EllesmereUI.L(text) or text
        local regions = { row:GetChildren() }
        -- Objects the page pool parked keep their last dress's labels: not slots.
        local isIdle = EUI_NS.PoolIsIdle
        if isIdle then
            for i = #regions, 1, -1 do
                if isIdle(regions[i]) then table.remove(regions, i) end
            end
        end
        -- A label equal to the text first, so "Sidebar Icons" lands on its own slot rather
        -- than on an earlier "Sidebar Icons Color"; then the first label containing it.
        for _, region in ipairs(regions) do
            local lbl = region._label
            if lbl and lbl.GetText then
                local t = lbl:GetText()
                if t and t ~= "" and (t == text or t == locText) then
                    return region
                end
            end
        end
        if exactOnly then return nil end
        for _, region in ipairs(regions) do
            local lbl = region._label
            if lbl and lbl.GetText then
                local t = lbl:GetText()
                if t and t ~= "" and (t:find(text, 1, true) or (locText ~= text and t:find(locText, 1, true))) then
                    return region
                end
            end
        end
        return nil
    end
    -- The row a text names, from lists of rows, and what of it to highlight: the first
    -- row whose label or slot equals the text, so a later exact match wins over an
    -- earlier row that only contains it; failing that, the first row containing it.
    -- A split row's label joins its halves' ("Top" and "Right"): it counts as equal
    -- only where the left half's own name does. exact: no row that only contains it.
    local function FindRow(lists, text, exact)
        for pass = 1, exact and 1 or 2 do
            for _, rows in ipairs(lists) do
                for _, m in ipairs(rows) do
                    if (m._labelText and m._labelText:find(text, 1, true))
                       or (m._labelTextLoc and m._labelTextLoc:find(text, 1, true)) then
                        local slot = ResolveHighlightSlot(m, text, pass == 1)
                        if pass == 2 or slot or (m._labelText == text or m._labelTextLoc == text)
                           and (not m._leftRegion or m._leftRegion._slotLabel == text) then
                            return m, slot or ResolveHighlightSlot(m, text) or m
                        end
                    end
                end
            end
        end
    end

    -- Refused in combat like Show (see there), before the page selection below
    -- runs, which has no combat check of its own.
    if InCombatLockdown() then
        EllesmereUI.PrintError("Cannot open options during combat.")
        return
    end

    -- First-open split (see _SplitFirstOpen): Show() below returns without
    -- building the panel on the session's first open, so run the whole deep
    -- link next frame rather than navigating a panel that does not exist yet.
    if self:_SplitFirstOpen(function()
        EUI_NS.navOpenRow = openRow
        EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
    end) then return end

    -- One deep-link highlight at a time (owner 2026-11-30: a second Click to
    -- Edit click left the first row highlighted): the last link's row lets go
    -- of its highlight now, and a link still on its way (the timers below)
    -- stands down. Kept on the private namespace (the main chunk is at the
    -- 200-local cap); a highlight a page pass recycled since is no longer
    -- active, and one taken since for another row is left alone.
    local serial = (EUI_NS.navSerial or 0) + 1
    EUI_NS.navSerial = serial
    local prevHl, prevRow = EUI_NS.navHl, EUI_NS.navHlRow
    EUI_NS.navHl, EUI_NS.navHlRow = nil, nil
    if prevHl then
        for i = #_searchHighlightsActive, 1, -1 do
            if _searchHighlightsActive[i] == prevHl then
                if prevHl:GetParent() == prevRow then
                    prevHl:Hide()
                    prevHl:SetScript("OnUpdate", nil)
                    prevHl:ClearAllPoints()
                    table.remove(_searchHighlightsActive, i)
                    _searchHighlightPool[#_searchHighlightPool + 1] = prevHl
                end
                break
            end
        end
    end

    self:Show(preSelectFn ~= nil or moduleName ~= activeModule or pageName ~= activePage)
    self:SelectModule(moduleName)
    -- The module did not open (locked during an override editing session): its
    -- page name and pre-select mean nothing to the module that stays open.
    if modules[moduleName] and activeModule ~= moduleName then return end
    -- A module this standalone build does not have: its page name means nothing here.
    if IS_STANDALONE and not modules[moduleName] then return end
    self:SelectPage(pageName)

    -- Switch dropdown AFTER the page is loaded, then force a full rebuild.
    -- This mirrors exactly what the dropdown's own onChange handler does. A page
    -- of the page pool rebuilds page and header together in the one pass (and a
    -- page invalidated while it showed is built again before the highlight).
    local navEntry = _pageCache[moduleName .. "::" .. pageName]
    if preSelectFn then
        preSelectFn()
        if navEntry and navEntry.reuse then
            self:RefreshPage(true)
        else
            self:InvalidateContentHeaderCache()
            local config = modules[moduleName]
            if config and config.getHeaderBuilder then
                local hb = config.getHeaderBuilder(pageName)
                if hb then self:SetContentHeader(hb) end
            end
            self:RefreshPage(true)
        end
    elseif navEntry and navEntry.reuse and navEntry.stale
       and activeModule == moduleName and activePage == pageName then
        self:RefreshPage(true)
    end

    local function Land()
        if EUI_NS.navSerial ~= serial then return end
        local cacheKey = moduleName .. "::" .. pageName
        local cached = _pageCache[cacheKey]
        if not cached or not cached.wrapper then return end

        local sections, orphans = CollectAllChildren(cached.wrapper)
        -- Two cards of one page can each hold a section of that name (Window
        -- Skins' QUALITY OF LIFE): the row is looked for in all of them.
        local target, hlTarget, lists = nil, nil, {}
        for _, sec in ipairs(sections) do
            if sec.header._sectionName == sectionName or sectionName and sec.header._searchSection == sectionName then
                target = target or sec.header
                lists[#lists + 1] = sec.members
            end
        end
        -- A row the page named for deep links (EllesmereUI._NavTarget), if it shows.
        local byPage = highlightText and EllesmereUI._navTargets and EllesmereUI._navTargets[cacheKey]
        local named = byPage and byPage[highlightText]
        if named and not named:IsVisible() then named = nil end
        if target then
            -- Find the row to scroll to; narrow the highlight to the matching
            -- slot (DualRow half) when possible, otherwise pulse the whole row.
            hlTarget = target
            if highlightText then
                local row, slot = FindRow(lists, highlightText)
                if not row then
                    -- A module card below that section (Appearance) counts as a section
                    -- of its own here: its rows know the section they were built under.
                    lists = { {} }
                    for _, sec in ipairs(sections) do
                        for _, m in ipairs(sec.members) do
                            local h = m._sectionHeader
                            if h and (h._sectionName == sectionName or h._searchSection == sectionName) then
                                lists[1][#lists[1] + 1] = m
                            end
                        end
                    end
                    row, slot = FindRow(lists, highlightText)
                end
                if row then target, hlTarget = row, slot end
            end
        elseif highlightText and not sectionName and not named then
            -- A row built under no section: above the page's first header (a button
            -- among them by a part of its row's label), or in a card without one.
            lists[1] = orphans
            for _, sec in ipairs(sections) do lists[#lists + 1] = sec.members end
            target, hlTarget = FindRow(lists, highlightText, true)
            if not target then target, hlTarget = FindRow({ orphans }, highlightText) end
        end
        if target then
            local filtered = cached._searchFiltered
            -- The page's own search hides the row: its text goes, and the link looks
            -- again on the whole page. A row the search shows keeps the text.
            if filtered and not target:IsShown() and activeModule == moduleName and activePage == pageName then
                if tabBar and tabBar._searchBox then tabBar._searchBox:SetText("") end
                if cached._searchFiltered then EllesmereUI:ApplyInlineSearch("") end
                C_Timer.After(0.05, Land)
                return
            end
            local a = target._origAnchor
            if a then
                -- A filtered page holds its rows closer together than it was built.
                local y = filtered and select(5, target:GetPoint(1)) or a[5]
                local scrollPos = math.abs(y) - 40
                -- A link that opens a list stays at the page's top while its row
                -- shows there.
                if openRow and math.abs(y) + target:GetHeight() <= scrollFrame:GetHeight() then scrollPos = 0 end
                EllesmereUI.SmoothScrollTo(scrollPos)
                -- A page-pool rebuild in between dresses the row again (for
                -- another slot, maybe): no pulse then.
                local Gen = EUI_NS.PoolGen
                local hlGen = Gen and Gen(hlTarget)
                C_Timer.After(0.15, function()
                    if EUI_NS.navSerial ~= serial then return end
                    if Gen and Gen(hlTarget) ~= hlGen then return end
                    local hl = GetSearchHighlight()
                    PlaySearchHighlight(hl, hlTarget)
                    EUI_NS.navHl, EUI_NS.navHlRow = hl, hlTarget
                    -- Undo hides the jump highlights since the last page pass with its result card.
                    local nh = EllesmereUI._navHighlights
                    if not nh then nh = {}; EllesmereUI._navHighlights = nh end
                    nh[#nh + 1] = hl
                    hl._undoRow = hlTarget
                    if not (openRow and hlTarget._control) then return end
                    -- The list closes by itself while its button is out of view: it
                    -- opens once the page has come to rest.
                    local function OpenList()
                        if EUI_NS.navSerial ~= serial or not hlTarget:IsVisible() then return end
                        if Gen and Gen(hlTarget) ~= hlGen then return end
                        local at = tonumber(scrollFrame:GetVerticalScroll()) or 0
                        if math.abs(EllesmereUI.GetContentScroll() - at) > 1 then
                            C_Timer.After(0.05, OpenList)
                            return
                        end
                        EllesmereUI._OpenDropdownOnRow(hlTarget._control, openRow)
                    end
                    OpenList()
                end)
            end
            return
        end
        -- No section by that name: the named row.
        if named then
            C_Timer.After(0.15, function()
                if EUI_NS.navSerial ~= serial or not named:IsVisible() then return end
                local hl = GetSearchHighlight()
                PlaySearchHighlight(hl, named)
                EUI_NS.navHl, EUI_NS.navHlRow = hl, named
                local nh = EllesmereUI._navHighlights
                if not nh then nh = {}; EllesmereUI._navHighlights = nh end
                nh[#nh + 1] = hl
                hl._undoRow = named
            end)
        end
    end
    C_Timer.After(0.05, Land)
end

-- Searchable label for any child frame. On translated clients the localized variant is
-- appended so search matches either language; on English the *Loc fields are nil.
local function GetSearchLabel(child)
    local en = child._labelText or child._sectionName or child._splitSearchLabels
    if not en then return "" end
    local loc = child._labelTextLoc or child._sectionNameLoc or child._splitSearchLabelsLoc
    if loc then return en .. " " .. loc end
    return en
end

-- Resolve the current display text of a dropdown on a region (if any)
local function GetDropdownValueText(region)
    if not region._ddGetValue or not region._ddValues then return nil end
    local key = region._ddGetValue()
    if key == nil then return nil end
    local val = region._ddValues[key]
    if val == nil then return nil end
    if type(val) == "table" then return val.text end
    return tostring(val)
end

-- "No results" hint for the module search box, with a link that hands the
-- query to the sidebar search. Built on first use, parented to the scroll
-- child (not the page wrapper, so the filter never sees it). nil hides it.
local SetInlineEmptyHint
do
    local hint
    SetInlineEmptyHint = function(query)
        if not query then
            if hint then hint:Hide() end
            return
        end
        if not hint then
            hint = CreateFrame("Frame", nil, contentFrame)
            PanelPP.Size(hint, 600, 100)
            -- Blizzard's own search box magnifier (SearchBoxTemplate).
            local icon = hint:CreateTexture(nil, "ARTWORK")
            icon:SetAtlas("common-search-magnifyingglass")
            icon:SetDesaturated(true)
            icon:SetVertexColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.6)
            PanelPP.Size(icon, 24, 24)
            PanelPP.Point(icon, "TOP", hint, "TOP", 0, 0)
            hint._text = MakeFont(hint, 14, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            PanelPP.Point(hint._text, "TOPLEFT", hint, "TOPLEFT", 0, -34)
            PanelPP.Point(hint._text, "TOPRIGHT", hint, "TOPRIGHT", 0, -34)
            hint._text:SetJustifyH("CENTER")
            hint._text:SetWordWrap(false)
            local link = CreateFrame("Button", nil, hint)
            link:SetPoint("TOP", hint._text, "BOTTOM", 0, -8)
            local linkFS = MakeFont(link, 13, nil, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            linkFS:SetPoint("LEFT")
            linkFS:SetText(EllesmereUI.L("Search all modules"))
            local arrow = link:CreateTexture(nil, "ARTWORK")
            arrow:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-right.png")
            arrow:SetVertexColor(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 1)
            PanelPP.Size(arrow, 12, 12)
            PanelPP.Point(arrow, "LEFT", linkFS, "RIGHT", 4, 0)
            RegAccent({ type = "callback", fn = function(r, g, b)
                linkFS:SetTextColor(r, g, b, 1)
                arrow:SetVertexColor(r, g, b, 1)
            end })
            PanelPP.Size(link, linkFS:GetStringWidth() + 16, 18)
            link:SetAlpha(0.8)
            link:SetScript("OnEnter", function() link:SetAlpha(1) end)
            link:SetScript("OnLeave", function() link:SetAlpha(0.8) end)
            link:SetScript("OnClick", function()
                local box = tabBar and tabBar._searchBox
                local q = box and box:GetText() or ""
                -- Clear this box first: it restores the page and cancels its
                -- debounce; then the sidebar search takes over the query.
                if box then box:SetText(""); box:ClearFocus() end
                local sb = EllesmereUI._sidebarSearchBox
                if sb and q ~= "" then
                    sb:SetText(q)
                    sb:SetFocus()
                    sb:SetCursorPosition(#q)
                end
            end)
        end
        local q = query:gsub("||", "|"):gsub("|", "||")
        hint._text:SetText(EllesmereUI.Lf("No results for %s", "\"" .. q .. "\""))
        hint:ClearAllPoints()
        PanelPP.Point(hint, "TOP", contentFrame, "TOP", 0, -40)
        hint:SetFrameLevel(contentFrame:GetFrameLevel() + 20)
        hint:Show()
    end
end

-- A row filter (EllesmereUI.SetInlineRowFilter) works through the same path
-- as an empty search: rowFilter(member) -> true keeps the row, the rest is
-- hidden and the kept rows move up. A typed query wins over it.
function EllesmereUI.SetInlineRowFilter(rowFilter)
    -- Lifting a filter that is not set: nothing to restore. Setting one again
    -- re-applies it (a new page).
    if rowFilter == nil and EUI_NS._rowFilter == nil then return end
    EUI_NS._rowFilter = rowFilter
    if tabBar and tabBar._searchBox and tabBar._searchBox:GetText() ~= "" then return end
    EllesmereUI:ApplyInlineSearch("")
end

-- Compare Profiles: while it runs, every "Show Less Common" section is built
-- expanded (the search's own expansion), so the rows its counts include are
-- on the page. Off: back to the search box's state.
function EllesmereUI.SetCompareExpand(on)
    -- no comparison ran: an open search keeps its sections
    if not on and not EUI_NS._compareExpand then return end
    EUI_NS._compareExpand = on and true or nil
    local side = EllesmereUI._sidebarSearchBox
    local typed = (tabBar and tabBar._searchBox and tabBar._searchBox:GetText() ~= "")
        or (side and side:GetText() ~= "")
    if EllesmereUI.SetLessCommonSearchActive then
        EllesmereUI.SetLessCommonSearchActive(on or typed or false)
    end
end

function EllesmereUI:ApplyInlineSearch(query, skipHighlights)
    -- Relaxed Animations: a page fold still gliding lands first.
    if M then PageFoldLand() end
    SetInlineEmptyHint(nil)
    if not activeModule or not activePage then return end
    local rowFilter = EUI_NS._rowFilter
    local filtering = rowFilter ~= nil and (query == nil or query == "")
    if filtering then query, skipHighlights = "", true end
    -- Active search force-expands every "Show Less Common" section (links hidden);
    -- clearing collapses back to session state. MUST run before the cache lookup below:
    -- a state transition rebuilds and replaces this page's cache entry. A row
    -- filter changes nothing here (a rebuilt page would carry none of the marks
    -- it reads); Compare Profiles holds them expanded for its whole run
    -- (EllesmereUI.SetCompareExpand).
    if EllesmereUI.SetLessCommonSearchActive then
        EllesmereUI.SetLessCommonSearchActive(EUI_NS._compareExpand
            or (not filtering and query ~= nil and query ~= ""))
    end
    local cacheKey = activeModule .. "::" .. activePage
    local cached = _pageCache[cacheKey]
    if not cached or not cached.wrapper then return end

    -- Per-page search-state hook (e.g. the party tab hides its sync overlays
    -- while a search is active). Fires for both filtering and restore.
    if EllesmereUI._onInlineSearch then EllesmereUI._onInlineSearch(query or "") end

    RecycleAllSearchHighlights()
    -- The cogs the last run marked (a setting found inside their popup) go back
    -- to their own look; this run marks its own (EllesmereUI._InlineCogMatch,
    -- EllesmereUI_Widgets_RowAddons.lua).
    if EllesmereUI._ClearInlineCogHits then EllesmereUI._ClearInlineCogHits() end
    local CogMatch = EllesmereUI._InlineCogMatch

    local sections, orphans = CollectAllChildren(cached.wrapper)

    -- Empty query: restore everything
    if (not query or query == "") and not filtering then
        for _, sec in ipairs(sections) do
            sec.header:Show()
            if sec.header._origAnchor then
                sec.header:ClearAllPoints()
                local a = sec.header._origAnchor
                PanelPP.Point(sec.header, a[1], a[2], a[3], a[4], a[5])
            end
            for _, m in ipairs(sec.members) do
                m:Show()
                if m._origAnchor then
                    m:ClearAllPoints()
                    local a = m._origAnchor
                    PanelPP.Point(m, a[1], a[2], a[3], a[4], a[5])
                end
            end
        end
        for _, o in ipairs(orphans) do
            o:Show()
            if o._origAnchor then
                o:ClearAllPoints()
                local a = o._origAnchor
                PanelPP.Point(o, a[1], a[2], a[3], a[4], a[5])
            end
        end
        -- Restore original scroll height
        contentFrame:SetHeight(cached.totalH + 30)
        if scrollFrame and scrollFrame.SetVerticalScroll then
            scrollTarget = 0
            isSmoothing = false
            if smoothFrame then smoothFrame:Hide() end
            scrollFrame:SetVerticalScroll(0)
            UpdateScrollThumb()
        end
        cached._searchFiltered = nil
        return
    end

    local queryLower = query:lower()

    -- Determine which sections are visible and which rows/slots match
    local visibleSections = {}
    for _, sec in ipairs(sections) do
        local sectionName = sec.header._sectionName or ""
        local sectionMatch = not filtering and sectionName:lower():find(queryLower, 1, true)
        -- Bilingual: also match the localized section name on translated clients.
        if not filtering and not sectionMatch and sec.header._sectionNameLoc then
            sectionMatch = sec.header._sectionNameLoc:lower():find(queryLower, 1, true)
        end
        -- Per-page section exclusion hook (e.g. the party tab hides sections that
        -- are synced with raid settings). Only consulted during a live search.
        local excluded = EllesmereUI._searchExcludeSection
            and EllesmereUI._searchExcludeSection(sectionName)

        local anyMemberMatch = false
        local matchingMembers = {}
        for _, m in ipairs(sec.members) do
            local label = GetSearchLabel(m)
            local matched
            if filtering then
                matched = rowFilter(m)
            else
                matched = label ~= "" and label:lower():find(queryLower, 1, true)
            end
            if not matched and not filtering then
                -- Also check current dropdown selected values on this row's regions
                for _, rgn in ipairs({ m._leftRegion, m._midRegion, m._rightRegion }) do
                    if rgn then
                        local ddText = GetDropdownValueText(rgn)
                        if ddText and ddText:lower():find(queryLower, 1, true) then
                            matched = true; break
                        end
                    end
                end
            end
            -- A setting inside one of the row's inline cogs.
            if not matched and CogMatch and not filtering then matched = CogMatch(m, queryLower) end
            if matched then
                anyMemberMatch = true
                matchingMembers[m] = true
            end
        end

        if (sectionMatch or anyMemberMatch) and not excluded then
            visibleSections[#visibleSections + 1] = {
                sec = sec,
                sectionMatch = sectionMatch,
                matchingMembers = matchingMembers,
            }
        else
            sec.header:Hide()
            for _, m in ipairs(sec.members) do m:Hide() end
        end
    end

    -- Orphans are by construction the LEADING widgets on a page: created before its first
    -- SectionHeader call, so _currentSection is nil when TagOptionRow tags them. Match them like
    -- section members instead of hiding them unconditionally, or a query matching only an orphan (a lead "Activate X" button) leaves the page empty.
    local visibleOrphans = {}
    for _, o in ipairs(orphans) do
        local label = GetSearchLabel(o)
        local matched
        if filtering then
            matched = rowFilter(o)
        else
            matched = label ~= "" and label:lower():find(queryLower, 1, true)
        end
        if not matched and not filtering then
            for _, rgn in ipairs({ o._leftRegion, o._midRegion, o._rightRegion }) do
                if rgn then
                    local ddText = GetDropdownValueText(rgn)
                    if ddText and ddText:lower():find(queryLower, 1, true) then
                        matched = true; break
                    end
                end
            end
        end
        if not matched and CogMatch and not filtering then matched = CogMatch(o, queryLower) end
        if matched then
            visibleOrphans[#visibleOrphans + 1] = o
        else
            o:Hide()
        end
    end

    -- Build per-slot highlight targets and count totals to decide if we suppress
    -- highlights (when every visible slot is highlighted, none should glow).
    local highlightTargets = {}  -- list of { frame = region_or_member }
    local totalSlots = 0
    local highlightedSlots = 0

    for _, vs in ipairs(visibleSections) do
        for _, m in ipairs(vs.sec.members) do
            -- Skip spacer frames -- they have no content to highlight
            if m._isSpacer then
                -- still counts as nothing
            else
            -- Collect the slots this member exposes
            local slots = {}
            if m._leftRegion then
                slots[#slots + 1] = { region = m._leftRegion,  label = m._leftRegion._slotLabel  or "" }
            end
            if m._midRegion then
                slots[#slots + 1] = { region = m._midRegion,   label = m._midRegion._slotLabel   or "" }
            end
            if m._rightRegion then
                slots[#slots + 1] = { region = m._rightRegion, label = m._rightRegion._slotLabel or "" }
            end

            if #slots > 0 then
                -- Split row: check each slot individually
                for _, s in ipairs(slots) do
                    if s.label ~= "" then
                        totalSlots = totalSlots + 1
                        local slotMatch = s.label:lower():find(queryLower, 1, true)
                        if not slotMatch then
                            local ddText = GetDropdownValueText(s.region)
                            if ddText then slotMatch = ddText:lower():find(queryLower, 1, true) end
                        end
                        if not slotMatch and CogMatch then slotMatch = CogMatch(s.region, queryLower) end
                        if vs.sectionMatch or slotMatch then
                            highlightedSlots = highlightedSlots + 1
                            highlightTargets[#highlightTargets + 1] = s.region
                        end
                    end
                end
            else
                -- Non-split row: whole member is one slot
                totalSlots = totalSlots + 1
                local label = GetSearchLabel(m)
                local memberMatch = label ~= "" and label:lower():find(queryLower, 1, true)
                if not memberMatch and CogMatch then memberMatch = CogMatch(m, queryLower) end
                if vs.sectionMatch or memberMatch then
                    highlightedSlots = highlightedSlots + 1
                    highlightTargets[#highlightTargets + 1] = m
                end
            end
            end -- _isSpacer else
        end
    end

    -- Same slot/highlight accounting for visible orphans: they already passed the match check, so unlike section members there is no "section matched" bypass to OR in.
    for _, o in ipairs(visibleOrphans) do
        if not o._isSpacer then
            local slots = {}
            if o._leftRegion then slots[#slots + 1] = { region = o._leftRegion,  label = o._leftRegion._slotLabel  or "" } end
            if o._midRegion  then slots[#slots + 1] = { region = o._midRegion,   label = o._midRegion._slotLabel   or "" } end
            if o._rightRegion then slots[#slots + 1] = { region = o._rightRegion, label = o._rightRegion._slotLabel or "" } end

            if #slots > 0 then
                for _, s in ipairs(slots) do
                    if s.label ~= "" then
                        totalSlots = totalSlots + 1
                        local slotMatch = s.label:lower():find(queryLower, 1, true)
                        if not slotMatch then
                            local ddText = GetDropdownValueText(s.region)
                            if ddText then slotMatch = ddText:lower():find(queryLower, 1, true) end
                        end
                        if not slotMatch and CogMatch then slotMatch = CogMatch(s.region, queryLower) end
                        if slotMatch then
                            highlightedSlots = highlightedSlots + 1
                            highlightTargets[#highlightTargets + 1] = s.region
                        end
                    end
                end
            else
                totalSlots = totalSlots + 1
                highlightedSlots = highlightedSlots + 1
                highlightTargets[#highlightTargets + 1] = o
            end
        end
    end

    -- If every visible slot is highlighted, suppress all highlights
    local suppressHighlights = (highlightedSlots >= totalSlots)

    -- Build a fast lookup for highlight targets
    local hlSet = {}
    if not suppressHighlights then
        for _, target in ipairs(highlightTargets) do
            hlSet[target] = true
        end
    end

    -- Re-anchor visible items sequentially from top
    local startY = -6
    local y = startY

    -- Matching orphans lead the page (always before the first section in the source
    -- layout), so place and highlight them first; the sections loop continues from y.
    for _, o in ipairs(visibleOrphans) do
        if o._isSpacer then
            o:Hide()
        else
            local ox = o._origAnchor and o._origAnchor[4] or CONTENT_PAD
            o:ClearAllPoints()
            PanelPP.Point(o, "TOPLEFT", cached.wrapper, "TOPLEFT", ox, y)
            o:Show()

            if not suppressHighlights and not skipHighlights then
                if o._leftRegion and hlSet[o._leftRegion] then
                    local hl = GetSearchHighlight(); PlaySearchHighlight(hl, o._leftRegion)
                end
                if o._midRegion and hlSet[o._midRegion] then
                    local hl = GetSearchHighlight(); PlaySearchHighlight(hl, o._midRegion)
                end
                if o._rightRegion and hlSet[o._rightRegion] then
                    local hl = GetSearchHighlight(); PlaySearchHighlight(hl, o._rightRegion)
                end
                if not o._leftRegion and hlSet[o] then
                    local hl = GetSearchHighlight(); PlaySearchHighlight(hl, o)
                end
            end

            y = y - o:GetHeight()
        end
    end

    for _, vs in ipairs(visibleSections) do
        local sec = vs.sec
        local hdrX = sec.header._origAnchor and sec.header._origAnchor[4] or CONTENT_PAD
        sec.header:ClearAllPoints()
        PanelPP.Point(sec.header, "TOPLEFT", cached.wrapper, "TOPLEFT", hdrX, y)
        sec.header:Show()
        y = y - sec.header:GetHeight()

        for _, m in ipairs(sec.members) do
            -- Hide spacers during search -- they're just empty gaps. A row
            -- filter keeps only its own rows (search keeps a matching section
            -- whole, for context).
            if m._isSpacer or (filtering and not vs.matchingMembers[m]) then
                m:Hide()
            else
            local mx = m._origAnchor and m._origAnchor[4] or CONTENT_PAD
            m:ClearAllPoints()
            PanelPP.Point(m, "TOPLEFT", cached.wrapper, "TOPLEFT", mx, y)
            m:Show()

            if not suppressHighlights and not skipHighlights then
                -- Check slot-level highlights for split rows
                if m._leftRegion and hlSet[m._leftRegion] then
                    local hl = GetSearchHighlight()
                    PlaySearchHighlight(hl, m._leftRegion)
                end
                if m._midRegion and hlSet[m._midRegion] then
                    local hl = GetSearchHighlight()
                    PlaySearchHighlight(hl, m._midRegion)
                end
                if m._rightRegion and hlSet[m._rightRegion] then
                    local hl = GetSearchHighlight()
                    PlaySearchHighlight(hl, m._rightRegion)
                end
                -- Non-split row highlight
                if not m._leftRegion and hlSet[m] then
                    local hl = GetSearchHighlight()
                    PlaySearchHighlight(hl, m)
                end
            end

            y = y - m:GetHeight()
            end -- _isSpacer else
        end
    end

    -- Resize content to fit visible items only
    local visibleH = math.abs(y - startY)
    if #visibleSections == 0 and #visibleOrphans == 0 and query:match("%S") then
        SetInlineEmptyHint(query)
        visibleH = 140
    end
    contentFrame:SetHeight(visibleH + 30)

    if scrollFrame and scrollFrame.SetVerticalScroll then
        scrollTarget = 0
        isSmoothing = false
        if smoothFrame then smoothFrame:Hide() end
        scrollFrame:SetVerticalScroll(0)
        UpdateScrollThumb()
    end
    -- Mark this page as currently search-filtered so it is reliably restored when
    -- shown again, even if the search box was cleared on a tab/module switch.
    cached._searchFiltered = true
end

-------------------------------------------------------------------------------
--  Sidebar highlight  (icon on/off swap)
-------------------------------------------------------------------------------
UpdateSidebarHighlight = function(selectedFolder)
    for folder, btn in pairs(sidebarButtons) do
        -- Relaxed Animations: a hover ease ends first, so the writes below stand.
        if M then M.Settle(btn) end
        btn._hoverGlow:Hide()
        btn._hoverIndicator:Hide()
        if folder == selectedFolder then
            btn._indicator:Show()
            btn._glow:Show()
            btn._glowTop:Show()
            btn._glowBot:Show()
            btn._label:SetTextColor(NAV_SELECTED_TEXT.r, NAV_SELECTED_TEXT.g, NAV_SELECTED_TEXT.b, NAV_SELECTED_TEXT.a)
            if btn._icon then
                btn._icon:SetTexture(btn._iconOff)
                btn._icon:SetDesaturated(false)
                btn._icon:SetAlpha(NAV_SELECTED_ICON_A)
            end
            if btn._iconGlow then btn._iconGlow:Show() end
        else
            btn._indicator:Hide()
            btn._glow:Hide()
            btn._glowTop:Hide()
            btn._glowBot:Hide()
            if btn._iconGlow then btn._iconGlow:Hide() end
            if btn._loaded then
                btn._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
                if btn._icon then
                    btn._icon:SetTexture(btn._iconOff)
                    btn._icon:SetDesaturated(false)
                    btn._icon:SetAlpha(NAV_ENABLED_ICON_A)
                end
            else
                btn._label:SetTextColor(NAV_DISABLED_TEXT.r, NAV_DISABLED_TEXT.g, NAV_DISABLED_TEXT.b, NAV_DISABLED_TEXT.a)
                if btn._icon then
                    btn._icon:SetDesaturated(true)
                    btn._icon:SetAlpha(NAV_DISABLED_ICON_A)
                end
            end
        end
    end
    -- the loop above washes the greyed rows out
    if EllesmereUI.RefreshSidebarOverrideLocks then EllesmereUI.RefreshSidebarOverrideLocks() end
    -- Controller cursor: the selected row is its first stop when the window opens.
    if EllesmereUI.PadCP() then
        for folder, btn in pairs(sidebarButtons) do
            EllesmereUI.PadHint(btn, "nodepriority", folder == selectedFolder and 1 or false)
        end
    end
end

-------------------------------------------------------------------------------
--  Content clearing
-------------------------------------------------------------------------------
-- Empties the content area when the selected module has no pages: clears the
-- refresh list, the content header and the row counters, then hides every child
-- and region of scrollChild. The cached page wrappers among them stay attached
-- (_pageCache still holds them and shows them again).
ClearContent = function()
    if not scrollChild then return end
    -- Clear widget refresh registry
    ClearWidgetRefreshList()
    -- Clear content header (non-scrolling region) if active
    if EllesmereUI.ClearContentHeader then
        EllesmereUI:ClearContentHeader()
    end
    -- Reset alternating row counters
    ResetRowCounters()
    -- Clear per-page layout flags so they don't bleed into the next page
    if scrollChild then scrollChild._showRowDivider = nil end
    -- Hide copy popup if visible
    if EllesmereUI._copyPopup then EllesmereUI._copyPopup:Hide() end
    if EllesmereUI._copyBackdrop then EllesmereUI._copyBackdrop:Hide() end
    -- Hidden, never detached: a detached cached wrapper would show again
    -- detached from the panel when its page is revisited.
    local children = { scrollChild:GetChildren() }
    for _, child in ipairs(children) do child:Hide() end
    local regions = { scrollChild:GetRegions() }
    for _, region in ipairs(regions) do region:Hide() end
end

-------------------------------------------------------------------------------
--  SPLIT COLUMN LAYOUT
--  Creates two side-by-side scrollable column frames with a 1px divider.
--  Usage:  local left, right, splitFrame = EllesmereUI:CreateSplitColumns(parent, yOffset)
--  Widgets anchor to left/right using the same TOPLEFT + yOffset pattern.
--  Call splitFrame:SetHeight(maxH) after populating both columns.
-------------------------------------------------------------------------------
function EllesmereUI:CreateSplitColumns(parent, yOffset)
    local PAD = 20        -- space between column edge and divider
    local DIV_W = 1       -- divider width
    local totalW = parent:GetWidth()
    local colW = math.floor((totalW - PAD * 2 - DIV_W) / 2)
    -- Pooled with the page on a page-pool host (EllesmereUI_FramePool.lua).
    local NewFrame = EUI_NS.PoolCreateFrame or CreateFrame

    local splitFrame = NewFrame("Frame", nil, parent)
    splitFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yOffset or 0)
    splitFrame:SetWidth(totalW)
    splitFrame:SetHeight(1)  -- caller sets final height

    local leftCol = NewFrame("Frame", nil, splitFrame)
    leftCol:SetPoint("TOPLEFT", splitFrame, "TOPLEFT", 0, 0)
    leftCol:SetSize(colW, 1)

    local divider = splitFrame:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, 0.08)
    divider:SetWidth(DIV_W)
    divider:SetPoint("TOP", splitFrame, "TOP", 0, 0)
    divider:SetPoint("BOTTOM", splitFrame, "BOTTOM", 0, 0)

    local rightCol = NewFrame("Frame", nil, splitFrame)
    rightCol:SetPoint("TOPRIGHT", splitFrame, "TOPRIGHT", 0, 0)
    rightCol:SetSize(colW, 1)

    splitFrame._leftCol  = leftCol
    splitFrame._rightCol = rightCol
    splitFrame._divider  = divider
    splitFrame._colW     = colW

    -- Mark columns with split parent so RowBg can extend backgrounds full width
    leftCol._splitParent  = splitFrame
    rightCol._splitParent = splitFrame

    return leftCol, rightCol, splitFrame
end

-------------------------------------------------------------------------------
--  Module Registration
--  RegisterModule is the suite's own entry point. Third-party addons use
--  EllesmereUI.RegisterPlugin (see the Plugin API section), which can only create
--  new sidebar sections; a page an older addon registers here under a key of its
--  own still registers as it always did (see "Pages from addons written before
--  this API"). For the suite's own pages:
--   * the caller's file must resolve to a trusted folder; every other caller,
--     including one without a file path (a loadstring chunk, a call routed
--     through a C function), and every key that is not a suite page, takes that
--     outside path, which never takes a suite key;
--   * outside standalone builds the only trusted caller is the options addon, and
--     only while it loads or the core drains its deferred inits
--     (EUI_NS.CoreRegistrationOpen), so a suite key cannot be claimed ahead of
--     the real registration;
--   * only suite keys are accepted (suite folders + the fixed panel pages), and
--     each one is sealed on first registration: it cannot be registered again.
-------------------------------------------------------------------------------
do
    -- Locals, not globals: setfenv on the public RegisterModule must not be
    -- able to swap the functions that see the caller's config and stack.
    local type, debugstack = type, debugstack
    -- Non-roster suite pages that register through RegisterModule. _EUILegends
    -- registers no page (EUI Legends is a Global Settings tab): it stays a suite
    -- key so no other addon's page takes it, and SelectModule sends it to the
    -- tab (MOVED_MODULES).
    local CORE_PAGE_KEYS = {
        [EllesmereUI.GLOBAL_KEY] = true,
        [EllesmereUI.APPEARANCE_KEY] = true,
        _EUIProfiles   = true,
        _EUIPatchNotes = true,
        _EUILegends    = true,
    }
    local sealed = {}
    -- The suite's own addon folders (callers in standalone builds; the suite-core
    -- marker below).
    local ALLOWED = {
        EllesmereUI = true,
        EllesmereUIOptions = true,  -- the LoadOnDemand options surface: every module's options file registers from here
        EllesmereUIActionBars = true,
        EllesmereUIAuraBuffReminders = true,
        EllesmereUICooldownManager = true,
        EllesmereUINameplates = true,
        EllesmereUIPartyMode = true,
        EllesmereUIRaidFrames = true,
        EllesmereUIResourceBars = true,
        EllesmereUIUnitFrames = true,
        EllesmereUIMythicTimer = true,
        -- v6.6 split
        EllesmereUIQoL = true,
        EllesmereUIBlizzardSkin = true,
        EllesmereUIQuestTracker = true,
        EllesmereUIMinimap = true,
        EllesmereUIChat = true,
        EllesmereUIMessaging = true,
        EllesmereUIDamageMeters = true,
        EllesmereUIBags = true,
        EllesmereUIDataBars = true,
        EllesmereUIQuickdraw = true,
        EllesmereUIGroupFinder = true,
        EllesmereUIForeverEssentials = true,
        EllesmereUISimpleLootCouncil = true,
        EllesmereUIWispAndRuin = true,
    }

    -- Shared tail of every accepted registration. Only reachable from the
    -- trusted paths below and from the plugin registry. open: an outside
    -- addon's own key, which it may register again (as it always could).
    function EUI_NS.StoreModule(folderName, config, open)
        if not open then sealed[folderName] = true end
        modules[folderName] = config
        -- If the UI is built, update the sidebar button now; else RefreshSidebarStates does it on first open
        local btn = sidebarButtons[folderName]
        if btn then
            btn._loaded = true
            btn._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
            if btn._icon then
                btn._icon:SetDesaturated(false)
                btn._icon:SetAlpha(NAV_ENABLED_ICON_A)
            end
        end
        -- Don't auto-select here; RefreshSidebarStates handles default selection in roster order
    end

    function EUI_NS.IsModuleKeyTaken(folderName)
        return sealed[folderName] == true
    end

    -- One of the suite's own addon folders (exact names: an outside addon may
    -- start its folder name with "EllesmereUI" too).
    function EUI_NS.IsSuiteFolder(folder)
        return ALLOWED[folder] == true
    end

    -- A suite page's key: any suite folder (including one the running client
    -- hides from the sidebar), one of the fixed panel pages, or a key the core
    -- registered itself.
    function EUI_NS.IsSuiteKey(key)
        if EUI_NS.IsPluginKey(key) then return false end
        return ALLOWED[key] == true or CORE_PAGE_KEYS[key] == true or sealed[key] == true
    end

    -- Internal registration for pages the core file builds itself (no caller check).
    function EUI_NS.RegisterCoreModule(folderName, config, isCore)
        if type(folderName) ~= "string" or type(config) ~= "table" then return false end
        if sealed[folderName] or EUI_NS.IsPluginKey(folderName) then return false end
        config._euiCore = isCore == true
        config._plugin = nil
        EUI_NS.StoreModule(folderName, config)
        return true
    end

    function EllesmereUI:RegisterModule(folderName, config)
        if type(folderName) ~= "string" or type(config) ~= "table" then return end
        -- The caller's addon folder, from its file path (nil without one).
        local caller = debugstack(2, 1, 0) or ""
        local callerFolder = caller:match("AddOns/([^/]+)/")
        -- A suite page from one of our folders: accepted from the options addon
        -- inside the registration window, never from anywhere else. Standalone
        -- builds bundle the options files flat into the one addon.
        if callerFolder and ALLOWED[callerFolder]
           and (ALLOWED[folderName] or CORE_PAGE_KEYS[folderName]) then
            if IS_STANDALONE
               or (callerFolder == "EllesmereUIOptions" and EUI_NS.CoreRegistrationOpen()) then
                -- Suite-core marker (module key is a suite folder), gating the toolbar whitelists:
                -- the overrides icon renders for core modules only, the inline search for core
                -- modules + Global Settings. Companion/external pages stay unmarked, so neither
                -- control renders for them (see SelectModule).
                EUI_NS.RegisterCoreModule(folderName, config, ALLOWED[folderName] == true)
            end
            return
        end
        -- Anything else is another addon's, whatever folder its caller names: a
        -- page under a key of its own registers as it did before the plugin API;
        -- a suite page is never replaced.
        EUI_NS.RegisterExternal(callerFolder, folderName, config)
    end
    -- The core registers the suite's own pages through this one, never through
    -- whatever may sit on the public slot by then (EllesmereUI.lua).
    EUI_NS.CoreRegisterModule = EllesmereUI.RegisterModule
end

-------------------------------------------------------------------------------
--  Page / Module Selection
-------------------------------------------------------------------------------
-- From here on the public functions iterate private tables (page cache, a
-- module's page list): local iterators mean setfenv cannot swap in one that
-- is handed those tables. (Declared after CreateMainFrame and its Build*
-- functions; BuildSidebar and BuildContent declare their own pairs, the others
-- use none.)
local pairs, ipairs = pairs, ipairs
-- Page cache: maps "moduleName::pageName" -> { wrapper, totalH, headerBuilder }
-- On revisit, we show the cached wrapper and refresh widget values instead of rebuilding.
_pageCache = {}
-- Private: an entry's headerBuilder / wrapper is live page content, so the
-- cache is shared with the core files only (global search reads it).
EUI_NS.pageCache = _pageCache
local _activePageWrapper  -- the currently-visible wrapper frame

-- Page reuse (EllesmereUIOptions/EllesmereUI_FramePool.lua). A suite page under
-- the one switch (EllesmereUI._reusePages) keeps ONE wrapper for the session:
-- every pass of the page dresses it again (entry.reuse), an invalidation only
-- marks the entry stale (the page stays on screen until its rebuild), and its
-- header gets a kept root. Every other page (plugins, other addons' pages, every
-- page while the switch is off) is built anew and dropped as it always was.
-- An entry keeps the mode it was made with.
local function ReuseFor(moduleName)
    return EllesmereUI._reusePages and EUI_NS.PoolKept ~= nil and EUI_NS.IsSuiteKey(moduleName) or false
end

-- The page whose content header is being built, when it builds into a kept
-- root: the page pass's page, else the active one (selector handlers).
function EUI_NS.HeaderReuseKey()
    local m, p = EllesmereUI._buildingModule, EllesmereUI._buildingPage
    if not (m and p) then m, p = activeModule, activePage end
    if not (m and p) or not ReuseFor(m) then return nil end
    return m .. "::" .. p
end

-- A build-and-drop page's teardown: hidden, detached (WoW never frees it), dropped.
local function DropLegacyPage(key, entry)
    if entry.wrapper then
        entry.wrapper:Hide()
        entry.wrapper:SetParent(nil)
    end
    _pageCache[key] = nil
end

-- The active page lost its entry, or holds a stale one, while the panel is closed
-- or folded: it is rebuilt as the panel shows again instead of showing blank
-- (RefreshPage's deferral, consumed by the on-show callback and the unfold).
local function PendActiveRebuild()
    if not (activeModule and activePage) then return end
    if mainFrame and mainFrame:IsShown() and not EllesmereUI._panelCollapsed then return end
    local e = _pageCache[activeModule .. "::" .. activePage]
    if not e or e.stale then EllesmereUI._pendingForceRefresh = true end
end

-- Invalidate all cached pages (called on profile reset, module reload, etc.)
function EllesmereUI:InvalidatePageCache()
    local keepActive
    for key, entry in pairs(_pageCache) do
        if entry.reuse then
            entry.stale = true
            if entry.wrapper == _activePageWrapper then keepActive = true end
        else
            DropLegacyPage(key, entry)
        end
    end
    if not keepActive then _activePageWrapper = nil end
    if EllesmereUI.InvalidateContentHeaderCache then
        EllesmereUI:InvalidateContentHeaderCache()
    end
    PendActiveRebuild()
end

-- Invalidate cached pages for a SINGLE module (key prefix "Module::"), e.g. on spec change
-- where only the per-spec module's pages go stale. Panel OPEN: the shown page's wrapper is kept
-- so the screen is not blanked (the caller rebuilds it in place via RefreshPage(true)). Panel
-- CLOSED: every cached page is dropped for a fresh build. Teardown matches RefreshPage: Hide + SetParent(nil) the wrapper, then drop the entry.
function EllesmereUI:InvalidateModulePageCache(moduleName)
    if not moduleName then return end
    local prefix = moduleName .. "::"
    local keepKey
    if self.IsShown and self:IsShown() and activeModule and activePage then
        keepKey = activeModule .. "::" .. activePage
    end
    for key, entry in pairs(_pageCache) do
        if key:sub(1, #prefix) == prefix and key ~= keepKey then
            if entry.reuse then
                entry.stale = true
            else
                DropLegacyPage(key, entry)
            end
        end
    end
    PendActiveRebuild()
end

-- Every page whose last build read the search flag (the "Show Less Common"
-- sections, Bar Glows): stale (page reuse) or dropped, with its header. True when
-- the active page is one of them (the caller rebuilds it).
function EllesmereUI._InvalidateSearchSensitive()
    local activeKey = activeModule and activePage and (activeModule .. "::" .. activePage)
    local hit = false
    for key, entry in pairs(_pageCache) do
        if entry.searchSensitive then
            if key == activeKey then hit = true end
            if entry.reuse then
                entry.stale = true
            else
                DropLegacyPage(key, entry)
            end
            if EUI_NS.InvalidateHeaderKey then EUI_NS.InvalidateHeaderKey(key) end
        end
    end
    return hit
end

-- Page passes in progress (cacheKey -> true), and the forced refreshes that
-- reached a page while it was being built (cacheKey -> true): each of those
-- runs once, after the build in progress.
local _passing, _passAgain = {}, {}

-- One page pass: the page is built anew (build-and-drop) or its kept wrapper is
-- dressed again (page reuse), then its cache entry is recorded. refresh: the
-- RefreshPage slow path (the old page goes first, the scroll range is held
-- during the build); else the SelectPage cold path. buildPage and the header
-- getter run under xpcall: an error reaches the error handler and the page is
-- built again on its next visit (a reuse entry stays stale; a failed
-- build-and-drop page records no entry, as before).
local function PagePassBody(cacheKey, pageName, config, refresh)
    local entry = _pageCache[cacheKey]
    local reuse
    if entry then reuse = entry.reuse else reuse = ReuseFor(activeModule) end
    -- stale until this pass completes: a pass that stops half way is built again
    if reuse and entry then entry.stale = true end
    local wrapper
    if reuse then
        RecycleAllSearchHighlights(true)
        ClearWidgetRefreshList()
        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        ResetRowCounters()
        if scrollChild then scrollChild._showRowDivider = nil end
        if EllesmereUI._copyPopup then EllesmereUI._copyPopup:Hide() end
        if EllesmereUI._copyBackdrop then EllesmereUI._copyBackdrop:Hide() end
        if refresh then
            skipScrollChildReanchor = true
            suppressScrollRangeChanged = true
        end
        -- The reset of the kept wrapper is the teardown: its visible parts get
        -- OnHide with their old scripts, what it held is parked or buried.
        wrapper = EUI_NS.PoolKept(EUI_NS.wrapperOwner, cacheKey, "Frame", scrollChild)
        wrapper:SetAllPoints(scrollChild)
    elseif refresh then
        -- Invalidate the current page's cache entry and destroy ONLY its wrapper. CRITICAL: do NOT
        -- call ClearContent() here -- other cached pages' wrappers are still referenced by
        -- _pageCache and are restored when the user switches back to their tab.
        if entry and entry.wrapper then
            entry.wrapper:Hide()
            entry.wrapper:SetParent(nil)
        end
        _pageCache[cacheKey] = nil
        entry = nil
        -- Clear widget refresh registry and header (safe -- these are per-page)
        ClearWidgetRefreshList()
        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        ResetRowCounters()
        if scrollChild then scrollChild._showRowDivider = nil end
        if EllesmereUI._copyPopup then EllesmereUI._copyPopup:Hide() end
        if EllesmereUI._copyBackdrop then EllesmereUI._copyBackdrop:Hide() end
        skipScrollChildReanchor = true
        suppressScrollRangeChanged = true
        -- Create a fresh wrapper for the rebuilt page
        wrapper = CreateFrame("Frame", nil, scrollChild)
        wrapper:SetAllPoints(scrollChild)
    else
        -- Cold path: clear the content header, then a wrapper frame for this page
        lastHeaderPadded = false
        ClearWidgetRefreshList()
        ResetRowCounters()
        if EllesmereUI._copyPopup then EllesmereUI._copyPopup:Hide() end
        if EllesmereUI._copyBackdrop then EllesmereUI._copyBackdrop:Hide() end
        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        wrapper = CreateFrame("Frame", nil, scrollChild)
        wrapper:SetAllPoints(scrollChild)
    end
    _activePageWrapper = wrapper

    local ok, totalH = true, 0
    if config.buildPage then
        EllesmereUI._passReadSearchFlag = nil
        -- A card or less-common section context left set by a build that errored.
        EllesmereUI._searchContext, EllesmereUI._searchNotSection = nil, nil
        EllesmereUI._searchLessCommon = nil
        EllesmereUI._buildingModule = activeModule
        EllesmereUI._buildingPage = pageName
        local h
        ok, h = xpcall(config.buildPage, EUI_NS.ReportError, pageName, wrapper, -6)
        EllesmereUI._buildingModule = nil
        EllesmereUI._buildingPage = nil
        EllesmereUI._buildingSelector = nil
        totalH = (ok and h ~= nil and tonumber(h)) or 600
        contentFrame:SetHeight(totalH + 30)
    end

    -- The content header builder for this page (if one was set); a getter that
    -- fails counts as a failed build
    local headerBuilder = nil
    if config.getHeaderBuilder then
        local okH, hb = xpcall(config.getHeaderBuilder, EUI_NS.ReportError, pageName)
        if okH then headerBuilder = hb else ok = false end
    end
    -- The suite's pages draw their header in buildPage; a plugin's is drawn here,
    -- unless its buildPage did
    if ok and headerBuilder and config._plugin and not contentHeaderFrame:IsShown() then
        EllesmereUI:SetContentHeader(headerBuilder)
    end
    local searchSensitive = EllesmereUI._passReadSearchFlag or nil
    EllesmereUI._passReadSearchFlag = nil

    if reuse then
        if not entry then
            entry = { reuse = true, refreshList = {} }
            _pageCache[cacheKey] = entry
        end
        entry.wrapper = wrapper
        entry.totalH = totalH
        entry.headerBuilder = headerBuilder
        local rl = entry.refreshList
        for i = #rl, 1, -1 do rl[i] = nil end
        for i = 1, #_widgetRefreshList do rl[i] = _widgetRefreshList[i] end
        entry.stale = (not ok) or nil
        entry._searchFiltered = nil
        entry.searchSensitive = searchSensitive
    elseif ok then
        -- Cache this page's refresh list
        local cachedRefreshList = {}
        for i = 1, #_widgetRefreshList do
            cachedRefreshList[i] = _widgetRefreshList[i]
        end
        _pageCache[cacheKey] = {
            wrapper = wrapper,
            totalH = totalH,
            headerBuilder = headerBuilder,
            refreshList = cachedRefreshList,
            searchSensitive = searchSensitive,
        }
    end
    EllesmereUI._pageBuildSerial = (EllesmereUI._pageBuildSerial or 0) + 1
    if reuse and EUI_NS.PoolDevEndPass then EUI_NS.PoolDevEndPass(wrapper, cacheKey) end
end

-- rerun: this pass runs a forced refresh that reached the page during its
-- previous pass. Whatever fails inside, no pass state outlives the pass.
local function RunPagePass(cacheKey, pageName, config, refresh, rerun)
    -- Relaxed Animations: a page fold still gliding lands first (on its own page,
    -- this pass is the rebuild its end would run).
    if M then PageFoldLand(cacheKey) end
    if _passing[cacheKey] then
        _passAgain[cacheKey] = true
        return
    end
    _passing[cacheKey] = true
    xpcall(PagePassBody, EUI_NS.ReportError, cacheKey, pageName, config, refresh)
    EllesmereUI._buildingModule = nil
    EllesmereUI._buildingPage = nil
    EllesmereUI._buildingSelector = nil
    EllesmereUI._passReadSearchFlag = nil
    if refresh then
        skipScrollChildReanchor = false
        suppressScrollRangeChanged = false
    end
    _passing[cacheKey] = nil
    if _passAgain[cacheKey] then
        _passAgain[cacheKey] = nil
        if not rerun then
            RunPagePass(cacheKey, pageName, config, true, true)
        elseif EllesmereUI.IsDevModeActive and EllesmereUI.IsDevModeActive() then
            -- a build that asks for its own rebuild on every pass: one rerun only
            EllesmereUI.PrintError(cacheKey .. " asked for its own rebuild again while rebuilding; dropped")
        end
    end
end

-------------------------------------------------------------------------------
--  Relaxed Animations: the page fold. A "Show Less Common" link's click
--  (EllesmereUIOptions/EllesmereUI_Widgets_RowAddons.lua) still rebuilds the
--  page, and the rebuilt page is the final state; while the feature is on the
--  change between the two builds plays as a fold. The section's rows (the
--  band, from y0 where they start to y1 where the link ends them, both offsets
--  from the page's top) unroll from the link's place while everything below
--  glides down along their edge, or roll up while everything below glides up,
--  the rebuild running at the end. Presentation only, on whole physical
--  pixels: the band's own parts of the page hang under a clip frame whose
--  height the engine glides (M.Fold, snapped), the parts below the band hang
--  from a frame on that clip's bottom edge, and the scroll range follows. The
--  end puts every part back on the page with the parent, frame level and
--  anchors its build gave it and the page's scroll height as that build set
--  it, then, closing, runs the rebuild. A page pass, a page or module switch,
--  the inline search, the window's hide, a second click and turning the
--  feature off land it at once (PageFoldLand). A page whose parts would not
--  glide cleanly (one placed from the page's middle or bottom, anchored across
--  a band edge or reaching past one, or a protected one) keeps the instant
--  rebuild.
--  Nothing here is built or runs while the feature is off; the two frames and
--  the fold's record lists are built at the first fold and kept (the page's
--  children and regions are read afresh at each fold click).
-------------------------------------------------------------------------------
do
    local F                -- the fold: its record and reused lists
    local clipF, hangF     -- the band's clip frame; the frame the parts below hang from
    local math_floor, math_pi = math.floor, math.pi

    local function IsTop(p) return p == "TOPLEFT" or p == "TOP" or p == "TOPRIGHT" end

    -- The part of the page (a child or region of it) that holds obj, or nil.
    local function PartOf(obj, page)
        for _ = 1, 24 do
            if obj == nil or obj == page then return nil end
            local p = obj:GetParent()
            if p == page then return obj end
            obj = p
        end
    end

    -- Where obj's top sits: 1 above the band, 2 in it, 3 below it; nil when it
    -- has no place. pageTop: the page's top; t0, t1: the band's edges, as
    -- offsets from it.
    local function ZoneOf(obj, pageTop, t0, t1)
        local top = obj:GetTop()
        if type(top) ~= "number" then return nil end
        top = top - pageTop
        if top > t0 then return 1 elseif top > t1 then return 2 end
        return 3
    end

    -- Sorts the shown parts list[1..n] into the band (each under the clip for
    -- the glide) and the parts below it (each point of theirs noted in order;
    -- the ones on the page hang from hangF for the glide). False when a part
    -- would not glide cleanly, or is protected (never moved by us).
    local function Sort(f, page, list, n, pageTop, s0, s1, px)
        local t0, t1 = s0 + 0.25, s1 + 0.25
        for i = 1, n do
            local part = list[i]
            if part:IsShown() then
                local z = ZoneOf(part, pageTop, t0, t1)
                if z and z > 1 and part.IsProtected and part:IsProtected() then return false end
                if z then
                    local bottom = part:GetBottom()
                    if type(bottom) ~= "number" then return false end
                    bottom = bottom - pageTop
                    -- reaching past the band's top or bottom edge
                    if (z == 1 and bottom < s0 - px) or (z == 2 and bottom < s1 - px) then return false end
                    local np = part:GetNumPoints() or 0
                    local onPage = false
                    for p = 1, np do
                        local _, rel, rpt = part:GetPoint(p)
                        if rel == page then
                            -- placed from the page's middle or bottom, which the glide moves
                            if not IsTop(rpt) then return false end
                            onPage = true
                        else
                            local other = PartOf(rel, page)
                            if other then
                                -- anchored to a part on the other side of a band edge
                                if other ~= part and ZoneOf(other, pageTop, t0, t1) ~= z then return false end
                            elseif z == 3 then
                                -- below the band but placed from outside the page: it would not move
                                return false
                            end
                        end
                    end
                    if z == 2 then
                        local k = f.nb + 1
                        f.nb = k
                        f.bObj[k] = part
                        f.bLvl[k] = part.GetFrameLevel and part:GetFrameLevel() or false
                    elseif z == 3 and onPage then
                        for p = 1, np do
                            local pt, rel, rpt, x, y = part:GetPoint(p)
                            local k = f.nl + 1
                            f.nl = k
                            f.lObj[k], f.lPt[k], f.lRel[k], f.lRP[k], f.lX[k], f.lY[k] = part, pt, rel, rpt, x, y
                        end
                    end
                end
            end
        end
        return true
    end

    local function Clear(f)
        for k = 1, f.nb do f.bObj[k] = nil end
        for k = 1, f.nl do f.lObj[k], f.lRel[k] = nil, nil end
        f.nb, f.nl = 0, 0
    end

    -- The parts below the band: every point in its order again, the ones on the
    -- page placed on onto (hangF for the glide, the page at its end).
    local function PlaceBelow(f, onto)
        local page, lObj = f.page, f.lObj
        for k = 1, f.nl do
            local part = lObj[k]
            if part ~= lObj[k - 1] then part:ClearAllPoints() end
            local rel = f.lRel[k]
            if rel == page then rel = onto end
            part:SetPoint(f.lPt[k], rel, f.lRP[k], f.lX[k], f.lY[k])
        end
    end

    -- The band's parts under parent (the clip for the glide, the page at its
    -- end), each at the frame level its build gave it.
    local function ParentBand(f, parent)
        for k = 1, f.nb do
            local part = f.bObj[k]
            part:SetParent(parent)
            local lv = f.bLvl[k]
            if lv and part:GetFrameLevel() ~= lv then part:SetFrameLevel(lv) end
        end
    end

    -- The glide's end (the engine's fold done: its natural end, M.Settle and
    -- turning the feature off): every part back on the page and the page's
    -- scroll height as its build set them; closing, then the page's rebuild,
    -- or, the page being or already left, its rebuild at its next visit.
    local function FoldDone()
        local f = F
        if not (f and f.active) then return end
        f.active = false
        local page = f.page
        PlaceBelow(f, page)
        ParentBand(f, page)
        Clear(f)
        clipF:Hide()
        hangF:Hide()
        local m = M
        if m then
            if f.la then m.Settle(f.la) end
            if f.ra then m.Settle(f.ra) end
        end
        f.page, f.la, f.ra = nil, nil, nil
        scrollChild:SetHeight(f.pageH)
        if not (f.opening or f.noRebuild) then
            local key = f.key
            if not f.leaving and page == _activePageWrapper and activeModule and activePage
                and key == activeModule .. "::" .. activePage then
                f.rebuilt = true
                EllesmereUI:RefreshPage(true)
            else
                local e = _pageCache[key]
                if e then
                    if e.reuse then e.stale = true else DropLegacyPage(key, e) end
                end
            end
        end
    end

    -- The scroll range follows the glide: the page's height less the band, plus the clip's.
    local function ClipSized(_, _, h)
        local f = F
        if f and f.active and type(h) == "number" then scrollChild:SetHeight(f.baseH + h) end
    end

    -- An arrow of the link turns half a turn (sign: which way) with the fold.
    -- Opening, the rebuilt link's up arrow starts half turned, as the down arrow
    -- it replaces; closing, the up arrow turns down.
    local function TurnArrow(m, tex, opening, sign)
        local a = math_pi * sign
        if opening then
            if m.Turn(tex, a, 0) then tex:SetRotation(a) end
        elseif not m.Turn(tex, 0, a) then
            tex:SetRotation(a)
        end
    end

    -- Lands a fold still gliding (its last height, then FoldDone). passKey: the
    -- page a pass is about to build; on the fold's own page that pass is the
    -- rebuild a closing fold's end would run. leaving: the page is being left
    -- (a page or module switch), so a closing fold's page is rebuilt at its
    -- next visit instead of now. Returns whether one glided and whether its end
    -- rebuilt the page.
    PageFoldLand = function(passKey, leaving)
        local f = F
        if not (f and f.active) then return false, false end
        if passKey ~= nil and passKey == f.key then f.noRebuild = true end
        if leaving then f.leaving = true end
        local m = M
        if m then m.Settle(clipF) end
        if f.active then FoldDone() end
        return true, f.rebuilt
    end
    EllesmereUI._PageFoldLand = function() return PageFoldLand() end

    -- Plays the fold of the active page's band from y0 to y1. opening: the page
    -- was just rebuilt with the band shown (it unrolls); else the page shows the
    -- band now (it rolls up, then the rebuild runs). la, ra: the link's two
    -- arrow textures, which turn with it (one image serves both ways: the up
    -- arrow is the down arrow half turned). True when it plays; false changes
    -- nothing (the caller rebuilds as it always has).
    function EllesmereUI._PageFold(page, y0, y1, opening, la, ra)
        local m = M
        if not (m and page and page == _activePageWrapper and scrollChild and activeModule and activePage) then return false end
        if EllesmereUI._panelCollapsed or not page:IsVisible() then return false end
        if type(y0) ~= "number" or type(y1) ~= "number" or (F and F.active) then return false end
        local key = activeModule .. "::" .. activePage
        if _passing[key] then return false end
        -- One physical pixel in the page's units (the grid of PP.SnapForES and
        -- of the engine's snapped fold).
        local perfect, es = PP.perfect, page:GetEffectiveScale()
        if not (type(perfect) == "number" and perfect > 0 and type(es) == "number" and es > 0) then return false end
        local px = perfect / es
        local hs = math_floor((y0 - y1) / px + 0.5) * px
        local pageTop = page:GetTop()
        if hs < 2 * px or type(pageTop) ~= "number" then return false end
        if not F then
            F = { nb = 0, nl = 0, bObj = {}, bLvl = {}, lObj = {}, lPt = {}, lRel = {}, lRP = {}, lX = {}, lY = {} }
            clipF = CreateFrame("Frame", nil, scrollChild)
            clipF:Hide()
            clipF:SetClipsChildren(true)
            clipF:SetScript("OnSizeChanged", ClipSized)
            hangF = CreateFrame("Frame", nil, scrollChild)
            hangF:SetHeight(1)
        end
        local f = F
        -- The band's edges on the grid its rows were placed on (PanelPP.Point).
        local s0, s1 = PanelPP.Scale(y0), PanelPP.Scale(y1)
        local kids, regs = { page:GetChildren() }, { page:GetRegions() }
        if not (Sort(f, page, kids, #kids, pageTop, s0, s1, px) and Sort(f, page, regs, #regs, pageTop, s0, s1, px))
            or f.nb == 0 then
            Clear(f)
            return false
        end
        f.page, f.key, f.opening, f.la, f.ra = page, key, opening and true or false, la, ra
        f.rebuilt, f.noRebuild, f.leaving = false, false, false
        -- The page's scroll height as its build set it, and that less the band.
        local curH = scrollChild:GetHeight()
        f.pageH, f.baseH = curH, curH - (hs + px)
        -- From one pixel to the band and that pixel (opening), or back.
        local fromH, toH = px, hs + px
        if not opening then fromH, toH = toH, fromH end
        -- The clip from the band's top, as wide as the page; the parts below
        -- hang from its bottom edge, so they sit the band's height less the
        -- clip's above their place (whole pixels, as the clip's height is).
        clipF:ClearAllPoints()
        clipF:SetPoint("TOPLEFT", page, "TOPLEFT", 0, s0)
        clipF:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, s0)
        clipF:SetFrameLevel(page:GetFrameLevel())
        hangF:ClearAllPoints()
        hangF:SetPoint("TOPLEFT", clipF, "BOTTOMLEFT", 0, hs + px - s0)
        hangF:SetPoint("TOPRIGHT", clipF, "BOTTOMRIGHT", 0, hs + px - s0)
        -- (a page switch hides the scroll child's children, these two among them)
        hangF:Show()
        clipF:Show()
        f.active = true
        if not m.Fold(clipF, fromH, toH, FoldDone, true) then
            f.active = false
            clipF:Hide()
            Clear(f)
            f.page, f.la, f.ra = nil, nil, nil
            return false
        end
        ParentBand(f, clipF)
        PlaceBelow(f, hangF)
        scrollChild:SetHeight(f.baseH + fromH)
        -- The link's arrows turn with it, the two the opposite ways.
        if la then TurnArrow(m, la, opening, 1) end
        if ra then TurnArrow(m, ra, opening, -1) end
        return true
    end
end

-- A root a module renders itself after the page built (manager pages, General's
-- panes): wrapped in _BeginRootRender(key) / _EndRootRender(key), the refresh
-- callbacks the previous render of that root registered leave the live list
-- before the new render records its own (no stale refreshers on dressed-again
-- widgets, no growing list).
do
    local renders, drop = {}, {}
    function EllesmereUI._BeginRootRender(key)
        if key == nil then return end
        local rec = renders[key]
        if not rec then
            rec = { fns = {} }
            renders[key] = rec
        end
        local fns = rec.fns
        if #fns > 0 then
            for i = 1, #fns do
                drop[fns[i]] = true
                fns[i] = nil
            end
            local list, n = _widgetRefreshList, 0
            for i = 1, #list do
                local fn = list[i]
                if not drop[fn] then
                    n = n + 1
                    list[n] = fn
                end
            end
            for i = #list, n + 1, -1 do list[i] = nil end
            wipe(drop)
        end
        rec.mark = #_widgetRefreshList
    end
    function EllesmereUI._EndRootRender(key)
        local rec = key ~= nil and renders[key]
        if not (rec and rec.mark) then return end
        local fns, list = rec.fns, _widgetRefreshList
        for i = rec.mark + 1, #list do fns[#fns + 1] = list[i] end
        rec.mark = nil
    end
end

-- The tab switch's re-snap roots: the page shown and its content header (weak:
-- a scratch set never keeps a dropped page alive).
local tabResnapRoots = setmetatable({}, { __mode = "k" })

function EllesmereUI:SelectPage(pageName)
    -- Excluded pages (CDM Bar Glows / Tracking Bars) lock during an override editing
    -- session: their systems keep their own per-spec storage, outside the capture.
    if EllesmereUI.SpecOverrides_EditSessionActive
       and EllesmereUI.SpecOverrides_EditSessionActive()
       and EllesmereUI.SpecOverrides_PageExcluded
       and EllesmereUI.SpecOverrides_PageExcluded(activeModule, pageName) then
        return
    end
    if activeModule and pageName ~= activePage and EUI_NS.CompareBlocks(activeModule, pageName) then return end
    if not activeModule or not modules[activeModule] then return end
    -- A standalone build lists only the shared pages that apply to its module:
    -- a link to another one stays on the page SelectModule opened.
    if IS_STANDALONE and modules[activeModule]._ownPages then
        local listed = false
        for _, p in ipairs(modules[activeModule].pages) do
            if p == pageName then listed = true; break end
        end
        if not listed then return end
    end
    -- Already open, but picked: from now on it is the module's page, also where an
    -- override session opened it in place of a locked one.
    if pageName == activePage then
        _lastPagePerModule[activeModule] = pageName
        return
    end

    -- A link tab (config.pageLinks[pageName] = { module =, page = }) opens another
    -- module's page instead of one of its own. Nothing here changes, so coming
    -- back lands on the page that was open.
    local links = modules[activeModule].pageLinks
    local link = links and links[pageName]
    if link then
        if modules[link.module] then
            -- SelectModule opens a module on its last page: make that the target,
            -- so the module's previous page is never built on the way.
            -- SelectModule refuses a module locked by an override editing session:
            -- the click then does nothing, and that module keeps its last page.
            local lastPage = _lastPagePerModule[link.module]
            _lastPagePerModule[link.module] = link.page
            self:SelectModule(link.module)
            if activeModule ~= link.module then
                _lastPagePerModule[link.module] = lastPage
            elseif activePage ~= link.page then
                self:SelectPage(link.page)
            end
        end
        return
    end

    -- "Unlock Mode" is a fake nav item -- fire unlock mode without changing page state.
    -- Capture the current module + page so DoClose can restore them exactly.
    if pageName == "Unlock Mode" then
        if EllesmereUI._openUnlockMode then
            EllesmereUI._unlockReturnModule = activeModule
            EllesmereUI._unlockReturnPage   = activePage
            C_Timer.After(0, EllesmereUI._openUnlockMode)
        end
        return
    end

    -- "Disable Addons" is a fake nav item -- close EUI and open the Blizzard addon list.
    if pageName == "Disable Addons" then
        if EllesmereUI._mainFrame then EllesmereUI._mainFrame:Hide() end
        C_Timer.After(0, function()
            if not AddonList then
                C_AddOns.LoadAddOn("Blizzard_AddonList")
            end
            if AddonList then ShowUIPanel(AddonList) end
        end)
        return
    end

    -- Relaxed Animations: a page fold still gliding lands before the page is left.
    if M then PageFoldLand(nil, true) end

    -- Restore the page's inline-search filter and clear the box BEFORE switching activePage:
    -- SetText("") fires ApplyInlineSearch("") via OnTextChanged, which keys off activePage, so it
    -- must still point at the filtered page or it stays stuck in its filtered layout (looks "searched" with an empty box) until re-search.
    -- _selectingPage: the page being left is only marked for a rebuild, never rebuilt now.
    if tabBar and tabBar._searchBox and tabBar._searchBox:GetText() ~= "" then
        EllesmereUI._selectingPage = true
        tabBar._searchBox:SetText("")
        EllesmereUI._selectingPage = nil
    end

    -- Save current page's refresh list before switching
    if activePage then
        local oldKey = activeModule .. "::" .. activePage
        if _pageCache[oldKey] then
            local rl = _pageCache[oldKey].refreshList
            if not rl then rl = {}; _pageCache[oldKey].refreshList = rl end
            -- Wipe and repopulate in-place
            for i = #rl, 1, -1 do rl[i] = nil end
            for i = 1, #_widgetRefreshList do
                rl[i] = _widgetRefreshList[i]
            end
        end
        -- Save current content header to cache before leaving this page
        EllesmereUI:SaveContentHeaderToCache(oldKey)
    end

    activePage = pageName
    _lastPagePerModule[activeModule] = pageName
    UpdateTabHighlight(pageName)
    -- A module with a line per tab (config.pageDescriptions[page]: an English
    -- key, or a function returning the text already translated) shows the open
    -- tab's under its title, its own description where a tab has none.
    do
        local cfg = modules[activeModule]
        local pd = cfg.pageDescriptions
        if pd then
            local d = pd[pageName]
            if type(d) == "function" then d = d() end
            headerFrame._desc:SetText(EllesmereUI.L(d or cfg.description or ""))
        end
    end
    -- A page that draws its own layout over the scroll frame (a manager page,
    -- config.noSearchPages) has nothing the inline search can filter: the box
    -- shows disabled there.
    if tabBar and tabBar._setSearchDisabled then
        local noSearch = modules[activeModule].noSearchPages
        tabBar._setSearchDisabled(noSearch ~= nil and noSearch[pageName] == true)
    end

    local cacheKey = activeModule .. "::" .. pageName
    local cached = _pageCache[cacheKey]

    -- Reconcile the two independent caches before the fast path. The page wrapper (_pageCache)
    -- and the content-header PREVIEW (_contentHeaderCache) cache separately, but the preview's
    -- interactive hit overlays are created ONLY by buildPage. If InvalidateContentHeaderCache ran
    -- while this page's wrapper stayed cached, a header-only SetContentHeader rebuild recreates
    -- the preview with NO overlays -- visible but dead to hover/click until /reload. So a page
    -- that HAS a preview but misses its header cache discards the stale wrapper (RefreshPage teardown) and falls through to a cold rebuild; pages without a headerBuilder stay on the fast path.
    -- A page-reuse entry that is stale, or whose header root is, keeps its wrapper: the cold
    -- path dresses it again in place, page and header together.
    if cached and cached.wrapper then
        HideAllChildren(scrollChild)
        if cached.reuse and cached.stale then
            cached = nil
        elseif not EllesmereUI:RestoreContentHeaderFromCache(cacheKey) then
            if cached.headerBuilder then
                if not cached.reuse then
                    cached.wrapper:Hide()
                    cached.wrapper:SetParent(nil)
                    _pageCache[cacheKey] = nil
                end
                cached = nil
            elseif EllesmereUI.ClearContentHeader then
                EllesmereUI:ClearContentHeader()
            end
        end
    end

    if cached and cached.wrapper then
        -- Fast path (both caches in sync): show the cached wrapper, set child height
        cached.wrapper:Show()
        _activePageWrapper = cached.wrapper
        contentFrame:SetHeight(cached.totalH + 30)

        -- Restore elements hidden by a previous inline search, keyed off the page's own filtered
        -- flag and NOT the search box: clearing the box on a tab/module switch does not reliably
        -- restore the page being left, so a cached page can stay filtered while the box reads empty. The flag tracks the real state.
        if cached._searchFiltered then
            EllesmereUI:ApplyInlineSearch("")
        end

        -- Restore this page's refresh list
        ClearWidgetRefreshList()
        if cached.refreshList then
            for i = 1, #cached.refreshList do
                _widgetRefreshList[i] = cached.refreshList[i]
            end
        end

        -- Refresh all widget values in-place
        for i = 1, #_widgetRefreshList do _widgetRefreshList[i]() end

        -- Fire module-level refresh hooks (preview update, etc.)
        local config = modules[activeModule]
        if config.onPageCacheRestore then config.onPageCacheRestore(pageName) end
    else
        -- Cold path: build page for the first time (or dress its kept wrapper again)
        HideAllChildren(scrollChild)
        RunPagePass(cacheKey, pageName, modules[activeModule], false)
    end

    -- Reset scroll to top on tab switch
    if scrollFrame and scrollFrame.SetVerticalScroll then
        scrollTarget = 0
        isSmoothing = false
        if smoothFrame then smoothFrame:Hide() end
        scrollFrame:SetVerticalScroll(0)
        UpdateScrollThumb()
    end

    -- Relaxed Animations: the page shown by this switch fades in, while the
    -- window is on screen and its body is not fading in itself.
    if M and _activePageWrapper and _activePageWrapper:IsVisible() and EllesmereUI._panelBody:GetAlpha() > 0.99 then
        M.ArriveShared(_activePageWrapper, "panel")
    end

    -- Re-snap PP borders after a tab switch: cached frames re-show without
    -- CreateBorder's built-in 2-frame re-snap, so borders misalign until reopen. Wait
    -- 1 frame so the hierarchy has finished layout before recalculating effective scales.
    -- The content header goes with the page (one shown after a scale change it missed);
    -- the kept header roots of other pages wait for their own tab switch.
    C_Timer.After(0, function()
        if PP and _activePageWrapper then
            wipe(tabResnapRoots)
            tabResnapRoots[_activePageWrapper] = true
            if contentHeaderFrame then tabResnapRoots[contentHeaderFrame] = true end
            -- the active kept header root is a root of its own (its parts sit one
            -- level deeper than the walk from the header frame reaches)
            local H = EUI_NS.hdr
            for _, root in pairs(H.roots) do
                tabResnapRoots[root] = (root == H.active) or "skip"
            end
            PP.ResnapBordersUnderRoots(tabResnapRoots)
        elseif PP and PP.ResnapAllBorders then
            PP.ResnapAllBorders()
        end
    end)
end

-- Rebuild the current page content without resetting scroll position
-- Pass force=true to bypass the fast refresh path (e.g. when widget layout changes).
function EllesmereUI:RefreshPage(force)
    if not activeModule or not activePage then return end
    -- Panel hidden: a rebuild here would run buildPage with nothing on screen, firing page-open
    -- side effects (preview flags, placeholder shows) AFTER the OnHide cleanup already cleared
    -- them -- they then stick until the next open (e.g. CDM buff previews staying visible when
    -- an override edit session tears down on panel close). Defer the rebuild to the next show instead; the on-show callback below consumes the flag before module OnShow handlers run.
    -- Folded to the mini window counts as hidden: a page built under the hidden body
    -- never shows, so its OnHide teardown (page-scoped event listeners) never runs.
    -- The unfold consumes the flag (EllesmereUI._SetPanelCollapsed).
    local hidden = not (mainFrame and mainFrame:IsShown()) or EllesmereUI._panelCollapsed
    -- Fast path: if widgets registered refresh callbacks, just re-read
    -- DB values in-place.  No frame teardown, no allocations.
    if not force and #_widgetRefreshList > 0 then
        -- Nothing on the page can be seen: the re-read waits for the next show
        -- (RunDeferredRefresh), so a closed panel repaints nothing.
        if hidden then
            EllesmereUI._pendingFastRefresh = true
            return
        end
        for i = 1, #_widgetRefreshList do _widgetRefreshList[i]() end
        return
    end
    if hidden then
        EllesmereUI._pendingForceRefresh = true
        return
    end
    -- A forced refresh reaching the page while it is being built runs once,
    -- right after that build (a nested build would leave the half-built page
    -- orphaned on screen).
    local cacheKey = activeModule .. "::" .. activePage
    if _passing[cacheKey] then
        _passAgain[cacheKey] = true
        return
    end
    -- Slow path: full teardown + rebuild (page reuse: the kept wrapper dressed again)
    local savedScroll = scrollFrame and scrollFrame:GetVerticalScroll() or 0
    local savedTarget = scrollTarget

    RunPagePass(cacheKey, activePage, modules[activeModule], true)

    isSmoothing = false
    if smoothFrame then smoothFrame:Hide() end
    if scrollFrame then
        -- The range is stale right after the height change; recompute it so a
        -- shrunken page (card collapsed) clamps instead of keeping the old offset.
        scrollFrame:UpdateScrollChildRect()
        local maxScroll = EllesmereUI.SafeScrollRange(scrollFrame)
        local restored = math.min(savedScroll, maxScroll)
        scrollTarget = math.min(savedTarget, maxScroll)
        scrollFrame:SetVerticalScroll(restored)
        UpdateScrollThumb()
    end
    -- The rebuilt wrapper is unfiltered while the search box still holds its text (a
    -- section-gate toggle clicked under a live search): re-apply the query so the page
    -- stays filtered. Highlights are skipped, like the box's own immediate pass.
    local sbox = tabBar and tabBar._searchBox
    local sq = sbox and sbox:GetText() or ""
    if sq ~= "" then
        EllesmereUI:ApplyInlineSearch(sq, true)
        -- The filter pass scrolls to the top (its keystroke behaviour); put the user
        -- back where the click happened, clamped to the filtered range.
        if scrollFrame then
            local maxFiltered = EllesmereUI.SafeScrollRange(scrollFrame)
            local back = math.min(savedScroll, maxFiltered)
            scrollTarget = back
            scrollFrame:SetVerticalScroll(back)
            UpdateScrollThumb()
        end
    end
end

-- Consume a rebuild or re-read that was requested while the panel was hidden (see the
-- deferral inside RefreshPage). Registered here, before any module files load, so it runs
-- ahead of module OnShow callbacks -- they then observe the current page.
EllesmereUI:RegisterOnShow(RunDeferredRefresh)

-- Public: snap the settings scroll back to the top (e.g. in resource bars clicking on a
-- simple section to the Advanced page)
function EllesmereUI:ScrollToTop()
    if scrollFrame and scrollFrame.SetVerticalScroll then
        scrollTarget = 0
        isSmoothing = false
        if smoothFrame then smoothFrame:Hide() end
        scrollFrame:SetVerticalScroll(0)
        UpdateScrollThumb()
    end
end

function EllesmereUI:GetActiveModule()
    return activeModule
end

function EllesmereUI:GetModuleTitle(folderName)
    local m = folderName and modules[folderName]
    return m and m.title
end

-------------------------------------------------------------------------------
--  Module resets (Global Settings > Reset Settings, EUI_ResetSettings_Options.lua):
--  the suite's module resets, each behind the typed confirm. A module's config may set
--  resetScope ("account": settings every profile shares, "character": this
--  character's own; default: the current profile), resetDisclaimer (its own
--  scope line, for a module whose settings mix those) and resetMessage (a
--  string, or a function returning one, in place of the standard question).
--  resetGame puts the settings of the game its pages show back to the game's
--  defaults: a reset runs it first (Reset ALL too) and the confirm says so.
--  While profile sync carries the reset into other profiles, the confirm names them.
--  The reset runs as RequestReload's pre-reload work, as Reset ALL's wipe does.
-------------------------------------------------------------------------------
local RESET_SCOPE_TEXT = {
    profile   = "Only your current profile is reset; your other profiles keep their settings.",
    account   = "These settings are shared by every profile, so all of them are reset.",
    character = "Only this character's settings are reset.",
    synced    = "%1$s settings are synced, so they are also reset in: %2$s.",
    game      = "Settings of the game shown on its pages are reset too.",
}

--- What a module reset does, as RequestReload's pre-reload work: the Reset Settings
--- tab's and a module's own reset command.
function EllesmereUI._RunModuleReset(key)
    local c = modules[key]
    if not (c and c.onReset) then return end
    -- Automatic backup of what the reset clears (Profiles page).
    EllesmereUI.ProfileBackup_Take("reset", key, c.resetScope == "account" and "account" or "profile")
    if c.resetGame then c.resetGame() end
    -- The shared values only: every spec's and condition's own overrides stay.
    EllesmereUI.SpecOverrides_ResetShared(key, c.onReset)
end

--- Reset ALL: the settings of the game on every loaded module's pages.
function EllesmereUI._ResetGameSettings()
    EllesmereUI.ReleaseModuleHolds()
    for key, c in pairs(modules) do
        if c.resetGame and EUI_NS.IsSuiteKey(key) then c.resetGame() end
    end
end

local function ConfirmModuleReset(key, name)
    local config = modules[key]
    if not (config and config.onReset) then return end
    local title = EllesmereUI.Lf("Reset %1$s", name)
    local msg = config.resetMessage
    if type(msg) == "function" then msg = msg() end
    local scopeText = config.resetDisclaimer or RESET_SCOPE_TEXT[config.resetScope] or RESET_SCOPE_TEXT.profile
    local disclaimer = EllesmereUI.L(scopeText)
    local nav = EUI_NS.navInfo[key]
    local synced = EUI_NS.SyncPushTargets(nav and nav.syncFolder or key)
    if #synced > 0 then
        local names = table.concat(synced, ", ", 1, #synced > 4 and 3 or #synced)
        if #synced > 4 then names = EllesmereUI.Lf("%1$s and %2$d more", names, #synced - 3) end
        local what = nav and nav.syncDisplay and EllesmereUI.L(nav.syncDisplay) or name
        local line = EllesmereUI.Lf(RESET_SCOPE_TEXT.synced, what, names)
        -- The profile line says no other profile is reset: this one takes its place.
        disclaimer = scopeText == RESET_SCOPE_TEXT.profile and line or disclaimer .. "\n\n" .. line
    end
    if config.resetGame then disclaimer = disclaimer .. "\n\n" .. EllesmereUI.L(RESET_SCOPE_TEXT.game) end
    EllesmereUI:ShowConfirmPopup({
        title         = title,
        message       = msg or EllesmereUI.Lf("Are you sure you want to reset all %1$s settings to their defaults? This will reload your UI.", name),
        disclaimer    = disclaimer,
        typeToConfirm = "Confirm",
        confirmText   = "Reset & Reload",
        cancelText    = "Cancel",
        onConfirm     = function()
            EllesmereUI.RequestReload(title, EllesmereUI.L("Reload to finish the reset."), function()
                EllesmereUI._RunModuleReset(key)
            end)
        end,
    })
end

-- The module resets Global Settings' Reset Settings tab lists: every loaded suite
-- module with a reset, Global Settings and Appearance first (label "General"),
-- then each sidebar group in its order, a group with none left out. Plugin and
-- other addons' pages keep the footer Reset instead. Each group: label (the
-- group's English label) and entries { key, name (translated), scope
-- ("profile", "account" or "character"), mixed (the module has its own scope
-- line: settings of more than one kind; false under the "account" scope, whose
-- card keeps saying that every profile is touched) }. A new list per call.
function EllesmereUI._ModuleResetGroups()
    local out = {}
    local function Group(label, keys)
        local entries = {}
        for _, key in ipairs(keys) do
            local config = modules[key]
            if config and config.onReset and EUI_NS.IsSuiteKey(key) then
                local nav = EUI_NS.navInfo[key]
                entries[#entries + 1] = {
                    key   = key,
                    name  = EllesmereUI.L((nav and nav.display) or config.title or key),
                    scope = config.resetScope or "profile",
                    mixed = config.resetDisclaimer ~= nil and config.resetScope ~= "account",
                }
            end
        end
        if #entries > 0 then out[#out + 1] = { label = label, entries = entries } end
    end
    Group("General", { EllesmereUI.GLOBAL_KEY, EllesmereUI.APPEARANCE_KEY })
    for _, group in ipairs(EUI_NS.coreGroups) do Group(group.label, group.members) end
    return out
end

-- One of them: its typed confirm, then the reset and a reload (name as listed).
EllesmereUI._ConfirmModuleReset = ConfirmModuleReset

-- A sidebar module that became a tab of another module: its old key opens the
-- tab (a link, a return target or another addon's call naming the old key).
local MOVED_MODULES = {
    _EUILegends = { EllesmereUI.GLOBAL_KEY, "EUI Legends" },
    EllesmereUIFriends = { "EllesmereUIBlizzardSkin", "Blizzard Window Skins" },
}

-- Global Settings page names that links and other addons' deep links still
-- use, and the Appearance tab each opens (Style, Glows, Fonts, Numbers and
-- Colors are its tabs; the Textures cards sit on its Bars and Windows tabs).
-- An entry's sections: a section starting with one of its names (a texture
-- card's module name) opens that page instead. On the private namespace: the
-- main chunk is at the 200-local cap.
EUI_NS.MOVED_PAGES = {
    [EllesmereUI.GLOBAL_KEY] = {
        Style    = { EllesmereUI.APPEARANCE_KEY, "Style" },
        Glows    = { EllesmereUI.APPEARANCE_KEY, "Glows" },
        Fonts    = { EllesmereUI.APPEARANCE_KEY, "Text" },
        Numbers  = { EllesmereUI.APPEARANCE_KEY, "Text" },
        Colors   = { EllesmereUI.APPEARANCE_KEY, "Colors" },
        Textures = { EllesmereUI.APPEARANCE_KEY, "Bars", sections = { Chat = "Windows", Minimap = "Windows" } },
    },
}

-- The module and page an old pair lives at now (section: the link's section,
-- for an entry that splits by it); any other pair comes back as given. The
-- options pages' NavigateToElementSettings wrappers call it first.
function EllesmereUI._ResolveMovedPage(module, page, section)
    local moved = module and page and EUI_NS.MOVED_PAGES[module]
    local to = moved and moved[page]
    if not to then return module, page end
    if to.sections and type(section) == "string" then
        for name, p in pairs(to.sections) do
            local loc = EllesmereUI.L(name)
            if section == name or section:sub(1, #name + 1) == name .. " "
               or section == loc or section:sub(1, #loc + 1) == loc .. " " then
                return to[1], p
            end
        end
    end
    return to[1], to[2]
end

function EllesmereUI:SelectModule(folderName)
    if not modules[folderName] then
        local moved = MOVED_MODULES[folderName]
        if moved then self:_SelectModulePage(moved[1], moved[2]) end
        return
    end
    -- The panel is not always built when we get here: on the session's first
    -- open the first-open split (see _SplitFirstOpen) makes Show()/Toggle()
    -- return BEFORE CreateMainFrame, so a caller that opens the panel and
    -- selects a module in the same execution arrives with headerFrame nil.
    -- Bail before activeModule is written -- a half-applied selection also
    -- suppresses CreateMainFrame's default-module pick, leaving a blank panel.
    if not headerFrame then return end
    if folderName == activeModule then return end
    -- Excluded modules are locked while an override editing session is
    -- active; blocking at the choke point covers every navigation path
    -- (sidebar, list rows, links), not just the grayed buttons.
    if EllesmereUI.SpecOverrides_EditSessionActive
       and EllesmereUI.SpecOverrides_EditSessionActive()
       and EllesmereUI.SpecOverrides_ModuleExcluded
       and EllesmereUI.SpecOverrides_ModuleExcluded(folderName) then
        return
    end
    if EUI_NS.CompareBlocks(folderName) then return end

    -- Appearance opened (any path): its sidebar NEW badge is gone for good.
    if folderName == EllesmereUI.APPEARANCE_KEY and EllesmereUIDB and not EllesmereUIDB.appearanceNewSeen then
        EllesmereUIDB.appearanceNewSeen = true
        EllesmereUI._UpdateAppearanceNew()
    end

    -- Relaxed Animations: a page fold still gliding lands before the module is left.
    if M then PageFoldLand(nil, true) end

    -- Re-sync pixel perfect mult on every addon switch
    if EllesmereUI.PanelPP then EllesmereUI.PanelPP.UpdateMult() end

    -- Save current page's content header under the CORRECT old key
    -- before we overwrite activeModule.
    if activePage and activeModule then
        local oldKey = activeModule .. "::" .. activePage
        if _pageCache[oldKey] then
            local rl = _pageCache[oldKey].refreshList
            if not rl then rl = {}; _pageCache[oldKey].refreshList = rl end
            for i = #rl, 1, -1 do rl[i] = nil end
            for i = 1, #_widgetRefreshList do
                rl[i] = _widgetRefreshList[i]
            end
        end
        EllesmereUI:SaveContentHeaderToCache(oldKey)
    end

    -- Notify the module being left (mirrors onReset). No-op if unset.
    if activeModule and modules[activeModule] and modules[activeModule].onModuleLeave then
        modules[activeModule].onModuleLeave()
    end

    -- Restore the old module page's inline-search filter and clear the search box BEFORE
    -- switching modules, while activeModule/activePage still point to the filtered page.
    -- SetText("") fires ApplyInlineSearch("") via OnTextChanged; doing this after the switch would target the new module and leave the old page stuck in its filtered layout.
    if tabBar and tabBar._searchBox and tabBar._searchBox:GetText() ~= "" then
        EllesmereUI._selectingPage = true
        tabBar._searchBox:SetText("")
        EllesmereUI._selectingPage = nil
    end

    activeModule = folderName
    local config = modules[folderName]
    EUI_NS.RevealSidebarRow(folderName)
    UpdateSidebarHighlight(folderName)
    headerFrame._title:SetText(EllesmereUI.L(config.title or folderName))
    local rb = footerFrame and footerFrame._resetBtn
    if rb and rb._label then
        local navEntry = EUI_NS.navInfo[folderName]
        local displayName = (navEntry and navEntry.display) or config.title or folderName
        rb._label:SetText(EllesmereUI.Lf("Reset %1$s", EllesmereUI.L(displayName)))
        rb._label:SetWidth(rb:GetWidth() * 0.85)
        rb._label:SetWordWrap(false)
        rb._label:SetMaxLines(1)
    end
    if EllesmereUI._UpdateResetButtonVisible then
        EllesmereUI._UpdateResetButtonVisible(config.onReset ~= nil and not EUI_NS.IsSuiteKey(folderName))
    end
    headerFrame._desc:SetText(EllesmereUI.L(config.description or ""))
    BuildTabs(config.pages, config.disabledPages, config.disabledPageTooltips)
    -- Toolbar whitelists: the overrides icon and the inline search operate on suite data only
    -- (override capture, search index), so they render solely for whitelisted pages -- overrides:
    -- core modules; search: core modules + Global Settings + Appearance. Foreign/companion pages get neither. (BuildTabs unconditionally shows the search frame; gate it here.)
    if tabBar then
        local core = config._euiCore == true
        if tabBar._searchFrame then
            tabBar._searchFrame:SetShown(core or folderName == EllesmereUI.GLOBAL_KEY
                or folderName == EllesmereUI.APPEARANCE_KEY)
        end
        if tabBar._specOvBtn then
            tabBar._specOvBtn:SetShown(core and EllesmereUI._Offers("glyph"))
        end
    end
    local savedPage = _lastPagePerModule[folderName]
    local targetPage = EllesmereUI.ModuleOpenPage(folderName)
    -- SelectPage refuses a page locked for an override editing session, which would
    -- leave the previous module's page showing: open the first page that is not locked.
    -- It only stands in for the session: the module keeps its own last page.
    local standIn = false
    if targetPage and EllesmereUI.SpecOverrides_EditSessionActive
       and EllesmereUI.SpecOverrides_EditSessionActive()
       and EllesmereUI.SpecOverrides_PageExcluded
       and EllesmereUI.SpecOverrides_PageExcluded(folderName, targetPage) then
        targetPage = nil
        standIn = true
        for _, p in ipairs(config.pages) do
            if not EllesmereUI.SpecOverrides_PageExcluded(folderName, p) then targetPage = p; break end
        end
    end
    -- Clear activePage so SelectPage doesn't bail when the target page
    -- has the same name as the previous module's page (e.g. both have "General").
    activePage = nil
    if targetPage then
        self:SelectPage(targetPage)
        if standIn then _lastPagePerModule[folderName] = savedPage end
    else
        activePage = nil
        ClearContent()
    end
end

-------------------------------------------------------------------------------
--  Show / Hide / Toggle
-------------------------------------------------------------------------------
local function RefreshSidebarStates()
    -- Refresh global settings button state (unchanged -- still a dedicated
    -- always-visible row above the grouped scroll area).
    local globalBtn = sidebarButtons["_EUIGlobal"]
    if globalBtn then
        if "_EUIGlobal" == activeModule then
            globalBtn._label:SetTextColor(NAV_SELECTED_TEXT.r, NAV_SELECTED_TEXT.g, NAV_SELECTED_TEXT.b, NAV_SELECTED_TEXT.a)
            globalBtn._icon:SetTexture(globalBtn._iconOff)
            globalBtn._icon:SetDesaturated(false)
            globalBtn._icon:SetAlpha(NAV_SELECTED_ICON_A)
            globalBtn._iconGlow:Show()
        else
            globalBtn._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
            globalBtn._icon:SetTexture(globalBtn._iconOff)
            globalBtn._icon:SetDesaturated(false)
            globalBtn._icon:SetAlpha(NAV_ENABLED_ICON_A)
            globalBtn._iconGlow:Hide()
        end
    end

    local scrollChild = EllesmereUI._addonScrollChild
    if not scrollChild then return end

    local firstLoaded = nil
    local groupHeaders = EUI_NS.sidebarGroupButtons
    local infoByFolder = EUI_NS.navInfo

    local GROUP_H   = EllesmereUI.SIDEBAR_GROUP_ROW_H
    local CHILD_H   = EllesmereUI.SIDEBAR_CHILD_ROW_H
    local GROUP_GAP = EllesmereUI.SIDEBAR_GROUP_GAP
    -- Collapsed groups keep their header and hide their rows; the rows below close up.
    -- The gap between groups follows only a group that shows rows, so collapsed
    -- headers stack at the row pitch.
    local collapsed = EllesmereUIDB and EllesmereUIDB.sidebarCollapsed
    local y = 0
    local afterRows = false
    for _, group in ipairs(EUI_NS.navGroups) do
        if afterRows then y = y + GROUP_GAP end
        afterRows = false
        local shut = collapsed and collapsed[group.key] and true or false
        local header = groupHeaders[group.key]
        if header then
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            header:Show()
            local toggle = header._toggle
            if toggle then
                toggle:SetAtlas(shut and "ui-questtrackerbutton-secondary-expand"
                    or "ui-questtrackerbutton-secondary-collapse")
                toggle:SetDesaturated(true)
            end
            y = y + GROUP_H
        end
        for _, folder in ipairs(group.members) do
            local info = infoByFolder[folder]
            local btn = info and sidebarButtons[folder]
            if btn then
                btn:ClearAllPoints()
                if shut then
                    btn:Hide()
                else
                    btn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
                    btn:Show()
                    y = y + CHILD_H
                    afterRows = true
                end

                local loaded = info.alwaysLoaded or IsAddonLoaded(info.folder)
                local isSpecial = info.comingSoon or info.maintenance
                -- Coming-soon / maintenance rows render as disabled regardless
                -- of whether their placeholder folder happens to be loaded.
                local effectiveLoaded = loaded and not isSpecial
                btn._loaded = effectiveLoaded
                btn._notEnabled = (not loaded) and (not isSpecial)
                btn._dlIcon:Hide()

                -- Refresh sync icon state
                if btn._syncBtn and btn._syncBtn._refreshAlpha then
                    btn._syncBtn._refreshAlpha()
                end

                if effectiveLoaded and folder == activeModule then
                    btn._label:SetTextColor(NAV_SELECTED_TEXT.r, NAV_SELECTED_TEXT.g, NAV_SELECTED_TEXT.b, NAV_SELECTED_TEXT.a)
                    if btn._pwrBtn then btn._pwrBtn._tex:SetAlpha(1) end
                elseif effectiveLoaded then
                    btn._label:SetTextColor(NAV_ENABLED_TEXT.r, NAV_ENABLED_TEXT.g, NAV_ENABLED_TEXT.b, NAV_ENABLED_TEXT.a)
                    if btn._pwrBtn then btn._pwrBtn._tex:SetAlpha(1) end
                    if not firstLoaded then firstLoaded = folder end
                else
                    btn._label:SetTextColor(NAV_DISABLED_TEXT.r, NAV_DISABLED_TEXT.g, NAV_DISABLED_TEXT.b, NAV_DISABLED_TEXT.a)
                    if btn._pwrBtn then btn._pwrBtn._tex:SetAlpha(0.5) end
                    btn._indicator:Hide()
                    btn._glow:Hide()
                    btn._glowTop:Hide()
                    btn._glowBot:Hide()
                end
            end
        end
    end

    if scrollChild.SetHeight then
        scrollChild:SetHeight(math.max(CHILD_H, y))
    end

    -- Default to Global Settings if no module is active
    if not activeModule then
        activeModule = nil
        if modules["_EUIGlobal"] then
            EllesmereUI:SelectModule("_EUIGlobal")
        elseif firstLoaded and modules[firstLoaded] then
            EllesmereUI:SelectModule(firstLoaded)
        end
    end

    -- (Sidebar search no longer filters the addon rows -- the global search
    -- results popup replaced that behavior -- so there is no filter state to
    -- re-apply across refreshes anymore.)

    -- Re-assert override-session locks LAST: the recolor loop above paints by loaded
    -- state and would otherwise wash out locked rows on every module/page switch.
    if EllesmereUI.RefreshSidebarOverrideLocks then
        EllesmereUI.RefreshSidebarOverrideLocks()
    end
end

-- Collapse or expand a sidebar group (header click). The state is account-wide,
-- in EllesmereUIDB.sidebarCollapsed keyed by group key (true = collapsed).
function EUI_NS.ToggleSidebarGroup(key)
    if not EllesmereUIDB then return end
    local c = EllesmereUIDB.sidebarCollapsed
    if not c then c = {}; EllesmereUIDB.sidebarCollapsed = c end
    c[key] = (not c[key]) or nil
    RefreshSidebarStates()
end

-- Selecting a module whose group is collapsed expands that group, so the
-- selected row shows (Global Search, link tabs and slash commands select
-- modules the player cannot see).
function EUI_NS.RevealSidebarRow(folder)
    local c = EllesmereUIDB and EllesmereUIDB.sidebarCollapsed
    if not (c and next(c)) then return end
    for _, group in ipairs(EUI_NS.navGroups) do
        if c[group.key] then
            for _, member in ipairs(group.members) do
                if member == folder then
                    c[group.key] = nil
                    RefreshSidebarStates()
                    return
                end
            end
        end
    end
end

-----------------------------------------------------------------------
--  Sidebar Unlock Mode tip  (one-time, shown on first panel open)
-----------------------------------------------------------------------
local _sidebarUnlockTip
local function ShowSidebarUnlockTip()
    if EllesmereUIDB and EllesmereUIDB.sidebarUnlockTipSeen then return end
    if _sidebarUnlockTip and _sidebarUnlockTip:IsShown() then return end
    local anchor = EllesmereUI._unlockSidebarBtn
    if not anchor then return end

    if not _sidebarUnlockTip then
        local tip = EllesmereUI.BuildTipCallout(EllesmereUI._panelBody, {
            width = 320,
            text = EllesmereUI.L("Unlock Mode is where you can adjust\npositioning for all the elements of EllesmereUI"),
            onOkay = function()
                if EllesmereUIDB then EllesmereUIDB.sidebarUnlockTipSeen = true end
            end,
        })
        -- Center horizontally on the Unlock Mode label text
        local lbl = anchor._label
        if lbl then
            tip:SetPoint("TOP", lbl, "BOTTOM", 0, -12)
        else
            tip:SetPoint("TOP", anchor, "BOTTOM", 60, -12)
        end
        _sidebarUnlockTip = tip
    end

    EllesmereUI.ShowTipCallout(_sidebarUnlockTip)
end

-- FIRST-OPEN SPLIT: the session's first open pays two heavy bills --
-- EnsureLoaded (LoadAddOn parsing the whole LoD options addon + every deferred
-- init) and the full panel build -- and the per-execution watchdog meters them
-- TOGETHER when both run in one hardware-event handler (field: "script ran too
-- long" aborting mid-sidebar on the very first open). Split them: the
-- triggering execution only LOADS; afterFn (the caller re-invoking itself)
-- runs next frame with its own fresh budget. Later opens (already loaded) stay
-- fully synchronous -- returns false and the caller proceeds as before.
-- EnsureLoaded itself stays synchronous: direct callers (DataBars' block
-- settings path) use the deferred inits' results in the same execution. A
-- failed load (options addon disabled) also returns false so the caller runs
-- the exact legacy failure path; _openPending swallows re-clicks during the
-- one-frame gap so a Toggle can't double-fire.
function EllesmereUI:_SplitFirstOpen(afterFn)
    if self._deferredLoaded then return false end
    self:EnsureLoaded()
    if not self._deferredLoaded then return false end
    self._openPending = true
    C_Timer.After(0, function()
        EllesmereUI._openPending = nil
        afterFn()
    end)
    return true
end

-- The panel never opens in combat (it closes as combat starts). Callers check
-- before they ask, but an open can still land after combat began: the
-- first-open split and the Settings button run it a frame later, and a deep
-- link (NavigateToElementSettings) can come from a click on a game frame.
-- Pages built then would call widget methods that are blocked in combat.
function EllesmereUI:Show(noReread)
    if self._openPending then return end
    if InCombatLockdown() then
        EllesmereUI.PrintError("Cannot open options during combat.")
        return
    end
    if self:_SplitFirstOpen(function() EllesmereUI:Show() end) then return end
    -- Reopened on a kept page: its settings may have changed while the panel was
    -- closed (Unlock Mode), so it re-reads them, after the on-show callbacks (a
    -- module may set there what its page opens on). A forced rebuild already
    -- waiting for the show covers it. noReread: the caller replaces or rebuilds
    -- that page itself right after.
    local reread = not noReread and mainFrame and not mainFrame:IsShown()
        and not self._pendingForceRefresh
    CreateMainFrame()
    RefreshSidebarStates()
    mainFrame:Show()
    if reread then self:RefreshPage() end
    -- An open request while folded to the mini window unfolds it.
    if self._panelCollapsed then self._SetPanelCollapsed(false) end
    ShowSidebarUnlockTip()
end
function EllesmereUI:Hide()   if mainFrame then mainFrame:Hide() end end
function EllesmereUI:Toggle()
    if self._openPending then return end
    -- Closing still works in combat; opening or unfolding the mini window does
    -- not (see Show).
    if InCombatLockdown() and not (mainFrame and mainFrame:IsShown() and not self._panelCollapsed) then
        EllesmereUI.PrintError("Cannot open options during combat.")
        return
    end
    if self:_SplitFirstOpen(function() EllesmereUI:Toggle() end) then return end
    CreateMainFrame()
    if self._panelCollapsed then
        -- Folded to the mini window: the toggle asks for the options back.
        self._SetPanelCollapsed(false)
    elseif mainFrame:IsShown() then
        ClosePanel()
    else
        RefreshSidebarStates()
        mainFrame:Show()
        ShowSidebarUnlockTip()
        -- Refresh widget disabled states (e.g. width-match may have
        -- changed in unlock mode since the page was last shown).
        if self.RefreshPage then self:RefreshPage() end
    end
end
function EllesmereUI:IsShown() return mainFrame and mainFrame:IsShown() end
-- The main settings window frame. Used e.g. to scope popup click-catchers to the
-- panel instead of UIParent, so an open popup doesn't block world mouse/mouselook.
function EllesmereUI:GetMainFrame() return mainFrame end
function EllesmereUI:GetActivePage() return activePage end

-- Opens a module on one of its pages: the page becomes the module's remembered
-- one first, so SelectModule builds only that page (as a link tab does). A page
-- the module does not list opens the module as SelectModule would.
function EllesmereUI:_SelectModulePage(folder, page)
    folder, page = EllesmereUI._ResolveMovedPage(folder, page)
    local config = modules[folder]
    if not config then return end
    local Ask = EllesmereUI.CompareAskLeave
    if Ask and Ask(folder, page, function() self:_SelectModulePage(folder, page) end) then return end
    local listed = false
    if page and config.pages then
        for _, p in ipairs(config.pages) do
            if p == page then listed = true; break end
        end
    end
    if listed then _lastPagePerModule[folder] = page end
    self:SelectModule(folder)
    if listed and activeModule == folder and activePage ~= page then self:SelectPage(page) end
end

-------------------------------------------------------------------------------
--  Click to Edit Anything from the panel (the sidebar row; the mode is
--  EllesmereUI_ClickToEdit.lua). Entering closes the panel; a click on an
--  element opens it again where the player left it, and it stays usable
--  while the mode is on.
-------------------------------------------------------------------------------

-- The sidebar row: the mode on (the panel closes), or off when it is on.
function EllesmereUI._ClickToEditFromSidebar()
    EllesmereUI.ToggleClickToEdit()
end

do
    local scaleAnimFrame = CreateFrame("Frame")
    local scaleFrom, scaleTo, scaleElapsed
    local SCALE_DUR = 0.12
    local isAnimating = false
    -- Zoom origin: the pin's screen point (effective-scale-1 units) and its offset
    -- from mainFrame's bottom-left in panel units. pinX nil = no pin.
    local pinX, pinY, pinOX, pinOY
    local settleRoots = setmetatable({}, { __mode = "k" })   -- weak: a scratch set

    -- Re-anchor the panel so the pin's point lands back on its screen spot at the
    -- current scale (anchor offsets are in the panel's own units). The final call
    -- measures the same spot from the screen centre, so a centred panel stays
    -- centred through later resolution changes.
    local function HoldPin(final)
        if not pinX then return end
        local s = mainFrame:GetEffectiveScale()
        local x, y = pinX / s - pinOX, pinY / s - pinOY
        mainFrame:ClearAllPoints()
        if final then
            local k = UIParent:GetEffectiveScale() / s
            mainFrame:SetPoint("CENTER", UIParent, "CENTER",
                x + (mainFrame:GetWidth() - UIParent:GetWidth() * k) / 2,
                y + (mainFrame:GetHeight() - UIParent:GetHeight() * k) / 2)
        else
            mainFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
        end
    end

    -- Once the glide lands, every border in the panel body (the visible page, its
    -- content header, the chrome and the body's popups, shown or hidden) and the
    -- popups (rescaled just before by their _onScaleChanged hook) re-snap to whole
    -- pixels in one registry pass. Hidden cached pages are skipped: the tab switch
    -- re-snaps a page whenever it is shown. The page and header are roots of their
    -- own (their borders sit deeper than the walk reaches from the body).
    local function ResnapAfterScale()
        wipe(settleRoots)
        settleRoots[EllesmereUI._panelBody] = true
        for _, entry in pairs(_pageCache) do
            local w = entry.wrapper
            if w then settleRoots[w] = "skip" end
        end
        if _activePageWrapper then settleRoots[_activePageWrapper] = true end
        if contentHeaderFrame then settleRoots[contentHeaderFrame] = true end
        -- Kept header roots of other pages re-snap at their own tab switch; the
        -- active one is a root of its own (its parts sit one level deeper).
        local H = EUI_NS.hdr
        for _, root in pairs(H.roots) do
            settleRoots[root] = (root == H.active) or "skip"
        end
        local pops = EllesmereUI._popupFrames
        if pops then
            for i = 1, #pops do
                local root = pops[i].dimmer or pops[i].popup
                if root then settleRoots[root] = true end
            end
        end
        PP.ResnapBordersUnderRoots(settleRoots)
    end

    local function OnScaleUpdate(self, dt)
        scaleElapsed = scaleElapsed + dt
        local t = math.min(1, scaleElapsed / SCALE_DUR)
        local ease = t * (2 - t)  -- ease-out quad
        local done = t >= 1
        mainFrame:SetScale(done and scaleTo or (scaleFrom + (scaleTo - scaleFrom) * ease))
        HoldPin(done)
        if done then
            self:SetScript("OnUpdate", nil)
            isAnimating = false
            pinX = nil
            if EllesmereUI._onScaleChanged then
                for _, fn in ipairs(EllesmereUI._onScaleChanged) do fn() end
            end
            ResnapAfterScale()
        end
    end

    --- Apply a user-defined panel scale on top of the pixel-perfect base scale.
    --- @param userScale number  multiplier (1.0 = default, PANEL_SCALE_MIN-MAX)
    --- @param pin table|string|nil  what stays put on screen while the panel glides to
    ---   the new scale: a region of the panel (the header's Window Scale slider passes
    ---   its track, so it never slides out from under the cursor), "cursor" (Shift +
    ---   mouse wheel zooms about the point under the mouse), or nil for the panel's
    ---   own centre.
    function EllesmereUI:SetPanelScale(userScale, pin)
        if not mainFrame then return end
        local physW = (GetPhysicalScreenSize())
        local baseScale = GetScreenWidth() / physW
        local targetScale = baseScale * (userScale or 1.0)
        if EllesmereUIDB then EllesmereUIDB.panelScale = userScale end
        -- Recalculate PanelPP mult for the new scale
        if EllesmereUI.PanelPP then EllesmereUI.PanelPP.UpdateMult() end
        -- The pin shares the panel's scale, so its centre and the panel's edges read
        -- in the same units (the cursor is converted into them).
        pinX = nil
        local cx, cy
        if pin == "cursor" then
            local s = mainFrame:GetEffectiveScale()
            local x, y = GetCursorPosition()
            cx, cy = x / s, y / s
        else
            cx, cy = (pin or mainFrame):GetCenter()
        end
        local ml, mb = mainFrame:GetLeft(), mainFrame:GetBottom()
        local isv = issecretvalue
        if cx and cy and ml and mb and not (isv and (isv(cx) or isv(cy) or isv(ml) or isv(mb))) then
            local s = mainFrame:GetEffectiveScale()
            pinOX, pinOY = cx - ml, cy - mb
            pinX, pinY = cx * s, cy * s
        end
        -- Every change glides on from where the panel is now, so a new target
        -- mid-glide (a fast scroll) carries on smoothly instead of jumping.
        scaleFrom = mainFrame:GetScale()
        scaleTo = targetScale
        scaleElapsed = 0
        if not isAnimating then
            isAnimating = true
            scaleAnimFrame:SetScript("OnUpdate", OnScaleUpdate)
        end
    end

    --- One 5% step of the panel scale (delta > 0 grows), clamped to
    --- PANEL_SCALE_MIN-MAX and gliding about `pin` as SetPanelScale does. An off-step
    --- value (an older seed) steps to the next 5% mark. True when it changed.
    function EllesmereUI:StepPanelScale(delta, pin)
        local cur = ((EllesmereUIDB and EllesmereUIDB.panelScale) or 1) * 100
        local v
        if delta > 0 then
            v = math.floor(cur / 5 + 1e-6) * 5 + 5
        else
            v = math.ceil(cur / 5 - 1e-6) * 5 - 5
        end
        v = math.max(EllesmereUI.PANEL_SCALE_MIN * 100, math.min(EllesmereUI.PANEL_SCALE_MAX * 100, v))
        if math.abs(v - cur) < 0.01 then return false end
        self:SetPanelScale(v / 100, pin)
        return true
    end

    -- Shift + mouse wheel anywhere on the panel: one step about the cursor, then
    -- the header's Window Scale control lights up so the change can be traced
    -- (EllesmereUI._FlashWindowScale, set by that control once it is built). The
    -- panel's wheel handlers call this first; true = the wheel was used here.
    function EllesmereUI._ShiftWheelScale(delta)
        if not IsShiftKeyDown() or EllesmereUI._sliderDragging then return false end
        if EllesmereUI:StepPanelScale(delta, "cursor") and EllesmereUI._FlashWindowScale then
            EllesmereUI._FlashWindowScale()
        end
        return true
    end
end

-- Open the panel with a specific addon's tab selected
function EllesmereUI:ShowModule(folderName)
    if InCombatLockdown() then
        EllesmereUI.PrintError("Cannot open options during combat.")
        return
    end
    if self._openPending then return end
    -- First-open split (see _SplitFirstOpen): the combat check above stays in
    -- the click execution; the deferred re-invoke re-checks it harmlessly.
    if self:_SplitFirstOpen(function() EllesmereUI:ShowModule(folderName) end) then return end
    -- The kept page re-reads its values as in Show, unless another module's page
    -- replaces it (SelectModule builds or re-reads that one).
    local reread = mainFrame and not mainFrame:IsShown() and not self._pendingForceRefresh
        and (folderName == activeModule or not modules[folderName])
    CreateMainFrame()
    RefreshSidebarStates()
    mainFrame:Show()
    if reread then self:RefreshPage() end
    if self._panelCollapsed then self._SetPanelCollapsed(false) end
    ShowSidebarUnlockTip()
    if modules[folderName] or MOVED_MODULES[folderName] then
        local Ask = EllesmereUI.CompareAskLeave
        if Ask and Ask(folderName, nil, function() self:ShowModule(folderName) end) then return end
        self:SelectModule(folderName)
    end
end

-------------------------------------------------------------------------------
--  Plugin API
--  Third-party addons add their own settings pages through RegisterPlugin. A
--  plugin always gets a NEW sidebar section of its own; it can never add a row
--  to one of the suite's sections, add a tab to a suite module, or replace a
--  suite page:
--   * plugin module keys live in the "plugin:<id>:<module>" namespace, which
--     RegisterModule refuses, so they never collide with a suite key;
--   * the section and its rows go to private lists that the sidebar renders
--     only above or below the suite's block of groups (EUI_NS.RebuildNavGroups);
--   * the registry keeps its own copy of every field it uses, so editing the
--     spec table after registration has no effect;
--   * every plugin callback runs through xpcall: a plugin error is reported
--     through the error handler and never breaks the panel.
--  Plugin pages take part in the global search like suite pages: widget rows
--  are indexed on live navigation and by the search's hidden pre-build pass
--  (a module can opt out of the latter with searchPrebuild = false).
--  Developer guide: PLUGINS_API.md.
-------------------------------------------------------------------------------
EllesmereUI.PLUGIN_API_VERSION = 11

do
    local PREFIX          = EUI_NS.PLUGIN_PREFIX
    local MAX_MODULES     = 20
    local MAX_PAGES       = 20
    local MAX_ID_LEN      = 40
    local MAX_LABEL_CHARS = 32
    local MAX_TITLE_CHARS = 48
    local MAX_DESC_CHARS  = 300

    -- id -> { label, position, keys = { [moduleKey] = fullKey }, firstKey }
    local plugins = {}

    local ReportError = EUI_NS.ReportError

    local function Reject(id, msg)
        ReportError(("EllesmereUI.RegisterPlugin(%s): %s"):format(tostring(id), msg))
        return false
    end

    -- Caps s at maxChars UTF-8 characters.
    local function CapChars(s, maxChars)
        local n, cut = 0, nil
        for pos in s:gmatch("()[%z\1-\127\194-\244][\128-\191]*") do
            n = n + 1
            if n > maxChars then cut = pos; break end
        end
        if cut then s = s:sub(1, cut - 1):gsub("%s+$", "") end
        return s
    end

    -- Plain single-line text: drops every UI escape sequence (colors, textures,
    -- atlases, hyperlinks, line breaks) so a label cannot borrow suite styling.
    local function PlainText(s, maxChars)
        if type(s) ~= "string" then return nil end
        s = s:gsub("|[Tt].-|[Tt]", "")
             :gsub("|[Aa].-|[Aa]", "")
             :gsub("|[Kk].-|[Kk]", "")
             :gsub("|H.-|h(.-)|h", "%1")
             :gsub("|c%x%x%x%x%x%x%x%x", "")
             :gsub("|cn[^:]*:", "")
             :gsub("|r", "")
             :gsub("|n", " ")
             :gsub("|", "")
             :gsub("%c", " ")
             :gsub("%s+", " ")
             :gsub("^ ", ""):gsub(" $", "")
        if s == "" then return nil end
        return CapChars(s, maxChars)
    end

    -- Section labels a plugin may not use: the suite's own group labels (English
    -- and localized), the fixed panel entries, and the suite name itself.
    local function IsReservedLabel(label)
        local lower = label:lower()
        if lower:find("^ellesmere") or lower:find("^eui") then return true end
        local reserved = { "Click to Edit Anything", "Global Settings", "Appearance", "Profiles", "Patch Notes", "EUI Legends" }
        for _, g in ipairs(EUI_NS.coreGroups) do reserved[#reserved + 1] = g.label end
        for _, r in ipairs(reserved) do
            if lower == r:lower() or lower == tostring(EllesmereUI.L(r)):lower() then
                return true
            end
        end
        return false
    end

    local function ValidId(s)
        return type(s) == "string" and #s <= MAX_ID_LEN and s:find("^%a[%w_%-]*$") ~= nil
    end

    local function Guard(fn)
        if fn == nil then return nil end
        return function(...)
            local ok, a = xpcall(fn, ReportError, ...)
            if ok then return a end
        end
    end

    -- Guarded header builders, cached so a page keeps one builder identity.
    local guardedHeaders = setmetatable({}, { __mode = "k" })
    local function GuardHeaderSource(getHeaderBuilder)
        if getHeaderBuilder == nil then return nil end
        local get = Guard(getHeaderBuilder)
        return function(pageName)
            local hb = get(pageName)
            if type(hb) ~= "function" then return nil end
            local g = guardedHeaders[hb]
            if not g then
                g = Guard(hb)
                guardedHeaders[hb] = g
            end
            return g
        end
    end

    local CALLBACKS = { "buildPage", "getHeaderBuilder", "onPageCacheRestore", "onReset", "onModuleLeave" }

    -- Validates one module spec and returns the registry's private config copy.
    local function BuildModuleConfig(id, label, m, index, seenKeys)
        if type(m) ~= "table" then return nil, ("modules[%d] must be a table"):format(index) end
        if not ValidId(m.key) then
            return nil, ("modules[%d].key must match ^%%a[%%w_%%-]*$ (max %d chars)"):format(index, MAX_ID_LEN)
        end
        if seenKeys[m.key] then return nil, ("duplicate module key %q"):format(m.key) end
        local title = PlainText(m.title, MAX_TITLE_CHARS)
        if not title then return nil, ("modules[%d].title must be a non-empty string"):format(index) end
        if m.description ~= nil and type(m.description) ~= "string" then
            return nil, ("modules[%d].description must be a string"):format(index)
        end
        if type(m.pages) ~= "table" or #m.pages == 0 or #m.pages > MAX_PAGES then
            return nil, ("modules[%d].pages must be a list of 1-%d page names"):format(index, MAX_PAGES)
        end
        local pages, seenPages = {}, {}
        for i, p in ipairs(m.pages) do
            -- Page names are handed back to buildPage verbatim, so they are
            -- validated rather than cleaned: plain text only.
            if type(p) ~= "string" or p == "" or p:find("[|%c]") or seenPages[p] then
                return nil, ("modules[%d].pages[%d] must be a unique plain-text string"):format(index, i)
            end
            seenPages[p] = true
            pages[i] = p
        end
        for _, cb in ipairs(CALLBACKS) do
            if m[cb] ~= nil and type(m[cb]) ~= "function" then
                return nil, ("modules[%d].%s must be a function"):format(index, cb)
            end
        end
        if type(m.buildPage) ~= "function" then
            return nil, ("modules[%d].buildPage is required"):format(index)
        end
        if m.searchPrebuild ~= nil and type(m.searchPrebuild) ~= "boolean" then
            return nil, ("modules[%d].searchPrebuild must be a boolean"):format(index)
        end
        seenKeys[m.key] = true
        return {
            title              = title,
            description        = m.description and CapChars(m.description, MAX_DESC_CHARS) or nil,
            pages              = pages,
            buildPage          = Guard(m.buildPage),
            getHeaderBuilder   = GuardHeaderSource(m.getHeaderBuilder),
            onPageCacheRestore = Guard(m.onPageCacheRestore),
            onReset            = Guard(m.onReset),
            onModuleLeave      = Guard(m.onModuleLeave),
            _euiCore           = false,
            _plugin            = id,
            _pluginLabel       = label,
            _searchPrebuild    = m.searchPrebuild ~= false,
        }
    end

    -- Builds the header and rows of a section registered after the panel exists.
    local function BuildLateSection(group)
        local createHeader = EUI_NS.CreateSidebarGroupHeader
        local createRow    = EUI_NS.CreateSidebarChildRow
        if not (createHeader and createRow) then return end
        EUI_NS.sidebarGroupButtons[group.key] = createHeader(group)
        for _, key in ipairs(group.members) do
            sidebarButtons[key] = createRow(EUI_NS.navInfo[key])
        end
        if EllesmereUI.RefreshSidebarOverrideLocks then EllesmereUI.RefreshSidebarOverrideLocks() end
        if mainFrame and mainFrame:IsShown() then RefreshSidebarStates() end
    end

    -- Adds one validated module to a plugin's record and section.
    local function CommitModule(id, record, key, fullKey, config)
        EUI_NS.navInfo[fullKey] = {
            folder       = fullKey,
            display      = config.title,
            search_name  = record.label .. " " .. config.title,
            alwaysLoaded = true,
            plugin       = id,
        }
        local members = record.group.members
        members[#members + 1] = fullKey
        record.keys[key] = fullKey
        record.firstKey = record.firstKey or fullKey
        EUI_NS.StoreModule(fullKey, config)
    end

    --- Registers a plugin and its sidebar section.
    --- @param id string   unique plugin id (letters, digits, "_" and "-")
    --- @param spec table  { label, position = "bottom"|"top", modules = { ... } }
    --- @return boolean    true when the plugin was registered
    function EllesmereUI.RegisterPlugin(id, spec)
        if not ValidId(id) then
            return Reject(id, ("id must match ^%%a[%%w_%%-]*$ (max %d chars)"):format(MAX_ID_LEN))
        end
        if plugins[id] then return Reject(id, "a plugin with this id is already registered") end
        if type(spec) ~= "table" then return Reject(id, "spec must be a table") end

        local label = PlainText(spec.label, MAX_LABEL_CHARS)
        if not label then return Reject(id, "label must be a non-empty string") end
        if IsReservedLabel(label) then return Reject(id, ("label %q is reserved"):format(label)) end

        local position = spec.position
        if position == nil then position = "bottom" end
        if position ~= "bottom" and position ~= "top" then
            return Reject(id, 'position must be "bottom" or "top"')
        end

        if type(spec.modules) ~= "table" or #spec.modules == 0 or #spec.modules > MAX_MODULES then
            return Reject(id, ("modules must be a list of 1-%d module specs"):format(MAX_MODULES))
        end

        -- Validate everything before touching any shared state.
        local configs, seenKeys = {}, {}
        for i, m in ipairs(spec.modules) do
            local config, err = BuildModuleConfig(id, label, m, i, seenKeys)
            if not config then return Reject(id, err) end
            local fullKey = PREFIX .. id .. ":" .. m.key
            if EUI_NS.IsModuleKeyTaken(fullKey) then
                return Reject(id, ("module key %q is already registered"):format(fullKey))
            end
            configs[i] = { key = m.key, fullKey = fullKey, config = config }
        end

        local group = { key = PREFIX .. id, label = label, members = {}, plugin = id }
        local record = { label = label, position = position, keys = {}, group = group }
        for _, c in ipairs(configs) do
            CommitModule(id, record, c.key, c.fullKey, c.config)
        end
        plugins[id] = record

        local list = (position == "top") and EUI_NS.pluginGroupsTop or EUI_NS.pluginGroupsBottom
        list[#list + 1] = group
        EUI_NS.RebuildNavGroups()
        BuildLateSection(group)
        return true
    end

    function EllesmereUI.IsPluginRegistered(id)
        return plugins[id] ~= nil
    end

    --- True while the global search's hidden pre-build pass is running a page
    --- builder. The builder then gets a stub widget factory; skip side effects
    --- (event registration, hooks, previews) while this is true.
    function EllesmereUI.IsSearchPrebuild()
        return EllesmereUI._prebuilding == true
    end

    --- Full module key of a plugin module ("plugin:<id>:<moduleKey>"), for the
    --- panel calls that take one (GetActiveModule comparisons,
    --- InvalidateModulePageCache). Nil when not registered.
    function EllesmereUI.GetPluginModuleKey(id, moduleKey)
        local record = plugins[id]
        return record and record.keys[moduleKey] or nil
    end

    --- Opens the panel on a plugin module (its first module when moduleKey is
    --- nil), optionally on a given page. Returns false when nothing matches.
    function EllesmereUI.OpenPlugin(id, moduleKey, pageName)
        local record = plugins[id]
        if not record then return false end
        local key = (moduleKey == nil) and record.firstKey or record.keys[moduleKey]
        local config = key and modules[key]
        if not config then return false end
        if InCombatLockdown() then
            EllesmereUI.PrintError("Cannot open options during combat.")
            return false
        end
        if pageName ~= nil then
            local valid = false
            for _, p in ipairs(config.pages) do
                if p == pageName then valid = true; break end
            end
            if not valid then return false end
            -- SelectModule opens the module on its last page.
            _lastPagePerModule[key] = pageName
        end
        EllesmereUI:ShowModule(key)
        -- Already on this module: SelectModule was a no-op, switch the page here.
        if pageName and activeModule == key and activePage ~= pageName
           and mainFrame and mainFrame:IsShown() then
            EllesmereUI:SelectPage(pageName)
        end
        return true
    end

    ---------------------------------------------------------------------------
    --  Pages from addons written before this API
    --  Such an addon registered a page under a key of its own (RegisterModule
    --  from its own code, a loadstring chunk included, or a write into
    --  EllesmereUI._modules) and listed it in a group of its own in the public
    --  EllesmereUI.ADDON_GROUPS. Both still work as they did: the page keeps its
    --  key (Spec Overrides, profile sync and search treat it as before), and the
    --  addon's group shows above or below the suite's block, wherever the addon
    --  inserted it. A row placed inside one of the suite's groups moves to a
    --  section of its own, as does a page with no row (named after its addon).
    --  Anything aimed at a suite page is ignored (a replaced or hooked
    --  RegisterModule is put back before the suite registers, EllesmereUI.lua),
    --  no suite config is ever handed out, and the addon is named once in a
    --  notice when the panel opens.
    ---------------------------------------------------------------------------
    -- owner: outside key -> the addon that registered it (false: unknown).
    -- sections: source -> its section, a group table in the plugin lists.
    local owner, placed, sections, offenders = {}, {}, {}, {}
    local suiteGroup = {}
    for _, g in ipairs(EUI_NS.coreGroups) do suiteGroup[g.key] = true end
    -- A standalone build's sidebar: its module's section, then Extras with the
    -- pages that are no module (Party Mode, Wisp & Ruin). An outside addon's stay.
    if IS_STANDALONE then
        local groups, extras = EUI_NS.coreGroups, {}
        for i = #groups, 2, -1 do
            for _, key in ipairs(groups[i].members) do
                if EUI_NS.navInfo[key] and EUI_NS.navInfo[key].alwaysLoaded then
                    extras[#extras + 1] = key
                end
            end
            groups[i] = nil
        end
        groups[2] = { key = "extras", label = "Extras", members = extras }
        EUI_NS.RebuildNavGroups()
    end

    -- An addon whose change to a suite page was ignored (named in the notice).
    local function Offend(folder) offenders[folder] = true end
    EUI_NS.RecordLegacyOffender = Offend  -- the RegisterModule reclaim (EllesmereUI.lua)

    -- An addon's TOC title as plain text (nil if it has none).
    local function AddonTitle(folder)
        local ok, title = pcall(C_AddOns.GetAddOnMetadata, folder, "Title")
        return ok and PlainText(title, MAX_LABEL_CHARS) or nil
    end

    -- The outside addon that last wrote t[key] (nil for the suite's own writes
    -- and for anything that is not an installed addon). Taint names the writer
    -- even where the stack cannot: a wrapper's tail call, a path-less chunk,
    -- a chunk named after one of our files.
    local function WriterOf(t, key)
        local _, by = issecurevariable(t, key)
        if type(by) == "string" and not EUI_NS.IsSuiteFolder(by) and AddonTitle(by) then
            return by
        end
    end
    EUI_NS.WriterOf = WriterOf  -- the RegisterModule reclaim (EllesmereUI.lua)

    -- The outside addon that built a table, from its fields' writers.
    local function Author(t)
        for k in pairs(t) do
            if type(k) == "string" then
                local by = WriterOf(t, k)
                if by then return by end
            end
        end
    end

    -- The roster entry an addon published for one of its keys, if any.
    local function PublicInfo(key)
        local info = EllesmereUI._addonInfoByFolder and EllesmereUI._addonInfoByFolder[key]
        if type(info) == "table" then return info end
        for _, e in ipairs(ADDON_ROSTER) do
            if type(e) == "table" and e.folder == key then return e end
        end
    end

    local function Section(source, label, top)
        local s = sections[source]
        if not s then
            label = label or "Other Addons"
            if IsReservedLabel(label) then label = CapChars("Plugin: " .. label, MAX_LABEL_CHARS) end
            s = { key = "ext:" .. source, label = label, members = {} }
            sections[source] = s
            local list = top and EUI_NS.pluginGroupsTop or EUI_NS.pluginGroupsBottom
            list[#list + 1] = s
        end
        return s
    end

    -- Gives an outside key its row in section s, labelled from the roster entry
    -- its addon published, else from its page. Returns true for a new row.
    local function Place(key, s)
        if placed[key] or #s.members >= MAX_MODULES then return false end
        local pub = PublicInfo(key)
        local page = modules[key]
        local display = (pub and PlainText(pub.display, MAX_LABEL_CHARS))
            or (page and PlainText(page.title, MAX_LABEL_CHARS)) or PlainText(key, MAX_LABEL_CHARS) or "?"
        EUI_NS.navInfo[key] = {
            folder       = key,
            display      = display,
            search_name  = (pub and PlainText(pub.search_name, MAX_DESC_CHARS)) or display,
            alwaysLoaded = pub == nil or pub.alwaysLoaded == true,
            comingSoon   = pub and pub.comingSoon == true or nil,
            maintenance  = pub and pub.maintenance == true or nil,
        }
        s.members[#s.members + 1] = key
        placed[key] = true
        return true
    end

    -- Places every outside page and every row an addon listed in a group of its
    -- own. Runs as the panel is built, whenever it opens and on a late
    -- registration; once everything has its row it only reads.
    function EUI_NS.SyncExternal()
        local added
        local afterSuite = false
        for _, g in ipairs(EllesmereUI.ADDON_GROUPS or {}) do
            if type(g) == "table" and suiteGroup[g.key] then
                afterSuite = true
            elseif type(g) == "table" and type(g.members) == "table" then
                for _, m in ipairs(g.members) do
                    if type(m) == "string" and not placed[m]
                       and not EUI_NS.IsSuiteKey(m) and not EUI_NS.IsPluginKey(m) then
                        local s = Section("group:" .. tostring(g.key),
                            PlainText(g.label, MAX_LABEL_CHARS), not afterSuite)
                        if Place(m, s) then added = added or {}; added[s] = true end
                    end
                end
            end
        end
        for key, folder in pairs(owner) do
            if not placed[key] then
                local s = Section("addon:" .. (folder or "?"),
                    folder and (AddonTitle(folder) or PlainText(folder, MAX_LABEL_CHARS)) or nil, false)
                if Place(key, s) then added = added or {}; added[s] = true end
            end
        end
        if not added then return end
        EUI_NS.RebuildNavGroups()
        if not mainFrame then return end
        for s in pairs(added) do
            if EUI_NS.sidebarGroupButtons[s.key] then
                -- Its section is already on the sidebar: add the new rows.
                for _, key in ipairs(s.members) do
                    if not sidebarButtons[key] and EUI_NS.CreateSidebarChildRow then
                        sidebarButtons[key] = EUI_NS.CreateSidebarChildRow(EUI_NS.navInfo[key])
                    end
                end
            else
                BuildLateSection(s)
            end
        end
        if EllesmereUI.RefreshSidebarOverrideLocks then EllesmereUI.RefreshSidebarOverrideLocks() end
        if mainFrame:IsShown() then RefreshSidebarStates() end
    end

    -- A page another addon registers under a key of its own (folder: that
    -- addon as the stack names it). It may register again.
    function EUI_NS.RegisterExternal(folder, key, config)
        if type(key) ~= "string" or type(config) ~= "table" then return end
        -- No folder on the stack, or one of ours: the page's builder names it.
        if not folder or EUI_NS.IsSuiteFolder(folder) then folder = Author(config) end
        if EUI_NS.IsSuiteKey(key) then
            if folder then Offend(folder) end
            return
        end
        if EUI_NS.IsPluginKey(key) then return end
        config._euiCore = false
        EUI_NS.StoreModule(key, config, true)
        if owner[key] == nil then owner[key] = folder or false end
        if mainFrame then EUI_NS.SyncExternal() end
    end

    -- The old public registry, kept as an inbox: writes register the page,
    -- reads only ever return an outside addon's own pages.
    EllesmereUI._modules = setmetatable({}, {
        __index = function(_, key) if owner[key] ~= nil then return modules[key] end end,
        __newindex = function(_, key, page)
            EUI_NS.RegisterExternal((debugstack(2, 1, 0) or ""):match("AddOns/([^/]+)/"), key, page)
        end,
        __metatable = false,
    })

    -- Whenever the panel opens: places what the outside addons added since,
    -- then the update notice naming the addons whose changes to suite pages
    -- were ignored (EllesmereUI_VideoGuides.lua). Once per session for a set of
    -- addons; nothing is saved. Standalone builds have no guide popups.
    local noticeShownFor
    EllesmereUI:RegisterOnShow(function()
        EUI_NS.SyncExternal()
        if not next(offenders) then return end
        local names = {}
        for folder in pairs(offenders) do names[#names + 1] = AddonTitle(folder) or folder end
        table.sort(names)
        local seen = table.concat(names, "\n")
        if noticeShownFor == seen then return end
        noticeShownFor = seen
        local guides = EllesmereUI.VideoGuides
        if guides then guides.ShowAddonUpdate(names) end
    end)
end
