if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ResetUninstall_Options.lua -- Global Settings > Reset Settings and
--  Global Settings > Uninstall (owner 2026-11-29: moved out of the General
--  page's top row onto tabs of their own). Each page is a centred hero: art,
--  an eyebrow, a title, a description, one red button and a footnote; Reset
--  Settings adds every module's own reset under it, grouped as the sidebar
--  groups them. Every click opens the confirm the General page's cards opened
--  and nothing else: Reset ALL's typed confirm and wipe (ConfirmResetAll /
--  ResetAllNow), a module's typed confirm and onReset
--  (EllesmereUI._ConfirmModuleReset, EllesmereUI_Panel.lua), Uninstall's
--  refusals and confirm (UninstallRefused / ConfirmUninstall, the work in
--  EllesmereUI_Uninstall.lua). It registers nothing: the Global Settings
--  module dispatches both builders, never during the search prebuild.
-------------------------------------------------------------------------------

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local ICONS = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"
-- Red for stop, as on the General page's cards: fixed, never the theme accent.
local WARN = { r = 0.9, g = 0.3, b = 0.3 }
local BLUE = { r = 0.25, g = 0.50, b = 0.90 }

-- The red button: the styled button's fill (EllesmereUI.WB_COLOURS) with a red
-- outline and label.
local WB = EllesmereUI.WB_COLOURS
local WARN_BTN = {
    WB[1], WB[2], WB[3], WB[4],  WB[5], WB[6], WB[7], WB[8],
    WARN.r, WARN.g, WARN.b, 0.55,  WARN.r, WARN.g, WARN.b, 0.95,
    WARN.r, WARN.g, WARN.b, 0.85,  1, 0.45, 0.45, 1,
}

