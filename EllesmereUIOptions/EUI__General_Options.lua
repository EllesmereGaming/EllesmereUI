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
            local specID = C_SpecializationInfo.GetSpecializationInfo(i)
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
        "Thias", "StickyMittens", "Xeno", "delasteve",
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
    -- Most merged pull requests first (all of the person's GitHub accounts),
    -- ties to the latest merge, as the website's contributors page orders them.
    { group = "Major Code Contributors", members = {
        "Glyalith", "Svart", "JuJu", "Barbiero", "Derek",
        "Stoley", "suhteevah", "lkshrk", "Laxxzz", "Nnoggie",
        "Jetro974", "Filpet96", "PapaPixels", "Caedis", "Tzahal",
        "delasteve", "Snsei987", "RedAces", "Cawfee", "DNL",
        "Nialoshaar", "Kneeul", "occulmm", "Absol3m", "Stormspren",
        "SamJin98", "ericellb", "Kiri", "JensBaumannDev", "uNBEx",
        "Stanzilla", "andybergon", "Delwing", "liamcooper", "shawnsquire",
        "friberg1991", "tekert", "defnotjec", "natty", "Zankyo",
        "kk-on-gh", "grant-shoemaker", "Ricoder92", "0x963D", "tester617",
        "derpyburp", "takiguru", "Lyrex", "nizar-zouaoui", "mariusch",
        "RoakStatic", "zanthor", "Omar-Kurdi", "tidewarden", "denis-makula",
        "Aelexe", "marco-bic", "Zac", "msromike", "Hasenburg",
        "eXhausted", "thoriphes", "TF0rd", "manaste", "galaxai",
        "steakbbq", "PeluxGit", "brokencrown", "cassidymichael", "jixinliu666",
        "jlauner", "Xanax",
    } },
    { group = "Multi-language Support Contributors", members = {
        "LoChinAn", "Crazyyoungs", "Barbiero", "Dlarge", "scavienger",
        "labrie75", "tenngoxars", "Shiyan66666", "Absol3m", "alvaro1929",
        "LordSoth79", "DeadLorean",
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
-- BEGIN SUITE NOTES (a standalone build is made without this block)
EllesmereUI._WHATSNEW_PATCHES = {
    {
        version = "10.3",
        thanks = true,
        heroes = {
            {
                -- Two hunts for bugs through the whole suite, so the card is static (both clients).
                module = "General",
                title  = "Another Round of Fine-Tuning",
                desc   = "We went through EllesmereUI once more and made over 200 small fixes and improvements. The ones you are most likely to notice are listed below",
            },
        },
        features = {
            {
                -- With Where to Show in a Death Knight section of its own (retail only).
                module = "AuraBuff Reminders",
                retail = true,
                title  = "Missing Runeforge",
                desc   = "Turn the Death Knight's runeforge reminder off, or choose where it shows",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "DEATH KNIGHT", highlight = "Missing Runeforge" } or nil,
            },
            {
                -- Stance, in Self Buffs (WoW Forever warriors only; PR #4222).
                module = "AuraBuff Reminders",
                forever = true,
                title  = "Stance Reminder",
                desc   = "Reminds Warriors to go back to the stance of their main talent tree",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "SELF BUFFS", highlight = "Stance" } or nil,
            },
            {
                -- An entry of Tooltip Extras, and a dropdown on the Character Sheet card (WoW Forever only; PR #4164).
                module = "Blizzard Skins+",
                forever = true,
                title  = "Gear Score",
                desc   = "Show a Gear Score on player tooltips and on the character sheet",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD TOOLTIP", highlight = "Tooltip Extras" } or nil,
            },
            {
                -- Show Immune Indicator (global), on cooldown and utility bars (both clients; PR #4168).
                module = "Cooldown Manager",
                title  = "Immune Indicator",
                desc   = "Marks spells that can't be cast on your target's creature type",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars", section = "EXTRAS", highlight = "Show Immune Indicator (global)" },
            },
            {
                -- Weakened Soul Bar, in the Power Word: Shield icon's own menu on the CDM Bars page (WoW Forever Priests; PR #4191).
                module = "Cooldown Manager",
                forever = true,
                title  = "Weakened Soul Bar",
                desc   = "Power Word: Shield's icon shows when you can shield that person again",
                nav    = (EllesmereUI.IS_FOREVER == true) and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
            {
                -- Animation Style, and the cog of Max Icons, in Icon History (PR #4013).
                module = "Damage Meters",
                title  = "Shift Row and Center Row",
                desc   = "Icon History can move the whole row with every cast, and center a row that isn't full",
                nav    = { module = "EllesmereUIDamageMeters", page = "Spell History", section = "ICON HISTORY", highlight = "Animation Style" },
            },
            {
                -- Display, on Global Settings > General (PR #4227).
                module = "General",
                title  = "Confirm Button on Left",
                desc   = "Swaps the two buttons in EllesmereUI's popups, so that they sit as in Blizzard's own",
                nav    = { module = "_EUIGlobal", page = "General", section = "DISPLAY", highlight = "Confirm Button on Left" },
            },
            {
                -- On the Friendly tab, whose page is Friendly Plates (both clients; PR #4092).
                module = "Nameplates",
                title  = "Friendly NPC Style",
                desc   = "Give friendly NPCs a different nameplate style than players",
                nav    = { module = "EllesmereUINameplates", page = "Friendly Plates", section = "FRIENDLY NPCS", highlight = "Friendly NPC Style" },
            },
            {
                -- The cog of Auto-Accept Resurrection, in Extras (PR #4225).
                module = "Quality of Life",
                title  = "Auto Release in Battlegrounds",
                desc   = "Releases your spirit as soon as you die in a battleground",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "EXTRAS", highlight = "Auto-Accept Resurrection" },
            },
            {
                -- Enable Hyperthermia Helper, beside the Arcane Soul helper (Mages only; PR #4199).
                module = "Resource Bars",
                retail = true,
                title  = "Hyperthermia Helper",
                desc   = "Counts down to the Hyperthermia window for Sunfury Fire Mages, then shows how much of it is left",
                nav    = (EllesmereUI.IS_FOREVER ~= true) and { module = "EllesmereUIResourceBars", page = "Class, Power and Health Bars", section = "ARCANE SOUL / HYPERTHERMIA (SUNFURY)", highlight = "Enable Hyperthermia Helper" } or nil,
            },
        },
        fixes = {
            { module = "Action Bars", text = "Buttons keep their own mouseover look after you use Quick Keybind." },
            { module = "Action Bars", text = "In a vehicle with Blizzard's own vehicle bar, only that bar's Leave button shows after a fight." },
            { module = "AuraBuff Reminders", text = "Long names under reminder icons next to each other wrap onto a second line." },
            { module = "Bags", forever = true, text = "Group By Gear Slot puts wands, thrown weapons and relics under Ranged." },
            { module = "Blizzard Skins+", text = "Loot toasts for gold, honor and new mounts, pets, toys and appearances show their picture." },
            { module = "Blizzard Skins+", text = "Show As List opens every vendor at the top of its list, and the prices always line up." },
            { module = "Blizzard Skins+", text = "The auction house keeps its tab lit while an item is open." },
            { module = "Blizzard Skins+", text = "Names of toys and heirlooms you don't have yet are gray and easy to read." },
            { module = "Blizzard Skins+", text = "Reward names in the choice window are easy to read, and so are quests in progress with Blizzard Quest Styling." },
            { module = "Blizzard Skins+", text = "The calendar's side windows and the guild window's fifth tab match the rest of their window." },
            { module = "Blizzard Skins+", text = "Friends who are only in the Battle.net app show as In App in the friends list." },
            { module = "Blizzard Skins+", retail = true, text = "The character window stands beside Group Finder without getting in the way of other addons' panels there." },
            { module = "Blizzard Skins+", retail = true, text = "The inspect window's item level, track and enchant texts stay on the Character tab." },
            { module = "Blizzard Skins+", retail = true, text = "Remember Sign-Up Roles ticks your character's last roles again when the sign-up dialog opens." },
            { module = "Cooldown Manager", text = "Tracking Bars keep their fill inside the border." },
            { module = "Cooldown Manager", text = "Glow When Usable lights up the moment the cooldown ends." },
            { module = "Cooldown Manager", text = "Icons on an Overflow To bar show their proc glow too." },
            { module = "Cooldown Manager", text = "Mirror Key Presses also works for macros that use an item." },
            { module = "Cooldown Manager", text = "Focus Cast Sound also plays during the global cooldown and for empowered casts." },
            { module = "Cooldown Manager", forever = true, text = "Mirror Key Presses also shows on the icon of a spell whose other rank is on your action bar." },
            { module = "Damage Meters", text = "The death recap names falling, drowning, lava and other environmental damage." },
            { module = "Damage Meters", text = "Icon History no longer brings faded icons back with your first cast in a fight." },
            { module = "Data Bars", retail = true, text = "Items in Blizzard's bags stay usable after you open the bags from the Gold or Bags block, or from Quickdraw." },
            { module = "General", text = "In Unlock Mode, bars in Blizzard Style that you snap together keep their frames side by side." },
            { module = "General", text = "Undo in the settings only takes back its own change, so your other bars, Dark Mode overrides and linked settings stay as they are." },
            { module = "General", text = "Bar textures from SharedMedia addons show up in every list and on your bars, also when their addon loads later." },
            { module = "General", text = "The Escape menu always fits the buttons it shows." },
            { module = "General", text = "Every EllesmereUI popup has Cancel on the left and the confirm button on the right, also when you import a profile or pick specs." },
            { module = "General", retail = true, text = "Hide in Housing and Only Show in Housing react as you walk onto or off a plot." },
            { module = "Minimap", text = "A second middle-click closes the micro menu, and the zone name follows you during a fight too." },
            { module = "Minimap", text = "Visibility rules such as Instances or Mounted also work together with In Combat and Out of Combat." },
            { module = "Minimap", forever = true, text = "The middle-click micro menu has a Spellbook entry, and Talents always opens your talents." },
            { module = "Mythic+ Tools", retail = true, text = "The Mythic+ Timer keeps its place when the first death is counted." },
            { module = "Nameplates", text = "Always Show Nameplates keeps the choice you make in the game's options." },
            { module = "Nameplates", text = "Cast bars keep the same distance from the health bar on every nameplate." },
            { module = "Profiles", text = "Importing a profile asks first if your spec has a different one assigned." },
            { module = "Quality of Life", text = "Auto Open Containers opens lockboxes once they are unlocked." },
            { module = "Quest Tracker", text = "Auto Accept also works with quest givers inside dungeons." },
            { module = "Raid & Party Frames", text = "With Custom Order, Max Icons in the Buff Manager counts active buffs, and Spacing and Icons Per Row match the numbers you set." },
            { module = "Raid & Party Frames", text = "Debuffs keep the look of your spec or conditional override when a fight starts while the settings are open." },
            { module = "Raid & Party Frames", text = "HoverCast asks which click casting to use when another click-casting addon is on." },
            { module = "Raid & Party Frames", text = "Prioritize Class also orders your party in arenas and with Party Frames in Small Raids." },
            { module = "Raid & Party Frames", text = "Click to Edit Anything also works on the preview frames." },
            { module = "Resource Bars", text = "Show When Health Missing follows your health right away, on Unit Frames too." },
            { module = "Resource Bars", forever = true, text = "Channel ticks for Evocation, Tranquility and Health Funnel sit where the spell ticks." },
            { module = "Resource Bars", retail = true, text = "Smart Text on the Power Bar also shows the percentage for healers while Unit Frames is off." },
            { module = "Unit Frames", text = "Frames on Mouseover stay shown while you hover their buffs and debuffs." },
            { module = "Unit Frames", text = "The class resource stays in place during casts when your cast bar sits somewhere else." },
            { module = "Unit Frames", text = "Background opacity also works with Textured Background and with a background Gradient." },
            { module = "Unit Frames", text = "The pet frame always shows your pet's own health." },
            { module = "Unit Frames", retail = true, text = "Boss frames show the new boss's buffs and debuffs when a boss takes over a slot." },
            { module = "Localization", text = "Updated the Spanish and Korean translations and the Simplified Chinese name for hunter Aspects, and more texts show in your language, such as the keystone window, the XP block and Spell History." },
        },
    },
    {
        version = "10.2.9",
        thanks = true,
        heroes = {
            {
                -- The Compare & Import button on the Profiles page (both clients; PR #4171).
                module = "Profiles",
                title  = "Compare & Import",
                desc   = "Compare your profile with another one: the settings that differ are marked on every page, and a hover shows both values. Import just the ones you like, one at a time or several at once",
                nav    = { module = "_EUIProfiles", page = "Profiles" },
            },
        },
        features = {
            {
                -- Beside Quest XP Overlay on the XP Bar page (both clients; PR #4091).
                module = "Action Bars",
                title  = "Quest XP Overlay Texture",
                desc   = "Gives quest XP its own texture, like stripes or a thin line, while the XP bar keeps its look",
                nav    = { module = "EllesmereUIActionBars", page = "XP Bar", section = "DISPLAY", highlight = "Overlay Texture" },
            },
            {
                -- In the Pinned Items and Recent Items menus of the customization panel; the card opens its row (both clients; PR #3951).
                module = "Bags",
                title  = "Hide 'Hide' Button",
                desc   = "Takes the Hide link off the Pinned Items or Recent Items header, so you can't click it by accident (in the Customization panel)",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- On the Extras tab, whose page is General (both clients; PR #4131).
                module = "Nameplates",
                title  = "Max Buffs",
                desc   = "Choose how many buffs an enemy nameplate shows",
                nav    = { module = "EllesmereUINameplates", page = "General", section = "EXTRA AURA OPTIONS", highlight = "Max Buffs" },
            },
            {
                -- First row of the Filter Quests cog (both clients; PR #4150).
                module = "Quest Tracker",
                title  = "Show All Quests",
                desc   = "Lists every quest in your log in the EUI Quest Tracker, tracked or not (in the Filter Quests cog)",
                nav    = { module = "EllesmereUIQuestTracker", page = "EUI Quest Tracker", section = "TRACKING", highlight = "Filter Quests" },
            },
        },
        fixes = {
            { module = "Bags", text = "The Hide and Clear links on the Pinned Items and Recent Items headers show their full text in every language." },
            { module = "Cooldown Manager", text = "Icons keep the size you set when Edit Mode switches layouts." },
            { module = "Quest Tracker", text = "Achievements, Professions and the other section titles in the EUI Quest Tracker have their +/- on the far right, like the Quests title." },
            { module = "Quest Tracker", retail = true, text = "The quest list makes room for the scenario panel right away, even during a fight." },
            { module = "Quest Tracker", retail = true, text = "Find-group buttons stay on your quests inside scenarios, dungeons and delves." },
            { module = "Quest Tracker", retail = true, text = "The scenario panel keeps a little space from the left edge of a quest list you moved, and its title lines up with the Quests title." },
            { module = "Unit Frames", forever = true, text = "The pet happiness icon's feed menu also lists food in your reagent bag." },
            { module = "Localization", text = "Updated the Brazilian Portuguese, Korean and Traditional Chinese translations." },
        },
    },
    {
        version = "10.2.8",
        thanks = true,
        heroes = {},
        features = {
            {
                -- PvP Scoreboard card on Window Skins; Reskin Queue Popup and Reskin Capture Bars on Tooltips & Menus (both clients; PRs #4177 #4178 #4181).
                module = "Blizzard Skins+",
                title  = "A New Look for PvP",
                desc   = "The PvP scoreboard, queue popup and base capture bars can match your other windows, and the popup counts down the time left to accept",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" },
            },
            {
                -- With a cog, on Tooltips & Menus (both clients; PR #4136).
                module = "Blizzard Skins+",
                title  = "Reskin Loss of Control",
                desc   = "A clean look for the alert you get while stunned, silenced or feared, with a choice of layouts",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD BARS, POPUPS & BUTTONS", highlight = "Reskin Loss of Control" },
            },
            {
                -- On Tooltips & Menus (both clients; PR #4151).
                module = "Blizzard Skins+",
                title  = "Reskin Return to Graveyard",
                desc   = "The button you get as a ghost can match your popups",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD BARS, POPUPS & BUTTONS", highlight = "Reskin Return to Graveyard" },
            },
            {
                -- On Tooltips & Menus (both clients; PR #4188).
                module = "Blizzard Skins+",
                title  = "Popup Background",
                desc   = "Pick the background color and opacity of Blizzard's popups",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD POPUPS & MENUS", highlight = "Popup Background" },
            },
            {
                -- In the Reskin Widget Bars cog, on Tooltips & Menus (both clients; PR #4179).
                module = "Blizzard Skins+",
                title  = "Rounded Widget Bars",
                desc   = "Battleground scores, event bars and nameplate bars can have rounded corners",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD BARS, POPUPS & BUTTONS", highlight = "Reskin Widget Bars" },
            },
            {
                -- Under the LFG Menu card on Window Skins (retail; PR #4182).
                module = "Blizzard Skins+",
                retail = true,
                title  = "PvP Tab",
                desc   = "The LFG Menu skin now covers the inside of the PvP tab too",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- The Buffs bar's preview on CDM Bars (both clients).
                module = "Cooldown Manager",
                title  = "Sort Buffs Before You Learn Them",
                desc   = "The Buffs bar's preview also shows buffs you haven't learned yet, so you can sort them ahead of time",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars" },
            },
            {
                -- The Potions & Healthstone submenu of a bar's spell menu on CDM Bars (WoW Forever).
                module = "Cooldown Manager",
                forever = true,
                title  = "Bandages as an Icon",
                desc   = "Add Bandage from the Potions & Healthstone menu to see how many you have left and when you can bandage again",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
            {
                -- A column of the response buttons on Loot Council (both clients, the module ships off; PR #4210).
                module = "Simple Loot Council",
                enable = true,
                title  = "Require a Note",
                desc   = "Raiders have to write a note before they can pick the responses you choose",
                nav    = { module = "EllesmereUISimpleLootCouncil", page = "Loot Council" },
            },
        },
        fixes = {
            { module = "Chat", text = "Letters like g, j, p and y show in full on the bottom chat line." },
            { module = "Cooldown Manager", text = "Overflow To also works on a bar with spells that hide outside a form or stance." },
            { module = "General", forever = true, text = "The Heal Potion macro can use Discolored Healing Potions: tick the ranks you want in its menu." },
            { module = "Nameplates", text = "The click area of friendly players' nameplates matches their health bar." },
            { module = "Nameplates", retail = true, text = "Buff icons show their full style after an arena match." },
            { module = "Simple Loot Council", text = "The Upgrade tooltip opens beside its cell, like the Votes and Note tooltips." },
            { module = "Localization", text = "Updated the Brazilian Portuguese, Spanish, Korean, Simplified Chinese and Traditional Chinese translations." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.2.7",
        mini = true,
        features = {
            {
                -- In the Auto-Size to Fit cog, LAYOUT on the Bags page (both clients; PR #4207).
                module = "Bags",
                title  = "Fit Items Only",
                desc   = "The bag window is only as tall as your items need, and a longer category list scrolls (in the Auto-Size to Fit cog)",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "LAYOUT", highlight = "Auto-Size to Fit" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "Disable Tooltips works on the Pet Bar and the Stance Bar too." },
            { module = "Action Bars", text = "Out of Range Coloring on the Pet Bar gives an ability its normal color back as soon as it is in range again." },
            { module = "Bags", text = "The category list returns to the top once the window shows all of it, in the bank too." },
            { module = "Blizzard Skins+", text = "The skill-up chance in the professions window follows each skill point as you craft." },
            { module = "Blizzard Skins+", text = "The Skill Up panel in the professions window leaves room for an enchant's item slot." },
            { module = "Blizzard Skins+", retail = true, text = "The friends window's search box and status button show in your language, and the button changes color as you press it." },
            { module = "Forever Essentials", forever = true, text = "Sparkles tells you when the game's Enable Interact Key option is off, since herbs, ore and corpses need it." },
            { module = "General", text = "EllesmereUI's tooltips switch to their own font by themselves when the game is slow to load it after a fresh start." },
            { module = "Nameplates", retail = true, text = "The Execute Pulse Glow tooltip says that the glow follows your spec's execute." },
            { module = "Quickdraw", text = "Names in the Professions list show fully in your language." },
            { module = "Unit Frames", text = "Undo works on the first press after you open and close Edit Blacklist or Edit Tracked Auras." },
        },
    },
    {
        version = "10.2.6",
        thanks = true,
        heroes = {
            {
                -- The new Bags (delasteve's and lkshrk's reworks); Bank Display, DISPLAY on the Bank page (both clients).
                module = "Bags",
                title  = "The Bank Joins the Bags",
                desc   = "Your bank now has the same side list, displays, categories and customization as your bags, in a window of its own. Set up a category once and it counts for both",
                nav    = { module = "EllesmereUIBags", page = "Bank", section = "DISPLAY", highlight = "Bank Display" },
            },
            {
                -- A category's Rules in the Customization panel, which the Bags Customization row opens (both clients).
                module = "Bags",
                title  = "Smart Rules for Your Categories",
                desc   = "Your own categories can match all, any or none of several rules, with new conditions such as gear slot, equipment set and vendor price. You see how many items match, and Priority gives a category the first pick",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
        },
        features = {
            {
                -- A condition of a category's Rules in the Customization panel (retail).
                module = "Bags",
                retail = true,
                title  = "Upgrade Track Rule",
                desc   = "Rules can sort gear by its upgrade track, for example Hero and Myth",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" } or nil,
            },
            {
                -- In the Customization panel (both clients).
                module = "Bags",
                title  = "Group By and Headers",
                desc   = "Group items by category, expansion or gear slot, fold sections with a click, and choose where names, counts and icons show",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- Share... in a category's menu, Import Category in the Customization panel (both clients).
                module = "Bags",
                title  = "Share a Category",
                desc   = "Copy one of your own categories as text, and add another player's with Import Category",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- In the Customization panel and on the Bags page (both clients).
                module = "Bags",
                title  = "More Layout Options",
                desc   = "Show the + cells only while you drag or hold Shift, hide Recent Items while it is empty, or set only the width by hand and let the height adjust itself",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- Change Icon in a category's or group's menu (both clients).
                module = "Bags",
                title  = "Any Icon You Like",
                desc   = "Pick any icon the game offers for a category or a group",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- The buttons on an alt's bank bar; links to the option that shows it, LAYOUT on the Bags page (both clients).
                module = "Bags",
                title  = "Offline Bank Views",
                desc   = "Pick how an alt's bank shows right on its bar: all items, combined or by tab",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "LAYOUT", highlight = "Offline (Alt) Bags & Bank" },
            },
            {
                -- Under Top Bar Icons in the Customization panel (both clients; PR #4061).
                module = "Bags",
                title  = "Lock Item Positions",
                desc   = "Keep items such as your Hearthstone in their bag slots when you sort (under Top Bar Icons in the Customization panel, then click the anchor)",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- The Friends List card on the Window Skins page (retail; a module of its own before).
                module = "Blizzard Skins+",
                retail = true,
                title  = "Friends List",
                desc   = "Friends List is part of Blizzard Skins+ now, as a card on the Window Skins page. Your settings came along, and all your profiles share them",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIBlizzardSkin", page = "Blizzard Window Skins" } or nil,
            },
            {
                -- The Potions & Healthstone submenu of a bar's spell menu on the CDM Bars page (WoW Forever; PR #4165).
                module = "Cooldown Manager",
                forever = true,
                title  = "All Potions as Icons",
                desc   = "The Potions & Healthstone menu lists every potion, from protection potions to Spellblasting, Frenzy and Mender's Potion",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
            {
                -- An entry of a spell's right-click menu on the CDM Bars page (both clients; PR #4169).
                module = "Cooldown Manager",
                title  = "Replace with Buff for Custom Spells",
                desc   = "Spells you added by Custom Spell ID can show a buff or debuff in their place while it is active",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars" },
            },
            {
                -- A choice of EUI Options Language, DISPLAY on Global Settings > General (English clients; PR #4176).
                module = "General",
                title  = "Ukrainian",
                desc   = "EUI Options Language offers Ukrainian on English game clients",
                nav    = { module = "_EUIGlobal", page = "General", section = "DISPLAY", highlight = "EUI Options Language" },
            },
            {
                -- In the Macro Factory card at the top of the QoL page (WoW Forever; PR #4165).
                module = "General",
                forever = true,
                title  = "Combat Potion Macros",
                desc   = "The Macro Factory makes macros for Spellblasting, Frenzy and Mender's Potion that use the best one you carry",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIQoL", page = "QoL" } or nil,
            },
            {
                -- APPLICANT LIST on the Premade Search page (retail; PR #4148).
                module = "Group Finder",
                retail = true,
                title  = "Applicant Icon Position",
                desc   = "Show the leaver icon and the friend, guild and recent ally icon before or after an applicant's name",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIGroupFinder", page = "Premade Search", section = "APPLICANT LIST", highlight = "Applicant Icon Position" } or nil,
            },
            {
                -- APPLICANT LIST on the Premade Search page (retail; PR #4149).
                module = "Group Finder",
                retail = true,
                title  = "Group Marker",
                desc   = "Join applicants who signed up together with a branch or a bracket, and show the group's size after the leader's name with Group Icon",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIGroupFinder", page = "Premade Search", section = "APPLICANT LIST", highlight = "Group Marker" } or nil,
            },
            {
                -- In the cog on Members in Tooltip, RESULTS LIST on the Premade Search page (retail; PR #4189).
                module = "Group Finder",
                retail = true,
                title  = "Member Style",
                desc   = "A group's tooltip can show each member's class and spec as text, a spec icon or a class icon (the cog on Members in Tooltip)",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIGroupFinder", page = "Premade Search", section = "RESULTS LIST", highlight = "Members in Tooltip" } or nil,
            },
            {
                -- A right-click on a dungeon square in the group window itself; links to the module's page (both clients; PR #4190).
                module = "Group Finder",
                title  = "Remove a Dungeon",
                desc   = "Right-click a dungeon in the filter to remove it and keep all the others",
                nav    = { module = "EllesmereUIGroupFinder", page = "Premade Search" },
            },
        },
        fixes = {
            { module = "Action Bars", text = "Solid Color for Highlight Type and Pushed Type, and Item Rank, show on your bars as soon as you change them." },
            { module = "Action Bars", text = "Item quality icons, Hide Charge Count at 0 and Charge Numbers follow the action bar page you are on." },
            { module = "Action Bars", text = "The One Button Assist ring moves along when you drag the action to another button." },
            { module = "Action Bars", text = "Show During Drag also brings up a hidden bar for items, flyouts and equipment sets." },
            { module = "Action Bars", text = "Out of Range Coloring works on the Pet Bar too." },
            { module = "Action Bars", retail = true, text = "The Extra Action Button's key text follows a changed keybind right away." },
            { module = "Action Bars", forever = true, text = "Show When Spellbook Is Open works with the Classic Spellbook." },
            { module = "AuraBuff Reminders", text = "Food and potion reminders also show while you have no buffs at all." },
            { module = "AuraBuff Reminders", text = "The Weapon Enhancement reminder offers each hand only what goes on its weapon." },
            { module = "AuraBuff Reminders", retail = true, text = "Talent Reminders step aside once a Mythic+ key starts, and show right after a corpse run, a vehicle or a flight." },
            { module = "AuraBuff Reminders", retail = true, text = "The Paladin Rite reminder also shows while your weapon carries an oil." },
            { module = "AuraBuff Reminders", forever = true, text = "The set you wore before riding also comes back when you dismount after a /reload." },
            { module = "AuraBuff Reminders", forever = true, text = "Weapon Stones and Oils reminders stay hidden in battlegrounds, like the other consumables." },
            { module = "Bags", text = "Items have the same gap on the left and on the right in the Grid and Compact displays." },
            { module = "Bags", text = "Splitting a merged stack works on the whole stack you see, and split stacks stay out of Recent Items." },
            { module = "Bags", text = "Items of a category you turn off go to the next category that fits them." },
            { module = "Bags", text = "Sell Junk and Auto Sell Junk leave gray items alone that you or a rule sorted into your own category. A rule that asks for Poor quality still sells them." },
            { module = "Bags", text = "With an item on your cursor, Escape puts it back first and your bags stay open." },
            { module = "Bags", text = "You can drop an item anywhere on the free space of the bank window." },
            { module = "Bags", text = "In a narrow window, the icons at the top keep clear of the title buttons." },
            { module = "Bags", text = "With the game's Colorblind Mode on, gold in the bags shows its letter, and other gold amounts show letters in place of coin icons." },
            { module = "Bags", text = "The list in the Customization panel uses the panel's full height." },
            { module = "Bags", retail = true, text = "While you search, the other bank's rows show how many items match there." },
            { module = "Bags", forever = true, text = "In the bronze window style, the Customization brush is a larger icon beside the search box, the Customization panel's title and search box line up, and the top bar runs evenly up to the portrait." },
            { module = "Bags", forever = true, text = "Lockbox Marks go by your real lockpicking skill." },
            { module = "Blizzard Skins+", text = "Reskinned popups show Blizzard's yellow warning icon and their countdown bar." },
            { module = "Blizzard Skins+", text = "The You Won toast shows the dice or coin beside the roll number." },
            { module = "Blizzard Skins+", text = "The tooltip's health strip keeps its class color while the health changes." },
            { module = "Blizzard Skins+", text = "With Reskin Widget Bars on, bars at 0, such as a battleground score, start out unfilled, and the right-hand score bar fills from the right." },
            { module = "Blizzard Skins+", retail = true, text = "The open Character Sheet follows changes of armor and maximum health right away, and a new title joins the Titles list at once." },
            { module = "Blizzard Skins+", retail = true, text = "The Skyriding HUD also shows in flight forms that are not mounts, such as an Evoker's Soar." },
            { module = "Blizzard Skins+", retail = true, text = "The friends window's Invite Friend search results match what each row shows, and its Quick Join tab scrolls when the list is longer than the window." },
            { module = "Chat", text = "Chat uses less performance when its window is full of messages." },
            { module = "Chat", text = "Web addresses are linked whole, also in brackets, raid warnings and community channels." },
            { module = "Chat", text = "A whisper conversation you moved to its own window stays there after a loading screen." },
            { module = "Chat", text = "Remember Last Chat Lines records from the moment you turn it on or switch to a profile that has it on." },
            { module = "Chat", text = "Use Letters covers LocalDefense, WorldDefense and LookingForGroup, and each channel keeps its own letter whatever its number." },
            { module = "Chat", text = "Copy Chat includes the friend's name on Battle.net whispers." },
            { module = "Chat", text = "Tab Height moves the panel and the sidebar icons at once, and tabs that sync with the panel's border match its color exactly." },
            { module = "Cooldown Manager", text = "Tracking Bars show their Stack Threshold colors in dungeon and raid fights with Max Stacks off too, for up to two thresholds per bar." },
            { module = "Cooldown Manager", text = "Tracking Bar groups keep their place and anchor when you switch Global Group, or delete or move out their first bar." },
            { module = "Cooldown Manager", text = "Glow at Stacks and Bar Glows' At Stacks follow the stack count right after a dungeon or raid fight." },
            { module = "Cooldown Manager", text = "The Buff Glow shows as soon as the buff's icon appears." },
            { module = "Cooldown Manager", text = "A bar's background goes away together with its last icon." },
            { module = "Damage Meters", text = "The Deaths list shows the newest deaths when there are more than 40, and keeps its times when you are battle resurrected." },
            { module = "Damage Meters", text = "The Deaths list tells a hunter's Feign Death from a real death." },
            { module = "Damage Meters", text = "The Combat Timer ends with the pull when you leave it by Feign Death, and after a boss kill while a groupmate is still in combat." },
            { module = "Damage Meters", text = "A Combat Timer anchored in Unlock Mode stays where you Shift-drag it and respects Lock Position & Disable Click, and one that follows the meter window keeps following it after a click." },
            { module = "Damage Meters", text = "A window goes back to its Current or Overall view after a reset, and stays put when you type in a new width or height." },
            { module = "Damage Meters", text = "Picking a meter type in the header menu closes the home page and shows the list." },
            { module = "Data Bars", text = "The XP bar's rested part keeps up while you rest, and its tooltip follows the right-click switch to Reputation." },
            { module = "Data Bars", text = "Element Options in Unlock Mode opens the bar you clicked." },
            { module = "Forever Essentials", forever = true, text = "Fishing Mode puts your gear and weapons back on when you end it, or a fight starts, with the fishing line still out." },
            { module = "Forever Essentials", forever = true, text = "Fishing Mode keeps working after you rename its equipment set, and a volume you change while fishing stays afterwards." },
            { module = "Forever Essentials", forever = true, text = "Sync Action Bars keeps the right macro when an account and a character macro share a name." },
            { module = "Forever Essentials", forever = true, text = "The Swing Timer follows a weapon swap right away." },
            { module = "Forever Essentials", forever = true, text = "Opening Classic Talents takes the Unspent Talents Alert off the screen." },
            { module = "General", text = "Settings search results lead to the exact setting, also at the very top of a page or when two sections share a name." },
            { module = "General", text = "Undo covers more settings, such as the spell check boxes in AuraBuff Reminders, Name Format and Icon Shape." },
            { module = "General", text = "Class Colored borders, Data Bars texts and target arrows use the class color you picked in Colors, and a new pick shows right away." },
            { module = "General", text = "The color picker takes a pasted color code with its # in front." },
            { module = "General", text = "Switching to a profile with another Game Text Scale, Apply to All Game Text or Boss Frame Source offers the reload it needs." },
            { module = "General", text = "Modules, buff icons and the XP bar you turn on in the setup wizard take the style you pick there." },
            { module = "General", text = "Open lists and menus close together with their window." },
            { module = "General", text = "The first-time tips for CDM Bars and Unlock Mode fit their text in every language and font." },
            { module = "General", text = "With the Blizzard Default font, EllesmereUI shown in Russian, Korean or Chinese on an English game client uses a font that has those letters." },
            { module = "General", text = "The Macro Factory tells you when all account macro slots are in use." },
            { module = "General", text = "A middle-click on EllesmereUI's minimap button opens its setting, so the button no longer disappears by accident." },
            { module = "Group Finder", retail = true, text = "Party Fit follows your role when you change your spec." },
            { module = "Group Finder", retail = true, text = "A group that declined you keeps showing as Declined after a new search, and leaves the list right away with Not Declined on." },
            { module = "Group Finder", retail = true, text = "Colored Group Names marks only groups that are new since your last results." },
            { module = "Group Finder", retail = true, text = "The results list says when a search is still running or the server did not answer." },
            { module = "Group Finder", retail = true, text = "Group tooltips keep working when a key or a boss fight starts while the results list is open." },
            { module = "Group Finder", forever = true, text = "The list says when your picks match none of the groups found, and your own row has a button to take your listing down." },
            { module = "Minimap", text = "The Friends Online tooltip lists every friend who is online, also when two of them share a character name." },
            { module = "Minimap", text = "The calendar button shows the same day as the calendar." },
            { module = "Minimap", retail = true, text = "Show Instance Difficulty as Text also works in Story raids, and unticking Crafting Order hides its icon right away." },
            { module = "Mythic+ Tools", retail = true, text = "The death tooltip lists each death under the right name, also after a reload in a key." },
            { module = "Nameplates", text = "Friendly NPCs show their subtitle, and bosses and elites their own bar color, the first time you meet them." },
            { module = "Nameplates", text = "Enemies return to their out-of-combat color as soon as they leave combat." },
            { module = "Nameplates", text = "Color Casting Enemies also colors normal and trivial enemies that use mana." },
            { module = "Nameplates", text = "Debuff Coloring's Color Border colors your target's whole border, also when it has its own border size." },
            { module = "Profiles", text = "Exported profiles bring along the Crosshair, the Rested Indicator and the Quality of Life alerts as you see them." },
            { module = "Quality of Life", text = "Auto Open Containers also waits while the guild bank or a trade window is open." },
            { module = "Quality of Life", text = "Auto Repair always names who really paid." },
            { module = "Quality of Life", text = "Potion Ready keeps working when one rank of a potion runs out and you still carry another." },
            { module = "Quality of Life", text = "A window moved with Ctrl opens at its own place again after you close it." },
            { module = "Quality of Life", text = "Raid Tools shows its marker buttons at full strength to every party member." },
            { module = "Quest Tracker", text = "The EllesmereUI quest tracker shows how much gold a quest still asks for, and when a finished quest can be completed with a click." },
            { module = "Quest Tracker", text = "Quest Item Hotkey uses the item of a quest you are tracking and have not finished." },
            { module = "Quest Tracker", text = "Blizzard's quest tracker hides its header when nothing is tracked." },
            { module = "Quest Tracker", text = "The quest tracker stays hidden through a /reload during a raid boss fight." },
            { module = "Raid & Party Frames", text = "Your own power bar, the Healer Mana Display and the tank frames follow a spec change right away." },
            { module = "Raid & Party Frames", text = "The Combat, In Other Phase and In Other Party icons follow teammates in arenas and small raids too." },
            { module = "Raid & Party Frames", text = "Click Casting works on the party frames' Target frames, and Trigger Bindings on Down also applies to Cast On Mouseover bindings." },
            { module = "Raid & Party Frames", text = "Click Casting's conflict mark covers presets, Target Unit, Context Menu and macros too, and only bindings that can apply together." },
            { module = "Raid & Party Frames", text = "The Buff Manager's page and preview follow edits in the filter editor right away." },
            { module = "Raid & Party Frames", text = "The Buff and Debuff Manager pages work as usual after you turn Textured Background off." },
            { module = "Resource Bars", text = "Color bands and thresholds set to Up to or From also work on the Whirlwind, Sweeping Strikes and soul fragment bars, and in Enhancement's five bar style." },
            { module = "Resource Bars", text = "The Ironfur bar's threshold follows its Direction setting." },
            { module = "Unit Frames", text = "The power bar of enemies with mana keeps your Bar Background color." },
            { module = "Unit Frames", text = "The focus cast bar's spell name, duration and spell target settings show right away." },
            { module = "Unit Frames", text = "The leader and assistant icon stays on your player frame while you ride a vehicle." },
            { module = "Unit Frames", text = "Target of Target and Focus Target portraits show the unit as soon as it is back in view." },
            { module = "Unit Frames", text = "Applying a text or a border style to other frames takes its Name Format, separator and gradient along." },
            { module = "Unit Frames", retail = true, text = "Cast bars show an Evoker's empower stage marks only on that Evoker's casts." },
            { module = "Unlock Mode", text = "Leaving Unlock Mode without saving also puts back the chat's Relative to Screen and reminder rows that grow to one side." },
            { module = "Localization", text = "Updated the Spanish, Brazilian Portuguese, Korean and Traditional Chinese translations." },
        },
    },
    {
        version = "10.2.5",
        thanks = true,
        heroes = {
            {
                -- The audit of the whole suite, so the card is static (both clients).
                module = "General",
                title  = "Our Biggest Health Check Yet",
                desc   = "We went through every module of EllesmereUI in detail and made more than 600 fixes and improvements, most of them small things you may never have noticed",
            },
            {
                -- Many small changes in several modules, so the card is static (both clients).
                module = "General",
                title  = "Performance Improvements",
                desc   = "Cooldown Manager, Resource Bars, Data Bars, cast bars and alerts do less work in combat, when your group changes, and while they are hidden or turned off",
            },
        },
        features = {
            {
                -- In the cog on Number of Rows, LAYOUT on the Bar Display page (both clients; PR #4162).
                module = "Action Bars",
                title  = "Flyout Direction",
                desc   = "Pick which side a spell flyout opens to, such as your portals or Call Pet, for each action bar (the cog on Number of Rows)",
                nav    = { module = "EllesmereUIActionBars", page = "Bar Display", section = "LAYOUT", highlight = "Number of Rows" },
            },
            {
                -- The Reskin Queue Status Button row in BLIZZARD BARS, POPUPS & BUTTONS on the Tooltips & Menus page (both clients; PR #4088).
                module = "Blizzard Skins+",
                title  = "Reskin Queue Status Button",
                desc   = "Swap Blizzard's queue eye for a plain icon in a box, with its own size, colors, border and Corner Radius",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD BARS, POPUPS & BUTTONS", highlight = "Reskin Queue Status Button" },
            },
            {
                -- The Dual Spec entry of a spell's right-click menu on the CDM Bars page (WoW Forever; PR #4076).
                module = "Cooldown Manager",
                forever = true,
                title  = "Dual Spec per Spell",
                desc   = "Right-click a spell on a bar to show it in both of your specs, or only in the primary or secondary one",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "CDM Bars" } or nil,
            },
            {
                -- A row of the Durability block's settings on the DataBars page (both clients; PR #4078).
                module = "Data Bars",
                title  = "Show Repair Cost",
                desc   = "The Durability block can show in its tooltip what repairing your equipped gear costs",
                nav    = { module = "EllesmereUIDataBars", page = "DataBars" },
            },
            {
                -- A row in every Visibility dropdown, so the card is static (retail; PR #4133).
                module = "General",
                retail = true,
                title  = "Mythic+ in Visibility",
                desc   = "Every Visibility dropdown has a Mythic+ row, to show or hide something from the start of a key until you leave the dungeon",
            },
            {
                -- In the cog on Border Size, DISPLAY on the Minimap page (both clients; PR #4084).
                module = "Minimap",
                title  = "Corner Radius",
                desc   = "Round the corners of a square or rectangular minimap, each corner on its own (the cog on Border Size)",
                nav    = { module = "EllesmereUIMinimap", page = "Minimap", section = "DISPLAY", highlight = "Border Size" },
            },
            {
                -- In the cog on Scale Target Nameplate, TARGET on the Target, Focus & Hover page (both clients; PR #4137).
                module = "Nameplates",
                title  = "Animate Scale Changes",
                desc   = "Turn it off in the Scale Target Nameplate cog to have nameplates take a new size at once, for example when you change targets",
                nav    = { module = "EllesmereUINameplates", page = "Target, Focus & Hover", section = "TARGET", highlight = "Scale Target Nameplate" },
            },
            {
                -- No row of its own: Custom Text tags, picked from a slot in CORE TEXT POSITIONS on the Display page (both clients; PR #4096).
                module = "Nameplates",
                title  = "Elite and Rare Tags",
                desc   = "Custom Text can show Elite, Rare or Rare Elite, or just +, R and R+, in the color of the level beside it, and Unit Frames texts take [level:diff] too",
                nav    = { module = "EllesmereUINameplates", page = "Display", section = "CORE TEXT POSITIONS" },
            },
            {
                -- Asked once at the spec change; the choice is a toggle of Global Settings > General (both clients).
                module = "Profiles",
                title  = "Go Back to Your Last Profile",
                desc   = "Moving to a spec with no assigned profile asks once whether to go back to your last unassigned profile or stay; change your answer on the Profiles page",
                nav    = { module = "_EUIGlobal", page = "General", section = "PROFILES & BACKUPS", highlight = "Go Back to Last Unassigned Profile" },
            },
            {
                -- BUFFS AND DEBUFFS on the Mini Frames page, with Target of Target selected (both clients; PR #4123).
                module = "Unit Frames",
                title  = "Buffs and Debuffs on More Frames",
                desc   = "Target of Target and Focus Target can show buffs and debuffs, with the same options as the Pet frame",
                nav    = { module = "EllesmereUIUnitFrames", page = "Mini Frames", section = "BUFFS AND DEBUFFS", highlight = "Buffs Location",
                           preSelect = function()
                               if EllesmereUI._setMiniUnit then EllesmereUI._setMiniUnit("targettarget") end
                               EllesmereUI._pendingMiniSelect = "targettarget"
                           end },
            },
        },
        fixes = {
            { module = "Action Bars", text = "Border Size None stays borderless after you drag a spell, and custom button shapes show only their own border." },
            { module = "Action Bars", text = "The Stance and Pet Bars match the size you set in Unlock Mode." },
            { module = "Action Bars", text = "Bars with Hide: Mounted or Show: Target follow a dismount or a new target during a fight." },
            { module = "Action Bars", text = "The XP bar's Quest XP Overlay now starts where your XP ends, with completed and incomplete quests each in their own color, and the preview follows Completed Quests Only." },
            { module = "Action Bars", text = "A custom keybind text color stays after Modifier Paging, and when a target comes back into range." },
            { module = "Action Bars", text = "A Mouseover bar that an override sets to Always stays shown after you drag a spell." },
            { module = "Action Bars", text = "The Border Pushed Type also shows when you click a button with the mouse." },
            { module = "Action Bars", text = "The Micro Menu Bar and Bag Bar follow In Combat and Out of Combat with Blizzard's data bars too." },
            { module = "Action Bars", text = "Blizzard Icon Background and its Opacity show on your bars right away." },
            { module = "Action Bars", forever = true, text = "Druids can pick a page for Moonkin Form too, like for their other forms." },
            { module = "AuraBuff Reminders", text = "Reminders always come back after you land from a flight." },
            { module = "AuraBuff Reminders", retail = true, text = "Passive Pet and Wrong Demon now work independently of Missing Pet, and the Beacon icons follow the main AuraBuff Reminders switch and the Auras section's Where to Show." },
            { module = "AuraBuff Reminders", retail = true, text = "Show Below also reminds you in a group when your own raid buff is about to run out, and covers your own Earth Shield and Emerald Coach's Whistle." },
            { module = "AuraBuff Reminders", retail = true, text = "Clicking a reminder for a buff meant for an ally casts it on your friendly target." },
            { module = "AuraBuff Reminders", forever = true, text = "The Loadout Manager's Riding set also comes off when you dismount inside an instance." },
            { module = "Bags", text = "Set items stay in view when Item Set Gear is hidden on a character." },
            { module = "Bags", text = "Category groups keep their color and item order when you rename them, the open group stays open while you change its categories, and the Customization panel shows your changes at once." },
            { module = "Bags", text = "New and imported categories hold only their own items, and Duplicate works for every category." },
            { module = "Bags", text = "Every item shows when you first open your bags during a fight." },
            { module = "Bags", text = "Protected Items also stay in your bags when a sale moves them under your mouse, and a middle-click can unpin them at a vendor." },
            { module = "Bags", text = "A recipe you can still learn keeps its normal color, also when you already own the mount or toy it makes." },
            { module = "Bags", text = "Dropping a group's first category on the group's own header keeps it in the group." },
            { module = "Bags", text = "Auto Sell Junk keeps every pinned gray item, and Shift and Ctrl right-clicks work on stacks while a bank tab is open." },
            { module = "Bags", retail = true, text = "Pinning an item works at every Window Scale, and the bank returns to your own view after a visit to a portable warband bank." },
            { module = "Bags", retail = true, text = "Right-click deposits, Sort Items and dimming follow the bank view on screen, and items stay in your bags when the warbank view is full." },
            { module = "Bags", forever = true, text = "Lockbox Marks show red on boxes your lockpicking can't open yet." },
            { module = "Bags", forever = true, text = "With the Gamepad interface style, a chat line and a note on the options pages say that Blizzard's own bags are in use." },
            { module = "Blizzard Skins+", text = "The loot window shows your loot from the top, also when some of its slots are already empty." },
            { module = "Blizzard Skins+", text = "The Auction House and crafting order price boxes show their coin icons, and column headers show the sort arrow." },
            { module = "Blizzard Skins+", text = "The Guild window has a cleaner look when it opens minimized, and the World Map's breadcrumb bar stays in place when you maximize or minimize the map." },
            { module = "Blizzard Skins+", text = "Flag/Hide Owned Items includes cosmetics you own, and counts a recipe as owned once you have learned it." },
            { module = "Blizzard Skins+", text = "The tooltip's Unit Target line also works in dungeons and raids." },
            { module = "Blizzard Skins+", text = "The Character Sheet shows open sockets right away, and the Inspect window has the same border as the Character Sheet." },
            { module = "Blizzard Skins+", text = "Suggested Players in the quest window has the same color as the text around it." },
            { module = "Blizzard Skins+", retail = true, text = "The Character Sheet finds better items in your bags more reliably." },
            { module = "Blizzard Skins+", retail = true, text = "The Character Sheet keeps your slot text and stat section choices when you change tabs, and its main stat tooltip follows your spec." },
            { module = "Blizzard Skins+", retail = true, text = "The option lists of the Delves companion window match the rest of the window." },
            { module = "Chat", text = "Lines of a player you reported stay hidden after a loading screen." },
            { module = "Chat", text = "Copy Chat shows every line in its own color." },
            { module = "Chat", text = "Switching profiles applies the chat's font size, timestamps and shortened channel names right away." },
            { module = "Chat", text = "Remembered chat lines come back in the windows that showed them, text emotes included, and Max Lines to Keep brings back more than 128 lines." },
            { module = "Chat", text = "Battle.net whispers show once after a loading screen." },
            { module = "Chat", text = "With Sync Border with Chat Panel on, the selected tab has the panel's border like the other tabs." },
            { module = "Click to Edit Anything", text = "Clicking a party frame piece that follows the raid settings opens the Raid tab." },
            { module = "Cooldown Manager", text = "Glow at Stacks stays right on its icon in dungeons and raids, also on an overflow bar." },
            { module = "Cooldown Manager", text = "Glow at Stacks and the At Stacks glows also count your debuffs on the target in dungeons and raids." },
            { module = "Cooldown Manager", text = "Icons past Max Icons keep the settings of their own bar while they show on the overflow bar." },
            { module = "Cooldown Manager", text = "Trinket icons refresh right away when you swap to a passive trinket, and an icon that takes Swiftmend's place shows its own tint." },
            { module = "Cooldown Manager", text = "Buff Glows on icons follow a new color, style, bar or profile right away, and Only In Combat Bar Glows start and end with the fight." },
            { module = "Cooldown Manager", text = "Custom buffs stay on their bar after a talent change, and the first spell on an empty FocusKick bar shows right away." },
            { module = "Cooldown Manager", text = "A Stack Based Tracking Bar also shows its first stack inside instances." },
            { module = "Cooldown Manager", text = "Stack Threshold colors on Tracking Bars follow a spell's charges during a fight too, and the time on cooldown bars always looks the same, like 2:05." },
            { module = "Cooldown Manager", text = "Repopulate from Blizzard CDM brings back a Healthstone or potion you had removed." },
            { module = "Cooldown Manager", text = "Deleting a Tracking Bar on one spec leaves what is anchored to Tracking Bars on your other specs as it is." },
            { module = "Cooldown Manager", text = "An extra Buffs bar's list grays out buffs that a Cooldowns or Utility bar already holds." },
            { module = "Cooldown Manager", retail = true, text = "Bloodlust and Time Spiral icons also work with Use Blizzard CDM Bars on." },
            { module = "Cooldown Manager", retail = true, text = "A Custom Spell ID buff that keeps its place still shows after a PvP talent replaces its spell." },
            { module = "Cooldown Manager", retail = true, text = "Item icons still on cooldown after a raid boss, or as a Mythic+ key starts, show it again on their own." },
            { module = "Cooldown Manager", forever = true, text = "In Defensive Stance, a Warrior's Execute glow with Show Regardless of Form/Stance follows your target's health." },
            { module = "Cooldown Manager", forever = true, text = "Arcane Blast Tracking Bars, buff icons and glows follow the way Blizzard now lists the buff." },
            { module = "Cooldown Manager", forever = true, text = "Dual Spec choices apply as soon as you change profile." },
            { module = "Cooldown Manager", forever = true, text = "Soulstone and other item icons keep showing their cooldown after a raid boss." },
            { module = "Damage Meters", text = "Breakdowns always open at their first row with a cleaner layout, and custom text colors and Bar History colors show right away." },
            { module = "Damage Meters", text = "The Combat Timer stays with the top or bottom meter window it is anchored to." },
            { module = "Damage Meters", text = "Windows stay where you put them after you resize or drag them, and a click on the title bar keeps a window's anchor." },
            { module = "Damage Meters", text = "Your pinned row follows the Left Text and Right Text colors." },
            { module = "Damage Meters", retail = true, text = "Your death shows in the Deaths window after an earlier Feign Death." },
            { module = "Data Bars", text = "Blocks use the new profile's settings right after a profile switch, bars set to Always stay in view, and bars that come up during a fight show all their blocks." },
            { module = "Data Bars", text = "The Micro Menu's friends tooltip shows current zones, and a block gets the room it needs when you change its Content Scale." },
            { module = "Data Bars", retail = true, text = "The XP / Reputation block shows paragon progress, and a capped Exalted faction shows as full." },
            { module = "Forever Essentials", forever = true, text = "Dragging a spell out of the Classic Spellbook only moves it, without casting it." },
            { module = "Forever Essentials", forever = true, text = "Restock at Vendors counts biscuits, holiday drinks and crafted ammo in your bags, and its new Best Rank Only option skips low-level water and ammo." },
            { module = "Forever Essentials", forever = true, text = "Sparkles also show on herbs, ore and corpses when another addon draws your nameplates." },
            { module = "Forever Essentials", forever = true, text = "The Gold per Hour Tracker's reset button is now an icon, so the coins keep their room on a narrow Loot Feed." },
            { module = "Forever Essentials", forever = true, text = "Fishing Mode puts back exactly the gear you wore, Reel In works as soon as you turn it on, and Double-Click to Cast keeps its automatic lure between sessions." },
            { module = "Forever Essentials", forever = true, text = "Shorten Equip Lines also works in French and Portuguese." },
            { module = "Forever Essentials", forever = true, text = "The Junk Items window leaves pinned items out." },
            { module = "Friends", text = "Friends who are away or busy in the game show the matching status, and Add Friend and Send Message stay available when you switch tabs." },
            { module = "Friends", text = "The region icon shows for every friend playing in another region, whatever realm they are on." },
            { module = "General", text = "Elements set to Mouseover stay shown while you hover them, and follow conditions such as Hide when Mounted." },
            { module = "General", text = "Out of Combat bars and frames also show after you die during a fight." },
            { module = "General", text = "Apply to All links copy exactly the setting they name and leave the other settings of each bar or frame as they are." },
            { module = "General", text = "The Multiple menu of the Apply to links looks crisp at every Window Scale." },
            { module = "General", text = "The settings window shows a faint emblem of your class behind the module list." },
            { module = "General", text = "Fonts from a SharedMedia addon show on nameplates right after you start the game." },
            { module = "General", text = "Undo in the settings covers many more changes, and goes back one step at a time in the order you made them." },
            { module = "General", text = "Settings previews match the game more closely in Unit Frames, Raid & Party Frames, Nameplates, Resource Bars and Data Bars, and end when you close the settings or open another page." },
            { module = "General", text = "Resetting a module now also covers the Minimap's size and position, the Skyriding HUD, Movement Alert, Raid Tools, the Shifter and the Bags category groups." },
            { module = "General", text = "Search results and links in the settings open the right section and keep the unit or bar you selected." },
            { module = "General", text = "Every settings page opens with its current values, and Escape in a text box discards what you typed." },
            { module = "General", text = "Boxes for typing in the settings close when combat closes the settings, so your ability keys work right away." },
            { module = "General", text = "Elements set to In Combat or Out of Combat stay right after a /reload during a fight." },
            { module = "General", text = "Soft and Pixels keep your Border Size and Border Color changes, and Clean shows as In Use when you pick it in the setup wizard." },
            { module = "General", text = "Resetting a module also resets the game's own settings on its pages, and resetting Global Settings covers its General page too." },
            { module = "General", forever = true, text = "Druid Cat abilities, out-of-range warnings and Spell History work with macros that use /cancelform and Cat Form." },
            { module = "Group Finder", retail = true, text = "Saved dungeon and boss picks adjust to the current season." },
            { module = "Group Finder", retail = true, text = "The M+ Applications bar shows only with the group search, and Hide Applicant Info covers your group's title in more cases." },
            { module = "Group Finder", retail = true, text = "The results list's tooltip follows the group under your mouse, and a pending sign-up always shows its time left." },
            { module = "Group Finder", retail = true, text = "Raider.IO profiles beside an applicant follow Shift, Ctrl and Alt smoothly." },
            { module = "Group Finder", retail = true, text = "The Premade Groups title keeps its font style when you turn Show Applications in Group Finder off." },
            { module = "Group Finder", retail = true, text = "Quick Signup keeps your PvP roles, and leaves the role check to you while no role is saved." },
            { module = "Group Finder", retail = true, text = "Reset Filters clears the tab you are on, expression included, and leaves the other tab as it is." },
            { module = "Group Finder", retail = true, text = "Region and language picks filter the Dungeons and Raids tabs only, so Delves and quest lists show every group." },
            { module = "Minimap", text = "Addon buttons show and hide as their addon asks, both on the button row and in the group." },
            { module = "Minimap", text = "Zone Text Style on None also hides the bar above the round minimap." },
            { module = "Minimap", text = "Addon buttons you move into another addon's frame show there, and join the group again when they return to the minimap." },
            { module = "Mythic+ Tools", retail = true, text = "The +2 / +3 times also show with Show Timer Bar off, and Cast Bars fill every free slot with a waiting cast." },
            { module = "Mythic+ Tools", retail = true, text = "The Kick Tracker stays right when someone leaves the group during a fight." },
            { module = "Mythic+ Tools", retail = true, text = "The /keys window and the portal lists show teleport cooldowns during a key too." },
            { module = "Nameplates", text = "Cast bar, friendly name and NPC name settings apply to every nameplate right away." },
            { module = "Nameplates", text = "Auras show more reliably on enemy plates in large pulls." },
            { module = "Nameplates", text = "The target glow on friendly plates and the class resource on your target's plate follow target and spec changes right away." },
            { module = "Nameplates", text = "Mobs you can loot or skin show the game's icon without a health bar while interact nameplates are on, as with Sparkles." },
            { module = "Nameplates", text = "Guards and similar friendly NPCs show their nameplate while you target them." },
            { module = "Nameplates", text = "Color Name in Debuff Coloring and Text in Threat Colors also color a name that has its own Custom Name Color beside the level." },
            { module = "Player Aura Bars", text = "Extra Spells show once on a buff bar, preset spells you remove in Edit Filters stay off, and deleting a filter leaves your other bars as they are." },
            { module = "Player Aura Bars", text = "The preview shows how far a bar with several filters can fill, and Apply to All also reaches the bars of the spec or role you are editing." },
            { module = "Profiles", text = "Cooldown Manager per-spell settings and Player Aura Bars follow a profile switch right away." },
            { module = "Profiles", text = "Many more settings follow a profile switch right away, such as Raid Tools, Movement Alert, the bag window, fonts, Heal Prediction, Right Mouse Camera Unlock and conditional key bindings." },
            { module = "Profiles", text = "Custom class, power and resource colors stay with your profile when you make or import another one." },
            { module = "Profiles", text = "Importing a profile while you keep your own overrides shows the imported settings, places and Buff Manager wherever no override applies." },
            { module = "Profiles", text = "Modules you untick in an import keep all of their own settings and places." },
            { module = "Profiles", text = "Imports carry the Blizzard Skins+ settings and a Resource Bars health color you picked, and exports carry your latest changes." },
            { module = "Profiles", text = "Backups hold the settings of modules that are off, and a restore brings back every setting, color and override value as it was saved." },
            { module = "Profiles", text = "Full account and installer imports leave your other profiles as they are." },
            { module = "Profiles", text = "With profile sync, every element keeps its own position in each profile, and cast bars and power bars keep their own size." },
            { module = "Profiles", text = "Updating a sync group starts from the profile you are using, changes made outside the settings sync too, and a module reset names the synced profiles it also resets." },
            { module = "Profiles", text = "The setup wizard keeps your Window Skins and animation choices when you make a new profile, and Create New tells you when your spec's assigned profile will load." },
            { module = "Profiles", text = "New profiles use the latest starting settings." },
            { module = "Profiles", text = "A profile's keybind respects the profile assigned to your spec, and says in chat which one that is." },
            { module = "Profiles", text = "Importing or renaming a profile keeps the fonts you last picked." },
            { module = "Profiles", forever = true, text = "An import leaves the Bags options that delete soul shards and old conjured items turned off." },
            { module = "Quality of Life", text = "Skip Cinematics skips movies with one key press." },
            { module = "Quality of Life", text = "Potion Ready covers a combat and a healing potion at the same time, and the Loot Roll Frame keeps two rolls for the same item apart." },
            { module = "Quality of Life", text = "Tint Known Items includes cosmetics you own, and tints a recipe once you have learned it." },
            { module = "Quality of Life", text = "Quick Loot leaves a loot window you open with Shift alone, also right after another one." },
            { module = "Quality of Life", retail = true, text = "The Upgrade Calculator's Max Possible uses each item's own maximum." },
            { module = "Quest Tracker", text = "With Blizzard's own tracker, the background hides when you collapse it." },
            { module = "Quest Tracker", text = "Auto Turn In leaves quests that cost gold to you, Auto Accept leaves quests that flag you for PvP to you, and abandoning a quest names the quest items it takes." },
            { module = "Quest Tracker", text = "The quest card and Quest Details list currency and reputation rewards you can choose from." },
            { module = "Quest Tracker", text = "On Mouseover, the tracker follows boss pulls, pet battles and the Mythic+ Timer right away." },
            { module = "Quest Tracker", text = "Filter Quests choices you make inside a dungeon apply on your way out." },
            { module = "Quest Tracker", retail = true, text = "Talking heads play as usual after you close Blizzard's What's New window." },
            { module = "Quest Tracker", retail = true, text = "The quest list hides together with Blizzard's quest tracker when another addon hides that one, such as during a Mythic+ key." },
            { module = "Quest Tracker", retail = true, text = "Prey hunts show their own icon, and Quest Icons on Dynamic shows how far the hunt has come." },
            { module = "Quest Tracker", forever = true, text = "Zone sorting follows you into a new zone, and quests hidden by Filter Quests show again when you switch to the EUI Quest Tracker." },
            { module = "Quickdraw", text = "Ping entries and the Set Focus macro's Ping Focus also work in Spanish and Korean." },
            { module = "Quickdraw", text = "The action menu list supports menus that start with a ping, and Fan and Grid menus always keep their own layout." },
            { module = "Quickdraw", text = "Macros that share a name can each go on a menu." },
            { module = "Quickdraw", text = "The label you give a nested menu stays after a reload, and a menu you hold open always uses the entry it shows." },
            { module = "Raid & Party Frames", text = "Extra Frames match the raid frames more closely, with the Top Name Bar, current health, incoming resurrections, aura icon sizes and the growth of a custom raid size." },
            { module = "Raid & Party Frames", text = "Healer mana keeps up when the group changes in combat." },
            { module = "Raid & Party Frames", text = "The Party page's Frame Style is locked while you edit an override, as every spec shares it." },
            { module = "Raid & Party Frames", text = "Click Casting follows a changed mouse click right away, Cast On Mouseover keys keep their game action while you are mounted, and Quickbind binds bag items." },
            { module = "Raid & Party Frames", text = "Click Casting works with umlaut keys. If you had already bound one, set it again once." },
            { module = "Raid & Party Frames", text = "The Buff Manager keeps its Defensives filter and restores it where it was missing, its Squares use their Opacity, and Debuff Manager glows follow a new frame size." },
            { module = "Raid & Party Frames", text = "Raid frame power bars keep showing after the frames reload." },
            { module = "Raid & Party Frames", text = "Party frames follow the Dark Mode Fill Opacity slider right away." },
            { module = "Raid & Party Frames", text = "A custom raid size you remove for one spec group stays removed when you adjust that size for everyone." },
            { module = "Raid & Party Frames", text = "Health and power percents read the same as on your other frames." },
            { module = "Raid & Party Frames", text = "With buffs above the party frames, turning on Custom Icon Scale makes room for them, and Attach Role Icons follows the Top Name Bar's own party settings." },
            { module = "Raid & Party Frames", retail = true, text = "Buff Manager indicators follow a swap between two non-healer specs." },
            { module = "Raid & Party Frames", forever = true, text = "Missing Buffs skips dead group members." },
            { module = "Raid & Party Frames", forever = true, text = "The Consumables filter now includes the Flasks of Natural Accuracy, Aggression, Precision and Swiftness." },
            { module = "Resource Bars", text = "Health and Power Bars return to their normal color when you turn a threshold off, and charge bars keep their Fill Color opacity." },
            { module = "Resource Bars", text = "The class resource Gradient and Border on individual pips also show on the Buff Stack Bar and on the Whirlwind and Sweeping Strikes bars." },
            { module = "Resource Bars", retail = true, text = "Ironfur hash lines show only on the Ironfur bar." },
            { module = "Resource Bars", retail = true, text = "Spending Essence keeps the progress of the one recharging." },
            { module = "Resource Bars", retail = true, text = "The Ebon Might bar follows the Power Bar's vertical Orientation." },
            { module = "Spec & Conditional Overrides", text = "Settings you change keep their new value after a spec change when you only use Conditional Overrides." },
            { module = "Spec & Conditional Overrides", text = "Deleting or changing an override group leaves your shared values and your other groups as they are, and the next override that applies shows at once." },
            { module = "Spec & Conditional Overrides", text = "A conditional's own Buff or Debuff Manager stays separate from your main one while you edit it." },
            { module = "Spec & Conditional Overrides", text = "Unlock Mode sizes and positions stay with the spec or conditional that has its own, also when you change spec or edit the group right after, so your other specs stay as you set them." },
            { module = "Spec & Conditional Overrides", text = "Spec Overrides also apply when your spec loads late at login, and each spec keeps its own values when you /reload in a fight." },
            { module = "Spec & Conditional Overrides", text = "A color you pick for one spec or conditional stays there, also when that color had never been set before." },
            { module = "Spec & Conditional Overrides", text = "Resetting a module leaves every spec's own overrides as they are." },
            { module = "Spec & Conditional Overrides", text = "Conditional Overrides tell you when a toggle key is already in use by another group." },
            { module = "Unit Frames", text = "Target, Focus and boss shields show absorb color and opacity changes right away, and boss shields follow the Target's Absorb Placement." },
            { module = "Unit Frames", text = "Pet, Target of Target and Focus Target show in combat together with their owner." },
            { module = "Unit Frames", text = "Boss power bars keep their own position setting at login, and boss buffs and debuffs each keep to their own side." },
            { module = "Unit Frames", text = "The player's Debuff Filter can hide several dispel types at once, and From Any Player as well." },
            { module = "Unit Frames", text = "The class resource follows a new Bar Width, color or profile right away." },
            { module = "Unit Frames", text = "A Detached portrait at an Inside position has its proper size right after a reload in combat." },
            { module = "Unit Frames", text = "The power bar and the class resource stack when both sit above the health bar or the class resource is on Top, and the class resource follows a color you picked for it." },
            { module = "Unit Frames", retail = true, text = "The player frame's Brewmaster stagger bar stays shown in dungeons and raids." },
            { module = "Unit Frames", retail = true, text = "The Combat Indicator shows its standard icon for players whose class the game hides." },
            { module = "Unit Frames", forever = true, text = "High-level units show their real level on the stock-style unit frames." },
            { module = "Unit Frames", forever = true, text = "The druid's Form Power bar follows the frame's Border Style." },
            { module = "Unlock Mode", text = "Unsaved moves are kept when a fight interrupts Unlock Mode, also in the middle of a drag, and your real bars show during the fight." },
            { module = "Unlock Mode", text = "Exit Without Saving restores every size, link, grow direction and position, also for elements you had never moved and when your profile changes during a fight." },
            { module = "Unlock Mode", text = "Anchor To and size match links stay saved when a module is off, a Cooldown Manager bar follows your cursor, or you change spec or profile in Unlock Mode. An anchored action bar stays put on specs without its target." },
            { module = "Unlock Mode", text = "Linked elements stay in place during a fight." },
            { module = "Unlock Mode", text = "Anchor to a side puts bars right beside their target, and changing Grow Direction keeps an anchored bar in place." },
            { module = "Unlock Mode", text = "Snap Elements remembers when you turn it off, and a renamed bar shows its new name right away." },
            { module = "Unlock Mode", text = "Bars that match a unit frame's size follow a size you type for it right away." },
            { module = "Localization", text = "German, Spanish, Korean, Brazilian Portuguese and Traditional Chinese translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.2.3",
        mini = true,
        features = {
            {
                -- Click to Edit Anything over the bags and bank (both clients). The mode is no settings
                -- page, so the card is static.
                module = "Bags",
                title  = "Click to Edit Anything",
                desc   = "Click to Edit Anything reaches almost every piece of the bags and bank, and pieces set in the Customization panel open it at their section",
            },
            {
                -- The Slot Count row of Free Slots sits in the customization panel; the card opens the
                -- Bags Customization row in EXTRAS on the Bags page (both clients; PR #4062).
                module = "Bags",
                title  = "Hide Slot Count",
                desc   = "The bag window's slot count can be hidden: untick Slot Count in the Customization panel's Free Slots section",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
            {
                -- The Sparkles row (its kinds and Longer Interact Reach in its cog) in GENERAL on the
                -- General page (WoW Forever; PR #4048).
                module = "Forever Essentials",
                forever = true,
                title  = "Herb & Ore Sparkles",
                desc   = "Herbs, Ore, Skinnable Corpses and Corpses with Loot replace Gathering Resources, each with its own color, and Longer Interact Reach makes them sparkle from up to 60 yards",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "GENERAL", highlight = "Sparkles" } or nil,
            },
            {
                -- Self Cast Without Target on a Mouseover binding, on the HoverCast page (both clients; PR #4046).
                module = "Raid & Party Frames",
                title  = "Self Cast Without Target",
                desc   = "A Click Casting Mouseover heal can cast on you when no friendly unit is under the mouse: turn on Self Cast Without Target on the binding",
                nav    = { module = "EllesmereUIRaidFrames", page = "HoverCast" },
            },
            {
                -- Queued Attack Icon in the Attack State row's cog, DISPLAY on the Swing Timer page (WoW Forever; PR #4051).
                module = "Resource Bars",
                forever = true,
                title  = "Queued Attack Icon",
                desc   = "The swing timer can show the queued Heroic Strike, Cleave, Maul or Raptor Strike's icon on the Main Hand bar, in the middle or at the right end (Attack State cog)",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIResourceBars", page = "Swing Timer", section = "DISPLAY", highlight = "Attack State" } or nil,
            },
            {
                -- Simple Loot Council 1.5.0 (both clients; it ships off). While it is off the card offers
                -- to switch it on (enable); once on, the link opens its first page.
                module = "Simple Loot Council",
                enable = true,
                title  = "Tier Column",
                desc   = "The council window shows how many pieces of the item's tier set each candidate owns, worn or in their bags, and marks a piece that completes a set bonus",
                nav    = { module = "EllesmereUISimpleLootCouncil", page = "Loot and Sessions" },
            },
        },
        fixes = {
            { module = "Forever Essentials", forever = true, text = "The Flight Timer saves each route's flight time and learns the flight speed again after a normal landing, and Reset Forever Essentials keeps the learned times." },
            { module = "Group Finder", retail = true, text = "The What's New links for Hide Item Level and Key and Raider.IO Profile on Hover now open the Premade Search tab, where those settings are." },
            { module = "Minimap", text = "The Friends Online tooltip shows guild members' and friends' current zones without a reload, and updates while it is open." },
            { module = "Nameplates", text = "Core Text Positions no longer lets two positions pick texts that share one nameplate text (such as Health % beside Health # / Max #, where one of them vanished): picking one removes the other with a note saying why, and the preview shows what the nameplate shows." },
            { module = "Nameplates", text = "The Important Cast Glow and Cast Targets You Glow show on all four sides again with Wrap Border Around Castbar on." },
            { module = "Quest Tracker", retail = true, text = "World quest icons in the EUI Quest Tracker sit on Blizzard's world quest pin under the Blizzard and Map Style Quest Icons, with the elite dragon and the low-time clock, and the focused quest's pin is highlighted." },
            { module = "Raid & Party Frames", text = "The Click Casting binding options scroll when they are taller than the window, so the last rows can be reached." },
            { module = "Raid & Party Frames", text = "When a Spec or Conditional Override with its own Buff Manager starts or stops applying, the Buff Manager settings now show the indicator in use, and edits there change the frames again." },
            { module = "Raid & Party Frames", text = "The Real preview now follows a raid size's X / Y Offset and growth corner when your override group has its own Unlock Mode layout, and in Default Editing Mode it draws the sizes your spec's group uses." },
            { module = "Spec Overrides", text = "The Settings Overrides popup's card tooltips open beside the popup, so a long spec list no longer covers the cards." },
            { module = "Unit Frames", retail = true, ptr = true, text = "Health percent text with Hide Trailing Zeros no longer errors on the 12.2 PTR." },
            { module = "Localization", text = "Spanish and Korean translations updated." },
        },
    },
    {
        -- A mini patch: no hero cards and no thank-you line.
        version = "10.2.2",
        mini = true,
        fixes = {
            { module = "Minimap", text = "The Addon Buttons flyout no longer opens empty after a loading screen or after another addon loads." },
            { module = "Quest Tracker", text = "Scrolled quests in the EUI Quest Tracker no longer show inside its header." },
            { module = "Quest Tracker", retail = true, text = "A wide EUI Quest Tracker and the Delve or bonus objective panel now share one background (a list you have not moved stays within the space beside Blizzard's tracker), and the list moves back up when a Delve or event ends." },
            { module = "Localization", text = "Korean and Traditional Chinese translations updated." },
        },
    },
    {
        version = "10.2.1",
        thanks = true,
        heroes = {},
        features = {
            {
                -- The RAID BUFF OVERVIEW section on the Auras, Buffs & Consumables page (retail; PR #3988).
                module = "AuraBuff Reminders",
                retail = true,
                title  = "Raid Buff Overview",
                desc   = "A new row shows every raid buff with how many group members have it: hover an icon to see who is missing it, and click your own buff to cast it",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIAuraBuffReminders", page = "Auras, Buffs & Consumables", section = "RAID BUFF OVERVIEW", highlight = "Enable Raid Buff Overview" } or nil,
            },
            {
                -- The Reskin Vehicle Leave Button row in BLIZZARD BARS, POPUPS & BUTTONS on the Tooltips & Menus page (both clients; PR #4031).
                module = "Blizzard Skins+",
                title  = "Reskin Vehicle Leave Button",
                desc   = "A new Tooltips & Menus option gives the button that leaves a vehicle or ends a taxi flight the Window Skins look",
                nav    = { module = "EllesmereUIBlizzardSkin", page = "Tooltips, Menus & Popups", section = "BLIZZARD BARS, POPUPS & BUTTONS", highlight = "Reskin Vehicle Leave Button" },
            },
            {
                -- Show Regardless of Form/Stance in a Glow When Usable glow's settings on the Bar Glows page (WoW Forever; PR #4044).
                module = "Cooldown Manager",
                forever = true,
                title  = "Glow in Any Stance",
                desc   = "Warriors and Druids can let a Glow When Usable Bar Glow show in any stance or form whenever the ability is off cooldown, as a cue to switch",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUICooldownManager", page = "Bar Glows" } or nil,
            },
            {
                -- The Sparkles row (Gathering Resources in its cog) in GENERAL on the General page (WoW Forever; PR #3892).
                module = "Forever Essentials",
                forever = true,
                title  = "Gathering Sparkles",
                desc   = "Quest Item Sparkles is now Sparkles, and its new Gathering Resources option makes the herb or ore vein your Interact key would use sparkle",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "GENERAL", highlight = "Sparkles" } or nil,
            },
            {
                -- The Show Current Biome row in WORLD MAP on the General page (WoW Forever; PR #4041).
                module = "Forever Essentials",
                forever = true,
                title  = "Show Current Biome",
                desc   = "A line under the minimap names the biomes you are standing in, and a Biome Gear Button lists your worn and bagged gear whose effects name them",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIForeverEssentials", page = "General", section = "WORLD MAP", highlight = "Show Current Biome" } or nil,
            },
            {
                -- Hide Applicant Info (and its Hide in Tooltip cog) in APPLICANT LIST on the Premade Search page (retail; PRs #4021, #4037).
                module = "Group Finder",
                retail = true,
                title  = "Hide Item Level and Key",
                desc   = "Hide Applicant Info can also hide applicants' item level and best key, and its new Hide in Tooltip option keeps the game's own hover tooltip unchanged",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIGroupFinder", page = "Premade Search", section = "APPLICANT LIST", highlight = "Hide Applicant Info" } or nil,
            },
            {
                -- Automatic with Raider.IO loaded; links to APPLICANT LIST on the Premade Search page (retail; PR #4038).
                module = "Group Finder",
                retail = true,
                title  = "Raider.IO Profile on Hover",
                desc   = "With Raider.IO loaded, hovering an applicant shows a Raider.IO profile beside the tooltip: yours, or the applicant's while a modifier is held, as on Blizzard's own list",
                nav    = (not EllesmereUI.IS_FOREVER) and { module = "EllesmereUIGroupFinder", page = "Premade Search", section = "APPLICANT LIST" } or nil,
            },
            {
                -- The Name Color row's cog in FRIENDLY PLAYERS on the Friendly Plates page (both clients; PR #4022).
                module = "Nameplates",
                title  = "Highlights on Health Bar Plates",
                desc   = "The player Nameplate Highlights (friends, party and raid members, guild, PvP flag) now also color player names on health bar friendly plates, not only Name Only names",
                nav    = { module = "EllesmereUINameplates", page = "Friendly Plates", section = "FRIENDLY PLAYERS", highlight = "Name Color" },
            },
            {
                -- The Show Spell Alerts row in SELF COMBAT TEXT on the QoL page (both clients; PR #4034).
                module = "Quality of Life",
                title  = "Spell Alerts in Self Combat Text",
                desc   = "Self Combat Text can show reactive spell alerts such as Execute, Revenge and Overpower with its new Show Spell Alerts option",
                nav    = { module = "EllesmereUIQoL", page = "QoL", section = "SELF COMBAT TEXT", highlight = "Show Spell Alerts" },
            },
            {
                -- Choose Spell Ranks under the Spec dropdown on the Buff Manager page (its tab reads Buffs; WoW Forever; PR #3989).
                module = "Raid & Party Frames",
                forever = true,
                title  = "Choose Spell Ranks",
                desc   = "The Buff Manager can track chosen ranks of a spell: pick ranks for an indicator's extra spells or for each spell in a custom filter, and show the rank on icons",
                nav    = EllesmereUI.IS_FOREVER and { module = "EllesmereUIRaidFrames", page = "Buff Manager" } or nil,
            },
            {
                -- Each custom raid size's cog in FRAME SIZES on the Frames page (tab Raid) and the party Auto Resize Icons cog (both clients; PR #4027).
                module = "Raid & Party Frames",
                title  = "Custom Icon Scale",
                desc   = "Each custom raid size and the party frames can take their own fixed icon scales (Tracked Buffs and Indicators & Auras, 40-200%) instead of following Auto Resize Icons",
                nav    = { module = "EllesmereUIRaidFrames", page = "Frames", section = "FRAME SIZES" },
            },
            {
                -- The Show When Solo row's cog in RAID SYNC AND SOLO on the Party page (both clients; PR #4023).
                module = "Raid & Party Frames",
                title  = "Show Self in Raid",
                desc   = "A new option in the party frames' Show When Solo cog keeps your own party frame on screen beside the raid frames while you are in a raid",
                nav    = { module = "EllesmereUIRaidFrames", page = "Party", section = "RAID SYNC AND SOLO", highlight = "Show When Solo" },
            },
            {
                -- The Debuff Display dropdown in BUFFS AND DEBUFFS on the Main Frames page (both clients).
                module = "Unit Frames",
                title  = "Anchor Debuffs to Buffs",
                desc   = "Debuff Display has a new Anchor to Buffs choice: debuffs become the first rows of the buff stack and buffs continue after them, the reverse of Buff Display's Anchor to Debuffs",
                nav    = { module = "EllesmereUIUnitFrames", page = "Main Frames", section = "BUFFS AND DEBUFFS", highlight = "Debuff Display" },
            },
        },
        fixes = {
            { module = "Appearance", text = "Pressing Escape in the Border Size or Corner Radius box, or clicking into it and away, no longer sets that value on every module." },
            { module = "AuraBuff Reminders", text = "Reminders hide during flight-master flights, as they do while skyriding." },
            { module = "Bags", text = "Bags opened by talking to a banker now use your Window Scale instead of 100%." },
            { module = "Bags", text = "Gold Tracking and History, Reagent Bag Icon and WoW Forever's class tools moved from the customization panel to the Bags page, and Group Gear by Slot, the slot count settings and Hide 'Add Category' Tab moved into the panel." },
            { module = "Blizzard Skins+", text = "The Auction House skin's divider lines and results tint no longer show over tabs other addons add." },
            { module = "Blizzard Skins+", retail = true, text = "Skyriding Corner Radius now rounds the Whirling Surge icon too, and bars that touch stay square instead of rounding single pips." },
            { module = "Blizzard Skins+", text = "With Reskin Tooltip on, the tooltip a clicked chat link opens now uses the EllesmereUI close button instead of Blizzard's red one." },
            { module = "Blizzard Skins+", forever = true, text = "The gamepad interact button is no longer blocked after accepting or turning in a quest or opening a vendor's Buyback tab." },
            { module = "Chat", text = "Chat text no longer shows smaller than its set size after login, with links that only respond when clicked above them." },
            { module = "Cooldown Manager", text = "Tracking Bars the game draws itself (custom buff IDs, spells without a Blizzard bar) now show Ticks at Stacks while the aura is up." },
            { module = "Cooldown Manager", text = "An icon with Hide Active State no longer stays grey after its cooldown ends while its debuff is still up." },
            { module = "Cooldown Manager", forever = true, text = "The Death Wish and Reckless Swings buff icons show their swipe and countdown." },
            { module = "Damage Meters", text = "Per-second values below 1 on long Overall segments now read with one decimal instead of a long number in combat or 1 out of combat." },
            { module = "Group Finder", retail = true, text = "The group list's tooltip no longer shows twice while holding Shift, no longer comes back over other tooltips after you leave a group, and sits on the window's edge." },
            { module = "Group Finder", retail = true, text = "Fixed a Lua error in the applicant list that could leave it empty when an applicant with a note arrived as the list was being laid out." },
            { module = "Minimap", text = "Addon buttons an addon creates after login now go into the button group (or onto the row, if ungrouped) right away, instead of staying on the map edge until a reload." },
            { module = "Nameplates", text = "Less stutter while moving through rooms full of small enemies on uneven ground: minor and gray enemies (and on WoW Forever, neutral ones) out of combat show their buffs and debuffs once you fight or target them." },
            { module = "Raid & Party Frames", text = "With Clique enabled, Click Casting turns itself off instead of running alongside it, and its toggle no longer gets stuck on." },
            { module = "Raid & Party Frames", text = "Click Casting keys set to cast on frames no longer drop while the cursor rests on a buff or debuff icon of a frame." },
            { module = "Unit Frames", text = "With Buff Display set to Anchor to Debuffs, debuffs no longer sit too high on a unit with no buffs." },
            { module = "Unit Frames", forever = true, text = "The WoW Forever look draws rare and rare elite targets with its own frame art and the silver dragon instead of the retail art." },
            { module = "Localization", text = "Korean, Brazilian Portuguese, Spanish and Traditional Chinese translations updated, and the options sidebar's module power and sync tooltips are translated in every language." },
        },
    },
    {
        version = "10.2",
        thanks = true,
        heroes = {
            {
                -- Simple Loot Council's release (both clients; it ships off). While it is off the card
                -- offers to switch it on (enable); once on, the link opens its first page.
                module = "Simple Loot Council",
                enable = true,
                title  = "Loot Council Voting",
                desc   = "Simple Loot Council, made by Laxx, is now part of EllesmereUI: raiders answer each drop and the council votes with everyone's gear and loot history in view. It is off until you turn it on.",
                nav    = { module = "EllesmereUISimpleLootCouncil", page = "Loot and Sessions" },
            },
            {
                -- The Bags Customization row in EXTRAS on the Bags page (both clients; PR #3941).
                module = "Bags",
                title  = "Customization Panel",
                desc   = "A brush in the bag window's title opens a panel beside your bags for its views, categories, top bar icons, gold and currencies. Several Bags settings moved into it, and WoW Forever adds class tools.",
                nav    = { module = "EllesmereUIBags", page = "Bags", section = "EXTRAS", highlight = "Bags Customization" },
            },
        },
        features = {
            {
                -- A spell's right-click menu on the CDM Bars page, under Stance Bar (both clients).
                module = "Cooldown Manager",
                title  = "Humanoid Form",
                desc   = "A druid's spells can be hidden in, or outside, Humanoid Form (no form at all) through their Stance Bar setting",
                nav    = { module = "EllesmereUICooldownManager", page = "CDM Bars" },
            },
            {
                -- Each indicator's settings on the Buff Manager page (its tab reads Buffs; both clients).
                module = "Raid & Party Frames",
                title  = "Cast By",
                desc   = "Buff Manager indicators can show buffs cast by anyone, only you, or only others, so your own heals and other healers' can be styled apart without showing yours twice",
                nav    = { module = "EllesmereUIRaidFrames", page = "Buff Manager" },
            },
        },
        fixes = {
            { module = "Cooldown Manager", forever = true, text = "A spell stored under another rank or form of a tracked spell now has its slot in the options preview, so it can be moved and removed." },
            { module = "Data Bars", text = "Fixed a Lua error from the Item Level block on profiles whose Decimals setting was saved as -0." },
            { module = "Nameplates", text = "Less stutter in rooms full of enemies while the quest indicator or Quest Objective Text shows: an enemy coming back into view no longer reads its quest status again, and a quest log update refreshes the nameplates a few at a time." },
            { module = "Nameplates", text = "Enemy players and their pets keep their own colors instead of threat colors, so a druid in Bear Form or a tank in a battleground no longer sees every enemy turn red, and threat colors stay off in arenas and in battlegrounds without NPCs." },
            { module = "Quality of Life", text = "Tutorial Popups now follows Blizzard's Settings > Interface > Tutorials checkbox both ways, and a ticked Tutorials box stays ticked after a relog." },
            { module = "Quest Tracker", text = "With Quest Icons set to Map Style, campaign, important, legendary, meta and daily or weekly quests in the EUI Quest Tracker show their own world map pins." },
            { module = "Quest Tracker", retail = true, text = "A quest pop-up no longer pushes the EUI Quest Tracker's list down below an empty gap; it shows as a row at the top of the list." },
            { module = "Localization", text = "Brazilian Portuguese and Traditional Chinese translations updated." },
        },
    },
}

-- END SUITE NOTES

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
    -- A standalone build sets neither on its own, but for key-down casting in the
    -- Action Bars one. GAME_OWNED: the game's own, which only their rows change.
    local GAME_OWNED
    if IS_STANDALONE then
        GAME_OWNED = {}
        GAME_OWNED[1] = table.remove(EUI_DEFAULTS, 1)
        if not EllesmereUI.ModuleNS("EllesmereUIActionBars") then
            GAME_OWNED[2] = table.remove(EUI_DEFAULTS, 1)
        end
    end

    --- Walk the table once a session, as this file loads, and apply only where safe.
    local function ApplySmartDefaults()
        for _, entry in ipairs(EUI_DEFAULTS) do
            local cvar, preferred = entry[1], entry[2]
            if IsAtBlizzardDefault(cvar) then
                SetCVarSafe(cvar, preferred)
            end
        end
    end
    ApplySmartDefaults()

    -- Apply suppress lua errors (default: ON; EllesmereUI.SuppressErrorsOn has a standalone
    -- build's) once a session, as this file loads: at the first panel open, not at login
    -- (EllesmereUI.SyncScriptErrors covers a restore).
    -- Debug Mode keeps the error window on.
    if EllesmereUI.SuppressErrorsOn() and not EllesmereUI.DebugModeActive() then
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
        -- A standalone build carries no translations: an English client with no language saved has nothing to pick there.
        local langCfg
        if not IS_STANDALONE or (EllesmereUIDB and EllesmereUIDB.displayLocale)
           or (GetLocale() ~= "enUS" and GetLocale() ~= "enGB") then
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
                ["ukUA"] = { text = "\208\163\208\186\209\128\208\176\209\151\208\189\209\129\209\140\208\186\208\176" },
                ["koKR"] = { text = "한국어 (Korean)" },
                ["zhCN"] = { text = "简体中文 (Simplified Chinese)" },
                ["zhTW"] = { text = "繁體中文 (Traditional Chinese)" },
            }
            local langOrder = { "auto", "enUS", "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "ruRU", "ukUA", "koKR", "zhCN", "zhTW" }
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

        -- EUI Buttons (Row 3's left slot; beside UI Scale while the language is
        -- not offered). Its real control is the checkbox dropdown below.
        local euiBtnCfg = { type="dropdown", text="EUI Buttons",
              values={ ["_placeholder"]="..." }, order={ "_placeholder" },
              getValue=function() return "_placeholder" end,
              setValue=function() end }

        -- Row 2: UI Scale | EUI Options Language (Relaxed Animations is on
        -- Appearance > Motion)
        local scaleRow
        scaleRow, h = W:DualRow(parent, y,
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
            langCfg or euiBtnCfg
        );  y = y - h

        -- Row 3: EUI Buttons (merged button toggles) | Disable Sync Icons (+ cog)
        -- "EUI Buttons" merges the Pause Menu, Unlock Mode Menu, Reload UI Menu and Minimap
        -- toggles into one checkbox-dropdown over the SAME backend variables: front-end grouping only, settings/defaults unchanged.
        -- A standalone build has no sync icons, and no Unlock Mode button where nothing can be moved.
        local euiBtnItems = {
            { key = "pause",   label = "Hide Pause Menu Button" },
            { key = "reload",  label = "Hide Reload UI Menu Button" },
            { key = "minimap", label = "Show Minimap Button" },
        }
        if EllesmereUI._Offers("movers") then
            table.insert(euiBtnItems, 2, { key = "unlock",  label = "Hide Unlock Mode Menu Button" })
        end
        local confirmSideCfg = { type="toggle", text="Confirm Button on Left",
              tooltip="Place the confirm button to the left of Cancel in EllesmereUI's popups.",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.confirmButtonOnLeft == true end,
              setValue=function(v)
                  EllesmereUIDB = EllesmereUIDB or {}
                  EllesmereUIDB.confirmButtonOnLeft = v
              end }
        local euiBtnRow
        if langCfg then
            euiBtnRow, h = W:DualRow(parent, y, euiBtnCfg,
                IS_STANDALONE and confirmSideCfg or { type="toggle", text="Disable Sync Icons",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.hideSyncIcons or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.hideSyncIcons = v
                      if EllesmereUI._refreshAllSyncIcons then EllesmereUI._refreshAllSyncIcons() end
                  end }
            );  y = y - h
        end
        -- EUI Buttons checkbox-dropdown (left region)
        if not EllesmereUI._prebuilding then
            local rgn = euiBtnRow and euiBtnRow._leftRegion or scaleRow._rightRegion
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
        if not IS_STANDALONE then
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

        -- Row 4: Confirm Button on Left (a standalone with the language row has it beside EUI Buttons)
        if not (IS_STANDALONE and langCfg) then
            _, h = W:DualRow(parent, y, confirmSideCfg, EllesmereUI.BlankRowCfg());  y = y - h
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -- A standalone build has the rows its module's movers can use, and no section without one.
        local hasPoints, hasOverlap = EllesmereUI._Offers("points"), EllesmereUI._Offers("overlap")
        if hasPoints or hasOverlap then
            _, h = W:SectionHeader(parent, IS_STANDALONE and "UNLOCK MODE" or "UNLOCK MODE & CLICK TO EDIT ANYTHING", y);  y = y - h
        end
        local pointAnchorRow
        local pointCfg =
            { type="toggle", text="Point Anchoring",
              tooltip="Choose exact anchor points in Unlock Mode. Saved point anchors are kept while off.",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.unlockPointHandles == true end,
              setValue=function(v)
                  EllesmereUI.SetPointAnchorHandles(v)
                  EllesmereUI:RefreshPage()
              end }
        local overlapCfg =
            { type="dropdown", text="Overlap Cycling",
              tooltip="Scroll with the modifier to cycle overlapping frames.",
              values=EllesmereUI.UNLOCK_OVERLAP_LABELS,
              order={ "disabled", "scroll", "shiftscroll", "controlscroll", "altscroll" },
              getValue=function() return EllesmereUI.GetUnlockOverlapMethod() end,
              setValue=function(v)
                  EllesmereUIDB = EllesmereUIDB or {}
                  EllesmereUIDB.unlockOverlapMethod = v
                  if EllesmereUI.RefreshUnlockOverlapMethod then EllesmereUI.RefreshUnlockOverlapMethod() end
              end }
        if hasPoints or hasOverlap then
            pointAnchorRow, h = W:DualRow(parent, y, hasPoints and pointCfg or overlapCfg,
                hasPoints and hasOverlap and overlapCfg or EllesmereUI.BlankRowCfg()); y = y - h
        end
        if hasPoints and not EllesmereUI._prebuilding then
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
                local rec   -- the running undo step's record
                local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
                    w = 140, h = 30, font = 13,
                    get = function() return (GetBindingKey(action)) end,
                    set = function(v)
                        if rec then
                            local k1, k2 = GetBindingKey(action)
                            if k1 then rec[1] = { key = k1 } end
                            if k2 then rec[2] = { key = k2 } end
                            if v and v ~= k1 and v ~= k2 then rec[#rec + 1] = { key = v } end
                            for i = 1, #rec do rec[i].old = GetBindingAction(rec[i].key) end
                        end
                        BindModeKey(action, v)
                        -- A key taken from the other mode's command: both labels.
                        EllesmereUI:RefreshPage()
                    end,
                    canArm = function() return not InCombatLockdown() end,
                })
                -- A capture can take the key from another command, and an unbind
                -- clears both keys: undo gives each key back what it did.
                kbBtn._undoRecord = {
                    new = function() return {} end,
                    open = function(r) rec = r end,
                    close = function(r)
                        rec = nil
                        local changed = false
                        for i = 1, #r do
                            r[i].new = GetBindingAction(r[i].key)
                            if r[i].new ~= r[i].old then changed = true end
                        end
                        return changed
                    end,
                    holds = function(r, side)
                        for i = 1, #r do
                            if GetBindingAction(r[i].key) ~= r[i][side] then return false end
                        end
                        return true
                    end,
                    apply = function(r, side)
                        -- All cleared first, so the command's keys come back in order.
                        for i = 1, #r do SetBinding(r[i].key, nil) end
                        for i = 1, #r do
                            local cmd = r[i][side]
                            if cmd ~= "" then SetBinding(r[i].key, cmd) end
                        end
                        SaveBindings(GetCurrentBindingSet())
                    end,
                }
                PP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -20, 0)
                EllesmereUI.RegisterWidgetRefresh(refresh)
            end
            ModeKeyButton(modeKeyRow._leftRegion, "EUI_TOGGLE_UNLOCKMODE")
            ModeKeyButton(modeKeyRow._rightRegion, "EUI_TOGGLE_CLICKTOEDIT")
        end
        if hasPoints or hasOverlap then _, h = W:Spacer(parent, y, 20); y = y - h end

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
        local hasSwiftmend = playerClass == "DRUID" and EllesmereUI._Offers("swiftmend")
        if hasSwiftmend then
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
        -- once), so a change waits for a reload. A standalone build has each one
        -- where its module reads it.
        local timerCfg =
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
              end }
        if EllesmereUI._Offers("timers") then
            _, h = W:DualRow(parent, y, timerCfg, swiftmendCfg); y = y - h
        elseif hasSwiftmend then
            _, h = W:DualRow(parent, y, swiftmendCfg, EllesmereUI.BlankRowCfg()); y = y - h
        end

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
        _, h = W:SectionHeader(parent, "PROFILES & BACKUPS", y);  y = y - h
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
        -- What a spec (class) with no assigned profile does: the answer to the
        -- one-time question of the spec handler (EllesmereUI_Profiles.lua).
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Go Back to Last Unassigned Profile",
              tooltip=EllesmereUI.IS_FOREVER
                  and "At login, a class with no assigned profile goes back to the last profile you used that is assigned to no class."
                  or "After a spec change or a login, a spec with no assigned profile goes back to the last profile you used that is assigned to no spec.",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.unassignedSpecRule == "back" end,
              setValue=function(v)
                  if not EllesmereUIDB then return end
                  EllesmereUIDB.unassignedSpecRule = v and "back" or "stay"
              end },
            EllesmereUI.BlankRowCfg());  y = y - h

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
            hintFs:SetText(IS_STANDALONE and EllesmereUI.L("Your backups are listed on Profiles.")
                or EllesmereUI.L("Your backups are listed on Profiles & Presets."))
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
        --  A standalone build of one of the two leaves out the one its own page has.
        -------------------------------------------------------------------
        local _devDupesAvailable = C_AddOns and C_AddOns.IsAddOnLoaded
            and C_AddOns.IsAddOnLoaded("EllesmereUIQoL")
            and C_AddOns.IsAddOnLoaded("EllesmereUIBlizzardSkin")
        if not _devDupesAvailable then
            _, h = W:SectionHeader(parent, "DEVELOPER", y);  y = y - h

            local errorsCfg =
                { type="toggle", text="Suppress Lua Errors",
                  getValue=function()
                    -- The game's own setting, where nothing here changes it unasked.
                    if not EllesmereUI._ERRORS_DEFAULT then return not GetCVarBool("scriptErrors") end
                    return not (EllesmereUIDB and EllesmereUIDB.suppressErrors == false)
                  end,
                  setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.suppressErrors = v
                    SetCVarSafe("scriptErrors", v and "0" or "1")
                  end }
            local spellIDCfg =
                { type="toggle", text="Spell ID on Tooltip",
                  getValue=function()
                    return EllesmereUI.SpellIDOn()
                  end,
                  setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.showSpellID = v
                    -- Engine-side combat aura-ID CVar rides this setting.
                    if EllesmereUI.SyncAuraSpellIDCVar then EllesmereUI.SyncAuraSpellIDCVar() end
                  end }
            if IS_STANDALONE and EllesmereUI.ModuleNS("EllesmereUIQoL") then
                errorsCfg, spellIDCfg = spellIDCfg, EllesmereUI.BlankRowCfg()
            elseif IS_STANDALONE and EllesmereUI.ModuleNS("EllesmereUIBlizzardSkin") then
                spellIDCfg = EllesmereUI.BlankRowCfg()
            end
            _, h = W:DualRow(parent, y, errorsCfg, spellIDCfg);  y = y - h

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
        description = IS_STANDALONE and "General options for this addon."
            or "General options for all EllesmereUI addons.",
        pages       = globalPages,
        _ownPages   = IS_STANDALONE,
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
        resetGame   = function()
            -- Reset CVars to EUI preferred defaults (ignoring current state)
            for _, entry in ipairs(EUI_DEFAULTS) do
                SetCVarSafe(entry[1], entry[2])
            end
            -- A standalone build: the game's default again for a value set here; one the
            -- player set elsewhere stays.
            if IS_STANDALONE then
                for _, entry in ipairs(GAME_OWNED) do
                    if EllesmereUI.CVarLastSet(entry[1]) == GetCVar(entry[1]) then EllesmereUI.ResetCVar(entry[1]) end
                end
            end
            -- Lag Tolerance, Combat Text Size and the Combat Text checklist
            -- (BuildGeneralPage). Increase Game Image Quality stays, as every
            -- graphics setting does.
            for _, cvar in ipairs({
                "SpellQueueWindow", "WorldTextScale_v2",
                "floatingCombatTextCombatDamage_v2", "floatingCombatTextCombatLogPeriodicSpells_v2",
                "floatingCombatTextPetMeleeDamage_v2", "floatingCombatTextPetSpellDamage_v2",
                "floatingCombatTextCombatHealing_v2", "floatingCombatTextCombatHealingAbsorbTarget_v2",
                "floatingCombatTextSpellMechanics_v2", "floatingCombatTextSpellMechanicsOther_v2",
            }) do
                EllesmereUI.ResetCVar(cvar)
            end
        end,
        onReset     = function()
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
            -- Profiles & Backups section to defaults (off); the backup list stays
            if EllesmereUIDB then
                EllesmereUIDB.unassignedSpecRule = nil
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
                EllesmereUIDB.suppressErrors = EllesmereUI._ERRORS_DEFAULT or nil
                EllesmereUIDB.timerSecondsDown = nil
                -- The rest of the General page; EUI Options Language (displayLocale)
                -- stays, so the panel keeps speaking the player's language.
                EllesmereUIDB.hideGameMenuButton = nil
                EllesmereUIDB.hideUnlockMenuButton = nil
                EllesmereUIDB.hideReloadMenuButton = nil
                EllesmereUIDB.showMinimapButton = nil
                EllesmereUIDB.confirmButtonOnLeft = nil
                EllesmereUIDB.hideSyncIcons = nil
                EllesmereUIDB.hideSyncIconsOnlyFull = nil
                EllesmereUIDB.unlockOverlapMethod = nil
                EllesmereUIDB.brightenSwiftmend = nil
                EllesmereUIDB.fctFont = nil
                EllesmereUIDB.fctFontPath = nil
                EllesmereUIDB.fctFontPathFor = nil
                -- Crosshair: the root is the inherited global default, reset here (per-profile overrides clear with the profile's own reset).
                -- Root off = profiles without an override inherit "None".
                EllesmereUIDB.crosshairSize = "None"
                if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                -- Reset unlock mode layout data, to the default links a new install has
                EllesmereUIDB.unlockAnchors = {}
                EllesmereUIDB.unlockWidthMatch = {}
                EllesmereUI._SeedCastbarLinks(EllesmereUIDB.unlockAnchors, EllesmereUIDB.unlockWidthMatch)
                if EllesmereUI._TBBForgetLinks then EllesmereUI._TBBForgetLinks() end
                EllesmereUIDB.unlockHeightMatch = nil
                EllesmereUIDB.unlockWidthMatchExtra = nil
                EllesmereUIDB.unlockHeightMatchExtra = nil
                EllesmereUIDB.unlockPointHandles = nil
                EllesmereUIDB.unlockPointColors = nil
                -- QoL Features are NOT reset here; they have their own module reset
            end
            -- The Unlock Mode and Click to Edit Anything keys, as their rows clear them.
            if not IS_STANDALONE then
                BindModeKey("EUI_TOGGLE_UNLOCKMODE", nil)
                BindModeKey("EUI_TOGGLE_CLICKTOEDIT", nil)
            end
            if EllesmereUI._applyRightClickTarget then
                EllesmereUI._applyRightClickTarget()
            end
            -- Not in every standalone build (EllesmereUI_BlizzardParty.lua).
            if EllesmereUI._applyHideBlizzardPartyFrame then EllesmereUI._applyHideBlizzardPartyFrame() end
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
            -- A standalone build that hides none by default leaves the game's setting alone.
            if EllesmereUI._ERRORS_DEFAULT and not EllesmereUI.DebugModeActive() then SetCVarSafe("scriptErrors", "0") end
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
            labels     = { spec = EllesmereUI.IS_FOREVER and "Class Overrides" or "Spec Overrides", cond = "Conditional Overrides" },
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
        wtext:SetText(IS_STANDALONE and EllesmereUI.L("This export includes the settings all your profiles share, which will overwrite the importing user's settings and should typically not be shared with standard profiles. THIS IS NOT RECOMMENDED for public sharing of profiles.")
            or EllesmereUI.L("This export includes cross profile settings that will overwrite the importing user's settings including Quality of Life, Hovercast and more that should typically not be shared with standard profiles. THIS IS NOT RECOMMENDED for public sharing of profiles."))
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
    -- A standalone build has no Presets tab (the presets are profiles of the suite), and no Overrides tab where its module can hold none.
    local profilePages = { PAGE_PROFILES, PAGE_PRESETS, PAGE_OVERRIDES, PAGE_FULLEXPORT }
    if not EllesmereUI._Offers("overrides") then table.remove(profilePages, 3) end
    if IS_STANDALONE then table.remove(profilePages, 2) end
    EllesmereUI:RegisterModule(PROFILES_KEY, {
        title       = IS_STANDALONE and "Profiles" or "Profiles & Presets",
        description = IS_STANDALONE and "Import, export and switch profiles."
            or "Import, export, and switch EllesmereUI profiles and presets.",
        pages       = profilePages,
        _ownPages   = IS_STANDALONE,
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
    if not IS_STANDALONE then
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
                EllesmereUI._thanksBtn = thanksBtn   -- Compare's import note hides it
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

    -- Reopening on the Profiles page builds its root again. Waits a frame: the
    -- open's own RefreshPage rebuilds the page only while no refresher is
    -- registered (the Backups view registers one).
    EllesmereUI:RegisterOnShow(function()
        if EllesmereUI:GetActiveModule() ~= PROFILES_KEY
           or EllesmereUI:GetActivePage() ~= PAGE_PROFILES
           or EllesmereUI._profilesRoot then return end
        C_Timer.After(0, function()
            if EllesmereUI:IsShown() and not EllesmereUI._profilesRoot
               and EllesmereUI:GetActiveModule() == PROFILES_KEY
               and EllesmereUI:GetActivePage() == PAGE_PROFILES then
                EllesmereUI:RefreshPage(true)
            end
        end)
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
