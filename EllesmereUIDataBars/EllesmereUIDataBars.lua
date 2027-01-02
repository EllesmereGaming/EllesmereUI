if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EllesmereUIDataBars: user-created multi-bar engine.
--
-- ENGINE FILE. Owns DB + fresh profile shape (bars array, monotonic never-reused
-- ids); shared infra (fonts, formatters, heartbeat, OOC deferral, frame pool, popup
-- helper, text fit cache); the owned rich tooltip (replaces every GameTooltip call
-- site); the layout solver (auto-fit px + pct weight partition of the remainder); the
-- bar factory (frame, theme -- eui atlas cover-fit / modern flat --, slots, per-block
-- background + hover overlay, teardown); the visibility runtime (multi-select engine
-- + legacy scalar fallback + per-bar mouseover poll proxies); unlock-mode
-- registration (one element per bar, key "EDB_<id>"); and the bar/block CRUD API on
-- `ns` consumed by the options file.
--
-- Block factories (clock, fps, ms, location, coords, gold, xprep, spec,
-- profession, travel, micromenu, currency, spacer) live in
-- Blocks\*.lua (one file per block, shared helpers in Blocks\Shared.lua) and
-- attach themselves to ns.BlockFactories.
--
-- API HANDOFF (everything the options file may call; nothing else):
--   ns.GetProfile() -> profile
--   ns.BarsInOrder() -> ordered array of barCfg (live table; read-only)
--   ns.GetBar(id) -> barCfg | nil
--   ns.CreateBar(templateKey) -> barCfg    "bottom"|"minimapc"|"microstrip"|"empty"
--   ns.DeleteBar(id)                       no confirm (UI confirms)
--   ns.RenameBar(id, name)
--   ns.ApplyBar(id)                        idempotent cfg -> runtime
--   ns.ApplyTheme(id)                      theme-only fast path
--   ns.RequestLayout(id)                   coalesced relayout
--   ns.RestartLayout(id)                   apply, content settling as at login
--   ns.AddBlock(barId, typeKey) -> blockCfg
--   ns.RemoveBlock(barId, blockId)
--   ns.MoveBlock(barId, blockId, delta)    delta = -1 | 1
--   ns.MoveBlockTo(barId, blockId, index)  drag-reorder commit (pre-removal index)
--   ns.BarSizingMode(barCfg) -> "auto" | "even"
--   ns.EnsureFillBlock(barCfg) -> fill block id (healed to last block)
--   ns.SetFillBlock(barId, blockId)
--   ns.SetCenterBlock(barId, blockId | nil)   Force Centered designation
--   ns.NormalizedShare(barCfg, blockId) -> number
--   ns.SolveLayout(barCfg, L, measureFn) -> segments (pure)
--   ns.GetLiveAutoLength(barId, blockId) -> px | nil
--   ns.BuildCurrencyList() -> values, order
--   ns.BuildLDBList() -> values, order      LibDataBroker sources, by name
--   ns.GetLDB() -> LibDataBroker-1.1 | nil
--   ns.LocationWidthMode(blockSettings) -> "auto" | "manual"
--   ns.LOC_MAX_WIDTH_DEFAULT               Manual-mode width before one is set
--   ns.BlockTextDynamic(blockType) -> r, g, b   state-driven Text Color swatch
--   ns.UpdateAllBarVisibility()
--   ns.MakePreviewBackdrop(host, themeCfg, showBorder)
--   ns.BLOCK_TYPES / ns.BLOCK_DEFAULTS / ns.EDB_VIS_CAPS / ns.EDGE_PAD
--
--  The calls that run the other way (options file -> runtime). Both are
--  defined from the options PLAYER_LOGIN handler, hence the nil guard at
--  their call sites:
--
--   ns.OpenBlockSettings(barId, blockId, settingKey)
--       a block whose empty state invites a click sends the player to the
--       control that fills it in: deep-links to the
--       "block:<blockId>:<settingKey>" click target the options page
--       registers for that row (see _edbClickTargets).
--   ns.OnBarLaidOut(barId)
--       called at the end of every layout pass of a bar: the options page's
--       preview strip re-solves from the block measurements that pass settled.

local ADDON_NAME, ns = ...
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewCombatQueue and EllesmereUI._Pool and EllesmereUI.RequestTimePlayed and EllesmereUI.FormatDuration and EllesmereUI.SetFontFamily and EllesmereUI.Chars and EllesmereUI.CharData and EllesmereUI.CharFieldMap and EllesmereUI.CharGUID and EllesmereUI.ClearCharField and EllesmereUI.ForgetCharField and EllesmereUI.Motion and EllesmereUI.HoldCountText and EllesmereUI.WriteCountText and EllesmereUI.ReleaseCountText and EllesmereUI.Gradient and EllesmereUI.RoundCorners and EllesmereUI.MakeTooltipLook and EllesmereUI.PaintTooltipLook and EllesmereUI.ShowTooltipFrame and EllesmereUI.HideTooltipFrame and EllesmereUI.TooltipFontScale and EllesmereUI.ShowContextMenu and EllesmereUI.ContextMenuOwner and EllesmereUI.CloseContextMenu and EllesmereUI.WithSurname and EllesmereUI.InvalidateMouseoverTarget and EllesmereUI.UnlockAnchorPlaces and EllesmereUI.GetOwnClassColor and EllesmereUI.OnClassColorChanged and EllesmereUI.Utf8Prefix and EllesmereUI.SPEC_ICON_FILES and EllesmereUI.BagClickMacro and EllesmereUI.BagsShown and EllesmereUI.FavoriteHearthPool and EllesmereUI.ForeverSpecGroupTalents) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard: a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (the Time Played block asks /played through RequestTimePlayed and formats through FormatDuration; the tooltip rows take font families through SetFontFamily; its per-character data is in the parent's roster: Chars, CharData, CharFieldMap, CharGUID, ClearCharField, ForgetCharField; the WoW Forever Dual Spec block reads both spec groups through ForeverSpecGroupTalents; Relaxed Animations eases the XP / Reputation and Profession bars through its Motion; the Modern background and the block backgrounds paint their gradients through its Gradient; a bar's and a block background's Corner Radius round through its RoundCorners; the Travel block's random hearthstone takes the Toy Box favorites first through FavoriteHearthPool; the Gold and Bags blocks press Blizzard's bag buttons through BagClickMacro and compare BagsShown; the Group Role and Loot Method blocks open their menus through ShowContextMenu, ContextMenuOwner and CloseContextMenu, and the Loot Method tooltip names the master looter through WithSurname; a bar whose hover eligibility changes drops the hover scan's kept answer through InvalidateMouseoverTarget; a linked bar resized in Unlock Mode asks UnlockAnchorPlaces whether its link gives it its place; Class Colored elements read GetOwnClassColor and repaint through OnClassColorChanged; the XP / Reputation block cuts a faction name by whole letters through Utf8Prefix; the Spec block draws the art SPEC_ICON_FILES lists)
EllesmereUI._ModuleNS[ADDON_NAME] = ns  -- LOD options files read this module ns via the registry
-- Relaxed Animations (EllesmereUI_Motion.lua): the engine's table on ns._motion,
-- nil while the feature is off; the XP / Reputation and Profession blocks test it.
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) ns._motion = v end
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))

local WB = EllesmereUI.Lite.NewAddon("EllesmereUIDataBars")
ns.WB = WB

-- Localized-ish string table shared with the Blocks\ files (ns.L).
local L = {
    LEFT_CLICK           = "|cffFFFFFFLeft Click:|r",
    RIGHT_CLICK          = "|cffFFFFFFRight Click:|r",
    MIDDLE_CLICK         = "|cffFFFFFFMiddle Click:|r",
    SHIFT_MIDDLE_CLICK   = "|cffFFFFFFShift + Middle Click:|r",
    SHIFT_LEFT_CLICK     = "|cffFFFFFFShift + Left Click:|r",
    SHIFT_RIGHT_CLICK    = "|cffFFFFFFShift + Right Click:|r",
    CTRL_LEFT_CLICK      = "|cffFFFFFFCtrl + Left Click:|r",
    CTRL_RIGHT_CLICK     = "|cffFFFFFFCtrl + Right Click:|r",
    CTRL_SHIFT_RIGHT_CLICK = "|cffFFFFFFCtrl + Shift + Right Click:|r",
    CTRL_ALT_LEFT_CLICK  = "|cffFFFFFFCtrl + Alt + Left Click a Name:|r",
    SHIFT_HOVER          = "|cffFFFFFFShift + Hover:|r",
    YOU_HAVE_MAIL        = "You've Got Mail!",
    SERVER_TIME          = "Server time",
    SAVED_INSTANCES      = "Saved Raid(s)",
    DAILY_RESET          = "Daily reset",
    WEEKLY_RESET         = "Weekly reset",
    TOGGLE_CALENDAR      = "Toggle Calendar",
    TOGGLE_CLOCK         = "Toggle Clock",
    RELOAD_UI            = "Reload UI",
    FPS                  = "FPS",
    HOME                 = "Home",
    WORLD                = "World",
    DOWNLOAD             = "Download",
    UPLOAD               = "Upload",
    KB_PER_SEC           = "KB/s",
    MEMORY_USAGE         = "Memory Usage",
    REFRESH_STATS        = "Refresh stats / print memory snapshot",
    FORCE_GC             = "Force garbage collection",
    GOLD                 = "Gold",
    SESSION              = "Session",
    EARNED               = "Earned",
    SPENT                = "Spent",
    PROFIT               = "Profit",
    DEFICIT              = "Deficit",
    TOTAL                = "Total",
    WOW_TOKEN            = "WoW Token",
    OPEN_BAGS            = "Open Bags",
    BAGS                 = "Bags",
    FREE                 = "Free",
    OPEN_CURRENCIES      = "Open Currencies",
    RESET_SESSION        = "Reset Session",
    RESET_ALL_DATA       = "Reset All Data",
    REMOVE_CHARACTER     = "Remove Character",
    SHOW_EVERY_CHARACTER = "Show Every Character",
    PLUS_N_MORE          = "+ %d more",
    TRAVEL_COOLDOWNS     = "Travel Cooldowns",
    HEARTHSTONE          = "Hearthstone",
    READY                = "Ready",
    ON_COOLDOWN          = "On Cooldown",
    MYTHIC_TELEPORTS     = "Mythic+ Teleports",
    USE_HEARTHSTONE      = "Use Hearthstone",
    OTHER_CHARACTERS     = "Other Characters",
    RANDOM_HEARTHSTONE   = "Random Hearthstone",
    RETURN_FROM_HOME     = "Return from Home",
    RETURN_AVAILABLE     = "Return available",
    HOME_ALLIANCE        = "Home (A)",
    HOME_HORDE           = "Home (H)",
    TRAVEL_ARCANTINA     = "Arcantina",
    TRAVEL_MOONGLADE     = "Moonglade",
    CURRENT_SPEC         = "Current Specialization",
    CHANGE_SPEC          = "Change Specialization",
    CHANGE_SPEC_SHORT    = "Change Spec",
    CHANGE_LOOT_SPEC     = "Change Loot Spec",
    OPEN_TALENTS         = "Open Talents",
    CANNOT_USE_COMBAT    = "Cannot Use While In Combat",
    COMBAT_STATUS        = "Combat Status",
    IN_COMBAT            = "In Combat",
    OUT_OF_COMBAT        = "Out of Combat",
    AUDIO                = "Audio",
    AUDIO_MASTER         = "Master",
    AUDIO_SFX            = "Sound Effects",
    AUDIO_MUSIC          = "Music",
    AUDIO_AMBIENCE       = "Ambience",
    AUDIO_DIALOG         = "Dialog",
    AUDIO_MUTE_HINT      = "Toggle Mute",
    AUDIO_SET_HINT       = "Set Volume",
    AUDIO_SCROLL_HINT    = "Adjust Volume",
    AUDIO_SHIFT_HINT     = "Hold Shift for 10% Steps",
    AUDIO_MUTED          = "Muted",
    SCROLL_WHEEL         = "|cffFFFFFFScroll:|r",
    DRAG_BAR             = "|cffFFFFFFDrag Bar:|r",
    CHANGE_LOADOUT       = "Change Loadout",
    OPEN_PROFESSION      = "Open Profession",
    OPEN_PROFESSION_BOOK = "Open Profession Book",
    START_CAMPFIRE       = "Start a Campfire",
    ACH_POINTS           = "Achievement Points",
    DELVE_JOURNEY        = "Delver's Journey",
    COMPANION_LEVEL      = "Companion Level",
    SELECT_CURRENCY      = "Select a currency",
    SELECT_PLUGIN        = "Select a plugin",
    OPEN_SETTINGS        = "Open Settings",
    CRESTS               = "Crests",
    SEASON_MAXIMUM       = "Current Season Maximum",
    ILVL                 = "ILVL",
    ITEM_LEVEL           = "Item Level",
    EQUIPPED             = "Equipped",
    PVP_ITEM_LEVEL       = "PvP Item Level",
    OPEN_CHARACTER       = "Open Character Sheet",
    WHISPER              = "Whisper",
    WHISPER_BNET         = "Whisper BNet",
    INVITE               = "Invite",
    NO_FRIENDS_ONLINE    = "No friends online",
    NOT_IN_GUILD         = "Not in a guild",
    TOGGLE_WORLD_MAP     = "Toggle World Map",
    SWITCH_TO_REP        = "Switch to Reputation",
    SWITCH_TO_XP         = "Switch to Experience",
    PROGRESS             = "Progress",
    RESTED               = "Rested",
}
ns.L = L

-- Upvalues
local _G                = _G
local CreateFrame       = CreateFrame
local UIParent          = UIParent
local InCombatLockdown  = InCombatLockdown
local C_Timer           = C_Timer
local pairs, ipairs     = pairs, ipairs
local type, select      = type, select
local pcall             = pcall
local wipe              = wipe
local format            = string.format
local tinsert, tremove  = table.insert, table.remove
local tconcat           = table.concat
local tsort             = table.sort
local floor             = math.floor
local max, min, abs     = math.max, math.min, math.abs

local PP = EllesmereUI.PP
-- A bar's Border Style (ns.ApplyBarBorderStyle) takes the bars' registry rows.
EllesmereUI.RegisterBorderDefaults("databars", EllesmereUI.BORDER_DEFAULTS_BARS)
-- The options page frame pool's table (made by the parent, filled in place when
-- the options addon loads it): read for its Gen at call time.
local POOL = EllesmereUI._Pool

local MEDIA = "Interface\\AddOns\\EllesmereUIDataBars\\media\\"
ns.MEDIA = MEDIA
-- The suite's shared micro menu art (EllesmereUI\media\micromenu\), also used by
-- Quickdraw: the micro menu, bags, gold, location, item level, stats and Great
-- Vault icons.
ns.MICROMENU_MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\micromenu\\"

-------------------------------------------------------------------------------
--  Defaults (fresh profile shape; the old single-bar keys are abandoned)
-------------------------------------------------------------------------------
local defaults = {
    profile = {
        nextBarId  = 0,   -- monotonic bar id counter; only ever incremented
        bars       = {},  -- ordered array of barCfg
    },
}

-------------------------------------------------------------------------------
--  Block type registry
-------------------------------------------------------------------------------
ns.BLOCK_TYPES = {
    { key = "clock",      label = "Clock" },
    { key = "fps",        label = "FPS" },
    { key = "ms",         label = "Latency" },
    { key = "location",   label = "Location" },
    { key = "coords",     label = "Coordinates" },
    { key = "gold",       label = "Gold" },
    { key = "bags",       label = "Bags" },
    { key = "durability", label = "Durability" },
    { key = "combat",     label = "Combat Status" },
    { key = "xprep",      label = "XP / Reputation Bar" },
    { key = "spec",       label = "Spec & Loot Spec" },
    { key = "profession", label = "Professions" },
    { key = "profession2", label = "Secondary Professions" },
    { key = "travel",     label = "Travel Cooldowns" },
    { key = "micromenu",  label = "Micro Menu" },
    { key = "currency",   label = "Currency" },
    { key = "crests",     label = "Crests" },
    { key = "ilvl",       label = "Item Level" },
    { key = "greatvault", label = "Great Vault" },
    { key = "mplussummary", label = "M+ Summary",
      available = function() return EllesmereUI._MythicRuns ~= nil end },
    { key = "timeplayed", label = "Time Played" },
    { key = "audio",      label = "Audio" },
    { key = "ldb",        label = "Broker Plugin" },
    { key = "spacer",     label = "Spacer" },
}