-------------------------------------------------------------------------------
--  Reset ALL Settings: a typed confirm, then the wipe and a reload
-------------------------------------------------------------------------------
-- Reset ALL's wipe: every EUI addon back to its defaults.
local function ResetAllNow()
    -- Automatic backup first: the active profile and the account settings.
    EllesmereUI.ProfileBackup_Take("resetAll", nil, "account")
    -- While the modules' own settings still stand.
    EllesmereUI._ResetGameSettings()
    -- Nuclear wipe: same logic as the beta-exit popup
    local svNames = {
        "EllesmereUIActionBarsDB",
        "EllesmereUIAuraBuffRemindersDB",
        "EllesmereUICooldownManagerDB",
        "EllesmereUINameplatesDB",
        "EllesmereUIResourceBarsDB",
        "EllesmereUIUnitFramesDB",
    }
    for _, name in ipairs(svNames) do
        _G[name] = {}
    end
    local oldScale = EllesmereUIDB and EllesmereUIDB.ppUIScale
    local oldScaleAuto = EllesmereUIDB and EllesmereUIDB.ppUIScaleAuto
    -- Preserve friend group data across reset
    local oldGlobal = EllesmereUIDB and EllesmereUIDB.global
    local savedFriends
    if oldGlobal then
        savedFriends = {
            friendGroups = oldGlobal.friendGroups,
            friendGroupsByTag = oldGlobal.friendGroupsByTag,
            friendGroupsTagMigrated = oldGlobal.friendGroupsTagMigrated,
            friendAssignments = oldGlobal.friendAssignments,
            friendGroupOrder = oldGlobal.friendGroupOrder,
            friendGroupColors = oldGlobal.friendGroupColors,
            friendNotes = oldGlobal.friendNotes,
            friendFavCollapsed = oldGlobal.friendFavCollapsed,
            friendPendingCollapsed = oldGlobal.friendPendingCollapsed,
            friendUngroupedCollapsed = oldGlobal.friendUngroupedCollapsed,
        }
    end
    -- Preserve QoL settings (stored on EllesmereUIDB root)
    local qolKeys = {
        "autoOpenContainers", "autoSellJunk", "autoRepair",
        "autoRepairGuild", "hideScreenshotStatus", "autoUnwrapCollections",
        "trainAllButton", "ahCurrentExpansion", "quickLoot",
        "autoFillDelete", "skipCinematics", "skipCinematicsAuto",
        "bonusRollConfirmation", "bonusRollOnly", "tintKnownItems", "tintKnownItemsColor",
        "autoInsertKeystone", "keystoneGroupButtons", "quickSignup",
        "persistSignupNote", "signupNote", "hideBlizzardPartyFrame",
        "instanceResetAnnounce", "instanceResetAnnounceMsg",
        "macroFactory",
        -- The backup list and its settings (Global Settings > General): a
        -- backup restore leaves the settings out, so a reset would turn them
        -- off for good.
        "profileBackups", "profileBackupsEnabled", "profileBackupsKeep",
        "profileBackupsDaily", "profileBackupsDailyDay", "profileBackupsAllProfiles",
        "bagDeletedCategories",  -- the backups' bag categories, below
    }
    for _, prof in pairs(EllesmereUIDB.profiles or {}) do
        EllesmereUI.BagCategoriesGone(prof.addons and prof.addons.EllesmereUIBags)
    end
    local savedQoL = {}
    for _, k in ipairs(qolKeys) do
        if EllesmereUIDB[k] ~= nil then
            savedQoL[k] = EllesmereUIDB[k]
        end
    end
    -- Game settings, not EUI ones: the record of the settings from
    -- before EUI (Uninstall EUI), Optimize Graphics' Restore values and
    -- the addons Debug Mode turned off.
    local oldRestore = EllesmereUIDB.restoreOnUninstall
    local oldGfx = EllesmereUIDB.gfxBackup
    local oldDebug = EllesmereUIDB.debugAddOns
    local hidTutorials = EllesmereUIDB.hideTutorials
    _G["EllesmereUIDB"] = {}
    EllesmereUIDB = _G["EllesmereUIDB"]
    EllesmereUIDB.restoreOnUninstall = oldRestore
    EllesmereUIDB.gfxBackup = oldGfx
    EllesmereUIDB.debugAddOns = oldDebug
    if oldScale then EllesmereUIDB.ppUIScale = oldScale end
    if oldScaleAuto ~= nil then EllesmereUIDB.ppUIScaleAuto = oldScaleAuto end
    if savedFriends then
        if not EllesmereUIDB.global then EllesmereUIDB.global = {} end
        for k, v in pairs(savedFriends) do
            EllesmereUIDB.global[k] = v
        end
    end
    for k, v in pairs(savedQoL) do
        EllesmereUIDB[k] = v
    end
    EllesmereUI.SyncScriptErrors()
    -- As in a full account restore: the game's tutorials come back with the option off.
    if hidTutorials then
        EllesmereUI.PutBackCVar("showTutorials", "EllesmereUIQoL")
        EllesmereUI.PutBackCVar("hideHelptips", "EllesmereUIQoL")
    end
end

