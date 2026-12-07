if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI__General_Options.lua -- Global Settings module (CVar-based settings
--  shared by all EllesmereUI addons).
--
--  Default-application policy: EUI preferred defaults apply ONLY while
--  C_CVar.GetCVarInfo shows the CVar still at Blizzard's default (untouched
--  by player/other addon). Widgets always read the live CVar to stay in sync.
-------------------------------------------------------------------------------
local ADDON_NAME = ...

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-------------------------------------------------------------------------------
--  Page / section names
-------------------------------------------------------------------------------
-- Style, Glows, Fonts, Numbers and Colors are Appearance tabs (EUI_Appearance_Options.lua),
-- and the Textures cards sit on its Bars and Windows tabs.
local PAGE_GENERAL      = "General"
local PAGE_GAMEPAD    = "Gamepad"   -- controller settings page; body lives in EUI_Gamepad_Options.lua
local PAGE_PROFILES    = "Profiles"
local PAGE_PRESETS     = "Presets"   -- navigation tab over the presets subpage of the profiles page
local PAGE_WHATSNEW    = "Patch Notes"
local PAGE_LEGENDS     = "EUI Legends" -- the last Global Settings tab (suite builds only)
-- Reset ALL, the module resets and Uninstall EUI: tabs before EUI Legends; bodies in EUI_ResetUninstall_Options.lua.
local PAGE_RESET       = "Reset Settings"
local PAGE_UNINSTALL   = "Uninstall"

-- Profiles/Patch Notes are their own sidebar pages, not tabs under Global Settings. Keys match the sidebar buttons in EllesmereUI_Panel.lua.
local PROFILES_KEY     = "_EUIProfiles"
local PATCHNOTES_KEY   = "_EUIPatchNotes"

-- Standalone single-module builds rename the host addon to contain "Standalone". The What's New tab is suite-only, so it is never added to the page list there.
local IS_STANDALONE = type(ADDON_NAME) == "string" and ADDON_NAME:find("Standalone") ~= nil

