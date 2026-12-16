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
--    donors      : the all-time donor wall, numbered in this order
--  The staff table below the block is edited by hand:
--    staff       : grouped team sections ({ group, members } tables)
-------------------------------------------------------------------------------
-- BEGIN GENERATED DONORS
EllesmereUI._LEGENDS = {
    donors = {
        "Thias", "StickyMittens", "Xeno", "Delasteve",
        "Toxik", "Lily", "Pelleas", "Khardi",
        "Kulia", "GamingGrammers", "Cartridgebros", "Ani",
        "Lurn", "fizzle_crunk", "Kalamazi", "Tzahal",
        "Venalis", "Natasi", "Drekonus", "Quiim",
        "Ferniss", "Keato03", "Capa", "e_luvin",
        "ccpoppin1", "Arjax", "Excelvior", "Marple_V",
        "shy_x00", "Vall", "Collie", "arxTank",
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
        "galaxai", "derpyburp", "Omar-Kurdi", "manaste", "shawnsquire",
    } },
    { group = "Multi-language Support Contributors", members = {
        "LoChinAn", "Crazyyoungs", "Barbiero", "Dlarge", "labrie75",
        "tenngoxars", "Shiyan66666", "Absol3m", "alvaro1929", "LordSoth79",
    } },
}

-- Weighted pick for the options header's thanks line, among the all-time
-- donors, in percent: #1 50, #2 20, #3 10, and every other donor an even
-- share of the last 20. A rank nobody holds drops out and the others scale up
-- to fill it.
local _thanksNames, _thanksWeights, _thanksIndex = {}, {}, {}
-- Adds w to a name's chance, listing the name the first time (a name listed
-- twice on the wall adds both up).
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
    local donors = data.donors or {}
    AddThanks(donors[1], 50)
    AddThanks(donors[2], 20)
    AddThanks(donors[3], 10)
    -- Every other donor (one holding none of the ranks above) shares the last
    -- 20 evenly: count them first (false marks one counted but not listed
    -- yet), then list each once.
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
        version = "10.1.8",
        heroes = {},
        features = {
            {
                -- The Recipe Rows dropdown of the Profession Crafting card on the Window Skins page (both clients).
                module = "Blizzard Skins+",
                title  = "Recipe Rows",
                desc   = "The profession window's recipe icons and skill-up chance can each be turned off, and the chance now shows in the recipe's difficulty color in place of the colored square",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- The Level Up Toast row in GENERAL on the QoL page (both clients).
                module = "Quality of Life",
                title  = "Level Up Toast",
                desc   = "Leveling up shows a clean new toast with your level and what it gave you, and on WoW Forever the spells waiting at your trainer",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "GENERAL", highlight = "Level Up Toast" },
            },
            {
                -- The Hide Unusable Item Tint row in UI on the QoL page (both clients).
                module = "Quality of Life",
                title  = "Hide Unusable Item Tint",
                desc   = "Pick which of your characters show no red tint on items they cannot use in their bags and bank",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "UI", highlight = "Hide Unusable Item Tint" },
            },
        },
        fixes = {
            { module = "Quest Tracker", text = "Folding the EUI Quest Tracker's Quests header now folds only the quests and world quests, so Professions, achievements and the other sections stay listed under their own headers." },
            { module = "Quest Tracker", text = "The EUI Quest Tracker's Quest Log Order no longer reshuffles your quests when you open the map; new quests join beside their zone's quests." },
            { module = "Quest Tracker", retail = true, text = "The focused quest's campaign or other quest type icon in the EUI Quest Tracker no longer glows." },
            { module = "Raid & Party Frames", text = "The 30 Man and 40 Man raid sizes can switch at any group of 21 or more, also without a 25 Man size, and the largest size whose Switch At the group reaches is the one used." },
        },
    },
    {
        version = "10.1.7",
        thanks = true,
        heroes = {},
        features = {
            {
                -- The Title Row Tabs row of the Profession Crafting card on the Window Skins page (WoW Forever).
                module = "Blizzard Skins+",
                forever = true,
                title  = "Title Row Tabs",
                desc   = "The profession tabs can sit in the profession window's title row, as on retail",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- A block type in each bar's block picker (both clients; PR #3984).
                module = "Data Bars",
                title  = "Group Role",
                desc   = "A new block shows your group role and lets you set it from a left-click menu",
                nav    = { module = "EllesmereUIDataBars", page = "DataBars" },
            },
            {
                -- A block type in each bar's block picker (WoW Forever; PR #3985).
                module = "Data Bars",
                forever = true,
                title  = "Loot Method",
                desc   = "A new block shows the group's loot method, and the group leader can change the method and threshold from its menu",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIDataBars", page = "DataBars" } or nil,
            },
            {
                -- The Friendly Nameplate Settings cog on Friendly Nameplate Style (both clients; PR #3950).
                module = "Nameplates",
                title  = "Party & Raid Only",
                desc   = "Friendly player nameplates can be limited to your party and raid outside instances; everyone else shows as a plain name or nothing",
                nav    = { module = "EllesmereUINameplates", page = "Friendly Plates", section = "FRIENDLY PLAYERS", highlight = "Friendly Nameplate Style" },
            },
            {
                -- The Frame Strata row closing each section of the Cursor page (both clients).
                module = "Quality of Life",
                title  = "Cursor Frame Strata",
                desc   = "The cursor, GCD and cast bar circles each take a Frame Strata setting",
                nav    = { module = "EllesmereUIQoL", page = "Cursor", section = "CURSOR", highlight = "Frame Strata" },
            },
            {
                -- The Tint Known Items row in UI on the QoL page (both clients; PR #3858).
                module = "Quality of Life",
                title  = "Tint Known Items",
                desc   = "Tints recipes, mounts, toys, cosmetics and pets you already know or own in your bags, bank, vendors, guild bank and the auction house",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "UI", highlight = "Tint Known Items" },
            },
            {
                -- The Keystone Window Buttons row in GROUP FINDER on the QoL page (retail; PR #3986).
                module = "Quality of Life",
                retail = true,
                title  = "Keystone Window Buttons",
                desc   = "Ready Check and Countdown buttons can be added to the Mythic+ keystone window",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIQoL", page = "QoL", section = "GROUP FINDER", highlight = "Keystone Window Buttons" } or nil,
            },
            {
                -- The Buff Stack Bar row in CLASS RESOURCE BAR on the Main Resources page (WoW Forever; PR #3979).
                module = "Resource Bars",
                forever = true,
                title  = "Buff Stack Bar",
                desc   = "Classes without a class resource can show the stacks of one buff, such as Maelstrom Weapon, as their class resource bar",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIResourceBars", page = "Class, Power and Health Bars", section = "CLASS RESOURCE BAR", highlight = "Buff Stack Bar" } or nil,
            },
            {
                -- The Red When Out of Range row in ACTIVE TOTEM BAR on the Totem Bars page (WoW Forever Shamans).
                module = "Resource Bars",
                forever = true,
                title  = "Red When Out of Range",
                desc   = "A totem on the Active Totem Bar turns red while you are out of range of its buff",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIResourceBars", page = "Totem Bar", section = "ACTIVE TOTEM BAR", highlight = "Red When Out of Range" } or nil,
            },
            {
                -- The Buff / Debuff Settings cogs on the Buffs Location row of the Boss Frames page (both clients; PR #3982).
                module = "Unit Frames",
                title  = "Boss Frame Cropped Icons",
                desc   = "Boss buffs and debuffs can be cropped, with Adjust Crop, like the other frames' auras",
                nav    = { module = "EllesmereUIUnitFrames", page = "Boss Frames", section = "BUFFS AND DEBUFFS", highlight = "Buffs Location" },
            },
            {
                -- The Debuff Position cog on Debuff Size, target and focus only, so the link selects the target (both clients; PR #3983).
                module = "Unit Frames",
                title  = "Larger Own Debuffs",
                desc   = "Your own debuffs on target and focus can show larger than the rest, and first",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "BUFFS AND DEBUFFS", highlight = "Debuff Size",
                           preSelect = function()
                               if EllesmereUI._setUnitFrameUnit then EllesmereUI._setUnitFrameUnit("target") end
                               EllesmereUI._pendingUnitSelect = "target"
                           end },
            },
        },
        fixes = {
            { module = "Blizzard Skins+", forever = true, text = "The profession window no longer shows Blizzard's textured band behind the skill bar." },
            { module = "Cooldown Manager", text = "Glow at Stacks on a buff icon no longer appears in an empty spot away from the icon in dungeons." },
            { module = "Cooldown Manager", forever = true, text = "Fire Nova's icon now also shows as unusable right after logging in with no Fire totem down, and once a Fire totem ends outside combat." },
            { module = "General", text = "After switching profiles, Spec Overrides borders and values follow the new profile without a /reload." },
            { module = "General", forever = true, text = "The Macro Factory's Food and Drink macros use Winter Veil's vendor food and drink, such as Graccu's Homemade Meat Pie and Green Garden Tea." },
            { module = "Quest Tracker", retail = true, text = "The dungeon, delve and scenario block no longer covers the top of an EUI Quest Tracker linked to another element in Unlock Mode: the list moves down under it." },
            { module = "Quest Tracker", retail = true, text = "On one of Blizzard's preset Edit Mode layouts, the EUI Quest Tracker now stands where Blizzard's quest tracker is, so dungeon and delve objectives line up with it; its settings page says how to move it." },
            { module = "Quest Tracker", retail = true, text = "The EUI Quest Tracker's quest count counts only the quests in your quest log, not hidden entries, world quests or emissary quests still open." },
            { module = "Raid & Party Frames", text = "The status icon now also marks group members who are in another phase." },
            { module = "Resource Bars", text = "The Active Totem Bar shows totems in Blizzard's order (Earth, Fire, Water, Air for Shamans) instead of the order they were first put down." },
            { module = "Localization", text = "Korean and Simplified Chinese translations updated." },
        },
    },
    {
        version = "10.1.6",
        thanks = true,
        heroes = {
            {
                -- The Profession Crafting card on the Window Skins page (both clients; PR #3934, #3967).
                module = "Blizzard Skins+",
                title  = "Profession Tabs",
                desc   = "Tabs for every profession sit in the profession window's title row, and recipes show their quality color and chance of a skill point. Skill-up and materials filters sit under the search, with a breakdown below the recipe.",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
        },
        features = {
            {
                -- The Quest Icons row of QUEST LIST on the EUI Quest Tracker page (owner 2026-12-15: retail; PR #3977).
                module = "Quest Tracker",
                retail = true,
                title  = "Quest Type Icons",
                desc   = "Quest icons show campaign, important, daily and other quest types, and world quest badges",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "QUEST LIST", highlight = "Quest Icons" } or nil,
            },
            {
                -- A cooldown bar's spell picker on the CDM Bars page (WoW Forever Shamans).
                module = "Cooldown Manager",
                forever = true,
                title  = "Shaman Lightning Bolt",
                desc   = "Add Lightning Bolt from the spell picker, its icon showing your Maelstrom Weapon stacks",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
        },
        fixes = {
            { module = "AuraBuff Reminders", retail = true, text = "Click to Request Buff now names the buff as a spell link, so groupmates can read it in their own language." },
            { module = "Cooldown Manager", text = "An icon hidden by a Shift Icons mode no longer shows its tooltip over the icon that took its place." },
            { module = "Cooldown Manager", text = "Turning Vertical Orientation on or off keeps a centered bar centered and in place, instead of switching it to Grow Down or Grow Right." },
            { module = "Cooldown Manager", forever = true, text = "A Shaman's Fire Nova no longer looks ready while no Fire totem is down." },
            { module = "Damage Meters", text = "Undo after picking a window, bar or icon Border Style also restores the border's size, color and offsets." },
            { module = "Minimap", text = "With Visibility set to Mouseover, the minimap no longer hides when the cursor moves onto its buttons, so they can be clicked." },
            { module = "Nameplates", retail = true, text = "Automatic Target Arrows under Independent Element Positions now move out past the Kick Tracker's icons, as they do under Slot Based." },
            { module = "Quest Tracker", retail = true, text = "The EUI Quest Tracker shows the group finder button on quests you can find a group for, as Blizzard's tracker does." },
            { module = "Quest Tracker", text = "Buttons other addons add to the quest tracker's Professions header, such as an auction house search button, now show on the EUI Quest Tracker's Professions header." },
            { module = "Raid & Party Frames", text = "The Healer Mana Display keeps a Druid's mana while they are in Cat or Bear Form instead of showing 0." },
            { module = "Unit Frames", text = "The Player Frame Dragon now also shows under Blizzard Style, Classic WoW UI and WoW Forever Style." },
            { module = "Unit Frames", text = "Target of Target, Focus Target and Pet frames now follow a Spec Override or profile that turns them on or off, without a /reload." },
            { module = "Localization", text = "Brazilian Portuguese, Spanish and Traditional Chinese translations updated." },
        },
    },
    {
        version = "10.1.4",
        thanks = true,
        heroes = {
            {
                -- The Enable EUI Quest Tracker row in DISPLAY on the EUI Quest Tracker page (new on retail;
                -- WoW Forever has had this tracker since its launch).
                module = "Quest Tracker",
                retail = true,
                title  = "EUI Quest Tracker",
                desc   = "EllesmereUI's own quest tracker replaces Blizzard's list: zone groups, sorting and filters, a quest details window and hover cards, quest item buttons, and your own width, height and position, with world quests, achievements and recipes in the same look.",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "DISPLAY", highlight = "Enable EUI Quest Tracker" } or nil,
            },
            {
                -- The Element Positions dropdown in CORE POSITIONS on the Display page (both clients; PR #3837).
                module = "Nameplates",
                title  = "Nameplate Element Editor",
                desc   = "Element Positions on Core Positions adds Independent, which places each nameplate element on its own in the new Nameplate Element Editor: drag elements, snap them and anchor them to each other.",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "CORE POSITIONS", highlight = "Element Positions" },
            },
            {
                -- The Dialog Keys row in GENERAL on the QoL page; the new options sit in its cog (both clients; PR #3931).
                module = "Quality of Life",
                title  = "More Dialog Keys",
                desc   = "Dialog Keys can confirm the popups you pick (binding an item, ending an item's trade window, replacing an enchant), accept resurrects without ever releasing your spirit, and press Create in the profession window, each from the Dialog Keys cog.",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "GENERAL", highlight = "Dialog Keys" },
            },
            {
                -- Preview Size sits in the raid tab's preview header, not on a row: the link opens the tab (both clients; PR #3946).
                module = "Raid & Party Frames",
                title  = "Preview Size",
                desc   = "Preview Size on the raid tab shows your raid frames at 10 to 40 players in their full look, each custom raid size included, instead of gray boxes.",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames" },
            },
        },
        features = {
            {
                -- The Follow Last Gained Rep row in REPUTATION BAR on the Menu, Bags & Rep Bars page (WoW Forever only; PR #3952).
                module  = "Action Bars",
                forever = true,
                title   = "Reputation Bar Options",
                desc    = "The Reputation Bar can follow the reputation you last gained, fade while it stays unchanged, show the texts you pick and wear the XP bar's styles, and its tooltip names your next standing",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIActionBars", page = "Menu, Bags & Rep Bars", section = "REPUTATION BAR", highlight = "Follow Last Gained Rep" } or nil,
            },
            {
                -- The Flask row of CONSUMABLES on the reminders page (WoW Forever only; PR #3715).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Flask",
                desc    = "A Flask reminder beside Elixirs, and the icons now follow retail's order with Well Fed last",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "CONSUMABLES", highlight = "Flask" } or nil,
            },
            {
                -- The Class Buffs row's cog in SELF BUFFS on the reminders page (WoW Forever only; PR #3935).
                module  = "AuraBuff Reminders",
                forever = true,
                title   = "Class Buff Conditions",
                desc    = "Limit each class buff reminder to the talent trees you tick",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "SELF BUFFS", highlight = "Class Buffs" } or nil,
            },
            {
                -- The Offline (Alt) Bags & Bank row, last in LAYOUT on the Bags page (both clients; PR #3928).
                module = "Bags",
                title  = "Offline Compact Display",
                desc   = "An alt's bags and the offline bank lay out in Compact blocks like the live windows",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "LAYOUT", highlight = "Offline (Alt) Bags & Bank" },
            },
            {
                -- The Bags Corner / Bank Corner rows in the Window Scale cog of LAYOUT on the Bags page (both clients; PR #3961).
                module = "Bags",
                title  = "Bags and Bank Corner",
                desc   = "Pick the screen corner the bag and bank windows each grow and shrink toward, wherever they stand",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "LAYOUT", highlight = "Window Scale" },
            },
            {
                -- The Whisper Sound row's cog in EXTRAS on the Chat page (both clients; PR #3926).
                module = "Chat",
                title  = "Whisper Alert",
                desc   = "Shows each whisper on screen with the sender and message, movable in Unlock Mode",
                nav    = { module = "EllesmereUIChat", page = "Chat", section = "EXTRAS", highlight = "Whisper Sound" },
            },
            {
                -- The Only Show Roll Results row of LOOT MESSAGES on the Chat page (both clients; PR #3949).
                module = "Chat",
                title  = "Only Show Roll Results",
                desc   = "Keeps only who won each loot roll in dungeons and raids, the dropped items optional",
                nav    = { module = "EllesmereUIChat", page = "Chat", section = "LOOT MESSAGES", highlight = "Only Show Roll Results" },
            },
            {
                -- The Show Map Markers row of WORLD MAP on the General page (WoW Forever only; PR #3957).
                module  = "Forever Essentials",
                forever = true,
                title   = "Map Markers Ctrl+Click",
                desc    = "Ctrl+click on a Map Markers pin on a zone map places the game's map pin there",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "WORLD MAP", highlight = "Show Map Markers" } or nil,
            },
            {
                -- The Sync Action Bars row of GENERAL on the General page (WoW Forever only; PR #3948).
                module  = "Forever Essentials",
                forever = true,
                title   = "Sync Action Bars",
                desc    = "Keeps both talent sets on the same action bars, with a cog to leave bars out",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "GENERAL", highlight = "Sync Action Bars" } or nil,
            },
            {
                -- The Restock at Vendors row of RESTOCK AT VENDORS on the General page (WoW Forever only; PR #3879).
                module  = "Forever Essentials",
                forever = true,
                title   = "Restock at Vendors",
                desc    = "Opening a vendor buys your class reagents, water and ammo back up to the amounts you set",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "RESTOCK AT VENDORS", highlight = "Restock at Vendors" } or nil,
            },
            {
                -- No row of its own: a Custom Text tag, picked from a slot in CORE TEXT POSITIONS on the Display page (both clients; PR #3942).
                module = "Nameplates",
                title  = "Level Difficulty Tag",
                desc   = "Custom Text's new [level:diff] tag colors just the level by difficulty",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "CORE TEXT POSITIONS" },
            },
            {
                -- The Quest Icons row of QUEST LIST on the EUI Quest Tracker page (both clients; PR #3943).
                module = "Quest Tracker",
                title  = "Map Style Quest Icons",
                desc   = "Quest Icons can draw the world map's quest buttons",
                nav    = { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "QUEST LIST", highlight = "Quest Icons" },
            },
            {
                -- The Quest Status Colors row's cog in QUEST TEXT: the EUI Quest Tracker page on WoW Forever,
                -- Blizzard's tracker page on retail (PR #3944).
                module = "Quest Tracker",
                title  = "Status Color Toggles",
                desc   = "Turn off the Completed or Focused color so those quests keep their normal title color",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "QUEST TEXT", highlight = "Quest Status Colors" }
                         or { module = "EllesmereUIQuestTracker", page = "Quest Tracker", section = "QUEST TEXT", highlight = "Quest Status Colors" },
            },
            {
                -- The Group Spacing row's cog in FRAME DISPLAY on the raid tab (both clients; PR #3945).
                module = "Raid & Party Frames",
                title  = "Extra Row Spacing",
                desc   = "Space between rows of groups for the Down and then Right and Right and then Down growths",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "FRAME DISPLAY", highlight = "Group Spacing" },
            },
            {
                -- The Brewmaster Monk Extended Stagger Bar row in CLASS RESOURCE BAR, shown to Brewmasters
                -- (retail only: WoW Forever has no monks; PR #3872).
                module = "Resource Bars",
                retail = true,
                title  = "Extended Stagger Bar",
                desc   = "The Brewmaster stagger bar can run past 100% of your max health, with a color per step",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIResourceBars", page = "Class, Power and Health Bars", section = "CLASS RESOURCE BAR", highlight = "Brewmaster Monk Extended Stagger Bar" } or nil,
            },
            {
                -- No row of its own: a checkbox in every Tracked Auras popup (target, focus and boss frames,
                -- nameplates), each reached through its own unit's filter dropdown (both clients).
                module = "Unit Frames",
                title  = "One Icon per Spell",
                desc   = "Tracked Auras on unit frames and nameplates show a spell from any caster once",
            },
            {
                -- The Player Aura Bars page: Visibility and Hidden Opacity show once a custom bar is picked
                -- in its list (both clients; PR #3933).
                module = "Unit Frames",
                title  = "Custom Aura Bar Visibility",
                desc   = "Custom Player Aura Bars have the Visibility and Hidden Opacity options of the default bars",
                nav    = { module = "EllesmereUIUnitFrames", page = "Player Aura Bars" },
            },
        },
        fixes = {
            { module = "Action Bars", forever = true, text = "Priests can page their action bars in Shadowform (Behavior & Paging > Shadowform)." },
            { module = "Bags", text = "The offline bank's bar no longer repeats your own gold, which the footer already shows." },
            { module = "Blizzard Skins+", forever = true, text = "Show Item Level for Items set to Next to Name no longer puts the item level under the close button of an item link's tooltip." },
            { module = "Cooldown Manager", text = "A racial you untrack in Blizzard's Cooldown Manager now leaves your cooldown bars too." },
            { module = "Cooldown Manager", text = "The Buffs bar's add list now greys out the buffs it cannot show (not talented, on a Cooldowns or Utility bar, or used by Replace with Buff) and says why on hover." },
            { module = "Cooldown Manager", text = "Stack Based Bars that track a debuff on your target, such as Shatter, no longer stay empty in dungeons and raids, and their tick marks stay above the fill." },
            { module = "Cooldown Manager", retail = true, ptr = true, text = "Buff Stacks on cooldown icons no longer cause errors after a reload in combat on the 12.2 PTR." },
            { module = "Cooldown Manager", retail = true, ptr = true, text = "Cooldown icons whose active time comes from a hidden buff on you (such as Dark Transformation) show it again in combat on the 12.2 PTR." },
            { module = "Forever Essentials", forever = true, text = "Toggle Fishing Mode is optional: with only the Fishing Keybind set, it fishes anywhere as before, and Fishing Mode now says on screen when it turns on or off." },
            { module = "General", forever = true, text = "A druid's combo points no longer disappear after a /cancelform + Cat Form macro." },
            { module = "General", text = "EUI Legends now shows the full donor and team lists down the whole page, and the name at the top right of the options window is always one of the all-time donors." },
            { module = "General", retail = true, ptr = true, text = "Aura icons no longer show a stack count of 1 on the 12.2 PTR." },
            { module = "Group Finder", forever = true, text = "Ticking Show All Level Ranges updates the dungeon list at once." },
            { module = "Nameplates", text = "Fixed a thin line sticking out past the health bar around the target, hover, Execute Pulse and near aggro glows when Health Bar Height is below 12." },
            { module = "Nameplates", text = "A raid marker on a friendly health bar plate now shows when Raid Marker is in the Bottom slot." },
            { module = "Quest Tracker", text = "Undo after picking a Border Style now also puts the background's Border Size back." },
            { module = "Raid & Party Frames", forever = true, text = "Pings on a group member now show on their raid and party frames." },
            { module = "Resource Bars", retail = true, ptr = true, text = "A class resource bar with Buff Colors keeps updating on the 12.2 PTR instead of freezing with an error." },
            { module = "Unit Frames", text = "A detached power bar's X and Y Offset now reach up to 1000 in either direction." },
            { module = "Unit Frames", text = "Player Aura Bars turned off with Disable All no longer reappear in combat before the reload." },
            { module = "Localization", text = "Spanish, Traditional Chinese, Korean and Brazilian Portuguese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.1.3",
        mini = true,
        features = {
            {
                module  = "Forever Essentials",
                forever = true,
                title   = "Fishing Mode",
                desc    = "One key puts your fishing gear on and your own gear back, while a second key fishes",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "FISHING", highlight = "Fishing Keybind" } or nil,
            },
            {
                module  = "Forever Essentials",
                forever = true,
                title   = "Raid Entrances",
                desc    = "Map Markers show the entrances of the open raids, and Group Finder's directions list them",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "WORLD MAP", highlight = "Show Map Markers" } or nil,
            },
            {
                module = "Quality of Life",
                title  = "Auto-Confirm Bind on Pickup Rolls",
                desc   = "Skips the bind confirmation when you roll Need or Greed on a bind on pickup item",
                nav    = { module = "EllesmereUIQoL", page = "Loot", section = "LOOT ROLLS", highlight = "Auto-Confirm Bind on Pickup Rolls" },
            },
        },
        fixes = {
            { module = "AuraBuff Reminders", forever = true, text = "The scroll and elixir reminders now show how many you have in your bags." },
            { module = "Cooldown Manager", retail = true, ptr = true, text = "Debuff timers on enemies now follow your target instead of showing the previous target's duration on the 12.2 PTR." },
            { module = "General", retail = true, ptr = true, text = "Raid markers show again on unit frames, nameplates, raid and party frames and Mythic+ Tools bars on the 12.2 PTR." },
            { module = "Nameplates", text = "Distance to Target Text no longer shifts as the target's health text changes, and shows a distance at closer range where it was blank." },
            { module = "Raid & Party Frames", forever = true, text = "Druids now appear in the Class Order list for Prioritize Class sorting." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.1.2",
        mini = true,
        features = {
            {
                module  = "Forever Essentials",
                forever = true,
                title   = "Hide Blizzard's Leave Button",
                desc    = "The Flight Timer's early exit can hide Blizzard's leave button while you fly",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "Travel", section = "DISPLAY", highlight = "Early Exit Button" } or nil,
            },
            {
                module  = "Forever Essentials",
                forever = true,
                title   = "Equip Pole",
                desc    = "The Fishing Key can leave your pole in your bags instead of equipping it",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "FISHING", highlight = "Fishing Key" } or nil,
            },
            {
                module  = "Bags",
                forever = true,
                title   = "Gold by Faction",
                desc    = "The gold summaries can list only your current faction's characters",
                nav     = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Gold Tracking and History" } or nil,
            },
        },
        fixes = {
            { module = "Blizzard Skins+", text = "Glow and Shadow borders on the Game Menu, Ready Check, popups and right-click menus now round their corners as set." },
            { module = "Cooldown Manager", forever = true, text = "Decimals now show on an Arcane Blast Tracking Bar." },
            { module = "Nameplates", text = "The border and cast bar border now keep the opacity set on their color." },
            { module = "Player Aura Bars", forever = true, text = "With an imbue and an oil or stone on a weapon, every row of the Buffs bar now starts at the bar's edge." },
            { module = "Raid & Party Frames", retail = true, ptr = true, text = "The Health Bar Color indicator shows its color again on the 12.2 PTR instead of white." },
            { module = "Raid & Party Frames", forever = true, text = "Raid frames now show groups 7 and 8, so 40-player raids show in full." },
            { module = "Localization", text = "Korean translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.1.1",
        mini = true,
        features = {
            {
                module = "Raid & Party Frames",
                title  = "Heal Prediction on Pets",
                desc   = "Heal Prediction can now show on pet frames too: pick Players, Pets or both",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "HEALTH BAR", highlight = "Heal Prediction" },
            },
        },
        fixes = {
            { module = "Blizzard Skins+", forever = true, text = "The World Refresh Timer no longer shows Blizzard's backdrop when it is already up at login." },
            { module = "Blizzard Skins+", forever = true, text = "The Equipment Manager's icon picker no longer crops its icons to the center and follows the character sheet's Icon Zoom." },
            { module = "Cooldown Manager", retail = true, ptr = true, text = "Buff durations no longer disappear in combat outside instances on the 12.2 PTR." },
            { module = "Cooldown Manager", forever = true, text = "Frigid Power Glow now explains when Show Glows Only in Combat keeps it hidden outside combat." },
            { module = "Localization", text = "Brazilian Portuguese, Spanish and Traditional Chinese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.1",
        mini = true,
        features = {
            {
                -- No setting row: the own-drawn icons and bars, 12.2 PTR only (behind EllesmereUI.IS_122).
                module = "Cooldown Manager",
                retail = true,
                ptr    = true,
                title  = "Now Works on the 12.2 PTR",
                desc   = "Cooldowns, buffs, Tracking Bars and totems now work on the 12.2 PTR, Mythic+ and raids included, with every per-spell setting kept",
            },
        },
        fixes = {
            { module = "Appearance", text = "The Window Skins row says it follows only the corner radius, and the Windows preview shows the Window Skins' own border." },
            { module = "Bags", text = "Another character's bags no longer shrink to a thin strip when the sidebar is closed, under Auto-Size with the Compact display and on WoW Forever." },
            { module = "Blizzard Skins+", text = "The Auction House search box and Filter button borders no longer stretch into tall strips after another addon hides the auction house and brings it back." },
            { module = "Blizzard Skins+", text = "Window Skins borders now round with the window's Corner Radius from the first open, and Corner Radius is grayed out on border styles that cannot round." },
            { module = "Blizzard Skins+", forever = true, text = "The Auction House Bid button no longer overlaps Buyout, the bid's copper box takes the window skin, and its silver and copper coins show again." },
            { module = "Cooldown Manager", text = "Audio Effect on CD Ready now plays when the cooldown ends, and only once." },
            { module = "Cooldown Manager", text = "Keybinds no longer show another macro's key when two macros share a name." },
            { module = "Forever Essentials", forever = true, text = "Loot Feed amounts no longer run past the frame, and silver and copper line up from row to row." },
            { module = "General", retail = true, ptr = true, text = "Several errors on the 12.2 PTR are fixed." },
            { module = "Nameplates", text = "The class resource border's Thickness now works on Circle, Diamond, Hexagon and Shield pips." },
            { module = "Nameplates", forever = true, text = "Units 10 or more levels above you now show their level instead of ?? on nameplates, unit frames, raid frames and tooltips." },
            { module = "Player Aura Bars", forever = true, text = "The Debuffs bar's preview shows real debuff icons instead of question marks." },
            { module = "Quest Tracker", forever = true, text = "Current Zone Only and the Zone sort now go by the quests in your own zone, and a quest stays listed after its local objective is done until you leave the zone." },
            { module = "Quest Tracker", forever = true, text = "With Show Toggle on Quests Header on, the header stays when the filters hide every quest, and clicking a quest only the EUI tracker lists opens its Quest Details." },
            { module = "Quickdraw", text = "Menus opened while holding right-click to turn the camera can now be used, and the camera keeps turning after the menu closes while the button is still held." },
            { module = "Quickdraw", text = "Macro entries now show the cooldown and charges of what they cast." },
            { module = "Localization", text = "Brazilian Portuguese, German, Korean, Spanish and Traditional Chinese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.0.9",
        mini = true,
        features = {
            {
                -- The cog on Slot Count Format, in EXTRAS on the Bags page (both clients).
                module = "Bags",
                title  = "Slot Count in Footer",
                desc   = "The bag window's slot count can show in the footer instead of the header, from the cog on Slot Count Format",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Slot Count Format" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "A bar that pages on one spec only no longer stays on that page after a spec swap." },
            { module = "Bags", text = "Gold Tracking and History no longer needs the Syndicator addon: EllesmereUI records each character's gold itself again, and the reset and remove-a-character actions are back. Characters it has not recorded yet show the balance Syndicator has for them until you next log into them." },
            { module = "Blizzard Skins+", text = "A character removed from the Mail Alt List now comes back when you next log into it, even with Blizzard Skins+ turned off on that character." },
            { module = "Blizzard Skins+", text = "The macro window's New and Exit buttons no longer overlap." },
            { module = "Blizzard Skins+", forever = true, text = "The friends list tooltip shows a friend's other online characters, as Blizzard's does." },
            { module = "Data Bars", text = "The Travel block's settings can also turn on Prioritize Favorite Hearthstones." },
            { module = "Forever Essentials", forever = true, text = "Show Waypoints in the World no longer jumps around the screen in a dungeon or battleground where the game gives no distance: the marker waits until it does." },
            { module = "Nameplates", text = "Target, Focus and Hover patterns, shields and cast tints no longer show a pixel row under the health bar." },
            { module = "Quest Tracker", text = "Bonus objectives in a hidden quest tracker no longer take mouse clicks." },
            { module = "Quest Tracker", forever = true, text = "Switching to a profile that uses the other quest tracker now asks for a reload." },
            { module = "Quickdraw", text = "Cooldown timers stay inside the entry border, drawn in the Quickdraw font." },
        },
    },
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
