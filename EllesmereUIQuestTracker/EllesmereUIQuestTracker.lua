if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker.lua
--
-- Slim loader. Blizzard's ObjectiveTrackerFrame remains the rendering engine;
-- we only skin it, drive its visibility, and layer on the auto-accept /
-- auto-turn-in / quest-item hotkey / SplashFrame QoL features.
--
-- The three feature modules are wired up on PLAYER_LOGIN after
-- Blizzard_ObjectiveTracker has loaded.
-------------------------------------------------------------------------------
local addonName, ns = ...
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewCombatQueue and EllesmereUI.CharData and EllesmereUI.Gradient and EllesmereUI.MakeTooltipLook and EllesmereUI.ShowTooltipFrame and EllesmereUI.HideTooltipFrame and EllesmereUI.TooltipFontScale and EllesmereUI.Motion and EllesmereUI.CloseWindow and EllesmereUI.RoundCorners and EllesmereUI.RoundedRadiusCap) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard: a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (its per-character data is in the parent's roster: CharData; the background's Gradient paints through its Gradient; the WoW Forever tracker's quest card takes the tooltip look and fade through MakeTooltipLook, ShowTooltipFrame, HideTooltipFrame and TooltipFontScale; Relaxed Animations folds the WoW Forever tracker through its Motion, and Quest Details closes through its CloseWindow; its Corner Radius rounds through RoundCorners and refits by RoundedRadiusCap)
EllesmereUI._ModuleNS[addonName] = ns  -- LOD options files read this module ns via the registry
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))

local EQT = {}
ns.EQT = EQT
_G.EllesmereUIQuestTracker = EQT

-------------------------------------------------------------------------------
-- RETAIL TRACKER GATE: our own tracker runs on WoW Forever. On retail it is
-- built and waits behind the dev switch (/eqt dev on | off: saved for the
-- account, read here once as the module loads, so a change takes a reload).
-- With the switch off retail runs Blizzard's tracker alone: the tracker's
-- files return at their gate line and the options offer nothing of it. Every
-- line tagged RETAIL TRACKER GATE goes when the retail tracker ships.
-------------------------------------------------------------------------------
do
    local db = EllesmereUIDB
    ns.TRACKER_DEV = type(db) == "table" and db.questTrackerDev == true
end

-------------------------------------------------------------------------------
-- DB defaults. Legacy keys from the 3807-line custom tracker are intentionally
-- omitted; the migration entry in EllesmereUI_Migration.lua archives any
-- stored values into a _legacy subtable.
-------------------------------------------------------------------------------
local QT_DEFAULTS = {
    profile = {
        questTracker = {
            enabled              = true,
            forceOnScreen        = true,
            visibility           = "always",
            visOnlyInstances     = false,
            visHideHousing       = false,
            visHideMounted       = false,
            visHideNoTarget      = false,
            visHideNoEnemy       = false,

            -- Raid auto-hide mode: "always" hides the tracker the whole time
            -- you are in a raid; "boss" (default) only hides it during boss encounters.
            hideInRaidMode       = "boss",

            -- Style page (reload-gated): Blizzard Style / Classic WoW UI
            useBlizzardStyle     = false,
            useClassicStyle      = false,

            -- Skin toggles
            skinHeaders          = true,
            -- Show Blizzard's native quest type icons/buttons (right side)
            -- instead of our custom classified icons. Off = our icons. Reload-gated.
            showQuestIcons       = false,

            -- Font sizes (single source of truth used by skin code)
            titleFontSize        = 12,
            objectiveFontSize    = 10,
            headerFontSize       = 13,

            -- Background (rendered behind ObjectiveTrackerFrame, our own frame)
            bgR                  = 0.035,
            bgG                  = 0.035,
            bgB                  = 0.035,
            bgAlpha              = 0.75,
            showTopLine          = true,

            -- Text colors. All apply via SetTextColor on their respective
            -- FontStrings (titles, objective lines, focus override).
            titleR               = 1.000, titleG = 0.910, titleB = 0.471,  -- FFE878
            completedR           = 0.251, completedG = 1.000, completedB = 0.349,  -- 40FF59
            focusR               = 0.871, focusG = 0.251, focusB = 1.000,  -- DE40FF
            hideFocusColor       = false,   -- Disable Focused Color
            hideCompletedColor   = false,   -- Disable Completed Color

            -- QoL
            autoAccept           = false,
            autoAcceptPreventMulti = true,
            autoAcceptShiftEnable = false,
            autoAcceptShiftSkip  = true,
            autoAcceptIgnoreTrivial = false,
            autoAcceptIgnoreOldExpansion = false,
            autoTurnIn           = false,
            autoTurnInShiftEnable = false,
            autoTurnInShiftSkip  = true,
            questItemHotkey      = nil,
        },
    },
}
-- WoW Forever's quest tools add their keys to this table at load
-- (EllesmereUIQuestTracker_Forever.lua), before the DB is made.
ns.QT_DEFAULTS = QT_DEFAULTS