-- Reset ALL: a typed confirm, then the wipe and a reload (the wipe runs
-- as RequestReload's pre-reload work).
local function ConfirmResetAll()
    EllesmereUI:ShowConfirmPopup({
        title         = "Reset ALL Settings",
        -- The wipe replaces the whole account store, profiles included.
        message       = "Are you sure you want to reset ALL EUI addon settings to their defaults? This deletes ALL of your profiles, not just the current one, and reloads your UI.",
        disclaimer    = EllesmereUI.L("Every profile on this account is deleted. Export any profile you want to keep first.")
            .. "\n\n" .. EllesmereUI.L("Settings of the game shown on EUI's pages are reset too."),
        typeToConfirm = "Confirm",
        confirmText   = "Reset All & Reload",
        cancelText    = "Cancel",
        onConfirm     = function()
            EllesmereUI.RequestReload(EllesmereUI.L("Reset ALL Settings"),
                EllesmereUI.L("Reload to finish resetting EUI."), ResetAllNow)
        end,
    })
end

-------------------------------------------------------------------------------
--  Uninstall EUI: its refusals, then its confirm and a reload
-------------------------------------------------------------------------------
-- Uninstall EUI is refused in combat (it reloads) and while Edit Mode is open (it
-- saves its own copy of the layouts on exit, over the ones put back). True when
-- it was refused.
local function UninstallRefused()
    local msg
    if InCombatLockdown() then
        msg = EllesmereUI.L("Uninstalling reloads the UI and cannot run in combat. Leave combat and try again.")
    elseif EllesmereUI.EditModeOpen() then
        msg = EllesmereUI.L("Close Edit Mode first, then try again.")
    end
    if not msg then return false end
    EllesmereUI:ShowConfirmPopup({
        title       = EllesmereUI.L("Uninstall EUI"),
        message     = msg,
        confirmText = EllesmereUI.L("OK"),
        hideCancel  = true,
    })
    return true
end

-- Uninstall EUI: puts back the game settings EllesmereUI changed, turns it off for
-- every character and reloads (EllesmereUI_Uninstall.lua). Profiles are kept. The
-- reload is a RequestReload from onConfirm, not reload = true: the refusal is
-- checked again there, and reload = true would reload even when it is refused.
local function ConfirmUninstall()
    if UninstallRefused() then return end
    local message = EllesmereUI.L("Puts back the game settings EUI changed, such as nameplate, action bar, chat and tooltip options, and turns EUI off for every character, then reloads the UI.") .. "\n\n"
        .. EllesmereUI.L("Your profiles are kept, so you can turn EUI back on later in the AddOns list.")
    if EllesmereUIDB and EllesmereUIDB.gfxBackup then
        message = message .. "\n\n" .. EllesmereUI.L("Graphics changed by Optimize My FPS and Graphics stay as they are. To undo them, click Restore My Graphics Settings first.")
    end
    EllesmereUI:ShowConfirmPopup({
        title         = EllesmereUI.L("Uninstall EUI"),
        message       = message,
        disclaimer    = (not EllesmereUI.UninstallKnowsOriginals())
            and EllesmereUI.L("EUI was installed before it kept a record of your original settings, so the settings it still manages go back to the game's defaults.")
            or nil,
        confirmText   = EllesmereUI.L("Uninstall & Reload"),
        cancelText    = EllesmereUI.L("Cancel"),
        onConfirm     = function()
            if UninstallRefused() then return end
            EllesmereUI.RequestReload(EllesmereUI.L("Uninstall EUI"),
                EllesmereUI.L("Reload to finish uninstalling EUI."), EllesmereUI.Uninstall)
        end,
    })
end

-------------------------------------------------------------------------------
--  The hero: a centred block on a host the width of the content.
--  spec = { art = fn(host) -> its height, eyebrow, title, desc (translated),
--  bullets = { { text (translated), color }, ... }, button (its English key,
--  translated by the button), onClick, footnote (translated), footnoteWarn,
--  center (true: the hero stands in the middle of the page's visible height,
--  for a page with nothing under it) }
--  Returns the y under it.
-------------------------------------------------------------------------------
local DESC_W = 470

local function BuildHero(parent, y, spec)
    local PP = EllesmereUI.PanelPP
    local w = parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2
    local host = CreateFrame("Frame", nil, parent)
    host:SetFrameLevel(parent:GetFrameLevel() + 1)

    -- top: the hero's height so far, from the host's top edge.
    local top = spec.art and spec.art(host) or 0
    local function Line(size, c, a, text, gap)
        local fs = EllesmereUI.MakeFont(host, size, nil, c.r, c.g, c.b, a)
        fs:SetWidth(math.min(DESC_W, w - 40))
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(true)
        fs:SetText(text)
        top = top + gap
        PP.Point(fs, "TOP", host, "TOP", 0, -top)
        top = top + math.ceil(fs:GetStringHeight())
        return fs
    end
    local WHITE = { r = 1, g = 1, b = 1 }
    Line(13, WARN, 0.9, spec.eyebrow, spec.art and 22 or 30)
    Line(25, WHITE, 1, spec.title, 6)
    Line(15, WHITE, 0.5, spec.desc, 12)

    -- The bullets: one left-aligned block, centred as a whole, each line
    -- after a dot in its own color.
    if spec.bullets then
        top = top + 22
        local DOT, DOT_GAP = 5, 10
        local lines, widest = {}, 0
        for i, b in ipairs(spec.bullets) do
            local fs = EllesmereUI.MakeFont(host, 14, nil, 1, 1, 1, 0.72)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            fs:SetText(b.text)
            widest = math.max(widest, math.ceil(fs:GetUnboundedStringWidth()))
            lines[i] = fs
        end
        local textW = math.min(widest, w - 80)
        local x = math.floor((w - (DOT + DOT_GAP + textW)) / 2) + DOT + DOT_GAP
        for i, fs in ipairs(lines) do
            if i > 1 then top = top + 10 end
            fs:SetWidth(textW)
            PP.Point(fs, "TOPLEFT", host, "TOPLEFT", x, -top)
            local c = spec.bullets[i].color
            local dot = host:CreateTexture(nil, "OVERLAY")
            dot:SetColorTexture(c.r, c.g, c.b, 1)
            PP.Size(dot, DOT, DOT)
            PP.Point(dot, "TOPRIGHT", fs, "TOPLEFT", -DOT_GAP, -5)
            top = top + math.ceil(fs:GetStringHeight())
        end
    end

    -- The one action: a red button, then the footnote under it.
    top = top + 26
    local btn = CreateFrame("Button", nil, host)
    PP.Size(btn, 240, 40)
    PP.Point(btn, "TOP", host, "TOP", 0, -top)
    btn:SetFrameLevel(host:GetFrameLevel() + 2)
    EllesmereUI.MakeStyledButton(btn, spec.button, 15, WARN_BTN, spec.onClick)
    top = top + 40
    if spec.footnote then
        Line(12, spec.footnoteWarn and WARN or WHITE, spec.footnoteWarn and 0.8 or 0.35, spec.footnote, 12)
    end
    top = top + 6
    PP.Size(host, w, top)

    -- Placed once its height is known. Centered: as far down as half the room the
    -- visible area leaves under it, never so far that the page scrolls (its height
    -- is the y under it plus the 10 the builders add).
    local pad = 0
    if spec.center then
        local sf = EllesmereUI._scrollFrame
        local visH = sf and sf:GetHeight() or 0
        pad = math.max(0, math.min(math.floor((visH - top) / 2) + y, math.floor(visH - top - 10) + y))
    end
    PP.Point(host, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y - pad)
    return y - pad - top
end

-- One icon above the eyebrow (the Reset Settings hero).
local function IconArt(path, size, c)
    return function(host)
        local PP = EllesmereUI.PanelPP
        local ic = host:CreateTexture(nil, "ARTWORK")
        if ic.SetSnapToPixelGrid then ic:SetSnapToPixelGrid(false); ic:SetTexelSnappingBias(0) end
        ic:SetTexture(path)
        ic:SetVertexColor(c.r, c.g, c.b)
        ic:SetAlpha(0.85)
        PP.Size(ic, size, size)
        PP.Point(ic, "TOP", host, "TOP", 0, -26)
        return 26 + size
    end
end

-- Three small windows, after the Window Skins hero's: the game settings put
-- back (blue), EUI turned off (red, the larger centre one), the profiles kept
-- (green): the colors of the bullets under them.
local function UninstallArt(host)
    local PP = EllesmereUI.PanelPP
    local EG = EllesmereUI.ELLESMERE_GREEN
    local TILE_W, TILE_H, GAP, MID_Y = 124, 56, 14, 54
    local tiles = {
        { icon = ICONS .. "undo.png", w = 24, h = 24, c = BLUE },
        { icon = ICONS .. "power.png", w = 28, h = 28, c = WARN },
        -- The profiles glyph is wider than tall (52 x 37).
        { icon = ICONS .. "sidebar\\profiles-on.png", w = 32, h = 23, c = EG },
    }
    for i, t in ipairs(tiles) do
        local mid = i == 2
        local tile = CreateFrame("Frame", nil, host)
        tile:SetFrameLevel(host:GetFrameLevel() + 1)
        PP.Size(tile, TILE_W, mid and TILE_H + 12 or TILE_H)
        PP.Point(tile, "CENTER", host, "TOP", (i - 2) * (TILE_W + GAP), -MID_Y)
        local card = EllesmereUI.MakeRoundedCard(tile, mid and 0.16 or 0.10, 0.5, 6)
        card.accent:SetColorTexture(t.c.r, t.c.g, t.c.b, mid and 0.95 or 0.75)
        local ic = tile:CreateTexture(nil, "ARTWORK")
        if ic.SetSnapToPixelGrid then ic:SetSnapToPixelGrid(false); ic:SetTexelSnappingBias(0) end
        ic:SetTexture(t.icon)
        ic:SetVertexColor(t.c.r, t.c.g, t.c.b)
        ic:SetAlpha(mid and 0.95 or 0.7)
        PP.Size(ic, t.w, t.h)
        PP.Point(ic, "CENTER", tile, "CENTER", 0, -3)
    end
    return MID_Y + math.floor((TILE_H + 12) / 2)
end

-------------------------------------------------------------------------------
--  Global Settings > Reset Settings
-------------------------------------------------------------------------------
-- What a module card says its reset covers (its confirm says it in full).
local SCOPE_LINE = {
    profile   = "Your current profile",
    account   = "Every profile",
    character = "This character only",
}
local MIXED_LINE = "Profile and character settings"
local COLS, ROW_GAP = 3, 10

function _G._EUI_BuildResetSettingsPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local _, h
    local y = BuildHero(parent, yOffset, {
        art      = IconArt(ICONS .. "sync.png", 34, WARN),
        eyebrow  = EllesmereUI.L("RESET SETTINGS"),
        title    = EllesmereUI.L("Start Fresh"),
        desc     = EllesmereUI._IS_STANDALONE
            and EllesmereUI.L("Reset everything at once, or click a part below to reset only that one. Every reset asks you to confirm first, then reloads the UI.")
            or EllesmereUI.L("Reset everything at once, or click a module below to reset only that one. Every reset asks you to confirm first, then reloads the UI."),
        button   = "Reset ALL Settings",
        onClick  = ConfirmResetAll,
        footnote = EllesmereUI.L("Every profile on this account is deleted. Export any profile you want to keep first."),
    })
    y = y - 12

    -- Each module's own reset, under its sidebar group's name: equal cards,
    -- three to a line, the module's name over what its reset covers.
    for _, group in ipairs(EllesmereUI._ModuleResetGroups()) do
        _, h = W:SectionHeader(parent, EllesmereUI.L(group.label):upper(), y); y = y - h
        local entries = group.entries
        for i = 1, #entries, COLS do
            local cards = {}
            for j = i, math.min(i + COLS - 1, #entries) do
                local e = entries[j]
                cards[#cards + 1] = {
                    icon = ICONS .. "sync.png", title = e.name,
                    desc = e.mixed and MIXED_LINE or SCOPE_LINE[e.scope] or SCOPE_LINE.profile,
                    onClick = function() EllesmereUI._ConfirmModuleReset(e.key, e.name) end,
                }
            end
            y = EllesmereUI.BuildActionCardRow(parent, y, cards, { slots = COLS })
            y = y - ROW_GAP
        end
        y = y - 6
    end

    -- Framework contract: return the positive total content height.
    return math.abs(y) + 10
end

-------------------------------------------------------------------------------
--  Global Settings > Uninstall
-------------------------------------------------------------------------------
function _G._EUI_BuildUninstallPage(pageName, parent, yOffset)
    -- Optimize's graphics are not Uninstall's to put back: say so before the click.
    local gfx = EllesmereUIDB and EllesmereUIDB.gfxBackup ~= nil
    local y = BuildHero(parent, yOffset, {
        art     = UninstallArt,
        eyebrow = EllesmereUI.L("UNINSTALL"),
        title   = EllesmereUI.L("Uninstall EllesmereUI"),
        desc    = EllesmereUI._IS_STANDALONE
            and EllesmereUI.L("Use this before you delete the addon. Deleting it alone leaves the game settings it changed as they are.")
            or EllesmereUI.L("Turn EUI off cleanly, without leaving its changes behind in your game settings."),
        bullets = {
            { text = EllesmereUI.L("Puts back the game settings EUI changed"), color = BLUE },
            { text = EllesmereUI.L("Turns EUI off for every character, then reloads the UI"), color = WARN },
            { text = EllesmereUI.L("Keeps your profiles, so turning EUI back on brings everything back"), color = EllesmereUI.ELLESMERE_GREEN },
        },
        button       = "Uninstall EUI",
        onClick      = ConfirmUninstall,
        footnote     = gfx and EllesmereUI.L("Graphics changed by Optimize My FPS and Graphics stay as they are. To undo them, click Restore My Graphics Settings first.")
            or EllesmereUI.L("Nothing changes until you confirm."),
        footnoteWarn = gfx,
        center       = true,
    })
    -- Framework contract: return the positive total content height.
    return math.abs(y) + 10
end