-- The types the picker offers: one with available() only while it answers
-- true (M+ Summary needs Mythic+ Tools loaded). Asked when the picker is built,
-- after login, once every module has loaded. A bar saved with one keeps it.
function ns.OfferedBlockTypes()
    local out = {}
    for _, t in ipairs(ns.BLOCK_TYPES) do
        if not t.available or t.available() then out[#out + 1] = t end
    end
    return out
end

ns.BLOCK_DEFAULTS = {
    clock      = { localTime = true, twentyFour = true, showMail = true, showResting = true, fontSizeClock = nil, fontSizeInfo = nil },
    fps        = {},
    ms         = { showIcon = false },
    -- widthMode/maxWidth deliberately unset: "auto" is the resolved default
    -- (ns.LocationWidthMode); nil maxWidth marks the width as never chosen,
    -- which the options page pulses about.
    location   = { showIcon = true, showSubZone = true },
    coords     = { showIcon = true, precision = 0, hideInInstance = true },
    gold       = { showIcons = true, showBagSpace = false, showSmall = false, coinIcons = false, abbreviate = false, forceEnglishUnits = false },
    bags       = { showIcon = true, value = "free", reagent = false, lowThreshold = 0 },
    durability = { showIcon = true, showRepairCost = false },
    combat     = { onlyInCombat = false },
    xprep      = { mode = "auto" },
    spec       = { showLoadout = true, useUppercase = false },
    profession = {},
    profession2 = {},
    travel     = { randomizeHs = true },
    micromenu  = { disableBlizzardMicroMenu = false, hideSocialText = false, mainMenuSpacing = 4, iconSpacing = 2,
                   menu = true, guild = true, social = true, char = true, spell = true, ach = true, quest = true, lfg = true,
                   pvp = true, housing = true, journal = true, pet = true, shop = true, help = true },
    currency   = { currencyId = nil, showIcon = true, showDescription = true },
    -- t1..t5 are TIER slots, not currency ids: a season swap replaces the ids
    -- in Blocks\Shared.lua (CRESTS) and the player's checklist selection still applies.
    crests     = { t1 = true, t2 = true, t3 = true, t4 = true, t5 = true,
                   showIcons = true, separator = "slash", showSeasonProgress = false,
                   hideEmpty = false, reverse = false },
    ilvl       = { prefix = "short", value = "equipped", precision = 0 },
    greatvault = {},
    mplussummary = { hideWhenEmpty = false },
    timeplayed = { alwaysTotal = false },
    audio      = { channel = "master" },
    -- Broker plugin: one block type for every LibDataBroker data source, picked
    -- by name (source). stripColors defaults ON -- broker text arrives full of
    -- the plugin's own |cff.. codes, which would silently beat this block's Text
    -- Color and its accent hover. maxWidth nil = size from the live string.
    ldb        = { source = nil, showIcon = true, showLabel = false, showText = true,
                   stripColors = true, maxWidth = nil },
    spacer     = {},
}

-- Factories are registered by Blocks\*.lua.
ns.BlockFactories = {}

-- WoW Forever has no Great Vault, no season crests, no Mythic+ Tools runs and
-- one spec per class with nothing to switch: those blocks leave the picker
-- (BLOCK_TYPES), the add path refuses them (no default, so the Bottom Info Bar
-- template skips its spec block) and their Blocks\*.lua files return before
-- registering a factory, so a bar saved with one shows an empty slot there
-- instead of erroring. Dual Spec (its two talent groups) takes the Spec block's
-- place, after XP / Reputation.
if EllesmereUI.IS_FOREVER then
    local FOREVER_OFF = { greatvault = true, crests = true, spec = true, mplussummary = true }
    table.insert(ns.BLOCK_TYPES, #ns.BLOCK_TYPES, { key = "supplies", label = "Class Resources" })
    ns.BLOCK_DEFAULTS.supplies = { showIcon = true }
    for i, t in ipairs(ns.BLOCK_TYPES) do
        if t.key == "xprep" then
            table.insert(ns.BLOCK_TYPES, i + 1, { key = "dualspec", label = "Dual Spec" })
            break
        end
    end
    ns.BLOCK_DEFAULTS.dualspec = { showIcon = true }
    -- Loot Method: retail fixes the method by content, so only here.
    table.insert(ns.BLOCK_TYPES, #ns.BLOCK_TYPES, { key = "lootmethod", label = "Loot Method" })
    ns.BLOCK_DEFAULTS.lootmethod = { showIcon = true, hideSolo = false }
    for i = #ns.BLOCK_TYPES, 1, -1 do
        if FOREVER_OFF[ns.BLOCK_TYPES[i].key] then table.remove(ns.BLOCK_TYPES, i) end
    end
    for key in pairs(FOREVER_OFF) do ns.BLOCK_DEFAULTS[key] = nil end
end
-- Group Role, on both clients, ahead of the spacer.
table.insert(ns.BLOCK_TYPES, #ns.BLOCK_TYPES, { key = "role", label = "Group Role" })
ns.BLOCK_DEFAULTS.role = { showIcon = true, hideSolo = false }

local DeepCopy = EllesmereUI.Lite.DeepCopy

-------------------------------------------------------------------------------
--  Profile access
-------------------------------------------------------------------------------
function ns.GetProfile()
    return WB.db and WB.db.profile
end

function ns.BarsInOrder()
    local profile = ns.GetProfile()
    if profile then return profile.bars end
    return {}
end

function ns.GetBar(id)
    local profile = ns.GetProfile()
    if not profile then return nil end
    local bars = profile.bars
    for i = 1, #bars do
        if bars[i].id == id then return bars[i] end
    end
    return nil
end

local function GetBlock(barCfg, blockId)
    if not barCfg then return nil end
    for i = 1, #barCfg.blocks do
        if barCfg.blocks[i].id == blockId then return barCfg.blocks[i], i end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Fonts
-------------------------------------------------------------------------------
-- family: the text can show other players' writing (the tooltip rows that list
-- friends and guild members with their names and notes). It takes a font family
-- (EllesmereUI.SetFontFamily): Cyrillic, Korean and Chinese letters draw in the
-- client's own faces. Every font write to such a string passes family.
function ns.SetFont(fs, size, barCfg, family)
    if not (fs and fs.SetFont) then return end
    local path  = EllesmereUI.GetFontPath("dataBars")
    local flags = EllesmereUI.GetFontOutlineFlag()
    local scale = 100
    if barCfg and barCfg.fontScale then scale = barCfg.fontScale end
    local sz = max(6, floor((size or 11) * scale / 100 + 0.5))
    local useShadow = flags == "" and EllesmereUI.GetFontUseShadow()
    if family then
        -- The family carries the drop shadow.
        EllesmereUI.SetFontFamily(fs, path, sz, flags, useShadow and true or false)
        return
    end
    -- SetShadowOffset does not render on 12.x; shadows must ride a FontObject.
    -- Prime BEFORE SetFont -- the inherited shadow survives the typeface call.
    EllesmereUI.PrimeFontShadow(fs, useShadow and true or false)
    fs:SetFont(path, sz, flags)
end

function ns.GetAccent()
    if EllesmereUI.GetAccentColor then
        return EllesmereUI.GetAccentColor()
    end
    local theme = EllesmereUI.ELLESMERE_GREEN
    if theme then return theme.r, theme.g, theme.b end
    return 0.047, 0.824, 0.616
end

-- Color gradient (bad -> caution -> good)
function ns.SlowColorGradient(perc)
    perc = max(0, min(1, perc))
    local function smoothstep(t) return t * t * (3 - 2 * t) end
    if perc < 0.5 then
        local t = smoothstep(perc * 2)
        return 1, t, 0.08 * (1 - t)
    else
        local t = smoothstep((perc - 0.5) * 2)
        return 1, 1, t
    end
end

-- Snap a measurement to an even whole pixel, min 2 (text height rounding).
function ns.SnapToPixelGrid(v)
    local r = floor((v or 0) + 0.5)
    return max(2, r + (r % 2))
end

-------------------------------------------------------------------------------
--  Money / time formatting (pure)
-------------------------------------------------------------------------------
local DENOMINATIONS = {
    { divisor = 10000, symbol = GOLD_AMOUNT_SYMBOL,   color = "|cffe2ac7a" },  -- E2AC7A (user-set; do not "restore" to ffd700)
    { divisor = 100,   symbol = SILVER_AMOUNT_SYMBOL, color = "|cffc7c7cf" },
    { divisor = 1,     symbol = COPPER_AMOUNT_SYMBOL, color = "|cffed8a3f" },  -- copper-orange
}

-- Coin textures, one per denomination. ":0:0:2:0" is Blizzard's own
-- GetCoinTextureString sizing: 0 height inherits the font, so icons follow the
-- bar's/tooltip's text size. Split per coin on purpose -- GetCoinTextureString welds
-- all three into one string, which cannot be laid out in aligned columns.
local COIN_TEX = {
    "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
    "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
    "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
-- Coin Icons as drawn: Colorblind Mode takes priority and shows the letters.
function ns.CoinIconsShown(coinIcons)
    return coinIcons and not C_CVar.GetCVarBool("colorblindMode")
end
-- Trailer for denomination i: coin texture when Coin Icons is on, else the localized
-- suffix letter (colored on request). Every money renderer routes through this so Coin
-- Icons/Coin Colored/Show Silver&Copper compose identically everywhere --
-- GetCoinTextureString can't, it always emits all three coins welded into one string.
local function CoinMarker(i, coinIcons, coloured)
    if ns.CoinIconsShown(coinIcons) then return COIN_TEX[i] end
    local d = DENOMINATIONS[i]
    if coloured then return d.color .. d.symbol .. "|r" end
    return d.symbol
end

-- Gold abbreviation (SI units): 284208 -> "284.2K". The breakpoint table and
-- any locale-specific algorithm (e.g. CJK wan/yi grouping) live in the
-- shared EllesmereUI_NumberFormat.lua, so every module abbreviates the same way.
local function GoldDisplay(val, abbreviate, forceEnglish)
    if abbreviate then return EllesmereUI.AbbreviateNumberFixed(val, forceEnglish) end
    return BreakUpLargeNumbers and BreakUpLargeNumbers(val) or tostring(val)
end

-- Money split per denomination: one token per coin, so callers can align them
-- in columns (tooltip) or separate lines (vertical bar) -- a single formatted
-- string can't, since the proportional font makes "9g" and "1 234g" different
-- widths and everything after the first drifts. Buffer is reused;
-- Tip_AddColumns copies it, so one buffer serves all rows. Silver and copper
-- follow showSmall, and always come while there is no gold, as in FormatMoney
-- (an amount under 1 gold never reads a bare 0g).
local _moneyTokens = {}

function ns.MoneyTokens(amount, showSmall, coinIcons, coloured, abbreviate, forceEnglish)
    amount = floor(abs(amount or 0))
    wipe(_moneyTokens)
    local gold = floor(amount / DENOMINATIONS[1].divisor)
    _moneyTokens[1] = GoldDisplay(gold, abbreviate, forceEnglish) .. CoinMarker(1, coinIcons, coloured)
    if showSmall ~= false or gold == 0 then
        local silver = floor((amount % DENOMINATIONS[1].divisor) / DENOMINATIONS[2].divisor)
        _moneyTokens[2] = silver .. CoinMarker(2, coinIcons, coloured)
        _moneyTokens[3] = (amount % DENOMINATIONS[2].divisor) .. CoinMarker(3, coinIcons, coloured)
    end
    return _moneyTokens
end

function ns.FormatMoney(amount, useColors, showSmall, coinIcons, abbreviate, forceEnglish)
    amount = floor(abs(amount or 0))
    local coloured = useColors ~= false
    -- At most three parts, joined by a space as they come: no table per call
    -- (Relaxed Animations' gold count formats every frame).
    local out, foundGold = nil, false
    for i, denom in ipairs(DENOMINATIONS) do
        local val = floor(amount / denom.divisor)
        amount = amount % denom.divisor
        local part
        if i == 1 and val > 0 then
            foundGold = true
            part = GoldDisplay(val, abbreviate, forceEnglish) .. CoinMarker(i, coinIcons, coloured)
        elseif i > 1 and (not foundGold or showSmall ~= false) and (val > 0 or (i == 3 and out == nil)) then
            part = val .. CoinMarker(i, coinIcons, coloured)
        end
        if part then out = out and (out .. " " .. part) or part end
    end
    if out == nil then
        return "0" .. CoinMarker(3, coinIcons, coloured)
    end
    return out
end

-- Reset countdowns for the clock tooltip. SecondsToTime is the client's own duration
-- formatter, so units come out localized. Same call the Minimap module
-- (EUI_Minimap_Tooltips.lua) makes for the weekly reset, so both render identically.
-- Seconds are suppressed above a minute (3 units already covers "2d 5h 30m"); below a
-- minute they're all that's left, so suppressing them there would return "".
function ns.FormatTimeLeft(seconds)
    seconds = floor(seconds or 0)
    return SecondsToTime(seconds, seconds >= 60, nil, 3)
end

function ns.FormatCooldown(cd)
    if cd <= 0 then return nil end
    cd = floor(cd)
    if cd >= 3600 then
        return format("%d:%02d:%02d", floor(cd / 3600), floor(cd % 3600 / 60), cd % 60)
    end
    return format("%d:%02d", floor(cd / 60), cd % 60)
end

function ns.GetFPSSuffix() local s = FPS_ABBR; if s then return s end return " fps" end
function ns.GetMSSuffix()  local s = MILLISECONDS_ABBR; if s then return s end return " ms" end

-------------------------------------------------------------------------------
--  Combat deferral (last caller per key wins; runs on regen)
-------------------------------------------------------------------------------
function ns.DeferUntilOOC(key, fn)
    if not InCombatLockdown() then fn(); return end
    ns.CombatQueue.Defer(key, fn)
end

-------------------------------------------------------------------------------
--  Shared 1-second heartbeat. Ticker exists only while listeners exist.
--  Keys are instance-scoped ("clock:EDB3_2") so two blocks never collide.
-------------------------------------------------------------------------------
do
    local listeners = {}
    local ticker
    function ns.RegisterHeartbeat(key, fn)
        listeners[key] = fn
        if not ticker then
            ticker = C_Timer.NewTicker(1, function()
                -- Isolate listeners: one erroring block must not starve the rest.
                for _, callback in pairs(listeners) do
                    local ok, err = pcall(callback)
                    if not ok then geterrorhandler()(err) end
                end
            end)
        end
    end
    function ns.UnregisterHeartbeat(key)
        listeners[key] = nil
        if ticker and next(listeners) == nil then
            ticker:Cancel()
            ticker = nil
        end
    end
end

-------------------------------------------------------------------------------
--  Frame pool (popup rows). Per-instance pools are built with this too.
-------------------------------------------------------------------------------
function ns.CreateFramePool(frameType, parent, template)
    local pool = { _type = frameType, _parent = parent, _template = template }
    pool._active = {}
    pool._inactive = {}

    function pool:Acquire()
        local f = tremove(self._inactive)
        if not f then
            f = CreateFrame(self._type, nil, self._parent, self._template)
        end
        f:SetParent(self._parent)
        f:Show()
        self._active[#self._active + 1] = f
        return f
    end

    local function ResetPooledFrame(f)
        if not f then return end
        f:Hide()
        f:ClearAllPoints()
        f:SetParent(pool._parent)
        f:SetAlpha(1)
        f:SetScale(1)
        f:SetWidth(1)
        f:SetHeight(1)
        f:EnableMouse(false)
        f:RegisterForClicks()
        f:SetScript("OnEnter", nil)
        f:SetScript("OnLeave", nil)
        f:SetScript("OnClick", nil)
        f:SetScript("OnMouseDown", nil)
        f:SetScript("OnMouseUp", nil)
        f:SetScript("OnUpdate", nil)
        f:SetScript("OnShow", nil)
        f:SetScript("OnHide", nil)
        if f.GetNormalTexture and f:GetNormalTexture() and f:GetNormalTexture().SetTexture then f:GetNormalTexture():SetTexture(nil) end
        if f.GetPushedTexture and f:GetPushedTexture() and f:GetPushedTexture().SetTexture then f:GetPushedTexture():SetTexture(nil) end
        if f.GetHighlightTexture and f:GetHighlightTexture() and f:GetHighlightTexture().SetTexture then f:GetHighlightTexture():SetTexture(nil) end
        if f.GetDisabledTexture and f:GetDisabledTexture() and f:GetDisabledTexture().SetTexture then f:GetDisabledTexture():SetTexture(nil) end
        if f.GetCheckedTexture and f:GetCheckedTexture() and f:GetCheckedTexture().SetTexture then f:GetCheckedTexture():SetTexture(nil) end
        if f.SetButtonState then f:SetButtonState("NORMAL") end
        if f.SetChecked then f:SetChecked(false) end
        if f.SetText then f:SetText("") end
        if f.SetAttribute then
            pcall(f.SetAttribute, f, "type", nil)
            pcall(f.SetAttribute, f, "macrotext", nil)
            pcall(f.SetAttribute, f, "clickbutton", nil)
        end
        if f.GetNumRegions then
            -- select() avoids allocating a throwaway table per released frame.
            for i = 1, f:GetNumRegions() do
                local r = select(i, f:GetRegions())
                if r and r.Hide then r:Hide() end
                if r and r.SetAlpha then r:SetAlpha(1) end
                if r and r.ClearAllPoints then r:ClearAllPoints() end
                if r and r.SetText then r:SetText("") end
                if r and r.SetTexture then r:SetTexture(nil) end
                if r and r.SetVertexColor then r:SetVertexColor(1, 1, 1, 1) end
                if r and r.SetTexCoord then r:SetTexCoord(0, 1, 0, 1) end
            end
        end
    end

    function pool:ReleaseAll()
        for i = #self._active, 1, -1 do
            local f = tremove(self._active, i)
            ResetPooledFrame(f)
            self._inactive[#self._inactive + 1] = f
        end
    end

    return pool
end

-------------------------------------------------------------------------------
--  Popup helper: single shared click-catcher closes whichever popup is open.
--  True singleton by design (only one popup open app-wide at a time).
-------------------------------------------------------------------------------
do
    local sharedClickCatcher
    local activePopup

    local function GetClickCatcher()
        if not sharedClickCatcher then
            sharedClickCatcher = CreateFrame("Button", nil, UIParent)
            sharedClickCatcher:SetAllPoints(UIParent)
            sharedClickCatcher:SetFrameStrata("DIALOG")
            sharedClickCatcher:SetFrameLevel(100)
            sharedClickCatcher:Hide()
            sharedClickCatcher:EnableMouse(true)
            sharedClickCatcher:RegisterForClicks("AnyDown", "AnyUp")
            sharedClickCatcher:SetScript("OnClick", function()
                if activePopup and activePopup:IsShown() then activePopup:Hide() end
            end)
        end
        return sharedClickCatcher
    end

    function ns.CreatePopupFrame(parent)
        -- The tooltip look, as ns.Tip_*'s EnsureTip (the game tooltip's while
        -- Blizzard Skins+ reskins it), NOT Blizzard's TooltipBackdropTemplate:
        -- it must match every other tip. Painted at every show, after the
        -- caller sized and placed the popup.
        local popup = CreateFrame("Frame", nil, UIParent)
        EllesmereUI.MakeTooltipLook(popup)
        popup:SetFrameStrata("TOOLTIP")
        popup:SetClampedToScreen(true)
        popup:Hide()
        popup:EnableKeyboard(false)
        popup:SetToplevel(true)

        local cc = GetClickCatcher()
        popup._wbClickCatcher = cc
        popup:SetFrameLevel(cc:GetFrameLevel() + 10)
        popup:SetScript("OnShow", function(self)
            EllesmereUI.PaintTooltipLook(self)
            activePopup = self
            local catcher = self._wbClickCatcher
            -- Hover-driven popups dismiss on mouse-leave instead; arming the
            -- full-screen catcher for them would eat unrelated clicks.
            if catcher and not self._wbNoCatcher then
                catcher:ClearAllPoints()
                catcher:SetAllPoints(UIParent)
                catcher:Show()
                catcher:SetFrameStrata(self:GetFrameStrata())
                catcher:SetFrameLevel(max(1, self:GetFrameLevel() - 1))
            end
        end)
        popup:SetScript("OnHide", function(self)
            if activePopup == self then activePopup = nil end
            local catcher = self._wbClickCatcher
            if catcher and (not activePopup or not activePopup:IsShown()) then catcher:Hide() end
            if self._wbOnHide then self:_wbOnHide() end
        end)
        return popup
    end
end

-------------------------------------------------------------------------------
--  Text fitting helpers + fit cache
-------------------------------------------------------------------------------
function ns.SetWrappedText(fs, width, justify)
    if not fs then return end
    fs:SetWidth(max(1, width or 1))
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(true) end
    if fs.SetJustifyH then fs:SetJustifyH(justify or "CENTER") end
end

function ns.ResetInlineText(fs, justify)
    if not fs then return end
    fs:SetWidth(0)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
    if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
end

local _fitCache, _fitCacheCount = {}, 0
local _measureFS
local _fitKeyParts = {}

function ns.MeasureFS()
    if not _measureFS and UIParent then
        _measureFS = UIParent:CreateFontString(nil, "OVERLAY")
    end
    return _measureFS
end

-- FitFontToLines: largest font size in [minSize..startSize] at which every
-- line fits within maxWidth. Cache key includes the bar's font scale so two
-- bars at different scales never share entries.
function ns.FitFontToLines(lines, startSize, minSize, maxWidth, barCfg)
    local fs = ns.MeasureFS()
    if not fs then return startSize end
    local width = max(1, maxWidth or 1)
    local start = startSize or 14
    local floorSize = minSize or max(8, start - 6)
    local scale = 100
    if barCfg and barCfg.fontScale then scale = barCfg.fontScale end

    wipe(_fitKeyParts)
    _fitKeyParts[1] = start; _fitKeyParts[2] = floorSize; _fitKeyParts[3] = width; _fitKeyParts[4] = scale
    for i, line in ipairs(lines or {}) do _fitKeyParts[i + 4] = line or "" end
    local cacheKey = tconcat(_fitKeyParts, "\1")
    local cached = _fitCache[cacheKey]
    if cached then return cached end

    for size = start, floorSize, -1 do
        ns.SetFont(fs, size, barCfg)
        local widest = 0
        for _, line in ipairs(lines or {}) do
            fs:SetText(line or "")
            local w = fs:GetStringWidth() or 0
            if w > widest then widest = w end
        end
        if widest <= width then
            if _fitCacheCount > 200 then _fitCache = {}; _fitCacheCount = 0 end
            _fitCache[cacheKey] = size
            _fitCacheCount = _fitCacheCount + 1
            return size
        end
    end
    if _fitCacheCount > 200 then _fitCache = {}; _fitCacheCount = 0 end
    _fitCache[cacheKey] = floorSize
    _fitCacheCount = _fitCacheCount + 1
    return floorSize
end

function ns.WipeFitCache()
    _fitCache = {}
    _fitCacheCount = 0
end

-------------------------------------------------------------------------------
--  Owned rich tooltip (single frame, pooled FontStrings, two columns)
--  Replaces every GameTooltip site in the old module code.
-------------------------------------------------------------------------------
do
    local tip
    local owner
    local rows = {}       -- rows[i] = { left = fs, right = fs, cols = { fs, ... } }
    local data = {}       -- data[i] = { l, r, lr, lg, lb, rr, rg, rb }
    local dataCount = 0
    local colW = {}       -- per-Tip_Show widest token per sub-column
    local PAD = 10
    local ROW_GAP = 3
    local COL_GAP = 18
    local TOKEN_GAP = 8
    local FONT_SIZE = 12
    -- TOOLTIP strata orders purely by frame level, and a frame created straight
    -- under UIParent starts at the bottom of it -- so a plain level let other
    -- tooltips (e.g. a unit tooltip through a bar block) draw over this one.
    -- Sit far above Blizzard's tooltips; overlay hosts stack on top (Tip_Show).
    local TIP_LEVEL = 900

    -- Interactive rows: secure spell buttons overlaid on action rows
    -- (Tip_AddActionDouble). SecureActionButtonTemplate, type="spell" fed a
    -- STATIC INTEGER spellID, attributes written OOC only (same contract as
    -- the QoL teleport prompt). Buttons live on a secure host under UIParent
    -- whose visibility driver yanks them the instant lockdown starts (covers
    -- a tip left open across a pull); the tip keeps no protected children, so
    -- Tip_Hide stays combat-legal. Keep-alive poll lets the cursor travel off
    -- the owner onto the tip to click a row without it closing.
    local actionPool = {}
    local activeActions = 0
    local actionHost           -- secure container, built with the first button
    local actionsDirty = false -- a teardown landed in combat; regen finishes it
    local interactive = false
    -- Caller-forced interactive mode (Tip_MarkInteractive): hover-persistent
    -- even when the shown tip has zero clickable rows. Reset per Tip_Begin.
    local forceInteractive = false
    local keepAlive

    -- Plain clickable rows: an insecure Button overlay running a Lua callback
    -- on click (Tip_AddClickable). Used by social/guild member lists, whose
    -- actions (whisper, invite, BNet whisper) are all UNPROTECTED -- unlike
    -- the spell pool above, no secure host or combat handling needed; free
    -- to create/configure in or out of combat.
    local clickPool = {}
    local activeClicks = 0
    -- Row the last Tip_AddClickable/Tip_AddClickableColumns call added: 0 when
    -- that add was dropped or any other row was added since. The only row
    -- Tip_SetRowWheel may attach to.
    local clickRow = 0

    local function EnsureTip()
        if tip then return tip end
        tip = CreateFrame("Frame", "EllesmereUIDataBarsTip", UIParent)
        tip:SetFrameStrata("TOOLTIP")
        tip:SetFrameLevel(TIP_LEVEL)
        tip:SetClampedToScreen(true)
        -- Wheel sink: Tip_Show enables it only while a row takes the wheel, so the
        -- gaps between those rows never scroll the camera. Off until then.
        tip:SetScript("OnMouseWheel", function() end)
        tip:EnableMouseWheel(false)
        tip:Hide()
        -- The tooltip look (the game tooltip's while Blizzard Skins+ reskins it);
        -- shown and hidden through the parent's tooltip helpers, at once with
        -- Relaxed Animations off, faded with it on.
        EllesmereUI.MakeTooltipLook(tip)
        return tip
    end

    local function EnsureRow(i)
        local row = rows[i]
        if not row then
            row = {}
            row.left = tip:CreateFontString(nil, "OVERLAY")
            row.right = tip:CreateFontString(nil, "OVERLAY")
            row.cols = {}
            rows[i] = row
        end
        return row
    end

    local function EnsureCol(row, c)
        local fs = row.cols[c]
        if not fs then
            fs = tip:CreateFontString(nil, "OVERLAY")
            row.cols[c] = fs
        end
        return fs
    end

    -- Pooled rows: a row reused with fewer/no sub-columns must not leave
    -- the previous show's token FontStrings on screen.
    local function HideCols(row, from)
        for c = from, #row.cols do row.cols[c]:Hide() end
    end

    -- Hide/detach every overlay button. PROTECTED (SecureActionButtonTemplate),
    -- so OOC-only: a mid-combat teardown sets the dirty flag and the host's
    -- regen handler finishes it (state driver already pulled the host off
    -- screen, so nothing stays clickable meanwhile).
    local function HideActionButtons()
        if activeActions == 0 and not actionsDirty then return end
        if InCombatLockdown() then actionsDirty = true; return end
        actionsDirty = false
        for i = 1, #actionPool do
            local b = actionPool[i]
            b:Hide()
            b:ClearAllPoints()
            b:SetScript("OnEnter", nil)
            b:SetScript("OnLeave", nil)
        end
        activeActions = 0
    end

    local function EnsureActionHost()
        if actionHost then return actionHost end
        actionHost = CreateFrame("Frame", "EllesmereUIDataBarsTipActions", UIParent, "SecureHandlerStateTemplate")
        actionHost:SetFrameStrata("TOOLTIP")
        actionHost:SetFrameLevel(TIP_LEVEL + 10)
        actionHost:SetAllPoints(tip)
        -- No clickable overlays in combat, ever: the driver hides the host
        -- securely the instant lockdown starts and re-shows it on regen for
        -- the next out-of-combat tip.
        RegisterStateDriver(actionHost, "visibility", "[combat] hide; show")
        local regen = CreateFrame("Frame")
        regen:RegisterEvent("PLAYER_REGEN_ENABLED")
        regen:RegisterEvent("PLAYER_REGEN_DISABLED")
        regen:SetScript("OnEvent", function(_, event)
            if event == "PLAYER_REGEN_ENABLED" then
                if actionsDirty then HideActionButtons() end
                return
            end
            -- REGEN_DISABLED: InCombatLockdown() reports true already, but
            -- protected-frame writes are still legal until this handler returns. A
            -- protected frame left anchored would block tip:SetSize() all fight, firing
            -- ADDON_ACTION_BLOCKED on any plain tooltip hover. Sever the anchor now;
            -- next OOC Tip_Show re-attaches the host.
            actionsDirty = false
            for i = 1, #actionPool do
                local b = actionPool[i]
                b:Hide()
                b:ClearAllPoints()
                b:SetScript("OnEnter", nil)
                b:SetScript("OnLeave", nil)
            end
            activeActions = 0
            actionHost:ClearAllPoints()
        end)
        return actionHost
    end

    -- Grow-only pool; buttons configured fresh each Tip_Show. Creation/
    -- reconfiguration only run OOC (overlay build is combat-skipped), so
    -- secure attribute writes are always legal. House style: white 0.10
    -- wash on hover, HIGHLIGHT layer, no scripts -- shared by both overlay
    -- pools so the two clickable-row kinds always look identical.
    local function AddRowHighlight(b)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.10)
    end

    local function AcquireActionButton()
        activeActions = activeActions + 1
        local b = actionPool[activeActions]
        if not b then
            b = CreateFrame("Button", nil, EnsureActionHost(), "SecureActionButtonTemplate")
            b:SetFrameLevel(TIP_LEVEL + 10)
            b:EnableMouse(true)
            -- AnyUp only + useOnKeyDown=false: registering both click phases lets
            -- ActionButtonUseKeyDown fire the cast twice, and the second press
            -- cancels the cast the first started (same rule as the travel
            -- block's hearth button).
            b:RegisterForClicks("AnyUp")
            b:SetAttribute("useOnKeyDown", false)
            AddRowHighlight(b)
            -- Default type; the overlay build swaps type/payload per row
            -- (spell rows and toy rows share this pool).
            b:SetAttribute("type", "spell")
            -- Static handler, installed once; pooled reuse only swaps the
            -- action attributes and the hover recolor scripts.
            b:HookScript("PostClick", function() ns.Tip_Hide() end)
            actionPool[activeActions] = b
        end
        return b
    end

    -- Insecure clickable pool (social/guild rows): callbacks call unprotected
    -- functions only, so no secure host or combat handling needed -- buttons
    -- build/click in any lockdown state.
    local function HideClickButtons()
        if activeClicks == 0 then return end
        for i = 1, #clickPool do
            local b = clickPool[i]
            b:Hide()
            b:ClearAllPoints()
            b:SetScript("OnClick", nil)
            b:SetScript("OnEnter", nil)
            b:SetScript("OnLeave", nil)
            b:SetScript("OnMouseWheel", nil)
            b:EnableMouseWheel(false)
        end
        activeClicks = 0
    end

    -- Grow-only pool; buttons parent to the tip (riding its strata/clamping)
    -- and sit above its FontStrings so the overlay wins hit testing.
    local function AcquireClickButton()
        activeClicks = activeClicks + 1
        local b = clickPool[activeClicks]
        if not b then
            b = CreateFrame("Button", nil, EnsureTip())
            b:SetFrameLevel(tip:GetFrameLevel() + 5)
            b:EnableMouse(true)
            b:RegisterForClicks("AnyUp")
            AddRowHighlight(b)
            clickPool[activeClicks] = b
        end
        return b
    end

    -- Lay an overlay button over row i and wire its hover affordance. Shared by
    -- both secure action rows and insecure clickable ones -- to the player
    -- they're the same thing, an interactive tooltip row. The accent recolor
    -- only shows if the row's left text carries no embedded |c..|r codes.
    local function PlaceRowOverlay(b, i, innerW)
        local d, row = data[i], rows[i]
        -- Re-stated per placement, not just at creation: the tip's level can
        -- rise on any Tip_Show, and a pooled button keeping the old base
        -- would sink under the background. Never lowered.
        local want = tip:GetFrameLevel() + 5
        if b:GetFrameLevel() < want then b:SetFrameLevel(want) end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", tip, "TOPLEFT", PAD, d._y)
        b:SetSize(max(1, innerW), max(1, d._h))
        local ar, ag, ab = ns.GetAccent()
        local lr, lg, lb = d.lr or 1, d.lg or 1, d.lb or 1
        b:SetScript("OnEnter", function() row.left:SetTextColor(ar, ag, ab, 1) end)
        b:SetScript("OnLeave", function() row.left:SetTextColor(lr, lg, lb, 1) end)
        b:Show()
    end

    local function StopKeepAlive()
        if keepAlive then keepAlive:Cancel(); keepAlive = nil end
    end

    -- Dismiss once the cursor is over neither owner nor tip. IsMouseOver tests
    -- rectangles (ignores overlay buttons), so a clickable row still counts as
    -- "over the tip". Both rects test EXPANDED (the tip sits a 6px gap off the
    -- bar; unexpanded would drop the tip crossing that dead zone). Two-tick
    -- grace (~0.2s) covers slow diagonal exits past a corner. An owner whose
    -- hover area reaches past its frame (hit rect insets) also counts while it
    -- has the mouse.
    local KA_SLACK = 12
    local function StartKeepAlive()
        if keepAlive then return end
        local missed = 0
        keepAlive = C_Timer.NewTicker(0.1, function()
            if not (tip and tip:IsShown()) then StopKeepAlive(); return end
            local overOwner = owner and owner.IsMouseOver
                and (owner:IsMouseOver(KA_SLACK, -KA_SLACK, -KA_SLACK, KA_SLACK) or owner:IsMouseMotionFocus())
            local overTip = tip:IsMouseOver(KA_SLACK, -KA_SLACK, -KA_SLACK, KA_SLACK)
            if overOwner or overTip then
                missed = 0
            else
                missed = missed + 1
                if missed >= 2 then ns.Tip_Hide() end
            end
        end)
    end

    function ns.Tip_Begin(ownerFrame)
        EnsureTip()
        owner = ownerFrame
        dataCount = 0
        clickRow = 0
        forceInteractive = false
    end

    -- Secret text must never enter a row: SetText would display it, and
    -- Tip_Show sizes via GetStringWidth, which errors on a SECRET-fed
    -- FontString. Rows carrying a secret are dropped here, so the tooltip
    -- shortens instead of erroring. Add functions return true when added.
    function ns.Tip_AddLine(text, r, g, b)
        if not tip then return end
        clickRow = 0
        if text ~= nil and issecretvalue(text) then return end
        -- Fixed UI strings resolve through the shared locale; dynamic content
        -- (names, numbers, already-localized strings) has no key, falls back unchanged.
        text = EllesmereUI.L(text)
        dataCount = dataCount + 1
        local d = data[dataCount]
        if not d then d = {}; data[dataCount] = d end
        d.l = text or " "
        d.lr = r; d.lg = g; d.lb = b
        d.r = nil
        d.wrap = nil
        d.action = nil
        d.actionToy = nil
        d.actionMacro = nil
        d.actionHouse = nil
        d._padBand = nil
        d.onClick = nil
        d.onWheel = nil
        d.ncols = nil
        return true
    end

    -- Long prose (currency descriptions etc.): word-wraps at maxWidth px
    -- instead of blowing the tooltip out to the widest single line.
    function ns.Tip_AddWrappedLine(text, maxWidth, r, g, b)
        if not tip then return end
        if ns.Tip_AddLine(text, r, g, b) then
            data[dataCount].wrap = maxWidth or 280
        end
    end

    function ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb)
        if not tip then return end
        clickRow = 0
        if (left ~= nil and issecretvalue(left))
        or (right ~= nil and issecretvalue(right)) then return end
        left = EllesmereUI.L(left); right = EllesmereUI.L(right)   -- see Tip_AddLine
        dataCount = dataCount + 1
        local d = data[dataCount]
        if not d then d = {}; data[dataCount] = d end
        d.l = left or " "
        d.lr = lr; d.lg = lg; d.lb = lb
        d.r = right or ""
        d.rr = rr; d.rg = rg; d.rb = rb
        d.wrap = nil
        d.action = nil
        d.actionToy = nil
        d.actionMacro = nil
        d.actionHouse = nil
        d._padBand = nil
        d.onClick = nil
        d.onWheel = nil
        d.ncols = nil
        return true
    end

    -- Like Tip_AddDouble, but the right side is tokens in pixel-aligned
    -- sub-columns instead of one right-aligned string -- a single string can't
    -- line up vertically since the proportional font makes "+10" and "0/4"
    -- different widths. Tokens carry their own inline color codes; the array
    -- is copied, so callers may reuse one buffer for every row.
    function ns.Tip_AddColumns(left, tokens, lr, lg, lb)
        if not tip then return end
        clickRow = 0
        if left ~= nil and issecretvalue(left) then return end
        local n = (tokens and #tokens) or 0
        for i = 1, n do
            if issecretvalue(tokens[i]) then return end
        end
        dataCount = dataCount + 1
        local d = data[dataCount]
        if not d then d = {}; data[dataCount] = d end
        d.l = left or " "
        d.lr = lr; d.lg = lg; d.lb = lb
        d.r = nil
        d.wrap = nil
        d.action = nil
        d.actionToy = nil
        d.actionMacro = nil
        d.actionHouse = nil
        d._padBand = nil
        d.onClick = nil
        d.onWheel = nil
        -- nil, never 0: Tip_Show tests `if d.ncols`, and 0 is true in Lua, so a
        -- token-less row would reserve the right column and pad the tip by
        -- COL_GAP for content that never renders.
        d.ncols = n > 0 and n or nil
        if n > 0 then
            local c = d.cols
            if not c then c = {}; d.cols = c end
            for i = 1, n do c[i] = tokens[i] end
        end
        return true
    end

    -- Click-to-cast row: like Tip_AddDouble, but Tip_Show overlays a secure
    -- spell button and keeps the tip alive while hovered. spellID MUST be a
    -- static integer (never API-derived or secret-capable -- same contract as
    -- the QoL teleport prompt). Degrades to a plain double line in combat.
    function ns.Tip_AddActionDouble(left, right, spellID, lr, lg, lb, rr, rg, rb)
        if ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb) and spellID then
            data[dataCount].action = spellID
        end
    end

    -- Click-to-use TOY row: same overlay/keep-alive/combat-degrade contract as
    -- Tip_AddActionDouble, but fires type="toy" with a STATIC integer toy
    -- itemID (toy effects aren't reliably castable via the spell attribute).
    function ns.Tip_AddToyActionDouble(left, right, toyItemID, lr, lg, lb, rr, rg, rb)
        if ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb) and toyItemID then
            data[dataCount].actionToy = toyItemID
        end
    end

    -- Click-to-run MACRO row: same overlay/degrade contract. macrotext MUST be built
    -- from static ids only (e.g. "/use item:NNNN") -- never API-derived strings.
    function ns.Tip_AddMacroActionDouble(left, right, macrotext, lr, lg, lb, rr, rg, rb)
        if ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb) and macrotext then
            data[dataCount].actionMacro = macrotext
        end
    end

    -- Click-to-teleport HOUSE row: same overlay/degrade contract. house is a HouseInfo
    -- whose GUIDs the caller checked are not secret; returnTrip fires returnhome instead.
    function ns.Tip_AddHouseActionDouble(left, right, house, returnTrip, lr, lg, lb, rr, rg, rb)
        if ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb) and house then
            data[dataCount].actionHouse = { house = house, returnTrip = returnTrip }
        end
    end

    -- Mark the row just added to carry the clickable-row padding band even
    -- without an action, so a row's spacing stays stable across its
    -- clickable/plain states (e.g. the travel hearthstone line on cooldown).
    function ns.Tip_PadRow()
        if tip and dataCount > 0 then data[dataCount]._padBand = true end
    end

    -- Click-to-act row: like Tip_AddDouble, but overlays an insecure button
    -- running onClick(mouseButton) and keeps the tip alive while hovered.
    -- onClick MUST call unprotected functions only (whisper/invite). Unlike
    -- Tip_AddActionDouble, this stays live in combat.
    function ns.Tip_AddClickable(left, right, onClick, lr, lg, lb, rr, rg, rb)
        if ns.Tip_AddDouble(left, right, lr, lg, lb, rr, rg, rb) and onClick then
            data[dataCount].onClick = onClick
            clickRow = dataCount
        end
    end

    -- Tip_AddColumns + Tip_AddClickable: sub-column alignment AND a click
    -- overlay -- combinable since the overlay only covers the row's rect and
    -- never cares how the row was laid out.
    function ns.Tip_AddClickableColumns(left, tokens, onClick, lr, lg, lb)
        if ns.Tip_AddColumns(left, tokens, lr, lg, lb) and onClick then
            data[dataCount].onClick = onClick
            clickRow = dataCount
        end
    end

    -- Give the row the immediately preceding Tip_AddClickable (or
    -- Tip_AddClickableColumns) call added a mouse wheel handler, onWheel(delta).
    -- When that add was dropped (secret text) nothing is attached, never a
    -- neighbouring row. Same unprotected-only contract as the onClick.
    function ns.Tip_SetRowWheel(onWheel)
        if clickRow > 0 then
            data[clickRow].onWheel = onWheel
        end
    end

    function ns.Tip_Show()
        if not tip or not owner then return end
        -- No block tooltip while Click to Edit Anything is on.
        if EllesmereUI._clickToEditActive then return end
        -- Re-check the level contest on every show: GameTooltip's level is not constant
        -- (Blizzard raises it, addons reparent/restack it), so a level picked once at
        -- creation could be overtaken. Only ever raises -- TIP_LEVEL is the floor.
        do
            local lvl = TIP_LEVEL
            local gt = GameTooltip and GameTooltip.GetFrameLevel and GameTooltip:GetFrameLevel()
            if gt and gt >= lvl then lvl = gt + 10 end
            if tip:GetFrameLevel() < lvl then tip:SetFrameLevel(lvl) end
        end
        -- The game tooltip's Font Size Scale, as the whole tip's scale (before the
        -- anchoring below, which reads the tip's effective scale).
        tip:SetScale(EllesmereUI.TooltipFontScale())
        local maxLeft, maxRight, totalH = 0, 0, 0
        local anyRight = false
        local colCount = 0
        -- Wrapped rows (prose: currency descriptions) are measured but NOT laid
        -- out here -- they own the whole inner width, but that width is only
        -- known once rows WITH a right column are measured. Sizing against
        -- their own wrap cap here instead would leave a dead gutter beside
        -- the prose as wide as the widest right value.
        local maxWrap, anyWrap = 0, false
        wipe(colW)
        for i = 1, dataCount do
            local d = data[i]
            local row = EnsureRow(i)
            -- Both columns can list players (friends, guild members, their
            -- notes, the account's characters): font families.
            ns.SetFont(row.left, FONT_SIZE, nil, true)
            -- The right FS needs a font even on left-only rows: SetText("") on a
            -- never-fonted FontString hard-errors, and a pooled row's first use
            -- can be a plain line.
            ns.SetFont(row.right, FONT_SIZE, nil, true)
            -- Rows are pooled: reset wrap state every pass so a wrapped row
            -- reused as plain measures naturally. Wrapped rows measure
            -- UNWRAPPED here so GetStringWidth reports the natural one-line
            -- width, which the wrap cap is applied to.
            row.left:SetWordWrap(false)
            row.left:SetWidth(0)
            row.left:SetText(d.l)
            row.left:SetTextColor(d.lr or 1, d.lg or 1, d.lb or 1, 1)
            row.left:Show()
            local lw = row.left:GetStringWidth() or 0
            if d.wrap then
                anyWrap = true
                if lw > d.wrap then lw = d.wrap end
                if lw > maxWrap then maxWrap = lw end
            elseif lw > maxLeft then
                maxLeft = lw
            end
            if d.r then
                anyRight = true
                row.right:SetText(d.r)
                row.right:SetTextColor(d.rr or 1, d.rg or 1, d.rb or 1, 1)
                row.right:Show()
                local rw = row.right:GetStringWidth() or 0
                if rw > maxRight then maxRight = rw end
            else
                row.right:SetText("")
                row.right:Hide()
            end
            local colH = 0
            if d.ncols then
                anyRight = true
                if d.ncols > colCount then colCount = d.ncols end
                for c = 1, d.ncols do
                    local fs = EnsureCol(row, c)
                    ns.SetFont(fs, FONT_SIZE)
                    fs:SetWordWrap(false)
                    fs:SetWidth(0)
                    fs:SetText(d.cols[c])
                    fs:Show()
                    local tw = fs:GetStringWidth() or 0
                    if tw > (colW[c] or 0) then colW[c] = tw end
                    local th = fs:GetStringHeight() or 0
                    if th > colH then colH = th end
                end
            end
            HideCols(row, (d.ncols or 0) + 1)
            -- Covers whichever of the three row shapes is in play, so a taller
            -- token can't bleed into the next row. Wrapped-row height depends
            -- on final width, so it's filled in below.
            if not d.wrap then
                local h = row.left:GetStringHeight() or FONT_SIZE
                if d.r then
                    local rh = row.right:GetStringHeight() or 0
                    if rh > h then h = rh end
                end
                if colH > h then h = colH end
                -- Clickable (or pad-marked) rows carry 2px of breathing room
                -- above and below the text; the padded band is the rect the
                -- overlay button and its hover wash cover.
                if d.action or d.actionToy or d.actionMacro or d.actionHouse or d._padBand then h = h + 4 end
                d._h = h
            end
        end
        for i = dataCount + 1, #rows do
            rows[i].left:Hide()
            rows[i].right:Hide()
            HideCols(rows[i], 1)
        end

        -- The sub-column block is as wide as its widest token per column plus
        -- the gaps, and shares the right column with plain right strings.
        local colsW = 0
        for c = 1, colCount do
            colsW = colsW + (colW[c] or 0) + (c > 1 and TOKEN_GAP or 0)
        end
        if colsW > maxRight then maxRight = colsW end

        local innerW = maxLeft
        if anyRight then innerW = maxLeft + COL_GAP + maxRight end
        -- Prose spans the whole inner width instead of stopping at the value rows' left
        -- column, wrapping into fewer, fuller lines with no dead gutter. Only widens
        -- the tip when its capped width exceeds what the other rows already need.
        if anyWrap then
            if maxWrap > innerW then innerW = maxWrap end
            for i = 1, dataCount do
                local d = data[i]
                if d.wrap then
                    local left = rows[i].left
                    left:SetWordWrap(true)
                    left:SetWidth(innerW)
                    local h = left:GetStringHeight() or FONT_SIZE
                    if d.action or d.actionToy or d.actionMacro or d.actionHouse or d._padBand then h = h + 4 end
                    d._h = h
                end
            end
        end
        for i = 1, dataCount do
            local d = data[i]
            d._h = d._h or FONT_SIZE
            totalH = totalH + d._h + (i > 1 and ROW_GAP or 0)
        end

        local w = innerW + PAD * 2
        local h = totalH + PAD * 2
        tip:SetSize(max(60, w), max(24, h))

        local y = -PAD
        for i = 1, dataCount do
            local d = data[i]
            local row = rows[i]
            -- Text sits 4px into a clickable row's padded band (centered);
            -- d._y keeps the band's top so the overlay covers all of it.
            local ty = y
            if d.action or d.actionToy or d.actionMacro or d.actionHouse or d._padBand then ty = y - 2 end
            row.left:ClearAllPoints()
            row.left:SetPoint("TOPLEFT", tip, "TOPLEFT", PAD, ty)
            if d.r then
                row.right:ClearAllPoints()
                row.right:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -PAD, ty)
            end
            if d.ncols then
                -- Walk columns right to left so the block ends flush with the
                -- tip's right edge, where a plain right string would land.
                -- Each token anchors by its own right edge at natural width.
                local off = PAD
                for c = colCount, 1, -1 do
                    local fs = c <= d.ncols and row.cols[c]
                    if fs then
                        fs:ClearAllPoints()
                        fs:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -off, ty)
                    end
                    off = off + (colW[c] or 0) + (c > 1 and TOKEN_GAP or 0)
                end
            end
            d._y = y
            y = y - d._h - ROW_GAP
        end

        -- Interactive overlay: one secure spell button per action row, spanning
        -- the full row rect. Skipped in combat (rows degrade to plain text, no
        -- protected touches fire). Rebuilt from scratch each show so a reused
        -- tip never carries stale buttons.
        HideActionButtons()
        interactive = false
        if not InCombatLockdown() then
            for i = 1, dataCount do
                local d = data[i]
                if d.action or d.actionToy or d.actionMacro or d.actionHouse then
                    interactive = true
                    -- Re-attach the host: REGEN_DISABLED detaches it (and the
                    -- buttons) from the tip at every combat start.
                    if activeActions == 0 then
                        local host = EnsureActionHost()
                        host:ClearAllPoints()
                        host:SetAllPoints(tip)
                        -- Rows are placed in the tip's units: match its font scale.
                        host:SetScale(tip:GetScale())
                        -- Follow the tip up if it outranked GameTooltip this show.
                        local hw = tip:GetFrameLevel() + 10
                        if host:GetFrameLevel() < hw then host:SetFrameLevel(hw) end
                    end
                    local b = AcquireActionButton()
                    -- Pooled reuse swaps type + payload; the unused payload is
                    -- cleared so a recycled button can never fire a stale one.
                    local h = d.actionHouse and not d.actionHouse.returnTrip and d.actionHouse.house
                    b:SetAttribute("house-neighborhood-guid", h and h.neighborhoodGUID or nil)
                    b:SetAttribute("house-guid", h and h.houseGUID or nil)
                    b:SetAttribute("house-plot-id", h and h.plotID or nil)
                    if d.action then
                        b:SetAttribute("type", "spell")
                        b:SetAttribute("spell", d.action)
                        b:SetAttribute("toy", nil)
                        b:SetAttribute("macrotext", nil)
                    elseif d.actionToy then
                        b:SetAttribute("type", "toy")
                        b:SetAttribute("toy", d.actionToy)
                        b:SetAttribute("spell", nil)
                        b:SetAttribute("macrotext", nil)
                    elseif d.actionHouse then
                        b:SetAttribute("type", d.actionHouse.returnTrip and "returnhome" or "teleporthome")
                        b:SetAttribute("spell", nil)
                        b:SetAttribute("toy", nil)
                        b:SetAttribute("macrotext", nil)
                    else
                        b:SetAttribute("type", "macro")
                        b:SetAttribute("macrotext", d.actionMacro)
                        b:SetAttribute("spell", nil)
                        b:SetAttribute("toy", nil)
                    end
                    PlaceRowOverlay(b, i, innerW)
                end
            end
        end

        -- Insecure clickable overlay (social/guild rows): callbacks are
        -- unprotected, so no combat guard. Rebuilt from scratch each show.
        HideClickButtons()
        local anyWheel = false
        for i = 1, dataCount do
            local d = data[i]
            if d.onClick then
                interactive = true
                local b = AcquireClickButton()
                local cb = d.onClick
                PlaceRowOverlay(b, i, innerW)
                b:SetScript("OnClick", function(_, mouseButton) cb(mouseButton) end)
                local wcb = d.onWheel
                if wcb then
                    anyWheel = true
                    b:EnableMouseWheel(true)
                    b:SetScript("OnMouseWheel", function(_, delta) wcb(delta) end)
                end
            end
        end
        -- The tip body swallows the wheel only while a row takes it (see EnsureTip).
        tip:EnableMouseWheel(anyWheel)

        if forceInteractive then interactive = true end
        tip:EnableMouse(interactive)
        if interactive then StartKeepAlive() else StopKeepAlive() end

        -- Smart anchoring: opens off the BAR's roomier side (above/below H,
        -- left/right V) with a 6px gap, centered on the hovered block along
        -- the bar axis, clamped to screen. Owner coords convert through
        -- effective scale first since blocks carry their own Content Scale.
        tip:ClearAllPoints()
        local bar = owner:GetParent()
        while bar do
            local n = bar.GetName and bar:GetName()
            if n and n:find("^EllesmereUIDataBarsBar%d+$") then break end
            bar = bar:GetParent()
        end
        local ocx, ocy = owner:GetCenter()
        if bar and ocx then
            local os = owner:GetEffectiveScale()
            local ts = tip:GetEffectiveScale()
            local bcx, bcy = bar:GetCenter()
            local bs = bar:GetEffectiveScale()
            local uiScale = UIParent:GetEffectiveScale()
            local halfW = UIParent:GetWidth() * uiScale / 2
            local halfH = UIParent:GetHeight() * uiScale / 2
            if bar:GetHeight() > bar:GetWidth() then
                -- Vertical bar: open toward the roomier horizontal side.
                local oy = (ocy * os - bcy * bs) / ts
                if bcx * bs < halfW then
                    tip:SetPoint("LEFT", bar, "RIGHT", 6, oy)
                else
                    tip:SetPoint("RIGHT", bar, "LEFT", -6, oy)
                end
            else
                local ox = (ocx * os - bcx * bs) / ts
                if bcy * bs < halfH then
                    tip:SetPoint("BOTTOM", bar, "TOP", ox, 6)
                else
                    tip:SetPoint("TOP", bar, "BOTTOM", ox, -6)
                end
            end
        else
            -- Owner not inside a live bar: fall back to above/below by owner's
            -- own screen half.
            local half = UIParent:GetHeight() / 2
            if ocy and ocy < half then
                tip:SetPoint("BOTTOM", owner, "TOP", 0, 6)
            else
                tip:SetPoint("TOP", owner, "BOTTOM", 0, -6)
            end
        end
        EllesmereUI.ShowTooltipFrame(tip)
    end

    function ns.Tip_Hide(ownerFrame)
        if not tip then return end
        if ownerFrame and owner ~= ownerFrame then return end
        owner = nil
        HideActionButtons()
        HideClickButtons()
        StopKeepAlive()
        interactive = false
        tip:EnableMouse(false)
        tip:EnableMouseWheel(false)
        EllesmereUI.HideTooltipFrame(tip)
    end

    -- Owner OnLeave hook: an interactive tip defers to its own keep-alive poll (so the
    -- cursor can move onto it to click a row); a plain tip hides immediately.
    function ns.Tip_HideUnlessInteractive(ownerFrame)
        if not tip then return end
        if ownerFrame and owner ~= ownerFrame then return end
        if interactive then return end
        ns.Tip_Hide(ownerFrame)
    end

    function ns.Tip_IsOwned(ownerFrame)
        if not tip then return false end
        return tip:IsShown() and owner == ownerFrame
    end

    -- Force the tip into interactive (hover-persistent) mode even with no
    -- clickable row, so OnLeave defers to the keep-alive poll and the cursor
    -- can travel onto the tip to read it. Call between Tip_Begin and Tip_Show.
    function ns.Tip_MarkInteractive()
        forceInteractive = true
    end
end

-------------------------------------------------------------------------------
--  Layout solver (pure)
--
--  Semantics: bar is ALWAYS exactly filled -- segments sum to L, live and
--  preview alike. PER-BAR mode (cfg.sizingMode): "even" = equal share of L,
--  no per-block options. "auto" = content-sized (measured extent + per-side
--  gaps: contentGapL/contentGapR, fallback legacy contentGap then 10;
--  spacers' width IS their two gaps), with ONE Fill Remaining block
--  (cfg.fillBlockId, healed to LAST) absorbing slack so the bar exactly
--  fills (over-full bars scale sized blocks down instead, fill gets 0).
--  Vertical bars: identical solver, L = bar height.
-------------------------------------------------------------------------------
-- Inset between the bar's ends and outermost blocks. ZERO: blocks run flush
-- edge to edge (nonzero pad leaves background visibly past the first/last
-- block). Single tunable ALL layout math derives from.
local EDGE_PAD = 0
ns.EDGE_PAD = EDGE_PAD

-- Per-BAR sizing mode; absent = "auto".
function ns.BarSizingMode(barCfg)
    if barCfg and barCfg.sizingMode == "even" then return "even" end
    return "auto"
end

-- The auto-mode Fill Remaining block id, healed to the LAST block whenever
-- the stored id is missing or no longer in the bar (removed block, fresh
-- bar). Returns nil only for empty bars.
function ns.EnsureFillBlock(barCfg)
    local blocks = barCfg and barCfg.blocks
    local n = blocks and #blocks or 0
    if n == 0 then return nil end
    local id = barCfg.fillBlockId
    if id ~= nil then
        for i = 1, n do
            if blocks[i].id == id then return id end
        end
    end
    id = blocks[n].id
    barCfg.fillBlockId = id
    return id
end

-- Per-side Auto Sized gaps (leading = left/top, trailing = right/bottom).
-- View over the keys: contentGapL/contentGapR each fall back to the legacy
-- single contentGap (then 10), so old data keeps its symmetric gap.
local function ContentGapsOf(b)
    local base = b.contentGap
    if base == nil then base = 10 end
    local l = b.contentGapL
    if l == nil then l = base end
    local r = b.contentGapR
    if r == nil then r = base end
    return l, r
end
ns.ContentGapsOf = ContentGapsOf

-- A block's Content Scale as a factor.
local function ContentScaleOf(b)
    local s = (b.scale or 100) / 100
    if s < 0.25 then s = 0.25 elseif s > 3 then s = 3 end
    return s
end

-- L = usable content length (px). measure(b) returns the block's live content
-- extent along the bar axis (auto mode only). Every segment carries seg.at
-- (start offset from bar start) as well as seg.px: segments normally chain
-- seamlessly, but a Force Centered block leaves uncovered background beside
-- it, so consumers must position from seg.at, never a running cursor.
function ns.SolveLayout(barCfg, L, measure)
    local segs = {}
    local n = #barCfg.blocks
    if n == 0 then return segs end

    if ns.BarSizingMode(barCfg) == "even" then
        -- Equal shares among blocks that exist for layout: a collapsed block
        -- (non-spacer measuring 0, e.g. xprep with no XP and no watched
        -- faction) takes no share, same doesn't-exist rule as the auto solver
        -- below. Cumulative rounding telescopes to EXACTLY L.
        local shares, nShare = {}, 0
        for i = 1, n do
            local b = barCfg.blocks[i]
            local hasShare = true
            if b.type ~= "spacer" and measure then
                hasShare = (measure(b) or 0) > 0
            end
            shares[i] = hasShare
            if hasShare then nShare = nShare + 1 end
        end
        if nShare == 0 then
            -- Everything collapsed: fall back to plain equal shares so the
            -- solve stays well-defined.
            nShare = n
            for i = 1, n do shares[i] = true end
        end
        local prevEdge, k = 0, 0
        for i = 1, n do
            if shares[i] then
                k = k + 1
                local edge = floor(k * L / nShare + 0.5)
                segs[i] = { block = barCfg.blocks[i], at = prevEdge, px = edge - prevEdge }
                prevEdge = edge
            else
                segs[i] = { block = barCfg.blocks[i], at = prevEdge, px = 0 }
            end
        end
        return segs
    end

    -- AUTO: content + per-side gaps everywhere; fill block absorbs the
    -- remainder. Optional Force Centered block (cfg.centerBlockId) pins its
    -- CONTENT at L/2, splitting the solve: blocks before pack LEFT, after
    -- pack RIGHT. Centered block ALSO fill: its slot absorbs the whole middle
    -- span, content pinned via seg.contentShift. Otherwise fill's region
    -- spans edge-to-edge; leftover beside center is plain background.
    local fillId = ns.EnsureFillBlock(barCfg)
    local centerIdx
    do
        local cid = barCfg.centerBlockId
        if cid ~= nil then
            for i = 1, n do
                if barCfg.blocks[i].id == cid then centerIdx = i break end
            end
        end
    end

    -- desired slot px for a sized (non-fill) block; also its leading gap
    -- and bare content width (for exact content-centering).
    -- A block whose slotScale names its Content Scale (the options page writes
    -- both) wants its slot at the scaled size: the 4th return is the px missing
    -- for that, granted from empty room only. Any other scaled block keeps the
    -- unscaled measure. Content cut to its slot (measure's 2nd return: the
    -- least it then measures, 3rd: the px added to the cut width) counts here
    -- with the width that measure settles at, however wide it is now.
    local function SizedPx(b)
        local w, cut, cutAdd = 0, nil, nil
        if b.type ~= "spacer" and measure then
            w, cut, cutAdd = measure(b)
            w = w or 0
            if w <= 0 then
                -- Collapsed block (nothing rendered, e.g. xprep with no XP and no
                -- watched faction): contributes nothing, gaps included, as if not
                -- in the bar. Spacers are exempt: their width IS their gaps.
                return 0, 0, 0
            end
        end
        local gl, gr = ContentGapsOf(b)
        local s = ContentScaleOf(b)
        if s > 1 and b.slotScale == b.scale and b.id ~= fillId then
            local full = w * s
            if cut and barCfg.orientation ~= "V" then
                -- The passes the unscaled measure takes: whole px slot from
                -- content, content cut to slot, until the slot holds still.
                local slotW, lastW = floor(w + gl + gr + 0.5), nil
                repeat
                    lastW = slotW
                    slotW = min(lastW, floor(max(cut, lastW / s + (cutAdd or 0)) + gl + gr + 0.5))
                until slotW == lastW
                w = min(w, slotW - gl - gr)
            end
            return w + gl + gr, gl, w, full - w
        end
        return w + gl + gr, gl, w
    end

    -- The px a block's content takes on screen.
    local function DrawnPx(b)
        if b.type == "spacer" or not measure then return 0 end
        return (measure(b) or 0) * ContentScaleOf(b)
    end

    local fillIdx, anyWant
    for i = 1, n do
        local b = barCfg.blocks[i]
        local seg = { block = b, at = 0, px = 0 }
        if b.id == fillId then
            seg.isFill = true
            fillIdx = i
        else
            local px, _, _, want = SizedPx(b)
            seg.desired, seg.want = px, want
            anyWant = anyWant or want
        end
        segs[i] = seg
    end
    local fillNeed = anyWant and DrawnPx(barCfg.blocks[fillIdx]) or 0

    -- Lays a run of segments into [regionStart, regionEnd]: packs left (or
    -- right) with cumulative edge rounding so it telescopes; a fill segment
    -- absorbs the slack so the run spans the region. Bounds may be
    -- fractional; the pinned edge always rounds onto the region bound.
    -- Wants share the room nothing needs (reserve = px kept free besides the
    -- fill block's content); returns the px granted. seg.room = the px the
    -- block's content may grow into (K.HBudget); nil without spare room, where
    -- it is cut to its slot like any other block's. The fill block has a room
    -- beside any want: its content getting shorter is what frees px for one.
    local function SolveRegion(first, last, regionStart, regionEnd, packRight, reserve)
        if first > last then return 0 end
        local regionLen = regionEnd - regionStart
        if regionLen < 0 then regionLen = 0 end
        local sumFixed, hasFill, sumWant, granted = 0, false, 0, 0
        for i = first, last do
            if segs[i].isFill then hasFill = true
            else
                sumFixed = sumFixed + segs[i].desired
                sumWant = sumWant + (segs[i].want or 0)
            end
        end
        if sumWant > 0 then
            -- Whole px only: less would come and go with the edge rounding.
            local spare = floor(max(0, regionLen - sumFixed - reserve - (hasFill and fillNeed or 0)))
            local part = min(1, spare / sumWant)
            granted = part * sumWant
            for i = first, last do
                local s = segs[i]
                if s.want and spare > 0 then
                    s.desired = s.desired + part * s.want
                    s.room = s.desired + spare - granted
                end
            end
            sumFixed = sumFixed + granted
        end
        local scale, fillPx = 1, 0
        if sumFixed > regionLen then
            if sumFixed > 0 then scale = regionLen / sumFixed end
        elseif hasFill then
            fillPx = regionLen - sumFixed
        end
        if packRight and not hasFill then
            -- Anchor flush to the region's RIGHT edge: cumulate from the
            -- right so the last block's edge lands exactly on regionEnd.
            local cum, prevEdge = 0, 0
            local rEnd = floor(regionEnd + 0.5)
            for i = last, first, -1 do
                cum = cum + segs[i].desired * scale
                local edge = floor(cum + 0.5)
                segs[i].px = edge - prevEdge
                segs[i].at = rEnd - edge
                prevEdge = edge
            end
            return granted
        end
        local base = floor(regionStart + 0.5)
        local cum, prevEdge = 0, 0
        for i = first, last do
            local s = segs[i]
            local w
            if s.isFill then w = fillPx else w = s.desired * scale end
            cum = cum + w
            local edge = floor(cum + 0.5)
            if hasFill and i == last then
                -- Pin the run's far edge exactly onto the region bound.
                edge = floor(regionEnd + 0.5) - base
            end
            s.px = edge - prevEdge
            s.at = base + prevEdge
            prevEdge = edge
        end
        return granted
    end

    if not centerIdx then
        local granted = SolveRegion(1, n, 0, L, false, 0)
        if anyWant then segs[fillIdx].room = segs[fillIdx].px + granted end
        return segs
    end

    -- Center geometry: the MINIMUM slot spans content + gaps, positioned
    -- so the bare CONTENT midpoint sits at exactly L/2 (gap-aware,
    -- matching the AnchorContent gap stepping).
    local cB = barCfg.blocks[centerIdx]
    local cIsFill = cB.id == fillId
    local cDesired, cGl, cW, cWant = SizedPx(cB)
    local cSeg = segs[centerIdx]
    local cGranted = 0
    if cWant then
        -- It grows by the same px on both sides, so the tighter side decides.
        local left = L / 2 - cW / 2 - cGl
        local right = L - left - cDesired
        for i = 1, n do
            local need = segs[i].isFill and fillNeed or segs[i].desired
            if i < centerIdx then left = left - need
            elseif i > centerIdx then right = right - need end
        end
        local spare = floor(2 * max(0, min(left, right)))
        cGranted = min(cWant, spare)
        cDesired, cW = cDesired + cGranted, cW + cGranted
        if spare > 0 then cSeg.room = cDesired + spare - cGranted end
    end
    local cPx = floor(cDesired + 0.5)
    local cAt = floor(L / 2 - cW / 2 - cGl + 0.5)
    if cAt < 0 then cAt = 0 end
    if cAt + cPx > L then cAt = floor(max(0, L - cPx) + 0.5) end
    cSeg.desired = nil

    -- Centered content drawn wider than its slot keeps that room on both sides.
    local over = anyWant and max(0, (DrawnPx(cB) - cW) / 2) or 0
    local gLeft = SolveRegion(1, centerIdx - 1, 0, cAt, false, over)
    local gRight = SolveRegion(centerIdx + 1, n, cAt + cPx, L, true, over)

    if cIsFill then
        -- Centered fill: slot stretches over the whole middle span (sides packed to the
        -- edges, nothing uncovered); generally asymmetric around L/2, so content pins
        -- to true center via seg.contentShift (consumed by AnchorContent).
        local leftEnd = 0
        if centerIdx > 1 then
            local ls = segs[centerIdx - 1]
            leftEnd = ls.at + ls.px
        end
        local rightStart = floor(L + 0.5)
        if centerIdx < n then
            rightStart = segs[centerIdx + 1].at
        end
        cSeg.isFill = true
        cSeg.at = leftEnd
        cSeg.px = max(0, rightStart - leftEnd)
        cSeg.contentShift = (L / 2) - (cSeg.at + cSeg.px / 2)
    else
        cSeg.at = cAt
        cSeg.px = cPx
    end
    if anyWant then
        local granted
        if cIsFill then granted = gLeft + gRight
        else granted = (fillIdx < centerIdx and gLeft or gRight) + cGranted / 2 end
        segs[fillIdx].room = segs[fillIdx].px + granted
    end
    return segs
end

-------------------------------------------------------------------------------
--  Theme rendering (self-contained window-skin recipe; no BlizzardSkin dep)
--  Three pre-built textures per host, swapped by alpha only:
--    bgAtlas   modern_blizz.png cover-fit          (eui style)
--    bgOverlay black overlay, alpha = theme.euiAlpha (eui style)
--    modernBg  flat user color                      (modern style)
-------------------------------------------------------------------------------
local BG_ASPECT = 561 / 433
local BASE_L, BASE_R, BASE_T, BASE_B = 0.25, 1, 0, 0.75
local BASE_U, BASE_V = BASE_R - BASE_L, BASE_B - BASE_T

local function EnsureThemeTextures(host)
    -- Made once per host. An options preview strip is a frame of the options
    -- page pool that every header build dresses again for another use: the
    -- textures count only for the dress (generation) they were made in. Gen
    -- is nil for every frame the pool did not make (the live bars).
    local gen = POOL.Gen and POOL.Gen(host)
    if host._edbBgAtlas and host._edbThemeGen == gen then return end
    local bgAtlas = host:CreateTexture(nil, "BACKGROUND", nil, -8)
    bgAtlas:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    bgAtlas:SetAllPoints(host)
    local bgOverlay = host:CreateTexture(nil, "BACKGROUND", nil, -7)
    bgOverlay:SetColorTexture(0, 0, 0, 0.5)
    bgOverlay:SetAllPoints(host)
    local modernBg = host:CreateTexture(nil, "BACKGROUND", nil, -7)
    modernBg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
    modernBg:SetAllPoints(host)
    -- Bar Texture layer: replaces the flat/art background when picked,
    -- tinted by the style's color+opacity knobs.
    local barTex = host:CreateTexture(nil, "BACKGROUND", nil, -6)
    barTex:SetAllPoints(host)
    barTex:SetAlpha(0)
    host._edbBgAtlas   = bgAtlas
    host._edbBgOverlay = bgOverlay
    host._edbModernBg  = modernBg
    host._edbBarTex    = barTex
    host._edbThemeGen  = gen

    -- Cover-fit: crop the atlas so it fills the host without stretching.
    local function UpdateBgTexCoords()
        local fw, fh = host:GetSize()
        if not fw or fw == 0 or not fh or fh == 0 then return end
        local fa = fw / fh
        if fa > BG_ASPECT then
            local visV = BASE_V * (BG_ASPECT / fa)
            local trimV = (BASE_V - visV) / 2
            bgAtlas:SetTexCoord(BASE_L, BASE_R, BASE_T + trimV, BASE_B - trimV)
        else
            local visU = BASE_U * (fa / BG_ASPECT)
            local trimU = (BASE_U - visU) / 2
            bgAtlas:SetTexCoord(BASE_L + trimU, BASE_R - trimU, BASE_T, BASE_B)
        end
    end
    host:HookScript("OnSizeChanged", UpdateBgTexCoords)
    UpdateBgTexCoords()
end

local function ApplyThemeToHost(host, theme, texKey, showBorder)
    EnsureThemeTextures(host)
    theme = theme or {}
    -- Bar Texture (per-bar cfg.barTexture): resolved through the shared
    -- key -> path table (built-ins + SharedMedia). nil/"none"/unknown key
    -- falls open to the normal background stack.
    local texPath
    if texKey and texKey ~= "none" and ns.barTextures then
        texPath = ns.barTextures[texKey]
    end
    local op
    if theme.style == "modern" then
        host._edbBgAtlas:SetAlpha(0)
        host._edbBgOverlay:SetAlpha(0)
        local c = theme.modernColor or {}
        local r, g, b, a = c.r or 0.067, c.g or 0.067, c.b or 0.067, c.a or 0.95
        -- The Modern background's Gradient (theme.modernGradientEnabled /
        -- modernGradientDir / modernGradientColor, off by default): from the
        -- Modern color to the Gradient color at the bar's opacity, through
        -- EllesmereUI.Gradient (the flat color otherwise). The only painter
        -- of both textures besides their creation.
        local G, gdir, er, eg, eb = EllesmereUI.Gradient, nil, nil, nil, nil
        if theme.modernGradientEnabled then
            local gc = theme.modernGradientColor
            gdir = theme.modernGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
            er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
        end
        if texPath then
            -- Tinted by the Modern color; its alpha rides the vertex tint
            -- so Bar Opacity keeps working.
            host._edbBarTex:SetTexture(texPath)
            if gdir then
                G.Repaint(host._edbBarTex, gdir, r, g, b, a, er, eg, eb, a)
            else
                G.Forget(host._edbBarTex)
                host._edbBarTex:SetVertexColor(r, g, b, a)
            end
            host._edbBarTex:SetAlpha(a)
            host._edbModernBg:SetAlpha(0)
        else
            host._edbBarTex:SetAlpha(0)
            G.Solid(host._edbModernBg, gdir, r, g, b, a, er, eg, eb, a)
            host._edbModernBg:SetAlpha(1)
        end
        op = c.a
        if op == nil then op = 0.95 end
    else
        -- euiOpacity fades the WHOLE background stack (art + dim overlay); euiAlpha is
        -- the overlay's own darkening amount. Bar Texture never applies here -- the eui
        -- style always renders untextured art (the texture picker is Modern-only).
        op = theme.euiOpacity
        if op == nil then op = 1 end
        host._edbBarTex:SetAlpha(0)
        host._edbBgAtlas:SetAlpha(op)
        host._edbBgOverlay:SetColorTexture(0, 0, 0, theme.euiAlpha or 0.5)
        host._edbBgOverlay:SetAlpha(op)
        host._edbModernBg:SetAlpha(0)
    end
    -- Bar Opacity carries the border with it: the base border alpha (0.8)
    -- is baked into the strip textures, frame alpha multiplies on top.
    -- SetAlpha is combat-legal even on implicitly protected bars. Off
    -- (cfg.hideBorder == true) zeros it rather than Hide(), same reason.
    -- A bar with a Border Style of its own (ns.ApplyBarBorderStyle) fades
    -- that border instead and keeps the outline at 0.
    local bop = showBorder == false and 0 or op
    host._edbBorderOp = bop
    local styled = host._edbStyled and host._edbStyleBorder
    if host._edbBorder then
        host._edbBorder:SetAlpha(styled and 0 or bop)
    end
    if styled then styled:SetAlpha(bop) end
end

-- Exposed so the options preview strip renders the exact same recipe.
function ns.MakePreviewBackdrop(host, themeCfg, showBorder)
    ApplyThemeToHost(host, themeCfg, nil, showBorder)
end

-- Border Style (a bar's borderTexture, borderSize, borderSizePx and
-- borderColor; all unset = the 1 px black outline at 0.8 the bar has always
-- had, drawn as before and nothing else runs). Any of them set draws the
-- border through EllesmereUI.ApplyBorderStyle on a frame of ours over the bar
-- (host._edbStyleBorder, made on first use, never shown or hidden through the
-- bar, which can be implicitly protected), with the "databars" registry rows;
-- the outline stays at alpha 0 and Bar Opacity and Hide Border fade the new
-- border as they fade the outline (ApplyThemeToHost, which runs first). A
-- flip between the two, or a new style, takes the rounding off first, so
-- RoundBarHost seats it again on the border now drawn. Every theme pass
-- calls it between ApplyThemeToHost and RoundBarHost.
local function BarBorderStyled(cfg)
    return cfg.borderTexture ~= nil or cfg.borderSize ~= nil or cfg.borderColor ~= nil
end
ns.BarBorderStyled = BarBorderStyled

function ns.ApplyBarBorderStyle(host, cfg)
    local styled = cfg and BarBorderStyled(cfg)
    local tex = styled and (cfg.borderTexture or "solid") or nil
    if host._edbStyleKey ~= tex then
        host._edbStyleKey = tex
        if host._edbRoundOn then
            host._edbRoundOn = nil
            EllesmereUI.RoundCorners(host, 0)
        end
    end
    local sb = host._edbStyleBorder
    if not styled then
        if host._edbStyled then
            host._edbStyled = nil
            EllesmereUI.ApplyBorderStyle(sb, 0, 0, 0, 0, 0, "solid")
            if host._edbBorder then host._edbBorder:SetAlpha(host._edbBorderOp or 1) end
        end
        return
    end
    if not sb then
        sb = CreateFrame("Frame", nil, host)
        sb:SetAllPoints(host)
        sb:EnableMouse(false)
        host._edbStyleBorder = sb
    end
    sb:SetFrameLevel(host:GetFrameLevel() + 1)
    local size = cfg.borderSize or 1
    local px = size > 0 and EllesmereUI.BorderPx(cfg.borderSizePx, size, tex) or nil
    local c = cfg.borderColor
    local a = c and c.a
    if a == nil then a = 0.8 end
    EllesmereUI.ApplyBorderStyle(sb, size, c and c.r or 0, c and c.g or 0, c and c.b or 0, a,
        tex, nil, nil, nil, nil, "databars", size, nil, px)
    host._edbStyled = true
    if host._edbBorder then host._edbBorder:SetAlpha(0) end
    sb:SetAlpha(host._edbBorderOp or 1)
end

-- Corner Radius (a bar's borderCornerRadius, 0 to 16; unset = square): the
-- background stack (art, dim, Modern color, Bar Texture) rounds inside the
-- bar's outline, which is drawn round (EllesmereUI.RoundCorners, Solid; it
-- fades with Bar Opacity as the outline does; under Hide Border the
-- background rounds to the bar's edge with no ring). A Border Style of the
-- bar's own rounds in that style on its frame (Solid, Glow, Shadow; any other
-- style leaves the bar square). Only those four textures
-- are the body: roots stay empty, so the blocks (and their secure buttons)
-- are never walked. Textures and masks only, so it is combat-legal on an
-- implicitly protected bar. The live bar and the options preview strip take
-- it after their theme pass; the opts table is kept on the host and refilled.
-- Unset: one field read. On ns.
function ns.RoundBarHost(host, cfg)
    local radius = cfg and cfg.borderCornerRadius
    if not (radius and radius > 0) then
        if host._edbRoundOn then
            host._edbRoundOn = nil
            EllesmereUI.RoundCorners(host, 0)
        end
        return
    end
    local opts = host._edbRoundOpts
    if not opts then
        opts = { roots = {}, textures = {} }
        host._edbRoundOpts = opts
    end
    local t = opts.textures
    t[1], t[2], t[3], t[4] = host._edbBgAtlas, host._edbBgOverlay, host._edbModernBg, host._edbBarTex
    -- Hide Border (or a Border Size of 0): the background reaches the bar's
    -- edge, as it does square. A Border Style of the bar's own rounds on its
    -- frame, in its style (one that does not round leaves the bar square).
    local shown = cfg.hideBorder ~= true
    if host._edbStyled then
        shown = shown and (cfg.borderSize or 1) > 0
        opts.border = shown and host._edbStyleBorder or nil
        opts.style = shown and host._edbStyleKey or nil
    else
        opts.border = shown and host or nil
        opts.style = nil
    end
    host._edbRoundOn = true
    EllesmereUI.RoundCorners(host, radius, opts)
end

-- A block background's Corner Radius (the block's bgCornerRadius, 0 to 16;
-- unset = square): the background texture and the hover tint round (no
-- border of their own). A slot whose background is off or square loses it.
-- The engine caps the radius by the slot's size at the call, so ApplyLayout
-- calls this again once it sizes a rounded slot. Unset: one field read.
local function RoundBlockBg(slot, blockCfg)
    local radius = blockCfg.bg and blockCfg.bgCornerRadius
    if not (radius and radius > 0) then
        if slot._edbRoundOn then
            slot._edbRoundOn = nil
            EllesmereUI.RoundCorners(slot, 0)
        end
        return
    end
    local opts = slot._edbRoundOpts
    if not opts then
        opts = { roots = {}, textures = {} }
        slot._edbRoundOpts = opts
    end
    opts.textures[1], opts.textures[2] = slot._edbBg, slot._edbHover
    slot._edbRoundOn = true
    EllesmereUI.RoundCorners(slot, radius, opts)
end

-------------------------------------------------------------------------------
--  Live registry + bar factory
-------------------------------------------------------------------------------
local live = {}
ns._live = live
ns._moEligible = {}

-- Hidden park for retired secure frames (never reused, never destroyed).
local parkFrame = CreateFrame("Frame")
parkFrame:Hide()
ns._park = parkFrame

-- Forward declarations
local ApplyLayout
local AfterBarStateChange
local RegisterBarMouseoverProxy

local function MakeBarCtx(id)
    local ctx = { id = id }
    function ctx.IsVertical()
        local c = ctx.cfg
        return c ~= nil and c.orientation == "V"
    end
    function ctx.GetThickness()
        local c = ctx.cfg
        if c and c.thickness then return c.thickness end
        return 30
    end
    function ctx.RequestLayout()
        ns.RequestLayout(id)
    end
    function ctx.IsBarAtTop()
        local rec = live[id]
        if not (rec and rec.bar) then return false end
        local _, cy = rec.bar:GetCenter()
        if not cy then return false end
        return cy > (UIParent:GetHeight() / 2)
    end
    return ctx
end

-- Offset of an anchor point from a rect's BOTTOMLEFT corner.
local function PointXY(point, w, h)
    if point == "TOPLEFT" then return 0, h end
    if point == "TOP" then return w / 2, h end
    if point == "TOPRIGHT" then return w, h end
    if point == "LEFT" then return 0, h / 2 end
    if point == "RIGHT" then return w, h / 2 end
    if point == "BOTTOMLEFT" then return 0, 0 end
    if point == "BOTTOM" then return w / 2, 0 end
    if point == "BOTTOMRIGHT" then return w, 0 end
    return w / 2, h / 2
end

-- A bar's edge (one that fits its orientation) and, for a full-length or
-- snapped bar, its final centre from UIParent's BOTTOMLEFT at size bw x bh,
-- computed ANALYTICALLY (never GetCenter: a size or orientation change earlier
-- in the same apply leaves a stale rect). Along-axis: screen-centred when
-- full, else the saved position; cross-axis: flush to the edge, else saved.
-- Also read by Compare Profiles for a bar of the other profile (no frame).
local function BarPlacement(cfg, bw, bh)
    local vertical = cfg.orientation == "V"
    local full = cfg.lengthMode == "full"
    local edge = cfg.snapEdge
    if edge == "none" then edge = nil end
    if edge then
        if vertical then
            if edge ~= "left" and edge ~= "right" then edge = nil end
        else
            if edge ~= "bottom" and edge ~= "top" then edge = nil end
        end
    end
    if not (full or edge) then return vertical, full, nil end
    local sp = cfg.savedPos
    local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
    local cx, cy = uw / 2, uh / 2
    if sp and sp.point then
        local rx, ry = PointXY(sp.relPoint or sp.point, uw, uh)
        local px, py = PointXY(sp.point, bw, bh)
        cx = rx + (sp.x or 0) - px + bw / 2
        cy = ry + (sp.y or 0) - py + bh / 2
    end
    if vertical then
        if full then cy = uh / 2 end
        if edge == "left" then
            cx = bw / 2
        elseif edge == "right" then
            cx = uw - bw / 2
        end
    else
        if full then cx = uw / 2 end
        if edge == "bottom" then
            cy = bh / 2
        elseif edge == "top" then
            cy = uh - bh / 2
        end
    end
    return vertical, full, edge, cx, cy
end

local function ApplyBarPosition(id)
    local rec = live[id]
    local cfg = ns.GetBar(id)
    if not (rec and rec.bar and cfg) then return end
    local bar = rec.bar
    -- Implicitly protected bar (secure children): reposition is blocked in
    -- combat; keep current position and re-apply once on regen.
    if InCombatLockdown() and bar:IsProtected() then
        ns.DeferUntilOOC("pos:" .. id, function() ApplyBarPosition(id) end)
        return
    end
    -- Full-screen length: pin BOTH ends to UIParent so the bar stays exactly
    -- full through resolution/UI-scale changes (a computed-width snapshot
    -- goes stale if taken before final screen metrics land). Only cross-axis
    -- is computed; ApplyBar's SetSize is a fallback if anchors strip.
    -- clear first: with full-length anchors GetSize reads the anchored span
    bar:ClearAllPoints()
    local vertical, full, _, cx, cy = BarPlacement(cfg, bar:GetSize())
    if not cx then
        -- Plain saved position: keep the stored anchor semantics as-is.
        local sp = cfg.savedPos
        if sp and sp.point then
            bar:SetPoint(sp.point, UIParent, sp.relPoint or sp.point, sp.x or 0, sp.y or 0)
        else
            bar:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        return
    end
    if full then
        if vertical then
            bar:SetPoint("TOP", UIParent, "TOPLEFT", cx, 0)
            bar:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", cx, 0)
        else
            bar:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, cy)
            bar:SetPoint("RIGHT", UIParent, "BOTTOMRIGHT", 0, cy)
        end
    else
        bar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
    end
end

local function EnsureSlot(rec, blockCfg)
    local slot = rec.slots[blockCfg.id]
    if not slot then
        slot = CreateFrame("Frame", nil, rec.bar)
        slot:SetSize(10, 10)
        rec.slots[blockCfg.id] = slot
    end
    if not slot._edbContent then
        local content = CreateFrame("Frame", nil, slot)
        content:SetSize(10, 10)
        slot._edbContent = content
    end
    return slot
end

local function ApplyBlockDecor(slot, blockCfg, barCfg)
    -- Optional block background
    if blockCfg.bg then
        if not slot._edbBg then
            slot._edbBg = slot:CreateTexture(nil, "BACKGROUND", nil, -5)
            slot._edbBg:SetAllPoints(slot)
        end
        local c = blockCfg.bg
        local a = c.a or 0.5
        -- Its Gradient (blockCfg.bgGradientEnabled / bgGradientDir /
        -- bgGradientColor, off by default): to the Gradient color at the
        -- background's opacity, through EllesmereUI.Gradient (flat otherwise).
        local gdir, gc = nil, nil
        if blockCfg.bgGradientEnabled then
            gdir, gc = (blockCfg.bgGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"), blockCfg.bgGradientColor
        end
        EllesmereUI.Gradient.Solid(slot._edbBg, gdir, c.r or 0, c.g or 0, c.b or 0, a,
            gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, a)
        slot._edbBg:Show()
    elseif slot._edbBg then
        slot._edbBg:Hide()
    end
    -- Optional hover highlight (4% white), one bar-wide switch. Mouse MOTION
    -- only: clicks pass through to the block's own buttons; off entirely when
    -- disabled (zero cost).
    if barCfg and barCfg.hoverHighlight then
        if not slot._edbHover then
            slot._edbHover = slot:CreateTexture(nil, "OVERLAY", nil, 6)
            slot._edbHover:SetAllPoints(slot)
            slot._edbHover:SetColorTexture(1, 1, 1, 0.04)
            slot._edbHover:Hide()
        end
        if slot.EnableMouseMotion then slot:EnableMouseMotion(true) end
        slot:SetScript("OnEnter", function(s) if s._edbHover then s._edbHover:Show() end end)
        slot:SetScript("OnLeave", function(s) if s._edbHover then s._edbHover:Hide() end end)
    else
        if slot._edbHover then slot._edbHover:Hide() end
        if slot.EnableMouseMotion then slot:EnableMouseMotion(false) end
        slot:SetScript("OnEnter", nil)
        slot:SetScript("OnLeave", nil)
    end
    -- The background's Corner Radius, after the hover tint exists (one field
    -- read while unset).
    if slot._edbRoundOn or blockCfg.bgCornerRadius then RoundBlockBg(slot, blockCfg) end
end

local function AnchorContent(slot, blockCfg, vertical, barCfg)
    local content = slot._edbContent
    if not content then return end
    -- Per-block content scale: the whole content tree (icons + texts) scales
    -- as a group inside its slot. Offsets divide by scale so stored X/Y stay
    -- screen-true regardless.
    local s = ContentScaleOf(blockCfg)
    content:SetScale(s)
    content:ClearAllPoints()
    local a = blockCfg.align or "CENTER"
    local x = (blockCfg.xOff or 0) / s
    local y = (blockCfg.yOff or 0) / s
    -- Centered-fill slot: the solver pins CONTENT to the bar's true center via
    -- this along-axis shift (the slot itself is asymmetric). Align is forced
    -- CENTER -- pinning is the whole point.
    local cShift = slot._edbCenterShift
    if cShift then
        a = "CENTER"
        if vertical then y = y - cShift / s else x = x + cShift / s end
    end
    -- Auto-mode slots reserve per-side gaps around content; align steps inward
    -- by the LEADING gap (LEFT otherwise piles the whole reserve on the far
    -- side), CENTER shifts by half the gap DIFFERENCE. Gaps are slot-space px,
    -- so divide by content scale like the offsets. Fill block's slot is the
    -- remainder, not gap-sized: plain align.
    if barCfg and ns.BarSizingMode(barCfg) == "auto"
       and blockCfg.id ~= ns.EnsureFillBlock(barCfg) then
        local gl, gr = ns.ContentGapsOf(blockCfg)
        gl, gr = gl / s, gr / s
        if vertical then
            if a == "LEFT" then y = y - gl
            elseif a == "RIGHT" then y = y + gr
            else y = y - (gl - gr) / 2 end
        else
            if a == "LEFT" then x = x + gl
            elseif a == "RIGHT" then x = x - gr
            else x = x + (gl - gr) / 2 end
        end
    end
    if vertical then
        -- On vertical bars align maps to TOP/CENTER/BOTTOM (same stored keys).
        if a == "LEFT" then
            content:SetPoint("TOP", slot, "TOP", x, y)
        elseif a == "RIGHT" then
            content:SetPoint("BOTTOM", slot, "BOTTOM", x, y)
        else
            content:SetPoint("CENTER", slot, "CENTER", x, y)
        end
    else
        if a == "LEFT" then
            content:SetPoint("LEFT", slot, "LEFT", x, y)
        elseif a == "RIGHT" then
            content:SetPoint("RIGHT", slot, "RIGHT", x, y)
        else
            content:SetPoint("CENTER", slot, "CENTER", x, y)
        end
    end
end

-- Forces every block to fully re-render (inst:Refresh) on the next layout
-- pass by forgetting assigned widths. For options that change how factories
-- anchor internals (e.g. the injected text-only offset), where a plain
-- ApplyBar would see unchanged px and skip.
function ns.ReflowBlocks(id)
    local rec = live and live[id]
    if not rec then return end
    wipe(rec.assigned)
    ns.RequestLayout(id)
end

-- Applies a bar from the size new slots have, as at login: content cut to its
-- slot settles by the size the slot had before (undo of a Content Scale edit).
-- The fill block's slot is the remainder and keeps its size until the layout.
function ns.RestartLayout(id)
    local rec = live[id]
    local cfg = ns.GetBar(id)
    if not (rec and cfg) then return end
    local fillId = ns.EnsureFillBlock(cfg)
    for blockId, slot in pairs(rec.slots) do
        if blockId ~= fillId then slot:SetSize(10, 10) end
    end
    for _, inst in pairs(rec.insts) do inst._edbRoom, inst._lastAuto = nil, nil end
    wipe(rec.assigned)
    ns.ApplyBar(id)
end

-- Coalesced re-layout: one pass per bar per frame at most.
function ns.RequestLayout(id)
    local rec = live[id]
    if not rec then return end
    if rec.layoutQueued then return end
    rec.layoutQueued = true
    C_Timer.After(0, function()
        local r = live[id]
        if r then r.layoutQueued = false end
        ApplyLayout(id)
    end)
end

ApplyLayout = function(id)
    local rec = live[id]
    local cfg = ns.GetBar(id)
    if not (rec and rec.bar and cfg) then return end
    if not rec.enabled then return end
    -- A bar holding secure children (profession/micromenu passthrough buttons) is
    -- implicitly protected, and so is every ancestor of those buttons: slot geometry on
    -- it is blocked in combat (ADDON_ACTION_BLOCKED on slot:ClearAllPoints). Freeze the
    -- current layout for the fight and run ONE deferred pass on regen.
    if InCombatLockdown() and rec.bar:IsProtected() then
        ns.DeferUntilOOC("layout:" .. id, function() ApplyLayout(id) end)
        return
    end
    local vertical = cfg.orientation == "V"
    local barLen
    if vertical then barLen = rec.bar:GetHeight() else barLen = rec.bar:GetWidth() end
    local L2 = (barLen or 0) - 2 * EDGE_PAD
    if L2 < 1 then L2 = 1 end

    local function measure(b)
        local inst = rec.insts[b.id]
        if inst and inst.GetAutoLength then
            local w = inst:GetAutoLength()
            return w or 0, inst._edbCut, inst._edbCutAdd
        end
        return 0
    end

    local segs = ns.SolveLayout(cfg, L2, measure)
    for i = 1, #segs do
        local seg = segs[i]
        local slot = rec.slots[seg.block.id]
        if slot then
            local inst = rec.insts[seg.block.id]
            if inst then inst._edbRoom = seg.room end
            local px = seg.px
            if px < 1 then px = 1 end
            -- Positions come from the solver (seg.at), never a running
            -- cursor: a Force Centered block leaves uncovered background
            -- beside it, so segments are not guaranteed contiguous.
            local at = EDGE_PAD + (seg.at or 0)
            slot:ClearAllPoints()
            local sw, sh
            if vertical then
                sw, sh = max(1, rec.bar:GetWidth()), px
                slot:SetSize(sw, sh)
                slot:SetPoint("TOP", rec.bar, "TOP", 0, -at)
            else
                sw, sh = px, max(1, rec.bar:GetHeight())
                slot:SetSize(sw, sh)
                slot:SetPoint("LEFT", rec.bar, "LEFT", at, 0)
            end
            -- A rounded block background was fitted at the size the slot had
            -- (10 x 10 when new): fit it again at a new size.
            if slot._edbRoundOn and (slot._edbRoundW ~= sw or slot._edbRoundH ~= sh) then
                slot._edbRoundW, slot._edbRoundH = sw, sh
                RoundBlockBg(slot, seg.block)
            end
            -- Respect the visibility engine's content gate: a layout pass on
            -- a visibility-hidden bar must not resurrect click-catchers.
            slot:SetShown(rec.contentShown ~= false)
            -- Centered-fill content pinning: re-anchor when the solver's
            -- shift changes (or clears) so the content tracks true center
            -- while its slot spans the whole middle.
            if slot._edbCenterShift ~= seg.contentShift then
                slot._edbCenterShift = seg.contentShift
                AnchorContent(slot, seg.block, vertical, cfg)
            end
            -- EVERY block renders INTO its assigned share (sizing is purely
            -- share-based); re-render whenever the assignment changes, e.g.
            -- on a bar resize, so content re-fits its new slot. A vertical
            -- bar's content wraps in the slot's width too.
            local prev = rec.assigned[seg.block.id]
            local room = seg.room or px
            local wrapW = vertical and sw or 0
            if prev == nil or abs(prev - room) > 0.5 or abs(slot._edbWrapW - wrapW) > 0.5 then
                rec.assigned[seg.block.id] = room
                slot._edbWrapW = wrapW
                if inst and inst.Refresh then inst:Refresh() end
            end
        end
    end
    -- The options page's preview strip solves from these measurements.
    local onLaidOut = ns.OnBarLaidOut
    if onLaidOut then onLaidOut(id) end
end

--- "Never" is this module's only disable channel, so every gate that asks it has to ask
--- the EFFECTIVE value: an applied Visibility override replaces the whole setting, the
--- scalar included, so Always or Mouseover has to keep a bar alive whose stored scalar
--- reads never, and an override of Never disables one whose scalar does not.
function ns.VisIsNever(cfg)
    if not cfg then return true end
    local ov = EllesmereUI.VisOverrideValue(cfg)
    if ov then return ov == "never" end
    return cfg.visibility == "never"
end

-- A bar's width and height from its cfg.
function ns.BarCfgSize(cfg)
    local vertical = cfg.orientation == "V"
    local thickness = cfg.thickness or 30
    local length
    if cfg.lengthMode == "full" then
        if vertical then length = UIParent:GetHeight() else length = UIParent:GetWidth() end
    else
        length = cfg.length or 400
    end
    if vertical then return thickness, length end
    return length, thickness
end

-- Idempotent create-or-update of one bar from its cfg.
function ns.ApplyBar(id)
    local profile = ns.GetProfile()
    if not profile then return end
    local cfg = ns.GetBar(id)
    local rec = live[id]

    -- An existing implicitly-protected bar (secure children) cannot be
    -- sized, positioned, or hidden in combat. Defer the whole apply to
    -- regen; the bar keeps its current state for the fight (runtime
    -- visibility stays alpha-based and unaffected).
    if rec and rec.bar and InCombatLockdown() and rec.bar:IsProtected() then
        ns.DeferUntilOOC("applybar:" .. id, function() ns.ApplyBar(id) end)
        return
    end

    -- "Never" visibility = fully disabled: the bar does NO work (no
    -- instances, no events, no ticks). A stray cfg.enabled key may still
    -- exist in old stored data -- it is deliberately IGNORED everywhere;
    -- visibility is the only disable channel.
    if ns.VisIsNever(cfg) then
        if rec and rec.enabled then
            for _, inst in pairs(rec.insts) do
                if inst.Disable then inst:Disable() end
            end
            rec.bar:Hide()
            rec.enabled = false
        end
        if AfterBarStateChange then AfterBarStateChange() end
        return
    end

    if not rec then
        rec = { slots = {}, insts = {}, assigned = {}, enabled = false }
        rec.bar = CreateFrame("Frame", "EllesmereUIDataBarsBar" .. id, UIParent)
        rec.bar:SetFrameStrata("MEDIUM")
        rec.bar:SetFrameLevel(10)
        rec.bar:SetMovable(true)
        rec.bar:EnableMouse(false)
        rec.bar:SetClampedToScreen(true)
        rec.bar._edbBorder = PP.CreateBorder(rec.bar, 0, 0, 0, 0.8, 1, "OVERLAY", 7)
        -- Anchor-driven size changes (full-length bars stretching with the
        -- screen) re-solve the layout; RequestLayout coalesces, and the
        -- combat gate defers protected bars to regen.
        rec.bar:HookScript("OnSizeChanged", function() ns.RequestLayout(id) end)
        rec.ctx = MakeBarCtx(id)
        rec.ctx.frame = rec.bar
        live[id] = rec
        RegisterBarMouseoverProxy(id)
    end

    -- Bar Strata (cfg.barStrata, Visibility-row cog). nil = "MEDIUM" (the
    -- hardcoded creation-time value, so an unset bar renders byte-identically).
    -- Applied on EVERY apply, not just creation, so a change lands without a
    -- reload. SetFrameStrata RE-STACKS children's levels too, so they're
    -- re-asserted right after: bar at 10, border at bar + 1 (slots/content
    -- re-stack on their own). Combat-safe: the protected-bar gate above
    -- already returned, so a protected bar never reaches this in lockdown.
    rec.bar:SetFrameStrata(cfg.barStrata or "MEDIUM")
    rec.bar:SetFrameLevel(10)
    if rec.bar._edbBorder then
        rec.bar._edbBorder:SetFrameLevel(rec.bar:GetFrameLevel() + 1)
    end

    local wasDisabled = not rec.enabled
    rec.enabled = true
    rec.ctx.cfg = cfg

    -- Size (raw px; the border pixel-snaps itself)
    local vertical = cfg.orientation == "V"
    rec.bar:SetSize(ns.BarCfgSize(cfg))

    ApplyBarPosition(id)
    -- Back onto its unlock anchor (nil until the unlock core is built).
    if EllesmereUI.ReapplyUnlockAnchor then EllesmereUI.ReapplyUnlockAnchor("EDB_" .. id) end
    ApplyThemeToHost(rec.bar, cfg.theme, cfg.barTexture, not cfg.hideBorder)
    ns.ApplyBarBorderStyle(rec.bar, cfg)
    ns.RoundBarHost(rec.bar, cfg)

    -- Reconcile block instances against cfg.blocks
    local want = {}
    for i = 1, #cfg.blocks do
        want[cfg.blocks[i].id] = cfg.blocks[i]
    end
    local rebound = false
    for blockId, inst in pairs(rec.insts) do
        local b = want[blockId]
        if not b or b.type ~= inst._edbType then
            if inst.Disable then inst:Disable() end
            if inst.Destroy then inst:Destroy() end
            rec.insts[blockId] = nil
            rec.assigned[blockId] = nil
            local slot = rec.slots[blockId]
            if slot then
                slot:Hide()
                -- The block's frames stay parented to its content, and Destroy
                -- only hides it; a later block with this id (another type, or a
                -- profile switch) would show them again. Retire it so EnsureSlot
                -- builds a fresh one.
                local content = slot._edbContent
                if content and not (InCombatLockdown() and content:IsProtected()) then
                    content:Hide()
                    slot._edbContent = nil
                end
            end
        elseif inst.cfg ~= b then
            -- The same block in another settings table (a profile switch): its
            -- frames stay, its settings are the new table's.
            inst:Rebind(b)
            rebound = true
        end
    end
    for blockId, slot in pairs(rec.slots) do
        if not want[blockId] then slot:Hide() end
    end

    for i = 1, #cfg.blocks do
        local b = cfg.blocks[i]
        -- A saved block whose type has no factory on this client (a block
        -- from the other client's profile) builds no slot, so it draws no
        -- background or hover region; the layout skips a missing slot.
        if ns.BlockFactories[b.type] then
            local slot = EnsureSlot(rec, b)
            ApplyBlockDecor(slot, b, cfg)
            AnchorContent(slot, b, vertical, cfg)
            local inst = rec.insts[b.id]
            if not inst then
                local factory = ns.BlockFactories[b.type]
                if factory then
                    inst = factory(b, slot, slot._edbContent, rec.ctx)
                    if inst then
                        inst._edbType = b.type
                        rec.insts[b.id] = inst
                        if inst.Enable then inst:Enable() end
                    end
                end
            elseif wasDisabled then
                -- Re-enabling a previously disabled bar: instance Enable is
                -- idempotent (re-registers events + heartbeat under the same key).
                if inst.Enable then inst:Enable() end
            end
        end
    end

    rec.bar:Show()

    if rebound then
        -- An open tooltip describes the old settings; a block that keeps its
        -- own up to date shows it again from Refresh.
        ns.Tip_Hide()
        -- Some blocks only lay out out of combat: once more when it ends.
        if InCombatLockdown() then
            ns.DeferUntilOOC("applybar:" .. id, function() ns.ApplyBar(id) end)
        end
    end

    for i = 1, #cfg.blocks do
        local inst = rec.insts[cfg.blocks[i].id]
        if inst and inst.Refresh then inst:Refresh() end
    end

    ns.RequestLayout(id)
    if AfterBarStateChange then AfterBarStateChange() end
    -- Enabled after registration: getFrame was nil, so install the unlock hooks
    -- and bring held followers to the bar.
    if wasDisabled and ns._edbUnlockRegistered then
        ns.RegisterAllUnlockElements()
        if EllesmereUI.PropagateAnchorChain then EllesmereUI.PropagateAnchorChain("EDB_" .. id) end
    end
end

-- Theme-only fast path (live slider / swatch feedback).
function ns.ApplyTheme(id)
    local rec = live[id]
    local cfg = ns.GetBar(id)
    if not (rec and rec.bar and cfg) then return end
    ApplyThemeToHost(rec.bar, cfg.theme, cfg.barTexture, not cfg.hideBorder)
    ns.ApplyBarBorderStyle(rec.bar, cfg)
    ns.RoundBarHost(rec.bar, cfg)
end

function ns.GetLiveAutoLength(barId, blockId)
    local rec = live[barId]
    if not rec then return nil end
    local inst = rec.insts[blockId]
    if inst and inst.GetAutoLength then return inst:GetAutoLength(), inst._edbCut, inst._edbCutAdd end
    return nil
end

-- Effective share of the TOTAL bar for one block in percentage points,
-- matching SolveLayout. Lives below the live table (unlike the pure solver)
-- since Auto Sized blocks need the real bar length and live content
-- measurements; falls back to configured length for unbuilt bars.
function ns.NormalizedShare(barCfg, blockId)
    if not barCfg or #barCfg.blocks == 0 then return 0 end
    local rec = live[barCfg.id]
    local L
    if rec and rec.bar then
        if barCfg.orientation == "V" then
            L = rec.bar:GetHeight()
        else
            L = rec.bar:GetWidth()
        end
    end
    if not L or L < 2 then
        if barCfg.lengthMode == "full" then
            if barCfg.orientation == "V" then
                L = UIParent:GetHeight()
            else
                L = UIParent:GetWidth()
            end
        else
            L = barCfg.length or 400
        end
    end
    L = L - 2 * EDGE_PAD
    if L < 1 then L = 1 end
    local function measure(b)
        local inst = rec and rec.insts[b.id]
        if inst and inst.GetAutoLength then return inst:GetAutoLength() or 0, inst._edbCut, inst._edbCutAdd end
        return 0
    end
    local segs = ns.SolveLayout(barCfg, L, measure)
    for i = 1, #segs do
        if segs[i].block.id == blockId then
            return segs[i].px * 100 / L
        end
    end
    return 0
end

-------------------------------------------------------------------------------
--  Visibility runtime
--  ERB model: one engine-owned event frame, registered only while at least
--  one enabled bar exists. Mouseover reveal goes through per-bar plain-table
--  poll proxies (never EnableMouse on the real bar).
-------------------------------------------------------------------------------
ns.EDB_VIS_CAPS = { partyIncludesRaid = false, luaDragonriding = true }

-- Bar visibility = ALPHA ONLY. A bar hosting a secure block (micromenu
-- passthrough, travel hearth) is IMPLICITLY PROTECTED: EnableMouse/Show/Hide on it in
-- combat is ADDON_ACTION_BLOCKED (the parent SetElementVisibility helper toggles
-- EnableMouse, so it must never touch these bars). SetAlpha is combat-legal on
-- protected frames, and the bar never has mouse enabled anyway.
local function SetBarAlphaVisible(rec, visible)
    if rec and rec.bar then
        rec.bar:SetAlpha(visible and 1 or 0)
    end
end

-- Protected slots whose buttons take no clicks for this fight anyway (OpenProtectedSlots).
local mutedSlots = {}

-- Over the content of a protected slot that has to stay up on a hidden bar: a plain
-- frame of ours, which may come and go in combat, takes the clicks the buttons under
-- it would act on. Hovering passes through.
local function CatchClicks(slot, on)
    local content = slot._edbContent
    local catcher = content and content._edbClickCatcher
    if on then
        if not catcher then
            catcher = CreateFrame("Frame", nil, content)
            catcher:SetAllPoints(content)
            catcher:EnableMouse(true)
            catcher:SetMouseMotionEnabled(false)
            content._edbClickCatcher = catcher
        end
        -- Every time: a new Bar Strata stacks the content's frames again.
        catcher:SetFrameLevel(content:GetFrameLevel() + 50)
    end
    if catcher then catcher:SetShown(on) end
end

-- Alpha alone leaves SECURE travel/micromenu buttons click-interactive while invisible.
-- Slots are OUR insecure frames, so toggling their shown state suppresses every child
-- at once; the bar frame stays shown so the mouseover poll keeps measuring it (layout
-- reads rec.contentShown for the same gate, so relayouts while hidden can't resurrect
-- click-catchers). Slots hosting secure blocks are implicitly protected in combat --
-- those flips defer (rec.contentDeferred) and REGEN_ENABLED re-applies them; alpha 0
-- and CatchClicks cover a held hide, and OpenProtectedSlots shows them before the
-- lockdown, so a bar that comes up mid-fight has them.
local function SetBarContentShown(id, shown)
    local rec = live[id]
    if not rec then return end
    shown = shown and true or false
    if (rec.contentShown ~= false) == shown and not rec.contentDeferred then
        return
    end
    rec.contentShown = shown
    rec.contentDeferred = nil
    local inCombat = InCombatLockdown()
    local function apply(slot, s)
        local held = false
        if slot:IsShown() ~= s then
            held = inCombat and slot:IsProtected()
            if held then
                rec.contentDeferred = true
            else
                slot:SetShown(s)
            end
        end
        CatchClicks(slot, held and not s and not mutedSlots[slot])
    end
    if not shown then
        for _, slot in pairs(rec.slots) do apply(slot, false) end
    else
        -- Re-show only the slots belonging to CURRENT blocks; slots orphaned
        -- by block removal stay hidden.
        local cfg = rec.ctx and rec.ctx.cfg
        if cfg and cfg.blocks then
            for i = 1, #cfg.blocks do
                local slot = rec.slots[cfg.blocks[i].id]
                if slot then apply(slot, true) end
            end
        end
    end
end

-- 8 percent white wash on a block's LIVE slot while its settings section is
-- hovered in the options (the options page drives this; nil clears).
local _editHL
function ns.SetBlockEditHighlight(barId, blockId)
    if _editHL then
        local rec = live[_editHL.barId]
        local slot = rec and rec.slots[_editHL.blockId]
        if slot and slot._edbEditHL then slot._edbEditHL:Hide() end
        _editHL = nil
    end
    if not (barId and blockId) then return end
    local rec = live[barId]
    local slot = rec and rec.slots[blockId]
    if not slot then return end
    if not slot._edbEditHL then
        local t = slot:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetAllPoints(slot)
        t:SetColorTexture(1, 1, 1, 0.15)
        slot._edbEditHL = t
    end
    slot._edbEditHL:Show()
    _editHL = { barId = barId, blockId = blockId }
end

local visRuntime = {}
do
    local visFrame
    local st = {}

    local VIS_EVENTS = {
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD",
        "PLAYER_TARGET_CHANGED", "GROUP_ROSTER_UPDATE",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_CAN_GLIDE_CHANGED",
        "ZONE_CHANGED_NEW_AREA", "UPDATE_SHAPESHIFT_FORM",
        "PLAYER_ENTERING_WORLD", "PLAYER_UPDATE_RESTING",
        "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
    }

    -- The combat state an event itself brings, so its pass does not depend on the shared
    -- dispatcher (EllesmereUI.IsInCombat) having handled it first. As there, a dead
    -- player is out of combat: a death can come with no PLAYER_REGEN_ENABLED.
    local COMBAT_EDGE = {
        PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = false, PLAYER_DEAD = false,
    }

    -- Legacy scalar evaluation for the modes the multi engine declines.
    -- in_party and in_raid are disjoint: a raid group only matches in_raid.
    local function LegacyScalar(mode, inCombat)
        mode = mode or "always"
        if mode == "always" then return true end
        if mode == "never" then return false end
        if mode == "mouseover" then return "mouseover" end
        if mode == "in_combat" then return inCombat end
        if mode == "out_of_combat" then return not inCombat end
        local inRaid = IsInRaid()
        local inGroup = IsInGroup()
        if mode == "in_raid" then return inRaid end
        if mode == "in_party" then return inGroup and not inRaid end
        if mode == "solo" then return not inGroup end
        return true
    end

    -- bar id -> the proxy registered with the hover scan. The scan keeps each answer
    -- until the visibility dispatcher's next event, and a settings or profile apply is
    -- none: a bar whose eligibility changes has its answer dropped.
    local moProxies = {}

    local function SetHoverEligible(id, on)
        if ns._moEligible[id] == on then return end
        ns._moEligible[id] = on
        if moProxies[id] then EllesmereUI.InvalidateMouseoverTarget(moProxies[id]) end
    end

    function ns.UpdateAllBarVisibility(inCombat)
        local profile = ns.GetProfile()
        if not profile then return end
        if inCombat == nil then
            -- The shared state is read once as the world loads, where a /reload in a
            -- fight can still read as out of combat: the lockdown itself counts too,
            -- except on a dead player, whose combat can end without its event.
            inCombat = EllesmereUI.IsInCombat() or (InCombatLockdown() and not UnitIsDeadOrGhost("player"))
        end
        local bars = profile.bars
        for i = 1, #bars do
            local cfg = bars[i]
            local rec = live[cfg.id]
            if rec and rec.enabled then
                local vis
                if EllesmereUI.CheckVisibilityOptions(cfg) then
                    vis = false
                else
                    st.inCombat = inCombat
                    st.inRaid = IsInRaid()
                    st.inParty = (not st.inRaid) and IsInGroup()
                    local ext
                    if EllesmereUI.EvalVisibilityExtended then
                        ext = EllesmereUI.EvalVisibilityExtended(cfg, "visibility", st, ns.EDB_VIS_CAPS)
                    end
                    if ext ~= nil then vis = ext else vis = LegacyScalar(cfg.visibility, inCombat) end
                end
                if vis == "mouseover" then
                    -- The hover scan acts on edges only, so a bar that was already
                    -- hover-gated keeps its state; a newly gated one starts hidden.
                    local shown = ns._moEligible[cfg.id] and rec.contentShown
                    SetHoverEligible(cfg.id, true)
                    SetBarAlphaVisible(rec, shown)
                    SetBarContentShown(cfg.id, shown)
                else
                    SetHoverEligible(cfg.id, nil)
                    SetBarAlphaVisible(rec, vis and true or false)
                    SetBarContentShown(cfg.id, vis and true or false)
                end
            else
                SetHoverEligible(cfg.id, nil)
            end
        end
    end

    -- Frames in our slots whose mouse is off for this fight: 1 = clicks, 2 = motion, 3 = both.
    local mutedMouse = {}

    local function RestoreMouse()
        for frame, was in pairs(mutedMouse) do
            if was ~= 2 then frame:SetMouseClickEnabled(true) end
            if was ~= 1 then frame:SetMouseMotionEnabled(true) end
        end
        wipe(mutedMouse)
        wipe(mutedSlots)
    end

    local function MuteMouse(frame, keepMotion)
        local click = frame:IsMouseClickEnabled()
        local motion = not keepMotion and frame:IsMouseMotionEnabled()
        if click then frame:SetMouseClickEnabled(false) end
        if motion then frame:SetMouseMotionEnabled(false) end
        if click or motion then
            mutedMouse[frame] = (click and 1 or 0) + (motion and 2 or 0)
        end
        for _, child in ipairs({ frame:GetChildren() }) do MuteMouse(child, keepMotion) end
    end

    -- PLAYER_REGEN_DISABLED only, after the visibility pass: InCombatLockdown() can report
    -- true already, but protected calls are legal until the handler returns. Shows every
    -- protected slot for the fight. On a bar that is hidden now they take no clicks until
    -- combat ends, and no hover either unless hovering is what reveals the bar. One this
    -- pass opens on a bar that is up takes no clicks either: the bar can hide again during
    -- the fight, and the slot could not close with it.
    local function OpenProtectedSlots()
        RestoreMouse()
        for id, rec in pairs(live) do
            local cfg = rec.enabled and rec.ctx.cfg
            if cfg then
                for i = 1, #cfg.blocks do
                    local slot = rec.slots[cfg.blocks[i].id]
                    if slot and slot:IsProtected() then
                        local hidden, opened = rec.contentShown == false, not slot:IsShown()
                        slot:Show()
                        if hidden then rec.contentDeferred = true end
                        if hidden or opened then
                            mutedSlots[slot] = true
                            MuteMouse(slot, not hidden or ns._moEligible[id])
                        end
                    end
                end
            end
        end
        if next(mutedMouse) then ns.CombatQueue.Defer("edbmouse", RestoreMouse) end
    end

    local function OnVisEvent(_, event)
        ns.UpdateAllBarVisibility(COMBAT_EDGE[event])
        if event == "PLAYER_REGEN_DISABLED" then
            OpenProtectedSlots()
        elseif next(mutedMouse) and not InCombatLockdown() then
            RestoreMouse()
        end
    end

    local function AnyEnabledBar()
        local profile = ns.GetProfile()
        if not profile then return false end
        local bars = profile.bars
        for i = 1, #bars do
            if not ns.VisIsNever(bars[i]) then
                return true
            end
        end
        return false
    end

    function visRuntime.UpdateEventRegistration()
        if AnyEnabledBar() then
            if not visFrame then
                visFrame = CreateFrame("Frame")
                visFrame:SetScript("OnEvent", OnVisEvent)
            end
            for _, e in ipairs(VIS_EVENTS) do visFrame:RegisterEvent(e) end
            if EllesmereUI._hasGlidingEvent then
                visFrame:RegisterEvent("PLAYER_IS_GLIDING_CHANGED")
            end
        elseif visFrame then
            visFrame:UnregisterAllEvents()
        end
    end

    -- Per-bar mouseover poll proxy: plain table, registered once per bar id.
    -- The shared poll only touches the proxy; Show/Hide route through
    -- SetBarAlphaVisible (alpha-only), never EnableMouse on the bar.
    RegisterBarMouseoverProxy = function(id)
        if moProxies[id] then return end
        if not EllesmereUI.RegisterMouseoverTarget then return end
        local proxy = {}
        moProxies[id] = proxy
        proxy.GetRect = function()
            local rec = live[id]
            if rec and rec.bar then return rec.bar:GetRect() end
            return nil
        end
        proxy.GetEffectiveScale = function()
            local rec = live[id]
            if rec and rec.bar then return rec.bar:GetEffectiveScale() end
            return 1
        end
        proxy.SetAlpha = function() end
        proxy.EnableMouse = function() end
        proxy.Show = function()
            local rec = live[id]
            -- The poll caches its isActive answer: a bar deleted in combat must
            -- not come back on hover before it is torn down.
            if rec and rec.bar and ns._moEligible[id] then
                SetBarAlphaVisible(rec, true)
                SetBarContentShown(id, true)
            end
        end
        proxy.Hide = function()
            local rec = live[id]
            if rec and rec.bar and ns._moEligible[id] then
                SetBarAlphaVisible(rec, false)
                SetBarContentShown(id, false)
            end
        end
        EllesmereUI.RegisterMouseoverTarget(proxy, function()
            if ns._moEligible[id] then return true end
            return false
        end)
    end
end

-------------------------------------------------------------------------------
--  Display-size events (full-screen-length bars only)
-------------------------------------------------------------------------------
local dispRuntime = {}
do
    local dispFrame

    -- Full-length and edge-snapped bars are placed from UIParent's size.
    local function FollowsScreen(cfg)
        return cfg.lengthMode == "full" or (cfg.snapEdge and cfg.snapEdge ~= "none")
    end

    local function AnyScreenBar()
        local profile = ns.GetProfile()
        if not profile then return false end
        local bars = profile.bars
        for i = 1, #bars do
            if not ns.VisIsNever(bars[i]) and FollowsScreen(bars[i]) then
                return true
            end
        end
        return false
    end

    local function OnDispEvent()
        local profile = ns.GetProfile()
        if not profile then return end
        ns.WipeFitCache()
        local bars = profile.bars
        for i = 1, #bars do
            if FollowsScreen(bars[i]) then
                ns.ApplyBar(bars[i].id)
            end
        end
    end

    -- UIParent:SetScale (login, scale slider) fires no event: follow its size too.
    -- The two events and the size change all land in one pass on the next frame.
    local sizeQueued
    local function FlushSized()
        sizeQueued = false
        OnDispEvent()
    end
    local function OnUIParentSized()
        if sizeQueued then return end
        sizeQueued = true
        C_Timer.After(0, FlushSized)
    end

    function dispRuntime.UpdateEventRegistration()
        if AnyScreenBar() then
            if not dispFrame then
                dispFrame = CreateFrame("Frame", nil, UIParent)
                dispFrame:SetAllPoints(UIParent)
                dispFrame:SetScript("OnEvent", OnUIParentSized)
            end
            dispFrame:RegisterEvent("DISPLAY_SIZE_CHANGED")
            dispFrame:RegisterEvent("UI_SCALE_CHANGED")
            dispFrame:SetScript("OnSizeChanged", OnUIParentSized)
        elseif dispFrame then
            dispFrame:UnregisterAllEvents()
            dispFrame:SetScript("OnSizeChanged", nil)
        end
    end
end

-- Recompute every cross-cutting gate after any bar state change.
AfterBarStateChange = function()
    visRuntime.UpdateEventRegistration()
    dispRuntime.UpdateEventRegistration()
    ns.UpdateAllBarVisibility()
    if ns.RefreshMicroMenuHider then ns.RefreshMicroMenuHider() end
end

-------------------------------------------------------------------------------
--  Unlock mode
--  One element per bar, key "EDB_<id>". Elements are NEVER unregistered: a
--  bar deleted mid-session leaves its element with isHidden true / getFrame
--  nil (mover goes dormant, anchors survive); the retired id just is not
--  registered again next login.
-------------------------------------------------------------------------------
local BAR_SIZE_FIELDS = { "length", "thickness" }
local function MakeBarElement(barId, orderIdx)
    local function cfgOf() return ns.GetBar(barId) end
    local cfgNow = cfgOf()
    local label = "DataBar " .. barId
    if cfgNow and cfgNow.name then label = cfgNow.name end
    -- Unlock resize: ApplyBar moved the bar to its stored spot, so return it to
    -- the mover. A snapped bar keeps its edge, a linked one the place its link gives it.
    local function holdAtMover(cfg)
        if cfg.snapEdge and cfg.snapEdge ~= "none" then return end
        local key = "EDB_" .. barId
        if EllesmereUI._unlockActive and not EllesmereUI.UnlockAnchorPlaces(key) then
            EllesmereUI.RepositionBarToMover(key)
        end
    end
    return EllesmereUI.MakeUnlockElement({
        key      = "EDB_" .. barId,
        label    = label,
        group    = "DataBars",
        order    = 700 + orderIdx,
        -- ApplyBarPosition is the sole position authority: full-screen/edge-snap
        -- recompute the anchor from cfg, so re-applying the stored CENTER
        -- position here would clobber it (a bar switched H->V would re-pin at
        -- the old horizontal center every login/resize). Delegates to
        -- applyPosition instead; mover, save/load, anchors are unaffected.
        noInitHook = true,
        getFrame = function()
            local rec = live[barId]
            local cfg = cfgOf()
            if rec and rec.enabled and cfg then
                return rec.bar
            end
            return nil
        end,
        getSize  = function()
            local rec = live[barId]
            if rec and rec.enabled then return rec.bar:GetSize() end
            -- A disabled bar has no frame, or one its settings have left behind.
            -- Unlock Mode writes this size back through setWidth / setHeight on
            -- a discard, so it has to be the stored one.
            local cfg = cfgOf()
            if cfg then return ns.BarCfgSize(cfg) end
            return 0, 0
        end,
        getSettingSize = function()
            local cfg = cfgOf()
            if cfg then return ns.BarCfgSize(cfg) end
        end,
        -- The on-screen size swaps with the orientation, and a Full Screen
        -- bar's is the screen's, not its Length.
        sizeFromStore = true,
        sizeStore = function()
            return cfgOf(), BAR_SIZE_FIELDS, function() ns.ApplyBar(barId) end
        end,
        savePos  = function(_, pt, rpt, x, y)
            local cfg = cfgOf()
            if not cfg then return end
            local sp = cfg.savedPos
            local moved = not (sp and sp.point == pt and (sp.relPoint or sp.point) == rpt
                and sp.x == x and sp.y == y)
            cfg.savedPos = { point = pt, relPoint = rpt, x = x, y = y }
            -- A real move un-snaps the bar: it is no longer flush to the edge,
            -- so the setting reverting to None reflects reality (and applyPos
            -- would otherwise fight the drag). A Cancel restores the same spot.
            if moved and cfg.snapEdge and cfg.snapEdge ~= "none" then
                cfg.snapEdge = "none"
            end
        end,
        loadPos  = function()
            local cfg = cfgOf()
            local sp = cfg and cfg.savedPos
            if not (sp and sp.point) then return nil end
            return { point = sp.point, relPoint = sp.relPoint, x = sp.x, y = sp.y }
        end,
        clearPos = function()
            local cfg = cfgOf()
            if cfg then cfg.savedPos = nil end
        end,
        applyPos = function()
            ApplyBarPosition(barId)
        end,
        -- Width/height matches NEVER override full-screen mode on the along-axis:
        -- ApplyAllWidthHeightMatches re-applies stored matches on EVERY login,
        -- so flipping lengthMode to custom here would silently revert a Full
        -- Screen bar every /reload. Full wins; turn Full Screen off first to
        -- use the match. Cross-axis (thickness) always applies.
        setWidth = function(_, w)
            local cfg = cfgOf()
            if not cfg then return end
            w = floor((w or 0) + 0.5)
            if w < 16 then w = 16 end
            local oldW
            if cfg.orientation == "V" then
                oldW, cfg.thickness = cfg.thickness, w
            else
                if cfg.lengthMode == "full" then return end
                oldW, cfg.length = cfg.length, w
            end
            -- A size match re-applied at the size the bar already has (the
            -- settle pass re-runs every match after any element resizes)
            -- leaves nothing to rebuild.
            if EllesmereUI._propagatingMatch and oldW == w then return end
            ns.ApplyBar(barId)
            holdAtMover(cfg)
        end,
        setHeight = function(_, h)
            local cfg = cfgOf()
            if not cfg then return end
            h = floor((h or 0) + 0.5)
            if h < 16 then h = 16 end
            local oldH
            if cfg.orientation == "V" then
                if cfg.lengthMode == "full" then return end
                oldH, cfg.length = cfg.length, h
            else
                oldH, cfg.thickness = cfg.thickness, h
            end
            if EllesmereUI._propagatingMatch and oldH == h then return end
            ns.ApplyBar(barId)
            holdAtMover(cfg)
        end,
        isHidden = function()
            return cfgOf() == nil
        end,
        allowMatchSource = true,
    })
end

function ns.RegisterAllUnlockElements()
    if not (EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    local profile = ns.GetProfile()
    if not profile then return end
    local elements = {}
    for i = 1, #profile.bars do
        local barId = profile.bars[i].id
        elements[#elements + 1] = MakeBarElement(barId, i)
        -- Cog deep-link: unlock cog on this element opens the DataBars page on this bar.
        EllesmereUI._ELEMENT_SETTINGS_MAP = EllesmereUI._ELEMENT_SETTINGS_MAP or {}
        EllesmereUI._ELEMENT_SETTINGS_MAP["EDB_" .. barId] = { module = "EllesmereUIDataBars", page = "DataBars",
            preSelectFn = function()
                local p = ns.GetProfile()
                if p then p.selectedBarId = barId end
            end }
    end
    if #elements > 0 then
        EllesmereUI:RegisterUnlockElements(elements, "EllesmereUIDataBars")
        -- A mover built earlier this session keeps its label: re-read it
        -- (rename, undo/redo of create/delete, profile switch).
        if EllesmereUI.RefreshUnlockElementLabel then
            for i = 1, #elements do
                EllesmereUI.RefreshUnlockElementLabel(elements[i].key)
            end
        end
    end
    ns._edbUnlockRegistered = true
end

-- Compare Profiles (EUI_Profiles_Compare.lua): every bar of the profile in
-- use as plain geometry in UIParent units, read only, so a bar of the other
-- profile gets a ghost where it has no mover.
EllesmereUI._compareUnlockElements = EllesmereUI._compareUnlockElements or {}
EllesmereUI._compareUnlockElements.EllesmereUIDataBars = function()
    local profile = ns.GetProfile()
    local out = {}
    for i = 1, #((profile and profile.bars) or {}) do
        local cfg = profile.bars[i]
        local thickness = cfg.thickness or 30
        local length = cfg.length or 400
        local vertical = cfg.orientation == "V"
        if cfg.lengthMode == "full" then
            length = vertical and UIParent:GetHeight() or UIParent:GetWidth()
        end
        local w, h = length, thickness
        if vertical then w, h = thickness, length end
        local _, _, _, cx, cy = BarPlacement(cfg, w, h)
        local sp = cfg.savedPos
        local e = { key = "EDB_" .. cfg.id, label = cfg.name or EllesmereUI.Lf("DataBar %1$s", tostring(cfg.id)), w = w, h = h }
        if cx then
            e.point, e.relPoint, e.x, e.y = "CENTER", "BOTTOMLEFT", cx, cy
            -- an Unlock layout's position for the bar, moved to its edge too
            e.place = function(pos)
                local _, _, _, x, y = BarPlacement(setmetatable({ savedPos = pos }, { __index = cfg }), w, h)
                return { point = "CENTER", relPoint = "BOTTOMLEFT", x = x, y = y }
            end
        elseif sp and sp.point then
            e.point, e.relPoint, e.x, e.y = sp.point, sp.relPoint or sp.point, sp.x or 0, sp.y or 0
        else
            e.point, e.relPoint, e.x, e.y = "CENTER", "CENTER", 0, 0
        end
        out[#out + 1] = e
    end
    return out
end

-------------------------------------------------------------------------------
--  Templates + CRUD
-------------------------------------------------------------------------------
local TEMPLATES = {
    bottom = {
        -- 40px gaps, coin-colored gold, accent professions (left-aligned), 90% clock
        -- with 12-hour time, random-hearthstone travel block on the right edge.
        name = "Bottom Info Bar", orientation = "H", lengthMode = "full",
        length = 1200, thickness = 30, theme = "eui", snapEdge = "top",
        sizingMode = "auto", fillType = "clock", centerType = "clock",
        savedPos = { point = "BOTTOM", relPoint = "BOTTOM", x = 0, y = 0 },
        blocks = {
            { type = "micromenu", textYOff = 8, contentGapR = 40,
              settings = { help = false } },
            { type = "xprep", contentGapL = 40, contentGapR = 40 },
            { type = "spec", contentGapL = 40, contentGapR = 40 },
            { type = "durability", contentGapL = 40, contentGapR = 40,
              useIconDefaultColor = true,
              iconColor = { r = 1, g = 0.62, b = 0.25 } },
            { type = "clock", scale = 90,
              settings = { twentyFour = false } },
            { type = "profession", contentGapL = 40, contentGapR = 40,
              align = "LEFT", textXOff = 0,
              useIconAccentColor = true,
              iconColor = { r = 1, g = 0.55, b = 0.25 } },
            { type = "gold", contentGapL = 40, contentGapR = 40,
              useCoinColor = true, coinForced = true,
              useIconDefaultColor = true,
              color = { r = 1, g = 1, b = 1 },
              iconColor = { r = 1, g = 1, b = 1 } },
            { type = "fps", contentGapL = 40, contentGapR = 0 },
            { type = "ms", contentGapL = 0, contentGapR = 40 },
            { type = "travel", align = "RIGHT", xOff = -5, contentGapL = 40,
              useIconDefaultColor = true,
              iconColor = { r = 0.35, g = 0.72, b = 1 },
              settings = { hsChoice = "random" } },
        },
    },
    minimapc = {
        name = "Minimap Companion", orientation = "H", lengthMode = "custom",
        length = 220, thickness = 24, theme = "modern",
        sizingMode = "even",
        savedPos = { point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -4, y = -240 },
        blocks = { { type = "clock" }, { type = "fps" }, { type = "ms" } },
    },
    microstrip = {
        name = "Micro Menu Strip", orientation = "H", lengthMode = "custom",
        length = 420, thickness = 28, theme = "modern",
        sizingMode = "auto",
        savedPos = { point = "BOTTOMRIGHT", relPoint = "BOTTOMRIGHT", x = -4, y = 4 },
        blocks = { { type = "micromenu" } },
    },
    empty = {
        name = "New DataBar", orientation = "H", lengthMode = "custom",
        length = 400, thickness = 30, theme = "eui",
        sizingMode = "auto",
        savedPos = nil,
        blocks = {},
    },
}

local function UniqueBarName(base)
    local profile = ns.GetProfile()
    if not profile then return base end
    local function taken(n)
        for i = 1, #profile.bars do
            if profile.bars[i].name == n then return true end
        end
        return false
    end
    if not taken(base) then return base end
    local n = 2
    while taken(base .. " " .. n) do n = n + 1 end
    return base .. " " .. n
end

-- Appends a block of typeKey to the bar and applies. Returns the blockCfg.
function ns.AddBlock(barId, typeKey)
    local cfg = ns.GetBar(barId)
    if not cfg then return nil end
    if not ns.BLOCK_DEFAULTS[typeKey] then return nil end
    cfg.nextBlockId = (cfg.nextBlockId or 0) + 1
    local b = {
        id       = cfg.nextBlockId,
        type     = typeKey,
        align    = "CENTER",
        xOff     = 0,
        yOff     = 0,
        bg       = nil,
        settings = DeepCopy(ns.BLOCK_DEFAULTS[typeKey]),
    }
    -- Micro menu counters default 8px above their buttons via the SAME
    -- textYOff the Text Position cog edits, so ONE value owns the counter
    -- position (anchor is plain button-center).
    if typeKey == "micromenu" then b.textYOff = 8 end
    cfg.blocks[#cfg.blocks + 1] = b
    ns.ApplyBar(barId)
    return b
end

function ns.RemoveBlock(barId, blockId)
    local cfg = ns.GetBar(barId)
    if not cfg then return end
    for i = 1, #cfg.blocks do
        if cfg.blocks[i].id == blockId then
            tremove(cfg.blocks, i)
            break
        end
    end
    -- Center is optional: removing the centered block just clears the
    -- designation (fill heals to the last block via EnsureFillBlock).
    if cfg.centerBlockId == blockId then cfg.centerBlockId = nil end
    ns.ApplyBar(barId)
end

function ns.MoveBlock(barId, blockId, delta)
    local cfg = ns.GetBar(barId)
    if not cfg then return end
    local _, idx = GetBlock(cfg, blockId)
    if not idx then return end
    local target = idx + (delta or 0)
    if target < 1 or target > #cfg.blocks then return end
    cfg.blocks[idx], cfg.blocks[target] = cfg.blocks[target], cfg.blocks[idx]
    ns.ApplyBar(barId)
end

-- Designates blockId as the bar's Fill Remaining block (auto mode). The
-- previous fill block simply stops being it -- one fill per bar always.
-- A block may fill AND be Force Centered: its slot then absorbs the whole
-- middle span with the content pinned at true center.
function ns.SetFillBlock(barId, blockId)
    local cfg = ns.GetBar(barId)
    local b = GetBlock(cfg, blockId)
    if not b then return end
    cfg.fillBlockId = blockId
    ns.ApplyBar(barId)
end

-- Designates blockId as the bar's Force Centered block (auto mode; nil
-- clears). At most one per bar.
function ns.SetCenterBlock(barId, blockId)
    local cfg = ns.GetBar(barId)
    if not cfg then return end
    if blockId ~= nil then
        local b = GetBlock(cfg, blockId)
        if not b then return end
    end
    cfg.centerBlockId = blockId
    ns.ApplyBar(barId)
end

-- Drag-reorder commit: move a block to boundary index newIndex (1-based,
-- in the PRE-removal indexing of the blocks array, n+1 = after the last).
function ns.MoveBlockTo(barId, blockId, newIndex)
    local cfg = ns.GetBar(barId)
    if not cfg then return end
    local from
    for i = 1, #cfg.blocks do
        if cfg.blocks[i].id == blockId then from = i break end
    end
    if not from then return end
    local b = table.remove(cfg.blocks, from)
    local to = newIndex or (from + 1)
    if to > from then to = to - 1 end
    if to < 1 then to = 1 end
    if to > #cfg.blocks + 1 then to = #cfg.blocks + 1 end
    table.insert(cfg.blocks, to, b)
    ns.ApplyBar(barId)
end

-- Divider commit: A gets newAWeight, B gets (frozen pair budget - A).
function ns.TransferPct(barId, aBlockId, bBlockId, newAWeight)
    local cfg = ns.GetBar(barId)
    local a = GetBlock(cfg, aBlockId)
    local b = GetBlock(cfg, bBlockId)
    if not (a and b) then return end
    local budget = (a.widthPct or 10) + (b.widthPct or 10)
    local w = newAWeight or (budget / 2)
    if w < 0 then w = 0 end
    if w > budget then w = budget end
    a.widthPct = w
    b.widthPct = budget - w
    ns.RequestLayout(barId)
end

-- Creates a bar from a template ("bottom"|"minimapc"|"microstrip"|"empty"),
-- applies it, registers its unlock element and selects it.
function ns.CreateBar(templateKey)
    local profile = ns.GetProfile()
    if not profile then return nil end
    local t = TEMPLATES[templateKey]
    if not t then t = TEMPLATES.empty end
    profile.nextBarId = (profile.nextBarId or 0) + 1
    local id = profile.nextBarId
    local sp = nil
    if t.savedPos then
        sp = { point = t.savedPos.point, relPoint = t.savedPos.relPoint, x = t.savedPos.x, y = t.savedPos.y }
    end
    local cfg = {
        id          = id,
        name        = UniqueBarName(t.name),
        orientation = t.orientation,
        lengthMode  = t.lengthMode,
        length      = t.length,
        thickness   = t.thickness,
        snapEdge    = t.snapEdge,
        sizingMode  = t.sizingMode,
        fontScale   = 100,
        theme = {
            style       = t.theme,
            euiAlpha    = 0.5,
            modernColor = { r = 0.067, g = 0.067, b = 0.067, a = 0.95 },
        },
        visibility  = "always",
        savedPos    = sp,
        nextBlockId = 0,
        blocks      = {},
    }
    profile.bars[#profile.bars + 1] = cfg
    -- Template block entries may carry per-block overrides beyond the
    -- seeded defaults (gaps, align, offsets, color, settings tweaks).
    for _, bt in ipairs(t.blocks) do
        local b = ns.AddBlock(id, bt.type)
        if b then
            for k, v in pairs(bt) do
                if k == "settings" then
                    for sk, sv in pairs(v) do b.settings[sk] = DeepCopy(sv) end
                elseif k ~= "type" then
                    b[k] = DeepCopy(v)
                end
            end
        end
    end
    -- Template-designated Fill Remaining block (first block of fillType);
    -- otherwise EnsureFillBlock heals to the last block on first solve.
    if t.fillType then
        for i = 1, #cfg.blocks do
            if cfg.blocks[i].type == t.fillType then
                cfg.fillBlockId = cfg.blocks[i].id
                break
            end
        end
    end
    -- Template-designated Force Centered block (first block of centerType).
    -- Center and fill are combinable, so the fill block is a legal pick.
    if t.centerType then
        for i = 1, #cfg.blocks do
            local tb = cfg.blocks[i]
            if tb.type == t.centerType then
                cfg.centerBlockId = tb.id
                break
            end
        end
    end
    profile.selectedBarId = id
    ns.ApplyBar(id)
    ns.RegisterAllUnlockElements()
    return cfg
end

-- Removes the bar's cfg and tears the runtime down. Does NOT confirm (the
-- options UI shows the confirmation popup). The unlock element stays
-- registered and goes dormant; the id is never reused.
function ns.DeleteBar(id)
    local profile = ns.GetProfile()
    if not profile then return end
    for i = 1, #profile.bars do
        if profile.bars[i].id == id then
            tremove(profile.bars, i)
            break
        end
    end
    local rec = live[id]
    if rec then
        local function Teardown()
            for _, inst in pairs(rec.insts) do
                if inst.Disable then inst:Disable() end
                if inst.Destroy then inst:Destroy() end
            end
            wipe(rec.insts)
            rec.bar:Hide()
            rec.enabled = false
            live[id] = nil
        end
        if InCombatLockdown() and rec.bar:IsProtected() then
            -- The delete confirm outlives the options window, so it can be
            -- answered in combat: invisible now, torn down on regen. The record
            -- stays live until then, so a profile switch that brings this id
            -- back first re-uses the bar, and the teardown leaves it alone.
            SetBarAlphaVisible(rec, false)
            SetBarContentShown(id, false)
            ns.DeferUntilOOC("delbar:" .. id, function()
                if not ns.GetBar(id) then Teardown() end
            end)
        else
            Teardown()
        end
    end
    ns._moEligible[id] = nil
    if profile.selectedBarId == id then profile.selectedBarId = nil end
    AfterBarStateChange()
end

function ns.RenameBar(id, name)
    local cfg = ns.GetBar(id)
    if not cfg then return end
    if type(name) ~= "string" then return end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return end
    cfg.name = name
    -- Re-registration is a safe overwrite; it refreshes the mover label.
    ns.RegisterAllUnlockElements()
end

-------------------------------------------------------------------------------
--  Currency discovery (searchable picker source)
--  Expand collapsed headers, scan, restore in reverse order.
-------------------------------------------------------------------------------
function ns.BuildCurrencyList()
    local values, order = {}, {}
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize) then
        return values, order
    end
    local collapsed = {}
    local idx = 1
    while idx <= C_CurrencyInfo.GetCurrencyListSize() do
        local info = C_CurrencyInfo.GetCurrencyListInfo(idx)
        if info and info.isHeader and not info.isHeaderExpanded then
            collapsed[#collapsed + 1] = idx
            C_CurrencyInfo.ExpandCurrencyList(idx, true)
        end
        idx = idx + 1
    end
    for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
        local info = C_CurrencyInfo.GetCurrencyListInfo(i)
        if info and not info.isHeader then
            local link = C_CurrencyInfo.GetCurrencyListLink(i)
            local cID = nil
            if link then cID = C_CurrencyInfo.GetCurrencyIDFromLink(link) end
            if cID and not values[cID] then
                local cInfo = C_CurrencyInfo.GetCurrencyInfo(cID)
                local cName = info.name
                if cInfo and cInfo.name then cName = cInfo.name end
                if not cName then cName = tostring(cID) end
                values[cID] = cName
                order[#order + 1] = cID
            end
        end
    end
    for i = #collapsed, 1, -1 do
        C_CurrencyInfo.ExpandCurrencyList(collapsed[i], false)
    end
    return values, order
end

-------------------------------------------------------------------------------
--  LibDataBroker access (the "ldb" block type)
-------------------------------------------------------------------------------
-- The suite ships the library itself (EllesmereUI parent, beside the
-- CallbackHandler it needs) rather than borrowing it from whichever broker addon
-- happens to load: every broker we read sorts after EllesmereUIDataBars, so
-- borrowing would hand back nil at our load time. Resolved lazily all the same --
-- a half-updated install must go quiet here, not error.
local _ldb
function ns.GetLDB()
    if _ldb then return _ldb end
    if not LibStub then return nil end
    _ldb = LibStub:GetLibrary("LibDataBroker-1.1", true)
    return _ldb
end

-- Display label for one data object. The registered NAME is what the block
-- stores, so it always leads; a self-declared label that differs rides along in
-- grey, so a plugin that calls itself something other than its name is still
-- findable in the picker.
function ns.LDBLabel(name, obj)
    if not obj then return name end
    local lbl = obj.label
    if type(lbl) == "string" and lbl ~= "" and lbl ~= name then
        return name .. " |cff808080(" .. lbl .. ")|r"
    end
    return name
end

-- Every data source registered right now, sorted case-insensitively. Rebuilt at
-- each dropdown open (never cached): plugins register on their own schedule, and
-- some appear only after their addon finishes loading.
function ns.BuildLDBList()
    local values, order = {}, {}
    local LDB = ns.GetLDB()
    if not LDB then return values, order end
    for name, obj in LDB:DataObjectIterator() do
        values[name] = ns.LDBLabel(name, obj)
        order[#order + 1] = name
    end
    tsort(order, function(a, b) return a:lower() < b:lower() end)
    return values, order
end

-------------------------------------------------------------------------------
--  Lifecycle
-------------------------------------------------------------------------------
function WB:OnInitialize()
    self.db = EllesmereUI.Lite.NewDB("EllesmereUIDataBarsDB", defaults)
    -- Cross-character gold ledger is account data (EllesmereUIDB.goldLedger,
    -- EllesmereUI.GetGoldLedger()), not profile -- a profile-scoped copy would leak every
    -- character's name/realm/balance into export strings. Drop any old
    -- profile copy (don't migrate): on an imported profile it holds the
    -- exporter's characters, and the account store refills from play anyway.
    self.db.profile.characters = nil
end

function WB:OnEnable()
    local profile = ns.GetProfile()
    if not profile then return end
    for i = 1, #profile.bars do
        ns.ApplyBar(profile.bars[i].id)
    end
    -- Mid-combat /reload: lockdown has NOT re-engaged yet (same technique the suite
    -- uses elsewhere to position elements during the load screen), but RequestLayout's
    -- next-frame timer fires AFTER it does, so the protected-bar gate would freeze bars
    -- whose slots were never placed (blank until regen). Lay out synchronously NOW
    -- while still legal; the queued pass coalesces harmlessly.
    for i = 1, #profile.bars do
        ApplyLayout(profile.bars[i].id)
    end
    ns.RegisterAllUnlockElements()
    -- Zero-bars case: ApplyBar never ran, so recompute the gates once here.
    AfterBarStateChange()
end

function WB:OnDisable()
    local profile = ns.GetProfile()
    if not profile then return end
    for i = 1, #profile.bars do
        local rec = live[profile.bars[i].id]
        if rec and rec.enabled then
            for _, inst in pairs(rec.insts) do
                if inst.Disable then inst:Disable() end
            end
            rec.bar:Hide()
            rec.enabled = false
        end
    end
end

-------------------------------------------------------------------------------
--  Profile-swap apply hook. Profile system re-points db.profile then calls
--  this: retire live records whose bar ids are absent from the incoming
--  profile (ApplyBar treats missing cfg as disable), build the incoming
--  set, re-register unlock movers, re-sync every gate.
-------------------------------------------------------------------------------
_G._EDB_Apply = function()
    if not (WB.db and WB.db.profile) then return end
    if ns.WipeFitCache then ns.WipeFitCache() end
    for id in pairs(live) do
        ns.ApplyBar(id)
    end
    local profile = ns.GetProfile()
    for i = 1, #profile.bars do
        ns.ApplyBar(profile.bars[i].id)
    end
    ns.RegisterAllUnlockElements()
    AfterBarStateChange()
end

-- Class colored block texts and icons follow a new class color (a Spec block's icon
-- is class colored by default).
EllesmereUI.OnClassColorChanged(function()
    for _, rec in pairs(live) do
        if rec.enabled then
            for _, inst in pairs(rec.insts) do
                local b = inst.cfg
                if b and (b.useClassColor or b.useIconClassColor or b.type == "spec" or b.type == "dualspec")
                    and inst.Refresh then
                    inst:Refresh()
                end
            end
        end
    end
end)

_G._EDB_RegisterUnlock = function()
    ns.RegisterAllUnlockElements()
end

-------------------------------------------------------------------------------
--  Party Mode: spinning data bars. Each block orbits its own bar's centre,
--  like the action bar spin. Driver, combat pause and rest tracking live in
--  the shared engine (EllesmereUI.PartySpin_Create, EllesmereUI_PartyMode.lua).
-------------------------------------------------------------------------------
do
    local groups = {}
    local groupOf = setmetatable({}, { __mode = "k" })   -- bar rec -> reused group
    EllesmereUI.PartySpin_Create({
        target = "dataBars",
        collect = function()
            wipe(groups)
            for _, rec in pairs(live) do
                if rec.enabled and rec.bar and rec.slots then
                    local grp = groupOf[rec]
                    if not grp then
                        grp = { frames = {} }
                        groupOf[rec] = grp
                    end
                    grp.pivot = rec.bar
                    local list = grp.frames
                    wipe(list)
                    for _, slot in pairs(rec.slots) do list[#list + 1] = slot end
                    groups[#groups + 1] = grp
                end
            end
            return groups
        end,
    })
end

-- Party Mode visibility axis (Visibility > Party Mode): no game event, so the
-- core fires its own edge.
if EllesmereUI.RegisterVisEdge then
    EllesmereUI.RegisterVisEdge(function()
        if ns.UpdateAllBarVisibility then ns.UpdateAllBarVisibility() end
    end)
end