local _qtDB
local function EnsureDB()
    if _qtDB then return _qtDB end
    if not EllesmereUI or not EllesmereUI.Lite then return nil end
    _qtDB = EllesmereUI.Lite.NewDB("EllesmereUIQuestTrackerDB", QT_DEFAULTS)
    _G._EQT_DB = _qtDB
    return _qtDB
end

function EQT.DB()
    local d = EnsureDB()
    if d and d.profile and d.profile.questTracker then
        return d.profile.questTracker
    end
    -- Fallback when the persistent DB isn't ready yet (login races, profile
    -- switch windows, spec swaps). Must contain `enabled=true` + a valid
    -- visibility mode, otherwise EvalVisibility returns false and the shared
    -- visibility dispatcher will alpha-0 the tracker whenever an unrelated
    -- event (combat, target change, zone) fires during an unready window.
    if not EQT._tmpDB then
        EQT._tmpDB = { enabled = true, visibility = "always" }
    end
    return EQT._tmpDB
end

function EQT.Cfg(k) return EQT.DB()[k] end
function EQT.Set(k, v) EQT.DB()[k] = v end

-- The style this module RENDERS this session: "eui" | "blizzard" | "classic".
-- Read from the real profile once and latched for the session (a live profile
-- switch prompts for a reload instead). Creates the DB itself: its first
-- caller is the parent's PLAYER_LOGIN font pass, which runs before TryInit.
-- Never reads EQT.DB(), whose stand-in table would latch "eui" too early.
-- The style a profile's saved flags ask for.
local function StyleOf(qt)
    return (qt.useClassicStyle and "classic") or (qt.useBlizzardStyle and "blizzard") or "eui"
end

function ns.QT_Style()
    local v = ns._qtStyle
    if v == nil then
        local d = EnsureDB()
        local qt = d and d.profile and d.profile.questTracker
        if not qt then return "eui" end
        v = StyleOf(qt)
        ns._qtStyle = v
    end
    return v
end