-------------------------------------------------------------------------------
--  Combat Text Font: the dropdown both Global Settings > General > COMBAT and
--  the Appearance Text tab's GLOBAL FONT show (EllesmereUI._CombatTextFontCfg,
--  a new cfg and list per call, as each dropdown keeps its own). The engine
--  reads DAMAGE_TEXT_FONT once at login (EllesmereUIDB.fctFont, applied by
--  EllesmereUI_Startup.lua), so a pick asks for a logout.
-------------------------------------------------------------------------------
local FCT_FONT_DIR = "Interface\\AddOns\\EllesmereUI\\media\\fonts\\"
local function CombatTextFontList()
    local values = {
        _menuOpts = EllesmereUI.FONT_MENU_OPTS,
        ["default"]                                = { text = "Blizzard Default", font = "Fonts\\FRIZQT__.TTF" },
        [FCT_FONT_DIR .. "EUI Highway.ttf"]         = { text = EllesmereUI.FontDisplayName("Expressway"), font = FCT_FONT_DIR .. "EUI Highway.ttf" },
        [FCT_FONT_DIR .. "EUI Geometric.ttf"]        = { text = EllesmereUI.FontDisplayName("Avant Garde"), font = FCT_FONT_DIR .. "EUI Geometric.ttf" },
        [FCT_FONT_DIR .. "EUI Grotesk Bold.ttf"]         = { text = EllesmereUI.FontDisplayName("Arial Bold"), font = FCT_FONT_DIR .. "EUI Grotesk Bold.ttf" },
        [FCT_FONT_DIR .. "Poppins.ttf"]            = { text = "Poppins",               font = FCT_FONT_DIR .. "Poppins.ttf" },
        [FCT_FONT_DIR .. "FiraSans Medium.ttf"]    = { text = "Fira Sans Medium",      font = FCT_FONT_DIR .. "FiraSans Medium.ttf" },
        [FCT_FONT_DIR .. "EUI Highway Caps.ttf"]    = { text = EllesmereUI.FontDisplayName("Expressway CAPS"), font = FCT_FONT_DIR .. "EUI Highway Caps.ttf" },
        [FCT_FONT_DIR .. "Arial Narrow.ttf"]       = { text = EllesmereUI.FontDisplayName("Arial Narrow"), font = FCT_FONT_DIR .. "Arial Narrow.ttf" },
        [FCT_FONT_DIR .. "Changa.ttf"]             = { text = "Changa",                font = FCT_FONT_DIR .. "Changa.ttf" },
        [FCT_FONT_DIR .. "Cinzel Decorative.ttf"]  = { text = "Cinzel Decorative",     font = FCT_FONT_DIR .. "Cinzel Decorative.ttf" },
        [FCT_FONT_DIR .. "Exo.otf"]                = { text = "Exo",                   font = FCT_FONT_DIR .. "Exo.otf" },
        [FCT_FONT_DIR .. "FiraSans Bold.ttf"]      = { text = "Fira Sans Bold",        font = FCT_FONT_DIR .. "FiraSans Bold.ttf" },
        [FCT_FONT_DIR .. "FiraSans Light.ttf"]     = { text = "Fira Sans Light",       font = FCT_FONT_DIR .. "FiraSans Light.ttf" },
        [FCT_FONT_DIR .. "EUI Geometric Black.ttf"]     = { text = EllesmereUI.FontDisplayName("Future X Black"), font = FCT_FONT_DIR .. "EUI Geometric Black.ttf" },
        [FCT_FONT_DIR .. "EUI Narrow Heavy.ttf"] = { text = EllesmereUI.FontDisplayName("Gotham Narrow Ultra"), font = FCT_FONT_DIR .. "EUI Narrow Heavy.ttf" },
        [FCT_FONT_DIR .. "EUI Narrow Sans.ttf"]      = { text = EllesmereUI.FontDisplayName("Gotham Narrow"), font = FCT_FONT_DIR .. "EUI Narrow Sans.ttf" },
        [FCT_FONT_DIR .. "Russo One.ttf"]          = { text = "Russo One",             font = FCT_FONT_DIR .. "Russo One.ttf" },
        [FCT_FONT_DIR .. "Ubuntu.ttf"]             = { text = "Ubuntu",                font = FCT_FONT_DIR .. "Ubuntu.ttf" },
        [FCT_FONT_DIR .. "Homespun.ttf"]           = { text = "Homespun",              font = FCT_FONT_DIR .. "Homespun.ttf" },
        [FCT_FONT_DIR .. "EUI Poster Caps.ttf"]           = { text = EllesmereUI.FontDisplayName("HWT Artz"), font = FCT_FONT_DIR .. "EUI Poster Caps.ttf" },
        ["Fonts\\FRIZQT__.TTF"]                    = { text = "Friz Quadrata",         font = "Fonts\\FRIZQT__.TTF" },
        ["Fonts\\ARIALN.TTF"]                      = { text = "Arial",                 font = "Fonts\\ARIALN.TTF" },
        ["Fonts\\MORPHEUS.TTF"]                    = { text = "Morpheus",              font = "Fonts\\MORPHEUS.TTF" },
        ["Fonts\\skurri.ttf"]                      = { text = "Skurri",                font = "Fonts\\skurri.ttf" },
    }
    local order = {
        "default",
        FCT_FONT_DIR .. "EUI Highway.ttf",
        FCT_FONT_DIR .. "EUI Geometric.ttf",
        FCT_FONT_DIR .. "EUI Grotesk Bold.ttf",
        FCT_FONT_DIR .. "Poppins.ttf",
        FCT_FONT_DIR .. "FiraSans Medium.ttf",
        FCT_FONT_DIR .. "EUI Highway Caps.ttf",
        "---",
        FCT_FONT_DIR .. "Arial Narrow.ttf",
        FCT_FONT_DIR .. "Changa.ttf",
        FCT_FONT_DIR .. "Cinzel Decorative.ttf",
        FCT_FONT_DIR .. "Exo.otf",
        FCT_FONT_DIR .. "FiraSans Bold.ttf",
        FCT_FONT_DIR .. "FiraSans Light.ttf",
        FCT_FONT_DIR .. "EUI Geometric Black.ttf",
        FCT_FONT_DIR .. "EUI Narrow Heavy.ttf",
        FCT_FONT_DIR .. "EUI Narrow Sans.ttf",
        FCT_FONT_DIR .. "Russo One.ttf",
        FCT_FONT_DIR .. "Ubuntu.ttf",
        FCT_FONT_DIR .. "Homespun.ttf",
        FCT_FONT_DIR .. "EUI Poster Caps.ttf",
        "Fonts\\FRIZQT__.TTF",
        "Fonts\\ARIALN.TTF",
        "Fonts\\MORPHEUS.TTF",
        "Fonts\\skurri.ttf",
    }
    for i = #order, 2, -1 do
        local k = order[i]
        if k ~= "---" and not EllesmereUI.CombatTextFontCoversLocale(k) then
            table.remove(order, i)
        end
    end
    if order[#order] == "---" then order[#order] = nil end
    EllesmereUI.AppendSharedMediaFonts(values, order)
    return values, order
end

function EllesmereUI._CombatTextFontCfg()
    local values, order = CombatTextFontList()
    return { type="dropdown", text="Combat Text Font",
        tooltip="Requires a re-log or restart of WoW.",
        tooltipOpts={ color={1, 0.3, 0.3} },
        values = values, order = order,
        -- All three keys derive from v. A glyph-restricted client shows
        -- "default" for a stored font that misses its glyphs: undo would clear it.
        undoReload = not EllesmereUI.LocaleGlyphFont(GetLocale()),
        getValue=function()
            local v = EllesmereUI.CurrentFontPath(EllesmereUIDB and EllesmereUIDB.fctFont)
            return v and EllesmereUI.CombatTextFontCoversLocale(v) and v or "default"
        end,
        setValue=function(v)
            if not EllesmereUIDB then EllesmereUIDB = {} end
            if v == "default" then
                EllesmereUIDB.fctFont = nil
                EllesmereUIDB.fctFontPath = nil
                EllesmereUIDB.fctFontPathFor = nil
            else
                EllesmereUIDB.fctFont = v
                -- smf: keys cache their resolved path for the next login's
                -- early window; see ApplyCombatTextFont in Startup.
                local e = v:match("^smf:") and values[v]
                EllesmereUIDB.fctFontPath = e and e.font
                EllesmereUIDB.fctFontPathFor = e and v
            end
            EllesmereUI:ShowConfirmPopup({
                title   = "Logout Required",
                message = "Combat text font changes require a logout to character select to take effect. This is a WoW engine limitation.",
                confirmText = "Okay",
                cancelText  = "Later",
            })
        end }
end

-------------------------------------------------------------------------------
--  Shared CDM spell-layout export flow (full-profile AND per-addon export).
--  Asks to bundle the CDM spell layout (bar assignments + per-spell settings);
--  Yes opens the spec picker, then calls exportFn(includeCDM, cdmSpecs).
--  Exports ONLY on explicit "No" or a completed picker pick -- escaping
--  either popup produces NO export.
-------------------------------------------------------------------------------
function EllesmereUI.RunCDMSpellExportFlow(activeName, exportFn)
    local function pickThenExport()
        local specs = {}
        local sp = EllesmereUIDB and EllesmereUIDB.spellAssignments
            and EllesmereUIDB.spellAssignments.profiles
            and EllesmereUIDB.spellAssignments.profiles[activeName]
            and EllesmereUIDB.spellAssignments.profiles[activeName].specProfiles
        local n = EllesmereUI.IS_FOREVER and 0 or ((GetNumSpecializations and GetNumSpecializations()) or 0)
        for i = 1, n do
            local specID = GetSpecializationInfo and GetSpecializationInfo(i)
            if specID then
                local key = tostring(specID)
                local d = sp and sp[key]
                specs[#specs + 1] = {
                    key = key,
                    checked = (d and type(d.barSpells) == "table" and next(d.barSpells) ~= nil) and true or false,
                }
            end
        end
        -- WoW Forever: one row, the store key the player's class uses.
        if EllesmereUI.IS_FOREVER then
            local id = EllesmereUI.ForeverClassSpec(nil, EllesmereUI.SpecHasStringEntry, sp or {}, true)
            if id then
                local key = tostring(id)
                local d = sp and sp[key]
                specs[1] = {
                    key = key,
                    checked = (d and type(d.barSpells) == "table" and next(d.barSpells) ~= nil) and true or false,
                }
            end
        end
        EllesmereUI:ShowCDMSpecPickerPopup({
            title         = EllesmereUI.L("Export CDM Spells"),
            foreverAllKeys = true,
            subtitle      = EllesmereUI.L("This can't change which spells the user tracks in Blizzard's CDM.\nIt's recommended to also share your Blizzard CDM layout for any spec you choose here."),
            subtitleColor = { 1, 0.82, 0.2 },
            subtitleAtBottom = true,
            confirmText   = EllesmereUI.L("Export"),
            specs         = specs,
            onConfirm     = function(selectedSpecs) exportFn(true, selectedSpecs) end,
            onCancel      = function() end,  -- cancel / Esc / click-off: just close, NO export
        })
    end
    EllesmereUI:ShowConfirmPopup({
        title       = EllesmereUI.L("Include CDM Spell Layout?"),
        message     = EllesmereUI.L("Include your Cooldown Manager spell layout (which spells sit on which bars) plus all per-spell settings for any specs you choose."),
        confirmText = EllesmereUI.L("Yes"),
        cancelText  = EllesmereUI.L("No"),
        onConfirm   = function() pickThenExport() end,
        onCancel    = function() exportFn(false, nil) end,  -- "No": export WITHOUT layout
        onDismiss   = function() end,  -- Esc / click-off: just close, NO export
    })
end

-------------------------------------------------------------------------------
--  EUI LEGENDS content.
--  The block between the GENERATED DONORS markers is written by the
--  update-donors.ps1 dev tool from the internal donor list: change the list
--  and rerun the tool instead of editing the block by hand.
--    season      : "spring" / "summer" / "fall" / "winter" (page accents)
--    seasonYear  : the season's year
--    topSeasonal : rank-ordered top three donors this season (1st, 2nd, 3rd)
--    donors      : the all-time donor wall, numbered in this order
--  The staff table below the block is edited by hand:
--    staff       : grouped team sections ({ group, members } tables)
-------------------------------------------------------------------------------
-- BEGIN GENERATED DONORS
EllesmereUI._LEGENDS = {
    season      = "winter",
    seasonYear  = "2026",
    topSeasonal = {},
    donors = {
        "Thias", "StickyMittens", "Xeno", "Delasteve",
        "Toxik", "Lily", "Pelleas", "Kulia",
        "GamingGrammers", "Khardi", "Cartridgebros", "Ani",
        "Lurn", "fizzle_crunk", "Tzahal", "Venalis",
        "Natasi", "Drekonus", "Quiim", "Ferniss",
        "Keato03", "Capa", "e_luvin", "ccpoppin1",
        "Arjax", "Excelvior", "Marple_V", "shy_x00",
        "Vall", "Collie", "arxTank",
    },
}
-- END GENERATED DONORS
EllesmereUI._LEGENDS.staff = {
    { group = "Support Leads", members = {
        "Burne", "Mudd", "Kulia", "Dookie", "Lily",
    } },
    { group = "Support Team", members = {
        "Mantis", "Kned", "Zylann", "Svart", "Meza",
        "Tzahal", "Spaze", "Terrible", "Mohkan", "Groukh",
        "Freschi", "Twilight", "Bierbauch",
    } },
    { group = "Major Bugfix/Feature Contributors", members = {
        "Glyalith", "Derek", "JuJu", "Kneeul", "Kiri",
        "Stoley", "Stormspren", "Xanax", "DNL",
        "Svart", "Nnoggie",
        "Filpet96", "Snsei987", "JensBaumannDev", "Absol3m",
        "SamJin98", "RedAces", "liamcooper", "uNBEx", "natty",
        "Ricoder92", "0x963D", "Barbiero", "Lyrex", "Delasteve",
        "andybergon", "TF0rd", "Stanzilla", "Caedis", "PapaPixels",
        "ericellb", "takiguru", "Laxxzz", "defnotjec", "Zankyo",
        "Hasenburg", "eXhausted", "thoriphes", "jlauner", "msromike",
        "cassidymichael", "jixinliu666", "Cawfee", "Jetro974", "RoakStatic",
        "zanthor", "denis-makula", "brokencrown", "Tzahal", "Aelexe",
        "grant-shoemaker", "mariusch", "Nialoshaar", "lkshrk", "PeluxGit",
        "tekert", "friberg1991", "steakbbq", "suhteevah", "kk-on-gh",
        "marco-bic", "nizar-zouaoui", "tester617", "Zac", "Delwing",
    } },
    { group = "Multi-language Support Contributors", members = {
        "LoChinAn", "Crazyyoungs", "Barbiero", "Dlarge", "labrie75",
        "tenngoxars", "Shiyan66666", "Absol3m", "alvaro1929", "LordSoth79",
    } },
}

-- Seasonal accents: a palette (first entry leads, coloring the Seasonal Legend
-- spotlight) and the drift of the small particles in its column. dir -1 falls,
-- dir 1 rises; size/dur are {min, max} ranges; spin is total degrees.
EllesmereUI._LEGENDS_SEASONS = {
    spring = { name = "Spring", dir = -1, size = { 4, 7 }, dur = { 11, 15 }, spin = 200, alpha = 0.50,
        colors = { { 1.00, 0.70, 0.82 }, { 0.98, 0.86, 0.91 }, { 0.66, 0.88, 0.55 } } },
    summer = { name = "Summer", dir = 1, size = { 3, 4 }, dur = { 8, 11 }, spin = 45, alpha = 0.60,
        colors = { { 1.00, 0.84, 0.34 }, { 1.00, 0.64, 0.40 }, { 1.00, 0.93, 0.62 } } },
    fall   = { name = "Fall", dir = -1, size = { 5, 8 }, dur = { 10, 14 }, spin = 320, alpha = 0.55,
        colors = { { 0.96, 0.58, 0.20 }, { 0.84, 0.34, 0.15 }, { 0.98, 0.78, 0.30 }, { 0.70, 0.42, 0.18 } } },
    winter = { name = "Winter", dir = -1, size = { 3, 5 }, dur = { 12, 17 }, spin = 90, alpha = 0.60,
        colors = { { 0.72, 0.86, 1.00 }, { 0.90, 0.95, 1.00 }, { 0.62, 0.74, 0.95 } } },
}

-- Weighted pick for the options header's thanks line, in percent: the
-- Seasonal Legend and the All-Time Legend 25 each, the two #2s 10 each, the
-- two #3s 5 each, and every other all-time donor an even share of the last
-- 20. A name holding two spots adds both up; a spot nobody holds drops out and
-- the others scale up to fill it.
local _thanksNames, _thanksWeights, _thanksIndex = {}, {}, {}
-- Adds w to a name's chance, listing the name the first time.
local function AddThanks(who, w)
    if not who or who == "" then return end
    local i = _thanksIndex[who]
    if i then
        _thanksWeights[i] = _thanksWeights[i] + w
    else
        i = #_thanksNames + 1
        _thanksNames[i], _thanksWeights[i], _thanksIndex[who] = who, w, i
    end
end
function EllesmereUI._PickLegendsThanks()
    local data = EllesmereUI._LEGENDS
    if not data then return nil end
    local names, weights, index = _thanksNames, _thanksWeights, _thanksIndex
    wipe(names); wipe(weights); wipe(index)
    local top, donors = data.topSeasonal or {}, data.donors or {}
    AddThanks(top[1], 25); AddThanks(donors[1], 25)
    AddThanks(top[2], 10); AddThanks(donors[2], 10)
    AddThanks(top[3], 5);  AddThanks(donors[3], 5)
    -- Every other all-time donor (one holding none of the spots above) shares
    -- the last 20 evenly: count them first (false marks one counted but not
    -- listed yet), then list each once.
    local rest = 0
    for i = 1, #donors do
        local who = donors[i]
        if who and who ~= "" and index[who] == nil then index[who] = false; rest = rest + 1 end
    end
    for i = 1, #donors do
        if index[donors[i]] == false then AddThanks(donors[i], 20 / rest) end
    end
    local count = #names
    if count == 0 then return nil end
    local total = 0
    for i = 1, count do total = total + weights[i] end
    local roll = math.random() * total
    for i = 1, count do
        roll = roll - weights[i]
        if roll <= 0 then return names[i] end
    end
    return names[count]
end

-- Language-picker font: each entry is entirely one script (the CJK stock fonts
-- also cover the trailing "(Korean)"-style Latin text), so a plain per-entry
-- font from the locale system's own glyph table beats a multi-script family.
local function LP_FontFor(locale)
    local fn = EllesmereUI.LocaleGlyphFont
    return (fn and fn(locale)) or (EllesmereUI.MEDIA_PATH .. "fonts\\EUI Highway.ttf")
end

-------------------------------------------------------------------------------
--  Patch-notes content for the What's New page (newest first). Entry `nav`
--  deep-links via NavigateToElementSettings(module, page, section, preSelect, highlight).
-------------------------------------------------------------------------------
EllesmereUI._WHATSNEW_PATCHES = {
    {
        version = "10.0.8",
        thanks = true,
        heroes = {
            {
                -- The Offline (Alt) Bags & Bank row, last in LAYOUT on the Bags page (both clients; PR #3803).
                module = "Bags",
                title  = "Offline (Alt) Bags & Bank",
                desc   = "With the Syndicator addon, see other characters' bags, banks and gold, and the warband bank, from anywhere, gold tooltips included. Bags no longer keeps its own copy of your inventories, and Tooltip Item Counts is removed.",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "LAYOUT", highlight = "Offline (Alt) Bags & Bank" },
            },
        },
        features = {
            {
                -- The Add Custom Consumable row of CONSUMABLES on the reminders page (WoW Forever only; PR #3844).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Custom Consumables",
                desc    = "Add any consumable by item ID, show each consumable or custom spell reminder only solo, in a party, raid or instance, and track Critical Strike elixirs",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "CONSUMABLES", highlight = "Add Custom Consumable" } or nil,
            },
            {
                -- No setting row: a category's right-click menu in the bag window (both clients; PR #3739).
                module = "Bags",
                title  = "Keep Gear per Character",
                desc   = "Each character can keep its own weapons and armor in a category, set from the category's right-click menu, while everything else stays shared",
            },
            {
                -- The Protect entry of the Top Bar Icons row in EXTRAS on the Bags page (both clients; PR #3852).
                module = "Bags",
                title  = "Protected Items",
                desc   = "Turn on Protect in Top Bar Icons to keep items from being sold, destroyed, traded or mailed by mistake: click them in its mode or Ctrl-right-click them",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Top Bar Icons" },
            },
            {
                -- The Flight Map card on the Window Skins page (both clients; PR #3839).
                module = "Blizzard Skins+",
                title  = "Flight Map Window Skin",
                desc   = "The flight master's map can take the EllesmereUI window look: a new Flight Map card on Window Skins",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Blizzard Quest Log Styling row of the Map & Quest Log card on the Window Skins page (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "Blizzard Quest Log Styling",
                desc    = "The map's quest log look from before 10.0 is back as an option on the Map & Quest Log card",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- The Sidebar Icons row of ICONS on the Chat Sidebar page (both clients; PR #3795).
                module = "Chat",
                title  = "Communities Sidebar Icon",
                desc   = "A Communities icon for the chat sidebar shows how many people are online in the communities you pick, and opens the Communities window",
                nav    = { module = "EllesmereUIChat", page = "Sidebar", section = "ICONS", highlight = "Sidebar Icons" },
            },
            {
                -- The Reset on New Instance row of DISPLAY on the Damage Meters page (both clients; PR #3806).
                module = "Damage Meters",
                title  = "Reset on New Instance",
                desc   = "Damage Meters can clear their data when you enter a new instance, automatically or after asking you",
                nav    = { module = "EllesmereUIDamageMeters", page = "Damage Meters", section = "DISPLAY", highlight = "Reset on New Instance" },
            },
            {
                -- The EUI Buttons row of DISPLAY on the Global Settings General page (both clients; PR #3808).
                module = "General",
                title  = "Reload UI Button on the Pause Menu",
                desc   = "The pause menu can show an EUI Reload UI button under the EllesmereUI buttons: untick Hide Reload UI Menu Button in EUI Buttons",
                nav    = { module = "_EUIGlobal", page = "General", section = "DISPLAY", highlight = "EUI Buttons" },
            },
            {
                -- The Thousands Separators row of FULL NUMBERS on the Appearance Text tab (both clients; PR #3805).
                module = "General",
                title  = "Thousands Separators",
                desc   = "Custom texts can show full numbers with thousands separators (832,846), and a new Blizzard Precision reads numbers like Blizzard's own unit frames",
                nav    = { module = "_EUIAppearance", page = "Text", section = "FULL NUMBERS", highlight = "Thousands Separators" },
            },
            {
                -- The Show Communities row of MINIMAP & QOL BUTTONS on the Minimap page (both clients; PR #3794).
                module = "Minimap",
                title  = "Communities Tooltip",
                desc   = "The Friends Online tooltip can add a section for each community you pick, showing who is online",
                nav    = { module = "EllesmereUIMinimap", page = "Minimap", section = "MINIMAP & QOL BUTTONS", highlight = "Show Communities" },
            },
            {
                -- The Auto Turn In Quests row of EXTRAS; the toggle sits in its cog (both clients, both
                -- Quest Tracker pages on WoW Forever; PR #3846).
                module = "Quest Tracker",
                title  = "Pick Item Turn-Ins",
                desc   = "Auto Turn In can also hand in repeatable item turn-ins, such as cloth donations, when you carry their items: in the Auto Turn In Settings cog",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "EXTRAS", highlight = "Auto Turn In Quests" } or { module = "EllesmereUIQuestTracker", page = "Quest Tracker", section = "EXTRAS", highlight = "Auto Turn In Quests" },
            },
            {
                -- The Action Info row of APPEARANCE on the Quickdraw page (both clients; PR #3832).
                module = "Quickdraw",
                title  = "Action Info",
                desc   = "Show Action Text Label is now Action Info: None, Action Text, or Tooltip, which shows the selected action's tooltip beside it",
                nav    = { module = "EllesmereUIQuickdraw", page = "Quickdraw", section = "APPEARANCE", highlight = "Action Info" },
            },
            {
                -- The Default Action row of ACTION MENU SETUP on the Quickdraw page (hand-built row: section
                -- only; both clients; PR #3763).
                module = "Quickdraw",
                title  = "Default Action",
                desc   = "Choose the action a menu fires when you release its key without pointing at another one",
                nav    = { module = "EllesmereUIQuickdraw", page = "Quickdraw", section = "ACTION MENU SETUP" },
            },
            {
                -- No page row: the Add Action Menu's preset chooser (both clients; PR #3834).
                module = "Quickdraw",
                title  = "Pets Preset",
                desc   = "The Add Action Menu has a Pets preset: your warlock demons or hunter Call Pet slots in one menu",
            },
            {
                -- The Status Icon row of INDICATORS on the Frames (Raid) page; the icons sit in its cog (both clients; PR #3740).
                module = "Raid & Party Frames",
                title  = "Other Phase and Party Icons",
                desc   = "New status icons show when a group member is in another phase or in an instance group of their own, with the reason on hover",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "INDICATORS", highlight = "Status Icon" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "Spells that share Swiftmend's button through paging keep their unusable and out-of-range colors, and Swiftmend itself now shows the out-of-range color." },
            { module = "AuraBuff Reminders", text = "Consumable reminder icons for items with charges now show the charges left across all copies instead of the number of copies." },
            { module = "AuraBuff Reminders", forever = true, text = "The Well Fed reminder now lists smoothies beside cooked food." },
            { module = "AuraBuff Reminders", forever = true, text = "New Show Spell Ranks option in the Action Picker cog: turn it off to always cast the highest rank you know." },
            { module = "Bags", text = "OneBag's Sort finishes much faster and no longer stops partway with gaps or items out of order after new items were added to sorted bags." },
            { module = "Bags", text = "Sorting MultiBag, the bank or the warband bank takes far less work while the items move." },
            { module = "Bags", text = "Sort Items in All Items and category views now also moves crafting reagents into the reagent bag, leaving items you assigned to a category where they are." },
            { module = "Bags", text = "An item dropped on the sidebar's Pinned Items is now pinned instead of switching the view." },
            { module = "Bags", text = "Other characters' bags and banks now color item levels and common item borders the same way as your own bags." },
            { module = "Bags", text = "The offline bank in the Bags window now shows OneBag and MultiBag like your bags, and can show empty slots." },
            { module = "Bags", forever = true, text = "Sort Items now fills quivers, ammo pouches, soul bags and profession bags with their own items and packs them." },
            { module = "Blizzard Skins+", retail = true, text = "Character Sheet: the Omnium Folio shortcut shows only once you have unlocked the Omnium Folio." },
            { module = "Blizzard Skins+", text = "The quest window no longer sometimes shows Blizzard's plain text on quests from objects and items on the ground." },
            { module = "Blizzard Skins+", retail = true, text = "The vendor window's Repair, Repair All, Guild Repair and Sell Junk icons no longer show a gray frame." },
            { module = "Blizzard Skins+", forever = true, text = "Character sheet: the off hand's enchant now sits just above its slot, with its item level under it, instead of floating above the bracer slot." },
            { module = "Blizzard Skins+", forever = true, text = "The character sheet now uses side tabs with the Gamepad interface style, so the controller bar no longer covers them." },
            { module = "Blizzard Skins+", forever = true, text = "The dungeon check boxes in the List Yourself tab now update as soon as you click them." },
            { module = "Blizzard Skins+", forever = true, text = "Opening the Skills tab of the character sheet in combat no longer causes a Lua error." },
            { module = "Blizzard Skins+", forever = true, text = "The character sheet's tab labels are no longer cut off on Chinese clients." },
            { module = "Chat", text = "Replying to a Battle.net whisper in a battleground or Mythic+ no longer makes the chat input box error or turn transparent with Input on Top." },
            { module = "Chat", text = "New Line Spacing option (Font Settings cog): add up to 10 pixels between chat lines; clicking names and links stays lined up." },
            { module = "Cooldown Manager", text = "Changing Smooth Bars now takes effect right away on every Tracking Bar, with no reload needed." },
            { module = "Cooldown Manager", text = "A cooldown set to Replace with Buff no longer keeps its Proc Glow after the buff ends, and the buff shown in its place shows only its own glows." },
            { module = "Cooldown Manager", text = "Inside dungeons, raids and other instances, Tracking Bars set to Stack Based Bar now fill, count and change color by the exact stack count, and Glow at Stacks and Bar Glows set to At Stacks follow it too." },
            { module = "Cooldown Manager", forever = true, text = "Healing Potion and Mana Potion in the Potions & Healthstone menu, each showing the highest rank in your bags." },
            { module = "Data Bars", text = "The Hearthstone line in the Travel tooltip is now translated." },
            { module = "Data Bars", text = "Clickable tooltip rows (hearthstones, teleports, toys) now line up with their text when the tooltip Font Size Scale is changed." },
            { module = "Forever Essentials", forever = true, text = "Show Waypoints in the World no longer floods Lua errors in battlegrounds." },
            { module = "Forever Essentials", forever = true, text = "New Quest Item Sparkles option (General): lootable quest objects sparkle as on retail, whatever your outline mode, and keep doing so after a graphics preset change." },
            { module = "Forever Essentials", forever = true, text = "The Fishing Key reels in again in battlegrounds and other places where the game hides what you are targeting." },
            { module = "General", text = "With a spec override in the profile, a change made in the options panel to a setting only a conditional override changes no longer goes back when the panel closes, the spec changes or the profile switches." },
            { module = "Group Finder", text = "The icon border Custom Color has an opacity slider, and Appearance no longer always lists Group Finder as differing from the shared look." },
            { module = "Group Finder", retail = true, text = "A premade group's tooltip no longer repeats its lines when Shift, Ctrl or Alt is pressed while another tooltip addon is loaded." },
            { module = "Minimap", text = "New Prioritize Favorite Hearthstones option (M+ Portals Scale cog): random hearthstones in the portal flyouts, Quickdraw and the Data Bars Travel block use your Toy Box favorites. Shadeweaver's Hearthstone is now included." },
            { module = "Mythic+ Tools", retail = true, text = "The timer and forces bar borders no longer get cut off with textured border styles or larger border offsets." },
            { module = "Nameplates", text = "After a duel or a Mind Control, the player's nameplate switches back to the friendly name-only plate with its friend color, name format and subtitle, also when it left the screen during the duel." },
            { module = "Nameplates", text = "The Target, Focus and Hover textures no longer show a stray line of pixels below the health bar." },
            { module = "Nameplates", forever = true, text = "Unticking Blizzard's Friendly Players name option now sticks instead of turning itself back on at every reload." },
            { module = "Quality of Life", text = "Guild Chat Privacy Cover no longer lets guild chat show through while the Communities window fades in with Relaxed Animations." },
            { module = "Quality of Life", retail = true, text = "Auto Open Containers no longer opens warbound containers such as the Talebound rewards while Exclude Warbound Containers is on." },
            { module = "Quality of Life", forever = true, text = "Target Distance Text and the out-of-range checks no longer flood the server with item requests, which caused lag spikes." },
            { module = "Quest Tracker", text = "Auto Accept no longer keeps opening a repeatable item turn-in you lack the items for when the NPC offers another you can complete." },
            { module = "Quest Tracker", forever = true, text = "With Dim Completed Objectives on, quest titles, recipe titles and quest timers no longer stay faded after the list changes." },
            { module = "Quickdraw", text = "Macros that cast only spells this character does not know no longer show in the macro pickers, nor in menus with Hide Unavailable Actions on (Click Casting's macro lists too)." },
            { module = "Raid & Party Frames", text = "A translucent party health bar no longer turns nearly solid under a Health Bar Overlay portrait at low Overlay Opacity, and Dark Mode no longer darkens the face." },
            { module = "Resource Bars", text = "Power Text can use its own font, picked in the Power Text cog." },
            { module = "Resource Bars", forever = true, text = "Swing Timer: a Hunter's Ranged bar now restarts on each melee hit, as Auto Shot does." },
            { module = "Unit Frames", forever = true, text = "Spell Cost Prediction no longer leaves the mana cost stuck on the power bar after casting from Bear or Cat Form, and shows it once the bar switches to mana mid-cast (Resource Bars too)." },
            { module = "Localization", text = "Korean and Brazilian Portuguese translations updated." },
            { module = "Localization", text = "Undo, Restore and other shared words keep their usual translation while Simple Loot Council is loaded." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.0.7",
        mini = true,
        features = {
            {
                -- The Fire Mage Fire Blast Bar row of CLASS RESOURCE BAR (retail Fire mages only; the
                -- row is not built for other specs, so they land on the page without a highlight).
                module = "Resource Bars",
                retail = true,
                title  = "Fire Mage Fire Blast Bar",
                desc   = "Fire mages can show Fire Blast charges as class resource pips, with an optional recharge timer",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIResourceBars", page = "Class, Power and Health Bars", section = "CLASS RESOURCE BAR", highlight = "Fire Mage Fire Blast Bar" } or nil,
            },
        },
        fixes = {
            { module = "Blizzard Skins+", text = "Opening a quest that rewards or requires money no longer causes a Lua error." },
            { module = "Blizzard Skins+", retail = true, text = "World map quest log: campaign headers keep Blizzard's own look." },
            { module = "Minimap", text = "A cropped minimap (Rectangular, or a WoW Forever square with its title bar) keeps the game's arrows for distant map and quest icons inside the map." },
            { module = "Nameplates", text = "Name Only: the guild line under a friendly player's name no longer jitters while the nameplate moves." },
            { module = "Quest Tracker", text = "Unlock Mode: the quest tracker's Width and Height are greyed out and point you to Blizzard's Edit Mode, which controls its size." },
            { module = "Unit Frames", text = "With an EllesmereUI Player frame, a Pet frame set to Blizzard Default no longer disappears: it shows the EllesmereUI pet frame, since Blizzard's pet frame only exists alongside Blizzard's player frame." },
        },
    },
    {
        version = "10.0.6",
        thanks = true,
        features = {
            {
                -- The Separate 5th Bag Slot Counter row of EXTRAS on the Bags page (WoW Forever only).
                module  = "Bags",
                forever = true,
                title   = "Separate 5th Bag Slot Counter",
                desc    = "Count the fifth bag apart from your other bags in the header, with its own free slots and bag type",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Separate 5th Bag Slot Counter" } or nil,
            },
            {
                -- The Border row of APPEARANCE on the Chat Bubbles page; Corner Radius is the cog beside it (both clients).
                module = "Blizzard Skins+",
                title  = "Chat Bubble Corner Radius",
                desc   = "Round the chat bubbles' corners, and while Chat Bubbles is on, Appearance > Windows and its themes style them too",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Chat Bubbles", section = "APPEARANCE", highlight = "Border" },
            },
            {
                -- The Keyboard Shortcuts row of SEARCH on the Global Settings General page (both clients; PR #3765).
                module = "General",
                title  = "Undo Covers More",
                desc   = "Undo now also covers hand-built color swatches, the gradient picker, Appearance controls, confirm prompts, Custom Text and actions like adding a bar or glow, and switching the selected bar or unit keeps the history",
                nav    = { module = "_EUIGlobal", page = "General", section = "SEARCH", highlight = "Keyboard Shortcuts" },
            },
            {
                -- UNLOCK MODE & CLICK TO EDIT ANYTHING on the Global Settings General page (both clients).
                module = "General",
                title  = "Click to Edit Player Aura Bars",
                desc   = "Click to Edit Anything highlights whole Player Aura Bars bars, and Blizzard's own buffs and debuffs when they show, opening Player Aura Bars",
                nav    = { module = "_EUIGlobal", page = "General", section = "UNLOCK MODE & CLICK TO EDIT ANYTHING" },
            },
            {
                -- The Include All Profiles row of BACKUPS on the Global Settings General page (both clients; PR #3782).
                module = "Profiles",
                title  = "Backup Sizes",
                desc   = "The Backups page shows each backup's size and says when your settings are too large to back up; Include All Profiles now also works with automatic backups off",
                nav    = { module = "_EUIGlobal", page = "General", section = "BACKUPS", highlight = "Include All Profiles" },
            },
            {
                -- The Frame Spacing row of FRAME DISPLAY on the Frames (Raid) page (both clients; PR #3767).
                module = "Raid & Party Frames",
                title  = "Wider Frame Spacing",
                desc   = "Frame Spacing and Group Spacing now go up to 50, leaving room for buffs and debuffs between frames",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "FRAME DISPLAY", highlight = "Frame Spacing" },
            },
            {
                -- No setting: the Italian locale (PR #3783).
                module = "Localization",
                title  = "Italian Translation",
                desc   = "EllesmereUI is now translated into Italian",
            },
        },
        fixes = {
            { module = "Action Bars", text = "The Queue Status mover in Unlock Mode now matches the eye's Edit Mode Size." },
            { module = "AuraBuff Reminders", text = "Opening Icon Shape with a Border Style other than Solid no longer causes a Lua error." },
            { module = "AuraBuff Reminders", text = "Weapon reminders now recognize fist weapons, bows and guns, so the Weightstone reminder shows for a fist weapon." },
            { module = "AuraBuff Reminders", forever = true, text = "Target Tracking shows in combat again for hunters whose profile kept an old In Combat setting that hid it." },
            { module = "AuraBuff Reminders", forever = true, text = "Raid Buffs no longer offers In Combat under Where to Show and stays hidden in combat, where those buffs cannot be read." },
            { module = "Blizzard Skins+", text = "Merchant window: the Show As List view shows item names and prices again, lines up with the grid view with a slim scroll bar, and the class filter sits beside the search box." },
            { module = "Blizzard Skins+", text = "Merchant window: prices no longer leave empty space for coins they don't use, and prices and quest reward money no longer show their amounts cut off with \"...\"." },
            { module = "Blizzard Skins+", text = "Merchant window: item rows no longer overlap when another addon shows more items per page." },
            { module = "Blizzard Skins+", text = "The first NPC dialog window after a reload no longer shows its options out of line with their icons." },
            { module = "Blizzard Skins+", forever = true, text = "Character sheet: the off-hand enchant no longer overlaps the bracer enchant, and long enchant names are cut short, on the first open after login." },
            { module = "Cooldown Manager", text = "A Replace with Buff icon no longer hides, fades or glows from its spell's On Cooldown effects while the buff is up." },
            { module = "Damage Meters", retail = true, text = "Default Spec Icons show spec icons again in combat instead of class icons." },
            { module = "Data Bars", text = "A renamed bar's Unlock Mode mover shows its new name right away." },
            { module = "Forever Essentials", forever = true, text = "The Fishing Key now accepts mouse buttons such as Mouse 4 and Mouse 5." },
            { module = "General", text = "Searching for a setting inside a checklist (like Talking Head) now jumps to and highlights its row." },
            { module = "Group Finder", forever = true, text = "Ticking a language under Choose Languages no longer leaves dark bars over the menu, and the Activity Filter no longer flickers on a tick." },
            { module = "Mythic+ Tools", text = "The Battle Res icon's border corners no longer slip behind the recharge swipe." },
            { module = "Nameplates", text = "Enemy nameplates no longer draw twice, show another mob's health or debuffs, or leave a stale bar over another NPC." },
            { module = "Nameplates", retail = true, text = "Friendly players from other realms show their bare name again instead of \"(*)\"; Show Realm Names in the Friendly Nameplate Settings adds the realm." },
            { module = "Profiles", text = "Reset ALL no longer turns off Automatic Backups and the other backup settings." },
            { module = "Quest Tracker", forever = true, text = "Hovering a quest item button now shows only the item's tooltip, without the quest's tooltip overlapping it." },
            { module = "Raid & Party Frames", forever = true, text = "Wild Growth is now part of the Buff Manager's Core Healing Buffs." },
            { module = "Unit Frames", text = "A translucent health bar no longer turns nearly solid under a Health Bar Overlay portrait at low Overlay Opacity." },
            { module = "Localization", retail = true, text = "The options show the language picked in EUI Options Language again instead of English." },
            { module = "Localization", text = "Spanish, Korean and Traditional Chinese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.0.5",
        features = {
            {
                -- The Portrait Mode row of PORTRAIT on the Main Frames page (both clients); the party frames'
                -- Portrait Mode on Raid & Party Frames' Party page offers the same mode.
                module = "Unit Frames",
                title  = "Health Bar Overlay Portraits",
                desc   = "A new Portrait Mode shows the 3D portrait inside the filled part of the health bar, on the player, target, focus, boss and party frames",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "PORTRAIT", highlight = "Portrait Mode" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "With Always Show Buttons off, empty slots now show while you drag a spell or item in combat, and what you place on one shows right away instead of looking empty until combat ends." },
            { module = "Action Bars", text = "After a reload in combat, the action bars keep their look (borders, button style, icon crop) instead of showing Blizzard's default buttons until combat ends." },
            { module = "Action Bars", forever = true, text = "While mind controlling with the Gnomish Mind Control Cap, the pet bar shows its command icons instead of blank buttons." },
            { module = "Blizzard Skins+", text = "Merchant window: other addons' marks on vendor items (transmog icons, known-item tints, upgrade arrows) show at every vendor again; pages hold Blizzard's 10 items unless you search, sort or expand." },
            { module = "Blizzard Skins+", text = "Merchant window: when another addon replaces the vendor's item grid, the reskin keeps only the window's look and leaves the layout to that addon." },
            { module = "Blizzard Skins+", text = "Merchant window: a button another addon puts on Blizzard's Sell Junk button is no longer stretched across the footer." },
            { module = "Blizzard Skins+", forever = true, text = "Character sheet: a wand's or other ranged weapon's item level no longer shows far to the right of the weapon slots on the first open." },
            { module = "Cooldown Manager", text = "Keybinds on cooldown icons show the key for your current stance or form when a spell sits on several stance or form bars under different keys." },
            { module = "General", text = "The setup wizard's layouts now place the Battle.net toast above the chat and, on WoW Forever, the world refresh timer above the toast." },
            { module = "General", text = "A shortened setting name no longer shows in full over its controls when you hover the setting." },
            { module = "Nameplates", text = "With Name | Level, a long name is shortened so the level always shows in full." },
            { module = "Player Aura Bars", text = "Turning Use Blizzard Buffs back off now hides Blizzard's buff and debuff frames again right away." },
            { module = "Player Aura Bars", text = "Filters you add in Edit Filters are turned on when you close the popup, and All Buffs or Has Duration is unchecked so they show." },
            { module = "Player Aura Bars", text = "Hovering a dimmed Show box in a Buffs bar's Filters list now tells you to uncheck All Buffs or Has Duration to show only specific filters." },
            { module = "Player Aura Bars", text = "The bar preview in the options shows only the icons the bar can actually show, instead of filling the rest of the bar with red X's." },
            { module = "Player Aura Bars", forever = true, text = "The Buffs bar's preview shows real buff icons instead of question marks." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.0.4",
        features = {
            {
                -- The Blizzard Quest Styling row of the Quest card on the Window Skins page (both clients).
                module = "Blizzard Skins+",
                title  = "Blizzard Quest Styling",
                desc   = "The quest window's look from before 10.0 is back as an option on the Quest card. Off by default",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Rounded Buttons row of BLIZZARD POPUPS & MENUS on the Tooltips, Menus & Popups page (both clients).
                module = "Blizzard Skins+",
                title  = "Rounded Buttons",
                desc   = "Turn off the rounded corners of the buttons in skinned windows and Blizzard popups",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD POPUPS & MENUS", highlight = "Rounded Buttons" },
            },
            {
                -- The Frigid Power Glow and Frigid Power Audio rows of the Ice Barrier icon's menu (WoW Forever Mages).
                module  = "Cooldown Manager",
                forever = true,
                title   = "Frigid Power Glow",
                desc    = "Mages: the Ice Barrier icon can glow while Frigid Power is down, always, in dungeons and raids or in combat, with a sound as it runs out. Set it in the icon's menu, off by default",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
            {
                -- No setting: the roll buttons' tooltips on the Loot Roll Frame (both clients).
                module = "Quality of Life",
                title  = "Rolls on the Roll Buttons",
                desc   = "The Need, Greed and Transmog tooltips on the Loot Roll Frame show each player's roll beside their name",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "ROLL RESULTS" },
            },
        },
        fixes = {
            { module = "Bags", text = "Opening the bags with Relaxed Animations on no longer stutters." },
            { module = "Blizzard Skins+", text = "Items you cannot use are tinted red again in the merchant window, with their quality border, as before 10.0." },
            { module = "Blizzard Skins+", text = "The quest and gossip windows' buttons are the standard skinned window buttons again, a little larger and in your font." },
            { module = "Blizzard Skins+", text = "Popup buttons now take the Element & Text Color every time a popup shows." },
            { module = "Blizzard Skins+", text = "Fixed quest windows from objects on the ground sometimes showing dark, overlapping text." },
            { module = "Blizzard Skins+", text = "Button borders in skinned windows and popups no longer look slightly blurry at some UI scales." },
            { module = "Blizzard Skins+", text = "The popup preview on the Tooltips & Menus page no longer draws its borders slightly blurry." },
            { module = "Blizzard Skins+", forever = true, text = "Fixed a Lua error from the quest window skin with the Gamepad interface style." },
            { module = "Blizzard Skins+", forever = true, text = "Fixed a Lua error when opening the character window in combat." },
            { module = "Blizzard Skins+", forever = true, text = "The Collections window's tabs stay in their side strip, and the accent underline shows on the open tab." },
            { module = "Chat", text = "Tabs of chat windows you create now sit level with the General and Combat Log tabs." },
            { module = "Quality of Life", text = "Loot Roll Frame: holding Shift over an item's icon now compares it with your equipped gear." },
            { module = "Quality of Life", forever = true, text = "Loot Roll Frame: two items rolling at once no longer show each other's picks." },
            { module = "Quest Tracker", forever = true, text = "Collapsing and expanding zones and quests no longer stutters with Relaxed Animations." },
            { module = "Raid & Party Frames", text = "Square buff indicators now follow Corner Radius, and buff, debuff and dispel colors stay inside a rounded frame's corners." },
            { module = "Raid & Party Frames", text = "The threat border now follows a rounded frame's corners." },
            { module = "Raid & Party Frames", text = "A debuffed pet's frame now shows its health instead of a full bar in the debuff's color." },
        },
    },
    {
        -- A milestone release: its banner (patch.milestone, EUI_WhatsNew_Options.lua) holds the four
        -- heroes as the usual hero cards; the site lists them as usual. A hero's `tile` line is no
        -- longer shown in game (the cards show its desc).
        version = "10.0",
        thanks = true,
        milestone = {
            eyebrow     = "A MILESTONE UPDATE",
            title       = "EllesmereUI",
            titleAccent = "10.0",
            desc        = "Our biggest update yet: new customizations for every module, calmer motion, an easier way to every setting, and a guided start for new players.",
            -- The release video (EllesmereUI_VideoGuides.lua): the name of the constant.
            url         = "RELEASE10_VIDEO_URL",
        },
        heroes = {
            {
                -- The Appearance section's Theme tab (both clients).
                title = "Appearance",
                desc  = "A new Appearance section sets the look of every module in one place: icon shapes, bar textures, window borders, fonts and colors. Its Theme tab restyles everything in one click, and My Custom Setup brings your own look back.",
                tile  = "Themes, icons, bars, windows, fonts and colors for every module, set in one place.",
                nav   = { module = "_EUIAppearance", page = "Theme" },
            },
            {
                -- The Appearance section's Motion tab (both clients).
                title = "Relaxed Animations",
                desc  = "Windows, menus and tooltips fade in and out, bars fill smoothly and numbers count up. Pick Relaxed on the Appearance Motion tab and choose which animations you want; off by default.",
                tile  = "Soft fades, smooth bars and gentle motion. Pick the animations you want.",
                nav   = { module = "_EUIAppearance", page = "Motion" },
            },
            {
                -- Starts the mode, as its sidebar row does (both clients).
                title   = "Click to Edit Anything",
                desc    = "Hover anything EllesmereUI shows to highlight it, then click it to open its settings. Start it from its sidebar row, a keybind or /euiedit, with or without the options window open.",
                tile    = "Click anything on screen to open its settings. Click here to try it.",
                onClick = function() EllesmereUI._ClickToEditFromSidebar() end,
            },
            {
                -- Opens Create New with only its setup wizard side, the copy
                -- side greyed out (both clients; owner 2026-12-01).
                title   = "Setup Wizard",
                desc    = "New installs start with a short setup wizard: pick your modules, style, motion, theme, layout and window skinning. One reload at the end applies it all.",
                tile    = "New installs pick their modules, style, motion and layout in a few steps. Click here to set up a new profile with it.",
                onClick = function()
                    if EllesmereUI._ShowNewProfilePopup then EllesmereUI._ShowNewProfilePopup({ wizardOnly = true }) end
                end,
            },
        },
        features = {
            {
                -- The Retail Bag Skin row of MICRO MENU & BAGS on the Menu, Bags & Rep Bars page (WoW Forever only).
                module  = "Action Bars",
                forever = true,
                title   = "Retail Bag Skin",
                desc    = "The bag bar can take retail's look: a round backpack, smaller round bag slots and the arrow that collapses them",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIActionBars", page = "Menu, Bags & Rep Bars", section = "MICRO MENU & BAGS", highlight = "Retail Bag Skin" } or nil,
            },
            {
                -- The CONSUMABLES section of the Auras, Buffs & Consumables page (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Elixirs Reminder",
                desc    = "Consumables can remind you of a missing Spell Power, Mana Regen, Health Regen, Healing Done, Attack Power or school damage elixir",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "CONSUMABLES" } or nil,
            },
            {
                -- The SELF BUFFS section of the Auras, Buffs & Consumables page (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Hunter's Mark Reminder",
                desc    = "Out of combat, an unmarked enemy target shows a Hunter's Mark reminder you can click to cast",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "SELF BUFFS" } or nil,
            },
            {
                -- The RAID BUFFS section of the Auras, Buffs & Consumables page (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Shadow Protection Reminder",
                desc    = "Raid Buffs can remind you to cast Shadow Protection on your group",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "RAID BUFFS" } or nil,
            },
            {
                -- The Expand Merchant UI row of the Merchant card's MERCHANT OPTIONS (both clients).
                module = "Blizzard Skins+",
                title  = "Merchant Window Redesign",
                desc   = "The merchant window gets search, sorting and a larger grid",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins", section = "MERCHANT OPTIONS", highlight = "Expand Merchant UI" },
            },
            {
                -- The Border Style row of GLOBAL SETTINGS on the Window Skins page (both clients).
                module = "Blizzard Skins+",
                title  = "Window Skins Global Settings",
                desc   = "One set of border, background and bar style settings for every reskinned window",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins", section = "GLOBAL SETTINGS", highlight = "Border Style" },
            },
            {
                -- The Window Skins page, where the Item Text card is (both clients).
                module = "Blizzard Skins+",
                title  = "Item Text Skin",
                desc   = "Books, letters and other readable items get the window skin",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Window Skins page, where the Quest card is (both clients).
                module = "Blizzard Skins+",
                title  = "Quest Window Redesign",
                desc   = "The quest window is redesigned with reward cards, and the quest and gossip windows get new footer buttons and a text size setting",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Window Skins page, where the World Map card is (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "Quest Log Redesign",
                desc    = "The world map's quest log takes the quest tracker's look and quest cards, and its quest details get reward cards",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- The Window Skins page, where the Pause Menu card is (both clients).
                module = "Blizzard Skins+",
                title  = "Skinned Game Menu",
                desc   = "The game menu is a window skin with a card of its own, with the window frame and buttons",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Character Sheet card's CORE OPTIONS on the Window Skins page (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "New Character Sheet Look",
                desc    = "The character sheet has a new look with tabs along the bottom, and the inspect window matches it",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins", section = "CORE OPTIONS" } or nil,
            },
            {
                -- The World Refresh Timer card on the Window Skins page; its box is in Unlock Mode (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "World Refresh Timer",
                desc    = "The world refresh countdown takes the window skin, moves in Unlock Mode, and always stays on screen, even with your chat at the top",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- Textured Background sits in the Bar Texture cog, BAR LAYOUT on the Tracking Bars page (both clients).
                module = "Cooldown Manager",
                title  = "Textured Background",
                desc   = "A Tracking Bar's background can show the bar texture too, tinted by its Background Color",
                nav    = { module = "EllesmereUICooldownManager", page = "Tracking Bars", section = "BAR LAYOUT", highlight = "Bar Texture" },
            },
            {
                -- Has Data is a condition of the window's visibility list on the Damage Meters page (both clients).
                module = "Damage Meters",
                title  = "Has Data Visibility",
                desc   = "Show a window only while its meter type and segment have rows, or hide it while they do",
                nav    = { module = "EllesmereUIDamageMeters", page = "Damage Meters" },
            },
            {
                -- The Most Valuable Quest Reward row of GENERAL on the Forever Essentials General page (WoW Forever only).
                module  = "Forever Essentials",
                forever = true,
                title   = "Best Value Reward",
                desc    = "Most Valuable Quest Reward can mark the best reward with a Best Value label or the money bag",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "GENERAL", highlight = "Most Valuable Quest Reward" } or nil,
            },
            {
                -- The Unit Frames HEALTH BAR section, one of the many rows with a gradient swatch (both clients).
                module = "General",
                title  = "Gradients",
                desc   = "Most bars, backgrounds and borders can blend between two colors: click the gradient swatch beside a color to pick both ends and the direction",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "HEALTH BAR" },
            },
            {
                -- The Appearance section's Icons tab, which sets the corners of every module (both clients).
                module = "General",
                title  = "Corners, Crops and Borders Everywhere",
                desc   = "Action bars, cast bars, class resources, nameplate auras, meters, popups, menus and more can round their corners, with new crop and border color options",
                nav    = { module = "_EUIAppearance", page = "Icons" },
            },
            {
                -- The Debug Mode card at the top of the Global Settings General page (both clients).
                module = "General",
                title  = "Debug Mode",
                desc   = "Turn your other addons off for this character to test EUI alone, and copy every Lua error it saves",
                nav    = { module = "_EUIGlobal", page = "General" },
            },
            {
                -- Nothing to open: the search box on every module page (both clients).
                module = "General",
                title  = "Search Inside Cogs",
                desc   = "A module page's search box also finds settings inside a row's cog, by the row's own words too (\"icon zoom\"), and the cog's dot pulses while the result is highlighted",
            },
            {
                -- The Unlock Mode Keybind row of UNLOCK MODE & CLICK TO EDIT ANYTHING on the General page (both clients).
                module = "General",
                title  = "Unlock Mode and Click to Edit Keybinds",
                desc   = "Bind keys to Unlock Mode and Click to Edit Anything on the General page",
                nav    = { module = "_EUIGlobal", page = "General", section = "UNLOCK MODE & CLICK TO EDIT ANYTHING", highlight = "Unlock Mode Keybind" },
            },
            {
                -- The Keyboard Shortcuts row of SEARCH on the Global Settings General page (both clients; PR #3751).
                module = "General",
                title  = "Undo in the Options",
                desc   = "An Undo button in the options window steps back through your last changes, and Escape closes the open menu or popup before the window; optional Ctrl+Z and Ctrl+F shortcuts",
                nav    = { module = "_EUIGlobal", page = "General", section = "SEARCH", highlight = "Keyboard Shortcuts" },
            },
            {
                -- Group Finder's one page on WoW Forever (WoW Forever only).
                module  = "Group Finder",
                forever = true,
                title   = "Looking For Group Window",
                desc    = "Group Finder works in the Looking For Group window, with its own group list, dungeon squares and directions to every dungeon entrance",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIGroupFinder", page = "Premade Search" } or nil,
            },
            {
                -- The Smooth Health Bars row of HEALTH AND CAST BAR on the Nameplates Display page (both clients).
                module = "Nameplates",
                title  = "Smooth Health Bars",
                desc   = "Enemy nameplate health bars can slide smoothly to their new values",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "HEALTH AND CAST BAR", highlight = "Smooth Health Bars" },
            },
            {
                -- The toggle sits in the Cast Color cog, CAST COLORS AND EFFECTS on the Display page (both clients).
                module = "Nameplates",
                title  = "Interrupt on CD Color Toggle",
                desc   = "A toggle in the Cast Color cog turns off the cast bar tint shown while your interrupt is on cooldown",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "CAST COLORS AND EFFECTS" },
            },
            {
                -- The toggle sits in the first row's cog of FRIENDLY PLAYERS on the Friendly Plates page (both clients).
                module = "Nameplates",
                title  = "Markers In Front of Nameplates",
                desc   = "Friendly players' raid markers can draw above every nameplate",
                nav    = { module = "EllesmereUINameplates", page = "Friendly Plates", section = "FRIENDLY PLAYERS" },
            },
            {
                -- The Icon Style and Icon Side rows in the Quest Objective Text part of a Core Positions slot's cog (both clients).
                module = "Nameplates",
                title  = "Quest Objective Icon Style and Side",
                desc   = "The quest objective type icon can use EllesmereUI's own art, a skull for kill objectives, and sit left of the count",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "CORE POSITIONS" },
            },
            {
                -- The Waypoint Arrival row of CELEBRATION TRIGGERS on the Party Mode page (both clients).
                module = "Party Mode",
                title  = "Waypoint Arrow and Arrival",
                desc   = "The Waypoint Arrow joins Spinning, and a new Waypoint Arrival celebration trigger",
                nav    = { module = "EllesmereUIPartyMode", page = "Party Mode", section = "CELEBRATION TRIGGERS", highlight = "Waypoint Arrival" },
            },
            {
                -- The Create New button on the Profiles page of Profiles & Presets (both clients).
                module = "Profiles",
                title  = "New Profiles from the Setup Wizard",
                desc   = "Create New can copy your current profile or start a fresh one through the setup wizard, with the same starting look a new install gets",
                nav    = { module = "_EUIProfiles", page = "Profiles" },
            },
            {
                -- The BACKUPS section on the Global Settings General page; the list is the Backups card on Profiles (both clients).
                module = "Profiles",
                title  = "Automatic Backups",
                desc   = "Turn on backups taken after an update and before a reset, import, profile delete or sync, then restore any of them from the Profile Backups card on the Profiles page",
                nav    = { module = "_EUIGlobal", page = "General", section = "BACKUPS", highlight = "Enable Automatic Backups" },
            },
            -- Level Up Toast PAUSED (owner 2026-12-01, coming back later): the feature is
            -- out of the QoL TOC and its row is commented out, so its card is too.
            -- {
            --     -- The Level Up Toast row of GENERAL on the Quality of Life page (both clients).
            --     module = "Quality of Life",
            --     title  = "Level Up Toast",
            --     desc   = "A calm toast with your new level and what it gave you replaces Blizzard's level-up banner; it can be turned off in Quality of Life",
            --     nav    = { module = "EllesmereUIQoL", page = "QoL", section = "GENERAL", highlight = "Level Up Toast" },
            -- },
            {
                -- The Waypoint Arrow row of WAYPOINTS, at the bottom of the Quality of Life page (both clients).
                module = "Quality of Life",
                title  = "Waypoint Arrow",
                desc   = "An optional movable arrow pointing to your tracked quest, map pin or corpse, with the distance under it",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "WAYPOINTS", highlight = "Waypoint Arrow" },
            },
            {
                -- The Shifter page (both clients).
                module = "Quality of Life",
                title  = "Shifter Battleground Windows",
                desc   = "The battleground scoreboard and end-of-match window move with Shift+drag and zoom with Shift+scroll",
                nav    = { module = "EllesmereUIQoL", page = "Shifter" },
            },
            {
                -- The Hide Row row of ROLL RESULTS on Quality of Life's Loot page (both clients).
                module = "Quality of Life",
                title  = "Loot Roll Hide Row",
                desc   = "Hide Row picks when a loot roll leaves the list after you pick: at once on a Pass and after the roll ends otherwise (the default), always after the roll ends, or at once on any pick",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "ROLL RESULTS", highlight = "Hide Row" },
            },
            {
                -- The Hide Unavailable Roll Options row of ROLL RESULTS on Quality of Life's Loot page (both clients).
                module = "Quality of Life",
                title  = "Hide Unavailable Roll Options",
                desc   = "The Loot Roll Frame can hide the roll buttons an item does not allow instead of graying them out",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "ROLL RESULTS", highlight = "Hide Unavailable Roll Options" },
            },
            {
                -- No setting: the roll buttons' tooltips on the Loot Roll Frame (both clients).
                module = "Quality of Life",
                title  = "Who Picked, on the Roll Buttons",
                desc   = "Hovering Need, Greed, Transmog or Pass on the Loot Roll Frame lists who picked it",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "ROLL RESULTS" },
            },
            {
                -- The Header Line row of DISPLAY: the EUI Quest Tracker page on WoW Forever, the Quest Tracker page on retail.
                module = "Quest Tracker",
                title  = "Header Line Opacity",
                desc   = "The Header Line has an Opacity setting in its cog",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "DISPLAY", highlight = "Header Line" } or { module = "EllesmereUIQuestTracker", page = "Quest Tracker", section = "DISPLAY", highlight = "Header Line" },
            },
            {
                -- The EUI Quest Tracker page; the cards have no setting (WoW Forever only).
                module  = "Quest Tracker",
                forever = true,
                title   = "Quest Hover Cards",
                desc    = "Hovering a quest shows a card with its objectives, your group's progress and its rewards",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker" } or nil,
            },
            {
                -- The Quest Icons row of QUEST LIST on the EUI Quest Tracker page (WoW Forever only).
                module  = "Quest Tracker",
                forever = true,
                title   = "Quest Icons",
                desc    = "Quest icons can use Blizzard's style, a progress ring that fills as you go, or none",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "QUEST LIST", highlight = "Quest Icons" } or nil,
            },
            {
                -- The EUI Quest Tracker page (WoW Forever only).
                module  = "Quest Tracker",
                forever = true,
                title   = "EUI Quest Tracker Upgrades",
                desc    = "Collapse arrows on every quest, zone names that fold, a Pinned group, a Header Line below the header and rounded Quest Details",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker" } or nil,
            },
            {
                -- The Quickdraw page (both clients).
                module = "Quickdraw",
                title  = "Custom Icons",
                desc   = "Custom macros and nested menus can have their own icon, and Shift + right-click edits them",
                nav    = { module = "EllesmereUIQuickdraw", page = "Quickdraw" },
            },
            {
                -- The Show Blizzard's Totem Bar row of BLIZZARD'S TOTEM BAR on the Totem Bar page (WoW Forever only).
                module  = "Resource Bars",
                forever = true,
                title   = "Show Blizzard's Totem Bar",
                desc    = "Shamans can hide Blizzard's totem bar",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIResourceBars", page = "Totem Bar", section = "BLIZZARD'S TOTEM BAR", highlight = "Show Blizzard's Totem Bar" } or nil,
            },
            {
                -- Show Totem Duration sits in the Timer Settings cog on Show Timer, CALL TOTEM BAR on the Totem Bar page (WoW Forever only).
                module  = "Resource Bars",
                forever = true,
                title   = "Call Totem Bar Totem Duration",
                desc    = "Each element slot of the Call Totem Bar can show how long its totem has left, then the spell's cooldown once the totem is gone",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIResourceBars", page = "Totem Bar", section = "CALL TOTEM BAR", highlight = "Show Timer" } or nil,
            },
            {
                -- Font Outline sits in each totem bar's Timer Settings cog on Show Timer, on the Totem Bar page (both clients).
                module = "Resource Bars",
                title  = "Totem Timer Font Outline",
                desc   = "The Totem Bar timers can use their own font outline",
                nav    = { module = "EllesmereUIResourceBars", page = "Totem Bar" },
            },
            {
                -- Health Missing # is a value of the health text dropdowns on the Main Frames page (both clients).
                module = "Unit Frames",
                title  = "Health Missing Text",
                desc   = "Health texts and the Bottom Text Bar can show how much health is missing, also as [hp:missing] in Custom text",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames" },
            },
            {
                -- Smooth Power Bars sits in the Power Bar Fill cog on Power Bar Height, POWER BAR on the Main Frames page; the Mini Frames pages have it too (both clients).
                module = "Unit Frames",
                title  = "Smooth Power Bars",
                desc   = "Power bars can fill smoothly as power changes, as Smooth Health Bars does for health",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "POWER BAR", highlight = "Power Bar Height" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "Advanced Fade's Fade Out Time now also applies when a Mouseover bar fades out as the cursor leaves it." },
            { module = "Action Bars", text = "The paging arrows and page keys change Action Bar 1's buttons in forms, stances and stealth again when the bar has a paging option set; a page switched to by hand stays until you return to page 1, as on Blizzard's bar." },
            { module = "Action Bars", retail = true, text = "With patch 12.1.7, the Queue Status eye stays where you placed it and a hidden Bag Bar stays hidden after a loading screen." },
            { module = "Action Bars", text = "Clicks on the empty part of a collapsed Bag Bar now reach the world behind it." },
            { module = "AuraBuff Reminders", forever = true, text = "Weapon Stones and Oils now finds oils kept in a profession bag in the fifth bag slot." },
            { module = "AuraBuff Reminders", forever = true, text = "The Scrolls and Elixirs settings menu turns on as soon as a stat is ticked." },
            { module = "Bags", forever = true, text = "The bank's bag slots popup now lets you buy the next bag slot." },
            { module = "Bags", text = "Changing Window Scale no longer moves the bag and bank windows." },
            { module = "Bags", text = "Bags the mailbox opened close again when you close the mailbox." },
            { module = "Bags", text = "The New Custom Category popup now has a close button." },
            { module = "Bags", text = "Bank items now show their equipment set name while Show Set Name on Gear is on." },
            { module = "Blizzard Skins+", text = "Tooltips from addon minimap buttons, the Settings panel and the quest log now show the EllesmereUI tooltip look from the first hover after a reload, instead of Blizzard's border." },
            { module = "Blizzard Skins+", retail = true, text = "The character sheet shows your character as it opens, instead of a moment after the window." },
            { module = "Blizzard Skins+", text = "Opening the talents, spellbook and other skinned windows no longer stutters." },
            { module = "Blizzard Skins+", forever = true, text = "The Mail Alt List forgets a friend's character not seen online for 90 days." },
            { module = "Blizzard Skins+", forever = true, text = "The List Self button in the Looking For Group window now looks disabled until you pick a category and activity." },
            { module = "Blizzard Skins+", forever = true, text = "The character sheet's stats list shows buffed and lowered stats in their section's color, instead of Blizzard's green and red." },
            { module = "Blizzard Skins+", text = "Buttons in skinned windows have a softer pixel border, and window and popup buttons have rounded corners with a lighter hover kept inside them." },
            { module = "Blizzard Skins+", text = "The tooltip's Font Size Scale is now Text Size Scale in the Blizzard Tooltip section, where the other tooltip settings are." },
            { module = "Blizzard Skins+", retail = true, text = "The Mail, Professions Book and Collections skins and the character and inspect sheets' square item icons work with patch 12.1.7's reworked windows." },
            { module = "Chat", text = "The Chat Menu sidebar icon now opens the chat menu on the Blizzard and Classic styles, and dims with a note while another chat tab is selected." },
            { module = "Chat", text = "An Accent Color panel border follows accent color changes right away." },
            { module = "Cooldown Manager", text = "Also Show Below now shows a buff that reached its last seconds in combat as soon as combat ends." },
            { module = "Cooldown Manager", text = "Self-linked cooldowns (for example Death Wish and Reckless Swings on WoW Forever) no longer stay grey in combat while ready." },
            { module = "Cooldown Manager", text = "Tracking Bars in a group stack without gaps again: bars for spells you have not learned give up their spot, and bars for custom spell IDs keep theirs only while the buff is up (always in keys and raids)." },
            { module = "Cooldown Manager", text = "Glow at Stacks on a target debuff (for example Sunder Armor) now lights as soon as the target reaches the stack count, instead of seconds late or after a target swap." },
            { module = "Cooldown Manager", text = "The hints at the bottom of the Tracking Bars Currently Editing menu fit inside the menu in every language, and the drag hint shows only when a bar has somewhere to go." },
            { module = "Damage Meters", text = "Spec and class icons on meter bars are zoomed in a little more by default." },
            { module = "Forever Essentials", forever = true, text = "Show Solo Player Zones is now Show Player Zones in LFG." },
            { module = "Forever Essentials", forever = true, text = "Map Markers shows the dungeon entrances in Stranglethorn Vale, Dustwallow Marsh, Azshara, Un'Goro Crater and The Riverglades, which were missing." },
            { module = "Forever Essentials", forever = true, text = "Loot Feed: Feral Combat skill-ups now show the skill's real maximum instead of 1." },
            { module = "General", text = "Our own tooltips now match your game tooltip settings: background, border, rounded corners and font size." },
            { module = "General", text = "Spell and item icons no longer go blank in scrolling dropdown lists, such as the Extra Spells lists, the Quickdraw picker and the Cooldown Manager spell picker." },
            { module = "General", text = "Checkbox and reorderable dropdown lists no longer close while you drag their scrollbar or a row past the list's edge." },
            { module = "General", text = "Pressing Escape over a module's Sync popup in the sidebar, or over the Create/Update Sync Group confirm, now closes only that popup instead of the whole settings window, and both popups have a close button." },
            { module = "General", text = "A conditional override now applies to a setting a spec override also changes while you play a spec outside that spec override's group; before, any spec override of a setting kept every conditional override off it." },
            { module = "General", forever = true, text = "An empty custom friends group keeps its header, so you can still rename, recolor, move or delete it." },
            { module = "General", forever = true, text = "The Macro Factory's Food and Drink macros now use Enriched Manna Biscuits." },
            { module = "General", text = "In Unlock Mode, dragging an element starts right away, and the Cast Bar snaps by its outline's real edges." },
            { module = "General", text = "In Unlock Mode, an element grabbed by its hover panel outside its own outline can now be dragged flush to the screen edge." },
            { module = "General", text = "In Unlock Mode, Element Options opens the settings of the Raid Frames and the Player Cast Bar again." },
            { module = "General", text = "In Unlock Mode, the GCD Bar, Swing Timer, Totem Bars and Arcane Soul Helper now have Element Options in their cog menu." },
            { module = "General", text = "A font from a SharedMedia addon no longer sometimes falls back to the game's standard font on unit frame and name texts after starting the game." },
            { module = "General", text = "Auto-Accept Friend Invites works with patch 12.1.7's invites, and accepts invites on WoW Forever again." },
            { module = "Group Finder", retail = true, text = "Fixed a Lua error in the applicant list while you are in a listed group you do not lead." },
            { module = "Group Finder", retail = true, text = "With patch 12.1.7, the voice filter word finds groups that list Discord or another voice mode, and Start a Group's voice chat dropdown takes the window's look." },
            { module = "Minimap", text = "The friends tooltip on the minimap now closes as soon as you move away, while you can still move onto it to whisper or invite." },
            { module = "Minimap", text = "An Accent Color border keeps its opacity when the accent color changes." },
            { module = "Minimap", retail = true, text = "With patch 12.1.7, Blizzard's hidden zone text above the minimap no longer opens the world map when clicked after a loading screen." },
            { module = "Mythic+ Tools", text = "Cast Bars with a custom size no longer sit off their spot after a reload while Where to Show keeps them hidden." },
            { module = "Nameplates", text = "With Class Resource Position Bottom and the cast bar moved above the health bar, the class resource no longer jumps up to the cast bar while the target casts." },
            { module = "Nameplates", text = "Fixed a Lua error in arenas when an opponent's away/busy status or guild changed while friendly Status Tags or the guild line were on." },
            { module = "Nameplates", text = "The Friendly Nameplate Style, Nameplate Stacking and Show Enemy Pet Nameplates now follow a profile switch, an import or a Conditional Override without a reload." },
            { module = "Profiles", text = "Importing a full account string no longer brings the sender's version along, which could mark the patch notes as new." },
            { module = "Quality of Life", text = "The loot roll Bar Texture list now includes your SharedMedia textures." },
            { module = "Quality of Life", text = "The Loot Roll Frame now picks up rolls another addon makes for you, such as a loot council addon passing for the raid." },
            { module = "Quality of Life", text = "The Loot Roll Frame's roll list now opens only while you hover the timer bar, not the item name above it." },
            { module = "Quality of Life", text = "The Loot Roll Frame is now 400 wide with 44 px icons by default, down from 500 and 48; a size you set yourself stays." },
            { module = "Quality of Life", text = "The Loot Roll Frame's timer text is now white at size 11 by default." },
            { module = "Quality of Life", text = "With the Shifter on, a moved window opened during combat now goes to its saved spot and size once combat ends." },
            { module = "Quality of Life", forever = true, text = "The Legacy window's challenge list no longer goes blank while the Shifter is on." },
            { module = "Quest Tracker", forever = true, text = "Clicking a quest in the EUI Quest Tracker opens Quest Details, or the quest log with the new Quest Click Behavior option; fold a quest with its arrow or Ctrl-click." },
            { module = "Quest Tracker", forever = true, text = "The EUI Quest Tracker always shows its quest focus buttons and stays on screen." },
            { module = "Quest Tracker", forever = true, text = "Picking the EllesmereUI or WoW Forever look turns on the EUI Quest Tracker." },
            { module = "Quest Tracker", forever = true, text = "Quest Details shows the quest's level and its side line in the quest's difficulty color, no longer darkened." },
            { module = "Quest Tracker", forever = true, text = "The quest timer bar in the EUI Quest Tracker no longer changes width every second." },
            { module = "Quest Tracker", forever = true, text = "With Group Quests by Zone on, the first zone name no longer sits cramped under the Quests header." },
            { module = "Quest Tracker", forever = true, text = "Right-clicking a quest in the EUI Quest Tracker now offers Open Quest Log, Quest Details has an Open Quest Log button beside its close button, and Remove Focus now reads Unfocus." },
            { module = "Quest Tracker", forever = true, text = "Announce Progress no longer errors on objectives whose text has singular and plural forms (French and other clients)." },
            { module = "Raid & Party Frames", text = "Hovercast keys, the mouse wheel included, no longer stop working after your bindings refresh with the cursor on a frame, or when moving off a frame onto a unit on a key a frame binding also uses." },
            { module = "Raid & Party Frames", forever = true, text = "Light's Vigil and Oath of Light are in the Buff Manager's Core Healing Buffs and spell lists." },
            { module = "Raid & Party Frames", text = "The Buff and Debuff Manager sidebars now list their Overrides at the bottom, dim an override that cannot apply to your current spec with the reason, and no longer drop you back to your base settings when you click the override in effect." },
            { module = "Raid & Party Frames", text = "On the Buff and Debuff Manager pages, the locked Overrides button now says what ends the lock, such as leaving your raid group or the battleground." },
            { module = "Raid & Party Frames", text = "The Buff and Debuff Manager pages now show the settings of the override in effect, Base Icons included, instead of your base settings beside its tiles." },
            { module = "Resource Bars", text = "Switching targets in combat no longer shows \"Interface action failed because of an AddOn\" when a secure frame is anchored to a Resource Bar." },
            { module = "Resource Bars", text = "While the options search is in use, the Threshold & Hash Lines editor now opens right under its section, and opening one editor closes any other." },
            { module = "Unit Frames", text = "Hovering the pet, Target of Target or Focus Target frame now reveals it together with its Player, Target or Focus frame when that frame uses Mouseover visibility." },
            { module = "Unit Frames", text = "A Mouseover Player frame now also fades in on hover while you are in a vehicle." },
            { module = "Unit Frames", text = "The animated Rested Indicator no longer draws behind the player frame's border." },
            { module = "Unit Frames", forever = true, text = "Under a Mouseover Player frame, a hunter's pet happiness icon now fades in on hover, so its tooltip and Click to Feed work." },
            { module = "Unit Frames", forever = true, text = "Leader of the Pack no longer leaves extra icons in Player Aura Bars when druids move in and out of range." },
            { module = "Unit Frames", text = "Escape closes the Buff Blacklist popup instead of the options window behind it, and the popup has a close button." },
            { module = "Localization", text = "Brazilian Portuguese, German, Korean, Simplified Chinese, Spanish and Traditional Chinese translations updated." },
        },
    },
    {
        version = "9.9.6",
        thanks = true,
        features = {
            {
                -- The Well Fed row of CONSUMABLES on the Auras, Buffs & Consumables page; the click is on the
                -- reminder itself, with no setting of its own (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Click Well Fed to Eat",
                desc    = "Clicking the Well Fed reminder eats a buff food from your bags: your Action Picker pick, else the food you last ate, else the best one you can eat",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "CONSUMABLES", highlight = "Well Fed" } or nil,
            },
            {
                -- The Show Average Item Level row of CORE OPTIONS in the Character Sheet card on the Window Skins
                -- page; the inspect sheet's twin sits in INSPECT SHEET (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "Show Average Item Level",
                desc    = "The character sheet shows your average item level under Blizz Default too, and the character and inspect sheets each gain a Show Average Item Level toggle",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins", section = "CORE OPTIONS", highlight = "Show Average Item Level" } or nil,
            },
            {
                -- The Tracking Bars page: Custom Cooldown ID is an entry of a bar's spell picker, under Custom
                -- Buff ID (both clients).
                module = "Cooldown Manager",
                title  = "Custom Cooldown ID",
                desc   = "Tracking Bars can follow the cooldown of any spell by its ID: pick Custom Cooldown ID in a bar's spell picker",
                nav    = { module = "EllesmereUICooldownManager", page = "Tracking Bars" },
            },
            {
                -- The CDM Bars page: Proc Glow and Max Charges Glow are rows of the menu of a spell added by ID
                -- (both clients).
                module = "Cooldown Manager",
                title  = "Glows for Custom Spells",
                desc   = "Spells added by ID now glow on procs like tracked spells, and their menu gains Proc Glow and Max Charges Glow",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars" },
            },
            {
                -- The CDM Bars page: Hidden (Until Castable) and Hidden Until Castable (Shift Icons) are values of
                -- Cooldown State Effect in an icon's menu (both clients).
                module = "Cooldown Manager",
                title  = "Hidden Until Castable",
                desc   = "A new Cooldown State Effect shows an icon only while its spell can be cast right now: usable, off cooldown and with enough resources. Works on spells added by ID too",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars" },
            },
            {
                -- The Enable Flight Timer row of FLIGHT TIMER on the Forever Essentials Travel page; the learning
                -- has no setting of its own (WoW Forever only).
                module  = "Forever Essentials",
                forever = true,
                title   = "Flight Times That Learn",
                desc    = "After you fly a route once, the flight timer and the flight map tooltip show its real time",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "Travel", section = "FLIGHT TIMER", highlight = "Enable Flight Timer" } or nil,
            },
            {
                -- The Player Aura Bars page of Unit Frames: both sliders sit in the Duration Text cog of a bar's
                -- Duration row (both clients).
                module = "Player Aura Bars",
                title  = "Decimals Below and Color Below",
                desc   = "A bar's Duration Text cog can show tenths of a second, and change the text's color, once an aura has only a few seconds left",
                nav    = { module = "EllesmereUIUnitFrames", page = "Player Aura Bars" },
            },
        },
        fixes = {
            { module = "AuraBuff Reminders", forever = true, text = "Raid Buffs reminders no longer count caster talent specs, such as Restoration druids or Holy paladins, as missing Battle Shout when their addons share their spec." },
            { module = "AuraBuff Reminders", forever = true, text = "The reminder row now shows Raid Buffs first, then Self Buffs, then Consumables." },
            { module = "AuraBuff Reminders", forever = true, text = "Divine Spirit reminders, and the Missing Buffs Spirit icon on Raid & Party Frames, no longer count warriors and rogues." },
            { module = "Cooldown Manager", text = "Tracking Bars for custom buff IDs now show their fill, timer and stacks in dungeon and raid combat, also for buffs Blizzard's Cooldown Manager does not track. The game draws these bars, so they show no corner radius, threshold colors, tick marks or Pandemic Glow." },
            { module = "Cooldown Manager", text = "On buff bars with Always Show Buffs or Keep Buffs in Same Place, a custom spell ID now shows in its place in the bar's order instead of at the end." },
            { module = "Cooldown Manager", text = "Spells added by ID now show their charges like spells from Blizzard's Cooldown Manager, with no Show Charges checkbox, and keep showing the recharge while a charge is in hand." },
            { module = "Cooldown Manager", text = "Tracking Bars with Charge Hash Lines now show the Stack Threshold color." },
            { module = "Cooldown Manager", text = "Tracking Bars with Decimals on now show tenths of a second in Mythic+ and raid combat too." },
            { module = "Forever Essentials", forever = true, text = "The flight timer now follows flights the server speeds up partway, so it reaches 0:00 as you land." },
            { module = "General", text = "Spell ID on Tooltip now shows on spells with charges in Mythic+ and raid combat." },
            { module = "Minimap", text = "Hovering the mail icon no longer causes an error when a recent sender is unknown." },
            { module = "Minimap", text = "With the round Blizzard Style map at the top of the screen, the zone bar and its zone name now stay on screen." },
            { module = "Raid & Party Frames", text = "Pet frames now show debuffs, dispel highlights and Buff Manager indicators." },
            { module = "Localization", text = "German, Korean, Simplified Chinese and Traditional Chinese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "9.9.5",
        features = {
            {
                -- The Demonic Sacrifice row (warlocks) of SELF BUFFS on the Auras, Buffs & Consumables page; its cog
                -- picks the demon (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Demonic Sacrifice",
                desc    = "Self Buffs reminds a warlock with Demonic Sacrifice when its buff is missing; the icon summons the demon, then sacrifices it. Off by default",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "SELF BUFFS", highlight = "Demonic Sacrifice" } or nil,
            },
            {
                -- The Where to Show row of SELF BUFFS on the Auras, Buffs & Consumables page (WoW Forever only).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Self Buffs and Consumables",
                desc    = "The reminders are split into Self Buffs and Consumables, each with its own Where to Show and sound, and weapon imbues or poisons are now separate from weapon stones and oils",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "SELF BUFFS", highlight = "Where to Show" } or nil,
            },
            {
                -- The Show Item Level for Items row, last in BLIZZARD TOOLTIP on the Tooltips, Menus & Popups page;
                -- its cog holds the modifier, position, color, compare and bags options (WoW Forever only).
                module  = "Blizzard Skins+",
                forever = true,
                title   = "Item Level on Item Tooltips",
                desc    = "Weapon and armor tooltips can show their item level, with an optional difference from what you have equipped. Off by default",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD TOOLTIP", highlight = "Show Item Level for Items" } or nil,
            },
            {
                -- The Clickable Cast Bar row of NAMEPLATE SPACING on the Nameplates General page (both clients).
                module = "Nameplates",
                title  = "Clickable Cast Bar",
                desc   = "Enemy nameplates can include the cast bar in their click area, so clicking a cast bar targets the unit. Off by default",
                nav    = { module = "EllesmereUINameplates", page = "General", section = "NAMEPLATE SPACING", highlight = "Clickable Cast Bar" },
            },
            {
                -- Hide Your Pet sits in the cog of the Hide Self row, FRAMES on the Party page (both clients).
                module = "Raid & Party Frames",
                title  = "Hide Your Pet",
                desc   = "With Hide Self on, a new option in its cog hides your own pet from the party pets too. Off by default",
                nav    = { module = "EllesmereUIRaidFrames", page = "Party", section = "FRAMES", highlight = "Hide Self" },
            },
            {
                -- Custom is a value of the Health Text dropdown, HEALTH BAR on the Class, Power and Health Bars page
                -- (Power Text's twin in POWER BAR; both clients).
                module = "Resource Bars",
                title  = "Custom Health and Power Text",
                desc   = "Health Text and Power Text gain a Custom option: write your own text with tags such as [hp:abr] or [pp:pct]%",
                nav    = { module = "EllesmereUIResourceBars", page = "Class, Power and Health Bars", section = "HEALTH BAR", highlight = "Health Text" },
            },
        },
        fixes = {
            { module = "AuraBuff Reminders", forever = true, text = "With no Firestone or Spellstone in your bags, the warlock's weapon reminder now casts Create Firestone or Create Spellstone first; the next click applies the stone." },
            { module = "Cooldown Manager", text = "Also Show Below accepts up to an hour (3600 seconds), so long buffs can show again in their last minutes." },
            { module = "Cooldown Manager", forever = true, text = "Soulstone has its own item entry under Potions & Healthstone, which shows the stone's cooldown; the Soulstone Resurrection spell, which never showed one, is no longer offered for cooldown and utility bars." },
            { module = "General", text = "Resolved an issue with various fonts displaying incorrectly." },
            { module = "Quality of Life", text = "Self Combat Text shows the damage that gets through a partial absorb, block or resist (for example \"-1,234 (567 Absorbed)\"), as Blizzard's own combat text does, instead of only \"Absorb\"." },
            { module = "Quest Tracker", text = "The Wowhead Link popup's Close button closes it again after the link was cut or deleted from the box." },
            { module = "Unit Frames", text = "Cast bar textures with a gradient or pattern are no longer squeezed into the filled part: the texture stays in place as the cast fills." },
            { module = "Unit Frames", text = "Under Blizzard Style and WoW Forever Style the cast bar background no longer shows in the empty icon slot when the cast icon is moved with its offsets." },
            { module = "Unit Frames", text = "The options preview draws a detached power bar above or below the frame as the live frame does, following the Detached Power Bar strata." },
            { module = "Localization", text = "Traditional Chinese, Portuguese (Brazil) and Spanish translations updated." },
        },
    },
    {
        -- An extension of 9.9.3, released a day after it: no fixes or thank-you line of its
        -- own, and 9.9.3's card opens with this one (`openNext`, read only while it is newest).
        version = "9.9.4",
        openNext = true,
        heroes = {
            {
                -- The Enable Loot Roll Frame row of LOOT ROLLS on Quality of Life's Loot page (both clients).
                module = "Quality of Life",
                title  = "Loot Roll Frame",
                desc   = "Group loot rolls show as one compact, movable list in place of Blizzard's popups: roll from the list, and see how many picked each choice, who won, and everyone's rolls on hover. Off by default.",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "LOOT ROLLS", highlight = "Enable Loot Roll Frame" },
            },
        },
    },
    {
        version = "9.9.3",
        thanks = true,
        heroes = {
            {
                -- The Corner Radius cog on Border Size: the CDM Bars page's ICON DISPLAY (the link), Tracking Bars,
                -- the aura Border Size of Unit Frames, Raid & Party Frames and Player Aura Bars, and Apply Radius to
                -- Auras in the nameplate Corner Radius cog (both clients). No module prefix: the card spans five modules.
                title = "Rounded Icons",
                desc  = "A Corner Radius cog on Border Size rounds your icons, their border and cooldown swipe: auras on Unit Frames, Raid & Party Frames, Player Aura Bars and nameplates, and the Cooldown Manager. Solid borders only, off by default.",
                nav   = { module = "EllesmereUICooldownManager", page = "CDM Bars", section = "ICON DISPLAY", highlight = "Border Size" },
            },
            {
                -- The Show Waypoints in the World row of WORLD MAP on the Forever Essentials General page (WoW Forever only).
                module  = "Forever Essentials",
                forever = true,
                title   = "Show Waypoints in the World",
                desc    = "A marker over your tracked quest or map pin in the world, with its distance and the time to get there, and an arrow at the screen edge while it is out of sight. Off by default.",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "WORLD MAP", highlight = "Show Waypoints in the World" } or nil,
            },
        },
        features = {
            {
                -- The Set Sections cog on the Split Set Gear by Set row, CATEGORIES on the Bags page (both clients).
                module = "Bags",
                title  = "Set Sections",
                desc   = "Split Set Gear by Set has a Set Sections cog: show each set as its own section in the bags, or nest the sets under Item Set Gear in the bank",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "CATEGORIES", highlight = "Split Set Gear by Set" },
            },
            {
                -- Show Icon Divider is a row of the Icon Settings cog on the Show Icon row, DISPLAY on the Tracking
                -- Bars page (both clients).
                module = "Cooldown Manager",
                title  = "Tracking Bar Icon Divider",
                desc   = "Show Icon Divider draws a line in the bar's border style between the spell icon and the fill, in the Icon Settings cog",
                nav    = { module = "EllesmereUICooldownManager", page = "Tracking Bars", section = "DISPLAY", highlight = "Show Icon" },
            },
            {
                -- The Test Bars button at the end of DISPLAY on the Damage Meters page (both clients).
                module = "Damage Meters",
                title  = "Test Bars",
                desc   = "A Test Bars button fills your meter windows with sample bars, so you can see your appearance changes without a fight",
                nav    = { module = "EllesmereUIDamageMeters", page = "Damage Meters", section = "DISPLAY", highlight = "Test Bars" },
            },
            {
                -- The Fishing Key row of FISHING on the Forever Essentials General page (WoW Forever only).
                module  = "Forever Essentials",
                forever = true,
                title   = "Mouse Wheel Fishing Key",
                desc    = "The Fishing Key can now be a mouse wheel direction, with or without Shift, Ctrl or Alt",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "FISHING", highlight = "Fishing Key" } or nil,
            },
            {
                -- The condition picker of a conditional group, from the Overrides tab of Profiles & Presets in its
                -- Conditional Overrides mode (both clients).
                module = "General",
                title  = "Raid Group Condition",
                desc   = "Conditional Overrides can now apply while you are in a raid group, in the open world or inside a dungeon; the Raid condition is now named Raid (instance)",
                nav    = { module = "_EUIProfiles", page = "Overrides",
                           preSelect = function() EllesmereUI._overridesTabMode = "cond" end },
            },
            {
                -- Distance is a value of the Sort Quests dropdown, TRACKING on the Quest Tracker page (WoW Forever's
                -- custom tracker only).
                module  = "Quest Tracker",
                forever = true,
                title   = "Distance Sort",
                desc    = "Sort Quests can order the custom tracker's quests by distance, nearest first, re-sorting when you stop moving",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "Quest Tracker", section = "TRACKING", highlight = "Sort Quests" } or nil,
            },
            {
                -- Right and then Down is a value of the Group Growth dropdown, LAYOUT on the Frames page; Groups Before
                -- Wrap sits in its cog and in each custom raid size's cog (both clients).
                module = "Raid & Party Frames",
                title  = "Right and then Down Growth",
                desc   = "A Group Growth that fills a row of groups and starts the next row below, and Groups Before Wrap sets how many groups fill each row or column",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "LAYOUT", highlight = "Group Growth" },
            },
            {
                -- The Class Colored swatch on Border Size, DISPLAY on the Main Frames page with the Target frame
                -- selected (its Border Settings cog holds Elite / Rare); Raid & Party Frames' twin on its Frames page.
                module = "Unit Frames",
                title  = "Class Colored Borders",
                desc   = "Border Size has a Class Colored swatch beside the border color (Raid & Party Frames too), and Target and Focus can color elite and rare borders from its cog",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "DISPLAY", highlight = "Border Size",
                           preSelect = function() if EllesmereUI._setUnitFrameUnit then EllesmereUI._setUnitFrameUnit("target") end; EllesmereUI._pendingUnitSelect = "target" end },
            },
            {
                -- Level Text: Classification is a row of a level text's cog in HEALTH BAR on the Main Frames page
                -- (shown while that text shows the level); the tags are in the Custom text template's list.
                module = "Unit Frames",
                title  = "Classification Text",
                desc   = "New [classification] and [classification:abbr] text tags, and Level Text: Classification in a level text's cog adds +, R or R+ after the level",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "HEALTH BAR",
                           preSelect = function() if EllesmereUI._setUnitFrameUnit then EllesmereUI._setUnitFrameUnit("target") end; EllesmereUI._pendingUnitSelect = "target" end },
            },
            {
                -- The Bar Position row of POWER BAR on the Mini Frames page with Target of Target selected (both clients).
                module = "Unit Frames",
                title  = "Mini Frame Power Bars",
                desc   = "Target of Target and Focus Target can show a power bar in the EllesmereUI style; Bar Position, off by default",
                nav    = { module = "EllesmereUIUnitFrames", page = "Mini Frames", section = "POWER BAR", highlight = "Bar Position",
                           preSelect = function() if EllesmereUI._setMiniUnit then EllesmereUI._setMiniUnit("targettarget") end; EllesmereUI._pendingMiniSelect = "targettarget" end },
            },
        },
        fixes = {
            { module = "Bags", text = "With Split Set Gear by Set on, each equipment set's category no longer goes missing from the bags and the bank after logging in." },
            { module = "Bags", text = "With the new Keep Layout While Taking Items Out option (off by default), the bags and the bank keep every category in place while you sell, use or move items out." },
            { module = "Chat", retail = true, text = "New profiles start with Friends, Copy Chat, M+ Portals and Chat Menu on the sidebar." },
            { module = "Chat", forever = true, text = "New profiles start with Friends, Copy Chat, Durability and Chat Menu on the sidebar." },
            { module = "Cooldown Manager", text = "Show Item Count set to Never or Out of Combat now also hides a spell's reagent count, such as Vanish's Flash Powder." },
            { module = "Cooldown Manager", text = "Bar Glows set to At Stacks no longer light up below the chosen count." },
            { module = "Cooldown Manager", text = "Custom auras on a buff bar now follow the bar's Cooldown Swipe setting." },
            { module = "Cooldown Manager", retail = true, text = "Potions added by Custom Spell ID on a buff bar now become the potion's preset and keep their place in the bar's order." },
            { module = "Cooldown Manager", forever = true, text = "Icons of spells whose buff shares the spell's ID, such as Death Wish or Bloodthirst, no longer stay grey while the spell is ready." },
            { module = "Cooldown Manager", forever = true, text = "An Arcane Blast Tracking Bar no longer refills on every cast, and it now shows its stack count." },
            { module = "Damage Meters", text = "Pet spells in the breakdown show the pet's name, as in Blizzard's meter." },
            { module = "Damage Meters", text = "A window resized before it was ever moved now stays where it is after a reload." },
            { module = "Forever Essentials", forever = true, text = "The Loot Feed now shows coin from opened junkboxes and quest rewards as a Money row and counts it toward Gold per Hour." },
            { module = "Forever Essentials", forever = true, text = "Hovering Reset Session on the Gold per Hour Tracker now shows its Ctrl + Click hint." },
            { module = "Forever Essentials", forever = true, text = "Simplified Stats now shortens and colors the crafted item's stats on profession trainer recipes." },
            { module = "General", text = "Cropped icons in the Cooldown Manager, Action Bars, AuraBuff Reminders, Player Aura Bars and Quality of Life no longer stretch the icon art; only the top and bottom are cut." },
            { module = "General", text = "The Gotham Narrow font can now be used on Russian clients." },
            { module = "Nameplates", text = "Friendly nameplates no longer cause a Lua error when a guild or away/busy update arrives for your target's or focus's target." },
            { module = "Player Aura Bars", text = "A filter border no longer leaves square edges under a custom icon shape picked in the same session." },
            { module = "Quality of Life", text = "The Macro Factory's item macro menu shows its options in your saved priority order, and dragging a row moves the right entry." },
            { module = "Quality of Life", retail = true, text = "The Macro Factory's Food macro now finds Tranquility Bloom Tea in your bags." },
            { module = "Quest Tracker", forever = true, text = "Clicking anywhere on a quest in the tracker now works, and Open Quest Log opens every tracked quest, not only the first ones." },
            { module = "Quest Tracker", forever = true, text = "Sort Quests by Zone no longer reshuffles when you open the map: your current zone comes first, then the others A-Z." },
            { module = "Quest Tracker", forever = true, text = "Objective text no longer runs under a quest's item button." },
            { module = "Raid & Party Frames", text = "Party target frames no longer show their health fill blurring past the border at some frame sizes." },
            { module = "Raid & Party Frames", forever = true, text = "Heal Prediction is on for new profiles." },
            { module = "Resource Bars", text = "The health bar's threshold color no longer stays on the low-health color after a heal." },
            { module = "Resource Bars", forever = true, text = "Spell Cost Prediction no longer stays drawn on the mana bar after a cast ends, on the player frame's power bar too." },
            { module = "Unit Frames", text = "Target of Target, Focus Target and Pet borders now match the main frames' exact border size, with their own Width / Height Offset." },
            { module = "Localization", text = "German, Spanish, Portuguese (Brazil), Korean and Traditional Chinese translations updated." },
        },
    },
}

-------------------------------------------------------------------------------
--  FCT font -- handled by EllesmereUI_Startup.lua which runs earlier.
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
--  The Unlock Mode and Click to Edit Anything keys (General page): real game
--  bindings to the two commands in Bindings.xml, saved to the binding set in
--  use, so the game's own Keybindings window shows and edits the same keys.
--  A new key is noted for Uninstall EUI first, which gives it back to what it
--  did before. chord nil unbinds. Refused in combat (SaveBindings is blocked).
-------------------------------------------------------------------------------
local function BindModeKey(action, chord)
    if InCombatLockdown() then
        EllesmereUI.PrintError(EllesmereUI.L("Keybinds can't be changed in combat."))
        return
    end
    local old1, old2 = GetBindingKey(action)
    if chord then
        if chord == old1 then return end
        EllesmereUI.NoteBinding(chord, GetBindingAction(chord))
        if not SetBinding(chord, action) then
            EllesmereUI.PrintError(EllesmereUI.Lf("%1$s could not be bound.", GetBindingText(chord) or chord))
            return
        end
        -- The new key replaces the first one; a second key set in the game's
        -- Keybindings window stays.
        if old1 and old1 ~= chord then SetBinding(old1, nil) end
    else
        if not (old1 or old2) then return end
        if old1 then SetBinding(old1, nil) end
        if old2 then SetBinding(old2, nil) end
    end
    SaveBindings(GetCurrentBindingSet())
end

-- Wait for EllesmereUI to exist
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    if not EllesmereUI or not EllesmereUI.RegisterModule then return end
    local PP = EllesmereUI.PanelPP

    local GLOBAL_KEY = EllesmereUI.GLOBAL_KEY or "_EUIGlobal"
    local floor = math.floor
    local ceil  = math.ceil
    local max   = math.max

    ---------------------------------------------------------------------------
    --  CVar helpers
    ---------------------------------------------------------------------------
    local function GetCVarNum(cvar)
        return tonumber(GetCVar(cvar)) or 0
    end

    local function SetCVarSafe(cvar, value)
        if InCombatLockdown() then return end
        EllesmereUI.SetCVar(cvar, value)
    end

    -- Graphics and sound settings (Optimize My FPS and Graphics, its Restore and
    -- Increase Game Image Quality) are written as they are, not through
    -- EllesmereUI.SetCVar: Optimize keeps its own Restore, and Uninstall EUI
    -- never touches them.
    local function SetGfxCVar(cvar, value)
        if InCombatLockdown() then return end
        SetCVar(cvar, value)
    end

    --- Returns current, default as strings (nil-safe)
    local function CVarInfo(cvar)
        local cur, def = C_CVar.GetCVarInfo(cvar)
        return cur or "", def or ""
    end

    --- True while the CVar sits at Blizzard's built-in default (untouched by player or addon).
    local function IsAtBlizzardDefault(cvar)
        local cur, def = CVarInfo(cvar)
        return cur == def
    end

    ---------------------------------------------------------------------------
    --  EUI preferred defaults -- only applied when CVar == Blizzard default
    --
    --  { cvarName, euiPreferred }
    ---------------------------------------------------------------------------
    local EUI_DEFAULTS = {
        { "cameraDistanceMaxZoomFactor",                    "2.6" },
        { "ActionButtonUseKeyDown",                         "1"   },
    }

    --- Walk the table once at login and apply only where safe.
    local function ApplySmartDefaults()
        for _, entry in ipairs(EUI_DEFAULTS) do
            local cvar, preferred = entry[1], entry[2]
            if IsAtBlizzardDefault(cvar) then
                SetCVarSafe(cvar, preferred)
            end
        end
    end
    ApplySmartDefaults()

    -- Apply suppress lua errors on login (default: ON). This runs again at the
    -- first panel open of a session; Debug Mode keeps the error window on.
    if (not EllesmereUIDB or EllesmereUIDB.suppressErrors ~= false) and not EllesmereUI.DebugModeActive() then
        SetCVarSafe("scriptErrors", "0")
    end

    -- Optimized graphics settings are NOT re-applied on login: SetCVar already persists, so re-applying would override the user's manual adjustments.

    ---------------------------------------------------------------------------
    --  General page
    ---------------------------------------------------------------------------
    local function BuildGeneralPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h

        parent._showRowDivider = true

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -------------------------------------------------------------------
        --  Optimized graphics CVar table + buttons (above all sections)
        -------------------------------------------------------------------
        local OPTIMIZED_CVARS = {
            { "graphicsShadowQuality",      "1" },
            { "graphicsLiquidDetail",       "0" },
            { "graphicsParticleDensity",    "5" },
            { "graphicsSSAO",              "0" },
            { "graphicsDepthEffects",       "0" },
            { "graphicsComputeEffects",     "0" },
            { "graphicsOutlineMode",        "0" },
            { "graphicsTextureResolution",  "2" },
            { "graphicsSpellDensity",       "0" },
            { "graphicsProjectedTextures",  "1" },
            { "graphicsViewDistance",        "0" },
            { "graphicsEnvironmentDetail",  "0" },
            { "graphicsGroundClutter",      "0" },
            { "RAIDsettingsEnabled",        "0" },
            { "ResampleAlwaysSharpen",      "1" },
            -- Reverb runs a full effect bus over the mix; disabling it trims audio DSP work and keeps spell/interrupt cues dry and crisp.
            { "Sound_EnableReverb",         "0" },
        }

        local function ApplyOptimizedGfx()
            -- Refused in combat, where SetGfxCVar writes nothing: a backup taken
            -- then would turn the card into Restore with nothing optimized.
            if InCombatLockdown() then return end
            if not EllesmereUIDB then EllesmereUIDB = {} end
            -- One-time store: only snapshot if no backup exists yet
            if not EllesmereUIDB.gfxBackup then
                local backup = {}
                for _, entry in ipairs(OPTIMIZED_CVARS) do
                    backup[entry[1]] = GetCVar(entry[1])
                end
                backup["Contrast"] = GetCVar("Contrast")
                EllesmereUIDB.gfxBackup = backup
            else
                -- Backfill CVars added to the list after the original snapshot so Restore covers them too.
                local backup = EllesmereUIDB.gfxBackup
                for _, entry in ipairs(OPTIMIZED_CVARS) do
                    if backup[entry[1]] == nil then
                        backup[entry[1]] = GetCVar(entry[1])
                    end
                end
            end
            for _, entry in ipairs(OPTIMIZED_CVARS) do
                SetGfxCVar(entry[1], entry[2])
            end
            local curContrast = tonumber(GetCVar("Contrast")) or 50
            if curContrast <= 55 then
                SetGfxCVar("Contrast", curContrast + 10)
            end
            local rl = EllesmereUI._widgetRefreshList
            if rl then for i = 1, #rl do rl[i]() end end
        end

        local function RestoreGfxSettings()
            if not EllesmereUIDB or not EllesmereUIDB.gfxBackup then return end
            if InCombatLockdown() then return end
            local backup = EllesmereUIDB.gfxBackup
            for _, entry in ipairs(OPTIMIZED_CVARS) do
                local saved = backup[entry[1]]
                if saved then SetGfxCVar(entry[1], saved) end
            end
            if backup["Contrast"] then SetGfxCVar("Contrast", backup["Contrast"]) end
            EllesmereUIDB.gfxBackup = nil
            local rl2 = EllesmereUI._widgetRefreshList
            if rl2 then for i = 1, #rl2 do rl2[i]() end end
        end

        -------------------------------------------------------------------
        --  TOP SECTION: one line, Optimize My FPS and Graphics | Debug Mode.
        --  While a graphics backup exists the Optimize card restores it
        --  instead. (Reset ALL, the module resets and Uninstall EUI are tabs
        --  of their own: EUI_ResetUninstall_Options.lua.)
        -------------------------------------------------------------------
        local MEDIA_ICONS = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"
        -- Red for stop (Restore, Deactivate Debug Mode), EllesmereUI's own green
        -- (#0cd29d) for go (Optimize and its link): fixed, never the theme accent.
        local WARN = { r = 0.9, g = 0.3, b = 0.3 }
        local GO = { r = 0x0c / 255, g = 0xd2 / 255, b = 0x9d / 255 }
        local DEBUG_Y = { r = 1, g = 0.84, b = 0 }

        -- The first card's two forms: Optimize, or Restore while a backup exists
        -- (restore given: that form, else the current one).
        local function HasGfxBackup() return (EllesmereUIDB and EllesmereUIDB.gfxBackup) ~= nil end
        local function GfxCardContent(restore)
            if restore == nil then restore = HasGfxBackup() end
            if restore then
                return MEDIA_ICONS .. "undo.png", EllesmereUI.L("Restore My Graphics Settings"),
                    EllesmereUI.L("Put back your graphics from before optimizing.")
            end
            return MEDIA_ICONS .. "optimize.png", EllesmereUI.L("Optimize My FPS and Graphics"),
                EllesmereUI.L("Tune graphics for higher FPS and clarity.")
        end

        -- Debug Mode: yellow to turn other addons off, red to turn them back on. Both reload.
        local debugOn = EllesmereUI.DebugModeActive()
        local dbgOnTitle, dbgOnDesc = EllesmereUI.L("Activate Debug Mode"), EllesmereUI.L("Turn off all other addons to test EUI.")
        local dbgOffTitle, dbgOffDesc = EllesmereUI.L("Deactivate Debug Mode"), EllesmereUI.L("Turn your other addons back on.")
        local function ConfirmDebugMode()
            if EllesmereUI.DebugModeActive() then
                EllesmereUI:ShowConfirmPopup({
                    title       = EllesmereUI.L("Deactivate Debug Mode"),
                    message     = EllesmereUI.L("Turns your other addons back on for this character and reloads the UI."),
                    confirmText = EllesmereUI.L("Deactivate & Reload"),
                    cancelText  = EllesmereUI.L("Cancel"),
                    reload      = true,
                    onConfirm   = EllesmereUI.ExitDebugMode,
                })
                return
            end
            EllesmereUI:ShowConfirmPopup({
                title       = EllesmereUI.L("Activate Debug Mode"),
                message     = EllesmereUI.L("Turns off every addon except EUI for this character and reloads the UI, to test EUI on its own.") .. "\n\n"
                    .. EllesmereUI.L("Click Deactivate Debug Mode here to turn them back on. Addons you had already turned off stay off."),
                confirmText = EllesmereUI.L("Activate & Reload"),
                cancelText  = EllesmereUI.L("Cancel"),
                reload      = true,
                onConfirm   = EllesmereUI.EnterDebugMode,
            })
        end

        -- One line of two: Optimize (a boxed button, with its "What Does This
        -- Do?" link under it) or Restore (plain and red), and boxed Debug Mode.
        local GFX_GAP = 8

        -- "What Does This Do?": what Optimize changes. Built first, so the
        -- card's footer can take its measured height.
        local infoBtn = CreateFrame("Button", nil, parent)
        infoBtn:SetFrameLevel(parent:GetFrameLevel() + 5)
        local infoH
        do
            local EG = GO
            local infoFS = infoBtn:CreateFontString(nil, "OVERLAY")
            infoFS:SetFont(EllesmereUI.EXPRESSWAY, 12, EllesmereUI.GetFontOutlineFlag())
            infoFS:SetTextColor(EG.r, EG.g, EG.b, 0.70)
            infoFS:SetText(EllesmereUI.L("What Does This Do?"))
            infoFS:SetPoint("TOP")
            infoH = math.ceil(infoFS:GetStringHeight())
            infoBtn:SetSize(infoFS:GetStringWidth() + 10, infoH)
            infoBtn:SetScript("OnEnter", function() infoFS:SetTextColor(EG.r, EG.g, EG.b, 1) end)
            infoBtn:SetScript("OnLeave", function() infoFS:SetTextColor(EG.r, EG.g, EG.b, 0.70) end)
            -- Three parts, each its own translation.
            local CHANGES = "What we change:\n\n"
                .. "Shadow Quality - Fair (balanced quality/FPS)\n"
                .. "Liquid Detail - Disabled\n"
                .. "Particle Density - Set to Ultra (keeps important spell effects)\n"
                .. "SSAO (Ambient Occlusion) - Disabled\n"
                .. "Depth Effects - Disabled\n"
                .. "Compute Effects - Disabled\n"
                .. "Outline Mode - Disabled\n"
                .. "Texture Resolution - Set to High\n"
                .. "Spell Density - Set to Essential\n"
                .. "Projected Textures - Enabled (needed for ground effects)\n"
                .. "View Distance - Reduced to 1\n"
                .. "Environment Detail - Reduced to 1\n"
                .. "Ground Clutter - Reduced to 1\n"
                .. "Raid/Dungeon Settings - Uses same settings everywhere\n"
                .. "Resample Sharpening - Enabled (crisper image)\n"
                .. "Contrast - Boosted by +10 (if currently 55 or below)\n"
                .. "Enable Reverb - Disabled (spell and interrupt audio cues stay crisp)\n\n"
                .. "These settings prioritize frame rate and visual clarity over environmental detail. Textures stay high quality so your character and the world still look perfect."
            infoBtn:SetScript("OnClick", function()
                EllesmereUI:ShowInfoPopup({
                    title = "FPS & Graphics Optimization",
                    content = EllesmereUI.L("This feature optimizes your in-game graphics settings to give you the best combination of high FPS and visual clarity.")
                        .. "\n\n" .. EllesmereUI.L("After optimizing, the button changes to 'Restore My Graphics Settings', which reverts every change.")
                        .. "\n\n\n" .. EllesmereUI.L(CHANGES),
                })
            end)
        end

        -- "What Does This Do?" explains Optimize, so it and its gap exist only
        -- in the Optimize form: under Restore the row has no footer and the
        -- page below moves up. A click that changes the form rebuilds the
        -- page for it. Its text keeps one width for both forms.
        local showInfo = not HasGfxBackup()
        local gfxIcon, gfxTitle, gfxDesc = GfxCardContent()
        local _, altTitle, altDesc = GfxCardContent(showInfo)
        local cards
        y, cards = EllesmereUI.BuildActionCardRow(parent, y, {
            { icon = gfxIcon, title = gfxTitle, desc = gfxDesc,
              hero = showInfo, accent = showInfo and GO or WARN,
              sizeAlso = { altTitle, altDesc },
              onClick = function()
                  local had = HasGfxBackup()
                  if had then RestoreGfxSettings() else ApplyOptimizedGfx() end
                  if HasGfxBackup() ~= had then EllesmereUI:RefreshPage(true) end
              end },
            { icon = MEDIA_ICONS .. "eui-bug.png", hero = true, accent = debugOn and WARN or DEBUG_Y,
              title = debugOn and dbgOffTitle or dbgOnTitle, desc = debugOn and dbgOffDesc or dbgOnDesc,
              sizeAlso = debugOn and { dbgOnTitle, dbgOnDesc } or { dbgOffTitle, dbgOffDesc },
              onClick = ConfirmDebugMode },
        }, { inline = true, columns = 2, footer = (showInfo or EllesmereUI.DebugErrors()) and (GFX_GAP + infoH) or nil })
        local gfxCard = cards[1]
        -- Under Debug Mode: "View Saved Errors (N)" (ready to copy) on the left, "Clear Errors" on the right.
        local errs = EllesmereUI.DebugErrors()
        if errs then
            local errLink = EllesmereUI.BuildAccentLink(cards[2],
                EllesmereUI.L("View Saved Errors") .. " (" .. #errs .. ")", function()
                    EllesmereUI:ShowCopyPopup(EllesmereUI.L("Saved Errors"),
                        EllesmereUI.L("Lua errors caught while Debug Mode was on. Press Ctrl+C to copy."),
                        EllesmereUI.DebugErrorsText(), { keep = "debugErrors" })
                end, { color = { DEBUG_Y.r, DEBUG_Y.g, DEBUG_Y.b } })
            local clearLink
            clearLink = EllesmereUI.BuildAccentLink(cards[2], EllesmereUI.L("Clear Errors"), function()
                EllesmereUI.ClearDebugErrors()
                -- Nothing left to view: both links go (the page shows them again
                -- once it is built with new errors).
                if errLink then errLink:Hide() end
                if clearLink then clearLink:Hide() end
            end, { color = { WARN.r, WARN.g, WARN.b } })
            -- Text at the top, as the info link's, so all sit on one line.
            for _, link in ipairs({ errLink, clearLink }) do
                link:SetHeight(infoH)
                link.fs:ClearAllPoints()
                link.fs:SetPoint("TOP")
            end
            if errLink then PP.Point(errLink, "TOPLEFT", cards[2], "BOTTOMLEFT", 0, -GFX_GAP) end
            if clearLink then PP.Point(clearLink, "TOPRIGHT", cards[2], "BOTTOMRIGHT", 0, -GFX_GAP) end
        end
        -- The link rides the card: clearing the page search shows every
        -- top-level page frame again, which would bring it back over Restore.
        infoBtn:SetParent(gfxCard)
        infoBtn:SetFrameLevel(gfxCard:GetFrameLevel() + 5)
        infoBtn:SetShown(showInfo)
        EllesmereUI.RegisterWidgetRefresh(function() gfxCard:SetCardContent(GfxCardContent()) end)
        PP.Point(infoBtn, "TOP", gfxCard, "BOTTOM", 0, -GFX_GAP)
        y = y - 6

        -------------------------------------------------------------------
        --  DISPLAY
        -------------------------------------------------------------------
        _, h = W:SectionHeader(parent, "DISPLAY", y);  y = y - h

        -- Row 1: UI Accent Color | EUI Options Theme (the same row as
        -- Appearance > Colors' ACCENT section: EUI_Colors_Options.lua)
        h = EllesmereUI._BuildAccentThemeRow(parent, y);  y = y - h

        -- EUI Options Language (Row 2's right slot): options-panel display language (auto-detects the client; untranslated text falls back to English).
        local langCfg
        do
            -- _noLoc: the language list itself is never translated, so a player who booted the wrong language can always read and change it.
            local langValues = {
                _noLoc = true,
                ["auto"] = { text = EllesmereUI.L("Automatic (Client)") },
                ["enUS"] = { text = "English" },
                ["deDE"] = { text = "Deutsch" },
                ["frFR"] = { text = "Français" },
                ["esES"] = { text = "Español (EU)" },
                ["esMX"] = { text = "Español (LatAm)" },
                ["itIT"] = { text = "Italiano" },
                ["ptBR"] = { text = "Português (BR)" },
                ["ruRU"] = { text = "Русский" },
                ["koKR"] = { text = "한국어 (Korean)" },
                ["zhCN"] = { text = "简体中文 (Simplified Chinese)" },
                ["zhTW"] = { text = "繁體中文 (Traditional Chinese)" },
            }
            local langOrder = { "auto", "enUS", "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }
            -- Pin each entry to the plain font its own script needs, independent
            -- of whichever display locale is currently active.
            for _, key in ipairs(langOrder) do
                langValues[key].font = LP_FontFor(key)
            end
            -- "auto"'s own text is translated, not a fixed native-script name, so
            -- its script follows the ACTIVE locale rather than its own key.
            langValues["auto"].font = LP_FontFor(EllesmereUI.LOCALE)

            local function LanguageReload()
                EllesmereUI:ShowConfirmPopup({
                    title       = "Reload Required",
                    message     = "Changing the language requires a UI reload.",
                    confirmText = "Reload Now",
                    cancelText  = "Later",
                    reload      = true,
                })
            end

            -- A non-English game client reads only its own translation file, its
            -- pair's and none other: EllesmereUILocales.toc tags each file with
            -- the client languages that load it (keep LANG_PAIR in step with its
            -- pairs). English clients read every file.
            local LANG_PAIR = { esMX = "esES", zhCN = "zhTW", zhTW = "zhCN" }
            local clientLocale = GetLocale()
            local function LanguageUnavailable(v)
                if v == "auto" or v == "enUS" or clientLocale == "enUS" or clientLocale == "enGB" then return false end
                if v == clientLocale or LANG_PAIR[clientLocale] == v then return false end
                return "Needs the game client set to English or to this language."
            end

            langCfg = { type="dropdown", text="EUI Options Language", undoReload=true,
                tooltip="Untranslated text falls back to English.",
                values=langValues, order=langOrder, disabledValues=LanguageUnavailable,
                getValue=function() return (EllesmereUIDB and EllesmereUIDB.displayLocale) or "auto" end,
                setValue=function(v)
                    if v == "auto" then v = nil end
                    if EllesmereUIDB then EllesmereUIDB.displayLocale = v end
                    LanguageReload()
                end }
        end

        -- Row 2: UI Scale | EUI Options Language (Relaxed Animations is on
        -- Appearance > Motion)
        _, h = W:DualRow(parent, y,
            { type="slider", text="UI Scale", noUndo=true,
              min=0.40, max=1.00, step=0.01,
              tooltip="0.53 and 0.71 snap to the pixel-perfect 0.5333 (1440p) and 0.7111 (1080p).",
              tooltipOnControl=true,
              getValue=function()
                if EllesmereUI._uiScaleDragVal then
                    return EllesmereUI._uiScaleDragVal
                end
                return EllesmereUIDB and EllesmereUIDB.ppUIScale or EllesmereUI.PP.PixelBestSize()
              end,
              setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                -- Snap 0.53 to exact pixel-perfect 0.5333... (768/1440)
                if math.abs(v - 0.53) < 0.005 then v = 0.5333333333 end
                -- Snap 0.71 to exact pixel-perfect 0.7111... (768/1080)
                if math.abs(v - 0.71) < 0.005 then v = 0.7111111111 end
                EllesmereUI._uiScaleDragVal = v
                EllesmereUIDB.ppUIScaleAuto = false
                local mf = EllesmereUI._mainFrame
                local panelScaleBefore
                if mf then panelScaleBefore = mf:GetEffectiveScale() end
                EllesmereUI.PP.SetUIScale(v)
                if mf and panelScaleBefore then
                    local newEff = UIParent:GetEffectiveScale()
                    if newEff > 0 then mf:SetScale(panelScaleBefore / newEff) end
                end
                if not EllesmereUI._uiScaleCleanup then
                    EllesmereUI._uiScaleCleanup = true
                    C_Timer.After(0, function()
                        if not EllesmereUI._sliderDragging then
                            EllesmereUI._uiScaleDragVal = nil
                            EllesmereUI:ShowConfirmPopup({
                                title = "UI Scale Changed",
                                message = "Blizzard's Edit Mode snapping may not work correctly until you reload your UI.",
                                confirmText = "Reload Now",
                                cancelText = "Later",
                                reload    = true,
                            })
                        end
                        EllesmereUI._uiScaleCleanup = false
                    end)
                end
              end },
            langCfg
        );  y = y - h

        -- Row 3: EUI Buttons (merged button toggles) | Disable Sync Icons (+ cog)
        -- "EUI Buttons" merges the Pause Menu, Unlock Mode Menu, Reload UI Menu and Minimap
        -- toggles into one checkbox-dropdown over the SAME backend variables: front-end grouping only, settings/defaults unchanged.
        local euiBtnItems = {
            { key = "pause",   label = "Hide Pause Menu Button" },
            { key = "unlock",  label = "Hide Unlock Mode Menu Button" },
            { key = "reload",  label = "Hide Reload UI Menu Button" },
            { key = "minimap", label = "Show Minimap Button" },
        }
        local euiBtnRow
        euiBtnRow, h = W:DualRow(parent, y,
            { type="dropdown", text="EUI Buttons",
              values={ ["_placeholder"]="..." }, order={ "_placeholder" },
              getValue=function() return "_placeholder" end,
              setValue=function() end },
            { type="toggle", text="Disable Sync Icons",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.hideSyncIcons or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.hideSyncIcons = v
                  if EllesmereUI._refreshAllSyncIcons then EllesmereUI._refreshAllSyncIcons() end
              end }
        );  y = y - h
        -- EUI Buttons checkbox-dropdown (left region)
        if not EllesmereUI._prebuilding then
            local rgn = euiBtnRow._leftRegion
            if rgn._control then rgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                euiBtnItems,
                function(k)
                    if k == "pause" then
                        return EllesmereUIDB and EllesmereUIDB.hideGameMenuButton or false
                    elseif k == "unlock" then
                        return not EllesmereUIDB or EllesmereUIDB.hideUnlockMenuButton ~= false
                    elseif k == "reload" then
                        return not EllesmereUIDB or EllesmereUIDB.hideReloadMenuButton ~= false
                    elseif k == "minimap" then
                        return not (EllesmereUIDB and EllesmereUIDB.showMinimapButton == false)
                    end
                    return false
                end,
                function(k, v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    if k == "pause" then
                        EllesmereUIDB.hideGameMenuButton = v
                    elseif k == "unlock" then
                        EllesmereUIDB.hideUnlockMenuButton = v
                    elseif k == "reload" then
                        EllesmereUIDB.hideReloadMenuButton = v
                    elseif k == "minimap" then
                        EllesmereUIDB.showMinimapButton = v
                        if v then EllesmereUI.ShowMinimapButton() else EllesmereUI.HideMinimapButton() end
                    end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
        -- Cog with "Only Hide Fully Synced" toggle on Disable Sync Icons (right region)
        do
            local rgn = euiBtnRow._rightRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Sync Icon Options",
                rows = {
                    { type="toggle", label="Only Hide Fully Synced",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.hideSyncIconsOnlyFull or false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.hideSyncIconsOnlyFull = v
                          if EllesmereUI._refreshAllSyncIcons then EllesmereUI._refreshAllSyncIcons() end
                      end },
                },
            })
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        _, h = W:SectionHeader(parent, "UNLOCK MODE & CLICK TO EDIT ANYTHING", y);  y = y - h
        local pointAnchorRow
        pointAnchorRow, h = W:DualRow(parent, y,
            { type="toggle", text="Point Anchoring",
              tooltip="Choose exact anchor points in Unlock Mode. Saved point anchors are kept while off.",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.unlockPointHandles == true end,
              setValue=function(v)
                  EllesmereUI.SetPointAnchorHandles(v)
                  EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Overlap Cycling",
              tooltip="Scroll with the modifier to cycle overlapping frames.",
              values=EllesmereUI.UNLOCK_OVERLAP_LABELS,
              order={ "disabled", "scroll", "shiftscroll", "controlscroll", "altscroll" },
              getValue=function() return EllesmereUI.GetUnlockOverlapMethod() end,
              setValue=function(v)
                  EllesmereUIDB = EllesmereUIDB or {}
                  EllesmereUIDB.unlockOverlapMethod = v
                  if EllesmereUI.RefreshUnlockOverlapMethod then EllesmereUI.RefreshUnlockOverlapMethod() end
              end }); y = y - h
        if not EllesmereUI._prebuilding then
            EllesmereUI.BuildInlineSwatches(pointAnchorRow._leftRegion, {
                { tooltip="Connector Lines Color", hasAlpha=true,
                  getValue=function() return EllesmereUI.GetPointAnchorColor("line") end,
                  setValue=function(r,g,b,a) EllesmereUI.SetPointAnchorColor("line",r,g,b,a) end },
                { tooltip="Border Color", hasAlpha=true,
                  getValue=function() return EllesmereUI.GetPointAnchorColor("border") end,
                  setValue=function(r,g,b,a) EllesmereUI.SetPointAnchorColor("border",r,g,b,a) end },
                { tooltip="Point Color", hasAlpha=true,
                  getValue=function() return EllesmereUI.GetPointAnchorColor("point") end,
                  setValue=function(r,g,b,a) EllesmereUI.SetPointAnchorColor("point",r,g,b,a) end },
            }, {
                disabled=function() return not (EllesmereUIDB and EllesmereUIDB.unlockPointHandles == true) end,
                disabledTooltip="Point Anchoring",
            })
        end
        -- The two mode keys (BindModeKey): each shows the key the game has
        -- bound to its command now. A standalone declares no such commands
        -- (its Bindings.xml is its module's), so it has no row.
        local modeKeyRow
        if not IS_STANDALONE then
            modeKeyRow, h = W:DualRow(parent, y,
                { type="label", text="Unlock Mode Keybind" },
                { type="label", text="Click to Edit Anything Keybind" }); y = y - h
        end
        if modeKeyRow and not EllesmereUI._prebuilding then
            local function ModeKeyButton(rgn, action)
                local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
                    w = 140, h = 30, font = 13,
                    get = function() return (GetBindingKey(action)) end,
                    set = function(v)
                        BindModeKey(action, v)
                        -- A key taken from the other mode's command: both labels.
                        EllesmereUI:RefreshPage()
                    end,
                    canArm = function() return not InCombatLockdown() end,
                })
                PP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -20, 0)
                EllesmereUI.RegisterWidgetRefresh(refresh)
            end
            ModeKeyButton(modeKeyRow._leftRegion, "EUI_TOGGLE_UNLOCKMODE")
            ModeKeyButton(modeKeyRow._rightRegion, "EUI_TOGGLE_CLICKTOEDIT")
        end
        _, h = W:Spacer(parent, y, 20); y = y - h

        _, h = W:SectionHeader(parent, "COMBAT", y);  y = y - h

        _, h = W:DualRow(parent, y,
            { type="slider", text="Max Camera Distance",
              min=1, max=2.6, step=0.1,
              getValue=function() return GetCVarNum("cameraDistanceMaxZoomFactor") end,
              setValue=function(v)
                v = floor(v * 10 + 0.5) / 10
                SetCVarSafe("cameraDistanceMaxZoomFactor", v)
              end },
            { type="toggle", text="Increase Game Image Quality",
              tooltip="Sharpens the image, most useful at low render scales.",
              getValue=function() return GetCVarBool("ResampleAlwaysSharpen") end,
              setValue=function(v)
                SetGfxCVar("ResampleAlwaysSharpen", v and "1" or "0")
              end });  y = y - h

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Cast Actions on Key Down",
              getValue=function() return GetCVarBool("ActionButtonUseKeyDown") end,
              setValue=function(v)
                SetCVarSafe("ActionButtonUseKeyDown", v and "1" or "0")
                if _G._EAB_ApplyKeyDown then _G._EAB_ApplyKeyDown() end
              end },
            { type="slider", text="Lag Tolerance",
              tooltip="Spell queue window. Use at least 200 + your ping; if unsure, leave it at 400.",
              min=0, max=400, step=1,
              getValue=function() return GetCVarNum("SpellQueueWindow") end,
              setValue=function(v)
                SetCVarSafe("SpellQueueWindow", v)
              end });  y = y - h

        -- Combat Text (checkbox dropdown + size cog) | Combat Text Font. The
        -- dropdown is a view over the floating combat text CVars the client
        -- has; each extra only applies while the item it refines is on (the
        -- damage extras under Damage, Absorb Shields under Healing, Others'
        -- Target Effects under Target Effects).
        local function DmgOff() return not GetCVarBool("floatingCombatTextCombatDamage_v2") end
        local function HealOff() return not GetCVarBool("floatingCombatTextCombatHealing_v2") end
        local function FxOff() return not GetCVarBool("floatingCombatTextSpellMechanics_v2") end
        local dmgTip = EllesmereUI.DisabledTooltip("Damage")
        local healTip = EllesmereUI.DisabledTooltip("Healing")
        local fxTip = EllesmereUI.DisabledTooltip("Target Effects")
        local COMBAT_TEXT = {}
        for _, item in ipairs({
            { key="floatingCombatTextCombatDamage_v2",            label="Damage" },
            { key="floatingCombatTextCombatLogPeriodicSpells_v2", label="Periodic Damage",
              lockedFn=DmgOff, lockedTooltip=dmgTip, excludeFromSummaryFn=DmgOff },
            { key="floatingCombatTextPetMeleeDamage_v2",          label="Pet Melee Damage",
              lockedFn=DmgOff, lockedTooltip=dmgTip, excludeFromSummaryFn=DmgOff },
            { key="floatingCombatTextPetSpellDamage_v2",          label="Pet Spell Damage",
              lockedFn=DmgOff, lockedTooltip=dmgTip, excludeFromSummaryFn=DmgOff },
            { key="floatingCombatTextCombatHealing_v2",           label="Healing" },
            { key="floatingCombatTextCombatHealingAbsorbTarget_v2", label="Absorb Shields",
              lockedFn=HealOff, lockedTooltip=healTip, excludeFromSummaryFn=HealOff },
            { key="floatingCombatTextSpellMechanics_v2",          label="Target Effects" },
            { key="floatingCombatTextSpellMechanicsOther_v2",     label="Others' Target Effects",
              lockedFn=FxOff, lockedTooltip=fxTip, excludeFromSummaryFn=FxOff },
        }) do
            if C_CVar.GetCVarInfo(item.key) then COMBAT_TEXT[#COMBAT_TEXT + 1] = item end
        end
        local combatTextRow
        combatTextRow, h = W:DualRow(parent, y,
            { type="label", text="Combat Text" },
            EllesmereUI._CombatTextFontCfg());  y = y - h
        do
            local rgn = combatTextRow._leftRegion
            if not EllesmereUI._prebuilding then
                local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 210, rgn:GetFrameLevel() + 2, COMBAT_TEXT,
                    function(key) return GetCVarBool(key) end,
                    function(key, v) SetCVarSafe(key, v and "1" or "0") end, nil, nil, nil, nil, nil, { undo = true })
                PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = cbDD
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Combat Text Size",
                rows = {
                    { type="slider", label="Size", min=0.5, max=2.5, step=0.1,
                      get=function() return GetCVarNum("WorldTextScale_v2") end,
                      set=function(v)
                          v = floor(v * 10 + 0.5) / 10
                          SetCVarSafe("WorldTextScale_v2", v)
                      end },
                },
            })
        end

        -- Swiftmend Brightness Fix (Druid only): the right slot beside Round
        -- Timer Seconds Down, blank for every other class.
        local swiftmendCfg = EllesmereUI.BlankRowCfg()
        local _, playerClass = UnitClass("player")
        if playerClass == "DRUID" then
            swiftmendCfg = { type="toggle", text="Prevent Swiftmend Icon Dim",
                tooltip="Stops Swiftmend dimming based on Efflorescence.",
                getValue=function()
                    return not EllesmereUIDB or EllesmereUIDB.brightenSwiftmend ~= false
                end,
                setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.brightenSwiftmend = v
                    -- The action bar scan hooks on and restores tints on off.
                    if _G._EAB_ScanSwiftmend then _G._EAB_ScanSwiftmend() end
                    if v then
                        if _G._ECDM_ScanSwiftmend then _G._ECDM_ScanSwiftmend() end
                    end
                end }
        end

        -- Row 4: Round Timer Seconds Down | Prevent Swiftmend Icon Dim. Every
        -- timer keeps the formatter it was given (AuraKit reads the setting
        -- once), so a change waits for a reload.
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Round Timer Seconds Down", undoReload=true,
              tooltip="Timers read 0 in their last second, like Blizzard's buffs.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.timerSecondsDown == true or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.timerSecondsDown = v or nil
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Changing how timers round requires a UI reload.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end },
            swiftmendCfg
        ); y = y - h

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -- The options search box: results picked often rank higher.
        _, h = W:SectionHeader(parent, "SEARCH", y);  y = y - h
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Remember Picks",
              getValue=function() return EllesmereUI.SearchPicksOn() end,
              setValue=function(v)
                  EllesmereUI.SetSearchPicksOn(v)
                  EllesmereUI:RefreshPage()
              end },
            { type="labeledButton", text="Pick History", buttonText="Clear", width=90,
              disabled=function() return not EllesmereUI.SearchPicksOn() end,
              disabledTooltip="Remember Picks",
              onClick=function()
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Clear Pick History",
                      message     = "Forget every search result you have picked? Search ranking goes back to the default order.",
                      confirmText = "Clear",
                      cancelText  = "Cancel",
                      onConfirm   = function() EllesmereUI.ClearSearchPicks() end,
                  })
              end });  y = y - h
        -- Keyboard Shortcuts: one checkbox dropdown, each shortcut on its own
        -- (EUI_Options_Shortcuts.lua; owner 2026-12-01). No undo step.
        local shortcutRow
        shortcutRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Keyboard Shortcuts",
              values={ ["_placeholder"]="..." }, order={ "_placeholder" },
              getValue=function() return "_placeholder" end,
              setValue=function() end },
            EllesmereUI.BlankRowCfg());  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = shortcutRow._leftRegion
            if rgn._control then rgn._control:Hide() end
            local SHORTCUTS = {
                { key = "search", label = "Ctrl F (Search)" },
                { key = "undo",   label = "Ctrl Z (Undo)" },
            }
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, SHORTCUTS,
                function(k) return EllesmereUI.OptionsShortcutOn(k) end,
                function(k, v) EllesmereUI.SetOptionsShortcut(k, v and true or false) end,
                nil, nil, nil, nil, nil, { undo = false })
            cbDD._ttText = "While the options window is open (not while typing in a box). A checked shortcut then does not reach the game."
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -- Automatic Backups (the list lives on the Profiles page)
        local function BackupsOff() return not EllesmereUI.ProfileBackup_Enabled() end
        local function AllProfilesOn() return EllesmereUIDB and EllesmereUIDB.profileBackupsAllProfiles == true end
        _, h = W:SectionHeader(parent, "BACKUPS", y);  y = y - h
        local backupsRow
        backupsRow, h = W:DualRow(parent, y,
            { type="toggle", text="Enable Automatic Backups",
              tooltip="Saves a backup of your settings automatically:\n- after an addon update: your account settings and active profile\n- before a reset, an import, a profile delete or a sync: what it changes",
              tooltipOpts={ justify="LEFT" },
              getValue=function() return EllesmereUI.ProfileBackup_Enabled() end,
              setValue=function(v)
                  if not EllesmereUIDB then return end
                  EllesmereUIDB.profileBackupsEnabled = v and true or nil
                  -- Daily Backup at Login and Backups to Keep grey out while off
                  EllesmereUI:RefreshPage(true)
              end },
            { type="toggle", text="Include All Profiles",
              tooltip=function()
                  return EllesmereUI.Lf("Change if the backup should include every profile or only the active one. Also applies to Back up now.\n- On: every profile, with no size limit. Only the %1$d newest backups are kept, since these get large.\n- Off: only the active profile. A backup larger than 1 MB of saved data is skipped.", EllesmereUI.PROFILE_BACKUPS_MAX_ALL)
              end,
              tooltipOpts={ justify="LEFT" },
              getValue=AllProfilesOn,
              setValue=function(v)
                  if not EllesmereUIDB then return end
                  EllesmereUIDB.profileBackupsAllProfiles = v and true or nil
                  EllesmereUI:RefreshPage(true)
              end });  y = y - h
        -- Over the 1 MB limit (Profiles page > Backups shows the same):
        -- a red "(paused)" after Enable Automatic Backups, its reason on hover.
        -- Reads the size measured last this session (a backup or the Backups
        -- page), never measures: this is the first page the panel opens on.
        if not EllesmereUI._prebuilding and not BackupsOff() then
            local _, tooLarge = EllesmereUI.ProfileBackup_LastSize()
            local lbl = backupsRow and backupsRow._leftRegion and backupsRow._leftRegion._label
            if tooLarge and lbl then
                local pausedFs = EllesmereUI.MakeFont(backupsRow._leftRegion, 12, nil, 0.9, 0.3, 0.3, 1)
                pausedFs:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
                pausedFs:SetText(EllesmereUI.L("(paused)"))
                local hit = CreateFrame("Frame", nil, backupsRow._leftRegion)
                hit:SetPoint("TOPLEFT", pausedFs, "TOPLEFT", -3, 4)
                hit:SetPoint("BOTTOMRIGHT", pausedFs, "BOTTOMRIGHT", 3, -4)
                hit:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(pausedFs, EllesmereUI.L("Too large to back up. Turn on Include All Profiles to back up anyway."))
                end)
                hit:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            end
        end
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Daily Backup at Login",
              tooltip="At the first login of a day, back up the whole account if anything changed since the last update or daily backup.",
              disabled=BackupsOff, disabledTooltip="Enable Automatic Backups",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.profileBackupsDaily == true end,
              setValue=function(v)
                  if not EllesmereUIDB then return end
                  EllesmereUIDB.profileBackupsDaily = v and true or nil
                  if not v then EllesmereUIDB.profileBackupsDailyDay = nil end
              end },
            -- Range fixed at build: Include All Profiles rebuilds the page.
            { type="slider", text="Backups to Keep",
              min=1, max=AllProfilesOn() and EllesmereUI.PROFILE_BACKUPS_MAX_ALL or EllesmereUI.PROFILE_BACKUPS_MAX, step=1,
              tooltip=function()
                  return EllesmereUI.Lf("How many backups are kept, oldest removed first. Favorites are kept on top of this. At most %1$d while Include All Profiles is on. A lower value removes the oldest at the next backup.", EllesmereUI.PROFILE_BACKUPS_MAX_ALL)
              end,
              disabled=BackupsOff, disabledTooltip="Enable Automatic Backups",
              getValue=function() return EllesmereUI.ProfileBackup_Keep() end,
              setValue=function(v)
                  if not EllesmereUIDB then return end
                  v = floor(v + 0.5)
                  EllesmereUIDB.profileBackupsKeep = (v ~= EllesmereUI.PROFILE_BACKUPS_MAX) and v or nil
              end });  y = y - h

        -- Hint line: where the list lives, with a link that opens the
        -- Profiles page and flashes its Backups card once.
        do
            local BPP = EllesmereUI.PanelPP
            local HINT_H = 24
            local hint = CreateFrame("Frame", nil, parent)
            BPP.Size(hint, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, HINT_H)
            BPP.Point(hint, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y - 6)
            local hintFs = EllesmereUI.MakeFont(hint, 11, nil, 1, 1, 1, 0.45)
            BPP.Point(hintFs, "LEFT", hint, "LEFT", 0, 0)
            hintFs:SetText(EllesmereUI.L("Your backups are listed on Profiles & Presets."))
            local link = EllesmereUI.BuildAccentLink(hint, "Go to Backups", function()
                EllesmereUI:NavigateToElementSettings("_EUIProfiles", "Profiles")
                -- After the page is shown, as the deep links' highlight does.
                C_Timer.After(0.05, function()
                    if EllesmereUI._ProfilesFlashBackups then EllesmereUI._ProfilesFlashBackups() end
                end)
            end, { size = 11 })
            if link then BPP.Point(link, "LEFT", hintFs, "RIGHT", 6, 0) end
            y = y - HINT_H - 6
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -------------------------------------------------------------------
        --  DEVELOPER -- both toggles are duplicated in Quality of Life
        --  (Suppress Lua Errors) and Blizzard Skins+ (Spell ID on Tooltip):
        --  hidden here when BOTH modules are loaded, shown if either is missing so the settings stay reachable.
        -------------------------------------------------------------------
        local _devDupesAvailable = C_AddOns and C_AddOns.IsAddOnLoaded
            and C_AddOns.IsAddOnLoaded("EllesmereUIQoL")
            and C_AddOns.IsAddOnLoaded("EllesmereUIBlizzardSkin")
        if not _devDupesAvailable then
            _, h = W:SectionHeader(parent, "DEVELOPER", y);  y = y - h

            _, h = W:DualRow(parent, y,
                { type="toggle", text="Suppress Lua Errors",
                  getValue=function()
                    return not (EllesmereUIDB and EllesmereUIDB.suppressErrors == false)
                  end,
                  setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.suppressErrors = v
                    SetCVarSafe("scriptErrors", v and "0" or "1")
                  end },
                { type="toggle", text="Spell ID on Tooltip",
                  getValue=function()
                    return EllesmereUI.SpellIDOn()
                  end,
                  setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.showSpellID = v
                    -- Engine-side combat aura-ID CVar rides this setting.
                    if EllesmereUI.SyncAuraSpellIDCVar then EllesmereUI.SyncAuraSpellIDCVar() end
                  end });  y = y - h

            _, h = W:Spacer(parent, y, 20);  y = y - h
        end

        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Re-read live CVars on panel open: widgets call their getter on each build, so a rebuild picks up external changes (addons, /console).
    ---------------------------------------------------------------------------
    EllesmereUI:RegisterOnShow(function()
        if EllesmereUI:GetActiveModule() == GLOBAL_KEY then
            EllesmereUI:RefreshPage()
        end
    end)

    ---------------------------------------------------------------------------
    --  Enabled Addons page
    ---------------------------------------------------------------------------

    -- The profiles root (EUI_Profiles_Options.lua) sits on the scroll frame
    -- itself, beside the pages: when another page shows it is hidden and
    -- leaves the scroll frame, and nil marks it as needing a build before it
    -- shows again. The frame stays its builder's (options page pool): the
    -- next build parents it to the scroll frame again and dresses it again.
    local function CleanupProfilesRoot()
        local root = EllesmereUI._profilesRoot
        if root then
            root:Hide()
            root:SetParent(nil)
            EllesmereUI._profilesRoot = nil
        end
    end

    -- A profiles root build outside a page pass (a cached page shown again):
    -- the refreshers its previous build registered leave the live list first.
    local function RenderProfilesRoot()
        EllesmereUI._BeginRootRender("profilesRoot")
        _G._EUI_BuildProfilesPage(PAGE_PROFILES, nil, -6)
        EllesmereUI._EndRootRender("profilesRoot")
    end

    -- Profiles and Patch Notes are their own sidebar pages (registered below), and Style, Glows, Fonts, Numbers, Colors and the Textures cards are on Appearance tabs, so Global Settings owns General, plus Gamepad while a module it configures is loaded, then Reset Settings and Uninstall, and EUI Legends last (suite builds only, as Patch Notes).
    local globalPages = { PAGE_GENERAL }
    if EllesmereUI.ModuleNS("EllesmereUIActionBars") or EllesmereUI.ModuleNS("EllesmereUIUnitFrames")
       or EllesmereUI.ModuleNS("EllesmereUIResourceBars") then
        globalPages[#globalPages + 1] = PAGE_GAMEPAD
    end
    globalPages[#globalPages + 1] = PAGE_RESET
    globalPages[#globalPages + 1] = PAGE_UNINSTALL
    if not IS_STANDALONE then
        globalPages[#globalPages + 1] = PAGE_LEGENDS
    end

    EllesmereUI:RegisterModule(GLOBAL_KEY, {
        title       = "Global Settings",
        description = "General options for all EllesmereUI addons.",
        pages       = globalPages,
        -- EUI Legends, Reset Settings and Uninstall hold no settings: the inline
        -- search box shows disabled there, and the search prebuild builds neither
        -- of the last two (only their buttons, no rows).
        noSearchPages = { [PAGE_LEGENDS] = true, [PAGE_RESET] = true, [PAGE_UNINSTALL] = true },
        buildPage   = function(pageName, parent, yOffset)
            -- CleanupProfilesRoot hides/nils the LIVE _profilesRoot, not anything scoped to this pageName. An off-screen search pre-build
            -- cycles pageName through this module's pages regardless of what the player has open, so it would yank their real Profiles
            -- page away. This module's config.pages never includes PAGE_PROFILES anyway.
            if EllesmereUI._prebuilding then
                if pageName == PAGE_GENERAL then
                    return BuildGeneralPage(pageName, parent, yOffset)
                elseif pageName == PAGE_GAMEPAD then
                    return _G._EUI_BuildGamepadPage and _G._EUI_BuildGamepadPage(pageName, parent, yOffset)
                elseif pageName == PAGE_WHATSNEW then
                    return EllesmereUI._BuildWhatsNewPage(pageName, parent, yOffset)
                elseif pageName == PAGE_LEGENDS then
                    return EllesmereUI._BuildLegendsPage(pageName, parent, yOffset)
                end
                return
            end
            -- Clean up profiles root when switching to a non-Profiles tab
            if pageName ~= PAGE_PROFILES then
                CleanupProfilesRoot()
            end
            if pageName == PAGE_GENERAL then
                return BuildGeneralPage(pageName, parent, yOffset)
            elseif pageName == PAGE_GAMEPAD then
                return _G._EUI_BuildGamepadPage and _G._EUI_BuildGamepadPage(pageName, parent, yOffset)
            elseif pageName == PAGE_PROFILES then
                return _G._EUI_BuildProfilesPage(pageName, parent, yOffset)
            elseif pageName == PAGE_WHATSNEW then
                return EllesmereUI._BuildWhatsNewPage(pageName, parent, yOffset)
            elseif pageName == PAGE_RESET then
                return _G._EUI_BuildResetSettingsPage(pageName, parent, yOffset)
            elseif pageName == PAGE_UNINSTALL then
                return _G._EUI_BuildUninstallPage(pageName, parent, yOffset)
            elseif pageName == PAGE_LEGENDS then
                return EllesmereUI._BuildLegendsPage(pageName, parent, yOffset)
            end
        end,
        onPageCacheRestore = function(pageName)
            if pageName ~= PAGE_PROFILES then
                CleanupProfilesRoot()
            elseif pageName == PAGE_PROFILES and not EllesmereUI._profilesRoot then
                C_Timer.After(0, function()
                    if EllesmereUI:GetActiveModule() == GLOBAL_KEY
                       and EllesmereUI:GetActivePage() == pageName then
                        RenderProfilesRoot()
                    end
                end)
            end
        end,
        -- The Reset Settings tab: these settings sit on the account.
        resetScope  = "account",
        onReset     = function()
            -- Reset CVars to EUI preferred defaults (ignoring current state)
            for _, entry in ipairs(EUI_DEFAULTS) do
                SetCVarSafe(entry[1], entry[2])
            end
            -- Reset style/theme settings (accent color, custom theme, class-colored);
            -- Appearance's reset, whose Colors tab mirrors the row, clears them too
            EllesmereUI.ResetTheme()
            -- (Custom colors, fonts, Number Format and Relaxed Animations reset
            -- with Appearance, EUI_Appearance_Options.lua.)
            -- Remember Picks off again, its pick history gone with it
            EllesmereUI.SetSearchPicksOn(false)
            -- Options keyboard shortcuts off again
            if EllesmereUIDB then
                EllesmereUIDB.optionsShortcuts = nil
                EllesmereUIDB.optionsShortcutSearch = nil
                EllesmereUIDB.optionsShortcutUndo = nil
            end
            EllesmereUI._ApplyOptionsShortcuts()
            -- Backups section to defaults (off); the backup list stays
            if EllesmereUIDB then
                EllesmereUIDB.profileBackupsEnabled = nil
                EllesmereUIDB.profileBackupsKeep = nil
                EllesmereUIDB.profileBackupsDaily = nil
                EllesmereUIDB.profileBackupsDailyDay = nil
                EllesmereUIDB.profileBackupsAllProfiles = nil
            end
            -- Reset panel scale to 100%
            EllesmereUI:SetPanelScale(1.0)
            -- Reset right-click targeting to default (disabled = off)
            if EllesmereUIDB then
                EllesmereUIDB.disableRightClickTarget = false
                EllesmereUIDB.disableRightClickTargetAllyCombat = false
                -- FPS + Secondary Stats are per-profile now; turn them off for the active profile (QoLExtrasSet) so the visible widgets actually clear.
                if EllesmereUI.QoLExtrasSet then
                    EllesmereUI.QoLExtrasSet("showFPS", false)
                    EllesmereUI.QoLExtrasSet("showSecondaryStats", false)
                end
                EllesmereUIDB.guildChatPrivacy = false
                EllesmereUIDB.repairWarning = nil
                if EllesmereUI.QoLExtrasSet then EllesmereUI.QoLExtrasSet("repairWarning", nil) end
                -- Reset UI scale so next reload re-snapshots from Blizzard default
                EllesmereUIDB.ppUIScale = nil
                EllesmereUIDB.ppUIScaleAuto = nil
                -- Developer settings defaults (Spell ID on Tooltip: unset = on)
                EllesmereUIDB.showSpellID = nil
                if EllesmereUI.SyncAuraSpellIDCVar then EllesmereUI.SyncAuraSpellIDCVar() end
                EllesmereUIDB.suppressErrors = true
                EllesmereUIDB.timerSecondsDown = nil
                -- Crosshair: the root is the inherited global default, reset here (per-profile overrides clear with the profile's own reset).
                -- Root off = profiles without an override inherit "None".
                EllesmereUIDB.crosshairSize = "None"
                if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                -- Reset unlock mode layout data
                EllesmereUIDB.unlockAnchors = nil
                EllesmereUIDB.unlockWidthMatch = nil
                EllesmereUIDB.unlockHeightMatch = nil
                EllesmereUIDB.unlockWidthMatchExtra = nil
                EllesmereUIDB.unlockHeightMatchExtra = nil
                EllesmereUIDB.unlockPointHandles = nil
                EllesmereUIDB.unlockPointColors = nil
                -- QoL Features are NOT reset here; they have their own module reset
            end
            if EllesmereUI._applyRightClickTarget then
                EllesmereUI._applyRightClickTarget()
            end
            EllesmereUI._applyHideBlizzardPartyFrame()
            -- One call for both: the FPS readout may be drawn by the Secondary
            -- Stats block, so the two owners have to re-evaluate together.
            if EllesmereUI._applyFPSDisplay then
                EllesmereUI._applyFPSDisplay()
            elseif EllesmereUI._applySecondaryStats then
                EllesmereUI._applySecondaryStats()
            end
            if EllesmereUI._applyCrosshair then
                EllesmereUI._applyCrosshair()
            end
            if EllesmereUI._applyGuildChatPrivacy then
                EllesmereUI._applyGuildChatPrivacy()
            end
            -- Apply suppress errors default (on); Debug Mode keeps the error window on.
            if not EllesmereUI.DebugModeActive() then SetCVarSafe("scriptErrors", "0") end
            EllesmereUI:SelectPage(PAGE_GENERAL)
        end,
    })

    -- Profiles & Presets: its own sidebar module, reusing the profiles page builder; the profiles-root lifecycle rides the shared
    -- CleanupProfilesRoot hooks below (keyed to PROFILES_KEY). Second tab: the Overrides management list (built by EUI_SpecOverrides_ListPage.lua).
    --
    -- ONE tab, TWO pages: "Spec Overrides" and "Conditional Overrides" stay completely separate page builders with their own stores, prune
    -- passes and row logic. The tab strip shows one "Overrides" entry and a centered segmented toggle picks the builder (the same control
    -- Raid Frames uses for Simple Setup / Custom Buff Display). The mode is runtime-only, defaulting to the spec list.
    local PAGE_OVERRIDES = "Overrides"

    -- Builds the centered mode toggle, returning the vertical space used. Plain local closure on purpose: no widget row, no capture config, no saved state.
    -- The shared segmented control draws it, so it looks like every other segment switch.
    local function BuildOverridesModeToggle(parent, y)
        -- Wider than the Raid Frames pair (162): "Conditional Overrides" is a longer label than "Custom Buff Display" and must not clip.
        local BTN_W, BTN_H = 180, 31
        local seg = EllesmereUI.BuildSegmentedControl({
            parent     = parent,
            keys       = { "spec", "cond" },
            labels     = { spec = "Spec Overrides", cond = "Conditional Overrides" },
            width      = BTN_W * 2,
            square     = true,
            height     = BTN_H,
            undo       = false,
            getChecked = function(key) return (EllesmereUI._overridesTabMode or "spec") == key end,
            onToggle   = function(key)
                if (EllesmereUI._overridesTabMode or "spec") == key then return end
                EllesmereUI._overridesTabMode = key
                -- Forced: the two builders render entirely different rows.
                EllesmereUI:RefreshPage(true)
            end,
        })
        seg:SetPoint("TOP", parent, "TOP", 0, y - 14)
        seg:SetFrameLevel(parent:GetFrameLevel() + 1)
        -- 14 above + 15 below the buttons.
        return BTN_H + 29
    end

    -- FULL EXPORT tab: a warning and one button, with its own exporter (EllesmereUI.ExportFullAccountData) sharing NO code path with the
    -- Profiles tab's export flow, so nothing here changes a normal profile string.
    local PAGE_FULLEXPORT = "Full Export"

    local function BuildFullExportPage(parent, yOffset)
        local PAD = EllesmereUI.CONTENT_PAD or 40
        local y = yOffset - 10
        local width = parent:GetWidth() - PAD * 2

        -- Warning card (red-bordered, full width).
        local warn = CreateFrame("Frame", nil, parent)
        warn:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
        warn:SetWidth(width)
        warn:SetFrameLevel(parent:GetFrameLevel() + 2)
        local wbg = EllesmereUI.SolidTex(warn, "BACKGROUND", 0.10, 0.04, 0.04, 0.55)
        wbg:SetAllPoints()
        EllesmereUI.MakeRoundedBorder(warn, 0.8, 0.2, 0.2, 0.55, wbg)
        local wtext = EllesmereUI.MakeFont(warn, 13, nil, 1, 0.55, 0.55, 1)
        wtext:SetPoint("TOPLEFT", warn, "TOPLEFT", 16, -14)
        wtext:SetWidth(width - 32)
        wtext:SetJustifyH("LEFT")
        wtext:SetSpacing(3)
        wtext:SetText(EllesmereUI.L("This export includes cross profile settings that will overwrite the importing user's settings including Quality of Life, Hovercast and more that should typically not be shared with standard profiles. THIS IS NOT RECOMMENDED for public sharing of profiles."))
        warn:SetHeight((wtext:GetStringHeight() or 40) + 28)
        y = y - warn:GetHeight() - 40

        -- Centered export button.
        local BTN_W, BTN_H = 300, 38
        local btn = CreateFrame("Button", nil, parent)
        btn:SetSize(BTN_W, BTN_H)
        btn:SetPoint("TOP", parent, "TOP", 0, y)
        btn:SetFrameLevel(parent:GetFrameLevel() + 5)
        local DARK_BG = EllesmereUI.DARK_BG
        local bbg = EllesmereUI.SolidTex(btn, "BACKGROUND", DARK_BG.r, DARK_BG.g, DARK_BG.b, 0.92)
        bbg:SetAllPoints()
        local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
        local bbrd = EllesmereUI.MakeRoundedBorder(btn, EG.r, EG.g, EG.b, 0.5, bbg)
        local blbl = EllesmereUI.MakeFont(btn, 13, nil, EG.r, EG.g, EG.b, 1)
        blbl:SetAlpha(0.8)
        blbl:SetPoint("CENTER")
        blbl:SetText(EllesmereUI.L("Export All Data with Profile"))
        btn:SetScript("OnEnter", function()
            blbl:SetAlpha(1)
            if bbrd and bbrd.SetColor then bbrd:SetColor(EG.r, EG.g, EG.b, 0.9) end
        end)
        btn:SetScript("OnLeave", function()
            blbl:SetAlpha(0.8)
            if bbrd and bbrd.SetColor then bbrd:SetColor(EG.r, EG.g, EG.b, 0.5) end
        end)
        btn:SetScript("OnClick", function()
            local str = EllesmereUI.ExportFullAccountData()
            if str then
                EllesmereUI:ShowExportPopup(str)
            else
                EllesmereUI:ShowInfoPopup({
                    title = EllesmereUI.L("Export Failed"),
                    content = EllesmereUI.L("Could not build the export string."),
                })
            end
        end)
        y = y - BTN_H - 20

        return -y + 40
    end

    -- Runs the toggle, then the selected mode's builder. Builders return total content height measured from the ORIGINAL page top (they
    -- accumulate from the startY handed in), so the toggle's space is already included.
    local function BuildOverridesPage(parent, yOffset)
        local y = yOffset - BuildOverridesModeToggle(parent, yOffset)
        if (EllesmereUI._overridesTabMode or "spec") == "cond" then
            if EllesmereUI.Conditions_BuildListPage then
                return EllesmereUI.Conditions_BuildListPage(parent, y)
            end
        elseif EllesmereUI.SpecOverrides_BuildListPage then
            return EllesmereUI.SpecOverrides_BuildListPage(parent, y)
        end
        return 200
    end
    -- PAGE_PRESETS is a NAVIGATION tab only: the in-game browser is retired, so the tab shows the presets-website popup over the normal Profiles page.
    -- The tab builds the profiles page and flips it to the presets subpage via the pending flag consumed at the end of _G._EUI_BuildProfilesPage.
    EllesmereUI:RegisterModule(PROFILES_KEY, {
        title       = "Profiles & Presets",
        description = "Import, export, and switch EllesmereUI profiles and presets.",
        pages       = { PAGE_PROFILES, PAGE_PRESETS, PAGE_OVERRIDES, PAGE_FULLEXPORT },
        buildPage   = function(pageName, parent, yOffset)
            -- _G._EUI_BuildProfilesPage bypasses `parent` and builds onto the live shared _scrollFrame, and first checks the active profile against the
            -- current spec -- it can call SwitchProfile/RefreshAllAddons and pop a "Reload Required" confirmation. None of that is safe from a
            -- hidden indexing pass, so skip PAGE_PROFILES; it indexes on the player's first visit.
            if EllesmereUI._prebuilding then
                if pageName == PAGE_OVERRIDES then
                    -- Index the spec list only: the conditional builder is not part of the hidden pre-build pass, and the toggle is chrome.
                    if EllesmereUI.SpecOverrides_BuildListPage then
                        return EllesmereUI.SpecOverrides_BuildListPage(parent, yOffset)
                    end
                    return 200
                end
                return
            end
            if pageName == PAGE_OVERRIDES then
                CleanupProfilesRoot()
                return BuildOverridesPage(parent, yOffset)
            end
            if pageName == PAGE_FULLEXPORT then
                CleanupProfilesRoot()
                return BuildFullExportPage(parent, yOffset)
            end
            if pageName == PAGE_PRESETS then
                -- The in-game presets browser is retired: the tab opens the
                -- website popup (copyable link) over the normal Profiles page.
                if EllesmereUI.VideoGuides then EllesmereUI.VideoGuides.Show("presets_website") end
                return _G._EUI_BuildProfilesPage(PAGE_PROFILES, parent, yOffset)
            end
            return _G._EUI_BuildProfilesPage(pageName, parent, yOffset)
        end,
        onPageCacheRestore = function(pageName)
            if pageName == PAGE_FULLEXPORT then
                -- The Profiles page builds onto the SHARED profiles root, which outlives page switches, so a cached Full Export page would show
                -- profiles content layered over it. The page itself is static, so cleanup is enough -- no rebuild.
                CleanupProfilesRoot()
            elseif pageName == PAGE_OVERRIDES then
                CleanupProfilesRoot()
                -- The override list changes while the page is cached; rebuild.
                C_Timer.After(0, function()
                    if EllesmereUI:GetActiveModule() == PROFILES_KEY
                       and EllesmereUI:GetActivePage() == pageName then
                        EllesmereUI:RefreshPage(true)
                    end
                end)
            elseif pageName == PAGE_PRESETS then
                -- Retired browser: the tab shows the website popup over the
                -- normal Profiles view. An active API import session wins --
                -- re-enter it instead of hiding its import page.
                if EllesmereUI.VideoGuides then EllesmereUI.VideoGuides.Show("presets_website") end
                if EllesmereUI._profilesRoot then
                    local s = EllesmereUI._apiImportSession
                    if s and s.state ~= "done" then
                        if EllesmereUI._ProfilesConsumeApiImport then
                            EllesmereUI._ProfilesConsumeApiImport()
                        end
                    elseif EllesmereUI._ProfilesResetToMain then
                        EllesmereUI._ProfilesResetToMain()
                    end
                else
                    C_Timer.After(0, function()
                        if EllesmereUI:GetActiveModule() == PROFILES_KEY
                           and EllesmereUI:GetActivePage() == PAGE_PRESETS then
                            RenderProfilesRoot()
                        end
                    end)
                end
            elseif not EllesmereUI._profilesRoot then
                C_Timer.After(0, function()
                    if EllesmereUI:GetActiveModule() == PROFILES_KEY
                       and EllesmereUI:GetActivePage() == pageName then
                        RenderProfilesRoot()
                    end
                end)
            else
                -- Shared root is alive but the Presets tab may have left its subpage showing; the Profiles tab lands on main. An active API
                -- import session wins -- re-enter instead of hiding its page.
                local s = EllesmereUI._apiImportSession
                if s and s.state ~= "done" then
                    if EllesmereUI._ProfilesConsumeApiImport then
                        EllesmereUI._ProfilesConsumeApiImport()
                    end
                elseif EllesmereUI._ProfilesResetToMain then
                    EllesmereUI._ProfilesResetToMain()
                end
            end
        end,
    })

    -- The Presets tab is a dummy trigger: clicking it opens the website popup
    -- and must NOT become the active page (no tab underline, current page
    -- stays). All tab clicks route through SelectPage, so intercept it here;
    -- the PAGE_PRESETS buildPage/cache-restore branches above remain only as
    -- fallbacks for programmatic selects that bypass this wrapper.
    do
        local origSelectPage = EllesmereUI.SelectPage
        function EllesmereUI:SelectPage(pageName, ...)
            if pageName == PAGE_PRESETS and self.GetActiveModule
               and self:GetActiveModule() == PROFILES_KEY then
                if EllesmereUI.VideoGuides then EllesmereUI.VideoGuides.Show("presets_website") end
                return
            end
            return origSelectPage(self, pageName, ...)
        end
    end

    -- Patch Notes: a sidebar module of its own (the donor and team celebration
    -- page, EUI Legends, is the last Global Settings tab). Suite-only, never
    -- registered in standalone builds.
    if not IS_STANDALONE then
        EllesmereUI:RegisterModule(PATCHNOTES_KEY, {
            title       = "Patch Notes",
            description = EllesmereUI.L("What's new in EllesmereUI."),
            pages       = { PAGE_WHATSNEW },
            _searchPrebuild = false, -- a feed with no settings: the pass indexed nothing here
            buildPage   = function(pageName, parent, yOffset)
                return EllesmereUI._BuildWhatsNewPage(pageName, parent, yOffset)
            end,
        })

        -- Window Scale: the header's panel scale slider, left of the collapse box and
        -- centred on the close X. 5% steps from 75% to 200%: a drag shows its value
        -- live and applies on release, the mouse wheel steps one notch per tick, and
        -- every change glides with the track pinned (SetPanelScale), so the slider
        -- never slides out from under the cursor. Built on the first open.
        local scaleCtl, ScaleCtlRefresh
        local function BuildScaleControl()
            local ca = EllesmereUI._clickArea
            if scaleCtl or not ca then return end
            local MIN = EllesmereUI.PANEL_SCALE_MIN * 100
            local MAX = EllesmereUI.PANEL_SCALE_MAX * 100
            local STEP, TRACK_W, PCT_W = 5, 110, 40
            local ctl = CreateFrame("Frame", nil, ca)
            scaleCtl = ctl
            ctl:SetFrameLevel(ca:GetFrameLevel() + 20)
            ctl:SetHeight(24)
            ctl:SetPoint("RIGHT", ca, "TOPRIGHT", -110, -31)

            local pctFs = EllesmereUI.MakeFont(ctl, 13, nil, 1, 1, 1, 0.9)
            pctFs:SetWidth(PCT_W)
            pctFs:SetJustifyH("RIGHT")
            pctFs:SetPoint("RIGHT", ctl, "RIGHT", 0, 0)
            local function ShowPct(v)
                pctFs:SetText(string.format("%d%%", math.floor(v + 0.5)))
            end
            local function SavedPct()
                return ((EllesmereUIDB and EllesmereUIDB.panelScale) or 1) * 100
            end

            local pending   -- the dragged value, shown until the release applies it
            local track, valBox, refresh
            local function Apply(v)
                ShowPct(v)
                if math.abs(v - SavedPct()) < 0.01 then return end
                EllesmereUI:SetPanelScale(v / 100, track)
            end
            -- Panel chrome, not page content: the refresh the slider registers
            -- leaves the shown page's refresh list again (ScaleCtlRefresh and the
            -- accent callback below repaint it), so the page's first build
            -- registers what its later builds do.
            local pageRefresh = EllesmereUI._widgetRefreshList
            local pageRefreshN = #pageRefresh
            track, valBox, refresh = EllesmereUI.BuildSliderCore(ctl, TRACK_W, 4, 12, PCT_W, 20, 12, 0.5,
                MIN, MAX, STEP,
                function() return pending or SavedPct() end,
                function(v)
                    if EllesmereUI._sliderDragging then
                        pending = v
                        ShowPct(v)
                        return
                    end
                    pending = nil
                    Apply(v)
                end, true)
            for i = #pageRefresh, pageRefreshN + 1, -1 do pageRefresh[i] = nil end
            valBox:Hide()   -- the plain readout replaces the input box
            track:SetPoint("RIGHT", pctFs, "LEFT", -10, 0)

            local label = EllesmereUI.MakeFont(ctl, 13, nil, 1, 1, 1, 0.6)
            label:SetText(EllesmereUI.L("Window Scale"))
            label:SetPoint("RIGHT", track, "LEFT", -16, 0)
            -- The whole control takes the wheel; clicks off the track still reach the
            -- click area below (the window drag).
            ctl:SetWidth(PCT_W + 10 + TRACK_W + 16 + label:GetStringWidth())
            ctl:EnableMouseWheel(true)
            ctl:SetScript("OnMouseWheel", function(_, delta)
                if EllesmereUI._sliderDragging then return end
                if EllesmereUI:StepPanelScale(delta, track) then
                    ShowPct(SavedPct())
                    refresh()
                end
            end)

            ScaleCtlRefresh = function()
                pending = nil
                ShowPct(SavedPct())
                refresh()
            end
            ScaleCtlRefresh()
            -- Shift + mouse wheel elsewhere on the panel steps the scale too: the
            -- readout follows at once and an accent outline round the control (a
            -- padded host, our own frame) lights up and fades, so the change is easy
            -- to trace. Each step restarts the fade.
            local glowHost = CreateFrame("Frame", nil, ctl)
            glowHost:SetPoint("TOPLEFT", ctl, "TOPLEFT", -10, 6)
            glowHost:SetPoint("BOTTOMRIGHT", ctl, "BOTTOMRIGHT", 8, -6)
            local PlayGlow = EllesmereUI.MakeSettingGlow({ color = EllesmereUI.ELLESMERE_GREEN })
            EllesmereUI._FlashWindowScale = function()
                ScaleCtlRefresh()
                PlayGlow(glowHost)
            end
            EllesmereUI.RegAccent({ type = "callback", fn = function() refresh() end })
            -- Any scale change (this slider, Reset) lands here once its glide ends.
            if not EllesmereUI._onScaleChanged then EllesmereUI._onScaleChanged = {} end
            EllesmereUI._onScaleChanged[#EllesmereUI._onScaleChanged + 1] = function()
                if not EllesmereUI._sliderDragging then ScaleCtlRefresh() end
            end
        end
        local function ScaleCtlOnShow()
            if scaleCtl then ScaleCtlRefresh() else BuildScaleControl() end
        end
        EllesmereUI:RegisterOnShow(ScaleCtlOnShow)
        if EllesmereUI._mainFrame and EllesmereUI._mainFrame:IsShown() then ScaleCtlOnShow() end

        -- "Special thanks to: <donor>" right-aligned under the header's close X,
        -- re-rolled on every panel open (weighted by _PickLegendsThanks); a click
        -- opens the EUI Legends tab of Global Settings. Built on the first open.
        local thanksBtn
        local function RollThanks()
            local ca = EllesmereUI._clickArea
            if not ca then return end
            local name = EllesmereUI._PickLegendsThanks()
            if not name then
                if thanksBtn then thanksBtn:Hide() end
                return
            end
            if not thanksBtn then
                thanksBtn = CreateFrame("Button", nil, ca)
                thanksBtn:SetFrameLevel(ca:GetFrameLevel() + 20)
                thanksBtn:SetHeight(20)
                -- Right edge on the painted close box's, just below it.
                thanksBtn:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -12, -54)
                local nameFs = EllesmereUI.MakeFont(thanksBtn, 13, nil, 1, 1, 1, 0.9)
                nameFs:SetPoint("RIGHT", thanksBtn, "RIGHT", 0, 0)
                local prefixFs = EllesmereUI.MakeFont(thanksBtn, 13, nil, 1, 1, 1, 0.45)
                prefixFs:SetPoint("RIGHT", nameFs, "LEFT", -4, 0)
                prefixFs:SetText(EllesmereUI.L("Special thanks to:"))
                thanksBtn._nameFs, thanksBtn._prefixFs = nameFs, prefixFs
                EllesmereUI.RegAccent({ type = "callback", obj = nameFs,
                    fn = function(r, g, b) nameFs:SetTextColor(r, g, b, 0.9) end })
                thanksBtn:SetScript("OnEnter", function(self)
                    self._prefixFs:SetAlpha(0.75)
                    self._nameFs:SetAlpha(1)
                    EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("View EUI Legends"))
                end)
                thanksBtn:SetScript("OnLeave", function(self)
                    self._prefixFs:SetAlpha(0.45)
                    self._nameFs:SetAlpha(0.9)
                    EllesmereUI.HideWidgetTooltip()
                end)
                thanksBtn:SetScript("OnClick", function()
                    EllesmereUI.HideWidgetTooltip()
                    EllesmereUI:_SelectModulePage(GLOBAL_KEY, PAGE_LEGENDS)
                end)
            end
            local EG = EllesmereUI.ELLESMERE_GREEN
            thanksBtn._nameFs:SetTextColor(EG.r, EG.g, EG.b, 0.9)
            thanksBtn._nameFs:SetText(name)
            thanksBtn:SetWidth(thanksBtn._nameFs:GetStringWidth() + 4 + thanksBtn._prefixFs:GetStringWidth())
            thanksBtn:Show()
        end
        EllesmereUI:RegisterOnShow(RollThanks)
        if EllesmereUI._mainFrame and EllesmereUI._mainFrame:IsShown() then RollThanks() end
    end

    -- Clean up profiles root when panel closes
    EllesmereUI:RegisterOnHide(function()
        CleanupProfilesRoot()
    end)

    -- Clean up profiles root when switching to any module other than Profiles
    if EllesmereUI.SelectModule then
        hooksecurefunc(EllesmereUI, "SelectModule", function(_, folderName)
            if folderName ~= PROFILES_KEY then
                CleanupProfilesRoot()
            end
        end)
    end

    -- HideAllChildren (every page switch) hides the profiles root too.
    EllesmereUI._AddScrollRootHider(CleanupProfilesRoot)
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