-- Whether a profile asks for our own tracker in place of Blizzard's, on both
-- clients. Its own pick decides (customTrackerPick, saved only where it
-- differs from the style's answer); with no pick the tracker is on under the
-- EllesmereUI style alone, so a stock style keeps Blizzard's tracker. A false
-- in the older customTracker key is a pick as well: that key read on for
-- everyone who had not turned it off, so a true in it never was one and is
-- not read.
function ns.CustomTrackerWanted(qt)
    if EllesmereUI.IS_FOREVER ~= true and ns.TRACKER_DEV ~= true then return false end   -- RETAIL TRACKER GATE
    local pick = qt.customTrackerPick
    if pick == nil and qt.customTracker == false then pick = false end
    if pick ~= nil then return pick end
    return StyleOf(qt) == "eui"
end

-- The options toggle's pick (the tracker in use is latched until a reload).
function ns.SetCustomTrackerWanted(qt, on)
    on = on and true or false
    qt.customTracker = nil
    if on == (StyleOf(qt) == "eui") then
        qt.customTrackerPick = nil
    else
        qt.customTrackerPick = on
    end
end

-- A profile switch asks for a reload when the incoming profile's pick of the
-- tracker differs from the one in use (the `extra` getter of the Quest
-- Tracker's entry in EllesmereUI.ProfileChangesStyle; incoming: that
-- profile's questTracker table, nil with none).
function ns.QT_CustomChanged(incoming)
    return ns.CustomTrackerWanted(type(incoming) == "table" and incoming or {}) ~= ns.UseCustomTracker()
end

-- Stock mode: true for both stock styles (Blizzard's own tracker art and text).
-- Our own tracker replaces Blizzard's. Latched like the style.
function ns.UseCustomTracker()
    local v = ns._customTracker
    if v == nil then
        local d = EnsureDB()
        local qt = d and d.profile and d.profile.questTracker
        if not qt then return false end
        v = ns.CustomTrackerWanted(qt)
        ns._customTracker = v
    end
    return v
end

function EQT.Blizz() return ns.QT_Style() ~= "eui" end
function EQT.Classic() return ns.QT_Style() == "classic" end

-------------------------------------------------------------------------------
-- The background's border and Corner Radius, on both trackers' backgrounds:
-- the Blizzard tracker's background of ours (EllesmereUIQuestTracker_
-- Visibility.lua) and the WoW Forever custom tracker's (EllesmereUIQuestTracker_
-- Custom.lua), each through EQT.ApplyChrome from its EQT.ApplyBackground.
-- Off by default, new keys only (no defaults entry):
--   bgBorderSize       the step, 0..4 (unset = 0: no border)
--   bgBorderSizePx     its exact pixel size (EllesmereUI.BorderPx)
--   bgBorderTexture    the style (unset = Solid)
--   bgBorderColorMode  "custom", "accent" or "class" (unset = custom)
--   bgBorderColor      { r, g, b, a } (unset = white; an unset opacity is 0.18
--                      for Custom, 0.5 for Accent and Class)
--   bgCornerRadius     0..16 (unset = square): the background's fill and top
--                      line and the border round together, on the Solid, Glow
--                      and Shadow styles only (EllesmereUI.RoundedStyleOK)
-- The border is a frame of ours over the background, built the first time a
-- size is set; only the background's own textures take a mask. Nothing is
-- built or run while both are unset.
-------------------------------------------------------------------------------
local chrome = setmetatable({}, { __mode = "k" })  -- host -> { border, t1, t2, rounded, drawn }
local anyRounded = false
local ROUND = { roots = {}, textures = {} }
local RING = { roots = {} }

-- The radius RoundCorners draws on host at its size now (nil while the size
-- reads secret or is not laid out).
local function DrawnRadius(host, radius)
    local w, h = host:GetSize()
    if not w or not h or EllesmereUI.IsSecret(w) or EllesmereUI.IsSecret(h) then return nil end
    return EllesmereUI.RoundedRadiusCap(radius, w, h)
end

function EQT.BorderStyle(c)
    local t = c.bgBorderTexture
    return (t == nil or t == "") and "solid" or t
end

function EQT.BorderRGBA(c)
    local mode = c.bgBorderColorMode or "custom"
    local col = c.bgBorderColor
    local a = col and col.a
    if a == nil then a = mode == "custom" and 0.18 or 0.5 end
    if mode == "accent" then
        local r, g, b = EllesmereUI.GetAccentColor()
        return r, g, b, a
    elseif mode == "class" then
        local _, class = UnitClass("player")
        local cc = EllesmereUI.GetClassColor(class)
        return cc.r, cc.g, cc.b, a
    end
    return col and col.r or 1, col and col.g or 1, col and col.b or 1, a
end

function EQT.CornerRadius(c)
    local r = tonumber(c.bgCornerRadius) or 0
    if r < 1 or not EllesmereUI.RoundedStyleOK(EQT.BorderStyle(c)) then return 0 end
    return math.min(math.floor(r), EllesmereUI.ROUNDED_MAX_RADIUS)
end

-- host: the background frame (ours, an ancestor of t1 and t2); t1, t2: its
-- fill and its top line.
function EQT.ApplyChrome(host, t1, t2)
    local c = EQT.DB()
    local style = EQT.BorderStyle(c)
    local size = tonumber(c.bgBorderSize) or 0
    local px = c.bgBorderSizePx and EllesmereUI.BorderPx(c.bgBorderSizePx, size, style) or nil
    -- Drawn as ApplyBorderStyle draws: Solid by its size, a texture by its step.
    local drawn
    if style == "solid" then drawn = (px or size) > 0 else drawn = size > 0 end
    local radius = EQT.CornerRadius(c)
    local st = chrome[host]
    if not st then
        if not drawn and radius == 0 then return end
        st = {}
        chrome[host] = st
    end
    st.t1, st.t2 = t1, t2
    local border = st.border
    if drawn and not border then
        border = CreateFrame("Frame", nil, host)
        border:SetAllPoints(host)
        border:EnableMouse(false)
        st.border = border
    end
    if border then
        local r, g, b, a = EQT.BorderRGBA(c)
        EllesmereUI.ApplyBorderStyle(border, drawn and size or 0, r, g, b, a, style,
            nil, nil, nil, nil, nil, nil, nil, drawn and px or nil)
    end
    if radius > 0 or st.rounded then
        -- The background rounds to its own edge, under the ring (the fill shows
        -- through a translucent ring and the top line keeps its pixel, as on
        -- the square background), and the ring rounds on an owner of its own
        -- (the border frame: nothing of the body inside it).
        ROUND.style = style
        ROUND.textures[1], ROUND.textures[2] = t1, t2
        EllesmereUI.RoundCorners(host, radius, ROUND)
        ROUND.textures[1], ROUND.textures[2] = nil, nil
        if border then
            RING.border, RING.style = border, style
            EllesmereUI.RoundCorners(border, drawn and radius or 0, RING)
            RING.border = nil
        end
        st.rounded = radius > 0 or nil
    end
    -- RoundCorners keeps the radius under half the host's short side as it
    -- reads now: the radius it drew is kept, and a resize that changes it
    -- fits the background again (EQT.RefitChrome): one still small here (its
    -- content not laid out yet) that grows, or one folded down to its header.
    -- One tracker background exists per session, so one flag serves.
    st.drawn = radius > 0 and DrawnRadius(host, radius) or nil
    anyRounded = radius > 0
end

-- The trackers' resize passes: a rounded background whose drawn radius would
-- differ at its size now is fitted again (one test while none is rounded).
function EQT.RefitChrome(host)
    if not anyRounded then return end
    local st = chrome[host]
    if not (st and st.rounded) then return end
    if DrawnRadius(host, EQT.CornerRadius(EQT.DB())) ~= st.drawn then EQT.ApplyChrome(host, st.t1, st.t2) end
end

-------------------------------------------------------------------------------
-- Cross-module suppression API. Other EUI modules (e.g. M+ Timer preview
-- mode) can call _EQT_SetSuppressed(key, true) to temporarily hide our
-- tracker. Suppression stacks across callers.
--
-- Top-level only: never walk into the frame's children. We reparent the
-- ObjectiveTrackerFrame to a hidden container; mouse state is implicit.
-------------------------------------------------------------------------------
local _qtSuppressors = {}
function _G._EQT_SetSuppressed(key, on)
    if not key then return end
    _qtSuppressors[key] = on and true or nil
    if EQT.ApplySuppression then EQT.ApplySuppression(next(_qtSuppressors) ~= nil) end
end
function EQT.IsSuppressed() return next(_qtSuppressors) ~= nil end

-------------------------------------------------------------------------------
-- Loader
-------------------------------------------------------------------------------
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")

-- Blizzard_ObjectiveTracker is part of the base Midnight UI and is loaded
-- before our addon, so ADDON_LOADED for it never fires. Seed _sawOT from
-- IsAddOnLoaded (or the frame's existence) so init still triggers.
local _sawSelf, _sawOT, _loggedIn = false, false, false
if C_AddOns.IsAddOnLoaded("Blizzard_ObjectiveTracker") or _G.ObjectiveTrackerFrame then
    _sawOT = true
end

local function TryInit()
    if not (_sawSelf and _sawOT and _loggedIn) then return end
    EnsureDB()
    if ns.UseCustomTracker() then
        EQT.InitCustom()
    else
        if EQT.InitSkin       then EQT.InitSkin()       end
        if EQT.InitVisibility then EQT.InitVisibility() end
    end
    if EQT.InitQoL        then EQT.InitQoL()        end
    -- The custom tracker has its own mover; this one drives Blizzard's frame.
    if EQT.InitPosition and not ns.UseCustomTracker() then EQT.InitPosition() end
    loader:UnregisterAllEvents()
end

loader:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then _sawSelf = true end
        if arg1 == "Blizzard_ObjectiveTracker" then _sawOT = true end
    elseif event == "PLAYER_LOGIN" then
        _loggedIn = true
    end
    TryInit()
end)

-- Profile-swap refresh: called from EllesmereUI.RefreshAllAddons to re-read
-- DB and refresh all visuals after a profile switch without /reload.
_G._EQT_RefreshAll = function()
    if EQT.RefreshFonts then EQT.RefreshFonts() end
    if EQT.UpdateVisibility then EQT.UpdateVisibility() end
    if EQT.RestyleAll then EQT.RestyleAll() end
    -- Before ApplyBackground: the BG's top anchor depends on whether the
    -- master header is suppressed.
    if EQT.ApplyMasterHeaderVisibility then EQT.ApplyMasterHeaderVisibility() end
    if EQT.ApplyBackground then EQT.ApplyBackground() end
    if EQT.ApplyForceOnScreen then EQT.ApplyForceOnScreen() end
    if EQT.SyncPosition then EQT.SyncPosition() end
    -- The hotkey is a per-profile setting backed by an override binding, so a
    -- profile or spec swap has to re-point it. Without this the outgoing
    -- profile's key stays overridden -- taken from whatever the player really
    -- has bound there -- and the incoming profile's key is never laid down.
    if EQT.ApplyQuestItemHotkey then EQT.ApplyQuestItemHotkey() end
    if EQT.SyncAutoQuests then EQT.SyncAutoQuests() end
    -- The quest tools (under Blizzard's tracker they act on WoW Forever alone).
    if EQT.ApplyQuestWatches then EQT.ApplyQuestWatches() end
    if EQT.ApplyQuestProgress then EQT.ApplyQuestProgress() end
    if EQT.ApplyQuestLinks then EQT.ApplyQuestLinks() end
end

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
SLASH_EQT1 = "/eqt"
SlashCmdList.EQT = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "show" then
        EQT.Set("enabled", true)
        if EQT.UpdateVisibility then EQT.UpdateVisibility() end
    elseif msg == "hide" then
        EQT.Set("enabled", false)
        if EQT.UpdateVisibility then EQT.UpdateVisibility() end
    elseif msg == "toggle" then
        EQT.Set("enabled", not EQT.Cfg("enabled"))
        if EQT.UpdateVisibility then EQT.UpdateVisibility() end
    elseif msg:sub(1, 5) == "probe" and EQT.Probe then
        -- Development probe (EllesmereUIQuestTracker_Probe.lua, loaded behind
        -- the dev switch).
        EQT.Probe(msg:sub(7))
    elseif msg:sub(1, 3) == "dev" then
        -- RETAIL TRACKER GATE: the dev switch. A change is saved and reloads.
        local arg = msg:sub(5)
        local db = EllesmereUIDB
        if (arg == "on" or arg == "off") and type(db) == "table" and (arg == "on") ~= ns.TRACKER_DEV then
            EllesmereUI.RequestReload(nil, nil, function() db.questTrackerDev = (arg == "on") or nil end)
            return
        end
        print("|cff0cd29fEllesmereUI|r Quest Tracker dev switch: " .. (ns.TRACKER_DEV and "on" or "off")
            .. " (/eqt dev on | off)")
    else
        if InCombatLockdown and InCombatLockdown() then return end
        EllesmereUI:ShowModule("EllesmereUIQuestTracker")
    end
end
