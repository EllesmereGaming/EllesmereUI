if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local _, EUI_NS = ...
EUI_NS = EUI_NS.__euiCoreNS or EUI_NS  -- standalone builds: the core's own table (EllesmereUI.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Profiles.lua
--
--  Global profile system: import/export, presets, spec assignment.
--  Handles serialization (LibDeflate + custom serializer) and profile
--  management across all EllesmereUI addons.
--
--  Load order (via TOC):
--    1. Libs/LibDeflate.lua
--    2. EllesmereUI_Lite.lua
--    3. EllesmereUI.lua
--    4. EllesmereUI_Widgets.lua
--    5. EllesmereUI_Presets.lua
--    6. EllesmereUI_Profiles.lua  -- THIS FILE
-------------------------------------------------------------------------------

local EllesmereUI = _G.EllesmereUI

-------------------------------------------------------------------------------
--  LibDeflate reference (loaded before us via TOC)
--  LibDeflate registers via LibStub, not as a global, so use LibStub to get it.
-------------------------------------------------------------------------------
local LibDeflate = LibStub and LibStub("LibDeflate", true) or _G.LibDeflate

-------------------------------------------------------------------------------
--  Addon registry: display-order list of all managed addons.
--  Each entry: { folder, display, svName }
--    folder  = addon folder name (matches _dbRegistry key)
--    display = human-readable name for the Profiles UI
--    svName  = SavedVariables name (e.g. "EllesmereUINameplatesDB")
--
--  All addons use _dbRegistry for profile access. Order matters for UI display.
-------------------------------------------------------------------------------
-- `suffix` is the rename-immune module id (the folder name minus the
-- "EllesmereUI" prefix). It NEVER contains the contiguous "EllesmereUI" token,
-- so the standalone packager's textual rename leaves it byte-identical in every
-- build. It is the anchor for the canonical export/import key (see below).
local ADDON_DB_MAP = {
    { folder = "EllesmereUIActionBars",        display = "Action Bars",         svName = "EllesmereUIActionBarsDB",        suffix = "ActionBars"        },
    { folder = "EllesmereUINameplates",        display = "Nameplates",          svName = "EllesmereUINameplatesDB",        suffix = "Nameplates"        },
    { folder = "EllesmereUIUnitFrames",        display = "Unit Frames",         svName = "EllesmereUIUnitFramesDB",        suffix = "UnitFrames"        },
    { folder = "EllesmereUICooldownManager",   display = "Cooldown Manager",    svName = "EllesmereUICooldownManagerDB",   suffix = "CooldownManager"   },
    { folder = "EllesmereUIResourceBars",      display = "Resource Bars",       svName = "EllesmereUIResourceBarsDB",      suffix = "ResourceBars"      },
    { folder = "EllesmereUIRaidFrames",       display = "Raid & Party Frames", svName = "EllesmereUIRaidFramesDB",        suffix = "RaidFrames"        },
    { folder = "EllesmereUIAuraBuffReminders", display = "AuraBuff Reminders",  svName = "EllesmereUIAuraBuffRemindersDB", suffix = "AuraBuffReminders" },
    -- v6.6 split-out addons (were previously bundled under the retired
    -- EllesmereUIBasics, removed from the suite v8.7.x).
    { folder = "EllesmereUIQoL",               display = "Quality of Life",     svName = "EllesmereUIQoLDB",               suffix = "QoL"               },
    -- BlizzardSkin itself is excluded: it stores settings on the shared
    -- EllesmereUIDB root, not through NewDB, so it has no module profile
    -- (its few per-profile keys -- disableWindowSkins, the character sheet
    -- style, the whole-UI window look -- sit on the profile root itself).
    -- Dragon Riding is the one exception inside that addon -- it owns a real
    -- per-profile DB (EllesmereUIDragonRidingDB) but ships as a file inside the
    -- BlizzardSkin addon, so it is NOT a separately loadable addon. hostAddon
    -- tells the loaded check (export strip + import/export checkboxes) to resolve
    -- "installed?" through the BlizzardSkin folder instead of the (nonexistent)
    -- EllesmereUIDragonRiding addon. Without this it would always be stripped.
    -- Its import/export row is Blizzard Skins+', on both clients: it also decides
    -- about the module's keys on the profile root (SKINS_ROOT_KEYS below).
    { folder = "EllesmereUIDragonRiding",      display = "Blizzard Skins+",     svName = "EllesmereUIDragonRidingDB",      suffix = "DragonRiding",     hostAddon = "EllesmereUIBlizzardSkin" },
    { folder = "EllesmereUIBags",              display = "Bags",                svName = "EllesmereUIBagsDB",              suffix = "Bags"              },
    { folder = "EllesmereUIMythicTimer",       display = "Mythic+ Tools",       svName = "EllesmereUIMythicTimerDB",       suffix = "MythicTimer"       },
    { folder = "EllesmereUIQuestTracker",      display = "Quest Tracker",       svName = "EllesmereUIQuestTrackerDB",      suffix = "QuestTracker"      },
    { folder = "EllesmereUIMinimap",           display = "Minimap",             svName = "EllesmereUIMinimapDB",           suffix = "Minimap"           },
    { folder = "EllesmereUIDamageMeters",     display = "Damage Meters",       svName = "EllesmereUIDamageMetersDB",      suffix = "DamageMeters"      },
    { folder = "EllesmereUIChat",             display = "Chat",                svName = "EllesmereUIChatDB",              suffix = "Chat"              },
    { folder = "EllesmereUIDataBars",         display = "DataBars",            svName = "EllesmereUIDataBarsDB",          suffix = "DataBars"          },
    { folder = "EllesmereUIQuickdraw",        display = "Quickdraw",           svName = "EllesmereUIQuickdrawDB",         suffix = "Quickdraw"         },
}
EllesmereUI._ADDON_DB_MAP = ADDON_DB_MAP

-- Blizzard Skins+' settings on the profile root. In a profile string they belong to
-- the module, whose own data is Dragon Riding's (hostAddon above).
local SKINS_FOLDER = "EllesmereUIDragonRiding"
local SKINS_ROOT_KEYS = { "disableWindowSkins", "chatBubbles", "tooltipFixedPos", "shardTransferPos" }

-- Does an import payload (addon keys already this build's) bring Blizzard Skins+?
-- WoW Forever has no Dragon Riding data: a string made there with the module carries
-- the mark skinsIncluded. Without it, it is an older string: a whole one brings the
-- module when it holds any of the keys, a subset one does not, since those held the
-- keys whatever was picked.
local function BringsSkins(payload)
    local data = payload.data
    if data.addons and data.addons[SKINS_FOLDER] then return true end
    if payload.client ~= "forever" then return false end
    if data.skinsIncluded then return true end
    if data.partialImport then return false end
    for _, k in ipairs(SKINS_ROOT_KEYS) do
        if data[k] ~= nil then return true end
    end
    return false
end

-- Strings from before Chat Bubbles sat on the profile root carry them in the Chat
-- data, under this build's key or the string's own.
local function LiftOldBubbles(data)
    local addons = data.addons
    local chat = addons and (addons.EllesmereUIChat or addons["Ellesmere" .. "UIChat"])
    if type(chat) == "table" and chat.chatBubbles then
        if data.chatBubbles == nil then data.chatBubbles = chat.chatBubbles end
        chat.chatBubbles = nil
    end
end

--- The import page's Blizzard Skins+ row: is the module in this decoded string?
function EllesmereUI.PayloadHasSkins(payload)
    LiftOldBubbles(payload.data)
    return BringsSkins(payload)
end

--- ... and what the row decided, written into the payload's data for ImportProfile:
--- ticked names the module (BringsSkins), unticked leaves its root keys out.
function EllesmereUI.PayloadPickSkins(data, picked)
    data.skinsIncluded = picked or nil
    if not picked then
        for _, k in ipairs(SKINS_ROOT_KEYS) do data[k] = nil end
    end
end

-------------------------------------------------------------------------------
--  Canonical addon keys (suite <-> standalone profile-string interop)
--
--  Profile strings key each addon's data by the addon FOLDER NAME. In a
--  standalone build the packager textually renames "EllesmereUI" -> the build's
--  token, so the local folder/db key (e.g. "EUIStandaloneBags") diverges from
--  the suite's ("EllesmereUIBags") and cross-build imports never match.
--
--  Fix: every exported string uses a CANONICAL key = the suite folder name,
--  which both builds can reconstruct. The packager renames only the CONTIGUOUS
--  token "EllesmereUI", so writing the prefix split as "Ellesmere".."UI" leaves
--  no contiguous match -- it stays "EllesmereUI" at runtime in EVERY build. The
--  bare `suffix` is likewise never a rename target, so canon = prefix..suffix ==
--  the suite folder name everywhere. Live DBs keep their own (renamed) folder;
--  only the serialized string is normalized. In the suite canon == folder, so
--  every translation is content-identity (no behavior change, no SV migration).
-------------------------------------------------------------------------------
local EUI_CANON_PREFIX = "Ellesmere" .. "UI"  -- split literal: rename-immune
local FOLDER_TO_CANON = {}
local CANON_TO_FOLDER = {}
-- folder -> the addon whose loaded-state proves this module is installed. Most
-- modules host themselves; a sub-module (e.g. Dragon Riding) maps to its host.
local FOLDER_HOST = {}
for _, entry in ipairs(ADDON_DB_MAP) do
    local canon = EUI_CANON_PREFIX .. (entry.suffix or "")
    entry.canon = canon
    FOLDER_TO_CANON[entry.folder] = canon
    CANON_TO_FOLDER[canon] = entry.folder
    FOLDER_HOST[entry.folder] = entry.hostAddon or entry.folder
end
-- Group Finder has no row in the lists above; its data travels under its suite
-- name all the same.
FOLDER_TO_CANON["EllesmereUIGroupFinder"] = EUI_CANON_PREFIX .. "GroupFinder"
CANON_TO_FOLDER[EUI_CANON_PREFIX .. "GroupFinder"] = "EllesmereUIGroupFinder"

-- Re-key an addons table from this build's local db.folder keys to canonical
-- keys (used on export). Unknown keys pass through unchanged.
local function AddonsToCanon(addons)
    if type(addons) ~= "table" then return addons end
    local out = {}
    for k, v in pairs(addons) do
        out[FOLDER_TO_CANON[k] or k] = v
    end
    return out
end

-- Re-key an addons table from canonical keys to this build's local db.folder
-- keys (used on import). Unknown keys pass through unchanged.
local function CanonToLocal(addons)
    if type(addons) ~= "table" then return addons end
    local out = {}
    for k, v in pairs(addons) do
        out[CANON_TO_FOLDER[k] or k] = v
    end
    return out
end

-- Spec and Conditional Overrides name their module too: in every setting key
-- (folder, "\31", path; EllesmereUI_SpecOverrides.lua) and in an entry's module.
-- A standalone build re-keys them in place, on a copy, wherever the addons table
-- is re-keyed: (root, true) to the suite's folder names, (root) to its own. Keys
-- already in the wanted form stay. Nil in the suite, whose names are the suite's.
local RekeyOverrides
if EllesmereUI._IS_STANDALONE then
    local CORE, OWN = "EllesmereUI", "EUIStandalone"
    local ownSuffix = (...):sub(#OWN + 1)
    local function ToCanon(folder)
        if folder:sub(1, #OWN) == OWN then return EUI_CANON_PREFIX .. folder:sub(#OWN + 1) end
        if folder:sub(1, #CORE) == CORE then return EUI_CANON_PREFIX .. folder:sub(#CORE + 1) end
        return folder
    end
    local function ToLocal(folder)
        if folder:sub(1, #EUI_CANON_PREFIX) ~= EUI_CANON_PREFIX then return folder end
        local suffix = folder:sub(#EUI_CANON_PREFIX + 1)
        return (suffix == ownSuffix and OWN or CORE) .. suffix
    end
    local function RekeyMap(t, conv)
        if type(t) ~= "table" then return end
        local moved
        for k, v in pairs(t) do
            local folder, rest = nil, ""
            if type(k) == "string" then
                folder, rest = k:match("^([^\31]+)(\31.*)$")
                if not folder then folder, rest = k, "" end
            end
            local new = folder and conv(folder)
            if new and new ~= folder then
                moved = moved or {}
                moved[k] = { new .. rest, v }
            end
        end
        for k in pairs(moved or {}) do t[k] = nil end
        for _, m in pairs(moved or {}) do t[m[1]] = m[2] end
    end
    function RekeyOverrides(root, toCanon)
        if type(root) ~= "table" then return end
        local conv = toCanon and ToCanon or ToLocal
        for _, field in ipairs({ "specOverrides", "condOverrides" }) do
            for _, entry in pairs(type(root[field]) == "table" and root[field] or {}) do
                if type(entry) == "table" then
                    if type(entry.module) == "string" then entry.module = conv(entry.module) end
                    RekeyMap(entry.tables, conv)
                    for _, map in pairs(type(entry.values) == "table" and entry.values or {}) do
                        RekeyMap(map, conv)
                    end
                end
            end
        end
        RekeyMap(root._ovRebank, conv)
    end
end

-------------------------------------------------------------------------------
--  Account data that must never travel in a profile string
--
--  These keys held per-character state -- character names, realms, classes,
--  gold balances, scan caches -- inside a module's profile blob, so a shared
--  profile carried the exporter's character list to everyone who imported it
--  (visible in the DataBars gold tooltip). They live top-level in EllesmereUIDB
--  now, but strings exported by older versions still carry them, and an
--  imported blob would otherwise sit in the recipient's profile and ride THEIR
--  next export -- propagating one player's characters indefinitely. So strip
--  on the way out AND on the way in.
--
--  The folder literals contain "EllesmereUI", which the standalone packager
--  renames to the build token, so they match the local keyspace on every
--  build; the canon lookup covers a decoded payload's canonical keys.
-------------------------------------------------------------------------------
local PRIVATE_ADDON_KEYS = {
    ["EllesmereUIDataBars"] = { "characters" },  -- gold record -> EllesmereUIDB.goldLedger
    ["EllesmereUIQoL"]      = { "chars" },       -- upgrade calc -> EllesmereUIDB.chars[guid].upgradeCalc
}
-- Read-only; Compare Profiles leaves these keys out of its counts.
EllesmereUI._PrivateAddonKeys = PRIVATE_ADDON_KEYS

-- Settings a shared string never carries, though the player's own backups
-- keep them (BackupExport): switches that act on the importer's items. A
-- profile made with them must not delete anyone else's items on import, so an
-- import takes none either, but for a restore of the player's own backup.
local SHARE_STRIPPED_ADDON_KEYS = {
    -- WoW Forever: Delete Extra Shards (and its Keep, Delete When Bags Open), Old Conjured Items
    ["EllesmereUIBags"] = { "bagShardTrim", "bagShardKeep", "bagShardOnOpen", "bagConjuredCleanup" },
    -- Split Compare's records: an import keeps the player's own (KeepOwnSplits)
    ["EllesmereUIMythicTimer"] = { "bestObjectiveSplits", "fastestRunSplits", "_activeRunSplits" },
}

-- Strip a key list's settings from an addons table, in place. Accepts either
-- keyspace (local folder keys before canonicalization on export, canonical
-- keys in a decoded payload), so one pass serves both directions.
local function StripAddonKeys(addons, list)
    if type(addons) ~= "table" then return end
    for folder, keys in pairs(list) do
        local blob = addons[folder] or addons[FOLDER_TO_CANON[folder] or folder]
        if type(blob) == "table" then
            for _, key in ipairs(keys) do blob[key] = nil end
        end
    end
end
local function StripPrivateAddonData(addons) StripAddonKeys(addons, PRIVATE_ADDON_KEYS) end

-- The boss split records of the profile in use go into the settings an import brings for
-- the Mythic+ Timer, which carry none of their own.
local function KeepOwnSplits(addons)
    local folder = "EllesmereUIMythicTimer"
    local blob = type(addons) == "table" and (addons[folder] or addons[FOLDER_TO_CANON[folder] or folder])
    local now = EllesmereUIDB and EllesmereUIDB.profiles and EllesmereUIDB.profiles[EllesmereUIDB.activeProfile or "Default"]
    local own = type(now) == "table" and type(now.addons) == "table" and now.addons[folder]
    if type(blob) ~= "table" or type(own) ~= "table" then return end
    for _, key in ipairs({ "bestObjectiveSplits", "fastestRunSplits" }) do
        if blob[key] == nil and type(own[key]) == "table" then blob[key] = EllesmereUI.Lite.DeepCopy(own[key]) end
    end
end

-- On-screen Quality of Life elements: the account-wide values a profile without
-- its own reads (EllesmereUI.QoLExtrasGet).
local QOL_FALLBACK_KEYS = {
    "repairWarning",
    "announceGroupDeaths", "groupDeathTextSize", "groupDeathRoleIcon", "groupDeathAlertPos",
    "groupDeathSound", "groupDeathSoundKey",
    "combatAlertEnabled", "combatAlertMode", "combatAlertTextSize", "combatAlertPos",
    "combatAlertEnterText", "combatAlertLeaveText", "combatAlertEnterColor", "combatAlertLeaveColor",
    "combatAlertEnterUseClassColor", "combatAlertLeaveUseClassColor", "alertsPos",
    "potionAlertEnabled", "potionAlertText", "potionAlertTextSize", "potionAlertColor",
    "potionAlertUseClassColor",
    "talentAlertEnabled", "talentAlertText", "talentAlertTextSize", "talentAlertColor",
    "talentAlertUseClassColor",
    "legacyAlertEnabled", "legacyAlertText", "legacyAlertTextSize", "legacyAlertColor",
    "legacyAlertUseClassColor",
    "durWarnThreshold", "durWarnTextSize", "durWarnColor", "durWarnYOffset", "durWarnPos",
    "durWarnIgnoreThrown", "waypointArrow",
    "targetDistanceEnabled", "targetDistanceFormat", "targetDistanceAlign", "targetDistanceAttach",
    "targetDistanceOffsetX", "targetDistanceOffsetY", "targetDistanceTextSize", "targetDistanceStrata",
    "targetDistancePos",
    "showFPS", "fpsTextSize", "fpsColorMode", "fpsColor", "fpsShowWorldMS", "fpsShowLocalMS",
    "fpsHideLabel", "fpsAttachToStats", "fpsUpdateInterval", "fpsPos",
    "showSecondaryStats", "coloredPercentages", "secondaryStatsAbbreviateLabels",
    "showSecondaryStatsRaw", "showSecondaryStatsBoth", "secondaryStatsColorMode",
    "secondaryStatsColor", "tertiaryStatsColorMode", "tertiaryStatsColor",
    "secondaryStatsOrder", "secondaryStatsHidden", "secondaryStatsPos",
}
local RESTED_FALLBACK_KEYS = {
    "showRestedIndicator", "restedIndicatorAnchor", "restedIndicatorAnimated",
    "restedIndicatorAnimatedSize", "restedIndicatorXOffset", "restedIndicatorYOffset",
}

-- Writes the account-wide values (root) a profile without its own reads into an
-- export copy's addons (local folder keys): the string has no other place for them.
local function FillAccountFallbacks(addons, root)
    if type(addons) ~= "table" or type(root) ~= "table" then return end
    local function Fill(t, k)
        if t[k] == nil and root[k] ~= nil then t[k] = EllesmereUI.Lite.DeepCopy(root[k]) end
    end
    local qol = addons["EllesmereUIQoL"]
    if type(qol) == "table" then
        for _, k in ipairs(QOL_FALLBACK_KEYS) do Fill(qol, k) end
        -- The crosshair's own values sit in the cursor's table.
        local cursor = type(qol.cursor) == "table" and qol.cursor or {}
        for k in pairs(root) do
            if type(k) == "string" and k:find("^crosshair") then Fill(cursor, k) end
        end
        if next(cursor) ~= nil then qol.cursor = cursor end
    end
    local uf = addons["EllesmereUIUnitFrames"]
    if type(uf) == "table" then
        local rested = type(uf.restedIndicator) == "table" and uf.restedIndicator or {}
        for _, k in ipairs(RESTED_FALLBACK_KEYS) do Fill(rested, k) end
        if next(rested) ~= nil then uf.restedIndicator = rested end
    end
    -- The old "show in combat" switch, as ns._ResolveTooltipMode reads it. Party
    -- frames with their own Extras settings get theirs, or they would take raid's.
    local rf = addons["EllesmereUIRaidFrames"]
    if type(rf) == "table" and root.showUnitTooltipsInCombat and rf.tooltipMode == nil then
        local sync = rf.partySyncSections
        if type(sync) == "table" and sync.rangeTooltip == false and rf.party_tooltipMode == nil then
            local shown = rf.party_showTooltip
            if shown == nil then shown = rf.showTooltip end
            rf.party_tooltipMode = shown == false and "never" or "always"
        end
        if rf.showTooltip ~= false then rf.tooltipMode = "always" end
    end
end

-------------------------------------------------------------------------------
--  Unlock-element key -> owning module (LOCAL folder) resolver
--
--  The selective-layout export/import attributes each anchor / size-match
--  relationship (keyed by unlock-element key) to a module so layout can be
--  exported per-module. Authoritative source is a passed-in folder (elem.folder
--  stamped at registration, or a payload keyToFolder value); this static
--  prefix/bare-word resolver is the fallback that covers every key in use today
--  (verified) plus any future key the authoritative source misses.
--
--  Returns a LOCAL folder name: the literals below contain "EllesmereUI", which
--  the standalone packager renames to the build token, so on each build this
--  matches the local selectedAddons keyspace and the stamped elem.folder. (Only
--  the payload keyToFolder is canonicalized -- see ExportProfile.) nil = unknown.
-------------------------------------------------------------------------------
local KEY_PREFIX_FOLDER = {
    ["CDM_"]   = "EllesmereUICooldownManager",
    ["TBB_"]   = "EllesmereUICooldownManager",
    ["ERB_"]   = "EllesmereUIResourceBars",
    ["ECHAT_"] = "EllesmereUIChat",
    ["EBS_"]   = "EllesmereUIMinimap",
    ["EQT_"]   = "EllesmereUIQuestTracker",
    ["EDR_"]   = "EllesmereUIBlizzardSkin",
    ["EMT_"]   = "EllesmereUIMythicTimer",
    ["EABR_"]  = "EllesmereUIAuraBuffReminders",
    ["RF_"]    = "EllesmereUIRaidFrames",
    ["ECL_"]   = "EllesmereUIQoL",
    ["EUI_"]   = "EllesmereUIQoL",
}
-- Bare-word (un-prefixed) keys, by owning module. These appear as anchor TARGETS
-- (e.g. a castbar anchored to "player", a bar anchored to "Bar4") even when the
-- child carries a stamped folder, so the resolver must know them.
local AB_BAREWORD = {
    MainBar=true, Bar2=true, Bar3=true, Bar4=true, Bar5=true, Bar6=true,
    Bar7=true, Bar8=true, StanceBar=true, PetBar=true, XPBar=true, RepBar=true,
    ExtraActionButton=true, EncounterBar=true, QueueStatus=true,
    MicroBar=true, BagBar=true,
}
-- WoW Forever never registers the House Favor bar: classify it statically
-- there so its anchor and size-match links keep travelling in exports.
if EllesmereUI.IS_FOREVER == true then AB_BAREWORD.FavorBar = true end
local UF_BAREWORD = {
    player=true, target=true, focus=true, pet=true, targettarget=true,
    focustarget=true, boss=true, classPower=true,
    playerCastbar=true, targetCastbar=true, focusCastbar=true, petCastbar=true,
}
-- providedFolder (already a local folder: elem.folder, or a payload value that
-- has been CanonToLocal'd) wins; the static resolution is the fallback.
local function ResolveKeyToFolder(key, providedFolder)
    if providedFolder then return providedFolder end
    if type(key) ~= "string" then return nil end
    for prefix, folder in pairs(KEY_PREFIX_FOLDER) do
        if key:sub(1, #prefix) == prefix then return folder end
    end
    if AB_BAREWORD[key] then return "EllesmereUIActionBars" end
    if UF_BAREWORD[key] then return "EllesmereUIUnitFrames" end
    return nil
end
EllesmereUI.ResolveKeyToFolder = ResolveKeyToFolder

-- Set of folders that have NO import/export checkbox (not in ADDON_DB_MAP), so
-- their anchor/match edges are never exported -- the element keeps its own saved
-- absolute position on import (decision: always export them unanchored): the
-- Dragon Riding cluster (EllesmereUIBlizzardSkin) and every Forever Essentials
-- element (their settings are all account-wide).
local NO_CHECKBOX_FOLDER = {}
do
    local has = {}
    for _, entry in ipairs(ADDON_DB_MAP) do has[entry.folder] = true end
    -- Any folder the resolver can return that isn't a checkbox module:
    for _, folder in pairs(KEY_PREFIX_FOLDER) do
        if not has[folder] then NO_CHECKBOX_FOLDER[folder] = true end
    end
    -- Stamped on its elements at registration (it has no key prefix of its own).
    NO_CHECKBOX_FOLDER["EllesmereUIForeverEssentials"] = true
end
EllesmereUI._NoCheckboxFolder = NO_CHECKBOX_FOLDER

-------------------------------------------------------------------------------
--  Serializer: Lua table <-> string (no AceSerializer dependency)
--  Handles: string, number, boolean, nil, table (nested), color tables
-------------------------------------------------------------------------------
local Serializer = {}

local function SerializeValue(v, parts)
    local t = type(v)
    if t == "string" then
        parts[#parts + 1] = "s"
        -- Length-prefixed to avoid delimiter issues
        parts[#parts + 1] = #v
        parts[#parts + 1] = ":"
        parts[#parts + 1] = v
    elseif t == "number" then
        parts[#parts + 1] = "n"
        parts[#parts + 1] = tostring(v)
        parts[#parts + 1] = ";"
    elseif t == "boolean" then
        parts[#parts + 1] = v and "T" or "F"
    elseif t == "nil" then
        parts[#parts + 1] = "N"
    elseif t == "table" then
        parts[#parts + 1] = "{"
        -- Serialize array part first (integer keys 1..n)
        local n = #v
        for i = 1, n do
            SerializeValue(v[i], parts)
        end
        -- Then hash part (non-integer keys, or integer keys > n)
        for k, val in pairs(v) do
            local kt = type(k)
            if kt == "number" and k >= 1 and k <= n and k == math.floor(k) then
                -- Already serialized in array part
            else
                parts[#parts + 1] = "K"
                SerializeValue(k, parts)
                SerializeValue(val, parts)
            end
        end
        parts[#parts + 1] = "}"
    end
end

function Serializer.Serialize(tbl)
    local parts = {}
    SerializeValue(tbl, parts)
    return table.concat(parts)
end

-- Deserializer Optional cooperative-yield hook: when set (async decode),
-- DeserializeValue calls it periodically with the current parse position so a wrapping
-- coroutine can spread the work across frames. nil (the default) keeps all synchronous
-- callers exactly as before.
local deserializeYieldHook
local deserializeOps = 0

-- A truncated s/n token (no delimiter, so no way to advance) flags the parse
-- and jumps past the end, so every enclosing table loop stops. Not error():
-- the async decode yields mid-parse, which a pcall would forbid.
local function Malformed(str)
    Serializer._malformed = true
    return nil, #str + 1
end

local function DeserializeValue(str, pos)
    if deserializeYieldHook then
        deserializeOps = deserializeOps + 1
        if deserializeOps >= 2048 then
            deserializeOps = 0
            deserializeYieldHook(pos)
        end
    end
    local tag = str:sub(pos, pos)
    if tag == "s" then
        -- Find the colon after the length
        local colonPos = str:find(":", pos + 1, true)
        if not colonPos then return Malformed(str) end
        local len = tonumber(str:sub(pos + 1, colonPos - 1))
        if not len or not (len >= 0) then return Malformed(str) end  -- negative/NaN would not advance
        local val = str:sub(colonPos + 1, colonPos + len)
        return val, colonPos + len + 1
    elseif tag == "n" then
        local semi = str:find(";", pos + 1, true)
        if not semi then return Malformed(str) end
        return tonumber(str:sub(pos + 1, semi - 1)), semi + 1
    elseif tag == "T" then
        return true, pos + 1
    elseif tag == "F" then
        return false, pos + 1
    elseif tag == "N" then
        return nil, pos + 1
    elseif tag == "{" then
        local tbl = {}
        local idx = 1
        local p = pos + 1
        while p <= #str do
            local c = str:sub(p, p)
            if c == "}" then
                return tbl, p + 1
            elseif c == "K" then
                -- Key-value pair
                local key, val
                key, p = DeserializeValue(str, p + 1)
                val, p = DeserializeValue(str, p)
                if key ~= nil then
                    tbl[key] = val
                end
            else
                -- Array element
                local val
                val, p = DeserializeValue(str, p)
                tbl[idx] = val
                idx = idx + 1
            end
        end
        return tbl, p
    end
    return nil, pos + 1
end

function Serializer.Deserialize(str)
    if not str or #str == 0 then return nil end
    -- The flag is shared module state and the async decode yields mid-parse: a
    -- decode run while another is parked keeps that one's flag as it found it.
    local prev = Serializer._malformed
    Serializer._malformed = nil
    local val, _ = DeserializeValue(str, 1)
    local bad = Serializer._malformed
    Serializer._malformed = prev
    if bad then return nil end
    return val
end

-- Install/clear the deserializer's cooperative-yield hook (async decode).
function Serializer.SetYieldHook(fn)
    deserializeYieldHook = fn
    deserializeOps = 0
end

EllesmereUI._Serializer = Serializer

-------------------------------------------------------------------------------
--  Deep copy utility
-------------------------------------------------------------------------------
local function DeepCopy(src, seen)
    if type(src) ~= "table" then return src end
    if seen and seen[src] then return seen[src] end
    if not seen then seen = {} end
    local copy = {}
    seen[src] = copy
    for k, v in pairs(src) do
        -- Skip frame references and other userdata that can't be serialized
        if type(v) ~= "userdata" and type(v) ~= "function" then
            copy[k] = DeepCopy(v, seen)
        end
    end
    return copy
end

local function DeepMerge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" and type(dst[k]) == "table" then
            DeepMerge(dst[k], v)
        else
            dst[k] = DeepCopy(v)
        end
    end
end

EllesmereUI._DeepCopy = DeepCopy

-------------------------------------------------------------------------------
--  Selective-layout core helpers (shared by export, import, and the
--  connectivity-aware checkbox UI). All operate on an unlockLayout table
--  { anchors, widthMatch, heightMatch, phantomBounds } and LOCAL folder keys.
-------------------------------------------------------------------------------

-- Build { [key] = localFolder } for every key referenced in an unlockLayout
-- (anchor children + targets, width/height-match children + values), using the
-- live registry's elem.folder first, then the owner list (an element that is not
-- registered: its module is off, or only another profile has it), then the static
-- resolver. Also returns a `stale` set of keys NOT in the live registry (deleted/other-spec bars) so the
-- caller can prune dead edges. Use at EXPORT time (needs the exporter registry).
function EllesmereUI.BuildLayoutKeyToFolder(ul)
    local reg = EllesmereUI._unlockRegisteredElements or {}
    local owner = EUI_NS.unlockKeyOwner  -- EUI_UnlockMode_Anchors.lua
    local k2f, stale = {}, {}
    local function add(key)
        if type(key) ~= "string" or k2f[key] ~= nil then return end
        local elem = reg[key]
        local folder = ResolveKeyToFolder(key, elem and elem.folder or owner[key] or owner[key:match("^%u+_")])
        if folder then k2f[key] = folder end
        if not elem then stale[key] = true end
    end
    if type(ul) == "table" then
        if type(ul.anchors) == "table" then
            for child, info in pairs(ul.anchors) do
                add(child)
                if type(info) == "table" then add(info.target) end
            end
        end
        if type(ul.widthMatch) == "table" then
            for child, target in pairs(ul.widthMatch) do add(child); add(target) end
        end
        if type(ul.heightMatch) == "table" then
            for child, target in pairs(ul.heightMatch) do add(child); add(target) end
        end
    end
    return k2f, stale
end

-- Match extras (widthMatchExtra / heightMatchExtra: childKey -> px) mean
-- something only beside their child's link, so they travel with it.
-- CopyLinkedExtras returns a new table of the extras whose child still has a
-- link in `links`. OverlayLinkedExtras gives every child linked in `links` its
-- extra from `extras`; a child without one there loses the extra `dst` held.
local function CopyLinkedExtras(extras, links)
    local out = {}
    if type(extras) == "table" and type(links) == "table" then
        for child, px in pairs(extras) do
            if links[child] ~= nil then out[child] = px end
        end
    end
    return out
end

local function OverlayLinkedExtras(dst, links, extras)
    if type(links) ~= "table" then return end
    if type(extras) ~= "table" then extras = nil end
    for child in pairs(links) do
        dst[child] = extras and extras[child] or nil
    end
end

-- Return a NEW unlockLayout keeping only entries whose BOTH endpoints resolve to
-- a folder in `folderSet` (set of LOCAL folders), with both endpoints live (not
-- stale), known, and NOT in a no-checkbox folder. This is the per-entry filter
-- that guarantees no retained relationship references an excluded module.
-- k2f/stale may be passed (e.g. import-side, built from payload meta) or omitted
-- (export-side, built from the live registry).
function EllesmereUI.FilterLayoutToFolders(ul, folderSet, k2f)
    if type(ul) ~= "table" then return ul end
    if not k2f then k2f = EllesmereUI.BuildLayoutKeyToFolder(ul) end
    -- Classification is by the static resolver (registry-independent) so this can
    -- never over-drop just because the unlock registry isn't fully populated yet.
    -- An edge survives only if BOTH endpoints classify to a folder in folderSet and
    -- neither is a no-checkbox module. (A dead/deleted-bar edge that happens to
    -- survive is harmless: its missing child frame just no-ops on apply.)
    local function endpointOK(key)
        if type(key) ~= "string" then return false end
        local f = k2f[key]
        if not f then return false end                     -- unclassifiable -> drop
        if NO_CHECKBOX_FOLDER[f] then return false end     -- never export no-checkbox edges
        return folderSet[f] == true                        -- both endpoints in S
    end
    -- Screen-edge targets (EUI_UnlockMode) exist on every install and belong to no
    -- module: a link TO one travels with its child's module. Target only -- a screen
    -- edge is never an anchor child or a size-match endpoint.
    local isEdge = EllesmereUI.IsScreenEdgeKey
    local out = { anchors = {}, widthMatch = {}, heightMatch = {}, phantomBounds = {} }
    if type(ul.anchors) == "table" then
        for child, info in pairs(ul.anchors) do
            if type(info) == "table" and endpointOK(child)
               and (endpointOK(info.target) or (isEdge and isEdge(info.target))) then
                out.anchors[child] = DeepCopy(info)
            end
        end
    end
    if type(ul.widthMatch) == "table" then
        for child, target in pairs(ul.widthMatch) do
            if endpointOK(child) and endpointOK(target) then out.widthMatch[child] = target end
        end
    end
    if type(ul.heightMatch) == "table" then
        for child, target in pairs(ul.heightMatch) do
            if endpointOK(child) and endpointOK(target) then out.heightMatch[child] = target end
        end
    end
    -- An extra survives only where its link did.
    out.widthMatchExtra  = CopyLinkedExtras(ul.widthMatchExtra,  out.widthMatch)
    out.heightMatchExtra = CopyLinkedExtras(ul.heightMatchExtra, out.heightMatch)
    return out
end

-- Union-find over modules: two folders share a component if any LIVE, non-no-
-- checkbox anchor/match edge connects them. Returns folderToMembers where
-- folderToMembers[folder] = { set of folders in folder's component }. A folder
-- with no cross-module edge is absent (treat as a singleton: just itself).
-- Drives the hard-couple checkbox auto-toggle. k2f/stale may be passed in.
function EllesmereUI.BuildModuleComponents(ul, k2f)
    if not k2f then k2f = EllesmereUI.BuildLayoutKeyToFolder(ul) end
    local parent = {}
    local function find(x)
        while parent[x] and parent[x] ~= x do x = parent[x] end
        return x
    end
    local function union(a, b)
        if not parent[a] then parent[a] = a end
        if not parent[b] then parent[b] = b end
        local ra, rb = find(a), find(b)
        if ra ~= rb then parent[ra] = rb end
    end
    local function edge(c, t)
        if type(c) ~= "string" or type(t) ~= "string" then return end
        local fc, ft = k2f[c], k2f[t]
        if not fc or not ft then return end
        if NO_CHECKBOX_FOLDER[fc] or NO_CHECKBOX_FOLDER[ft] then return end
        if fc ~= ft then union(fc, ft) end
    end
    if type(ul) == "table" then
        if type(ul.anchors) == "table" then
            for c, i in pairs(ul.anchors) do if type(i) == "table" then edge(c, i.target) end end
        end
        if type(ul.widthMatch) == "table" then for c, t in pairs(ul.widthMatch) do edge(c, t) end end
        if type(ul.heightMatch) == "table" then for c, t in pairs(ul.heightMatch) do edge(c, t) end end
    end
    local rootMembers = {}
    for f in pairs(parent) do
        local r = find(f)
        rootMembers[r] = rootMembers[r] or {}
        rootMembers[r][f] = true
    end
    local folderToMembers = {}
    for _, members in pairs(rootMembers) do
        for f in pairs(members) do folderToMembers[f] = members end
    end
    return folderToMembers
end

-- IMPORT side: build { [key] = CANON folder } for every key in an imported
-- unlockLayout. The payload's keyToFolder meta wins (already canonical); for any
-- key it lacks -- including ALL keys when importing an OLD string with no meta --
-- fall back to the static resolver (LOCAL) re-canonicalized via FOLDER_TO_CANON.
-- This is what keeps a meta-less string from classifying nothing and dropping the
-- whole layout. Matches selectedImports' CANON keyspace.
function EllesmereUI.BuildImportKeyToFolder(ul, metaK2F)
    metaK2F = metaK2F or {}
    local k2f = {}
    local function add(key)
        if type(key) ~= "string" or k2f[key] ~= nil then return end
        local f = metaK2F[key]
        if not f then
            local localF = ResolveKeyToFolder(key, nil)
            if localF then f = FOLDER_TO_CANON[localF] or localF end
        end
        if f then k2f[key] = f end
    end
    if type(ul) == "table" then
        if type(ul.anchors) == "table" then
            for c, i in pairs(ul.anchors) do add(c); if type(i) == "table" then add(i.target) end end
        end
        if type(ul.widthMatch) == "table" then for c, t in pairs(ul.widthMatch) do add(c); add(t) end end
        if type(ul.heightMatch) == "table" then for c, t in pairs(ul.heightMatch) do add(c); add(t) end end
    end
    return k2f
end

-- IMPORT merge: build the new profile's unlockLayout by merging the imported
-- (already module-filtered) relationships INTO the base (current-profile) layout,
-- PER MODULE. The new profile keeps the base's relationships for modules NOT
-- imported, and takes the imported relationships for modules that ARE imported.
-- Ownership is by the CHILD key's module (an anchor/match entry positions/sizes
-- its child). importedFolders = set of LOCAL folders being imported. For a full
-- import (every module) this reduces to "replace with imported" (every child is
-- owned by an imported module). LOCAL keyspace throughout.
function EllesmereUI.MergeImportedLayout(base, imported, importedFolders)
    base = (type(base) == "table") and base or {}
    imported = (type(imported) == "table") and imported or {}
    importedFolders = importedFolders or {}
    local out = {
        anchors       = DeepCopy(base.anchors       or {}),
        widthMatch    = DeepCopy(base.widthMatch    or {}),
        heightMatch   = DeepCopy(base.heightMatch   or {}),
        phantomBounds = DeepCopy(base.phantomBounds  or {}),
    }
    -- 1) Drop base entries OWNED by an imported module (child in importedFolders),
    --    so the imported module's layout fully replaces the base's for that module.
    --    Classify the BASE children via the live (recipient) registry + static
    --    resolver, since these are the recipient's own profile keys.
    local baseK2F = EllesmereUI.BuildLayoutKeyToFolder(base)
    local function childImported(child)
        local f = baseK2F[child]
        return f ~= nil and importedFolders[f] == true
    end
    for child in pairs(out.anchors)     do if childImported(child) then out.anchors[child]     = nil end end
    for child in pairs(out.widthMatch)  do if childImported(child) then out.widthMatch[child]  = nil end end
    for child in pairs(out.heightMatch) do if childImported(child) then out.heightMatch[child] = nil end end
    -- 2) Overlay the imported entries (already filtered to the imported modules).
    if type(imported.anchors) == "table" then
        for child, info in pairs(imported.anchors) do out.anchors[child] = DeepCopy(info) end
    end
    if type(imported.widthMatch) == "table" then
        for child, t in pairs(imported.widthMatch) do out.widthMatch[child] = t end
    end
    if type(imported.heightMatch) == "table" then
        for child, t in pairs(imported.heightMatch) do out.heightMatch[child] = t end
    end
    -- 3) Match extras follow their links: a kept base link keeps its extra, an
    --    imported link brings the import's extra (or none).
    out.widthMatchExtra  = CopyLinkedExtras(base.widthMatchExtra,  out.widthMatch)
    out.heightMatchExtra = CopyLinkedExtras(base.heightMatchExtra, out.heightMatch)
    OverlayLinkedExtras(out.widthMatchExtra,  imported.widthMatch,  imported.widthMatchExtra)
    OverlayLinkedExtras(out.heightMatchExtra, imported.heightMatch, imported.heightMatchExtra)
    return out
end

-- The modules whose links a string to share carries: a module that is off has no
-- data in it, so its links stay out too.
local function LoadedLayoutFolders()
    local set = {}
    for _, entry in ipairs(ADDON_DB_MAP) do
        if EllesmereUI.IsModuleAddonLoaded(entry.folder) then set[entry.folder] = true end
    end
    return set
end

-- Build the (filtered) unlockLayout + canonical keyToFolder meta to embed in an
-- export string, honoring the "Include layout" toggle and the selected modules.
--   unlockLayout : the profile's live layout (active profile == EllesmereUIDB.*)
--   includeLayout: false -> returns (nil, nil); no relationships embedded
--   folderSet    : set of LOCAL folders to keep (subset export); nil -> all
--                  checkbox modules (a backup, still drops no-checkbox edges);
--                  a full string to share passes LoadedLayoutFolders()
-- Returns (filteredUnlockLayout, meta) where meta.keyToFolder is CANONICAL.
function EllesmereUI.BuildExportUnlockLayout(unlockLayout, includeLayout, folderSet)
    if not includeLayout or type(unlockLayout) ~= "table" then return nil, nil end
    if not folderSet then
        folderSet = {}
        for _, entry in ipairs(ADDON_DB_MAP) do folderSet[entry.folder] = true end
    end
    local k2f = EllesmereUI.BuildLayoutKeyToFolder(unlockLayout)
    local filtered = EllesmereUI.FilterLayoutToFolders(unlockLayout, folderSet, k2f)
    local meta = { keyToFolder = {} }
    local function addMeta(key)
        if type(key) == "string" and meta.keyToFolder[key] == nil then
            local localF = k2f[key]
            if localF then meta.keyToFolder[key] = FOLDER_TO_CANON[localF] or localF end
        end
    end
    for c, i in pairs(filtered.anchors)     do addMeta(c); if type(i) == "table" then addMeta(i.target) end end
    for c, t in pairs(filtered.widthMatch)  do addMeta(c); addMeta(t) end
    for c, t in pairs(filtered.heightMatch) do addMeta(c); addMeta(t) end
    return filtered, meta
end



-------------------------------------------------------------------------------
--  Profile DB helpers
--  Profiles are stored in EllesmereUIDB.profiles = { [name] = profileData }
--  profileData = {
--      addons = { [folderName] = <snapshot of that addon's profile table> },
--      fonts  = <snapshot of EllesmereUIDB.fonts>,
--      customColors = <snapshot of EllesmereUIDB.customColors>,
--      darkMode = <per-profile Dark Mode palette + class/power/resource darken>,
--      numberFormat = <per-profile Number Format, EllesmereUI_NumberFormat.lua>,
--  }
--  EllesmereUIDB.activeProfile = "Default"  (name of active profile)
--  EllesmereUIDB.profileOrder  = { "Default", ... }
--  EllesmereUIDB.specProfiles  = { [specID] = "profileName" }
-------------------------------------------------------------------------------
local function GetProfilesDB()
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.profiles then EllesmereUIDB.profiles = {} end
    if not EllesmereUIDB.profileOrder then EllesmereUIDB.profileOrder = {} end
    if not EllesmereUIDB.specProfiles then EllesmereUIDB.specProfiles = {} end
    return EllesmereUIDB
end
EllesmereUI.GetProfilesDB = GetProfilesDB

-------------------------------------------------------------------------------
--  Anchor offset format conversion
--
--  Anchor offsets were originally stored relative to the target's center
--  (format version 0/nil). The current system stores them relative to
--  stable edges (format version 1):
--    TOP/BOTTOM: offsetX relative to target LEFT edge
--    LEFT/RIGHT: offsetY relative to target TOP edge
--
--- Check if an addon is loaded
local IsAddonLoaded = C_AddOns.IsAddOnLoaded

--- Is the module behind this profile folder actually installed/loaded?
--- Resolves through hostAddon for sub-modules (e.g. Dragon Riding lives inside
--- the BlizzardSkin addon, so its folder is never a loadable addon on its own).
--- Unknown folders fall back to a direct check so behaviour is unchanged.
function EllesmereUI.IsModuleAddonLoaded(folder)
    return IsAddonLoaded(FOLDER_HOST[folder] or folder)
end

--- Builds a profile unlockLayout snapshot (anchors + size matches + phantom
--- bounds). CONTRACT: unlockLayout snapshots hold BASELINE links only -- the
--- restore side writes them into the live globals and resets the active
--- unlock-layer pointer, ASSERTING baseline. While a spec/conditional
--- group's unlock layer is live, the live globals hold that layer's links:
--- snapshotting them raw stamped a group fork as the profile's "baseline",
--- and the next layer harvest banked the fork into baselineLayout
--- permanently (the default-layout corruption class). Unlock Save & Exit
--- already honors this via SpecOverrides_UnlockBaselineLinks; every profile
--- snapshot writer must go through here. TBB child-role entries are
--- per-spec bucket data that layers never carry -- they ride from live so a
--- baseline-sourced snapshot does not drop them (mirrors ApplyLayer).
local function SnapshotUnlockLayout()
    if not EllesmereUIDB then return nil end
    local ba, bwm, bhm, bwx, bhx
    if EllesmereUI.SpecOverrides_UnlockBaselineLinks then
        ba, bwm, bhm, bwx, bhx = EllesmereUI.SpecOverrides_UnlockBaselineLinks()
    end
    local snap = {
        anchors       = DeepCopy(ba  or EllesmereUIDB.unlockAnchors     or {}),
        widthMatch    = DeepCopy(bwm or EllesmereUIDB.unlockWidthMatch  or {}),
        heightMatch   = DeepCopy(bhm or EllesmereUIDB.unlockHeightMatch or {}),
        -- Match extras ride with the links, from the same source.
        widthMatchExtra  = DeepCopy(bwx or EllesmereUIDB.unlockWidthMatchExtra  or {}),
        heightMatchExtra = DeepCopy(bhx or EllesmereUIDB.unlockHeightMatchExtra or {}),
        phantomBounds = DeepCopy(EllesmereUIDB.phantomBounds or {}),
    }
    -- Links to Tracking Bars: the ones every spec shares, not the current spec's.
    if EllesmereUI._TBBShareLinks then EllesmereUI._TBBShareLinks(snap.anchors) end
    if ba then
        for k, v in pairs(EllesmereUIDB.unlockAnchors or {}) do
            if type(k) == "string" and k:find("^TBB_%d+$") then snap.anchors[k] = DeepCopy(v) end
        end
        for k, v in pairs(EllesmereUIDB.unlockWidthMatch or {}) do
            if type(k) == "string" and k:find("^TBB_%d+$") then snap.widthMatch[k] = v end
        end
        for k, v in pairs(EllesmereUIDB.unlockHeightMatch or {}) do
            if type(k) == "string" and k:find("^TBB_%d+$") then snap.heightMatch[k] = v end
        end
        for k, v in pairs(EllesmereUIDB.unlockWidthMatchExtra or {}) do
            if type(k) == "string" and k:find("^TBB_%d+$") then snap.widthMatchExtra[k] = v end
        end
        for k, v in pairs(EllesmereUIDB.unlockHeightMatchExtra or {}) do
            if type(k) == "string" and k:find("^TBB_%d+$") then snap.heightMatchExtra[k] = v end
        end
    end
    return snap
end
-- Read-only; Compare Profiles counts the active profile's live links with it.
EllesmereUI._SnapshotUnlockLayout = SnapshotUnlockLayout

--- The default links of a new install, where none is set: each unit frame cast bar
--- under its frame, at the frame's width. Given the anchor and the width match table.
function EllesmereUI._SeedCastbarLinks(anchors, widthMatch)
    for _, unit in ipairs({ "player", "target", "focus", "pet" }) do
        local cb = unit .. "Castbar"
        if not anchors[cb] then anchors[cb] = { target = unit, side = "BOTTOM" } end
        if not widthMatch[cb] then widthMatch[cb] = unit end
    end
end

--- Stamp-on-first-touch: a profile with NO unlockLayout snapshot gets one
--- recorded the moment it is activated, sourced from the current (baseline-
--- resolved) live links. This replaces the old "leave the live unlock data
--- untouched" inherit: the inherited links were never RECORDED, so they
--- mutated with every subsequent switch, got baked into whatever profile was
--- switched away from next, and broke the restore contract that snapshots
--- always hold baseline links. Callers stamp BEFORE flipping activeProfile
--- so the baseline source resolves against the OUTGOING store (the store the
--- live tables actually belong to). Brand-new profiles also receive the
--- castbar anchor/width-match defaults the old first-touch branch seeded.
local function StampUnlockLayoutIfMissing(prof)
    if not prof or prof.unlockLayout ~= nil then return end
    local snap = SnapshotUnlockLayout()
    if not snap then return end
    EllesmereUI._SeedCastbarLinks(snap.anchors, snap.widthMatch)
    prof.unlockLayout = snap
end

--- Hands the active profile's synced modules to the other members of their groups. Runs
--- before another profile takes over: the handoff in RepointAllDBs reaches only the incoming
--- one, and only when that is a member too. A module that is off here cannot have changed
--- since its last push. True when the active profile is in any group.
local function PushSyncGroups()
    local active = EllesmereUIDB.activeProfile or "Default"
    local isMember = false
    for folder, targets in pairs(EllesmereUIDB.syncedModules or {}) do
        if type(targets) == "table" and targets[active] then
            isMember = true
            if EllesmereUI.IsModuleAddonLoaded(folder) then
                EllesmereUI.SyncModuleToProfiles(folder, targets)
            end
        end
    end
    return isMember
end

--- Re-point all db.profile references to the given profile name.
--- Called when switching profiles so addons see the new data immediately.
local function RepointAllDBs(profileName)
    if not EllesmereUIDB.profiles then EllesmereUIDB.profiles = {} end
    if type(EllesmereUIDB.profiles[profileName]) ~= "table" then
        EllesmereUIDB.profiles[profileName] = {}
    end
    local profileData = EllesmereUIDB.profiles[profileName]
    if not profileData.addons then
        -- No module ever stored anything in it: a new profile (DeleteProfile's Default)
        profileData.addons = {}
        EllesmereUI.StampNewProfile(profileData)
    end

    -- Sync handoff: pull synced module data from the outgoing profile into the incoming
    -- one, so a group member is current the moment it loads. activeProfile is already
    -- set to the new name by callers, so the copy MUST source from the registry's
    -- not-yet-repointed profile name -- SyncModuleToProfiles cannot be used here (it
    -- sources from the active profile, which is already the incoming one). Mirror
    -- group: the pull only happens when BOTH the outgoing and the incoming profile are
    -- members of the module's group; a profile outside the group never pushes into it.
    local sm = EllesmereUIDB.syncedModules
    if sm then
        local reg = EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry
        local outName = reg and reg[1] and reg[1]._profileName or "Default"
        local outProf = EllesmereUIDB.profiles[outName]
        if outProf and outProf.addons and outName ~= profileName then
            for folder, targets in pairs(sm) do
                if type(targets) == "table" and targets[profileName] and targets[outName]
                   and outProf.addons[folder] then
                    -- Override-owned settings never sync: merge both profiles'
                    -- override-entry paths into the static exclusions
                    -- (fail-open -- a derive error keeps the static set).
                    local exclusions = EllesmereUI._syncExclusions and EllesmereUI._syncExclusions[folder]
                    local exFn = EllesmereUI._SyncExclusionsWithOverrides
                    if exFn then
                        local ok, m = pcall(exFn, folder, exclusions, outProf, profileData)
                        if ok and m then exclusions = m end
                    end
                    local dst = profileData.addons[folder]
                    if not (exclusions and next(exclusions)) then
                        profileData.addons[folder] = DeepCopy(outProf.addons[folder])
                    elseif type(dst) == "table" then
                        -- Overlay leaf-by-leaf so excluded keys (including
                        -- nested and wildcard paths) keep the dest's values
                        EllesmereUI._SelectiveOverlay(outProf.addons[folder], dst, exclusions, DeepCopy)
                    else
                        -- First sync to this profile: no dest values to preserve
                        profileData.addons[folder] = EllesmereUI._SelectiveCopy(outProf.addons[folder], exclusions)
                    end
                end
            end
        end
    end

    local registry = EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry
    if not registry then return end
    for _, db in ipairs(registry) do
        local folder = db.folder
        if folder then
            if type(profileData.addons[folder]) ~= "table" then
                profileData.addons[folder] = {}
            end
            db.profile = profileData.addons[folder]
            db._profileName = profileName
            -- Re-merge defaults so new profile has all keys
            if db._profileDefaults then
                EllesmereUI.Lite.DeepMergeDefaults(db.profile, db._profileDefaults)
            end
        end
    end
    -- Restore unlock layout from the profile. Callers stamp a missing snapshot BEFORE
    -- flipping activeProfile (see StampUnlockLayoutIfMissing); this is the last-resort
    -- stamp for any flow that missed it. By now the flip already happened, so the
    -- baseline source resolves against the INCOMING store -- for a truly snapshot-less
    -- profile that store is empty and the stamp records raw live (the old inherit, but
    -- RECORDED: the links stop mutating on every switch and the baseline restore
    -- contract holds from here on).
    local ul = profileData.unlockLayout
    if not ul then
        StampUnlockLayoutIfMissing(profileData)
        ul = profileData.unlockLayout
    end
    if ul then
        EllesmereUIDB.unlockAnchors     = DeepCopy(ul.anchors      or {})
        EllesmereUIDB.unlockWidthMatch  = DeepCopy(ul.widthMatch   or {})
        EllesmereUIDB.unlockHeightMatch = DeepCopy(ul.heightMatch  or {})
        EllesmereUIDB.phantomBounds     = DeepCopy(ul.phantomBounds or {})
        -- Match extras always restore with the links: a snapshot without them
        -- restores none, never the outgoing profile's.
        EllesmereUIDB.unlockWidthMatchExtra  = DeepCopy(ul.widthMatchExtra  or {})
        EllesmereUIDB.unlockHeightMatchExtra = DeepCopy(ul.heightMatchExtra or {})
        -- unlockLayout snapshots always carry BASELINE links (CommitPositions
        -- sources them from the stored baseline layout while a group layer is
        -- live), so live now holds the baseline: reset the incoming profile's
        -- active-layer pointer to match. SpecOverrides_ApplyUnlock re-applies
        -- the right group layer for the incoming spec right after.
        if EllesmereUI.SpecOverrides_UnlockResetActive then
            EllesmereUI.SpecOverrides_UnlockResetActive(profileData)
        end
        -- Buff Manager forks have NO baseline snapshot restore (the RF addon
        -- profile is the live data and travels with the blob), so their
        -- pointer stays consistent -- only orphan pointers are healed.
        if EllesmereUI.SpecOverrides_BmResetActive then
            EllesmereUI.SpecOverrides_BmResetActive(profileData)
        end
        if EllesmereUI.SpecOverrides_DmResetActive then
            EllesmereUI.SpecOverrides_DmResetActive(profileData)
        end
        -- Tracking Bar link entries in the snapshot are stale copies of whichever spec
        -- last saved unlock mode -- TBB links are per-spec (CDM-owned buckets).
        -- Re-assert the active spec's own entries over the freshly restored stores.
        if EllesmereUI._TBBRestoreUnlockLinks then
            EllesmereUI._TBBRestoreUnlockLinks()
        end
    end
    -- (Castbar anchor defaults for brand-new profiles are seeded into the
    -- stamped snapshot by StampUnlockLayoutIfMissing and arrive via the
    -- restore above -- re-seeding live on every load would clobber a user's
    -- deliberate un-anchor the next time the profile is applied.)
    -- Restore fonts and custom colors from the profile
    if profileData.fonts then
        local fontsDB = EllesmereUI.GetFontsDB()
        for k in pairs(fontsDB) do fontsDB[k] = nil end
        for k, v in pairs(profileData.fonts) do fontsDB[k] = DeepCopy(v) end
        if fontsDB.global      == nil then fontsDB.global      = "Expressway" end
        if fontsDB.outlineMode == nil then fontsDB.outlineMode = "shadow"     end
        -- The fonts DB was just rewritten in place; drop the resolution cache.
        EllesmereUI.InvalidateFontCache()
    end
    -- Custom colors: a section with "Apply to All Profiles" ON (default) keeps its
    -- shared palette whatever the active profile, so nothing to re-apply on switch.
    -- A per-profile section (toggle OFF) DOES change with the active profile, so
    -- re-apply when any section is per-profile. GetCustomColorsDB() resolves the
    -- right tables LIVE (edits write straight to the profiles' own customColors --
    -- never a wipe/restore, which is what once let a combat-end spec switch reset
    -- colors). ApplyColorsToOUF self-guards combat on its action-bar branch.
    if EllesmereUIDB and EllesmereUI.AnyColorSectionPerProfile() and EllesmereUI.ApplyColorsToOUF then
        EllesmereUI.ApplyColorsToOUF()
    end
    -- Dark Mode settings are ALWAYS per-profile, so the active profile's dark
    -- palette + darken amounts change on every repoint. Re-read and repaint.
    -- RefreshDarkMode() also runs ApplyColorsToOUF, so the (possibly different)
    -- darken propagates to class/power colors even in global color mode.
    EllesmereUI.RefreshDarkMode()
    -- Number Format is per-profile too: drop the resolved configs and redraw.
    EllesmereUI.RefreshNumberFormat()
    -- Sidebar sync icons key off the ACTIVE profile's group membership;
    -- re-evaluate them on every repoint (switch/create/delete/rename/import)
    if EllesmereUI._syncRefreshFns then
        for _, fn in pairs(EllesmereUI._syncRefreshFns) do fn() end
    end
    -- The account-wide window skins follow the whole-UI look of the profile
    -- now active (Blizz UI Enhanced; nil while that module is disabled).
    -- Skins install at load: the switch sites offer the reload.
    if EllesmereUI.ReconcileWindowSkinLook then
        EllesmereUI.ReconcileWindowSkinLook()
    end
end

-------------------------------------------------------------------------------
--  ResolveSpecProfile
--
--  Single authoritative function that resolves the current spec's target
--  profile name. Used by both PreSeedSpecProfile (before OnEnable) and the
--  runtime spec event handler.
--
--  Resolution order:
--    1. Cached spec from EllesmereUIDB.chars[guid].lastSpec (reliable across sessions)
--    2. Live C_SpecializationInfo.GetSpecialization() API (available after ADDON_LOADED for
--       returning characters, may be nil for brand-new characters)
--
--  Returns: targetProfileName, resolvedSpecID, charKey  -- or nil if no
--           spec assignment exists or spec cannot be resolved yet.
-------------------------------------------------------------------------------
local function ResolveSpecProfile()
    if not EllesmereUIDB then return nil end
    local specProfiles = EllesmereUIDB.specProfiles
    if not specProfiles or not next(specProfiles) then return nil end

    local charKey = EllesmereUI.CharGUID()
    local mine = EllesmereUI.CharEntry(true)

    -- Prefer cached spec from last session (always reliable)
    local resolvedSpecID = mine and mine.lastSpec

    -- Fall back to live API if no cached value
    if not resolvedSpecID then
        local specIdx = C_SpecializationInfo.GetSpecialization()
        if specIdx and specIdx > 0 then
            local liveSpecID = C_SpecializationInfo.GetSpecializationInfo(specIdx)
            if liveSpecID then
                resolvedSpecID = liveSpecID
                if mine then mine.lastSpec = resolvedSpecID end
            end
        end
    end

    if not resolvedSpecID then return nil end

    -- SpecFor: WoW Forever reports one spec per class; its class counts as
    -- every retail spec (the first assigned one in class order wins).
    local targetProfile = specProfiles[EllesmereUI.SpecFor(resolvedSpecID, EllesmereUI.SpecHasEntry, specProfiles)]
    if not targetProfile then return nil end

    local profiles = EllesmereUIDB.profiles
    if not profiles or not profiles[targetProfile] then return nil end

    return targetProfile, resolvedSpecID, charKey
end

-------------------------------------------------------------------------------
--  Specs with no assigned profile
--
--  EllesmereUIDB.unassignedSpecRule: "back" = such a spec goes back to the last
--  profile used that no spec has (lastNonSpecProfile), after a spec change and
--  at a login; "stay" = it keeps the active profile; nil = the player has not
--  been asked yet (CheckUnassigned, in the spec handler below).
--  EllesmereUIDB.profileSession = { char, picked }: the GUID of the character
--  playing (PreSeedSpecProfile sets it at every load), and whether it chose the
--  active profile itself.
-------------------------------------------------------------------------------
local function IsSpecAssigned(db, name)
    for _, pName in pairs(db.specProfiles) do
        if pName == name then return true end
    end
    return false
end

-- Called before the active profile changes to name.
local function NoteProfileChange(db, name)
    local outgoing = db.activeProfile or "Default"
    if db.profiles[outgoing] and not IsSpecAssigned(db, outgoing) then
        db.lastNonSpecProfile = outgoing
    end
    local session = db.profileSession
    if session then session.picked = ResolveSpecProfile() ~= name or nil end
end

-- The profile a spec with none assigned goes back to; nil while the active one
-- is not a spec's, is this character's own choice, or every profile has a spec.
local function UnassignedFallback()
    local db = GetProfilesDB()
    if not IsSpecAssigned(db, db.activeProfile or "Default") then return nil end
    local session = db.profileSession
    if session and session.picked then return nil end
    local last = db.lastNonSpecProfile
    if last and db.profiles[last] and not IsSpecAssigned(db, last) then return last end
    for _, name in ipairs(db.profileOrder) do
        if db.profiles[name] and not IsSpecAssigned(db, name) then return name end
    end
end

-------------------------------------------------------------------------------
--  Spec profile pre-seed
--
--  Runs once just before child addon OnEnable calls, after all OnInitialize
--  calls have completed (so all NewDB calls have run).
--  At this point the spec API is available, so we can resolve the current
--  spec and re-point all db.profile references to the correct profile table
--  in the central store before any addon builds its UI.
--
--  This is the sole pre-OnEnable resolution point. NewDB reads activeProfile
--  as-is (defaults to "Default" or whatever was saved from last session).
-------------------------------------------------------------------------------

--- Called by EllesmereUI_Lite just before child addon OnEnable calls fire.
--- Uses ResolveSpecProfile() to determine the correct profile, then
--- re-points all db.profile references via RepointAllDBs.
function EllesmereUI.PreSeedSpecProfile()
    local targetProfile, resolvedSpecID = ResolveSpecProfile()
    -- Another character than last time is a login, never a /reload.
    local otherChar
    if EllesmereUIDB then
        local guid, session = EllesmereUI.CharGUID(), EllesmereUIDB.profileSession
        otherChar = guid and session and session.char and session.char ~= guid
        if not session or session.char ~= guid then EllesmereUIDB.profileSession = { char = guid } end
    end
    if not targetProfile then
        -- No spec assignment resolved; lock auto-save if spec profiles exist
        if EllesmereUIDB and EllesmereUIDB.specProfiles and next(EllesmereUIDB.specProfiles) then
            EllesmereUI._profileSaveLocked = true
        end
        -- Go back before the modules build, so nothing needs a reload. Any other
        -- login is left to the spec handler, which knows it from a /reload.
        if otherChar and EllesmereUIDB.unassignedSpecRule == "back" and not InCombatLockdown() then
            local mine = EllesmereUI.CharEntry()
            if mine and mine.lastSpec then targetProfile = UnassignedFallback() end
        end
        if not targetProfile then return end
    elseif EllesmereUIDB.profileSession then
        -- The spec's own profile loads: an earlier choice by hand is over.
        EllesmereUIDB.profileSession.picked = nil
    end

    -- Stamp BEFORE the flip: the baseline source must resolve against the
    -- OUTGOING store the live link tables belong to.
    StampUnlockLayoutIfMissing(EllesmereUIDB.profiles and EllesmereUIDB.profiles[targetProfile])
    EllesmereUIDB.activeProfile = targetProfile
    RepointAllDBs(targetProfile)
    EllesmereUI._preSeedComplete = true
end

--- Get the live profile table for an addon.
--- All addons use _dbRegistry (which points into
--- EllesmereUIDB.profiles[active].addons[folder]).
local function GetAddonProfile(entry)
    if EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry then
        for _, db in ipairs(EllesmereUI.Lite._dbRegistry) do
            if db.folder == entry.folder then
                return db.profile
            end
        end
    end
    return nil
end

--- Snapshot the current state of all loaded addons into a profile data table
function EllesmereUI.SnapshotAllAddons()
    local data = { addons = {} }
    for _, entry in ipairs(ADDON_DB_MAP) do
        -- Host-aware: Dragon Riding's folder is not a loadable addon (it lives
        -- inside BlizzardSkin), so a bare IsAddonLoaded(entry.folder) would drop
        -- it from every full-profile export. IsModuleAddonLoaded resolves through
        -- the hostAddon, matching the per-addon export path (ExportProfile).
        if EllesmereUI.IsModuleAddonLoaded(entry.folder) then
            local profile = GetAddonProfile(entry)
            if profile then
                data.addons[entry.folder] = DeepCopy(profile)
            end
        end
    end
    -- Include global font and color settings
    data.fonts = DeepCopy(EllesmereUI.GetFontsDB())
    local cc = EllesmereUI.GetCustomColorsDB()
    data.customColors = DeepCopy(cc)
    -- Dark Mode palette + darken amounts (always the active profile's own).
    data.darkMode = DeepCopy(EllesmereUI.GetDarkModeDB())
    data.numberFormat = DeepCopy(EllesmereUI.GetNumberFormatDB())
    -- Spec Overrides ride with the profile (freshen the current spec's stored
    -- values from live first so exports never lag recent edits).
    if EllesmereUI.SpecOverrides_HarvestCurrent then
        EllesmereUI.SpecOverrides_HarvestCurrent()
    end
    do
        local prof = EllesmereUIDB and EllesmereUIDB.profiles
            and EllesmereUIDB.profiles[EllesmereUIDB.activeProfile or "Default"]
        if prof and type(prof.specOverrides) == "table" and #prof.specOverrides > 0 then
            data.specOverrides = DeepCopy(prof.specOverrides)
        end
        if prof and type(prof.specOverrideGroups) == "table" and #prof.specOverrideGroups > 0 then
            data.specOverrideGroups = DeepCopy(prof.specOverrideGroups)
            data.specOverrideNextId = prof.specOverrideNextId
        end
        if prof and type(prof.condOverrideGroups) == "table" and #prof.condOverrideGroups > 0 then
            data.condOverrideGroups = DeepCopy(prof.condOverrideGroups)
        end
        if prof and type(prof.condOverrides) == "table" and #prof.condOverrides > 0 then
            data.condOverrides = DeepCopy(prof.condOverrides)
        end
        if prof and type(prof.condUnlockOverrides) == "table" then
            data.condUnlockOverrides = DeepCopy(prof.condUnlockOverrides)
        end
        if prof and type(prof.specUnlockOverrides) == "table" then
            data.specUnlockOverrides = DeepCopy(prof.specUnlockOverrides)
        end
        if prof and type(prof.condBmOverrides) == "table" then
            data.condBmOverrides = DeepCopy(prof.condBmOverrides)
        end
        if prof and type(prof.specBmOverrides) == "table" then
            data.specBmOverrides = DeepCopy(prof.specBmOverrides)
        end
        if prof and type(prof.condDmOverrides) == "table" then
            data.condDmOverrides = DeepCopy(prof.condDmOverrides)
        end
        if prof and type(prof.specDmOverrides) == "table" then
            data.specDmOverrides = DeepCopy(prof.specDmOverrides)
        end
        if prof and type(prof.unlockOverrideAnchors) == "table" then
            data.unlockOverrideAnchors = DeepCopy(prof.unlockOverrideAnchors)
        end
        if prof and EllesmereUI.IsModuleAddonLoaded(SKINS_FOLDER) then
            for _, k in ipairs(SKINS_ROOT_KEYS) do data[k] = DeepCopy(prof[k]) end
            data.skinsIncluded = true
        end
    end
    -- Include unlock mode layout data (anchors, size matches). Baseline-
    -- sourced while a group layer is live (see SnapshotUnlockLayout).
    if EllesmereUIDB then
        data.unlockLayout = SnapshotUnlockLayout()
        -- UI accent color (per-profile). Serialize the RESOLVED accent so an
        -- imported profile reproduces the source's visible accent regardless of
        -- whether it came from an explicit per-profile value or the fallback.
        local u, r, g, b = EllesmereUI.ResolveProfileAccent(EllesmereUI.GetActiveProfileData())
        -- Serialize useClass explicitly (false included) so an imported custom
        -- profile reports the right mode to the swatch on a character whose
        -- global useClassAccentColor is true.
        data.euiAccent = { useClass = u, custom = (not u) and { r = r, g = g, b = b } or nil }
    end
    return data
end

--- Apply imported profile data into the live db.profile tables.
--- Used by import to write external data into the active profile.
--- For normal profile switching, use SwitchProfile (which calls RepointAllDBs).
function EllesmereUI.ApplyProfileData(profileData)
    if not profileData or not profileData.addons then return end

    -- An open unlock session's snapshots and pending edits belong to the
    -- OUTGOING data about to be replaced: discard-close before the wipe
    -- (mirrors SwitchProfile / spec changes / condition flips).
    if EllesmereUI._unlockModeSessionActive and EllesmereUI.ForceCloseUnlockDiscard then
        EllesmereUI.ForceCloseUnlockDiscard()
    end

    -- Any open editing-as session (spec group / conditional / Default view) must close
    -- BEFORE the live tables are wiped and refilled: the exits bank against the
    -- outgoing store, and the post-apply establish (Conditions_MarkStale + Recheck)
    -- refuses to run under a live session, which would strand the incoming profile
    -- un-overlaid ("bricked") until the next zone change.
    if EllesmereUI.SpecOverrides_CloseEditSessions then
        EllesmereUI.SpecOverrides_CloseEditSessions()
    end

    -- Build a folder -> db lookup from the Lite registry
    local dbByFolder = {}
    if EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry then
        for _, db in ipairs(EllesmereUI.Lite._dbRegistry) do
            if db.folder then dbByFolder[db.folder] = db end
        end
    end

    -- Settings at their default are left out of saved data, so a missing new key
    -- alone does not make the data old: the data's own stamps say which of the
    -- conversions below it already went through. Imported data with stamps has been
    -- through the registered migrations (ImportProfile); the ones below that speak of
    -- skipped migrations are for data without any.
    local converted = type(profileData._migrations) == "table" and profileData._migrations or {}

    for _, entry in ipairs(ADDON_DB_MAP) do
        local snap = profileData.addons[entry.folder]
        if snap and IsAddonLoaded(entry.folder) then
            local db = dbByFolder[entry.folder]
            if db then
                local profile = db.profile
                -- CDM spell content (barSpells, TBB, barGlows) lives in the
                -- per-profile store at spellAssignments.profiles[name], NOT in
                -- this profile blob. No save/restore needed here: ImportProfile
                -- sets the new profile's bucket directly, and on a profile switch
                -- the live accessor + RefreshAllAddons rebuild pick it up.
                for k in pairs(profile) do profile[k] = nil end
                for k, v in pairs(snap) do profile[k] = DeepCopy(v) end
                -- Pre-dropdown imports carry showPlayerAbsorb as the legacy boolean
                -- toggle. The conversion migrations are SKIPPED for imported profiles
                -- (inherited migration flags), and a boolean reaches the texture
                -- resolver as a key -- which used to abort unit frame init outright.
                -- The resolver now refuses non-string keys, so this is no longer fatal,
                -- but without the conversion the absorb still renders as a fallback
                -- texture instead of honouring the setting. Normalise on the way in,
                -- matching the mapping the migrations use.
                if entry.folder == "EllesmereUIUnitFrames" then
                    for _, unitCfg in pairs(profile) do
                        if type(unitCfg) == "table" then
                            local v = unitCfg.showPlayerAbsorb
                            if v == true then
                                unitCfg.showPlayerAbsorb = "striped"
                            elseif v ~= nil and type(v) ~= "string" then
                                unitCfg.showPlayerAbsorb = "none"
                            end
                        end
                    end
                end
                -- Pre-split imports carry the shared totPet table but no
                -- targettarget/focustarget. The login split migration is SKIPPED
                -- for imported profiles (ImportProfile builds merged =
                -- DeepCopy(current), which inherits the current profile's
                -- migration flags), so forward-copy here -- BEFORE
                -- DeepMergeDefaults would otherwise fill in DEFAULT minis.
                if entry.folder == "EllesmereUIUnitFrames" and type(profile.totPet) == "table" then
                    if profile.targettarget == nil then profile.targettarget = DeepCopy(profile.totPet) end
                    if profile.focustarget  == nil then profile.focustarget  = DeepCopy(profile.totPet) end
                end
                -- Old-profile imports carry customized boss regular text keys
                -- but no simple* twins. Simple Debuff Display defaults ON and
                -- reads the simple* keys, which DeepMergeDefaults fills with
                -- false/14, orphaning the user's stored sizes. The seed
                -- migration (uf_boss_simple_text_seed_v1) is SKIPPED for
                -- imported profiles (inherited migration flags), so
                -- forward-copy here BEFORE the merge masks the nil keys.
                if entry.folder == "EllesmereUIUnitFrames" and type(profile.boss) == "table"
                    and not converted.uf_boss_simple_text_seed_v1 then
                    local b = profile.boss
                    if b.simpleDebuffCooldownTextSize == nil
                        and type(b.debuffCooldownTextSize) == "number" and b.debuffCooldownTextSize ~= 10 then
                        b.simpleDebuffCooldownTextSize = b.debuffCooldownTextSize
                    end
                    if b.simpleDebuffShowCooldownText == nil and b.debuffShowCooldownText == true then
                        b.simpleDebuffShowCooldownText = true
                    end
                    if b.simpleBuffCooldownTextSize == nil
                        and type(b.buffCooldownTextSize) == "number" and b.buffCooldownTextSize ~= 10 then
                        b.simpleBuffCooldownTextSize = b.buffCooldownTextSize
                    end
                    if b.simpleBuffShowCooldownText == nil and b.buffShowCooldownText == true then
                        b.simpleBuffShowCooldownText = true
                    end
                end
                -- Pre-MultiBag imports carry the legacy bagDefaultOneBag boolean
                -- but no bagDefaultBagType. The conversion migration is SKIPPED for
                -- imported profiles (inherited migration flags), so forward-copy
                -- here BEFORE DeepMergeDefaults fills the "all" default and masks
                -- the legacy key from the resolver.
                if entry.folder == "EllesmereUIBags"
                    and profile.bagDefaultBagType == nil and profile.bagDefaultOneBag == true then
                    profile.bagDefaultBagType = "onebag"
                end
                -- Pre-split imports carry the legacy single miniboss color but no
                -- boss color. The mini-boss/boss split migration is SKIPPED for
                -- imported profiles (inherited migration flags), so forward-copy
                -- here BEFORE DeepMergeDefaults fills the DEFAULT boss color and
                -- changes the user's boss nameplates.
                if entry.folder == "EllesmereUINameplates"
                    and not converted.nameplates_miniboss_boss_color_split_v1
                    and profile.boss == nil and type(profile.miniboss) == "table" then
                    profile.boss = DeepCopy(profile.miniboss)
                end
                -- Pre-dropdown imports carry the legacy coordsBelow / clockInside /
                -- zoneInside toggles but none of the new mode keys. The minimap
                -- migrations are SKIPPED for imported profiles (inherited migration
                -- flags), so forward-copy here BEFORE DeepMergeDefaults fills the new
                -- defaults and masks the legacy keys.
                if entry.folder == "EllesmereUIMinimap"
                    and type(profile.minimap) == "table" then
                    local mm = profile.minimap
                    if mm.coordsMode == nil and not converted.minimap_coords_mode_position_v1 then
                        if mm.coordsBelow then
                            mm.coordsMode = "always"
                            mm.coordsPosition = "belowMap"
                        else
                            mm.coordsMode = "hover"
                            mm.coordsPosition = "topLeft"
                            -- The X/Y nudge only applied in below-map mode; clear
                            -- leftovers so they don't shift the hover coordinates.
                            mm.coordsBelowOffsetX = nil
                            mm.coordsBelowOffsetY = nil
                        end
                    end
                    -- Only pre-dropdown exports (no mode key) are mapped: a post-update
                    -- export can carry a stale showClock/ hideZoneText alongside a
                    -- deliberately-set mode, which must win. Hidden via the removed
                    -- Show Blizzard Elements Zone/Clock checkboxes maps to "none".
                    local modesSet = converted.minimap_clock_location_mode_v2
                    if mm.clockMode == nil and not modesSet then
                        if mm.showClock == false then
                            mm.clockMode = "none"
                        else
                            mm.clockMode = (mm.clockInside == false) and "edge" or "inside"
                        end
                    end
                    if mm.locationMode == nil and not modesSet then
                        if mm.hideZoneText == true then
                            mm.locationMode = "none"
                        else
                            mm.locationMode = mm.zoneInside and "inside" or "edge"
                        end
                    end
                    if mm.omniumFolioMode == nil and not converted.minimap_omnium_folio_mode_v1 then
                        mm.omniumFolioMode = (mm.showOmniumFolio == false) and "never" or "always"
                    end
                end
                -- Pre-enum imports carry the legacy anchorFirstRow boolean but
                -- no rowGrowDirection. The conversion migration
                -- (cdm_row_grow_direction_v1) is SKIPPED for imported profiles
                -- (inherited migration flags), so forward-copy here so the
                -- pinned-row behavior survives the import.
                if entry.folder == "EllesmereUICooldownManager"
                    and type(profile.cdmBars) == "table" and type(profile.cdmBars.bars) == "table" then
                    for _, bar in ipairs(profile.cdmBars.bars) do
                        if bar.anchorFirstRow then
                            if bar.rowGrowDirection == nil then
                                bar.rowGrowDirection = bar.verticalOrientation and "RIGHT" or "DOWN"
                            end
                            bar.anchorFirstRow = nil
                        end
                    end
                end
                if db._profileDefaults then
                    EllesmereUI.Lite.DeepMergeDefaults(profile, db._profileDefaults)
                end
                -- Ensure per-unit bg colors are never nil after import
                if entry.folder == "EllesmereUIUnitFrames" then
                    local UF_UNITS = { "player", "target", "focus", "boss", "pet", "totPet" }
                    local DEF_BG = 17/255
                    for _, uKey in ipairs(UF_UNITS) do
                        local s = profile[uKey]
                        if s and s.customBgColor == nil then
                            s.customBgColor = { r = DEF_BG, g = DEF_BG, b = DEF_BG }
                        end
                    end
                end
            end
        end
    end
    -- Apply fonts (account-wide store) ONLY when the profile carries a font
    -- snapshot. A partial import nils profileData.fonts to keep the recipient's
    -- own fonts -- wiping unconditionally here reset them to the default
    -- (Expressway/shadow) instead. Mirrors SwitchProfile's guarded restore.
    -- Custom colors are getter-redirected (GetCustomColorsDB) and must NEVER be
    -- wiped/restored here (see the custom-colors global-mode design).
    if profileData.fonts then
        local fontsDB = EllesmereUI.GetFontsDB()
        for k in pairs(fontsDB) do fontsDB[k] = nil end
        for k, v in pairs(profileData.fonts) do fontsDB[k] = DeepCopy(v) end
        if fontsDB.global      == nil then fontsDB.global      = "Expressway" end
        if fontsDB.outlineMode == nil then fontsDB.outlineMode = "shadow"     end
        -- The fonts DB was just rewritten in place; drop the resolution cache.
        EllesmereUI.InvalidateFontCache()
    end
    -- Custom colors are GLOBAL appearance, not per-profile: never wipe or restore
    -- EllesmereUIDB.customColors from a profile snapshot. (See the detailed note in the
    -- sibling apply path; this block previously wiped the live colors UNCONDITIONALLY
    -- before a conditional restore, so applying a profile with no/stale color snapshot
    -- reset every custom color to default.) Restore unlock mode layout data
    if EllesmereUIDB then
        local ul = profileData.unlockLayout
        if ul then
            EllesmereUIDB.unlockAnchors     = DeepCopy(ul.anchors      or {})
            EllesmereUIDB.unlockWidthMatch  = DeepCopy(ul.widthMatch   or {})
            EllesmereUIDB.unlockHeightMatch = DeepCopy(ul.heightMatch  or {})
            EllesmereUIDB.phantomBounds     = DeepCopy(ul.phantomBounds or {})
            -- Match extras always restore with the links (none when absent).
            EllesmereUIDB.unlockWidthMatchExtra  = DeepCopy(ul.widthMatchExtra  or {})
            EllesmereUIDB.unlockHeightMatchExtra = DeepCopy(ul.heightMatchExtra or {})
            -- Tracking Bar link entries in the snapshot are stale copies of
            -- whichever spec last saved unlock mode -- TBB links are
            -- per-spec (CDM-owned buckets). Re-assert the active spec's own
            -- entries over the freshly restored stores.
            if EllesmereUI._TBBRestoreUnlockLinks then
                EllesmereUI._TBBRestoreUnlockLinks()
            end
        end
        -- If profile predates unlockLayout, leave live data untouched
    end
    -- Re-resolve + apply the UI accent for the now-active profile so an applied
    -- (imported) profile's accent takes effect immediately, consistent with the
    -- fonts/colors applied above. activeProfile is already repointed before
    -- ApplyProfileData runs, so this reads the correct profile's euiAccent and
    -- falls back to the frozen global root when none is set.
    EllesmereUI.RefreshAccent()
end

--- Per-module refresh steps for RefreshAllAddons, in load-bearing order.
--- Kept as an array of closures so the budgeted path can run each step (or a
--- time-boxed slice of steps) as its own watchdog execution. Every step is a
--- stateless re-apply reading the LIVE db at call time, so a step firing a
--- frame or two after the swap reads the same settled data the synchronous
--- path would have.
local REFRESH_ADDON_STEPS = {
    -- ResourceBars (full rebuild)
    function() if _G._ERB_Apply then _G._ERB_Apply() end end,
    -- CDM: skip during spec-profile switch. CDM's SPELLS_CHANGED handler
    -- will detect the spec key mismatch and rebuild with the correct spec.
    -- Running it here would race with that rebuild.
    function()
        if not EllesmereUI._specProfileSwitching then
            if _G._ECME_LoadSpecProfile and _G._ECME_GetCurrentSpecKey then
                local curKey = _G._ECME_GetCurrentSpecKey()
                if curKey then _G._ECME_LoadSpecProfile(curKey) end
            end
            if _G._ECME_Apply then _G._ECME_Apply() end
        end
    end,
    -- Cursor (style + position), Crosshair, Self Combat Text, and the QoL
    -- extras (FPS counter + Secondary Stats -- one call for both: the FPS
    -- readout may be drawn by the Secondary Stats block, so the two owners
    -- re-evaluate together; the Target Distance text, the alerts and the
    -- Durability Warning).
    function()
        if _G._ECL_Apply then _G._ECL_Apply() end
        if _G._ECL_ApplyTrail then _G._ECL_ApplyTrail() end
        if _G._ECL_ApplyGCDCircle then _G._ECL_ApplyGCDCircle() end
        if _G._ECL_ApplyCastCircle then _G._ECL_ApplyCastCircle() end
        if _G._ECL_ApplyOnlyWhenHidden then _G._ECL_ApplyOnlyWhenHidden() end
        if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
        if EllesmereUI._applySelfCombatText then EllesmereUI._applySelfCombatText() end
        if EllesmereUI._applyUpgradeTooltips then EllesmereUI._applyUpgradeTooltips() end
        if EllesmereUI.ApplyCharSheetCalcTab then EllesmereUI.ApplyCharSheetCalcTab() end
        if EllesmereUI._applyFPSDisplay then
            EllesmereUI._applyFPSDisplay()
        elseif EllesmereUI._applySecondaryStats then
            EllesmereUI._applySecondaryStats()
        end
        if EllesmereUI._applyTargetDistance then EllesmereUI._applyTargetDistance() end
        if EllesmereUI._applyCombatAlert then EllesmereUI._applyCombatAlert() end
        if EllesmereUI._applyPotionAlert then EllesmereUI._applyPotionAlert() end
        if EllesmereUI._applyTalentAlert then EllesmereUI._applyTalentAlert() end
        if EllesmereUI._applyLegacyAlert then EllesmereUI._applyLegacyAlert() end
        if EllesmereUI._applyAnnounceGroupDeaths then EllesmereUI._applyAnnounceGroupDeaths() end
        if EllesmereUI._applyGroupDeathAlert then EllesmereUI._applyGroupDeathAlert() end
        if EllesmereUI._syncDurWarnEvents then EllesmereUI._syncDurWarnEvents() end
        if EllesmereUI._applyWaypointArrow then EllesmereUI._applyWaypointArrow() end
        if EllesmereUI._refreshMovementAlert then EllesmereUI._refreshMovementAlert() end
    end,
    -- QoL Battle Res and Bloodlust (enable state, visibility, position;
    -- neither exists on WoW Forever)
    function()
        if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
        if _G._EUI_Bloodlust_Apply then _G._EUI_Bloodlust_Apply() end
    end,
    -- QoL Loot Roll Frame (enable state, style, position; both clients)
    function() if _G._EUI_LootRolls_Apply then _G._EUI_LootRolls_Apply() end end,
    -- QoL Raid Tools (show mode, layout, position, keys; waits out combat itself)
    function() if _G._EUI_RaidTools_Apply then _G._EUI_RaidTools_Apply() end end,
    -- AuraBuffReminders (style + refresh + position)
    function()
        if _G._EABR_UpdateGroupAuraRegistration then _G._EABR_UpdateGroupAuraRegistration() end
        -- Frame Strata, then every icon's border.
        if _G._EABR_ApplyStrata then _G._EABR_ApplyStrata() end
        if _G._EABR_RequestRefresh then _G._EABR_RequestRefresh() end
        if _G._EABR_TR_RequestRefresh then _G._EABR_TR_RequestRefresh() end
        if _G._EABR_ApplyUnlockPos then _G._EABR_ApplyUnlockPos() end
    end,
    -- ActionBars (style + layout + position)
    function() if _G._EAB_Apply then _G._EAB_Apply() end end,
    -- UnitFrames (style + layout + position)
    function()
        if _G._EUF_ReloadFrames then _G._EUF_ReloadFrames() end
        -- The Rested Indicator follows profiles (EUI_UnitFrames_Init.lua).
        if EllesmereUI._applyRestedIndicator then EllesmereUI._applyRestedIndicator() end
    end,
    -- Raid Frames + Party Frames (style + layout + size; positions re-applied
    -- by the tail)
    function() if _G._ERF_RefreshAll then _G._ERF_RefreshAll() end end,
    -- Nameplates
    function() if _G._ENP_RefreshAllSettings then _G._ENP_RefreshAllSettings() end end,
    -- Quest Tracker
    function() if _G._EQT_RefreshAll then _G._EQT_RefreshAll() end end,
    -- Chat (sidebar icons, borders, fonts, visibility)
    function() if _G._ECHAT_RefreshAll then _G._ECHAT_RefreshAll() end end,
    -- Chat Bubbles (Blizz UI Enhanced; settings on the profile root)
    function() if _G._EBS_RefreshChatBubbles then _G._EBS_RefreshChatBubbles() end end,
    -- Bags (window order, categories and the Junk Marker follow the selected
    -- profile immediately)
    function()
        if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
            _G.EUI_Bags:ApplyWindowLayering()
        end
        if _G.EUI_Bags and _G.EUI_Bags.OnProfileApplied then _G.EUI_Bags:OnProfileApplied() end
    end,
    -- Mythic Timer
    function() if _G._EMT_Apply then _G._EMT_Apply() end end,
    -- Damage Meters
    function() if _G._EDM_Apply then _G._EDM_Apply() end end,
    -- DataBars (bar set + blocks + layout + positions are all per-profile)
    function() if _G._EDB_Apply then _G._EDB_Apply() end end,
    -- Quickdraw (enable state + palette count drive the override bindings),
    -- Dragon Riding HUD, Minimap (flyout button state)
    function()
        if _G._EQD_Apply then _G._EQD_Apply() end
        if _G._EDR_Rebuild then _G._EDR_Rebuild() end
        if _G._EMIN_RefreshFlyout then _G._EMIN_RefreshFlyout() end
    end,
    -- Global class/power colors (updates oUF, nameplates, raid frames)
    function() EllesmereUI.ApplyColorsToOUF() end,
    -- Re-register unlock elements for all modules whose bar sets can
    -- differ between profiles. Without this, _applySavedPositions uses
    -- stale registrations from the outgoing profile and anchors fail
    -- for elements that only exist in the incoming profile (they land
    -- at CENTER/CENTER = screen center).
    function()
        if _G._ECME_RegisterUnlock then _G._ECME_RegisterUnlock() end
        if _G._ECME_RegisterTBBUnlock then _G._ECME_RegisterTBBUnlock() end
        if _G._ERB_RegisterUnlock then _G._ERB_RegisterUnlock() end
        if _G._EABR_RegisterUnlock then _G._EABR_RegisterUnlock() end
        if _G._ECL_RegisterUnlock then _G._ECL_RegisterUnlock() end
        if _G._EUI_BattleRes_RegisterUnlock then _G._EUI_BattleRes_RegisterUnlock() end
        if _G._EDB_RegisterUnlock then _G._EDB_RegisterUnlock() end
    end,
}

--- Completion tail shared by both RefreshAllAddons drivers. In the budgeted
--- path this runs from the drain's final execution, so its ordering
--- guarantees ("after all addons have rebuilt") hold identically.
local function RefreshAllAddonsTail()
    -- After all addons have rebuilt and positioned their frames from
    -- db.profile.positions, re-apply centralized grow-direction positioning (handles
    -- lazy migration of imported TOPLEFT positions to CENTER format) and resync anchor
    -- offsets so the anchor relationships stay correct for future drags.
    -- Triple-deferred so it runs AFTER debounced rebuilds have completed and frames are
    -- at final positions. Position re-application and anchor resync are deferred to
    -- OnSpecSwitchComplete (if spec switching) or run inline here for non-spec profile
    -- switches (manual switch from options). This also clears _abAnchorSuppressed
    -- (inside _applySavedPositions), so the suppression window spans every
    -- module step regardless of driver.
    if not EllesmereUI._specProfileSwitching then
        C_Timer.After(0, function()
            C_Timer.After(0, function()
                if EllesmereUI._applySavedPositions then
                    EllesmereUI._applySavedPositions()
                end
                if EllesmereUI.ResyncAnchorOffsets then
                    EllesmereUI.ResyncAnchorOffsets()
                end
            end)
        end)
    end
    -- The open options window caches per-profile pages (e.g. the CDM bar
    -- dropdown). A live profile swap re-points db.profile but leaves those cached
    -- pages showing the OLD profile until a /reload. Drop the cache so any page
    -- rebuilds fresh on next view, and rebuild the one on screen now. The profile
    -- DROPDOWN switch already does this inline; routing it through here also
    -- covers profile keybind + spec-driven auto-swaps, which only call us.
    EllesmereUI:InvalidatePageCache()
    if EllesmereUI:IsShown() and EllesmereUI.RefreshPage then
        EllesmereUI:RefreshPage(true)
    end
    -- Conditional overrides: a profile apply swaps every store wholesale, so
    -- the engine's applied pointer refers to the OLD profile's groups. Reset
    -- it and re-establish the overlay against the incoming profile.
    -- Their keybinds are per-profile data too (the rebuild waits out combat itself).
    if EllesmereUI.Conditions_MarkStale then
        EllesmereUI.Conditions_MarkStale()
        EllesmereUI.Conditions_RebuildKeyBindings()
        EllesmereUI.Conditions_Recheck()
    end
    -- If CDM is loaded, it calls OnSpecSwitchComplete from ProcessSpecChange
    -- after its SPELLS_CHANGED rebuild finishes. If CDM is NOT loaded,
    -- complete immediately since there's nothing to wait for.
    local cdmLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
        and C_AddOns.IsAddOnLoaded("EllesmereUICooldownManager")
    if not cdmLoaded then
        EllesmereUI.OnSpecSwitchComplete()
    end
end

-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off.
-- Its setter is appended by the PLAYER_LOGIN handler at the end of this file.
local M

--- Trigger live refresh on all loaded addons after a profile apply.
--- `budgeted` true runs the module steps through EllesmereUI.RunBudgeted --
--- each step (or time-boxed slice of steps) in its own script-watchdog
--- execution -- so a full-suite refresh can never hit 12.1's "script ran too
--- long" on slow machines. Pass it ONLY from MANUAL swap sites (profile
--- dropdown, profile keybind, options spec-assign apply): spec-DRIVEN
--- switches must stay synchronous, because CDM's SPELLS_CHANGED pipeline
--- calls OnSpecSwitchComplete on its own clock and could otherwise apply
--- saved positions mid-drain, before some modules have re-applied.
function EllesmereUI.RefreshAllAddons(budgeted)
    -- Relaxed Animations: nothing animates while the modules re-apply.
    if M then M.Quiet(0.5) end
    -- Spec Overrides: write the current spec's override values into the live
    -- profile FIRST, so every module refresh below picks them up. This makes
    -- profile swaps and imports override-correct without their own pass.
    -- (The import-time default re-bank runs SYNCHRONOUSLY inside
    -- ImportProfile, never from here: by the time any RefreshAllAddons fires,
    -- overlays may already be live and re-banking would poison defaults.)
    -- The whole preamble stays in the caller's execution in both drivers:
    -- these are cheap flag/value writes that later steps depend on.
    if EllesmereUI.SpecOverrides_ApplyValues then
        EllesmereUI.SpecOverrides_ApplyValues()
    end
    -- Suppress stale anchor moves on AB bars during the rebuild phase. LayoutBar
    -- positions them from the new profile's barPositions; resize hooks would reposition
    -- them with old-profile offsets (1-frame blink). Separate flag from
    -- _applyingSavedPositions so CDM's early-return in ApplyAnchorPosition (which
    -- checks _applyingSavedPositions) isn't triggered prematurely by the wider window.
    EllesmereUI._abAnchorSuppressed = true
    -- Phase 3: RefreshAllAddons runs on a real profile apply (swap/import) and on
    -- a per-spec-profile spec switch -- both load a NEW cdmBarPositions table with
    -- its own saved edges + follow baselines, so clear the follow-ready flag.
    -- Anchored CDM growth bars then re-pin to the new profile's absolute edge
    -- (delta 0) until that profile's chain settles and the settle debounce re-arms
    -- follow. A SHARED-profile spec change does NOT call RefreshAllAddons, so the
    -- flag stays set there and the bars track the sliding target smoothly.
    EllesmereUI._anchorFollowReady = nil
    -- Re-resolve + apply the UI accent color for the now-active profile BEFORE
    -- child modules refresh, since several re-read GetAccentColor() during their
    -- own apply (chat, cursor, mythic timer, glows, borders). Per-profile accent
    -- falls back to the frozen global root, so swapping profiles never changes
    -- the accent for users who never set a per-profile one.
    EllesmereUI.RefreshAccent()
    if budgeted and EllesmereUI.RunBudgeted then
        EllesmereUI.RunBudgeted(REFRESH_ADDON_STEPS, 8, RefreshAllAddonsTail)
    else
        for i = 1, #REFRESH_ADDON_STEPS do
            REFRESH_ADDON_STEPS[i]()
        end
        RefreshAllAddonsTail()
    end
end

--- Called by CDM (or RefreshAllAddons if CDM not loaded) when the spec
--- switch rebuild is fully settled. Clears the suppression flag and
--- re-applies width/height matches so all matched frames pick up
--- the new profile dimensions.
function EllesmereUI.OnSpecSwitchComplete()
    EllesmereUI._specProfileSwitching = false
    -- Unlock spec-overrides: perform any deferred generic-element position
    -- writes and the override settle BEFORE the matches/positions/resync
    -- below, so this pass lays out against the final swapped stores.
    if EllesmereUI.SpecOverrides_FlushUnlock then
        EllesmereUI.SpecOverrides_FlushUnlock()
    end
    if EllesmereUI.ApplyAllWidthHeightMatches then
        EllesmereUI.ApplyAllWidthHeightMatches()
    end
    if EllesmereUI._applySavedPositions then
        EllesmereUI._applySavedPositions()
    end
    if EllesmereUI.ResyncAnchorOffsets then
        EllesmereUI.ResyncAnchorOffsets()
    end
    -- A conditional establish/flip that found the spec pipeline mid-flight
    -- deferred itself (the transition handler returns false while busy).
    -- The pipeline is settled now -- resolve it. No-op when nothing changed.
    if EllesmereUI.Conditions_Recheck then
        EllesmereUI.Conditions_Recheck()
    end
end

-------------------------------------------------------------------------------
--  Profile Keybinds
--  Each profile can have a key bound to switch to it instantly.
--  Stored in EllesmereUIDB.profileKeybinds = { ["Name"] = "CTRL-1", ... }
--  Uses hidden buttons + SetOverrideBindingClick, same pattern as Party Mode.
--  A button exists for a profile only while that profile's key is bound; a
--  button let go (key cleared, profile deleted) is kept for the next bind, and
--  a rename moves the profile's button and binding to the new name.
-------------------------------------------------------------------------------
local _profileBindBtns = {}  -- [profileName] = hidden Button
local _profileBindName = {}  -- [Button] = the profile it switches to
local _profileBindSpare = {} -- buttons let go, reused before a new one is made
local _profileBindBtnCount = 0

local function GetProfileKeybinds()
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.profileKeybinds then EllesmereUIDB.profileKeybinds = {} end
    return EllesmereUIDB.profileKeybinds
end

local function OnProfileBindClick(self)
    local profileName = _profileBindName[self]
    if not profileName then return end
    local active = EllesmereUI.GetActiveProfileName()
    if active == profileName then return end
    -- The Profiles page's dropdown offers a spec with an assigned profile no other one.
    local assigned = ResolveSpecProfile()
    if assigned and assigned ~= profileName then
        EllesmereUI.PrintError(EllesmereUI.Lf("Your current spec has the profile %1$s assigned. Unassign it to switch to another.", assigned))
        return
    end
    local _, profiles = EllesmereUI.GetProfileList()
    local fontWillChange = EllesmereUI.ProfileChangesFont(profiles and profiles[profileName])
    local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(profiles and profiles[profileName])
    local styleWillChange = EllesmereUI.ProfileChangesStyle(profiles and profiles[profileName])
    EllesmereUI.SwitchProfile(profileName)
    -- true = budgeted: manual swap site, watchdog-sliced module refresh.
    EllesmereUI.RefreshAllAddons(true)
    if fontWillChange or skinsWillChange or styleWillChange then
        EllesmereUI:ShowConfirmPopup({
            title       = "Reload Required",
            message     = fontWillChange
                and "Font changed. A UI reload is needed to apply the new font."
                or skinsWillChange
                and "Window skins changed for this profile. A UI reload is needed to apply them."
                or "Style changed for this profile. A UI reload is needed to apply it.",
            confirmText = "Reload Now",
            cancelText  = "Later",
            reload      = true,
        })
    else
        EllesmereUI:RefreshPage()
    end
end

-- The profile's button: its own, a spare, or a new one. Named by a counter: a
-- global name built from the profile name can repeat, and every key bound to a
-- repeated name clicks one button.
local function AcquireProfileBindBtn(profileName)
    local btn = _profileBindBtns[profileName]
    if btn then return btn end
    local n = #_profileBindSpare
    if n > 0 then
        btn = _profileBindSpare[n]
        _profileBindSpare[n] = nil
    else
        _profileBindBtnCount = _profileBindBtnCount + 1
        btn = CreateFrame("Button", "EllesmereUIProfileBind" .. _profileBindBtnCount, UIParent)
        btn:Hide()
        btn:SetScript("OnClick", OnProfileBindClick)
    end
    _profileBindBtns[profileName] = btn
    _profileBindName[btn] = profileName
    return btn
end

-- Unbinds the profile's button and keeps it for the next bind.
local function ReleaseProfileBindBtn(profileName)
    local btn = _profileBindBtns[profileName]
    if not btn then return end
    ClearOverrideBindings(btn)
    _profileBindBtns[profileName] = nil
    _profileBindName[btn] = nil
    _profileBindSpare[#_profileBindSpare + 1] = btn
end

function EllesmereUI.SetProfileKeybind(profileName, key)
    local kb = GetProfileKeybinds()
    if key then
        local btn = AcquireProfileBindBtn(profileName)
        ClearOverrideBindings(btn)
        kb[profileName] = key
        SetOverrideBindingClick(btn, true, key, btn:GetName())
    else
        kb[profileName] = nil
        ReleaseProfileBindBtn(profileName)
    end
end

function EllesmereUI.GetProfileKeybind(profileName)
    local kb = GetProfileKeybinds()
    return kb[profileName]
end

--- Called on login to restore all saved profile keybinds
function EllesmereUI.RestoreProfileKeybinds()
    local kb = GetProfileKeybinds()
    for profileName, key in pairs(kb) do
        if key then
            local btn = AcquireProfileBindBtn(profileName)
            SetOverrideBindingClick(btn, true, key, btn:GetName())
        end
    end
end

--- Update keybind references when a profile is renamed: the profile's button
--- and its binding move to the new name (same key, same button).
function EllesmereUI.OnProfileRenamed(oldName, newName)
    local kb = GetProfileKeybinds()
    local key = kb[oldName]
    if not key then return end
    kb[oldName] = nil
    kb[newName] = key
    local btn = _profileBindBtns[oldName]
    if btn then
        _profileBindBtns[oldName] = nil
        _profileBindBtns[newName] = btn
        _profileBindName[btn] = newName
    else
        btn = AcquireProfileBindBtn(newName)
        SetOverrideBindingClick(btn, true, key, btn:GetName())
    end
end

--- Clean up keybind when a profile is deleted
function EllesmereUI.OnProfileDeleted(profileName)
    local kb = GetProfileKeybinds()
    kb[profileName] = nil
    ReleaseProfileBindBtn(profileName)
end

--- Returns true if applying profileData would change the global font or outline mode,
--- the ones a loaded module draws with (its own override, else the global pair), or
--- what Apply to All Game Text and Game Text Scale make of the game's own texts.
--- Used to decide whether to show a reload popup after a profile switch.
-- The font name and outline mode a fonts table gives one module folder: its
-- moduleFonts entry over the global pair (no folder = the global pair alone).
local function FontAndOutlineOf(fonts, folder)
    local font    = fonts.global      or "Expressway"
    local outline = fonts.outlineMode or "shadow"
    local list = folder and fonts.moduleFonts
    if list then
        for i = 1, #list do
            local entry = list[i]
            if entry.folder == folder then
                if entry.font    and entry.font    ~= "__global" then font    = entry.font    end
                if entry.outline and entry.outline ~= "__global" then outline = entry.outline end
                break
            end
        end
    end
    -- "none" and "shadow" are both drop-shadow (no outline) -- treat as identical
    if outline == "none" then outline = "shadow" end
    return font, outline
end
function EllesmereUI.ProfileChangesFont(profileData)
    if not profileData or not profileData.fonts then return false end
    local cur, new = EllesmereUI.GetFontsDB(), profileData.fonts
    local curFont, curOutline = FontAndOutlineOf(cur)
    local newFont, newOutline = FontAndOutlineOf(new)
    if curFont ~= newFont or curOutline ~= newOutline then return true end
    for _, folder in pairs(EllesmereUI._addonKeyToFolder) do
        if C_AddOns.IsAddOnLoaded(folder) then
            curFont, curOutline = FontAndOutlineOf(cur, folder)
            newFont, newOutline = FontAndOutlineOf(new, folder)
            if curFont ~= newFont or curOutline ~= newOutline then return true end
        end
    end
    -- Apply to All Game Text and Game Text Scale reach the game's own texts once per
    -- login, so the incoming ones are compared with what that login gave them.
    local gameFont, gameScale = EllesmereUI._GameTextLookOf(new)
    return EllesmereUI._gameTextScale ~= nil
        and (gameFont ~= EllesmereUI._gameTextFont or gameScale ~= EllesmereUI._gameTextScale)
end

--- Returns true if switching to profileData would cross the per-profile
--- "Disable Window Skins" flag in either direction. Skins install at load,
--- so a crossing needs a UI reload to fully apply -- callers pair this with
--- the same reload popup as the font check above. Must be called BEFORE
--- the switch (compares the CURRENT active profile root against the target).
function EllesmereUI.ProfileChangesWindowSkins(profileData)
    if type(profileData) ~= "table" then return false end
    local cur = EllesmereUI.GetActiveProfileData()
    local a = (cur and cur.disableWindowSkins) and true or false
    local b = profileData.disableWindowSkins and true or false
    if a ~= b then return true end
    -- The whole-UI window look (Blizz UI Enhanced; nil while it is disabled):
    -- the switch swaps the account's window skins to the incoming profile's
    -- look, which only installs at the next load.
    local lookOf = EllesmereUI.ProfileWindowSkinLook
    if lookOf then
        local incoming = lookOf(profileData)
        local slots = EllesmereUIDB and EllesmereUIDB.windowSkinStyleSlots
        local live = type(slots) == "table" and slots.active or "eui"
        if incoming and incoming ~= live then return true end
    end
    return false
end

--- Returns true if switching to profileData would give any module a different
--- style (Global Settings > Style: EllesmereUI, Blizzard Style or Classic WoW
--- UI, plus WoW Forever on that client) from the look it is rendering.
--- Styles are reload-gated: each module latches its style key at load and
--- keeps that look until the UI reloads, so callers pair this with the same
--- reload popup as the font check above. Must be called BEFORE the switch
--- (the Action Bars flags, which have no latch, are read live from the
--- outgoing profile).
-- Each surface carries a Blizzard flag and a sibling Classic flag; the style
-- key reads classic when the Classic flag is set, else blizzard when the
-- Blizzard flag is, else eui. `active` names the module's latched key getter;
-- optional `extra` names a module getter that is handed the incoming module
-- profile and returns true when another latched, reload-gated choice would
-- change (Raid Frames: the Party page's Frame Style). `data` names the
-- incoming profile's addons key when it is not the module folder (the
-- Skyriding HUD's own DB inside Blizz UI Enhanced); `retailOnly` skips the entry on WoW
-- Forever (no Style row there, its getter always reads eui or is absent).
-- `forever` (read on the Forever client only) names the sibling flag of the
-- WoW Forever variant of Blizzard Style (set together with the Blizzard flag)
-- and, on a latched module, `foreverActive` its getter that says the variant
-- renders (Action Bars reads the flag live like its other flags); only the
-- modules whose variant draws differently (Forever-only pieces, or that
-- client's own art where plain Blizzard Style draws the retail sheets) carry
-- them, so a profile that differs only by the variant prompts where the look
-- changes. Every other module reads the variant as Blizzard Style on both
-- sides.
local STYLE_FLAGS = {
    { folder = "EllesmereUIActionBars",      key = "useBlizzardStyle",     classic = "useClassicStyle",
      forever = "useForeverStyle", extra = "DataBarsNeedReload" },
    { folder = "EllesmereUIUnitFrames",      key = "useBlizzardStyle",     classic = "useClassicStyle",     active = "UF_Style",
      forever = "useForeverStyle", foreverActive = "UF_Forever", extra = "UF_FrameSourceChanged" },
    { folder = "EllesmereUIUnitFrames",      key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "playerAuraBars", active = "PAB_Style" },
    { folder = "EllesmereUINameplates",      key = "useBlizzardStyle",     classic = "useClassicStyle",     active = "NP_Style",
      forever = "useForeverStyle", foreverActive = "NP_Forever" },
    { folder = "EllesmereUICooldownManager", key = "useBlizzardStyle",     classic = "useClassicStyle",     active = "CdmIconStyle",
      forever = "useForeverStyle", foreverActive = "CdmIconsForever" },
    { folder = "EllesmereUICooldownManager", key = "useBlizzardStyleBars", classic = "useClassicStyleBars", active = "CdmBarStyle",
      forever = "useForeverStyleBars", foreverActive = "CdmBarsForever" },
    { folder = "EllesmereUIResourceBars",    key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "castBar", active = "ERB_CastStyle",
      forever = "useForeverStyle", foreverActive = "ERB_CastForever" },
    { folder = "EllesmereUIResourceBars",    key = "useBlizzardStyleBars", classic = "useClassicStyleBars", active = "ERB_BarsStyle" },
    { folder = "EllesmereUIMinimap",         key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "minimap", active = "MinimapStyle",
      forever = "useForeverStyle", foreverActive = "MinimapForever", extra = "MinimapFvBorderChanged" },
    { folder = "EllesmereUIDamageMeters",    key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "dm",      active = "DMStyle",
      forever = "useForeverStyle", foreverActive = "DMForever", extra = "DMFvBorderChanged" },
    { folder = "EllesmereUIQuestTracker",    key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "questTracker", active = "QT_Style",
      extra = "QT_CustomChanged" },
    { folder = "EllesmereUIChat",            key = "useBlizzardStyle",     classic = "useClassicStyle",     sub = "chat",    active = "ChatStyle",
      forever = "useForeverStyle", foreverActive = "ChatForeverFlag", extra = "ChatFvBorderChanged" },
    { folder = "EllesmereUIRaidFrames",      key = "useBlizzardStyle",     classic = "useClassicStyle",     active = "RF_Style", extra = "RF_PartyKitChanged" },
    { folder = "EllesmereUIBlizzardSkin",    key = "useBlizzardStyle",     classic = "useClassicStyle",     data = "EllesmereUIDragonRiding", retailOnly = true, active = "EDR_Style" },
}
local function StyleKeyOfFlags(p, f)
    if type(p) ~= "table" then return "eui" end
    if p[f.classic] then return "classic" end
    if p[f.key] then
        if f.forever and EllesmereUI.IS_FOREVER and p[f.forever] then return "forever" end
        return "blizzard"
    end
    return "eui"
end
-- The style one surface renders this session, from its module ns `mns`: the
-- module's latched key ("forever" where its Forever latch says the variant
-- renders), or Action Bars' live flags. nil with no getter (Action Bars: no
-- profile yet).
local function RenderedStyleOf(f, mns)
    if f.active then
        local fn = mns[f.active]
        if not fn then return nil end
        local cur = fn()
        if cur ~= "blizzard" and cur ~= "classic" then cur = "eui" end
        -- The WoW Forever variant renders under a "blizzard" latch.
        if cur == "blizzard" and f.foreverActive and EllesmereUI.IS_FOREVER then
            local ff = mns[f.foreverActive]
            if ff and ff() then cur = "forever" end
        end
        return cur
    end
    local EAB = mns.EAB
    local p = EAB and EAB.db and EAB.db.profile
    if p then return StyleKeyOfFlags(p, f) end
    return nil
end
function EllesmereUI.ProfileChangesStyle(profileData)
    if type(profileData) ~= "table" or type(profileData.addons) ~= "table" then return false end
    local reg = EllesmereUI._ModuleNS
    if not reg then return false end
    -- Bags' WoW Forever style: the incoming profile's own Bags pick, else the
    -- look most of its modules use (BagsForeverWanted).
    local bags = EllesmereUI.IS_FOREVER and reg.EllesmereUIBags
    if bags and bags.BagsForeverWanted then
        local incoming = profileData.addons.EllesmereUIBags
        local want = bags.BagsForeverWanted(type(incoming) == "table" and incoming or nil, profileData.addons)
        if bags.BagsForever() ~= want then return true end
    end
    for i = 1, #STYLE_FLAGS do
        local f = STYLE_FLAGS[i]
        local mns = reg[f.folder]
        if mns and not (f.retailOnly and EllesmereUI.IS_FOREVER) then
            local cur = RenderedStyleOf(f, mns)
            if cur ~= nil then
                local incoming = profileData.addons[f.data or f.folder]
                if f.sub and type(incoming) == "table" then incoming = incoming[f.sub] end
                if cur ~= StyleKeyOfFlags(incoming, f) then return true end
                -- `extra`: a reload-gated choice under the same style (the
                -- module's own getter compares it; true = it would change).
                local extra = f.extra and mns[f.extra]
                if type(extra) == "function" and extra(type(incoming) == "table" and incoming or nil) then
                    return true
                end
            end
        end
    end
    return false
end

--- The look every loaded styleable surface renders this session: "eui",
--- "blizzard", "classic" or, on WoW Forever, "forever". false when the loaded
--- modules render different looks, nil when none is loaded. A WoW Forever
--- surface with no variant of its own draws Blizzard Style under either
--- Blizzard look, so it fits both; with only such surfaces loaded, the
--- Forever flag the look switch sets beside the Blizzard one tells them apart.
function EllesmereUI.RenderedLook()
    local reg = EllesmereUI._ModuleNS
    if not reg then return nil end
    local look, eitherBlizz
    for i = 1, #STYLE_FLAGS do
        local f = STYLE_FLAGS[i]
        local mns = reg[f.folder]
        if mns and not (f.retailOnly and EllesmereUI.IS_FOREVER) then
            local cur = RenderedStyleOf(f, mns)
            if cur == "blizzard" and not f.forever and EllesmereUI.IS_FOREVER then
                eitherBlizz = f
            elseif cur ~= nil then
                if look == nil then look = cur elseif look ~= cur then return false end
            end
        end
    end
    if eitherBlizz then
        if look == nil then
            local f = eitherBlizz
            local p = EllesmereUI.GetActiveProfileData()
            local t = p and type(p.addons) == "table" and p.addons[f.data or f.folder] or nil
            if f.sub and type(t) == "table" then t = t[f.sub] end
            if type(t) == "table" and t[(f.key:gsub("Blizzard", "Forever", 1))] then return "forever" end
            return "blizzard"
        end
        if look ~= "blizzard" and look ~= "forever" then return false end
    end
    return look
end

--- WoW Forever: true when more than half of the loaded modules' styleable
--- surfaces are on the WoW Forever look in a profile's addons table (nil = the
--- active profile's): the Blizzard flag set with its Forever sibling, which a
--- surface with no variant of its own also carries beside the Blizzard flag (as
--- RenderedLook reads it); the Classic flag wins. Bags' WoW Forever style
--- follows it while the profile has no Bags style picked. false off the Forever
--- client and with no loaded surface. Reads settings only.
function EllesmereUI.ForeverLookMajority(addons)
    if not EllesmereUI.IS_FOREVER then return false end
    if addons == nil then
        local p = EllesmereUI.GetActiveProfileData()
        addons = p and p.addons
    end
    local reg = EllesmereUI._ModuleNS
    if type(addons) ~= "table" or not reg then return false end
    local total, forever = 0, 0
    for i = 1, #STYLE_FLAGS do
        local f = STYLE_FLAGS[i]
        if reg[f.folder] and not f.retailOnly then
            total = total + 1
            local t = addons[f.data or f.folder]
            if f.sub and type(t) == "table" then t = t[f.sub] end
            if type(t) == "table" and t[f.key] and not t[f.classic]
                and t[f.forever or (f.key:gsub("Blizzard", "Forever", 1))] then
                forever = forever + 1
            end
        end
    end
    return forever * 2 > total
end

-------------------------------------------------------------------------------
--  Export / Import
--  Format: !EUI_<base64 encoded compressed serialized data>
--  The data table contains:
--    { version = 3, type = "full", data = profileData }
--  plus client = "forever" on a string made on WoW Forever (none = retail).
-------------------------------------------------------------------------------
local EXPORT_PREFIX = "!EUI_"

--- Stamps the client an export string is made on at the payload root:
--- "forever" on WoW Forever, nothing on retail, so every older string reads
--- as retail. Transport only: no import ever stores it in a profile.
function EllesmereUI.StampPayloadClient(payload)
    if EllesmereUI.IS_FOREVER then payload.client = "forever" end
    return payload
end

--- True when a decoded payload was made on the other client (retail vs WoW
--- Forever). Cooldown Manager spell data from the other client is never
--- imported: the import runs exactly as for a string that carries none.
function EllesmereUI.PayloadFromOtherClient(payload)
    local from = type(payload) == "table" and payload.client or nil
    return (from or "retail") ~= (EllesmereUI.IS_FOREVER and "forever" or "retail")
end

--- The screen a profile string is made on: payload.meta, at the payload ROOT
--- beside `client`. Transport only: ImportProfile builds the stored profile
--- from the recipient's own profile plus named payload.data keys, and
--- DecodeProfileString hands out payload.data alone, so no import stores it.
--- euiScale, screenW and screenH are the numbers the import page's warning
--- (BuildScaleWarning) has read since 4.4, so they stay numbers. class, spec,
--- look and addon are for the EllesmereUI Builder on the website, which sets
--- its screen and class from them. Never a character name or realm.
--- withLook adds the whole-UI look this session renders (RenderedLook; its
--- false = "mixed"): true only for the active profile's string.
function EllesmereUI.ScreenStamp(withLook)
    local sw, sh = GetPhysicalScreenSize()
    local scale = EllesmereUIDB and EllesmereUIDB.ppUIScale
    if type(scale) ~= "number" then scale = UIParent and UIParent:GetScale() or 1 end
    local _, class = UnitClass("player")
    local spec
    if not EllesmereUI.IS_FOREVER then
        local si = C_SpecializationInfo.GetSpecialization()
        spec = si and si > 0 and C_SpecializationInfo.GetSpecializationInfo(si) or nil
        if EllesmereUI.IsSecret(spec) or type(spec) ~= "number" then spec = nil end
    end
    local look
    if withLook then
        look = EllesmereUI.RenderedLook()
        if look == false then look = "mixed" elseif type(look) ~= "string" then look = nil end
    end
    return {
        euiScale = scale,
        screenW  = sw and math.floor(sw) or 0,
        screenH  = sh and math.floor(sh) or 0,
        class    = EllesmereUI.PlainString(class),
        spec     = spec,
        look     = look,
        addon    = EllesmereUI.VERSION,
    }
end

--- The reload prompt text after an import, plus one line when the string
--- carried the other client's Cooldown Manager spells (not imported).
function EllesmereUI.ImportReloadMessage(payload)
    local msg = EllesmereUI.L("Reload to finish importing.")
    local data = type(payload) == "table" and payload.data
    local key = EllesmereUI.IsFullAccountPayload(payload) and "spellAssignments" or "cdmSpells"
    if type(data) == "table" and data[key] ~= nil and EllesmereUI.PayloadFromOtherClient(payload) then
        msg = msg .. "\n\n" .. EllesmereUI.L("Cooldown Manager spells from the other game client were not imported.")
    end
    return msg
end

--- WoW Forever export: a class whose snapshot holds its Forever spec key
--- (read first on Forever, so the layout the exporter sees) carries it under
--- the class's first retail key, which retail reads and Forever resolves.
--- Modifies the caller's own snapshot table in place. Retail: no-op.
function EllesmereUI.ForeverAliasCDMSpecs(snap)
    if not EllesmereUI.IS_FOREVER or type(snap) ~= "table" then return end
    local classes = EllesmereUI.ForeverClasses()
    for c = 1, #classes do
        local token = classes[c]
        local lk = tostring(EllesmereUI.FOREVER_CLASS_SPEC[token])
        if snap[lk] ~= nil then
            snap[tostring(EllesmereUI.ForeverClassSpecIDs(token)[1])] = snap[lk]
            snap[lk] = nil
        end
    end
end

--- WoW Forever import: for every class the incoming string carries, drop each
--- INHERITED key the class would read before the string's first key (its
--- Forever spec key, then its retail specs in class order), so the class
--- resolves to the incoming layout instead of a copy of the active profile's.
--- Inherited keys after that one, and classes the string does not carry, are
--- kept. Touches only the new bucket the import is building. Retail: no-op.
function EllesmereUI.ForeverDropShadowedLegacy(inherited, incoming)
    if not EllesmereUI.IS_FOREVER or type(inherited) ~= "table" or type(incoming) ~= "table" then return end
    local classes = EllesmereUI.ForeverClasses()
    for c = 1, #classes do
        local token = classes[c]
        local lk = tostring(EllesmereUI.FOREVER_CLASS_SPEC[token])
        -- A string carrying the Forever key overlays it; nothing shadows it.
        if incoming[lk] == nil then
            local ids = EllesmereUI.ForeverClassSpecIDs(token)
            local first
            for i = 1, #ids do
                if incoming[tostring(ids[i])] ~= nil then first = i; break end
            end
            -- Drop every inherited key the class reads before the first carried one.
            if first then
                inherited[lk] = nil
                for i = 1, first - 1 do inherited[tostring(ids[i])] = nil end
            end
        end
    end
end

-- Action bar spells (abSpells, profile root): the EllesmereUI Builder's
-- spells per spec and action slot, which the Action Bars module places. An
-- import takes the string's own, never the recipient's, and only with the
-- Action Bars data beside them, the module loaded here, and a string made on
-- this client. data = the profile data the import builds from (folder keys
-- already this build's). The import mark (_abSpellsImported) never travels:
-- each import that takes bar spells sets its own.
local AB_SPELLS_FOLDER = "EllesmereUIActionBars"
local function ImportedABSpells(data, payload)
    local t = type(data) == "table" and data.abSpells
    if type(t) ~= "table" or next(t) == nil then return nil end
    if type(data.addons) ~= "table" or type(data.addons[AB_SPELLS_FOLDER]) ~= "table" then return nil end
    if not EllesmereUI.IsModuleAddonLoaded(AB_SPELLS_FOLDER) then return nil end
    if EllesmereUI.PayloadFromOtherClient(payload) then return nil end
    return DeepCopy(t)
end

-- Snapshot the per-profile CDM spell allocation (which spells sit on which bars +
-- per-spell settings, per spec) for export. The bar DEFINITIONS already travel in
-- the addon blob; this carries the content that sits on them. Strips the sharer's
-- ghost bar + migration flags so the importer rebuilds ghosting against THEIR own
-- tracked spells. Returns nil when there's nothing to carry, or when the CDM addon
-- itself isn't part of a subset export.
-- The per-spec CDM copy a profile string carries, from one profile's
-- spellAssignments bucket (also the Automatic Backups' "Profile only").
local function CDMSpellsSnapshot(specProfiles, cdmSpecs)
    local snap = {}
    for specKey, specProf in pairs(specProfiles) do
        if type(specProf) == "table" and (not cdmSpecs or cdmSpecs[specKey]) then
            local copy = DeepCopy(specProf)
            if type(copy.barSpells) == "table" then copy.barSpells.__ghost_cd = nil end
            copy._barFilterModelV6 = nil
            copy._importGhostMode = nil
            copy._importKeep = nil
            snap[specKey] = copy
        end
    end
    if not next(snap) then return nil end
    EllesmereUI.ForeverAliasCDMSpecs(snap)
    return snap
end

local function SnapshotProfileCDMSpells(profileName, includedFolders, cdmSpecs)
    if includedFolders and not includedFolders["EllesmereUICooldownManager"] then return nil end
    -- Reconcile the ACTIVE spec's default-bar store against the live icons
    -- before snapshotting: untouched base-bar spells render via the
    -- frames-as-truth fallback without being recorded, and an export taken
    -- before the login reseed ran would ship them missing (the importer's
    -- ghost pass then hides them). No-ops when the CDM child is disabled,
    -- when an import's ghosting is pending, or when no live icons exist.
    if EllesmereUI.CDMReconcileActiveSpecSpells then
        EllesmereUI.CDMReconcileActiveSpecSpells()
    end
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    local bucket = sa and sa.profiles and sa.profiles[profileName]
    if not bucket or type(bucket.specProfiles) ~= "table" or not next(bucket.specProfiles) then
        return nil
    end
    -- cdmSpecs (a set keyed by string specKey) limits the export to the chosen
    -- specs; nil = every spec with data.
    return CDMSpellsSnapshot(bucket.specProfiles, cdmSpecs)
end

-- Collect the spec IDs the account-global spec->profile map currently points at
-- this profile. Embedded in every export as a flat list of spec IDs; the importer
-- only applies them when "Auto Assign to Specs" is enabled. Returns nil when the
-- profile is not assigned to any spec (the common case), so the field is absent.
local function CollectAssignedSpecs(profileName)
    local sp = EllesmereUIDB and EllesmereUIDB.specProfiles
    if type(sp) ~= "table" then return nil end
    local list
    for specID, prof in pairs(sp) do
        if prof == profileName then
            list = list or {}
            list[#list + 1] = specID
        end
    end
    return list
end

-------------------------------------------------------------------------------
-- Blizz UI Enhanced account-global settings ("Window & Tooltip Skins").
-- These keys live at the TOP LEVEL of EllesmereUIDB (account-wide, shared by
-- every profile) and cover exactly the first two Blizz UI Enhanced tabs:
-- Window Skins and Tooltips, Menus & Popups. The bundle is OPT-IN on export
-- (Include dropdown, default off) and OPT-IN on import (Include Window Skins
-- checkbox + confirmation), because applying it overwrites the recipient's
-- settings across ALL of their profiles.
--
-- CO-MAINTAIN with the module onReset key list in
-- EllesmereUIBlizzardSkin/EUI_BlizzardSkin_Options.lua: a new account-global
-- setting added to either tab must be added here too or it will not travel.
--
-- Deliberately absent (state, not settings): lfgSavedRoles (the player's saved LFG
-- roles), charSheetCollapsedSections (transient UI state), characterFramePos /
-- friendsFramePos (dragged panel positions, resolution- bound), tooltipFixedPos (stale
-- account key; the live one is per-profile and rides the profile itself),
-- blizzWindowModernBG (dead key, read nowhere), the character roster and its mailAltHidden
-- (the player's own characters and which of them the Mail card's Alt List leaves out),
-- mailAltFriends (the friends' characters it has seen), mailAltListTab (its shown tab).
-------------------------------------------------------------------------------
local BLIZZ_SKIN_GLOBAL_KEYS = {}
do
    local keys = BLIZZ_SKIN_GLOBAL_KEYS
    local function add(list)
        for _, k in ipairs(list) do keys[#keys + 1] = k end
    end
    -- Tooltips, Menus & Popups tab
    add({
        "customTooltips", "tooltipFontScale", "tooltipPlayerTitles",
        "tooltipItemLevel", "tooltipGearScore", "tooltipItemLevelItems", "tooltipMythicScore", "tooltipShowMount",
        "tooltipShowGuildRank", "tooltipShowTarget", "tooltipShowMode",
        "tooltipShowModifier", "tooltipGrowthDirection",
        "tooltipLevelColor", "tooltipClassLineColor", "tooltipFactionColor",
        "tooltipGuildmateColor", "tooltipCompactLevel", "tooltipAFKTag",
        "uberTooltips", "uberTooltipsManual", "tooltipHideHealthStrip",
        "tooltipHealthStripTexture", "tooltipHealthStripHeight",
        "tooltipAnchorCursor", "tooltipCursorPosition",
        "tooltipCursorOffsetX", "tooltipCursorOffsetY",
        "tooltipShowBuffs", "tooltipBuffPosition", "tooltipBuffSize",
        "tooltipBuffsPerRow", "tooltipBuffOffsetX", "tooltipBuffOffsetY",
        "tooltipBgColor", "tooltipBgOpacity", "tooltipBorderSize",
        "tooltipRoundedCorners",
        "showSpellID", "spellIDModifier", "showIconID", "showItemID",
        "showItemMaxStacks", "itemStackModifier",
        "tooltipItemLevelItemsModifier", "tooltipItemLevelItemsColor",
        "tooltipItemLevelItemsCompare", "tooltipItemLevelItemsBags",
        "tooltipItemLevelItemsPosition",
        "reskinPopupsMenus", "reskinGameMenu", "reskinQueuePopup",
        "showQueueTimer", "queueTimerTextColor", "queueTimerTextSize",
        "queueTimerBarHeight", "queueTimerTextOffsetY",
        "resurrectAcceptGlow", "reskinVehicleLeaveButton",
        "reskinQueueButton", "queueButtonSize", "queueButtonIconSize",
        "queueButtonBorderSize", "queueButtonCornerRadius", "queueButtonPulse",
        "queueButtonBgColor", "queueButtonBorderColor",
        "reskinLossOfControl", "locHideBg", "locHideGlow", "locHideSeconds",
        "locCroppedIcon", "locLayout", "locSpacing", "locTimerOnIcon",
        "reskinGhostFrame", "reskinCaptureBars",
        "reskinWidgetBars", "widgetBarMinSize", "widgetBarRounded",
        "reskinExtraActionButton",
        "reskinTimerBars", "timerBarsTexture", "timerBarsFillMode",
        "timerBarsFillColor", "timerBarsFillOpacity", "timerBarsBgColor",
        "timerBarsBgOpacity", "timerBarsTypeColors", "timerBarsBreathColor",
        "timerBarsFatigueColor", "timerBarsFeignColor", "timerBarsShowText",
        "timerBarsTextSize", "timerBarsTextColor", "timerBarsTextX",
        "timerBarsTextY", "timerBarsWidth", "timerBarsHeight",
        "timerBarsCornerRadius", "timerBarsCornerMask",
        "popupMenuBackgroundColor", "popupMenuButtonBackgroundColor", "popupMenuButtonTextColorMode",
        "popupMenuButtonTextColor",
        -- Rounded Buttons (unset = on): the window skins' and Blizzard popups' buttons
        "roundedButtons",
        "accentReskinElements",
        -- The popup, menu, button and Timer Bars borders' Gradients (and End modes)
        "popupMenuBorderGradientEnabled", "popupMenuBorderGradientDir", "popupMenuBorderGradientColor",
        "popupMenuBorderGradientEndMode",
        "popupMenuButtonBorderGradientEnabled", "popupMenuButtonBorderGradientDir",
        "popupMenuButtonBorderGradientColor", "popupMenuButtonBorderGradientEndMode",
        "timerBarsBorderGradientEnabled", "timerBarsBorderGradientDir", "timerBarsBorderGradientColor",
        "timerBarsBorderGradientEndMode",
        "timerBarsBgGradientEnabled", "timerBarsBgGradientDir", "timerBarsBgGradientColor",
        -- The popup and game menu border's Corner Radius
        "popupMenuBorderCornerRadius",
    })
    -- Shared border-editor key sets (tooltip / popup menu / popup menu button)
    for _, prefix in ipairs({ "tooltip", "popupMenu", "popupMenuButton", "lootWindow", "lootIcon", "timerBars", "blizzWin" }) do
        for _, suffix in ipairs({
            "BorderTexture", "BorderThickness", "BorderThicknessPx", "BorderColor",
            "BorderColorMode", "BorderOpacity", "BorderOffsetX",
            "BorderOffsetY", "BorderShiftX", "BorderShiftY", "BorderBehind",
        }) do
            keys[#keys + 1] = prefix .. suffix
        end
    end
    -- Window Skins tab: per-window enables + skin styles + shared look
    add({
        "themedCharacterSheet", "themedInspectSheet",
        "reskinLFGMenu", "reskinGreatVault", "reskinCollections",
        "reskinPlayerSpells", "reskinAdventureGuide", "reskinProfessionsBook",
        "reskinProfessions", "reskinWorldMap", "reskinGuild", "reskinCalendar",
        "reskinAchievements", "reskinMail", "reskinCatalyst", "reskinSocket",
        "reskinItemUpgrade", "reskinLoot", "lootIconBorder", "lootWindowBorderQualityColor",
        "lootWindowBorderGradientEnabled", "lootWindowBorderGradientDir", "lootWindowBorderGradientColor",
        "lootWindowBorderGradientEndMode",
        "reskinLootToast", "lootToastQualityStrip",
        "foreverLootGlobalBorder", "foreverLootQualityBorder", "foreverLootQualityLabel",
        "lootToastQualityStripMoney", "lootToastScale",
        "reskinBNetToast",
        "reskinLootRoll", "reskinLootHistory", "reskinGroupInvite",
        "reskinReadyCheck",
        "reskinMicroMenu", "reskinBagBar", "reskinLegacySystem", "reskinHousing", "reskinDressUp", "reskinTransmog",
        "reskinMerchant", "reskinAuctionHouse", "reskinMacros",
        "reskinSettings", "reskinAddonList", "reskinCraftOrders",
        "reskinTrainer", "reskinStable", "reskinKeyring", "reskinShardTransfer", "reskinGossip", "reskinQuest", "reskinInspectRecipe",
        "gossipQuestTextScale", "questBlizzardStyling", "mapQuestLogBlizzardStyling",
        "reskinDelves", "reskinSocialUI",
        "reskinQueueStatus", "reskinDelvePicker", "reskinPlayerChoice",
        "reskinTrade", "reskinFlagCarriers", "reskinPVPScoreboard", "reskinItemText", "reskinFlightMap",
        -- The per-look window slots ride with the enables they describe.
        "windowSkinStyleSlots",
        "blizzWindowSkinStyles", "blizzWindowModernDefault", "blizzWindowBackground",
        "blizzWindowLegacyBackgrounds", "blizzWinBorderSizes",
        "blizzWinAccentBar", "blizzWinBarFill", "blizzWinLinks", "blizzWinCornerRadius",
        "thirdPartySkinsOff", "thirdPartySkinAddons",
    })
    -- Window Skins tab: per-window card options
    add({
        -- Character Sheet card
        "statCategoryColors", "statCategoryUseColor", "statSectionsOrder",
        "showMythicRating", "showItemLevel", "showUpgradeTrack", "showGems", "charSheetGearAlerts",
        "showEnchants", "showPvpItemLevel", "charSheetSocketPanel", "charSheetSeasonPanel", "charSheetSeasonVault",
        "charSheetHideSlotFlyoutArrows", "charSheetForeverTabs",
        "charSheetIconZoom", "charSheetEnchantNames", "charSheetEnchantSize",
        "flyoutItemLevels", "flyoutItemStats", "charSheetItemStats",
        "flyoutItemStatsTertiary", "charSheetItemStatsTertiary", "charSheetSocketPanelStats",
        "showCharSheetDurability", "charSheetDurabilityLocation",
        "charSheetDurabilityShowLabel", "charSheetItemLevelPos", "charSheetShowItemStats",
        "charSheetShowAvgIlvl", "charSheetGearScore",
        "showSecondaryRaw", "showSecondaryBoth",
        "showTertiaryRaw", "showTertiaryBoth", "showAdjustedStats",
        "showManaStat", "highlightSecondaryItems", "highlightTertiaryItems",
        -- Character Sheet stock styles' "Blizzard UI Color" (the style itself
        -- is per profile, on the profile root, and rides the profile)
        "charSheetBlizzColors",
        -- Inspect card
        "inspectShowEnchants", "inspectEnchantNames", "inspectEnchantSize",
        "inspectShowItemLevel", "inspectShowUpgradeTrack", "inspectItemLevelPos", "inspectShowItemStats",
        "inspectShowAvgIlvl",
        -- LFG / Quest / Merchant / Mail cards
        "lfgRememberRoles",
        "merchantShowAsList", "merchantListRowHeight", "merchantListSort", "merchantShowItemLevel", "merchantBulkBuy",
        "merchantExpand", "merchantCols", "merchantRows",
        "merchantMarkOwned", "merchantHideKnown",
        "mailAltList", "mailAltListMax", "mailAltListMinLevel", "mailAltListSort",
        -- Profession Crafting card
        "professionTabs", "professionUnlearnedSort", "professionTitleTabs",
        "professionRowIcons", "professionRowChance",
        -- Friends List card
        "friendsListCard",
    })
end

-- Snapshot the bundle for export. nil-valued keys are simply absent from the
-- snapshot; the import side clears keys absent from the bundle, so the
-- recipient lands on the exporter's EXACT two-tab configuration (absent =
-- that setting's default).
local function SnapshotBlizzSkinGlobals()
    if not EllesmereUIDB then return nil end
    local out = {}
    for _, k in ipairs(BLIZZ_SKIN_GLOBAL_KEYS) do
        local v = EllesmereUIDB[k]
        if v ~= nil then out[k] = DeepCopy(v) end
    end
    -- Unset reads as off in a standalone build and as on in the suite: the
    -- importer gets what the exporter had.
    if EllesmereUI._IS_STANDALONE then out.showSpellID = EllesmereUI.SpellIDOn() end
    return out
end

-- Apply an imported bundle: every allowlisted key takes the bundle's value,
-- INCLUDING nil (absent = exporter default), so mixed old/new state can't
-- linger. Keys outside the allowlist are ignored, so a string can never write
-- other account data (saved profiles, click casting, the per-character
-- records). Callers reload right after -- these settings install at load, so
-- no live re-apply is needed or attempted.
function EllesmereUI.ApplyBlizzSkinGlobals(bundle)
    if type(bundle) ~= "table" or not EllesmereUIDB then return end
    for _, k in ipairs(BLIZZ_SKIN_GLOBAL_KEYS) do
        EllesmereUIDB[k] = DeepCopy(bundle[k])
    end
end

-- Export deflate: the client's native compressor when it has one (a raw
-- deflate stream, the format LibDeflate writes and both decoders read), else
-- LibDeflate. Native is far faster on large profiles, which matters where an
-- export runs inside a reload click (automatic backups).
local function DeflateForExport(serialized)
    if C_EncodingUtil and C_EncodingUtil.CompressString
       and Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate then
        local ok, out = pcall(C_EncodingUtil.CompressString, serialized, Enum.CompressionMethod.Deflate)
        if ok and type(out) == "string" and #out > 0 then return out end
    end
    return LibDeflate:CompressDeflate(serialized)
end

--- The strips every profile string gets, on a deep copy (exportData) of the
--- stored profile (profileData): ExportProfile, and "Profile only" from an
--- account backup. keepUnloaded: a backup's data, which keeps the modules that
--- are off on this character (a profile delete or an import replaces those too).
local function StripProfileExportCopy(exportData, profileData, includedFolders, keepUnloaded)
    -- Import-window guard flag (see ImportProfile) is recipient-local state;
    -- never let it ride an export string. The import-flow stamps below it are
    -- payload metadata, never profile data -- strip any stale copies too (the
    -- export re-stamps them deliberately further down).
    exportData._importEstablishPending = nil
    exportData._abSpellsImported = nil
    exportData.overridesIncluded = nil
    exportData.overridesExcluded = nil
    exportData.partialImport     = nil
    exportData.skinsIncluded     = nil
    exportData.layoutExcluded    = nil
    exportData.blizzSkinGlobals      = nil
    exportData.applyBlizzSkinGlobals = nil
    exportData.applyUIScale          = nil
    -- UI accent color (per-profile): serialize the RESOLVED accent for THIS profile
    -- (works for active and non-active profiles; never mutates the stored profile, and
    -- is rename-immune since it is a data-root field, not an addons[] folder key).
    do
        local u, r, g, b = EllesmereUI.ResolveProfileAccent(profileData)
        -- Serialize useClass explicitly (see SnapshotAllAddons).
        exportData.euiAccent = { useClass = u, custom = (not u) and { r = r, g = g, b = b } or nil }
    end
    -- A shared string: only addons that are actually loaded (supports standalone installs)
    -- When includedFolders is provided, further filter to user's selection
    if exportData.addons then
        for folder in pairs(exportData.addons) do
            if not keepUnloaded and not EllesmereUI.IsModuleAddonLoaded(folder) then
                exportData.addons[folder] = nil
            elseif includedFolders and not includedFolders[folder] then
                exportData.addons[folder] = nil
            end
        end
    end
    -- Action bar spells ride only with the Action Bars data: a string without
    -- it (a subset export, a shared one with the module off) carries none.
    if not (exportData.addons and exportData.addons[AB_SPELLS_FOLDER]) then
        exportData.abSpells = nil
    end
    -- Blizzard Skins+' settings on the profile root ride with that module, and a mark
    -- that names it (BringsSkins).
    if (keepUnloaded or EllesmereUI.IsModuleAddonLoaded(SKINS_FOLDER))
       and (not includedFolders or includedFolders[SKINS_FOLDER]) then
        exportData.skinsIncluded = true
    else
        for _, k in ipairs(SKINS_ROOT_KEYS) do exportData[k] = nil end
    end
    -- Exclude spec-specific data from export
    exportData.trackedBuffBars = nil
    exportData.tbbPositions = nil
    -- Legacy account-wide spell store never travels (the per-profile snapshot
    -- carries CDM content instead).
    exportData.spellAssignments = nil
    -- HoverCast (click-cast) bindings are account-global, not per-profile. They
    -- live at EllesmereUIDB.clickCast (top-level, parallel to spellAssignments),
    -- so importing someone else's profile must never overwrite the user's own
    -- click-cast setup. Strip defensively in case a payload ever carries it.
    exportData.clickCast = nil
    return exportData
end

-- True while an automatic backup exports: the active profile's live fonts,
-- dark mode and unlock layout then go into the string only, not into the stored
-- profile as the Export button writes them (AUTOMATIC BACKUPS below). The
-- string keeps the modules that are off on this character.
local exportFreshCopyOnly = false

-- What an account (its root table) has filed in bag categories. A backup carries it on the
-- payload root, also with nothing filed: for its restore (BagKeyRenamed), and as the mark
-- of a backup (ImportProfile).
local function BagFiled(root)
    return { items = root.bagItemAssignments, perCharacter = root.bagCategoriesPerCharacter }
end

function EllesmereUI.ExportProfile(profileName, includedFolders, includeLayout, includeCDM, cdmSpecs, includeGlobals, includeOverrides, includeBlizzSkin)
    if includeLayout == nil then includeLayout = true end  -- default ON
    -- Overrides (value stores + groups + unlock-layer forks + BM forks)
    -- default ON: headless full calls (Wago, partner installers) keep
    -- carrying the complete override system exactly as classic full exports
    -- always did; the export UI passes the user's explicit Include choice.
    if includeOverrides == nil then includeOverrides = true end
    -- CDM spell layouts default ON with every spec included (cdmSpecs nil =
    -- all specs with data). Headless callers -- the Wago UI Packs creator
    -- export and partner installers -- call this bare and must receive a
    -- COMPLETE profile; the opt-in + spec-picker experience belongs to the
    -- options UI, which always passes includeCDM and cdmSpecs explicitly.
    -- (The old nil=OFF default silently shipped every Wago pack without its
    -- CDM spell layouts: the exporter never saw it because the in-game export
    -- flow passes explicit values.)
    if includeCDM == nil then includeCDM = true end
    if includeGlobals == nil then includeGlobals = true end  -- default ON ("Include Global Settings")
    -- Blizz UI Enhanced account-global bundle: headless full calls (the Wago
    -- creator export, partner installers) default ON so a pack delivers the
    -- creator's complete look -- there is no UI in that path to opt in. The
    -- export UI always passes its explicit "Window Skins" Include choice
    -- (default off there: manual sharers opt in deliberately).
    if includeBlizzSkin == nil then includeBlizzSkin = true end
    local db = GetProfilesDB()
    local profileData = db.profiles[profileName]
    if not profileData then return nil end
    -- If exporting the active profile, ensure fonts/dark mode/layout are current
    local freshen = profileName == (db.activeProfile or "Default")
    if freshen and not exportFreshCopyOnly then
        -- The override stores record an edit only as the options' Default view
        -- is left, and the export page sits in that view.
        if EllesmereUI.SpecOverrides_HarvestOpenPanel then
            EllesmereUI.SpecOverrides_HarvestOpenPanel()
        end
        profileData.fonts = DeepCopy(EllesmereUI.GetFontsDB())
        profileData.darkMode = DeepCopy(EllesmereUI.GetDarkModeDB())
        profileData.unlockLayout = SnapshotUnlockLayout()
    end
    local exportData = StripProfileExportCopy(DeepCopy(profileData), profileData, includedFolders, exportFreshCopyOnly)
    -- only the player's own backups keep the share-stripped settings
    if not exportFreshCopyOnly then StripAddonKeys(exportData.addons, SHARE_STRIPPED_ADDON_KEYS) end
    if freshen and exportFreshCopyOnly then
        exportData.fonts = DeepCopy(EllesmereUI.GetFontsDB())
        exportData.darkMode = DeepCopy(EllesmereUI.GetDarkModeDB())
        exportData.unlockLayout = SnapshotUnlockLayout()
    end
    -- The string carries the colors on screen. Never the stored profile: they
    -- can be another profile's (Pull Colors From), and edits are saved already.
    if freshen then
        exportData.customColors = DeepCopy(EllesmereUI.GetCustomColorsDB())
    end
    -- UI scale (account-wide) rides with a FULL profile so an importer can opt
    -- to match the scale the profile was designed at. Concrete number; absent
    -- when never set (old profiles carry no scale to exclude). Dropped on a
    -- subset export below alongside the other profile-global appearance.
    exportData.uiScale = (EllesmereUIDB and type(EllesmereUIDB.ppUIScale) == "number")
        and EllesmereUIDB.ppUIScale or nil
    -- CDM spell allocation travels WITH the profile: which spells sit on which bars
    -- + per-spell settings, per spec. Bar definitions already ride in the addon blob.
    if includeCDM then
        exportData.cdmSpells = SnapshotProfileCDMSpells(profileName, includedFolders, cdmSpecs)
    end
    -- Spec->profile assignments (which specs auto-load this profile) ride along as
    -- a flat spec-ID list. Always embedded; the importer only applies it when the
    -- recipient enables "Auto Assign to Specs". nil when unassigned.
    exportData.assignedSpecs = CollectAssignedSpecs(profileName)
    -- fonts/customColors/darkMode/euiAccent are profile-GLOBAL appearance and are
    -- not separable per-addon, so a subset export must not carry them (they'd
    -- clobber the recipient's). Only a full-profile export carries them.
    -- Profile-global appearance (fonts, custom colors, dark mode, accent,
    -- number format) and the account UI scale ride only when "Global Settings" is included
    -- (default ON) -- full and subset exports alike, since the unified export
    -- flow offers the toggle for both (2026-07-20 redesign; the old subset
    -- path dropped uiScale unconditionally, which would have regressed scale
    -- transfer once the separate full-export button was removed). Off = the
    -- recipient keeps their own look and scale.
    if not includeGlobals then
        exportData.fonts        = nil
        exportData.customColors = nil
        exportData.darkMode     = nil
        exportData.numberFormat = nil
        exportData.euiAccent    = nil
        exportData.uiScale      = nil
    end
    -- Blizz UI Enhanced account-global bundle ("Window & Tooltip Skins"):
    -- rides when includeBlizzSkin resolves true -- explicit opt-in from the export UI's
    -- "Window Skins" Include item, or the headless default (see the nil-default above:
    -- Wago packs deliver the creator's complete look). Gated on the module being loaded
    -- so a build without Blizz UI Enhanced never ships an empty bundle. Bundle presence
    -- in a string is therefore always deliberate, which is what lets the importer treat
    -- presence as the apply signal (the import dialog's checkbox strips the bundle for
    -- recipient-side opt-out).
    if includeBlizzSkin and EllesmereUI.IsModuleAddonLoaded("EllesmereUIBlizzardSkin") then
        exportData.blizzSkinGlobals = SnapshotBlizzSkinGlobals()
    end
    -- Layout relationships (unlockLayout) are governed by the "Include layout"
    -- toggle and FILTERED per-module: only relationships whose both endpoints are
    -- in the selected modules survive (subset export), and no-checkbox-module
    -- (Dragon Riding) + stale (deleted-bar) edges are always dropped. A canonical
    -- keyToFolder meta rides along so the importer can attribute each edge. Full
    -- export (no includedFolders) keeps the relationships of the modules that are on,
    -- a backup those of every module.
    local fLayout, layoutMeta = EllesmereUI.BuildExportUnlockLayout(
        exportData.unlockLayout, includeLayout,
        includedFolders or (not exportFreshCopyOnly and LoadedLayoutFolders()) or nil)
    exportData.unlockLayout     = fLayout      -- nil when includeLayout is off
    exportData.unlockLayoutMeta = layoutMeta   -- nil when includeLayout is off
    -- Override system (2026-07-20 redesign): ALL-OR-NOTHING under the single
    -- "Overrides" include. Value stores, group definitions, the spec/cond unlock-layer
    -- FORKS, and the BM forks travel together or not at all -- there is no per-module
    -- override merging anymore (and forks were never per-module separable anyway).
    -- Excluded -> strip everything and stamp overridesExcluded so the importer KEEPS
    -- the recipient's stores instead of reading the stripped nils as "exporter had
    -- none, wipe yours". Included on a SUBSET export -> stamp overridesIncluded: subset
    -- strings default to keep-recipient at import (matching legacy subset behavior), so
    -- carrying overrides needs the positive marker.
    if includeOverrides then
        if includedFolders then
            exportData.overridesIncluded = true
        end
    else
        -- Without its store an applied override's value would read as the shared one.
        if EllesmereUI.SpecOverrides_PutShared then
            EllesmereUI.SpecOverrides_PutShared(exportData)
        end
        exportData.specOverrides       = nil
        exportData.specOverrideGroups  = nil
        exportData.specOverrideNextId  = nil
        exportData.condOverrides       = nil
        exportData.condOverrideGroups  = nil
        exportData.condOverrideNextId  = nil
        exportData.specUnlockOverrides = nil
        exportData.condUnlockOverrides = nil
        exportData.specBmOverrides     = nil
        exportData.condBmOverrides     = nil
        exportData.specDmOverrides     = nil
        exportData.condDmOverrides     = nil
        exportData.unlockOverrideAnchors = nil
        exportData.overridesExcluded   = true
    end
    -- Bookkeeping of the stored profile, read by PutShared just now: only the player's own
    -- backup keeps it, for its restore (SpecOverrides_ImportTaken).
    if not (exportFreshCopyOnly and includeOverrides) then exportData._ovRebank = nil end
    -- Layout deliberately excluded: stamped for the importer's baseline
    -- layout handling (kept for compatibility; fork keep/take is governed by
    -- the overrides stamps above since the 2026-07-20 redesign).
    if not includeLayout then
        exportData.layoutExcluded = true
    end
    -- A subset export IS a partial import regardless of what the recipient
    -- checks: stamp it at the source so the store merge takes the same
    -- keep-existing subset path the import dialog stamps on deselection.
    if includedFolders then
        exportData.partialImport = true
    end
    -- Per-character account data (gold ledger, upgrade-calc caches) never rides
    -- a shared string -- see PRIVATE_ADDON_KEYS. exportData is already a deep
    -- copy, so this strips the payload without touching the stored profile.
    StripPrivateAddonData(exportData.addons)
    FillAccountFallbacks(exportData.addons, EllesmereUIDB)
    -- Normalize local db.folder keys -> canonical (suite) keys so the string
    -- imports correctly into any build. No-op in the suite (canon == folder).
    exportData.addons = AddonsToCanon(exportData.addons)
    if RekeyOverrides then RekeyOverrides(exportData, true) end
    local payload = { version = EllesmereUI.LayoutExportVersion(exportData), type = "full", data = exportData }
    EllesmereUI.StampPayloadClient(payload)
    -- The screen it was made on (payload root, never stored: ScreenStamp).
    payload.meta = EllesmereUI.ScreenStamp(profileName == (db.activeProfile or "Default"))
    if exportFreshCopyOnly and (not includedFolders or includedFolders.EllesmereUIBags) then
        payload.bagFiled = BagFiled(EllesmereUIDB)
    end
    local serialized = Serializer.Serialize(payload)
    if not LibDeflate then return nil end
    local compressed = DeflateForExport(serialized)
    local encoded = LibDeflate:EncodeForPrint(compressed)
    return EXPORT_PREFIX .. encoded
end

-- Public: re-encode a decoded payload back to an import string.
function EllesmereUI.EncodePayload(payload)
    if not payload then return nil end
    if EllesmereUI.LayoutExportVersion(payload.data) == 4 then payload.version = 4 end
    local serialized = Serializer.Serialize(payload)
    if not LibDeflate then return nil end
    local compressed = LibDeflate:CompressDeflate(serialized)
    local encoded = LibDeflate:EncodeForPrint(compressed)
    return EXPORT_PREFIX .. encoded
end

-- A small share string of a feature's own (Talent Reminders): "!EUI" .. tag
-- .. "_" then the data serialized, deflated and made printable. Its prefix is
-- never a profile string's ("!EUI_"), so neither import takes the other's.
-- Decode returns the data table, or nil and a reason; a malformed or deeply
-- nested string fails here, never in the caller.
function EllesmereUI.EncodeShareString(tag, data)
    if not LibDeflate or type(data) ~= "table" then return nil end
    local compressed = LibDeflate:CompressDeflate(Serializer.Serialize(data))
    return "!EUI" .. tag .. "_" .. LibDeflate:EncodeForPrint(compressed)
end

function EllesmereUI.DecodeShareString(tag, str)
    if type(str) ~= "string" then return nil, "invalid" end
    str = strtrim(str)
    local prefix = "!EUI" .. tag .. "_"
    if str:sub(1, #prefix) ~= prefix then return nil, "prefix" end
    if not LibDeflate then return nil, "invalid" end
    local decoded = LibDeflate:DecodeForPrint(str:sub(#prefix + 1))
    local raw = decoded and LibDeflate:DecompressDeflate(decoded)
    if not raw then return nil, "invalid" end
    local ok, data = pcall(Serializer.Deserialize, raw)
    if not ok or type(data) ~= "table" then return nil, "invalid" end
    return data
end

-------------------------------------------------------------------------------
--  Bag category keys
--
--  A category the player made is saved in its profile as "Custom_<number>",
--  while what is filed in it (its items, Keep Gear per Character, a Junk
--  mark's memory) is account-wide by that key. So one key means one category
--  in every profile, told by its name: categories of the same name share
--  their items, any other category has a number of its own.
-------------------------------------------------------------------------------
-- The name a bagUserCategories entry shows: its rename, else the saved name.
local function BagCategoryName(bags, uc)
    local state = bags.bagCategoryState and bags.bagCategoryState[uc.key]
    return state and state.rename or uc.name
end

-- known[key] = the names that key has in the stored profiles (true), or the one
-- it had when it was deleted ("gone"); an empty set for a key that only has
-- something filed under it.
local function KnownBagCategories()
    local known = {}
    local function Add(key, name, gone)
        if type(key) ~= "string" or not key:find("^Custom_%d+$") then return end
        local names = known[key]
        if not names then names = {}; known[key] = names end
        if name ~= nil then names[name] = gone or true end
    end
    for _, pdata in pairs(EllesmereUIDB.profiles or {}) do
        local bags = type(pdata.addons) == "table" and pdata.addons.EllesmereUIBags
        for _, uc in ipairs(bags and bags.bagUserCategories or {}) do
            Add(uc.key, BagCategoryName(bags, uc))
        end
    end
    -- A deleted one keeps its key, unless a profile has it again
    for key, name in pairs(EllesmereUIDB.bagDeletedCategories or {}) do
        if not known[key] then Add(key, name, "gone") end
    end
    for _, key in pairs(EllesmereUIDB.bagItemAssignments or {}) do Add(key) end
    for _, key in pairs(EllesmereUIDB.bagJunkPrev or {}) do Add(key) end
    for key in pairs(EllesmereUIDB.bagCategoriesPerCharacter or {}) do Add(key) end
    for _, own in pairs(EllesmereUI.CharFieldMap("bagItemAssign")) do
        for _, key in pairs(own) do Add(key) end
    end
    return known
end

-- A deleted category's key is a category's again. Its record stays for when that one
-- goes with its profile, under the name it has now.
local function KeyInUse(key, name)
    local gone = EllesmereUIDB.bagDeletedCategories
    if gone and gone[key] then gone[key] = name end
    return key
end

--- The key for a category called name that would be numbered key: the one a
--- category of that name already has in another profile, else the one a deleted
--- category of that name had, else the next number nothing uses. taken = the keys
--- its own profile uses.
function EllesmereUI.BagCategoryKey(name, key, taken, known)
    known = known or KnownBagCategories()
    for _, how in ipairs({ true, "gone" }) do
        if known[key] and known[key][name] == how and not taken[key] then return KeyInUse(key, name) end
        local same
        for k, names in pairs(known) do
            local kn = names[name] == how and not taken[k] and tonumber(k:match("%d+$"))
            if kn and (not same or kn < same) then same = kn end
        end
        if same then return KeyInUse("Custom_" .. same, name) end
    end
    local n = tonumber(key:match("%d+$"))
    while known[key] or taken[key] do
        n = n + 1
        key = "Custom_" .. n
    end
    return key
end

--- Categories of a profile's Bags data (key: only that one) are deleted or reset:
--- their keys go to no other category, as a backup can bring them back.
function EllesmereUI.BagCategoriesGone(bags, key)
    local gone = EllesmereUIDB.bagDeletedCategories
    for _, uc in ipairs(bags and bags.bagUserCategories or {}) do
        if not key or uc.key == key then
            if not gone then gone = {}; EllesmereUIDB.bagDeletedCategories = gone end
            gone[uc.key] = BagCategoryName(bags, uc)
        end
    end
end

-- The player's own backup has a category called name under a key that goes by another
-- name now: the same one, renamed since (true), or another one, made after it was deleted?
-- Deleting a category drops its Keep Gear per Character switch and all that is filed in it,
-- so one of these still there says it is the same. filed: what the account had filed at the
-- backup (BagFiled). Without it (an older backup) it counts as the same one, unless that
-- name has a key here.
local function BagKeyRenamed(key, name, filed, known)
    if not filed then
        for _, names in pairs(known) do
            if names[name] == true then return false end
        end
        return true
    end
    local now = BagFiled(EllesmereUIDB)
    if (filed.perCharacter or {})[key] and (now.perCharacter or {})[key] then return true end
    local lists = EllesmereUI.CharFieldMap("bagItemAssign")
    lists.shared, lists.junk = now.items, EllesmereUIDB.bagJunkPrev
    for itemID, k in pairs(filed.items or {}) do
        if k == key then
            for _, list in pairs(lists) do
                if list[itemID] == key then return true end
            end
        end
    end
    return false
end

-- An imported profile's Bags data: a category whose key means another category
-- here moves to a key of its own, with everything in that data saved by it. A
-- key no profile names stays: what is filed under it is usually this very
-- category's, from before the profile was deleted or replaced (a backup).
-- backup: the payload, while it is the player's own backup that is restored.
local function OwnBagCategoryKeys(addons, backup)
    local bags = type(addons) == "table" and addons.EllesmereUIBags
    local cats = type(bags) == "table" and bags.bagUserCategories
    if type(cats) ~= "table" or #cats == 0 then return end
    local known, taken, move, strangers = KnownBagCategories(), {}, {}, {}
    for _, uc in ipairs(cats) do
        local names, name = known[uc.key], BagCategoryName(bags, uc)
        if not names or not next(names) or names[name]
           or backup and BagKeyRenamed(uc.key, name, backup.bagFiled, known) then
            taken[KeyInUse(uc.key, name)] = true
        else
            strangers[#strangers + 1] = uc
        end
    end
    for _, uc in ipairs(strangers) do
        local key = EllesmereUI.BagCategoryKey(BagCategoryName(bags, uc), uc.key, taken, known)
        move[uc.key], taken[key] = key, true
    end
    if not next(move) then return end
    local function Moved(v)
        if type(v) ~= "table" then return move[v] or v end
        local out = {}
        for k, e in pairs(v) do
            -- "<key>/<part>": a part of a category's List section
            local key, part = tostring(k):match("^(Custom_%d+)(.*)$")
            if move[key] and (part == "" or part:sub(1, 1) == "/") then k = move[key] .. part end
            out[k] = Moved(e)
        end
        return out
    end
    addons.EllesmereUIBags = Moved(bags)
end

-------------------------------------------------------------------------------
--  FULL ACCOUNT EXPORT  (separate format, purely additive)
--
--  A string that carries the WHOLE central store: every account-global key
--  plus the ACTIVE profile. The recipient ends up with the exporter's account
--  setup, including everything a normal profile string deliberately refuses
--  to carry -- HoverCast bindings, CDM spell assignments, Quality of Life
--  account settings, unlock anchors and size matches, UI scale, spec
--  assignments, first-install state. Stores keyed by the recipient's own
--  profiles keep the recipient's entries and take only the carried
--  profile's from the string (FULL_IMPORT_MERGE: profile keybinds, sync
--  groups, color pull-from pointers, the other profiles' CDM spell
--  layouts). Color palettes all profiles share are pulled from the carried
--  profile, so its colors show.
--
--  It shares NOTHING with ExportProfile / ImportProfile: no include toggles,
--  no per-module filtering, no canonical re-keying, no store merging, no
--  partial/override stamps. Those functions are untouched and never see a
--  full-account payload -- the import UI routes on the `fullExport` stamp
--  before the normal flow is reached.
--
--  The builder copies the store WHOLESALE and subtracts, rather than listing
--  what to include: any account key added in a future version rides
--  automatically instead of being silently missed.
--
--  FULL_EXPORT_EXCLUDED lists what it leaves out.
-------------------------------------------------------------------------------
local FULL_EXPORT_TYPE = "fullaccount"
local FULL_EXPORT_EXCLUDED = {
    -- Per-character data that is nobody else's
    chars                 = true, -- every character's own data, by GUID (EllesmereUI.Chars)
    goldLedger            = true, -- warband gold and the tracking switch
    groupFinderApps       = true, -- Group Finder application counts (account, session)
    mailAltFriends        = true, -- Mail card Alt List: friends' characters seen
    communityHidden       = true, -- Friends Online tooltip: communities unticked, by this account's club ids
    kickMarkers           = true, -- Kick Tracker: the group's announced markers of one instance
    loadoutManager        = true, -- Loadout Manager's General settings (its loadouts are in the character roster, never exported)
    dataBarsGold          = true, -- legacy gold keys: on disk until Bags or
    characterGold         = true, -- DataBars loads and absorbs them
    warbandGold           = true,
    -- Per-character stores of older builds, folded into chars by
    -- char_roster_v1; strings from those builds still carry them
    lastSpecByChar        = true, -- spec of each character's last session
    qolUpgradeCalcChars   = true, -- Upgrade Calculator cache
    xpBarChars            = true, -- XP bar session clock, rate, time this level
    timePlayedChars       = true, -- Time Played block totals
    travelHearths         = true, -- Travel block: hearth bind and ready time
    questWatchChars       = true, -- Forever quest tools: filter/auto-track moves
    questTrackerChars     = true, -- Forever quest tracker: untracked, collapsed, pinned
    cdmRepopulatePending  = true, -- CDM spec repopulate state
    cdmRepopulateDone     = true,
    cdmCachedBarSizes     = true, -- CDM bar sizes
    mailAltRoster         = true, -- Mail card Alt List
    mailAltHidden         = true, -- and the characters it hides
    lootFeedHistory       = true, -- Forever Loot History rows
    raidHoroscope         = true, -- Party Mode birthdays
    searchPicks           = true, -- options search: the player's own picks
    bagCurrencyByChar     = true, -- Bags tracked currencies
    bagPinnedByChar       = true, -- Bags pinned items
    bagDeletedCategories  = true, -- Bags: the keys of this account's deleted categories
    mageArmorByChar       = true, -- AuraBuff Reminders (Forever): last mage armor
    classBuffByChar       = true, -- and last class buff lines
    spellUprankChars      = true, -- Auto Uprank: highest ranks per character and pet
    global                = true, -- friend groups, keyed by BattleTag
    -- Game settings from before EllesmereUI, put back by Uninstall EUI
    restoreOnUninstall    = true, -- EllesmereUI_Uninstall.lua
    gfxBackup             = true, -- Optimize My FPS and Graphics' Restore values
    debugAddOns           = true, -- Debug Mode: the addons it turned off, per character
    debugErrors           = true, -- and the Lua errors it saved
    cdmCensus             = true, -- three retired 12.2 development tools whose records settings saved by a
    cdmOwnDrawn           = true, -- a retired 12.2 test switch that settings saved by a test build may still hold
    cdmTotemProbe         = true, -- development build may still hold (the census and two probes)
    cdmBuffProbe          = true,
    profileBackups        = true, -- Backups (Profiles page): the player's own, and each holds a full export
    profileBackupsEnabled = true, -- and its settings (Global Settings > General) and daily stamp
    profileBackupsKeep    = true,
    profileBackupsDaily   = true,
    profileBackupsDailyDay = true,
    profileBackupsAllProfiles = true,
    -- The recipient's own version stamps: carried, they would raise a version
    -- backup and the Patch Notes dot at the next load
    lastLoginVersion      = true,
    patchDotPending       = true,
    friendlyPlateVisSaved = true, -- friendly plates hidden in a follower dungeon
    chatTellMuted         = true, -- whisper sound Chat muted
    -- The first-run setup wizard's own state (EllesmereUI_SetupWizard.lua):
    -- a string carrying it would bring the wizard over the recipient's setup
    setupWizardPending    = true,
    setupWizardPreview    = true,
    setupWizardNewProfile = true, -- a new profile's wizard run, asked for before a reload
    chatClassColorWas     = true, -- the game's chatClassColorOverride before Chat's Name of Chatter hold
    lootSparklesWas       = true, -- the game's loot sparkle CVar before Sparkles' hold
    lootSparklesSoftWas   = true, -- the game's soft interact CVars before Sparkles' hold
    lootSparklesSoftOff   = true, -- the soft interact CVars the player changed since a Sparkles kind was turned on
    lootSparklesPlateWas  = true, -- the game's object nameplate distance before Sparkles raised it while moving
    -- Compare & Import: its two tours stay for the importer, the map window stays where it was dragged
    compareTourSeen       = true,
    compareMapTourSeen    = true,
    compareMapPos         = true,
    -- Opened inline cogs: their notification dots stay for the importer
    cogSeen               = true,
    -- A retired Quest Tracker development switch an account may still hold
    questTrackerDev       = true,
    -- Appearance opened once: the sidebar's NEW badge stays for the importer
    appearanceNewSeen     = true,
    -- The Friends List's move into Blizzard Skins+ (EllesmereUI_FriendsMove.lua)
    friendsListMoved      = true,
    friendsListOnly       = true,
    -- The Gamepad style's bag notice: the importer gets their own
    bagPadNoticeShown     = true,
    -- Where the player dragged Click to Edit Anything's banner (this screen's)
    clickToEditBanner     = true,
    -- Specs with no assigned profile: the player's own answer, and who played last
    unassignedSpecRule    = true,
    profileSession        = true,
}

-- Root stores keyed by profile name, and the list of finished migrations,
-- describe the recipient's own profiles. A full import keeps them and takes
-- from the string only the carried profile's entry:
-- fn(own, fromString, carriedName) -> new value.
local function KeepOwn(own) return own end
-- A pointer to one profile: the recipient's stands; the string's is taken only
-- when the recipient has none and it names the carried profile.
local function OwnOrCarried(own, str, name)
    if own == nil and str == name then return str end
    return own
end
local FULL_IMPORT_MERGE = {
    -- A finished migration stays finished, or it would run again over the
    -- recipient's own profiles. What the string still needed ran on it alone
    -- (EllesmereUI.MigrateImportedAccount).
    _migrations = function(own, str)
        if type(own) ~= "table" then return str end
        for id, done in pairs(type(str) == "table" and str or {}) do
            if own[id] == nil then own[id] = done end
        end
        return own
    end,
    syncedModules  = KeepOwn,
    lastNonSpecProfile = OwnOrCarried,
    colorsPullFrom     = OwnOrCarried,
    colorsSectionPullFrom = function(own, str, name)
        if type(own) ~= "table" then own = {} end
        if type(str) == "table" then
            for section, p in pairs(str) do
                if p == name and own[section] == nil then own[section] = p end
            end
        end
        return own
    end,
    profileKeybinds = function(own, str, name)
        if type(own) ~= "table" then own = {} end
        local key = type(str) == "table" and str[name]
        if key then
            for n, k in pairs(own) do
                if k == key and n ~= name then return own end
            end
            own[name] = key
        end
        return own
    end,
    spellAssignments = function(own, str, name)
        if type(str) ~= "table" then return own end
        if type(own) ~= "table" then own = {} end
        local profiles = type(own.profiles) == "table" and own.profiles or {}
        for k, v in pairs(str) do
            if k ~= "profiles" then own[k] = v end
        end
        profiles[name] = type(str.profiles) == "table" and str.profiles[name] or nil
        own.profiles = profiles
        return own
    end,
}

-------------------------------------------------------------------------------
--  RESTORE_SETTINGS: the account-wide settings a restore of the player's own
--  backup (Backups page > Full account) puts back to unset when the backup
--  holds none, as unset reads as the setting's default. Exports leave absent
--  keys absent, and a pasted Full Export never clears one.
--
--  CO-MAINTAIN: a new account-wide setting (an EllesmereUIDB root key an options
--  page writes) goes here, beside its line in the module's onReset. Window Skins
--  and Tooltips & Menus settings come from BLIZZ_SKIN_GLOBAL_KEYS. Never listed:
--  what a player collected or arranged (bag filings and pins, click casting,
--  macros, anchors, positions), records, history, tips seen, stamps, the palette
--  and fonts of a profile, and every key of FULL_EXPORT_EXCLUDED or
--  FULL_IMPORT_MERGE.
-------------------------------------------------------------------------------
local RESTORE_SETTINGS = {}
-- Settings tables that also hold records: these fields stay as they are now.
local RESTORE_KEEP_FIELDS = {
    flightTimer  = { "times", "speed" },  -- learned flight times
    fishing      = { "held" },            -- the game settings a fishing session holds
    worldMapFade = { "mapFadeWas" },      -- the game's own setting from before
}
do
    local keys = RESTORE_SETTINGS
    local function add(list)
        for _, k in ipairs(list) do keys[#keys + 1] = k end
    end
    add(BLIZZ_SKIN_GLOBAL_KEYS)
    -- The border fields the Window Skins reset clears beside those keys
    for _, prefix in ipairs({ "tooltip", "popupMenu", "popupMenuButton", "lootWindow", "lootIcon", "timerBars", "blizzWin" }) do
        for _, suffix in ipairs({
            "BorderGradientEnabled", "BorderGradientDir", "BorderGradientColor",
            "BorderGradientEndMode", "BorderCornerRadius",
        }) do
            keys[#keys + 1] = prefix .. suffix
        end
    end
    -- Character Sheet card: shown stat categories and crests
    add({
        "showStatCategory_Attributes", "showStatCategory_SecondaryStats", "showStatCategory_Tertiary",
        "showStatCategory_Attack", "showStatCategory_Defense", "showStatCategory_Crests", "showStatCategory_PvP",
        "showCrest_Myth", "showCrest_Hero", "showCrest_Champion", "showCrest_Veteran", "showCrest_Adventurer",
    })
    -- Global Settings and Appearance
    add({
        "activeTheme", "accentColor", "panelScale", "ppUIScale", "ppUIScaleAuto", "displayLocale",
        "fctFont", "fctFontPath", "fctFontPathFor", "glowTemplate", "colorsSectionApplyAll",
        "relaxedAnimations", "relaxedAnimationsExcept", "relaxedAnimationsSpeed",
        "optionsShortcuts", "optionsShortcutSearch", "optionsShortcutUndo", "searchPicksOn",
        "hideSyncIcons", "hideSyncIconsOnlyFull", "hideGameMenuButton", "hideReloadMenuButton",
        "hideUnlockMenuButton", "showMinimapButton", "patchDotDisabled",
        "confirmButtonOnLeft",
        "unlockOverlapMethod", "unlockPointHandles", "unlockPointColors",
        "brightenSwiftmend", "timerSecondsDown", "suppressErrors", "crosshairSize",
    })
    -- Quality of Life
    add({
        "hideBlizzardPartyFrame", "quickLoot", "autoGossip", "autoGossipShiftSkip",
        "autoGossipDisableInstance", "autoGossipIgnoreTrivial",
        "dialogKeys", "dialogKeysKey", "dialogKeysNumbers", "dialogKeysPopups", "dialogKeysPopupTypes",
        "dialogKeysDeathPopups", "dialogKeysCraft",
        "skipCinematics", "skipCinematicsAuto", "autoFillDelete", "autoInsertKeystone",
        "keystoneGroupButtons", "instanceResetAnnounce", "instanceResetAnnounceMsg",
        "quickSignup", "persistSignupNote", "ahCurrentExpansion",
        "hideTalkingHead", "muteTalkingHead", "hideScreenshotStatus", "trainAllButton",
        "autoUnwrapCollections", "autoOpenContainers", "autoOpenContainersExcludeWarbound",
        "autoOpenContainersHoldCappedArtisanPayouts", "bonusRollConfirmation", "bonusRollOnly",
        "tintKnownItems", "tintKnownItemsColor",
        "autoRepair", "autoRepairGuild", "repairCoinIcons", "autoSellJunk", "blizzCDMSlash",
        "fpsToggleKey", "envPingKey", "disableRightClickTarget", "disableRightClickTargetAllyCombat",
        "guildChatPrivacy", "mapCoords", "mapCoordsTextSize",
        "mapSidebarsClear", "mapSidebarsOpacity", "mapSidebarsClickThrough",
        "autoAcceptRes", "autoAcceptResCombat", "autoReleaseBG", "hideTransforms", "hideTransformItems",
        "keystonePopup", "teleportPrompt", "waypointCmd", "pasteCommands", "autoLogging",
        "hideErrorMessages", "hideTutorials", "hideLootHistory", "lootHistoryMode", "lootHistoryDelay",
        "hideBanners", "hideAlertToasts", "hideAlertToastsLoot", "hideAlertToastsAchievements",
        "hideAlertToastsHousing", "levelUpToast",
        "shifterEnabled", "shifterNoShift", "shifterLootUnlock", "shifterLootHideOverlays",
        "shifterTopBarUnlock", "shifterTopBarHideOverlay", "shifterBattlegroundUnlock",
        "shifterBattlegroundHideOverlays",
    })
    add(QOL_FALLBACK_KEYS)
    add(RESTED_FALLBACK_KEYS)
    -- Party Mode (not partyMode itself: whether it runs right now)
    add({
        "partyModeKey", "partyModeMPlusDuration", "partyModeBrightness", "partyModeDimLights",
        "partyModeSpinSpeed", "partyModeSoundKey", "partyModeRandomCooldown",
        "partyModeTriggerKeystone", "partyModeTriggerMythicBoss", "partyModeTriggerHeroicBoss",
        "partyModeTriggerNormalBoss", "partyModeTriggerLFRBoss", "partyModeTriggerMythic0",
        "partyModeTriggerBloodlust", "partyModeTriggerLevelUp", "partyModeTriggerWaypoint",
        "partyModeTriggerRatedBG", "partyModeTriggerRatedArena", "partyModeTriggerRandom",
        "partyModeAfk", "partyModeAfkSpeed", "partyModeAfkSpin", "partyModeAfkSpinSpeed",
        "partyModeAfkCorner", "partyModeAfkCornerSize", "partyModeAfkCornerSecs",
        "partyModeAfkScale", "partyModeAfkFlip", "partyModeAfkFlipSpeed",
    })
    -- Bags, Nameplates, Raid & Party Frames, Group Finder, Minimap and Data Bars
    add({
        "bagOfflineBank", "bagPinsPerCharacter", "bagAutoGold", "bagAutoGoldAmount", "bagAutoGoldChat",
        "nameplateKeptCVars", "extraFramesKey", "groupFinder", "prioritizeFavoriteHearthstones",
    })
    -- Forever Essentials (with the tables of RESTORE_KEEP_FIELDS)
    add({
        "threatMeter", "lootFeed", "spellUprank", "syncActionBars", "lfgLanguages", "lfgZones",
        "lootSparkles", "biomeLine", "biomeButton", "junkList", "restock", "simplifiedStats",
        "activeForm", "classicSpellbook", "classicTalents", "macroManager", "questRewards",
        "zoneLevels", "inGameNavigation", "petSummon", "mapTravel", "worldMapReveal", "gatherSkill",
    })
end

--- Unsets every account-wide setting the backup's data holds nothing for.
local function ClearSettingsBackupLacks(data)
    for _, k in ipairs(RESTORE_SETTINGS) do
        if data[k] == nil then EllesmereUIDB[k] = nil end
    end
    for k, fields in pairs(RESTORE_KEEP_FIELDS) do
        local own = EllesmereUIDB[k]
        if data[k] == nil and type(own) == "table" then
            local kept = {}
            for _, f in ipairs(fields) do kept[f] = own[f] end
            EllesmereUIDB[k] = next(kept) ~= nil and kept or nil
        end
    end
end

--- Builds a full-account payload. opts (Automatic Backups only, nil for the
--- export button): allProfiles = every profile travels, not only the active
--- one; raw = the store exactly as saved (taken while the saved variables
--- load: no override harvest, no live getters, which would seed defaults).
--- Names of a profiles table in order: first (when it is a profile), then
--- order, then the rest; each once.
local function OrderedProfileNames(profiles, order, first)
    local out, seen = {}, {}
    if type(profiles) ~= "table" then return out end
    local function Add(n)
        if n ~= nil and profiles[n] and not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    Add(first)
    for _, n in ipairs(type(order) == "table" and order or {}) do Add(n) end
    for n in pairs(profiles) do Add(n) end
    return out
end

--- Profile names a decoded full-account payload carries, in its order.
function EllesmereUI.FullAccountPayloadProfiles(payload)
    local data = type(payload) == "table" and type(payload.data) == "table" and payload.data or {}
    return OrderedProfileNames(data.profiles, data.profileOrder)
end

local function BuildFullAccountPayload(opts)
    local raw = opts and opts.raw
    -- Same freshness boundary the profile export uses: bank live override
    -- edits into their stores before snapshotting. The open panel's view is
    -- closed first: while it is up, the live unlock layout is not banked.
    if not raw and EllesmereUI.SpecOverrides_HarvestCurrent then
        if EllesmereUI.SpecOverrides_CloseEditSessions then EllesmereUI.SpecOverrides_CloseEditSessions() end
        EllesmereUI.SpecOverrides_HarvestCurrent()
    end
    local db = GetProfilesDB()
    local activeName = db.activeProfile or "Default"
    local out = {}
    for k, v in pairs(EllesmereUIDB) do
        if k ~= "profiles" and not FULL_EXPORT_EXCLUDED[k] then
            out[k] = DeepCopy(v)
        end
    end
    -- The export button sends ONLY the active profile; the exporter's other
    -- profiles are their own business and would overwrite same-named
    -- profiles on import. An all-profiles backup carries every profile; its
    -- restore (and a paste of its string) adds them under new names.
    out.profiles = {}
    local names = { activeName }
    if opts and opts.allProfiles then
        names = OrderedProfileNames(db.profiles, db.profileOrder)
    end
    for _, name in ipairs(names) do
        local prof = db.profiles and db.profiles[name]
        if type(prof) == "table" then
            local copy = DeepCopy(prof)
            -- Freshen profile-global appearance and the unlock layout from live,
            -- mirroring what ExportProfile does for the active profile -- but on
            -- the COPY. A full export never mutates stored data.
            if name == activeName and not raw then
                copy.fonts        = DeepCopy(EllesmereUI.GetFontsDB())
                copy.darkMode     = DeepCopy(EllesmereUI.GetDarkModeDB())
                copy.unlockLayout = SnapshotUnlockLayout()
                -- The colors on screen, for a string without their source
                -- profile. With every profile along, each keeps its own.
                if not (opts and opts.allProfiles) then
                    copy.customColors = DeepCopy(EllesmereUI.GetCustomColorsDB())
                end
            elseif raw and not opts.allProfiles then
                -- The same from the store as saved: GetCustomColorsDB would
                -- create tables in it.
                local colors = {}
                for key, section in pairs(EllesmereUI._COLOR_SECTION_OF) do
                    local src = EllesmereUI._ColorSectionProfile(section)
                    colors[key] = src and src.customColors and DeepCopy(src.customColors[key])
                end
                copy.customColors = colors
            end
            -- Recipient-local import bookkeeping never rides a string.
            copy._importEstablishPending = nil
            copy._abSpellsImported = nil
            -- A backup (opts) keeps these: its restore settles the note
            -- (SpecOverrides_RebankNoted), and the item switches are the player's own.
            if not opts then
                copy._ovRebank = nil
                StripAddonKeys(copy.addons, SHARE_STRIPPED_ADDON_KEYS)
            end
            -- The gold ledger and Upgrade Calculator cache also have LEGACY homes
            -- inside the module profile blobs (see PRIVATE_ADDON_KEYS); an older
            -- profile can still carry them there, and they are excluded from a
            -- full export at every address they have ever lived at.
            StripPrivateAddonData(copy.addons)
            out.profiles[name] = copy
        end
    end
    out.activeProfile = activeName
    out.profileOrder  = (opts and opts.allProfiles) and names or { activeName }
    local payload = {
        version     = EllesmereUI.LayoutExportVersion(out),
        type        = FULL_EXPORT_TYPE,
        fullExport  = true,     -- the routing stamp the import flow reads
        profileName = activeName,
        data        = out,
    }
    EllesmereUI.StampPayloadClient(payload)
    return payload
end

local function EncodeFullAccountPayload(payload)
    local serialized = Serializer.Serialize(payload)
    local compressed = DeflateForExport(serialized)
    return EXPORT_PREFIX .. LibDeflate:EncodeForPrint(compressed)
end

--- Builds a full-account export string, or nil.
function EllesmereUI.ExportFullAccountData()
    if not EllesmereUIDB then return nil end
    if not LibDeflate then return nil end
    local payload = BuildFullAccountPayload()
    -- A standalone's string names the modules as the suite does, as its profile
    -- strings do (its own backups keep its names).
    if RekeyOverrides then
        for _, prof in pairs(payload.data.profiles) do
            prof.addons = AddonsToCanon(prof.addons)
            RekeyOverrides(prof, true)
        end
    end
    return EncodeFullAccountPayload(payload)
end

--- True for a decoded payload produced by ExportFullAccountData. The import
--- UI checks this BEFORE handing anything to the normal profile flow.
function EllesmereUI.IsFullAccountPayload(payload)
    return type(payload) == "table"
        and (payload.fullExport == true or payload.type == FULL_EXPORT_TYPE)
end

--- Applies a full-account payload and reloads. Replaces every account-global
--- key the string carries and installs its profile, then reloads so every
--- module rebuilds from the new store. Caller owns the confirmation.
--- ownBackup (the Backups page's restore): the account-wide settings the backup
--- has none of go back to unset, their default when it was made.
function EllesmereUI.ImportFullAccountData(payload, ownBackup)
    if not EllesmereUI.IsFullAccountPayload(payload) then return false end
    local data = payload.data
    if type(data) ~= "table" or not EllesmereUIDB then return false end
    -- The reload is asked for first in the click (RequestReload); the client
    -- reloads only once this function has finished, so everything below lands.
    EllesmereUI.RequestReload(EllesmereUI.L("Profile Imported"), EllesmereUI.ImportReloadMessage(payload))
    -- Close any edit session or Default view and bank live edits while the stores
    -- are still the recipient's: a later exit would bank live into the import.
    if EllesmereUI.SpecOverrides_CloseEditSessions then EllesmereUI.SpecOverrides_CloseEditSessions() end
    if EllesmereUI.SpecOverrides_HarvestCurrent then EllesmereUI.SpecOverrides_HarvestCurrent() end
    PushSyncGroups()
    local activeName = data.activeProfile or payload.profileName or "Default"
    -- Automatic backup: the account settings with the active profile, and
    -- the same-named profile this replaces when it is another one.
    EllesmereUI.ProfileBackup_Take("fullImport", nil, "account")
    if type(EllesmereUIDB.profiles) == "table" and EllesmereUIDB.profiles[activeName]
       and activeName ~= (EllesmereUIDB.activeProfile or "Default") then
        EllesmereUI.ProfileBackup_Take("import", nil, "profile", activeName)
    end

    -- 1) Account globals, wholesale. profiles/profileOrder/activeProfile are
    --    handled below; the excluded per-character blobs are refused on the
    --    way IN as well, so a hand-edited string cannot plant a gold ledger.
    --    The other client's Cooldown Manager spell store never imports: the
    --    recipient's stands, as for a string that carries none.
    local otherClient = EllesmereUI.PayloadFromOtherClient(payload)
    local hidTutorials = EllesmereUIDB.hideTutorials
    -- A backup made on the other client (a copied WTF folder) says nothing
    -- about this client's own settings.
    if ownBackup and not otherClient then ClearSettingsBackupLacks(data) end
    -- A standalone build: its own module names first, which the migrations look for.
    if RekeyOverrides then
        for _, prof in pairs(type(data.profiles) == "table" and data.profiles or {}) do
            if type(prof) == "table" then
                prof.addons = CanonToLocal(prof.addons)
                RekeyOverrides(prof)
            end
        end
    end
    -- From another client or an older version: its data in the current format first.
    EllesmereUI.MigrateImportedAccount(data, ownBackup)
    local own = {}
    for k in pairs(FULL_IMPORT_MERGE) do own[k] = EllesmereUIDB[k] end
    for k, v in pairs(data) do
        if k ~= "profiles" and k ~= "profileOrder" and k ~= "activeProfile"
           and not FULL_EXPORT_EXCLUDED[k]
           and k ~= "_tbbLinkOwner" and not (otherClient and k == "spellAssignments") then
            EllesmereUIDB[k] = DeepCopy(v)
        end
    end
    -- Tutorial Popups went from hidden to shown: Quality of Life hands the game's
    -- two settings back only in the session that wrote them, so it happens here.
    if hidTutorials and not EllesmereUIDB.hideTutorials then
        EllesmereUI.PutBackCVar("showTutorials", "EllesmereUIQoL")
        EllesmereUI.PutBackCVar("hideHelptips", "EllesmereUIQoL")
    end
    EllesmereUI.SyncScriptErrors()
    -- Every carried profile, the active one first: an export string carries
    -- one, an all-profiles backup (Automatic Backups) several.
    local carried = OrderedProfileNames(data.profiles, data.profileOrder, activeName)
    if carried[1] ~= activeName then table.insert(carried, 1, activeName) end
    for k, merge in pairs(FULL_IMPORT_MERGE) do
        local str = EllesmereUIDB[k]
        if str == own[k] then str = nil end  -- not carried, or refused above
        local v = own[k]
        for _, n in ipairs(carried) do v = merge(v, str, n) end
        EllesmereUIDB[k] = v
    end
    -- The Tracking Bars' link owner names the profile and spec whose links are
    -- live. The live ones are the string's now, so the recipient's own mark goes;
    -- the string's is taken only for a profile it carries. With none, the next
    -- bar build swaps the active spec's own links in and banks the live ones into
    -- no profile's spell store.
    local linkOwner = not otherClient and data._tbbLinkOwner
    if type(linkOwner) == "table" and type(data.profiles) == "table"
       and data.profiles[linkOwner.profile] then
        EllesmereUIDB._tbbLinkOwner = DeepCopy(linkOwner)
    else
        EllesmereUIDB._tbbLinkOwner = nil
    end
    -- An imported account is set up: the first run is done, as after a profile
    -- import (a pending setup wizard never opens over it).
    EllesmereUIDB.firstInstallPopupShown = true
    EllesmereUIDB.setupWizardPending = nil
    EllesmereUI._firstInstallPending = nil
    if EllesmereUI._SetupWizard then EllesmereUI._SetupWizard.Settle() end
    -- Bags: the string's assignments come with its per-character switches; the
    -- recipient's per-character gear (never in a string or backup) stays only
    -- for the categories switched now
    if data.bagItemAssignments ~= nil and data.bagCategoriesPerCharacter == nil then EllesmereUIDB.bagCategoriesPerCharacter = nil end
    if data.bagItemAssignments ~= nil or data.bagCategoriesPerCharacter ~= nil then
        local set = EllesmereUIDB.bagCategoriesPerCharacter
        for key, own in pairs(EllesmereUI.CharFieldMap("bagItemAssign")) do
            for itemID, cat in pairs(own) do
                if not (type(set) == "table" and set[cat]) then own[itemID] = nil end
            end
            if next(own) == nil then EllesmereUI.ForgetCharField(key, "bagItemAssign") end
        end
    end
    -- Match extras ride with their links: a string that carries links but no
    -- extras installs none, never the recipient's leftovers on its links.
    if data.unlockWidthMatch ~= nil and data.unlockWidthMatchExtra == nil then
        EllesmereUIDB.unlockWidthMatchExtra = nil
    end
    if data.unlockHeightMatch ~= nil and data.unlockHeightMatchExtra == nil then
        EllesmereUIDB.unlockHeightMatchExtra = nil
    end
    -- WoW Forever: the imported account carries its own look, so an import
    -- also settles the first-install style picker (a carried stamp included).
    if EllesmereUI.IS_FOREVER then EllesmereUIDB.styleChoicePending = nil end

    -- 2) The carried profile. The recipient's OTHER profiles survive; a
    --    same-named profile is replaced (that is the import).
    if type(EllesmereUIDB.profiles) ~= "table" then EllesmereUIDB.profiles = {} end
    if type(data.profiles) == "table" then
        for name, pdata in pairs(data.profiles) do
            local copy = DeepCopy(pdata)
            -- Legacy per-profile homes of the excluded blobs (see the export
            -- side): refused on the way in too.
            StripPrivateAddonData(copy.addons)
            if not ownBackup then
                StripAddonKeys(copy.addons, SHARE_STRIPPED_ADDON_KEYS)
                KeepOwnSplits(copy.addons)
            end
            -- Without bag filings of its own the string leaves the recipient's.
            if data.bagItemAssignments == nil then OwnBagCategoryKeys(copy.addons) end
            -- Action bar spells: the profile's own by the profile import's
            -- rules, and the mark the Action Bars popup reads at the next login.
            copy.abSpells = ImportedABSpells(copy, payload)
            copy._abSpellsImported = copy.abSpells and time() or nil
            if type(copy._ovRebank) ~= "table" then copy._ovRebank = nil end
            -- WoW Forever: the one-time buff clear, before the profile is
            -- installed (EllesmereUI_Migration.lua).
            if EllesmereUI.FvBW then EllesmereUI.FvBW.ProcessProfile(copy, "import") end
            EllesmereUIDB.profiles[name] = copy
            -- Out of every sync group, as after a profile import: the logout
            -- sync would push it onto the recipient's other profiles.
            for _, targets in pairs(EllesmereUIDB.syncedModules or {}) do
                if type(targets) == "table" then targets[name] = nil end
            end
        end
    end
    if type(EllesmereUIDB.profiles[activeName]) ~= "table" then
        EllesmereUIDB.profiles[activeName] = {}
    end

    -- 3) Order list: keep the recipient's and append, never replace -- a
    --    wholesale copy would drop their own profiles out of the picker.
    local order = EllesmereUIDB.profileOrder
    if type(order) ~= "table" then order = {}; EllesmereUIDB.profileOrder = order end
    local listed = {}
    for _, n in ipairs(order) do listed[n] = true end
    for _, n in ipairs(carried) do
        if not listed[n] then listed[n] = true; order[#order + 1] = n end
    end
    NoteProfileChange(GetProfilesDB(), activeName)
    EllesmereUIDB.activeProfile = activeName
    -- The carried colors show, as after a profile import. Every palette all
    -- profiles share comes from the carried profile it came from in the string,
    -- else from the active one, whose copy then holds the colors on screen.
    do
        local from = type(data.profiles) == "table" and data.profiles or {}
        local own = type(data.colorsSectionPullFrom) == "table" and data.colorsSectionPullFrom or {}
        local first = type(data.profileOrder) == "table" and data.profileOrder[1]
        local function Carried(n)
            return n and from[n] and from[n].customColors and n or nil
        end
        for _, s in ipairs(EllesmereUI.COLOR_SECTIONS) do
            local src = Carried(own[s]) or Carried(data.colorsPullFrom) or Carried(first) or Carried(activeName)
            if src and EllesmereUI.ColorSectionApplyAll(s) then
                EllesmereUI.SetColorSectionPullFrom(s, src)
            end
        end
    end

    -- 4) Re-point the live db objects at the imported profile's tables before
    --    reloading. Lite's PLAYER_LOGOUT write-back copies every db.profile
    --    into profiles[activeProfile].addons[folder]; still pointing at the
    --    OLD tables it would overwrite the freshly imported blobs with the
    --    recipient's current values on the way out. Pointer swap ONLY -- no
    --    defaults merge, no sync handoff, no module refresh: the reload
    --    rebuilds all of that from the imported store.
    local registry = EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry
    if registry then
        local pdata = EllesmereUIDB.profiles[activeName]
        if type(pdata.addons) ~= "table" then pdata.addons = {} end
        for _, dbo in ipairs(registry) do
            if dbo.folder then
                if type(pdata.addons[dbo.folder]) ~= "table" then
                    pdata.addons[dbo.folder] = {}
                end
                dbo.profile = pdata.addons[dbo.folder]
                dbo._profileName = activeName
            end
        end
    end
    -- Spec and Conditional Overrides: the live tables just installed hold the
    -- values of the spec the string was made on.
    if EllesmereUI.SpecOverrides_ApplyImported then EllesmereUI.SpecOverrides_ApplyImported() end
    return true
end

-------------------------------------------------------------------------------
--  AUTOMATIC BACKUPS (Profiles page > Backups)
--  Export strings of what a reset, import, delete or sync join replaces,
--  plus version, daily and manual account backups, newest first in
--  EllesmereUIDB.profileBackups. All unpinned rows share one list of
--  Backups to Keep; pinned rows never rotate. Only manual backups run while
--  Enable Automatic Backups is off. A failure never stops the action.
-------------------------------------------------------------------------------
do
    local MAX_BACKUPS = 8   -- Backups to Keep slider max and default
    local MAX_ALL     = 4   -- its max while Include All Profiles is on
    local MAX_PINNED  = 5
    -- The option rows and page texts name them
    EllesmereUI.PROFILE_BACKUPS_MAX        = MAX_BACKUPS
    EllesmereUI.PROFILE_BACKUPS_MAX_ALL    = MAX_ALL
    EllesmereUI.PROFILE_BACKUPS_MAX_PINNED = MAX_PINNED
    local MAX_LEN = 1000000
    local CDM_FOLDER = "EllesmereUICooldownManager"

    function EllesmereUI.ProfileBackup_Enabled()
        return type(EllesmereUIDB) == "table" and EllesmereUIDB.profileBackupsEnabled == true
    end

    -- Include All Profiles counts with or without Enable Automatic Backups, so
    -- Back up now holds every profile with it too.
    local function AllProfilesOn()
        return type(EllesmereUIDB) == "table" and EllesmereUIDB.profileBackupsAllProfiles == true
    end

    -- Backups to Keep as it applies now: a saved value above the cap of
    -- Include All Profiles reads as the cap and stays saved as it is.
    function EllesmereUI.ProfileBackup_Keep()
        local db = type(EllesmereUIDB) == "table" and EllesmereUIDB or {}
        local v = tonumber(db.profileBackupsKeep) or MAX_BACKUPS
        v = math.max(1, math.min(MAX_BACKUPS, math.floor(v)))
        if AllProfilesOn() then v = math.min(v, MAX_ALL) end
        return v
    end
    -- Account keys that change by themselves at login, logout or a rebuild:
    -- left out of the change check of the daily and version backups.
    local VOLATILE = {
        lastLoginVersion = true, patchDotPending = true, lastNonSpecProfile = true,
        cdmEditModeSavePending = true, _tbbLinkOwner = true, bagsVisible = true,
        lootToastMoneyRef = true, partyMode = true, dismissedConflicts = true,
    }

    local function List()
        if type(EllesmereUIDB.profileBackups) ~= "table" then EllesmereUIDB.profileBackups = {} end
        return EllesmereUIDB.profileBackups
    end

    -- Drops the oldest unpinned rows past Backups to Keep. dry: changes
    -- nothing and returns the oldest row it would drop. limit: drops at most
    -- that many, oldest first (an unpin drops only the row its confirmation
    -- names; a lowered Backups to Keep trims the rest at the next backup).
    local function Trim(list, dry, limit)
        local keep = EllesmereUI.ProfileBackup_Keep()
        local count, drop = 0, nil
        for i = 1, #list do
            if not list[i].pinned then
                count = count + 1
                if count > keep then
                    drop = drop or {}
                    drop[#drop + 1] = i
                end
            end
        end
        if dry then return drop and list[drop[#drop]] end
        if drop then
            -- The oldest sit at the end of the list.
            local n = 0
            for j = #drop, 1, -1 do
                if limit and n >= limit then break end
                table.remove(list, drop[j])
                n = n + 1
            end
        end
    end

    local function Insert(entry)
        local list = List()
        -- A module reset replaces the older backup of that profile and module;
        -- a sync join drops that module's older parts of the same profiles.
        local newer = {}
        for _, p in ipairs(entry.parts or {}) do newer[p.profile] = true end
        for i = #list, 1, -1 do
            local e = list[i]
            if not e.pinned and e.reason == entry.reason and e.arg == entry.arg then
                if entry.reason == "reset" and e.profile == entry.profile then
                    table.remove(list, i)
                elseif entry.reason == "sync" and type(e.parts) == "table" then
                    for j = #e.parts, 1, -1 do
                        if newer[e.parts[j].profile] then table.remove(e.parts, j) end
                    end
                    if #e.parts == 0 then
                        table.remove(list, i)
                    else
                        e.profile, e.str = e.parts[1].profile, e.parts[1].str
                    end
                end
            end
        end
        table.insert(list, 1, entry)
        Trim(list)
    end

    -- Change check: the data in key order (pairs order differs between
    -- loads, so the string itself cannot be compared), hashed. An empty
    -- table reads like a missing one, so a container a module creates empty
    -- at load is no change.
    local function KeyLess(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta < tb end
        if ta == "number" or ta == "string" then return a < b end
        return tostring(a) < tostring(b)
    end
    local function Canon(v, buf, skip)
        if type(v) ~= "table" then
            buf[#buf + 1] = type(v)
            buf[#buf + 1] = tostring(v)
            return true
        end
        local keys = {}
        for k in pairs(v) do
            if not (skip and skip[k]) then keys[#keys + 1] = k end
        end
        table.sort(keys, KeyLess)
        local start = #buf
        buf[start + 1] = "{"
        local any = false
        for _, k in ipairs(keys) do
            local mark = #buf
            buf[mark + 1] = type(k)
            buf[mark + 2] = tostring(k)
            if Canon(v[k], buf) then
                any = true
            else
                for i = #buf, mark + 1, -1 do buf[i] = nil end
            end
        end
        if not any then
            for i = #buf, start + 1, -1 do buf[i] = nil end
            return false
        end
        buf[#buf + 1] = "}"
        return true
    end
    local function Fingerprint(data)
        local buf = {}
        Canon(data, buf, VOLATILE)
        local s = table.concat(buf, "\31")
        local h1, h2 = 5381, 0
        for i = 1, #s do
            local c = s:byte(i)
            h1 = (h1 * 33 + c) % 4294967296
            h2 = (h2 * 65599 + c) % 4294967291
        end
        return ("%.0f-%.0f-%d"):format(h1, h2, #s)
    end

    -- all: a version, daily, manual or Reset ALL backup, which holds every
    -- profile once the player turned that on (off: the active one only).
    local function AllProfiles(all)
        return all and AllProfilesOn()
    end
    local function AccountPayload(raw, all)
        return BuildFullAccountPayload({ raw = raw, allProfiles = AllProfiles(all) })
    end

    -- With all profiles the player chose the size: no limit then. Every
    -- account backup and size probe passes here; the last one is kept for
    -- this session (not saved), so a page can show it without measuring.
    local lastLen, lastOver, lastAll
    -- noLimit: an account backup while Include All Profiles is on (one that
    -- holds the active profile only, before a restore, import or reset).
    local function TooLarge(str, all, noLimit)
        local allNow = AllProfiles(all)
        local over = not (allNow or noLimit) and #str > MAX_LEN
        if all then
            local changed = over ~= (lastOver or false)
            lastLen, lastOver, lastAll = #str, over, allNow
            -- Global Settings > General shows it as "(paused)": rebuild it.
            if changed then EllesmereUI:InvalidateModulePageCache(EllesmereUI.GLOBAL_KEY) end
        end
        return over
    end

    -- The last measured size of an account backup this session and whether
    -- it was over the limit; nil when none was measured, or measured with all
    -- profiles, or Include All Profiles is on now. Costs nothing.
    function EllesmereUI.ProfileBackup_LastSize()
        if not lastLen or lastAll or AllProfilesOn() then return end
        return lastLen, lastOver
    end

    local function BankLiveOverrides()
        -- Bank live override edits first, so the string holds the base values
        -- with the overrides in their stores (as ImportProfile does).
        if EllesmereUI.SpecOverrides_CloseEditSessions then EllesmereUI.SpecOverrides_CloseEditSessions() end
        if EllesmereUI.SpecOverrides_HarvestCurrent then EllesmereUI.SpecOverrides_HarvestCurrent() end
    end

    -- ExportProfile for a backup: the active profile's live look rides the
    -- string without being written into the stored profile. nil on an error.
    local function BackupExport(...)
        exportFreshCopyOnly = true
        local ok, str = pcall(EllesmereUI.ExportProfile, ...)
        exportFreshCopyOnly = false
        if ok then return str end
    end

    local function ModuleString(name, folder)
        -- That module only: its layout, no overrides (a reset or sync leaves
        -- them), no global look, no account skins.
        return BackupExport(name, { [folder] = true }, true, folder == CDM_FOLDER, nil, false, false, false)
    end

    local function Take(reason, arg, kind, profileName)
        -- Enable Automatic Backups gates every automatic backup; Back up now always runs.
        if reason ~= "manual" and not EllesmereUI.ProfileBackup_Enabled() then return end
        local db = GetProfilesDB()
        local name = profileName or db.activeProfile or "Default"
        if not db.profiles[name] then return end
        BankLiveOverrides()
        local str, n
        if kind == "account" then
            local payload = AccountPayload(false, reason == "manual" or reason == "resetAll")
            str = EncodeFullAccountPayload(payload)
            -- Reset Appearance clears the custom colors of every profile: all of
            -- them, or the active one alone where all are too large.
            if reason == "reset" and arg == EllesmereUI.APPEARANCE_KEY then
                local every = BuildFullAccountPayload({ allProfiles = true })
                local s = EncodeFullAccountPayload(every)
                if type(s) == "string" and (AllProfilesOn() or #s <= MAX_LEN) then payload, str = every, s end
            end
            n = #payload.data.profileOrder
        elseif reason == "reset" then
            local addons = db.profiles[name].addons
            if not (arg and type(addons) == "table" and addons[arg] ~= nil) then return end
            str = ModuleString(name, arg)
        else
            str = BackupExport(name)
        end
        if type(str) ~= "string" then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup failed. Your change goes ahead."))
            return
        end
        if TooLarge(str, kind == "account" and (reason == "manual" or reason == "resetAll"),
                kind == "account" and AllProfilesOn()) then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup skipped: the profile is too large."))
            return
        end
        -- A manual backup is pinned (the page asks first when 5 are).
        local pinned = reason == "manual" and EllesmereUI.ProfileBackup_PinnedCount() < MAX_PINNED or nil
        Insert({ t = time(), kind = kind, reason = reason, arg = arg, profile = name,
            ver = EllesmereUI.VERSION, str = str, pinned = pinned, n = n })
        return true
    end

    function EllesmereUI.ProfileBackup_Take(reason, arg, kind, profileName)
        if type(EllesmereUIDB) ~= "table" then return end
        local ok, res = pcall(Take, reason, arg, kind or "profile", profileName)
        if not ok then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup failed. Your change goes ahead."))
        end
        return ok and res or nil
    end

    -- Size of what Back up now would save, and whether it would be skipped
    -- (over 1 MB while Include All Profiles is off). nil on an error. Builds
    -- the whole string: call it when the page opens, never per frame.
    function EllesmereUI.ProfileBackup_ProbeSize()
        if type(EllesmereUIDB) ~= "table" then return end
        -- All profiles: no limit, so no need to build the (large) string.
        if AllProfiles(true) then return end
        local ok, len, tooLarge = pcall(function()
            -- As saved (raw): no override harvest just because a page opened.
            local str = EncodeFullAccountPayload(AccountPayload(true, true))
            return #str, TooLarge(str, true)
        end)
        if ok then return len, tooLarge end
    end

    -- Sync join: one row per join with that module of every profile it
    -- overwrites (names: the targets that were no members, never the seed).
    local function TakeSync(folder, names)
        if not EllesmereUI.ProfileBackup_Enabled() then return end
        BankLiveOverrides()
        local db = GetProfilesDB()
        local parts, tooLarge = {}, false
        for _, n in ipairs(names) do
            local addons = db.profiles[n] and db.profiles[n].addons
            if type(addons) == "table" and addons[folder] ~= nil then
                local s = ModuleString(n, folder)
                if type(s) == "string" then
                    if #s <= MAX_LEN then
                        parts[#parts + 1] = { profile = n, str = s }
                    else
                        tooLarge = true
                    end
                end
            end
        end
        -- One line for the join, however many of its profiles were skipped.
        if tooLarge then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup skipped: the profile is too large."))
        end
        if #parts == 0 then return end
        Insert({ t = time(), kind = "profile", reason = "sync", arg = folder, profile = parts[1].profile,
            ver = EllesmereUI.VERSION, str = parts[1].str, parts = parts })
    end

    function EllesmereUI.ProfileBackup_TakeSync(folder, names)
        if type(EllesmereUIDB) ~= "table" or type(folder) ~= "string" or type(names) ~= "table" then return end
        if not pcall(TakeSync, folder, names) then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup failed. Your change goes ahead."))
        end
    end

    -- The change check and the encode of a load-time backup: both grow with
    -- the data, so they run on the next frame, in a call of their own, outside
    -- the saved variables' load.
    local function FinishLoadTimeBackup(payload, reason, ver)
        local fp = Fingerprint(payload.data)
        for _, e in ipairs(List()) do
            if e.fp then
                if e.fp == fp then return end
                break
            end
        end
        local str = EncodeFullAccountPayload(payload)
        if TooLarge(str, true) then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup skipped: the profile is too large."))
            return
        end
        Insert({ t = time(), kind = "account", reason = reason, profile = payload.profileName, ver = ver,
            str = str, fp = fp, raw = true, n = #payload.data.profileOrder })
    end

    -- Version and daily backups: the account exactly as saved, copied while
    -- the saved variables load (before migrations, before any module merges
    -- defaults, before an override harvest could bank another character's
    -- live values). At most one row per load; none when nothing changed
    -- since the newest of them.
    local function LoadTimeBackup()
        local sv = EllesmereUIDB
        if type(sv) ~= "table" then return end
        if EllesmereUI.Lite.StoreFromBeforeLoad() then return end
        if type(sv.profiles) ~= "table" or not next(sv.profiles) then return end
        -- Off: the first load after an update costs nothing.
        if sv.profileBackupsEnabled ~= true then return end
        local last = sv.lastLoginVersion
        local isVersion = type(last) == "string" and last ~= EllesmereUI.VERSION
        local isDaily = false
        if sv.profileBackupsDaily then
            -- A date compare at load, no timer.
            local today = date("%Y-%m-%d")
            isDaily = sv.profileBackupsDailyDay ~= today
            sv.profileBackupsDailyDay = today
        end
        if not (isVersion or isDaily) then return end
        -- The copy is taken now (a deep copy: later migrations do not reach it).
        local payload = AccountPayload(true, true)
        -- A version backup holds the old version's data, so it carries that
        -- version (the page restores only its profiles then).
        local reason, ver = isVersion and "version" or "daily", isVersion and last or EllesmereUI.VERSION
        C_Timer.After(0, function()
            if not pcall(FinishLoadTimeBackup, payload, reason, ver) then
                EllesmereUI.PrintError(EllesmereUI.L("Automatic backup at login failed."))
            end
        end)
    end
    EllesmereUI.Lite.OnSavedVariablesLoaded(function()
        if not pcall(LoadTimeBackup) then
            EllesmereUI.PrintError(EllesmereUI.L("Automatic backup at login failed."))
        end
    end)

    function EllesmereUI.ProfileBackup_List()
        if type(EllesmereUIDB) ~= "table" then return {} end
        return List()
    end

    function EllesmereUI.ProfileBackup_Delete(index)
        local list = EllesmereUI.ProfileBackup_List()
        if list[index] then table.remove(list, index) end
    end

    function EllesmereUI.ProfileBackup_PinnedCount()
        local n = 0
        for _, e in ipairs(EllesmereUI.ProfileBackup_List()) do
            if e.pinned then n = n + 1 end
        end
        return n
    end

    -- The row that unpinning index would push out of its full pool, or nil.
    function EllesmereUI.ProfileBackup_UnpinDrops(index)
        local list = EllesmereUI.ProfileBackup_List()
        local e = list[index]
        if not (e and e.pinned) then return nil end
        e.pinned = nil
        local drop = Trim(list, true)
        e.pinned = true
        return drop
    end

    -- false when pinning would pass the limit (the page asks first).
    function EllesmereUI.ProfileBackup_SetPinned(index, on)
        local list = EllesmereUI.ProfileBackup_List()
        local e = list[index]
        if not e then return false end
        if on then
            if e.pinned then return true end
            if EllesmereUI.ProfileBackup_PinnedCount() >= MAX_PINNED then return false end
            e.pinned = true
        else
            e.pinned = nil
            Trim(list, false, 1)
        end
        return true
    end

    -- A decoded account backup, retargeted before ImportFullAccountData:
    -- every profile in names (old -> new name) and every root store keyed by
    -- or pointing at it follow (the RenameProfile list), so the restore adds
    -- profiles instead of replacing those of the same name. A string renames
    -- the active profile only.
    function EllesmereUI.ProfileBackup_RenameAccountPayload(payload, names)
        local data = type(payload) == "table" and payload.data
        if type(data) ~= "table" then return end
        local active = data.activeProfile or payload.profileName or "Default"
        if type(names) == "string" then names = { [active] = names } end
        if type(names) ~= "table" then return end
        local function Rename(n) return (n ~= nil and names[n]) or n end
        local function Rekey(t)
            if type(t) ~= "table" then return end
            local moved = {}
            for old, new in pairs(names) do
                if old ~= new and t[old] ~= nil then
                    moved[new] = t[old]
                    t[old] = nil
                end
            end
            for k, v in pairs(moved) do t[k] = v end
        end
        Rekey(data.profiles)
        if type(data.spellAssignments) == "table" then Rekey(data.spellAssignments.profiles) end
        Rekey(data.profileKeybinds)
        for _, k in ipairs({ "specProfiles", "colorsSectionPullFrom" }) do
            local t = data[k]
            if type(t) == "table" then
                for key, n in pairs(t) do t[key] = Rename(n) end
            end
        end
        data.colorsPullFrom = Rename(data.colorsPullFrom)
        data.lastNonSpecProfile = Rename(data.lastNonSpecProfile)
        if type(data._tbbLinkOwner) == "table" then
            data._tbbLinkOwner.profile = Rename(data._tbbLinkOwner.profile)
        end
        data.activeProfile = Rename(active)
        payload.profileName = data.activeProfile
        if type(data.profileOrder) == "table" then
            for i, n in ipairs(data.profileOrder) do data.profileOrder[i] = Rename(n) end
        else
            data.profileOrder = { data.activeProfile }
        end
    end

    -- "Profile only": one profile of a decoded account backup as a profile
    -- payload for the import page. The strips are ExportProfile's; no UI
    -- scale, no Window Skins, no spec assignment. A raw backup (daily,
    -- version) holds the active profile's fonts and unlock layout live on
    -- the account root, so those come from there -- the baseline links
    -- while a spec/cond unlock layer was live, as SnapshotUnlockLayout does.
    local UNLOCK_LINKS = {
        anchors          = "unlockAnchors",
        widthMatch       = "unlockWidthMatch",
        heightMatch      = "unlockHeightMatch",
        widthMatchExtra  = "unlockWidthMatchExtra",
        heightMatchExtra = "unlockHeightMatchExtra",
    }
    function EllesmereUI.ProfileBackup_ProfilePayload(payload, name, raw)
        local data = type(payload) == "table" and payload.data
        local src = type(data) == "table" and type(data.profiles) == "table" and data.profiles[name]
        if type(src) ~= "table" then return nil end
        local out = DeepCopy(src)
        if raw and name == (data.activeProfile or payload.profileName) then
            if type(data.fonts) == "table" then out.fonts = DeepCopy(data.fonts) end
            local s = src.specUnlockOverrides
            local base = type(s) == "table" and s.active and type(s.baselineLayout) == "table"
                and s.baselineLayout or nil
            local ul = { phantomBounds = DeepCopy(data.phantomBounds or {}) }
            for field, root in pairs(UNLOCK_LINKS) do
                local live = type(data[root]) == "table" and data[root] or {}
                ul[field] = DeepCopy(base and (base[field] or {}) or live)
                if base then
                    -- TBB child-role entries never ride a layer: from the root.
                    for k, v in pairs(live) do
                        if type(k) == "string" and k:find("^TBB_%d+$") then ul[field][k] = DeepCopy(v) end
                    end
                end
            end
            out.unlockLayout = ul
        end
        StripProfileExportCopy(out, src, nil, true)
        out.uiScale = nil
        out.assignedSpecs = nil
        local sa = data.spellAssignments
        local bucket = type(sa) == "table" and type(sa.profiles) == "table" and sa.profiles[name]
        if type(bucket) == "table" and type(bucket.specProfiles) == "table" then
            out.cdmSpells = CDMSpellsSnapshot(bucket.specProfiles)
        end
        out.unlockLayout, out.unlockLayoutMeta = EllesmereUI.BuildExportUnlockLayout(out.unlockLayout, true, nil)
        StripPrivateAddonData(out.addons)
        FillAccountFallbacks(out.addons, data)
        out.addons = AddonsToCanon(out.addons)
        if RekeyOverrides then RekeyOverrides(out, true) end
        local p = { version = EllesmereUI.LayoutExportVersion(out), type = "full", data = out, bagFiled = BagFiled(data) }
        EllesmereUI.StampPayloadClient(p)
        return p
    end
end

-------------------------------------------------------------------------------
--  CDM spec profile helpers for export/import spec picker
-------------------------------------------------------------------------------

--- Get info about which specs have data in the CDM specProfiles table.
--- Returns: { { key="250", name="Blood", icon=..., hasData=true }, ... }
--- Includes ALL specs for the player's class, with hasData indicating
--- whether specProfiles contains data for that spec.
function EllesmereUI.GetCDMSpecInfo()
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    local specProfiles = sa and sa.specProfiles or {}
    local result = {}
    local numSpecs = GetNumSpecializations and GetNumSpecializations() or 0
    for i = 1, numSpecs do
        local specID, sName, _, sIcon = C_SpecializationInfo.GetSpecializationInfo(i)
        if specID then
            local key = tostring(specID)
            result[#result + 1] = {
                key     = key,
                name    = sName or ("Spec " .. key),
                icon    = sIcon,
                hasData = specProfiles[key] ~= nil,
            }
        end
    end
    return result
end

-------------------------------------------------------------------------------
--  CDM Spec Picker Popup
--  Thin wrapper around ShowSpecAssignPopup for CDM export/import.
--
--  opts = {
--      title    = string,
--      subtitle = string,
--      confirmText = string (button label),
--      specs    = { { key, name, icon, hasData, checked }, ... },
--      onConfirm = function(selectedSpecs)  -- { ["250"]=true, ... }
--      onCancel  = function() (optional)
--      profileBound = true: the answer writes into the live profile, so the
--                     picker closes when another one comes in
--  }
--  specs[i].hasData = false grays out the row and shows disabled tooltip.
--  specs[i].checked = initial checked state (only for hasData=true rows).
--  WoW Forever only (ignored on retail, see ForeverCDMSelection):
--      foreverAllKeys   = true: a ticked class = every key the store holds for it
--      foreverActiveKey = string: the key the player's class runs on
-------------------------------------------------------------------------------

--- WoW Forever: CDM spec-picker selection (numeric IDs from the class grid)
--- -> store keys, written into out. opts.foreverAllKeys: a ticked class =
--- every key the active store holds for it. Otherwise a class that stays
--- ticked keeps the keys the picker was opened with, and a newly ticked class
--- = its resolved key (the player's class: opts.foreverActiveKey). Specs of
--- classes Forever lacks pass through.
function EllesmereUI.ForeverCDMSelection(assignments, opts, out)
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    local b = sa and sa.profiles and sa.profiles[EllesmereUIDB.activeProfile or "Default"]
    local sp = (b and b.specProfiles) or {}
    local player = select(2, UnitClass("player"))
    local opened = {}
    local function Opened(key)
        local t = EllesmereUI.SpecClassOf(tonumber(key))
        if t and EllesmereUI.ForeverClassSpecIDs(t) then
            opened[t] = opened[t] or {}
            opened[t][#opened[t] + 1] = key
        end
    end
    for _, s in ipairs(opts.specs or {}) do
        if s.checked then Opened(s.key) end
    end
    for k, v in pairs(opts.lockedSpecs or {}) do
        if v then Opened(k) end
    end
    local done = {}
    for id in pairs(assignments) do
        local token = EllesmereUI.SpecClassOf(id)
        local ids = EllesmereUI.ForeverClassSpecIDs(token)
        if not ids then
            out[tostring(id)] = true
        elseif not done[token] then
            done[token] = true
            local any = false
            if opts.foreverAllKeys then
                for i = 1, #ids do
                    local k = tostring(ids[i])
                    if sp[k] ~= nil then out[k] = true; any = true end
                end
                local lk = tostring(EllesmereUI.FOREVER_CLASS_SPEC[token])
                if sp[lk] ~= nil then out[lk] = true; any = true end
            elseif opened[token] then
                for _, k in ipairs(opened[token]) do out[k] = true end
                any = true
            end
            if not any then
                local k = (token == player) and opts.foreverActiveKey
                    or tostring(EllesmereUI.ForeverClassSpec(token, EllesmereUI.SpecHasStringEntry, sp, true))
                out[k] = true
            end
        end
    end
end

do
    -- Dummy db/dbKey/presetKey for the assignments table
    local dummyDB = { _cdmPick = { _cdm = {} } }

    function EllesmereUI:ShowCDMSpecPickerPopup(opts)
        local specs = opts.specs or {}

        -- Reset assignments
        dummyDB._cdmPick._cdm = {}

        -- Pre-check specs that have data; all specs remain selectable
        local preCheckedSpecs = {}
        for _, sp in ipairs(specs) do
            local numID = tonumber(sp.key)
            if numID and sp.checked then
                preCheckedSpecs[numID] = true
            end
        end

        -- Optional: specs that are forced ON and cannot be toggled (numeric IDs).
        -- opts.lockedSpecs is a set keyed by string specKey; value may be a
        -- tooltip string (or true). opts.disabledSpecs likewise grays specs out.
        local lockedOnSpecs, disabledSpecs = {}, {}
        if opts.lockedSpecs then
            for k, v in pairs(opts.lockedSpecs) do
                local numID = tonumber(k)
                if numID and v then lockedOnSpecs[numID] = v end
            end
        end
        if opts.disabledSpecs then
            for k, v in pairs(opts.disabledSpecs) do
                local numID = tonumber(k)
                if numID and v then disabledSpecs[numID] = v end
            end
        end
        -- WoW Forever: the grid has one row per class, so a key saved under a
        -- class's Forever spec ID ticks, locks or disables that class's row.
        if EllesmereUI.IS_FOREVER then
            preCheckedSpecs = EllesmereUI.ForeverExpandSpecSet(preCheckedSpecs)
            lockedOnSpecs   = EllesmereUI.ForeverExpandSpecSet(lockedOnSpecs)
            disabledSpecs   = EllesmereUI.ForeverExpandSpecSet(disabledSpecs)
        end

        EllesmereUI:ShowSpecAssignPopup({
            db              = dummyDB,
            dbKey           = "_cdmPick",
            presetKey       = "_cdm",
            title           = opts.title,
            subtitle        = opts.subtitle,
            subtitleColor   = opts.subtitleColor,
            subtitleAtBottom = opts.subtitleAtBottom,
            buttonText      = opts.confirmText or "Confirm",
            disabledSpecs   = disabledSpecs,
            lockedOnSpecs   = lockedOnSpecs,
            preCheckedSpecs = preCheckedSpecs,
            onConfirm       = opts.onConfirm and function(assignments)
                -- Convert numeric specID assignments back to string keys
                local selected = {}
                for specID in pairs(assignments) do
                    selected[tostring(specID)] = true
                end
                -- WoW Forever: class rows -> the store keys each class uses.
                if EllesmereUI.IS_FOREVER then
                    wipe(selected)
                    EllesmereUI.ForeverCDMSelection(assignments, opts, selected)
                end
                opts.onConfirm(selected)
            end,
            onCancel        = opts.onCancel,
            profileBound    = opts.profileBound,
        })
    end
end

function EllesmereUI.ExportCurrentProfile(includeLayout, includeCDM, cdmSpecs)
    if includeLayout == nil then includeLayout = true end  -- default ON
    -- Same nil-default as ExportProfile: bare (headless/API) calls get the
    -- complete profile including CDM spell layouts for every spec; the
    -- options export flow always passes the user's explicit choice.
    if includeCDM == nil then includeCDM = true end
    local profileData = EllesmereUI.SnapshotAllAddons()
    -- Legacy account-wide spell store never travels (the per-profile snapshot below
    -- carries CDM content instead).
    profileData.spellAssignments = nil
    -- CDM spell allocation travels WITH the profile (see SnapshotProfileCDMSpells).
    local activeName = (EllesmereUIDB and EllesmereUIDB.activeProfile) or "Default"
    if includeCDM then
        profileData.cdmSpells = SnapshotProfileCDMSpells(activeName, nil, cdmSpecs)
    end
    -- Spec->profile assignments ride along; applied on import only via "Auto
    -- Assign to Specs". nil when this profile is not assigned to any spec.
    profileData.assignedSpecs = CollectAssignedSpecs(activeName)
    -- HoverCast (click-cast) bindings are account-global, not per-profile; never export.
    profileData.clickCast = nil
    -- Action bar spells ride with the Action Bars data, as in ExportProfile.
    local activeProf = EllesmereUIDB and EllesmereUIDB.profiles and EllesmereUIDB.profiles[activeName]
    if profileData.addons and profileData.addons[AB_SPELLS_FOLDER]
       and activeProf and type(activeProf.abSpells) == "table" then
        profileData.abSpells = DeepCopy(activeProf.abSpells)
    end
    -- Per-character account data (gold ledger, upgrade-calc caches) likewise
    -- never rides a shared string -- see PRIVATE_ADDON_KEYS. SnapshotAllAddons
    -- deep-copies each module's live profile blob, so a profile still holding
    -- the legacy keys (any profile other than the one cleaned at login) would
    -- otherwise ship its character list through this path. A shared string,
    -- so the share-stripped settings stay out too (SHARE_STRIPPED_ADDON_KEYS).
    StripPrivateAddonData(profileData.addons)
    FillAccountFallbacks(profileData.addons, EllesmereUIDB)
    StripAddonKeys(profileData.addons, SHARE_STRIPPED_ADDON_KEYS)
    -- UI scale (account-wide) rides with the full profile (see ExportProfile).
    profileData.uiScale = (EllesmereUIDB and type(EllesmereUIDB.ppUIScale) == "number")
        and EllesmereUIDB.ppUIScale or nil
    -- Layout: honor the "Include layout" toggle, and even on a full export drop the
    -- no-checkbox-module (Dragon Riding) + stale (deleted-bar) edges and those of a
    -- module that is off (see ExportProfile). Attach the canonical keyToFolder meta.
    local fLayout, layoutMeta = EllesmereUI.BuildExportUnlockLayout(
        profileData.unlockLayout, includeLayout, LoadedLayoutFolders())
    profileData.unlockLayout     = fLayout
    profileData.unlockLayoutMeta = layoutMeta
    -- Normalize local db.folder keys -> canonical (suite) keys (no-op in suite).
    profileData.addons = AddonsToCanon(profileData.addons)
    if RekeyOverrides then RekeyOverrides(profileData, true) end
    local payload = { version = EllesmereUI.LayoutExportVersion(profileData), type = "full", data = profileData,
        meta = EllesmereUI.ScreenStamp(true) }
    EllesmereUI.StampPayloadClient(payload)
    local serialized = Serializer.Serialize(payload)
    if not LibDeflate then return nil end
    local compressed = LibDeflate:CompressDeflate(serialized)
    local encoded = LibDeflate:EncodeForPrint(compressed)
    return EXPORT_PREFIX .. encoded
end

function EllesmereUI.DecodeImportString(importStr)
    if not importStr or #importStr < 5 then return nil, "Invalid string" end
    -- Detect old CDM bar layout strings (format removed in 5.1.2)
    if importStr:sub(1, 8) == "!EUICDM_" then
        return nil, "This is an old CDM Bar Layout string. This format is no longer supported. Use the standard profile import instead."
    end
    if importStr:sub(1, #EXPORT_PREFIX) ~= EXPORT_PREFIX then
        return nil, "Not a valid EllesmereUI string. Make sure you copied the entire string."
    end
    if not LibDeflate then return nil, "LibDeflate not available" end
    local encoded = importStr:sub(#EXPORT_PREFIX + 1)
    local decoded = LibDeflate:DecodeForPrint(encoded)
    if not decoded then return nil, "Failed to decode string" end
    local decompressed = LibDeflate:DecompressDeflate(decoded)
    if not decompressed then return nil, "Failed to decompress data" end
    local payload = Serializer.Deserialize(decompressed)
    if not payload or type(payload) ~= "table" then
        return nil, "Failed to deserialize data"
    end
    if not payload.version or payload.version < 3 then
        return nil, "This profile was created before the beta wipe and is no longer compatible. Please create a new export."
    end
    if payload.version > 4 then
        return nil, "This profile was created with a newer version of EllesmereUI. Please update your addon."
    end
    -- Drop account data an older exporter left in the string, before any
    -- consumer (preview UI, ImportProfile, Wago) can write it to a profile.
    -- Type-checked, not just truthy: a corrupt string can deserialize to a
    -- non-table data field, and indexing that would raise instead of letting
    -- the caller report its own decode failure.
    if type(payload.data) == "table" then StripPrivateAddonData(payload.data.addons) end
    return payload, nil
end

-------------------------------------------------------------------------------
--  Async import decode
--
--  DecodeImportString runs decode -> decompress -> deserialize in one
--  synchronous call; on very large strings that stalls the client for
--  seconds. DecodeImportStringAsync produces the identical payload but
--  spreads the work across frames on a small per-frame time budget:
--    - the printable decode runs in fixed-size slices (the codec is
--      block-based, so slicing on 4-char boundaries is lossless),
--    - decompression uses the client's native inflate when available
--      (LibDeflate fallback otherwise -- both read the same deflate stream),
--    - deserialization yields through the Serializer hook above.
--
--  onDone(payload, err) fires exactly once -- on a later frame, or
--  immediately for the cheap validation failures. onProgress(fraction) is
--  optional and approximate, for UI feedback. Returns a handle with
--  :Cancel() (drops the run; onDone never fires), or nil when onDone was
--  already called synchronously. Starting a new run cancels an active one.
-------------------------------------------------------------------------------
do
    local BUDGET_MS = 8       -- per-frame work slice
    local SLICE_LEN = 65536   -- printable-decode slice (multiple of 4)

    local driver    -- shared OnUpdate frame, hidden while idle
    local active    -- state table of the in-flight run, or nil

    local function StopRun(run)
        if active == run then
            active = nil
            Serializer.SetYieldHook(nil)
            if driver then driver:Hide() end
        end
    end

    function EllesmereUI.DecodeImportStringAsync(importStr, onDone, onProgress)
        -- Cheap validations first (same messages as DecodeImportString).
        if not importStr or #importStr < 5 then
            onDone(nil, "Invalid string")
            return nil
        end
        if importStr:sub(1, 8) == "!EUICDM_" then
            onDone(nil, "This is an old CDM Bar Layout string. This format is no longer supported. Use the standard profile import instead.")
            return nil
        end
        if importStr:sub(1, #EXPORT_PREFIX) ~= EXPORT_PREFIX then
            onDone(nil, "Not a valid EllesmereUI string. Make sure you copied the entire string.")
            return nil
        end
        if not LibDeflate then
            onDone(nil, "LibDeflate not available")
            return nil
        end

        if active then StopRun(active) end
        local run = {}
        active = run

        local sliceStart = 0
        local function Yield(frac)
            if onProgress and frac then onProgress(frac) end
            -- Only ever yield our own coroutine: the Serializer hook stays
            -- installed while this run is parked, and a synchronous
            -- Deserialize from elsewhere must never be yielded.
            if coroutine.running() ~= run.co then return end
            if debugprofilestop() - sliceStart > BUDGET_MS then
                coroutine.yield()
            end
        end

        run.co = coroutine.create(function()
            local encoded = importStr:sub(#EXPORT_PREFIX + 1)

            -- Printable decode in slices (block codec: 4 chars -> 3 bytes,
            -- so any 4-char boundary is a clean cut; the tail of the final
            -- slice is handled by the codec itself).
            local total = #encoded
            local pieces, pn = {}, 0
            local i = 1
            while i <= total do
                local j = i + SLICE_LEN - 1
                if j > total then j = total end
                local piece = LibDeflate:DecodeForPrint(encoded:sub(i, j))
                if not piece then return nil, "Failed to decode string" end
                pn = pn + 1
                pieces[pn] = piece
                i = j + 1
                Yield((i / total) * 0.4)
            end
            local decoded = table.concat(pieces)
            pieces = nil
            Yield(0.42)

            -- Decompress: native inflate when the client provides it, else
            -- LibDeflate (single call). A native failure of any kind just
            -- falls through to the library path.
            local decompressed
            if C_EncodingUtil and C_EncodingUtil.DecompressString
               and Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate then
                local ok, res = pcall(C_EncodingUtil.DecompressString, decoded,
                    Enum.CompressionMethod.Deflate)
                if ok and type(res) == "string" and #res > 0 then
                    decompressed = res
                end
            end
            if not decompressed then
                decompressed = LibDeflate:DecompressDeflate(decoded)
            end
            if not decompressed then return nil, "Failed to decompress data" end
            decoded = nil
            Yield(0.5)

            -- Deserialize with the cooperative hook installed.
            local dtotal = #decompressed
            Serializer.SetYieldHook(function(pos)
                Yield(0.5 + (pos / dtotal) * 0.5)
            end)
            local payload = Serializer.Deserialize(decompressed)
            Serializer.SetYieldHook(nil)

            if not payload or type(payload) ~= "table" then
                return nil, "Failed to deserialize data"
            end
            if not payload.version or payload.version < 3 then
                return nil, "This profile was created before the beta wipe and is no longer compatible. Please create a new export."
            end
            if payload.version > 4 then
                return nil, "This profile was created with a newer version of EllesmereUI. Please update your addon."
            end
            -- Same strip as the sync path: account data never reaches a profile.
            if type(payload.data) == "table" then StripPrivateAddonData(payload.data.addons) end
            return payload, nil
        end)

        local function Step()
            if active ~= run then
                if driver then driver:Hide() end
                return
            end
            sliceStart = debugprofilestop()
            local ok, payload, perr = coroutine.resume(run.co)
            if not ok then
                StopRun(run)
                onDone(nil, "Failed to read import data")
                return
            end
            if coroutine.status(run.co) == "dead" then
                StopRun(run)
                onDone(payload, perr)
            end
        end

        if not driver then
            driver = CreateFrame("Frame")
            driver:Hide()
        end
        driver:SetScript("OnUpdate", Step)
        driver:Show()

        run.Cancel = function() StopRun(run) end
        return run
    end
end

-------------------------------------------------------------------------------
--  Imported media reconciliation
--
--  A profile string can reference SharedMedia statusbar textures that are
--  not installed on the importing client. LSM silently substitutes its
--  default texture in that case, so the import renders with swapped-in bars
--  and no visible cue that files are missing. For media families known to
--  ship as their own separate install, pin any dangling references to the
--  "Texture Not Found" placeholder texture at import time instead: the
--  affected bars render empty and the selection reads as exactly what
--  happened (clearly missing rather than subtly wrong), and the user can
--  pick any texture from the normal dropdowns afterwards.
--
--  One-shot by design: this rewrites only the incoming payload inside
--  ImportProfile, before it is merged or stored. Existing profiles, presets,
--  exports, profile sync and runtime media resolution are never touched.
--  Media families are matched by signature; per repo convention third-party
--  addon/pack names are not embedded in source.
-------------------------------------------------------------------------------
local RECONCILE_TEX_NAME = "Texture Not Found"
local RECONCILE_TEX_PATH = [[Interface\AddOns\EllesmereUI\media\textures\blank.tga]]

-- Register the placeholder through the same channel real media uses (LSM),
-- so pinned values resolve everywhere -- every texture lookup table and
-- dropdown picks it up -- with no special cases downstream.
do
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    if LSM then
        LSM:Register(LSM.MediaType.STATUSBAR, RECONCILE_TEX_NAME, RECONCILE_TEX_PATH)
    end
end

-- Signatures (djb2) of texture names known to ship as separate installs.
local RECONCILE_BAR_SIGS = {
    [3860001264] = true,
    [1502800144] = true,
    [1922316589] = true,
    [3302863399] = true,
    [2397640933] = true,
    [3314165376] = true,
    [2062452265] = true,
}

local function ReconcileImportedMedia(data)
    if type(data) ~= "table" then return end
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    if not LSM then return end

    local function Signature(s)
        local h = 5381
        for i = 1, #s do
            h = (h * 33 + s:byte(i)) % 4294967296
        end
        return h
    end

    local function Walk(t, depth)
        if depth > 40 then return end
        for k, v in pairs(t) do
            if type(v) == "table" then
                Walk(v, depth + 1)
            elseif type(v) == "string" and #v >= 9 and #v <= 26 then
                -- Saved texture values are either plain names or carry the
                -- "sm:" dropdown key prefix.
                local base = v:match("^sm:(.+)") or v
                if RECONCILE_BAR_SIGS[Signature(base)] then
                    if not LSM:Fetch("statusbar", base, true) then
                        t[k] = "sm:" .. RECONCILE_TEX_NAME
                    end
                end
            end
        end
    end

    Walk(data, 1)
end

--- Reset the class-dependent fill color of an imported Resource Bars health bar.
--- A class colored bar can carry the exporter's class color in fillR/fillG/fillB;
--- it takes the importer's own. A picked color (customColored) arrives as it is.
local function FixupImportedClassColors()
    local rbEntry
    for _, e in ipairs(ADDON_DB_MAP) do
        if e.folder == "EllesmereUIResourceBars" then rbEntry = e; break end
    end
    if not rbEntry or not IsAddonLoaded(rbEntry.folder) then return end
    local profile = GetAddonProfile(rbEntry)
    if not profile then return end

    local _, classFile = UnitClass("player")
    -- CLASS_COLORS and POWER_COLORS are local to ResourceBars, so we
    -- use the same lookup the addon uses at init time.
    local classColors = EllesmereUI.CLASS_COLOR_MAP
    local cc = classColors and classColors[classFile]

    -- Health bar: reset to importer's class color
    if profile.health and not profile.health.customColored then
        profile.health.customColored = false
        if cc then
            profile.health.fillR = cc.r
            profile.health.fillG = cc.g
            profile.health.fillB = cc.b
        end
    end
end

-- A spec's own end of a shared Tracking Bar link (tbbLinkEnds,
-- EUI_CDM_BuffBarStore.lua) counts for that link alone. An imported profile can take
-- its spell layouts and its links from different sides (the string or the profile it
-- is built on), and an end beside the other side's link would cut or move that one:
-- it goes. anchors = the links the string brought, nil without a layout.
local function DropForeignLinkEnds(profileName, incomingSpecs, anchors)
    for specKey, sp in pairs(EllesmereUIDB.spellAssignments.profiles[profileName].specProfiles or {}) do
        local fromString = type(incomingSpecs) == "table" and incomingSpecs[specKey] ~= nil
        local ends = type(sp) == "table" and sp.tbbLinkEnds or {}
        for child in pairs(ends) do
            if (anchors ~= nil and anchors[child] ~= nil) ~= fromString then ends[child] = nil end
        end
    end
end

-- Build an imported profile's per-profile CDM spell bucket on the same
-- merge-base-on-active contract as the addon blobs: START from a copy of the ACTIVE
-- profile's spell store, so specs the incoming string does not carry keep the current
-- profile's layouts VERBATIM (they are the user's own current data -- no import flags
-- or migrations touch them), THEN overlay the incoming specs and arm
-- import-authoritative ghosting on THOSE ONLY, so the importer's tracked-but-unplaced
-- spells get hidden (not spilled onto a default bar) once the profile is active. Runs
-- even with no incoming specs (inherit-only): an imported profile must never pair
-- inherited CDM bar definitions with an empty spell store, and it takes the active
-- bucket whole, with what sits beside specProfiles (Smooth Bars, the synced specs, the
-- all-specs bars). With incoming specs, existing bucket keys other than
-- specProfiles are preserved on overwrite, and the active bucket may BE the target
-- bucket (overwriting the active profile): inheritance copies into a fresh table before
-- specProfiles is replaced, so that case is a clean self-copy plus incoming overlay.
local function BuildImportedCDMSpellBucket(profileName, activeName, incomingSpecs, importedBarsCfg)
    if not EllesmereUIDB then return end
    EllesmereUIDB.spellAssignments = EllesmereUIDB.spellAssignments or { profiles = {} }
    local sa = EllesmereUIDB.spellAssignments
    sa.profiles = sa.profiles or {}
    local activeBucket = sa.profiles[activeName]
    if type(incomingSpecs) ~= "table" and activeBucket and profileName ~= activeName then
        sa.profiles[profileName] = DeepCopy(activeBucket)
        return
    end
    local bucket = sa.profiles[profileName] or {}
    sa.profiles[profileName] = bucket
    local inherited = {}
    if activeBucket and type(activeBucket.specProfiles) == "table" then
        for specKey, sp in pairs(activeBucket.specProfiles) do
            if type(sp) == "table" then inherited[specKey] = DeepCopy(sp) end
        end
    end
    bucket.specProfiles = inherited
    if type(incomingSpecs) ~= "table" then return end
    -- WoW Forever: a class the string carries resolves to the incoming layout,
    -- not to an inherited copy under a key the class would read first.
    EllesmereUI.ForeverDropShadowedLegacy(bucket.specProfiles, incomingSpecs)
    -- Import-authoritative ghosting is computed against the player's LIVE Blizzard CDM
    -- tracked set (viewer pools + category API). That set is only guaranteed settled
    -- after a reload, and the ghost pass is a ONE-SHOT that stamps _barFilterModelV6
    -- the first time it succeeds -- so a pass that runs against a mid-change tracked
    -- set writes a permanently wrong ghost list. Runtime-only flag (dies with the
    -- session) telling the pass to wait for a later session. The interactive import
    -- flow never noticed because its caller ReloadUI()s in the same frame ImportProfile
    -- returns, which kills the queued reanchor that would have run the pass; a caller
    -- that defers its reload (installer wizards) gets the pass mid-session instead.
    if EllesmereUI then EllesmereUI._cdmImportGhostDeferred = true end
    for specKey, specProf in pairs(DeepCopy(incomingSpecs)) do
        bucket.specProfiles[specKey] = specProf
        if type(specProf) == "table" then
            if type(specProf.barSpells) == "table" then specProf.barSpells.__ghost_cd = nil end
            specProf._barFilterModelV6 = nil    -- re-run the migration on activate
            specProf._importGhostMode  = true   -- ghost tracked-but-unplaced spells
            specProf._dormantMerged    = true   -- imported data is already current-model
            -- Old-format strings (pre tiered-settings) carry per-bar
            -- spellSettings; transform NOW so the live session reads the
            -- new shape (the registered migration also covers it on the
            -- next reload -- both idempotent, flag lives in the bucket).
            EllesmereUI.MigrateCdmSpellSettingsShape(specProf, importedBarsCfg)
            -- Hosted-buff settings moved family stores (CD -> BUFF);
            -- relocate old-format imports the same way (idempotent).
            EllesmereUI.MigrateCdmHostedBuffSettings(specProf)
            -- Collided-buff cooldownID claims moved from the
            -- assignedBuffCdIDs side-table to cd-claim markers inside
            -- assignedSpells; convert old-format imports too (idempotent),
            -- or their claims sit unread and the slots silently unclaim.
            EllesmereUI.MigrateCdmBuffCdClaims(specProf)
            -- Strings exported before _buffDisplayOrderUserModified existed carry a
            -- drag-arranged buffDisplayOrder without the flag; stamp it or the first
            -- live reconcile resyncs the imported order to Blizzard order (idempotent).
            EllesmereUI.MigrateCdmBuffOrderUserFlag(specProf)
            -- Every spell the layout places is held by the Cooldown Manager's automatic
            -- keep/drop passes until Blizzard tracks it (the set is read and emptied
            -- there: ImportKeepKey in EUI_CDM_Reconcile.lua), so a layout imported
            -- before its Blizzard layout is picked keeps its spells. Entries those
            -- passes never judge are left out.
            local keep
            if type(specProf.barSpells) == "table" then
                for _, bs in pairs(specProf.barSpells) do
                    local list = type(bs) == "table" and bs.assignedSpells
                    if type(list) == "table" then
                        local custom = type(bs.customSpellIDs) == "table" and bs.customSpellIDs
                        local cdurs = type(bs.customSpellDurations) == "table" and bs.customSpellDurations
                        local sdurs = type(bs.spellDurations) == "table" and bs.spellDurations
                        local groups = type(bs.customSpellGroups) == "table" and bs.customSpellGroups
                        for i = 1, #list do
                            local id = list[i]
                            if type(id) == "number" and id > 0
                               and not (custom and custom[id]) and not (cdurs and cdurs[id])
                               and not (sdurs and sdurs[id]) and not (groups and groups[id]) then
                                keep = keep or {}
                                keep[id] = true
                            end
                        end
                    end
                end
            end
            specProf._importKeep = keep
        end
    end
end

--- Drop applied Visibility override MARKERS (store.visibilityOverride) from addon data
--- whose string's override stores are not taken. The settings those stores record have
--- their shared values back by now (SpecOverrides_PutShared). Where a string brought no
--- store, nothing tells an applied value from a shared one: it stays, as an ordinary
--- setting. A marker must not stay: it REPLACES an element's whole Visibility setting and
--- has no control of its own outside an editing session, so without the override store
--- that owns it, it would pin that element on Never/Always/Mouseover with nothing able to
--- write it back. A marker the recipient's OWN override still owns is restored by that
--- override's next apply, so stripping is safe in both directions.
local function StripStrandedVisOverrides(addons)
    if type(addons) ~= "table" then return end
    local seen = {}
    local function walk(t)
        if seen[t] then return end
        seen[t] = true
        t.visibilityOverride = nil
        for _, v in pairs(t) do
            if type(v) == "table" then walk(v) end
        end
    end
    for _, snap in pairs(addons) do
        if type(snap) == "table" then walk(snap) end
    end
end

-- Why a decoded payload that is no profile (type "full") cannot be imported.
local function NoProfileReason(payload)
    if payload.type == "cdm_spells" then
        return "This is a CDM Bar Layout string, not a profile string."
    end
    return "Unknown profile type"
end

--- Import a profile string. Returns: success, errorMsg
--- The caller must provide a name for the new profile. ownBackup: the Backups page
--- restores a backup of the player's own (never read from the string).
function EllesmereUI.ImportProfile(importStr, profileName, ownBackup)
    -- A concurrent silent import (e.g. the Wago path) invalidates any pending
    -- INTERACTIVE import session: its selection UI is stale against the
    -- profile data this call is about to change. The interactive flow's own
    -- commit sets `committing` around this call, so it never cancels itself.
    do
        local s = EllesmereUI._apiImportSession
        if s and s.state ~= "done" and not s.committing then
            EllesmereUI._FinishApiImportSession(false)
            if EllesmereUI._ProfilesResetToMain then pcall(EllesmereUI._ProfilesResetToMain) end
        end
    end
    -- Accepts either an encoded string or an already-decoded payload table.
    -- The options import page decodes asynchronously and passes the table,
    -- which skips a full re-encode/re-decode of the data at commit time.
    local payload, err
    if type(importStr) == "table" then
        payload = importStr
    else
        payload, err = EllesmereUI.DecodeImportString(importStr)
    end
    if not payload then return false, err end

    -- Normalize canonical (suite) addon keys -> this build's local db.folder
    -- keys, so a suite string imports into a standalone (and vice versa). Runs
    -- before all downstream addon-key handling. No-op in the suite.
    if payload.data and payload.data.addons then
        payload.data.addons = CanonToLocal(payload.data.addons)
    end
    if RekeyOverrides then RekeyOverrides(payload.data) end

    -- Reconcile media references against locally installed SharedMedia before
    -- the payload is merged or stored (see Imported media reconciliation above).
    ReconcileImportedMedia(payload.data)

    local db = GetProfilesDB()

    -- Resolve the current spec so we can (a) honor "Auto Assign to Specs" if the
    -- payload carries spec assignments and (b) decide whether the freshly imported
    -- profile may auto-apply. The auto-apply gate (specLocked) is finalized AFTER
    -- any auto-assign below, since assigning the current spec to this profile makes
    -- activating it correct rather than locked.
    local curSpecID
    do
        local si = C_SpecializationInfo.GetSpecialization() or 0
        curSpecID = si and si > 0 and C_SpecializationInfo.GetSpecializationInfo(si) or nil
    end

    if payload.type == "full" then
        -- Spec Overrides: close any edit session or Default view and sync the
        -- current-spec values with live edits before current/merged are built
        -- (as SwitchProfile does), so an import over the active profile's own
        -- name never banks live state into the imported stores.
        if EllesmereUI.SpecOverrides_CloseEditSessions then
            EllesmereUI.SpecOverrides_CloseEditSessions()
        end
        if EllesmereUI.SpecOverrides_HarvestCurrent then
            EllesmereUI.SpecOverrides_HarvestCurrent()
        end
        -- Automatic backup of the account first when the string changes
        -- account parts below (UI scale, Window Skins, Auto Assign specs).
        do
            local d = payload.data
            local s = d.uiScale
            local scale = type(s) == "number" and s >= 0.40 and s <= 1.15
                and not (EllesmereUIDB and EllesmereUIDB.ppUIScale == s)
            local specs = type(d.assignedSpecs) == "table" and next(d.assignedSpecs) ~= nil
            if scale or specs or type(d.blizzSkinGlobals) == "table" then
                EllesmereUI.ProfileBackup_Take("import", nil, "account")
            end
        end
        -- Automatic backup when this import replaces an existing profile.
        if db.profiles[profileName] then
            EllesmereUI.ProfileBackup_Take("import", nil, "profile", profileName)
        end
        -- Take the exporter's override stores, or keep the recipient's (see
        -- "Override stores" below). Kept: the string's own stores end here, so its
        -- settings get the shared values back, before a migration changes either.
        local d = payload.data
        local takeOverrides = d.overridesIncluded == true
            or (d.partialImport ~= true and d.overridesExcluded ~= true)
        if not takeOverrides and EllesmereUI.SpecOverrides_PutShared then
            -- Only the string of an active profile carries a look (ScreenStamp): any
            -- other profile's data was saved on a spec the string does not name. A
            -- backup (bagFiled) also holds modules that were off, saved on another spec.
            local meta = type(payload.meta) == "table" and not payload.bagFiled and payload.meta or {}
            EllesmereUI.SpecOverrides_PutShared(d, type(meta.look) == "string" and tonumber(meta.spec) or nil)
        end
        -- WoW Forever: the one-time buff clear runs on the payload itself, before
        -- the merge copy and the raw re-apply below (EllesmereUI_Migration.lua).
        if EllesmereUI.FvBW then EllesmereUI.FvBW.ProcessProfile(payload.data, "import") end
        LiftOldBubbles(payload.data)
        -- The profile migrations the string has not seen run on its data alone, before
        -- the merge (EllesmereUI_Migration.lua). A string without stamps is taken as it
        -- is, except on top of a profile made this session: there it counts as old.
        do
            local cur = db.profiles[db.activeProfile or "Default"]
            local stamps = cur and cur._migrations
            if type(payload.data._migrations) ~= "table" then
                payload.data._migrations = stamps and stamps._new and { _new = true } or nil
                -- A standalone's own backup without stamps is from before it kept any:
                -- marked as its live data was, and what came later still runs on it.
                if ownBackup and EllesmereUI._IS_STANDALONE then payload.data._migrations = {} end
            end
            if payload.data._migrations then
                EllesmereUI.MigrateImportedProfile(payload.data, profileName, ownBackup)
            end
        end
        local bringsSkins = BringsSkins(payload)
        -- On the payload for the same reason: bag categories get their keys here.
        OwnBagCategoryKeys(payload.data.addons, ownBackup and payload)
        if not ownBackup then
            StripAddonKeys(payload.data.addons, SHARE_STRIPPED_ADDON_KEYS)
            KeepOwnSplits(payload.data.addons)
        end
        -- Merge import: start from the current profile and overlay imported
        -- addon data on top. This preserves settings for addons not present
        -- in the import (e.g. importing from a standalone install).
        local imported = DeepCopy(payload.data)
        -- Strip spell assignment data from imported profile (lives in dedicated store)
        if imported.addons and imported.addons["EllesmereUICooldownManager"] then
            imported.addons["EllesmereUICooldownManager"].specProfiles = nil
            imported.addons["EllesmereUICooldownManager"].barGlows = nil
        end
        imported.spellAssignments = nil
        -- HoverCast (click-cast) bindings live at EllesmereUIDB.clickCast (account-
        -- global), never inside a profile. Strip any stray clickCast from the
        -- payload so an import can never overwrite the user's own click-cast setup.
        imported.clickCast = nil
        -- The Blizz UI Enhanced bundle + its opt-in marker are payload-root
        -- transport, never profile data -- strip so they can't ride into the
        -- stored profile (applied separately below).
        imported.blizzSkinGlobals      = nil
        imported.applyBlizzSkinGlobals = nil

        -- UI scale (account-wide): PRESENCE IS CONSENT (2026-07-20, matching Window
        -- Skins). The import dialog's scale-mismatch popup runs before its commit and
        -- STRIPS uiScale from the payload when the user picks Keep Mine (or the
        -- scales already match), so a value still present is either the dialog's
        -- accepted Match Scale choice or a headless (Wago / partner / silent API)
        -- full-string import -- which applies the creator's scale by default,
        -- matching overrides, CDM spell layouts, and window skins. Writing the
        -- account keys here lets the caller's imminent reload apply the new scale
        -- (EllesmereUI_Startup reads ppUIScale). Range matches PP.PixelBestSize's
        -- clamp; out-of-range values are ignored.
        if type(payload.data.uiScale) == "number" and EllesmereUIDB then
            local s = payload.data.uiScale
            if s >= 0.40 and s <= 1.15 then
                EllesmereUIDB.ppUIScale = s
                EllesmereUIDB.ppUIScaleAuto = false
            end
        end

        -- Blizz UI Enhanced account-global bundle ("Window & Tooltip Skins"):
        -- applied whenever the string CARRIES it -- presence is consent (2026-07-20):
        -- a bundle only ever rides via the exporter's explicit "Window Skins" Include
        -- choice or the headless full-export default, and the import dialog's
        -- "Include Window Skins" checkbox STRIPS the bundle when unchecked (after its
        -- overwrite confirmation), so the recipient-side opt-out still holds.
        -- Headless (Wago / partner / silent API) full-string imports therefore apply
        -- the creator's window skins by default, matching overrides and CDM spell
        -- layouts. Writes the account-wide keys now; the caller's imminent reload
        -- applies them (these skins install at load).
        if type(payload.data.blizzSkinGlobals) == "table" then
            EllesmereUI.ApplyBlizzSkinGlobals(payload.data.blizzSkinGlobals)
        end

        -- Base: deep-copy current active profile, then overlay imported addons
        local current = db.profiles[db.activeProfile or "Default"]
        -- The fonts picked since its last save go into it first, as SwitchProfile does:
        -- the live ones become the new profile's below.
        if current then current.fonts = DeepCopy(EllesmereUI.GetFontsDB()) end
        local merged = current and DeepCopy(current) or {}
        if not merged.addons then merged.addons = {} end
        -- imported.addons keys = imported modules (LOCAL).
        local importedFolders = {}
        if imported.addons then
            for folder in pairs(imported.addons) do importedFolders[folder] = true end
        end
        if takeOverrides and EllesmereUI.SpecOverrides_ImportLeaveOwn then
            EllesmereUI.SpecOverrides_ImportLeaveOwn(merged)
        end
        if imported.addons then
            for folder, snap in pairs(imported.addons) do
                merged.addons[folder] = DeepCopy(snap)
            end
        end
        -- The string's own migration stamps, complete by now (above): the merged
        -- profile's modules, imported and kept, are all in the current format.
        if imported._migrations then
            merged._migrations = DeepCopy(imported._migrations)
        end
        -- Take fonts/colors from import if present. A string exported without
        -- "Global Settings" lacks these keys entirely, so the base copy's
        -- (recipient's) appearance stands; presence means the exporter chose
        -- to share the look, and it applies regardless of module selection.
        if imported.fonts then merged.fonts = DeepCopy(imported.fonts) end
        if imported.customColors then merged.customColors = DeepCopy(imported.customColors) end
        if imported.darkMode then merged.darkMode = DeepCopy(imported.darkMode) end
        -- numberFormat only exists once its owner changed something, so a string
        -- with the other global settings but none comes from the defaults.
        if imported.numberFormat then
            merged.numberFormat = DeepCopy(imported.numberFormat)
        elseif imported.fonts then
            merged.numberFormat = nil
        end
        -- Override stores: ALL-OR-NOTHING (2026-07-20 redesign; the old per-folder
        -- value merge in SpecOverrides_MergeImportedStores is retired and must not be
        -- re-wired). Taking -> the exporter's complete override system (values + groups
        -- + unlock-layer forks + BM forks) replaces the recipient's wholesale, ids
        -- verbatim: an incoming store is internally consistent, and with nothing
        -- merging there is nothing to remap or dedupe. What it holds for a module
        -- that is not imported is then left out (SpecOverrides_ImportTaken). Not
        -- taking -> the base copy's (recipient's) overrides stand; only their shared
        -- side follows the imported modules (SpecOverrides_ImportKept). Gate: the
        -- explicit overridesIncluded stamp (new subset exports / the import dialog's
        -- Include Overrides checkbox), or a FULL string without an exclusion stamp
        -- (classic full-import semantics).
        -- Legacy subset strings (partialImport, no positive stamp) keep the recipient's
        -- stores, preserving their old keep-mine behavior.
        do
            if takeOverrides then
                local OV_KEYS = {
                    "specOverrides", "specOverrideGroups", "specOverrideNextId",
                    "condOverrides", "condOverrideGroups", "condOverrideNextId",
                    "specUnlockOverrides", "condUnlockOverrides",
                    "specBmOverrides", "condBmOverrides",
                    "specDmOverrides", "condDmOverrides",
                    "unlockOverrideAnchors",
                }
                for _, k in ipairs(OV_KEYS) do
                    merged[k] = imported[k]
                end
            else
                -- The recipient's stores stand, so nothing in the incoming addon data
                -- owns an applied Visibility override marker it carries.
                StripStrandedVisOverrides(merged.addons)
            end
        end
        -- Layout: the new profile's unlockLayout is the active profile's CURRENT
        -- layout, with the imported relationships merged in PER MODULE.
        --
        -- Build the base UNCONDITIONALLY (even when the import carries no layout):
        -- the user's anchors frequently live ONLY in the live EllesmereUIDB.unlock*
        -- tables -- the stored profile.unlockLayout snapshot lags until a switch/
        -- export, and EllesmereUIDB.unlockAnchors itself can be absent. So fold the
        -- live tables onto the stored copy here; otherwise a "Include layout = off"
        -- (or layout-less) import would drop the current profile's live anchors.
        do
            local baseUL = merged.unlockLayout or {}
            baseUL.anchors       = baseUL.anchors       or {}
            baseUL.widthMatch    = baseUL.widthMatch    or {}
            baseUL.heightMatch   = baseUL.heightMatch   or {}
            baseUL.phantomBounds = baseUL.phantomBounds or {}
            baseUL.widthMatchExtra  = baseUL.widthMatchExtra  or {}
            baseUL.heightMatchExtra = baseUL.heightMatchExtra or {}
            local function overlayLive(dst, live)
                if type(live) == "table" then for k, v in pairs(live) do dst[k] = DeepCopy(v) end end
            end
            if EllesmereUIDB then
                -- CONTRACT (see SnapshotUnlockLayout): while a spec/cond group's unlock
                -- layer is LIVE, the raw globals hold that FORK's links -- overlaying
                -- them raw stamped the fork as the new profile's baseline (the one
                -- snapshot writer the Cluster-A hardening missed: importing while
                -- playing a forked spec leaked its geometry onto every spec of the new
                -- profile). Source through the same baseline-resolved snapshot every
                -- other writer uses; TBB child entries are carried from live inside it.
                local liveSnap = SnapshotUnlockLayout()
                if liveSnap then
                    overlayLive(baseUL.anchors,     liveSnap.anchors)
                    overlayLive(baseUL.widthMatch,  liveSnap.widthMatch)
                    overlayLive(baseUL.heightMatch, liveSnap.heightMatch)
                    -- Each live link overlaid above brings its live extra, or
                    -- clears the stored extra of the link it replaced.
                    OverlayLinkedExtras(baseUL.widthMatchExtra,  liveSnap.widthMatch,  liveSnap.widthMatchExtra)
                    OverlayLinkedExtras(baseUL.heightMatchExtra, liveSnap.heightMatch, liveSnap.heightMatchExtra)
                end
            end
            merged.unlockLayout = baseUL  -- current full layout (kept when no import layout)

            -- Per-module merge of the imported relationships: keep base for modules
            -- NOT imported (e.g. ActionBars self-anchors); take imported for those
            -- that ARE.
            if imported.unlockLayout then
                merged.unlockLayout = EllesmereUI.MergeImportedLayout(
                    baseUL, imported.unlockLayout, importedFolders)
            end
        end
        -- For the override stores only: the places on the profile root count as
        -- Blizzard Skins+' own (ElemFolder in EUI_SpecOverrides_Conditional.lua).
        if bringsSkins then importedFolders["EllesmereUIBlizzardSkin"] = true end
        if takeOverrides and EllesmereUI.SpecOverrides_ImportTaken then
            EllesmereUI.SpecOverrides_ImportTaken(merged, importedFolders, ownBackup, imported._ovRebank)
        end
        -- BASELINE-LINKS == PROFILE-LINKS contract (imported-profile DM
        -- window snap, 2026-07-20): whichever override store this profile ends up
        -- with (kept from the recipient on a partial import, or taken from the
        -- exporter), its baselineLayout link tables must mirror the freshly merged
        -- unlockLayout above -- a kept store's baseline predates the merge, and a
        -- taken store's mirrors the exporter's layout rather than the per-module
        -- mix. The import-establish forced converge applies baseline LINKS over the
        -- live tables at the first post-import login, so stale ones silently wiped
        -- the recipient's just-merged anchors there. Links only: the places follow
        -- per module in SpecOverrides_ImportTaken / SpecOverrides_ImportKept.
        do
            local s2 = merged.specUnlockOverrides
            local ul2 = merged.unlockLayout
            if type(s2) == "table" and type(s2.baselineLayout) == "table" and type(ul2) == "table" then
                s2.baselineLayout.anchors     = DeepCopy(ul2.anchors     or {})
                s2.baselineLayout.widthMatch  = DeepCopy(ul2.widthMatch  or {})
                s2.baselineLayout.heightMatch = DeepCopy(ul2.heightMatch or {})
                s2.baselineLayout.widthMatchExtra  = DeepCopy(ul2.widthMatchExtra  or {})
                s2.baselineLayout.heightMatchExtra = DeepCopy(ul2.heightMatchExtra or {})
            end
        end
        -- UI accent color travels with the profile. A new-format string always
        -- carries euiAccent, so the imported value wins; an old string leaves
        -- merged.euiAccent inherited from the current profile (correct fallback).
        if imported.euiAccent then merged.euiAccent = DeepCopy(imported.euiAccent) end
        -- The whole-UI window look is a profile-root key: take the exporter's
        -- value, never the recipient's (an absent key reads as the
        -- EllesmereUI look).
        merged.windowSkinLook = imported.windowSkinLook
        -- Blizzard Skins+' own settings there come with that module, a key the
        -- string lacks as its default; without it the recipient's stay.
        if bringsSkins then
            for _, k in ipairs(SKINS_ROOT_KEYS) do merged[k] = imported[k] or nil end
        end
        -- Action bar spells follow the Action Bars data. An import that brings
        -- that data takes the string's own or none, with the mark the Action
        -- Bars popup reads once at the next login when it brought some. An
        -- import without it (a partial string, Action Bars unticked) leaves the
        -- profile's own bar spells and mark as they were.
        if type(imported.addons) == "table" and type(imported.addons[AB_SPELLS_FOLDER]) == "table" then
            merged.abSpells = ImportedABSpells(imported, payload)
            merged._abSpellsImported = merged.abSpells and time() or nil
        end

        -- Snap all positions to the physical pixel grid (imported profiles
        -- may come from a different version without pixel snapping)
        EllesmereUI.SnapProfilePositions(merged)
        db.profiles[profileName] = merged
        -- Add to order if not present
        local found = false
        for _, n in ipairs(db.profileOrder) do
            if n == profileName then found = true; break end
        end
        if not found then
            -- Keep the color source, as AdoptNewProfile does.
            db.colorsPullFrom = db.colorsPullFrom or db.profileOrder[1]
            table.insert(db.profileOrder, 1, profileName)
        end
        -- CDM spell allocation: inherit-then-overlay via the shared builder
        -- (BuildImportedCDMSpellBucket above): specs missing from the string
        -- keep the ACTIVE profile's spell layouts -- the same
        -- merge-base-on-active contract the addon blobs use -- and incoming
        -- specs arm ghosting + the old-format migrations. Runs for strings
        -- with no cdmSpells too (inherit-only), so an imported profile never
        -- pairs inherited bar definitions with an empty spell store. Note:
        -- db.activeProfile still names the PRE-import active profile here
        -- (activation happens further down), which is exactly the inheritance
        -- source the contract wants.
        do
            local importedBarsCfg = payload.data.addons
                and payload.data.addons["EllesmereUICooldownManager"]
                and payload.data.addons["EllesmereUICooldownManager"].cdmBars
                and payload.data.addons["EllesmereUICooldownManager"].cdmBars.bars
            -- Spell layouts import only from a string made on this client:
            -- another client's are ignored, exactly as if the string carried
            -- none (inherit-only: no overlay, no ghosting, no re-keying).
            local incomingSpells = payload.data.cdmSpells
            if EllesmereUI.PayloadFromOtherClient(payload) then incomingSpells = nil end
            BuildImportedCDMSpellBucket(profileName, db.activeProfile or "Default",
                incomingSpells, importedBarsCfg)
            DropForeignLinkEnds(profileName, incomingSpells, imported.unlockLayout and imported.unlockLayout.anchors)
        end
        -- Old-format strings can carry the per-bar Custom Active State Decimals
        -- keys (bd.faDecimals*); convert them to the per-spell Threshold Text
        -- stamps the same way the login migration does (the old keys are
        -- consumed, so this is idempotent). Runs outside the cdmSpells guard:
        -- even a string without a spell store must have its bar keys retired.
        if EllesmereUI.MigrateCdmThresholdText then
            local importedCdm = merged.addons and merged.addons["EllesmereUICooldownManager"]
            if type(importedCdm) == "table" then
                local sa2 = EllesmereUIDB and EllesmereUIDB.spellAssignments
                local bucket2 = sa2 and sa2.profiles and sa2.profiles[profileName]
                local sp2 = type(bucket2) == "table" and bucket2.specProfiles or nil
                EllesmereUI.MigrateCdmThresholdText(importedCdm, sp2)
            end
        end
        -- Remove the new profile from all sync targets so the pre-logout
        -- sync doesn't overwrite it. Other profiles' sync relationships
        -- are preserved (per-profile sync system).
        if EllesmereUIDB and EllesmereUIDB.syncedModules then
            for folder, targets in pairs(EllesmereUIDB.syncedModules) do
                if type(targets) == "table" then
                    targets[profileName] = nil
                end
            end
        end

        -- "Auto Assign to Specs": the exporter's spec->profile assignments ride in
        -- payload.data.assignedSpecs (a flat list of spec IDs). The import UI strips
        -- this field unless the recipient enabled the toggle, so its mere presence
        -- means "apply": point each listed spec at the newly imported profile.
        if type(payload.data.assignedSpecs) == "table" then
            for _, specID in ipairs(payload.data.assignedSpecs) do
                if type(specID) == "number" then
                    db.specProfiles[specID] = profileName
                end
            end
        end

        -- Finalize the auto-apply gate. If the current spec is assigned to a
        -- DIFFERENT profile (a pre-existing assignment, or an auto-assign just
        -- applied to other specs), the spec auto-switch would immediately pull us
        -- off this profile, so save it but don't activate. If the current spec is
        -- unassigned -- or was just auto-assigned to THIS profile -- activate.
        local assignedNow = curSpecID and db.specProfiles[EllesmereUI.SpecFor(curSpecID, EllesmereUI.SpecHasEntry, db.specProfiles)]
        if assignedNow and assignedNow ~= profileName then
            -- Stored but not activated: migrate legacy Resource Bars Advanced
            -- data now (the runner's flag was inherited from the base profile,
            -- so it would never run for this import otherwise).
            EllesmereUI.MigrateRBAdvancedProfile(db.profiles[profileName])
            if not takeOverrides and EllesmereUI.SpecOverrides_ImportKept then
                EllesmereUI.SpecOverrides_ImportKept(db.profiles[profileName], importedFolders, current)
            end
            -- Import window guard, spec_locked flavor: the merged profile was built on
            -- the dirty active profile all the same, so its first ACTIVATION (e.g. a
            -- later login preseeding onto an auto-assigned spec) hits the same
            -- unguarded pre-apply harvest as a direct import. The flag sits inert while
            -- the profile is stored; whichever session first activates it clears it at
            -- its first apply. Runtime armed flag deliberately NOT set here: this
            -- session keeps its own active profile.
            db.profiles[profileName]._importEstablishPending = true
            -- First-install captures: an imported profile is a chosen layout.
            -- Stamp the one-shot capture flags so a capture that has not
            -- fired yet cannot overwrite this stored profile's layout data
            -- once a later session activates it.
            db._capturedOnce_EAB = true
            db._capturedOnce_CDM = true
            db._capturedOnce_RF = true
            return true, nil, "spec_locked"
        end
        -- Flush the OUTGOING (currently active) profile's LIVE unlock data into its
        -- snapshot BEFORE switching to the imported profile. The live
        -- EllesmereUIDB.unlock* tables are the source of truth; a profile's stored
        -- unlockLayout only LAGS them (it is refreshed on switch-away/export, not
        -- continuously). SwitchProfile does this flush (~2326); import did NOT -- so
        -- importing, switching back to the old profile (which then restored its STALE
        -- snapshot over the live anchors), then deleting the import silently dropped
        -- every anchor / width-match the user had set on the old profile since it was
        -- last saved (they survived only inside the imported profile, so deleting it
        -- lost them for good). This is the reported "bars lose their anchors and width
        -- match after import" bug. Importing over the active profile's own name:
        -- merged is already installed under it, so the snapshot would bank the
        -- live layout over the imported one.
        local outgoingName = db.activeProfile or "Default"
        local outgoing = outgoingName ~= profileName and db.profiles[outgoingName]
        if outgoing and EllesmereUIDB then
            outgoing.unlockLayout = SnapshotUnlockLayout()
            PushSyncGroups()
        end
        -- Make it the active profile and re-point db references (stamp a
        -- missing unlockLayout before the flip -- see StampUnlockLayoutIfMissing)
        StampUnlockLayoutIfMissing(db.profiles[profileName])
        NoteProfileChange(db, profileName)
        db.activeProfile = profileName
        RepointAllDBs(profileName)
        -- Import window guard: suppress unlock/BM LAYOUT banks from now until the first
        -- apply of a later session. The imported store already holds the exporter's
        -- layers verbatim; live geometry in this window is mid-import residue
        -- (inherited link tables, unconverged anchors), and any boundary harvest -- the
        -- import-tail Conditions recheck, the caller's ReloadUI firing PLAYER_LOGOUT,
        -- the first post-login spec transition -- would wholesale-replace a pristine
        -- bucket with it. Persisted on the profile root so it survives the reload; the
        -- companion runtime flag stops THIS session's applies (the SpecOverrides_Apply
        -- below) from closing the window early. Cleared unconditionally at the first
        -- apply of any later session; value harvests are never suppressed.
        db.profiles[profileName]._importEstablishPending = true
        EllesmereUI._importGuardArmedNow = true
        -- Custom colors resolve live via GetCustomColorsDB. A GLOBAL-mode color
        -- section takes its palette from its Pull Colors From (or the first profile); a
        -- recipient who pinned a specific source would store the imported palette but
        -- keep seeing their own. When the import actually carries colors, point every
        -- global-mode section at the imported profile so its palette is what shows.
        -- Getter-redirect only -- never wipes or restores a live color table (that is
        -- banned). Per-profile sections read the active (now imported) profile already.
        -- A profile restored from the player's own backup keeps its palette to itself:
        -- the account's color source stays where it is.
        if imported.customColors and EllesmereUIDB and not ownBackup then
            EllesmereUI.PointColorSectionsAt(profileName)
        end
        -- Apply imported data into the live db.profile tables. We MUST pass
        -- payload.data here (a SEPARATE table) and NOT merged: RepointAllDBs already
        -- pointed db.profile INTO merged.addons, and ApplyProfileData clears db.profile
        -- before copying the snapshot in -- passing merged would clear-then-copy the
        -- same table and wipe every addon. payload.data.addons only holds the imported
        -- modules, so non-imported modules keep their (base) live data untouched.
        -- BUT the live unlock layout must be the per-module-MERGED one, otherwise the
        -- filtered import wipes the live anchors of non-imported modules (e.g.
        -- ActionBars self-anchors). Override it before applying.
        payload.data.unlockLayout = merged.unlockLayout
        EllesmereUI.ApplyProfileData(payload.data)
        if importedFolders["EllesmereUIResourceBars"] then FixupImportedClassColors() end
        -- Resource Bars: migrate legacy Advanced/per-spec-enable data carried
        -- by old export strings (ApplyProfileData refilled the live RB table
        -- from the raw payload, so this must run after it). Idempotent.
        EllesmereUI.MigrateRBAdvancedProfile(db.profiles[profileName])
        -- Kept override stores take their shared side from the imported modules, now
        -- that those are live and before anything is applied over them. Taken stores
        -- must NOT: they carry the EXPORTER's recorded values.default, while the
        -- imported LIVE blob holds the exporter's CURRENT SPEC's override values
        -- (SnapshotAllAddons restores canonical spec values, not defaults), so a
        -- re-bank would destroy the exporter's true defaults and bleed one spec's
        -- values into every unassigned spec on the recipient.
        if not takeOverrides and EllesmereUI.SpecOverrides_ImportKept then
            EllesmereUI.SpecOverrides_ImportKept(db.profiles[profileName], importedFolders, current)
        end
        -- Spec Overrides: apply the imported profile's stored values for the current
        -- spec on top of the just-applied addon data.
        if EllesmereUI.SpecOverrides_Apply then
            EllesmereUI.SpecOverrides_Apply(curSpecID)
        end
        -- First-install captures: an imported profile is a chosen layout. Stamp the
        -- one-shot capture flags (central-store root keys; the capture handlers
        -- re-check them at fire time) so a capture that has not fired yet -- deferred
        -- past login, spec-gated, or armed by a module first enabled in a later session
        -- -- can never overwrite the imported data with live-captured layout state.
        db._capturedOnce_EAB = true
        db._capturedOnce_CDM = true
        db._capturedOnce_RF = true
        -- The minimap capture flag is per-profile. Stamp the imported profile's minimap
        -- table (after ApplyProfileData, so the write sticks) in case the payload
        -- predates the flag or came from an install that never ran the Minimap module.
        do
            if not merged.addons then merged.addons = {} end
            local mm = merged.addons.EllesmereUIMinimap
            if type(mm) ~= "table" then
                mm = {}
                merged.addons.EllesmereUIMinimap = mm
            end
            if type(mm.minimap) ~= "table" then mm.minimap = {} end
            mm.minimap._capturedOnce = true
        end
        -- A successful import means real user data exists: close the first-install
        -- window now instead of at the next login's data-detection pass, so first-run
        -- popups and capture paths stay quiet from here on.
        db.firstInstallPopupShown = true
        EllesmereUI._firstInstallPending = nil
        -- The setup wizard too (EllesmereUI_SetupWizard.lua): its pending stamp
        -- goes, and one showing closes with nothing of its own written.
        db.setupWizardPending = nil
        if EllesmereUI._SetupWizard then EllesmereUI._SetupWizard.Settle() end
        -- WoW Forever: the imported profile carries its own look, so an
        -- import also settles the first-install style picker.
        if EllesmereUI.IS_FOREVER then db.styleChoicePending = nil end
        -- Don't ReloadUI() here: the caller (options panel import flow)
        -- reloads unconditionally right after this returns. (The old CDM
        -- spec-picker popup flow is gone -- CDM spells import as-is.)
        return true, nil
    end

    return false, NoProfileReason(payload)
end

-------------------------------------------------------------------------------
--  Profile management
-------------------------------------------------------------------------------
-- A new profile's place in the list (first) and in the Bags sync group: Bags
-- is the ONE module that auto-syncs (bag settings should match across
-- profiles). Every other module is strictly opt-in via the sync popup, and new
-- profiles never inherit its group membership. countBefore: the number of
-- profiles before the new one was added.
local function AdoptNewProfile(db, current, name, countBefore)
    local found = false
    for _, n in ipairs(db.profileOrder) do
        if n == name then found = true; break end
    end
    if not found then
        -- With no Pull Colors From picked, the shared colors come from the first
        -- profile in the list: name that one before the new profile takes its place.
        db.colorsPullFrom = db.colorsPullFrom or db.profileOrder[1]
        table.insert(db.profileOrder, 1, name)
    end

    if not EllesmereUIDB.syncedModules then EllesmereUIDB.syncedModules = {} end
    local bagsGroup = EllesmereUIDB.syncedModules.EllesmereUIBags
    if countBefore == 1 then
        -- First second profile: create the default Bags group
        if type(bagsGroup) ~= "table" then
            bagsGroup = {}
            EllesmereUIDB.syncedModules.EllesmereUIBags = bagsGroup
        end
        bagsGroup[current] = true
        bagsGroup[name] = true
    elseif type(bagsGroup) == "table" and bagsGroup[current] then
        -- A new profile made from a bags-synced profile joins the group.
        -- Copies of a profile the user deliberately removed from it stay out.
        bagsGroup[name] = true
    end
end

function EllesmereUI.SaveCurrentAsProfile(name)
    local db = GetProfilesDB()
    local current = db.activeProfile or "Default"
    -- Freshen the override stores from live before snapshotting (same as the
    -- export path): the whole-profile DeepCopy below carries every override
    -- store with it, and without this bank the current spec's most recent
    -- override edits could lag one harvest boundary behind.
    if EllesmereUI.SpecOverrides_HarvestCurrent then
        EllesmereUI.SpecOverrides_HarvestCurrent()
    end
    local src = db.profiles[current]

    -- Count existing profiles BEFORE adding the new one
    local profileCountBefore = 0
    for _ in pairs(db.profiles) do profileCountBefore = profileCountBefore + 1 end

    -- Count existing profiles BEFORE adding the new one
    -- Deep-copy the current profile into the new name
    local copy = src and DeepCopy(src) or {}
    -- Never inherit the import-window guard flag (see ImportProfile), nor
    -- the action bar spells import mark (the copy never asks again).
    copy._importEstablishPending = nil
    copy._abSpellsImported = nil
    -- Ensure fonts/colors/unlock layout are current
    copy.fonts = DeepCopy(EllesmereUI.GetFontsDB())
    copy.customColors = DeepCopy(EllesmereUI.GetCustomColorsDB())
    copy.darkMode = DeepCopy(EllesmereUI.GetDarkModeDB())
    copy.unlockLayout = SnapshotUnlockLayout()
    db.profiles[name] = copy

    -- CDM spell content lives in the per-profile spell store at
    -- EllesmereUIDB.spellAssignments.profiles[<name>], OUTSIDE the profile blob.
    -- DeepCopy(src) above carried only the bar DEFINITIONS (in the addon blob),
    -- NOT the spell allocations / per-icon settings / RPT-sync specs / TBB
    -- broadcast set that ride on this bucket. Fork the whole bucket so the new
    -- profile is a true 1:1 of the source's CDM (which spells sit on which bars,
    -- etc). Without this the copy renders bars with no spells on them.
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    if sa and type(sa.profiles) == "table" and type(sa.profiles[current]) == "table" then
        sa.profiles[name] = DeepCopy(sa.profiles[current])
    end

    AdoptNewProfile(db, current, name, profileCountBefore)

    -- Switch to the new profile using the standard path so the outgoing
    -- profile's state is properly saved before repointing.
    EllesmereUI.SwitchProfile(name)
end

--- A new profile that starts as a new install does (the setup wizard's
--- Create New, EllesmereUI_SetupWizard.lua), made active through the standard
--- switch. Every module reads its own defaults (the switch merges them into
--- the empty tables), the fonts start at a fresh install's, and nothing is
--- copied into the Cooldown Manager's spell store, so its bars fill from
--- Blizzard's layout as on a new install. What every new profile takes comes along:
--- its place in the Bags sync group (whose bag settings the switch pulls in)
--- and the current links, stamped by the switch. False for a name in use.
function EllesmereUI.SaveFreshProfile(name)
    local db = GetProfilesDB()
    if type(name) ~= "string" or name == "" or db.profiles[name] ~= nil then return false end
    local current = db.activeProfile or "Default"
    local countBefore = 0
    for _ in pairs(db.profiles) do countBefore = countBefore + 1 end
    db.profiles[name] = EllesmereUI.StampNewProfile({ fonts = EllesmereUI.DefaultFontsDB() })
    AdoptNewProfile(db, current, name, countBefore)
    EllesmereUI.SwitchProfile(name)
    return true
end

function EllesmereUI.DeleteProfile(name)
    local db = GetProfilesDB()
    db.profiles[name] = nil
    for i, n in ipairs(db.profileOrder) do
        if n == name then table.remove(db.profileOrder, i); break end
    end
    -- Clean up spec assignments
    for specID, pName in pairs(db.specProfiles) do
        if pName == name then db.specProfiles[specID] = nil end
    end
    if db.lastNonSpecProfile == name then db.lastNonSpecProfile = nil end
    -- CDM spell content lives in the per-profile spell store at
    -- EllesmereUIDB.spellAssignments.profiles[<name>] (OUTSIDE the profile blob).
    -- Drop it alongside the profile so no orphaned bucket lingers (and so a future
    -- profile created with the same name never inherits this profile's stale CDM).
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    if sa and type(sa.profiles) == "table" then
        sa.profiles[name] = nil
    end
    -- Nor would it hide the bag categories a character hid in this one
    for _, hidden in pairs(EllesmereUI.CharFieldMap("bagCatHidden")) do hidden[name] = nil end
    -- And no Tracking Bar links are banked under it again
    local linkOwner = EllesmereUIDB and EllesmereUIDB._tbbLinkOwner
    if linkOwner and linkOwner.profile == name then EllesmereUIDB._tbbLinkOwner = nil end
    -- Clean up sync targets: remove deleted profile from every module's list
    if EllesmereUIDB.syncedModules then
        for folder, targets in pairs(EllesmereUIDB.syncedModules) do
            if type(targets) == "table" then
                targets[name] = nil
            end
        end
    end
    -- Color sources: deleting a source profile must not leave a dangling pointer
    -- (the stale name showed in Pull Colors From, the shared palette silently fell
    -- back, and color editing locked because the user could never be "on" the
    -- deleted source). nil = default (first profile), per section too.
    if EllesmereUI.ColorSourcesProfileRemoved(name) then
        EllesmereUI.ApplyColorsToOUF()
    end
    -- Clean up keybind
    EllesmereUI.OnProfileDeleted(name)
    -- If deleted profile was active, fall back to Default. A freshly
    -- auto-created Default gets the current baseline links STAMPED (the
    -- deleted profile is gone -- inheriting unrecorded would resurrect the
    -- mutating-links bug, and wiping would be unrecoverable).
    if db.activeProfile == name then
        StampUnlockLayoutIfMissing(db.profiles["Default"])
        db.activeProfile = "Default"
        RepointAllDBs("Default")
    end
    -- Refresh all sync buttons (hide them if down to 1 profile)
    if EllesmereUI._syncRefreshFns then
        for _, fn in pairs(EllesmereUI._syncRefreshFns) do fn() end
    end
end

function EllesmereUI.RenameProfile(oldName, newName)
    local db = GetProfilesDB()
    if not db.profiles[oldName] then return end
    db.profiles[newName] = db.profiles[oldName]
    db.profiles[oldName] = nil
    -- CDM spell content lives in the per-profile spell store at
    -- EllesmereUIDB.spellAssignments.profiles[<name>] (OUTSIDE the profile blob),
    -- keyed by profile name. Move the bucket to the new name so the renamed
    -- profile keeps its CDM spell allocations (otherwise they vanish on rename).
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    if sa and type(sa.profiles) == "table" and sa.profiles[oldName] ~= nil then
        sa.profiles[newName] = sa.profiles[oldName]
        sa.profiles[oldName] = nil
    end
    -- Each character's hidden bag categories (Hide on This Character) are kept
    -- by profile name too
    for _, hidden in pairs(EllesmereUI.CharFieldMap("bagCatHidden")) do
        hidden[newName], hidden[oldName] = hidden[oldName], nil
    end
    -- The live Tracking Bar links' owner follows its store
    local linkOwner = EllesmereUIDB and EllesmereUIDB._tbbLinkOwner
    if linkOwner and linkOwner.profile == oldName then linkOwner.profile = newName end
    for i, n in ipairs(db.profileOrder) do
        if n == oldName then db.profileOrder[i] = newName; break end
    end
    for specID, pName in pairs(db.specProfiles) do
        if pName == oldName then db.specProfiles[specID] = newName end
    end
    if db.lastNonSpecProfile == oldName then db.lastNonSpecProfile = newName end
    -- Move sync group membership to the new name so the renamed profile
    -- keeps syncing and no dead entry lingers in any module's group
    if EllesmereUIDB.syncedModules then
        for _, targets in pairs(EllesmereUIDB.syncedModules) do
            if type(targets) == "table" and targets[oldName] then
                targets[oldName] = nil
                targets[newName] = true
            end
        end
    end
    -- Keep every color source following the renamed profile (same palette
    -- tables, so no color refresh is needed).
    EllesmereUI.ColorSourcesProfileRenamed(oldName, newName)
    if db.activeProfile == oldName then
        -- Rename repoints the SAME profile table: unlockLayout rides it, so
        -- the stamp is a no-op unless the table never had one.
        StampUnlockLayoutIfMissing(db.profiles[newName])
        -- RepointAllDBs takes the profile's stored fonts: the ones picked since its last save.
        db.profiles[newName].fonts = DeepCopy(EllesmereUI.GetFontsDB())
        db.activeProfile = newName
        RepointAllDBs(newName)
    end
    -- Update keybind reference
    EllesmereUI.OnProfileRenamed(oldName, newName)
end

function EllesmereUI.SwitchProfile(name)
    local db = GetProfilesDB()
    if not db.profiles[name] then return end

    -- An open unlock session cannot survive a profile switch (same rule as spec changes
    -- and condition flips): its movers, snapshots, and pending edits all belong to the
    -- OUTGOING profile's stores -- committing or harvesting them after the swap would
    -- write them into the WRONG profile's layers and snapshots. Discard-close first.
    if EllesmereUI._unlockModeSessionActive and EllesmereUI.ForceCloseUnlockDiscard then
        EllesmereUI.ForceCloseUnlockDiscard()
    end

    -- Close any editing-as session against the OUTGOING profile first (the
    -- exits bank their edits), so the harvest below runs unguarded and the
    -- post-switch establish never finds a live session.
    if EllesmereUI.SpecOverrides_CloseEditSessions then
        EllesmereUI.SpecOverrides_CloseEditSessions()
    end

    -- A question about the outgoing profile's settings goes with that profile:
    -- answered later, it would change the incoming one.
    if name ~= (db.activeProfile or "Default") then EllesmereUI._DropProfileQuestions() end

    -- Spec Overrides: sync the current spec's stored values with any live
    -- edits before leaving the outgoing profile (suppressed while a spec
    -- transition is mid-flight -- the spec handler already harvested).
    if EllesmereUI.SpecOverrides_HarvestCurrent then
        EllesmereUI.SpecOverrides_HarvestCurrent()
    end

    NoteProfileChange(db, name)

    -- Save current fonts into the outgoing profile before switching. Custom
    -- colors are GLOBAL (not per-profile) and are deliberately NOT saved here --
    -- snapshotting them per profile let a combat-end spec switch restore a stale
    -- snapshot and reset the user's custom power / class-resource colors.
    local outgoing = db.profiles[db.activeProfile or "Default"]
    if outgoing then
        outgoing.fonts = DeepCopy(EllesmereUI.GetFontsDB())
        -- Save unlock layout into outgoing profile (baseline-sourced while
        -- a group layer is live -- see SnapshotUnlockLayout).
        outgoing.unlockLayout = SnapshotUnlockLayout()
    end

    -- However the settings were changed (some elements have menus of their own), the
    -- other group members get them now.
    local synced = name ~= (db.activeProfile or "Default") and PushSyncGroups()

    StampUnlockLayoutIfMissing(db.profiles[name])
    db.activeProfile = name
    RepointAllDBs(name)

    -- If settings were changed in the options this session, a live re-point won't fully
    -- apply cached addon state. Prompt the user to reload so every addon starts clean.
    if synced and EllesmereUI._settingsChanged then
        EllesmereUI:ShowConfirmPopup({
            title = "Reload Recommended",
            message = "You changed settings while profile sync is active. Please reload your UI for sync changes to take effect.",
            confirmText = "Reload Now",
            cancelText = "Later",
            reload    = true,
        })
    end
end

function EllesmereUI.GetActiveProfileName()
    local db = GetProfilesDB()
    return db.activeProfile or "Default"
end

function EllesmereUI.GetProfileList()
    local db = GetProfilesDB()
    return db.profileOrder, db.profiles
end

function EllesmereUI.GetSpecProfile(specID)
    local db = GetProfilesDB()
    return db.specProfiles[EllesmereUI.SpecFor(specID, EllesmereUI.SpecHasEntry, db.specProfiles)]
end

-------------------------------------------------------------------------------
--  AutoSaveActiveProfile: no-op in single-storage mode.
--  Addons write directly to EllesmereUIDB.profiles[active].addons[folder],
--  so there is nothing to snapshot. Kept as a stub so existing call sites
--  (keybind buttons, options panel hooks) do not error.
-------------------------------------------------------------------------------
function EllesmereUI.AutoSaveActiveProfile()
    -- Intentionally empty: single-storage means data is always in sync.
end

-------------------------------------------------------------------------------
--  Spec auto-switch handler
--
--  Single authoritative runtime handler for spec-based profile switching.
--  Uses ResolveSpecProfile() for all resolution. Defers the entire switch
--  during combat via pendingSpecSwitch / PLAYER_REGEN_ENABLED.
-------------------------------------------------------------------------------
do
    local specFrame = CreateFrame("Frame")
    local lastKnownSpecID = nil
    local lastKnownCharKey = nil
    local pendingSpecSwitch = false   -- true when a switch was deferred by combat
    local pendingOverride = false     -- the deferred switch owes the Spec Overrides transition
    local pendingOverrideOldSpec = nil -- its outgoing spec, whose values are live (nil at a login)
    local specRetryTimer = nil        -- retry handle for new characters
    local unassignedDue = false       -- a login or spec change CheckUnassigned has yet to see

    -- A spec with no assigned profile, after a login or a spec change: goes back
    -- to the last profile no spec has, or asks the one time whether it should.
    -- Stays due through combat (PLAYER_REGEN_ENABLED calls again) and while
    -- another popup shows, and reads everything live, so it may run late.
    local function CheckUnassigned(budgeted)
        if not unassignedDue or not lastKnownSpecID or InCombatLockdown() then return end
        local db = GetProfilesDB()
        if ResolveSpecProfile() then
            -- The spec's own profile: an earlier choice by hand is over.
            unassignedDue = false
            if db.profileSession then db.profileSession.picked = nil end
            return
        end
        local rule = db.unassignedSpecRule
        local fallback = rule ~= "stay" and UnassignedFallback()
        if not fallback then
            unassignedDue = false
            return
        end

        if rule == "back" then
            unassignedDue = false
            local incoming = db.profiles[fallback]
            local fontWillChange = EllesmereUI.ProfileChangesFont(incoming)
            local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(incoming)
            local styleWillChange = EllesmereUI.ProfileChangesStyle(incoming)
            EllesmereUI.SwitchProfile(fallback)
            if db.profileSession then db.profileSession.picked = nil end
            EllesmereUI.RefreshAllAddons(budgeted)
            if fontWillChange or skinsWillChange or styleWillChange then
                -- After the popup that shows now, the question below included.
                local function AskReload()
                    if EllesmereUI.WaitForPopups(AskReload) then return end
                    EllesmereUI:ShowConfirmPopup({
                        title       = "Reload Required",
                        message     = fontWillChange
                            and "Font changed. A UI reload is needed to apply the new font."
                            or skinsWillChange
                            and "Window skins changed for this profile. A UI reload is needed to apply them."
                            or "Style changed for this profile. A UI reload is needed to apply it.",
                        confirmText = "Reload Now",
                        cancelText  = "Later",
                        reload      = true,
                    })
                end
                AskReload()
            end
            return
        end

        if EllesmereUI.WaitForPopups(CheckUnassigned) then return end
        unassignedDue = false
        local current = db.activeProfile or "Default"
        EllesmereUI:ShowConfirmPopup({
            title       = "Go Back to Your Last Profile?",
            message     = EllesmereUI.IS_FOREVER
                and EllesmereUI.Lf("This class has no assigned profile. Go back to \"%1$s\", or stay on \"%2$s\"? Your answer counts for all characters. You can change it in Global Settings.", fallback, current)
                or EllesmereUI.Lf("This spec has no assigned profile. Go back to \"%1$s\", or stay on \"%2$s\"? Your answer counts for all characters. You can change it in Global Settings.", fallback, current),
            confirmText = "Go Back",
            cancelText  = "Stay",
            outsidePanel = true,
            onConfirm   = function()
                EllesmereUIDB.unassignedSpecRule = "back"
                unassignedDue = true
                -- true = budgeted: a click, watchdog-sliced module refresh.
                CheckUnassigned(true)
            end,
            -- Escape and a click beside the popup too
            onCancel    = function() EllesmereUIDB.unassignedSpecRule = "stay" end,
        })
    end

    -- At a login: two frames later, once the modules have built (see doSwitch).
    local function CheckUnassignedSoon()
        C_Timer.After(0, function()
            C_Timer.After(0, function() CheckUnassigned() end)
        end)
    end

    specFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    specFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    specFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    specFrame:SetScript("OnEvent", function(_, event, unit)
        ---------------------------------------------------------------
        --  PLAYER_REGEN_ENABLED: handle deferred spec switch
        ---------------------------------------------------------------
        if event == "PLAYER_REGEN_ENABLED" then
            if pendingSpecSwitch then
                pendingSpecSwitch = false
                -- Spec Overrides: run the combat-deferred leave/enter
                -- transition (harvest old spec, apply below).
                local overrideTransition = pendingOverride
                    and pendingOverrideOldSpec ~= lastKnownSpecID
                if overrideTransition and EllesmereUI.SpecOverrides_OnSpecChanged then
                    EllesmereUI.SpecOverrides_OnSpecChanged(pendingOverrideOldSpec, lastKnownSpecID)
                end
                pendingOverride = false
                pendingOverrideOldSpec = nil
                -- Re-resolve after combat ends (spec may have changed again)
                local targetProfile = ResolveSpecProfile()
                if targetProfile then
                    local current = EllesmereUIDB and EllesmereUIDB.activeProfile or "Default"
                    if current ~= targetProfile then
                        local fontWillChange = EllesmereUI.ProfileChangesFont(
                            EllesmereUIDB.profiles[targetProfile])
                        local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(
                            EllesmereUIDB.profiles[targetProfile])
                        local styleWillChange = EllesmereUI.ProfileChangesStyle(
                            EllesmereUIDB.profiles[targetProfile])
                        -- _specProfileSwitching disabled (see doSwitch comment)
                        EllesmereUI.SwitchProfile(targetProfile)
                        EllesmereUI.RefreshAllAddons()
                        if fontWillChange or skinsWillChange or styleWillChange then
                            EllesmereUI:ShowConfirmPopup({
                                title       = "Reload Required",
                                message     = fontWillChange
                                    and "Font changed. A UI reload is needed to apply the new font."
                                    or skinsWillChange
                                    and "Window skins changed for this profile. A UI reload is needed to apply them."
                                    or "Style changed for this profile. A UI reload is needed to apply it.",
                                confirmText = "Reload Now",
                                cancelText  = "Later",
                                reload      = true,
                            })
                        end
                    end
                end
                -- Spec Overrides: apply the (possibly re-resolved) current
                -- spec's stored values. No-op when a profile switch above
                -- already applied them.
                if overrideTransition and EllesmereUI.SpecOverrides_Apply then
                    EllesmereUI.SpecOverrides_Apply(lastKnownSpecID)
                end
            end
            CheckUnassigned()
            return
        end

        ---------------------------------------------------------------
        --  Filter: only handle "player" for PLAYER_SPECIALIZATION_CHANGED
        ---------------------------------------------------------------
        if event == "PLAYER_SPECIALIZATION_CHANGED" and unit ~= "player" then
            return
        end

        -- isInitialLogin: false after a /reload and on a zone-in
        if event == "PLAYER_ENTERING_WORLD" and unit then unassignedDue = true end

        ---------------------------------------------------------------
        --  Resolve the current spec via live API
        ---------------------------------------------------------------
        local specIdx = C_SpecializationInfo.GetSpecialization() or 0
        local specID = specIdx and specIdx > 0
            and C_SpecializationInfo.GetSpecializationInfo(specIdx) or nil

        if not specID then
            -- Spec info not available yet (common on brand new characters).
            -- Start a short polling retry so we can assign the correct
            -- profile once the server sends spec data.
            if not specRetryTimer and (lastKnownSpecID == nil) then
                local attempts = 0
                specRetryTimer = C_Timer.NewTicker(1, function(ticker)
                    attempts = attempts + 1
                    local idx = C_SpecializationInfo.GetSpecialization() or 0
                    local sid = idx and idx > 0
                        and C_SpecializationInfo.GetSpecializationInfo(idx) or nil
                    if sid then
                        ticker:Cancel()
                        specRetryTimer = nil
                        -- Record the spec so future events use the fast path
                        lastKnownSpecID = sid
                        lastKnownCharKey = EllesmereUI.CharGUID()
                        if not EllesmereUIDB then EllesmereUIDB = {} end
                        local mine = EllesmereUI.CharEntry(true)
                        if mine then mine.lastSpec = sid end
                        EllesmereUI._profileSaveLocked = false
                        -- In combat the switch waits, as below.
                        if InCombatLockdown() then
                            pendingSpecSwitch = true
                            pendingOverride = true
                            return
                        end
                        -- The login's Spec Overrides transition, as below: no
                        -- outgoing spec, and applied after any profile switch.
                        if EllesmereUI.ForceCloseUnlockDiscard then
                            EllesmereUI.ForceCloseUnlockDiscard()
                        end
                        if EllesmereUI.SpecOverrides_OnSpecChanged then
                            EllesmereUI.SpecOverrides_OnSpecChanged(nil, sid)
                        end
                        -- Resolve via the unified function
                        local target = ResolveSpecProfile()
                        if target then
                            local cur = (EllesmereUIDB and EllesmereUIDB.activeProfile) or "Default"
                            if cur ~= target then
                                local fontChange = EllesmereUI.ProfileChangesFont(
                                    EllesmereUIDB.profiles[target])
                                local skinsChange = EllesmereUI.ProfileChangesWindowSkins(
                                    EllesmereUIDB.profiles[target])
                                local styleChange = EllesmereUI.ProfileChangesStyle(
                                    EllesmereUIDB.profiles[target])
                                -- _specProfileSwitching disabled (see doSwitch comment)
                                EllesmereUI.SwitchProfile(target)
                                EllesmereUI.RefreshAllAddons()
                                if fontChange or skinsChange or styleChange then
                                    EllesmereUI:ShowConfirmPopup({
                                        title       = "Reload Required",
                                        message     = fontChange
                                            and "Font changed. A UI reload is needed to apply the new font."
                                            or skinsChange
                                            and "Window skins changed for this profile. A UI reload is needed to apply them."
                                            or "Style changed for this profile. A UI reload is needed to apply it.",
                                        confirmText = "Reload Now",
                                        cancelText  = "Later",
                                        reload      = true,
                                    })
                                end
                            end
                        end
                        CheckUnassigned()
                        if EllesmereUI.SpecOverrides_Apply then
                            EllesmereUI.SpecOverrides_Apply(sid)
                        end
                    elseif attempts >= 10 then
                        ticker:Cancel()
                        specRetryTimer = nil
                    end
                end)
            end
            return
        end

        -- Spec resolved -- cancel any pending retry
        if specRetryTimer then
            specRetryTimer:Cancel()
            specRetryTimer = nil
        end

        local charKey = EllesmereUI.CharGUID()
        local isFirstLogin = (lastKnownSpecID == nil)
        -- charChanged is true when the active character is different from the
        -- last session (alt-swap). On a plain /reload the charKey stays the same.
        local charChanged = (lastKnownCharKey ~= nil) and (lastKnownCharKey ~= charKey)

        -- On PLAYER_ENTERING_WORLD (reload/zone-in), skip if same character
        -- and same spec -- a plain /reload should not override the user's
        -- active profile selection.
        if event == "PLAYER_ENTERING_WORLD" then
            if not isFirstLogin and not charChanged and specID == lastKnownSpecID then
                if unassignedDue then CheckUnassignedSoon() end
                return -- same char, same spec, nothing to do
            end
        end
        local prevSpecID = lastKnownSpecID
        -- True whenever Spec Overrides must run a leave/enter transition.
        local specTransition = isFirstLogin or charChanged or prevSpecID ~= specID
        if prevSpecID and prevSpecID ~= specID then
            unassignedDue = true
            -- lastSpec is still the outgoing spec here. A profile picked by hand and
            -- then assigned to that spec is the spec's own now, not a choice by hand.
            local db = GetProfilesDB()
            if db.profileSession and ResolveSpecProfile() == db.activeProfile then
                db.profileSession.picked = nil
            end
        end
        lastKnownSpecID = specID
        lastKnownCharKey = charKey

        -- Persist the current spec so PreSeedSpecProfile can guarantee the
        -- correct profile is loaded on next login via ResolveSpecProfile().
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local mine = EllesmereUI.CharEntry(true)
        if mine then mine.lastSpec = specID end

        -- Spec resolved successfully -- unlock auto-save if it was locked
        -- during PreSeedSpecProfile when spec was unavailable.
        EllesmereUI._profileSaveLocked = false

        ---------------------------------------------------------------
        --  Defer entire switch during combat
        ---------------------------------------------------------------
        if InCombatLockdown() then
            pendingSpecSwitch = true
            -- Remember the outgoing spec so the deferred Spec Overrides
            -- transition can harvest it after combat. A second change keeps
            -- the first one's: its values are still the live ones.
            if specTransition and not pendingOverride then
                pendingOverride = true
                pendingOverrideOldSpec = not charChanged and prevSpecID or nil
            end
            return
        end

        -- Unlock mode cannot survive a spec transition: movers, session snapshots, and
        -- pending edits all belong to the OUTGOING spec's layout (unlock mode always
        -- displays the current spec), so a stale save would corrupt both baseline and
        -- spec-override data. Force- close DISCARDING the session before any harvest or
        -- apply runs. Combat parity is free: the whole handler defers to REGEN above.
        if specTransition and EllesmereUI.ForceCloseUnlockDiscard then
            EllesmereUI.ForceCloseUnlockDiscard()
        end

        -- Spec Overrides: harvest the outgoing spec's live values into the still-active
        -- profile BEFORE any spec-profile switch below, and mark the transition so
        -- mid-swap harvests can't mis-key values. Cross-char re-entries pass no old
        -- spec (live values may belong to another character's spec).
        if specTransition and EllesmereUI.SpecOverrides_OnSpecChanged then
            EllesmereUI.SpecOverrides_OnSpecChanged(
                (not charChanged and prevSpecID ~= specID) and prevSpecID or nil, specID)
        end

        ---------------------------------------------------------------
        --  Resolve target profile via the unified function
        ---------------------------------------------------------------
        local db = GetProfilesDB()
        local targetProfile = ResolveSpecProfile()
        if targetProfile then
            local current = db.activeProfile or "Default"
            if current ~= targetProfile then
                local function doSwitch()
                    -- _specProfileSwitching disabled: was causing width/height
                    -- matches to never re-apply because SPELLS_CHANGED fires
                    -- before PLAYER_SPECIALIZATION_CHANGED (CDM completes
                    -- before the flag is set, flag stuck true forever).
                    -- EllesmereUI._specProfileSwitching = true
                    local fontWillChange = EllesmereUI.ProfileChangesFont(db.profiles[targetProfile])
                    local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(db.profiles[targetProfile])
                    local styleWillChange = EllesmereUI.ProfileChangesStyle(db.profiles[targetProfile])
                    EllesmereUI.SwitchProfile(targetProfile)
                    EllesmereUI.RefreshAllAddons()
                    if not isFirstLogin and (fontWillChange or skinsWillChange or styleWillChange) then
                        EllesmereUI:ShowConfirmPopup({
                            title       = "Reload Required",
                            message     = fontWillChange
                                and "Font changed. A UI reload is needed to apply the new font."
                                or skinsWillChange
                                and "Window skins changed for this profile. A UI reload is needed to apply them."
                                or "Style changed for this profile. A UI reload is needed to apply it.",
                            confirmText = "Reload Now",
                            cancelText  = "Later",
                            reload      = true,
                        })
                    end
                end
                if isFirstLogin then
                    -- Defer two frames: one frame lets child addon OnEnable
                    -- callbacks run, a second frame lets any deferred
                    -- registrations inside OnEnable (e.g. SetupOptionsPanel)
                    -- complete before SwitchProfile tries to rebuild frames.
                    C_Timer.After(0, function()
                        C_Timer.After(0, doSwitch)
                    end)
                else
                    doSwitch()
                end
            elseif isFirstLogin or charChanged then
                -- activeProfile already matches the target. If the pre-seed
                -- already injected the correct data into each child SV, the
                -- addons built with the right values and no further action is
                -- needed. Only call SwitchProfile if the pre-seed did not run
                -- (e.g. first session after update, no cached lastSpec).
                if not EllesmereUI._preSeedComplete then
                    C_Timer.After(0, function()
                        C_Timer.After(0, function()
                            EllesmereUI.SwitchProfile(targetProfile)
                        end)
                    end)
                end
            end
        end
        if unassignedDue then
            if isFirstLogin then CheckUnassignedSoon() else CheckUnassigned() end
        end

        -- Spec Overrides: apply the incoming spec's stored values. Any spec-profile
        -- switch above already applied values inside its RefreshAllAddons pass, so this
        -- duplicate is a value-equal no-op there; it is the ONLY apply for same-profile
        -- spec changes and plain first logins.
        if specTransition and EllesmereUI.SpecOverrides_Apply then
            EllesmereUI.SpecOverrides_Apply(specID, isFirstLogin)
        end
    end)
end

-------------------------------------------------------------------------------
--  Initialize profile system on first login
--  Creates the "Default" profile from current settings if none exists.
--  Also saves the active profile on logout (via Lite pre-logout callback)
--  so SavedVariables are current before StripDefaults runs.
-------------------------------------------------------------------------------
do
    -- Register pre-logout callback to persist fonts, dark mode, and unlock layout
    -- into the active profile, and track the last non-spec profile.
    -- Never colors: the ones on screen can be another profile's (Pull Colors
    -- From), and every edit is written straight into its source profile.
    -- All addons use _dbRegistry (NewDB), so no manual snapshot is needed --
    -- they write directly to the central store.
    EllesmereUI.Lite.RegisterPreLogout(function()
        if not EllesmereUI._profileSaveLocked then
            local db = GetProfilesDB()
            local name = db.activeProfile or "Default"
            local profileData = db.profiles[name]
            if profileData then
                profileData.fonts = DeepCopy(EllesmereUI.GetFontsDB())
                profileData.darkMode = DeepCopy(EllesmereUI.GetDarkModeDB())
                profileData.unlockLayout = SnapshotUnlockLayout()
            end
            -- Track the last active profile that was NOT spec-assigned so
            -- characters without a spec assignment can fall back to it.
            if not IsSpecAssigned(db, name) then
                db.lastNonSpecProfile = name
            end
        end
    end)

    local initFrame = CreateFrame("Frame")
    initFrame:RegisterEvent("PLAYER_LOGIN")
    initFrame:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")

        local db = GetProfilesDB()

        -- On first install, create "Default" from current (default) settings.
        -- If activeProfile is already set (user deleted Default intentionally),
        -- don't recreate it.
        if not db.activeProfile then
            db.activeProfile = "Default"
            if not db.profiles["Default"] then
                db.profiles["Default"] = EllesmereUI.StampNewProfile({})
            end
            local hasDefault = false
            for _, n in ipairs(db.profileOrder) do
                if n == "Default" then hasDefault = true; break end
            end
            if not hasDefault then
                table.insert(db.profileOrder, "Default")
            end
        end
        -- Safety: if the active profile doesn't exist, fall back to the first
        -- available profile or create Default as a last resort.
        if not db.profiles[db.activeProfile] then
            local fallback
            for _, n in ipairs(db.profileOrder) do
                if db.profiles[n] then fallback = n; break end
            end
            if not fallback then
                fallback = "Default"
                db.profiles["Default"] = EllesmereUI.StampNewProfile({})
                if not db.profileOrder[1] then
                    db.profileOrder[1] = "Default"
                end
            end
            db.activeProfile = fallback
        end

        ---------------------------------------------------------------
        --  Note: multiple specs may intentionally point to the same
        --  profile. No deduplication is performed here.
        ---------------------------------------------------------------

        -- Restore saved profile keybinds
        C_Timer.After(1, function()
            -- Override bindings are refused in combat: bind when the fight ends.
            if InCombatLockdown() then
                EllesmereUI.CombatQueue.Defer("ProfileKeybinds", EllesmereUI.RestoreProfileKeybinds)
                return
            end
            EllesmereUI.RestoreProfileKeybinds()
        end)

        -- Relaxed Animations: this file's setter (RefreshAllAddons' quiet
        -- window), then the engine's login boot, which does nothing while
        -- the setting is off.
        local Motion = EllesmereUI.Motion
        Motion.setters[#Motion.setters + 1] = function(v) M = v end
        Motion.Boot()
    end)
end

-------------------------------------------------------------------------------
--  Shared popup builder for Export and Import
--  Matches the info popup look: dark bg, thin scrollbar, smooth scroll.
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
--  Paste absorber for import edit boxes
--
--  Multiline edit boxes process pasted text one character at a time and
--  re-layout after every one, so pasting a large profile string stalls the
--  client for seconds -- and anything past the box's own cap is silently
--  lost. The absorber keeps the visible box capped small while collecting
--  the complete paste through OnChar into a plain Lua buffer: the box stays
--  cheap to lay out, nothing is truncated, and once the paste settles the
--  box shows a short summary line instead of the raw string.
--
--  local absorber = EllesmereUI.AttachImportPasteAbsorber(editBox, onRetry)
--  absorber.GetText() -> the captured string, or the box's own (trimmed)
--  text when nothing was absorbed. A manual user edit after a capture drops
--  the capture (the user is starting over). onRetry (optional) is called if
--  a paste overflowed the box without reaching the buffer; the cap is
--  lifted so pasting again lands fully in the box.
-------------------------------------------------------------------------------
function EllesmereUI.AttachImportPasteAbsorber(editBox, onRetry)
    local CAP = 2048
    editBox:SetMaxLetters(0)
    editBox:SetMaxBytes(CAP)

    local buf, bufN, lastN = {}, 0, 0
    local captured
    local settingText = false

    local function Finalize()
        editBox:SetScript("OnUpdate", nil)
        local s = strtrim(table.concat(buf, "", 1, bufN))
        wipe(buf)
        bufN, lastN = 0, 0
        local boxText = editBox:GetText() or ""
        if #s > #boxText then
            -- The box rejected part of the paste; the buffer holds all of it.
            captured = s
            settingText = true
            editBox:SetText(EllesmereUI.Lf("[ Import string captured (%1$s characters) ]", tostring(#s)))
            editBox:SetCursorPosition(0)
            settingText = false
        elseif #boxText >= CAP then
            -- The box filled to its cap but the buffer saw nothing beyond
            -- it: the paste could not be absorbed. Lift the cap so a second
            -- paste lands fully in the box (slower, but complete).
            captured = nil
            editBox:SetMaxBytes(0)
            settingText = true
            editBox:SetText("")
            settingText = false
            if onRetry then onRetry() end
        else
            captured = nil
        end
    end

    editBox:HookScript("OnChar", function(_, c)
        bufN = bufN + 1
        buf[bufN] = c
        if bufN == 1 then
            lastN = 0
            -- Finalize on the first frame where no further characters
            -- arrived (a paste delivers its whole burst before then).
            editBox:SetScript("OnUpdate", function()
                if bufN == lastN then
                    Finalize()
                else
                    lastN = bufN
                end
            end)
        end
    end)

    editBox:HookScript("OnTextChanged", function(_, userInput)
        if userInput and not settingText and captured then
            captured = nil
        end
    end)

    return {
        GetText = function()
            return captured or strtrim(editBox:GetText() or "")
        end,
    }
end

local function BuildStringPopup(title, subtitle, readOnly, onConfirm, confirmLabel, rawPaste)
    local POPUP_W, POPUP_H = 520, 310
    local FONT = EllesmereUI.EXPRESSWAY

    -- Dimmer
    local dimmer = CreateFrame("Frame", nil, UIParent)
    dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
    dimTex:SetAllPoints()
    dimTex:SetColorTexture(0, 0, 0, 0.25)

    -- Popup
    local popup = CreateFrame("Frame", nil, dimmer)
    popup:SetSize(POPUP_W, POPUP_H)
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    popup:EnableMouse(true)
    local bg = popup:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.077, 0.068, 0.058, 1)
    EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, bg)

    -- Title
    local titleFS = EllesmereUI.MakeFont(popup, 15, "", 1, 1, 1)
    titleFS:SetPoint("TOP", popup, "TOP", 0, -20)
    titleFS:SetText(EllesmereUI.L(title))

    -- Subtitle
    local subFS = EllesmereUI.MakeFont(popup, 11, "", 1, 1, 1)
    subFS:SetAlpha(0.45)
    subFS:SetPoint("TOP", titleFS, "BOTTOM", 0, -4)
    subFS:SetText(EllesmereUI.L(subtitle))

    -- An empty editable box needs a visible field to paste into.
    if not readOnly then
        local field = CreateFrame("Frame", nil, popup)
        field:SetPoint("TOPLEFT",     popup, "TOPLEFT",     14, -52)
        field:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -14, 46)
        field:SetFrameLevel(popup:GetFrameLevel() + 1)
        EllesmereUI.SolidTex(field, "BACKGROUND", 0, 0, 0, 0.3):SetAllPoints()
        EllesmereUI.MakeBorder(field, 1, 1, 1, 0.12, EllesmereUI.PanelPP)
    end

    -- ScrollFrame containing the EditBox
    local sf = CreateFrame("ScrollFrame", nil, popup)
    sf:SetPoint("TOPLEFT",     popup, "TOPLEFT",     20, -58)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -20, 52)
    sf:SetFrameLevel(popup:GetFrameLevel() + 2)
    sf:EnableMouseWheel(true)

    local sc = CreateFrame("Frame", nil, sf)
    sc:SetWidth(sf:GetWidth() or (POPUP_W - 40))
    sc:SetHeight(1)
    sf:SetScrollChild(sc)

    local editBox = CreateFrame("EditBox", nil, sc)
    editBox:SetMultiLine(true)
    editBox:SetAutoFocus(false)
    editBox:SetFont(FONT, 11, "")
    editBox:SetTextColor(1, 1, 1, 0.75)
    editBox:SetPoint("TOPLEFT",     sc, "TOPLEFT",     0, 0)
    editBox:SetPoint("TOPRIGHT",    sc, "TOPRIGHT",   -14, 0)
    editBox:SetHeight(1)  -- grows with content

    local UpdateThumb, scrollTo = EllesmereUI.AttachSmoothScrollbar(sf)

    -- Reset on hide
    dimmer:HookScript("OnHide", function()
        scrollTo(0)
        editBox:ClearFocus()
    end)

    -- Auto-select for export (read-only): click selects all for easy copy.
    -- For import (editable): just re-focus so the user can paste immediately.
    if readOnly then
        editBox:SetScript("OnMouseUp", function(self)
            C_Timer.After(0, function() self:SetFocus(); self:HighlightText() end)
        end)
        editBox:SetScript("OnEditFocusGained", function(self)
            self:HighlightText()
        end)
    else
        editBox:SetScript("OnMouseUp", function(self)
            self:SetFocus()
        end)
        -- Click anywhere in the scroll area should also focus the editbox
        sf:SetScript("OnMouseDown", function()
            editBox:SetFocus()
        end)
    end

    if readOnly then
        editBox:SetScript("OnChar", function(self)
            self:SetText(self._readOnly or ""); self:HighlightText()
        end)
    end

    -- Resize scroll child to fit editbox content
    local function RefreshHeight()
        C_Timer.After(0.01, function()
            local lineH = (editBox.GetLineHeight and editBox:GetLineHeight()) or 14
            local h = editBox:GetNumLines() * lineH
            local sfH = sf:GetHeight() or 100
            -- Only grow scroll child beyond the visible area when content is taller
            if h <= sfH then
                sc:SetHeight(sfH)
                editBox:SetHeight(sfH)
            else
                sc:SetHeight(h + 4)
                editBox:SetHeight(h + 4)
            end
            UpdateThumb()
        end)
    end
    editBox:SetScript("OnTextChanged", function(self, userInput)
        if readOnly and userInput then
            self:SetText(self._readOnly or ""); self:HighlightText()
        end
        RefreshHeight()
    end)

    -- Absorb large pastes so the box never has to lay out a huge string
    -- (import mode only; export boxes are read-only and set text directly).
    -- Attached after the OnTextChanged SetScript above so the hook survives.
    local absorber
    if not readOnly and not rawPaste then
        absorber = EllesmereUI.AttachImportPasteAbsorber(editBox)
    end

    -- Buttons
    if onConfirm then
        local confirmBtn = CreateFrame("Button", nil, popup)
        confirmBtn:SetSize(120, 26)
        confirmBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(confirmBtn, confirmLabel or "Import", 11,
            EllesmereUI.WB_COLOURS, function()
                local str = absorber and absorber.GetText() or editBox:GetText()
                if str and #str > 0 then
                    dimmer:Hide()
                    onConfirm(str)
                end
            end)

        local cancelBtn = CreateFrame("Button", nil, popup)
        cancelBtn:SetSize(120, 26)
        cancelBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(cancelBtn, "Cancel", 11,
            EllesmereUI.RB_COLOURS, function() dimmer:Hide() end)
        EllesmereUI.PlacePopupButtons(popup, cancelBtn, confirmBtn, 8, 14)
    else
        local closeBtn = CreateFrame("Button", nil, popup)
        closeBtn:SetSize(120, 26)
        closeBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, 14)
        closeBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(closeBtn, "Close", 11,
            EllesmereUI.RB_COLOURS, function() dimmer:Hide() end)
    end

    -- Dimmer click to close
    dimmer:SetScript("OnMouseDown", function()
        if not popup:IsMouseOver() then dimmer:Hide() end
    end)

    -- Escape to close
    EllesmereUI.PopupTakeKeys(popup, dimmer)
    popup:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            dimmer:Hide()
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)

    return dimmer, editBox, RefreshHeight
end

-------------------------------------------------------------------------------
--  Export Popup
-------------------------------------------------------------------------------
function EllesmereUI:ShowExportPopup(exportStr)
    local dimmer, editBox, RefreshHeight = BuildStringPopup(
        "Export Profile",
        "Copy the string below and share it",
        true, nil, nil)

    editBox._readOnly = exportStr
    editBox:SetText(exportStr)
    RefreshHeight()

    EllesmereUI._MarkPanelPrompt(dimmer)
    dimmer:Show()
    C_Timer.After(0.05, function()
        editBox:SetFocus()
        editBox:HighlightText()
    end)
end

-------------------------------------------------------------------------------
--  Copy Popup (read-only string with a custom title/subtitle)
--  Same auto-highlight behavior as ShowExportPopup, but the caller supplies the
--  title and subtitle (e.g. for the preset "Copy Blizz Edit Mode" string).
--  opts.keep: a key; the popup is built once for it and shown again with the
--  new string (its title and subtitle are the first call's).
-------------------------------------------------------------------------------
do
local keptCopyPopups = {}
function EllesmereUI:ShowCopyPopup(title, subtitle, str, opts)
    local key = opts and opts.keep
    local kept = key and keptCopyPopups[key]
    local dimmer, editBox, RefreshHeight
    if kept then
        dimmer, editBox, RefreshHeight = kept[1], kept[2], kept[3]
    else
        dimmer, editBox, RefreshHeight = BuildStringPopup(
            title or "Copy", subtitle or "", true, nil, nil)
        if key then keptCopyPopups[key] = { dimmer, editBox, RefreshHeight } end
    end

    editBox._readOnly = str or ""
    editBox:SetText(str or "")
    RefreshHeight()

    EllesmereUI._MarkPanelPrompt(dimmer, opts)
    dimmer:Show()
    C_Timer.After(0.05, function()
        editBox:SetFocus()
        editBox:HighlightText()
    end)
end
end -- keptCopyPopups

-------------------------------------------------------------------------------
--  Apply a Blizzard Edit Mode layout from a preset's export string.
--  Decodes the string with C_EditMode.ConvertStringToLayoutInfo, writes it into
--  the saved-layout list, then persists with C_EditMode.SaveLayouts +
--  SetActiveLayout. We deliberately do NOT use EditModeManagerFrame:ImportLayout:
--  its MakeNewLayout indexes self.highestLayoutIndexByType, which is nil until the
--  player has opened Blizzard Edit Mode at least once this session, so it errors
--  out of the box. The low-level C_EditMode path has no such dependency (this is
--  how the layout list is managed internally). The CALLER must ReloadUI()
--  immediately after a successful import so both land together and the addon taint
--  introduced into Edit Mode is wiped. Must be out of combat. Returns true if a
--  layout was applied.
-------------------------------------------------------------------------------
function EllesmereUI.ApplyPresetEditMode(layoutString, layoutName)
    if type(layoutString) ~= "string" or layoutString == "" then return false end
    if not layoutName or layoutName == "" then return false end
    if InCombatLockdown() then return false end
    local mgr = EditModeManagerFrame
    if not (C_EditMode and C_EditMode.ConvertStringToLayoutInfo and C_EditMode.GetLayouts
        and C_EditMode.SaveLayouts and C_EditMode.SetActiveLayout) then return false end
    -- Edit Mode account settings populate on EDIT_MODE_LAYOUTS_UPDATED (login);
    -- once present, C_EditMode.GetLayouts is usable without opening the UI.
    if not (mgr and mgr.accountSettings) then return false end

    local imported = C_EditMode.ConvertStringToLayoutInfo(layoutString)
    if not imported then return false end  -- malformed or version-incompatible string
    imported.layoutType = Enum.EditModeLayoutType.Account
    imported.layoutName = layoutName

    -- Bring the imported layout up to THIS client's Edit Mode schema. A string
    -- exported from an older build carries only the systems/settings that existed
    -- then, so newer per-system options (e.g. the Tracked Bars "Display Mode",
    -- "Bar Width", "Show Timer", and crucially "Hide When Inactive") would be
    -- absent and never appear in Edit Mode. Reconciling adds them with their modern
    -- defaults so the imported layout behaves like a natively-created one. WoW
    -- Forever's Gamepad interface style layouts reconcile with that style's own
    -- systems: the modern list removes every system only it has (retail has
    -- neither the style nor its enum).
    local styles = Enum.InputDeviceInterfaceType
    local gamepad = styles and styles.Gamepad
    local function Reconcile(layout)
        if gamepad and layout.interfaceStyle == gamepad then
            if mgr.ReconcileWithGamepad then mgr:ReconcileWithGamepad(layout) end
        elseif mgr.ReconcileWithModern then
            mgr:ReconcileWithModern(layout)
        end
    end
    Reconcile(imported)

    -- C_EditMode.GetLayouts returns only the saved layouts; the live game keeps
    -- Blizzard's built-in presets ahead of them, and SaveLayouts / SetActiveLayout
    -- index into that combined view: presets first, then the saved layouts, so
    -- the active index we hand back lines up with what the game uses.
    local info, presetCount = EllesmereUI.EditModeLayoutsForSave()
    if not info then return false end
    local layouts = info.layouts
    for i = presetCount + 1, #layouts do Reconcile(layouts[i]) end

    -- Re-importing a preset should refresh, not duplicate: drop any earlier copy of
    -- our layout. Only the editable (post-preset) range can hold one.
    for i = #layouts, presetCount + 1, -1 do
        if layouts[i].layoutName == layoutName then
            table.remove(layouts, i)
        end
    end

    -- The game lists layouts as presets, then Account, then Character. Slot ours in
    -- just before the first Character layout (or at the end when there is none) so
    -- it stays grouped with the Account layouts.
    local slot = #layouts + 1
    for i = presetCount + 1, #layouts do
        if layouts[i].layoutType == Enum.EditModeLayoutType.Character then
            slot = i
            break
        end
    end
    table.insert(layouts, slot, imported)

    info.layouts      = layouts
    info.activeLayout = slot
    C_EditMode.SaveLayouts(info)
    C_EditMode.SetActiveLayout(slot)
    return true
end

-------------------------------------------------------------------------------
--  Import Popup
-------------------------------------------------------------------------------
-- opts: confirmLabel (button text), rawPaste (no paste absorber; for short multi-line text), keep (a
-- key, with rawPaste: the popup is built once for that key and shown again with an empty box; its
-- title, subtitle, label and callback are the first call's), outsidePanel (true: not opened from the
-- settings window, so it stays when combat closes that window).
local keptImportPopups = {}
function EllesmereUI:ShowImportPopup(onImport, title, subtitle, opts)
    opts = opts or {}
    local key = opts.rawPaste and opts.keep
    local kept = key and keptImportPopups[key]
    local dimmer, editBox
    if kept then
        dimmer, editBox = kept.dimmer, kept.editBox
        editBox:SetText("")
    else
        dimmer, editBox = BuildStringPopup(
            title or "Import Profile",
            subtitle or "Paste an EllesmereUI profile string below",
            false,
            function(str) if onImport then onImport(str) end end,
            opts.confirmLabel or "Import", opts.rawPaste)
        if key then keptImportPopups[key] = { dimmer = dimmer, editBox = editBox } end
    end

    EllesmereUI._MarkPanelPrompt(dimmer, opts)
    dimmer:Show()
    C_Timer.After(0.05, function() editBox:SetFocus() end)
end

-------------------------------------------------------------------------------
--  Wago UI Packs API
--  ExportProfile and ImportProfile already exist above with the right
--  signatures. The functions below fill in the rest of the spec:
--  https://github.com/methodgg/Wago-Creator-UI/blob/main/
--  WagoUI_Libraries/LibAddonProfiles/ImplementationGuide.lua
-------------------------------------------------------------------------------
function EllesmereUI.DecodeProfileString(profileString)
    local payload = EllesmereUI.DecodeImportString(profileString)
    return payload and payload.data or nil
end

function EllesmereUI.SetProfile(profileKey)
    EllesmereUI.SwitchProfile(profileKey)
end

function EllesmereUI.GetProfileKeys()
    local _, profiles = EllesmereUI.GetProfileList()
    local keys = {}
    if profiles then
        for k in pairs(profiles) do keys[k] = true end
    end
    return keys
end

function EllesmereUI.GetProfileAssignments()
    return nil
end

function EllesmereUI.GetCurrentProfileKey()
    return EllesmereUI.GetActiveProfileName()
end

function EllesmereUI.OpenConfig()
    if not InCombatLockdown() then EllesmereUI:Show() end
end

function EllesmereUI.CloseConfig()
    EllesmereUI:Hide()
end

-------------------------------------------------------------------------------
--  Interactive Import API (separate from the silent ImportProfile above; the
--  Wago path keeps calling ImportProfile unchanged).
--
--  A partner addon hands over an import string and the USER completes the
--  import through the normal options import flow: UI-scale prompt, per-module
--  selection page, profile name, final Import click. Contract:
--    * callback(true)  -- the user completed the final Import step. The forced
--      reload is SUPPRESSED and the options panel closes: the CALLER now owns
--      the ReloadUI() at the end of its own install flow. (The imported-but-
--      not-yet-reloaded state is the same one the silent Wago path has always
--      produced.)
--    * callback(false) -- the user closed the options panel without importing,
--      the string failed to decode, or a silent ImportProfile call replaced
--      the session. Tab switches inside the panel do NOT decline (the user
--      can navigate back and resume), and a combat auto-close keeps the
--      session alive to resume when the panel reopens.
--    * The callback may never fire if the player reloads or logs out with the
--      session open -- callers must not hard-block waiting on it.
--  One session at a time: a second call while one is live fails fast.
--
--  opts: importString (required), profileName (optional prefill for the name
--  box), source (optional display name of the caller), callback (optional).
--  Returns true, or false + reason when the call could not start a session.
-------------------------------------------------------------------------------
function EllesmereUI.ImportProfileInteractive(opts)
    if type(opts) ~= "table" or type(opts.importString) ~= "string"
        or opts.importString == "" then
        return false, "invalid arguments"
    end
    if InCombatLockdown() then return false, "in combat" end
    local existing = EllesmereUI._apiImportSession
    if existing and existing.state ~= "done" then
        return false, "an interactive import is already pending"
    end

    -- First-open split (see _SplitFirstOpen): on the session's first open the
    -- navigation below only LOADS and the panel builds next frame, so the
    -- Profiles page -- and with it _ProfilesConsumeApiImport -- does not exist
    -- yet. Re-run the whole call next frame instead; the session is not created
    -- until then, so the re-entry is not blocked as "already pending".
    if EllesmereUI:_SplitFirstOpen(function()
        EllesmereUI.ImportProfileInteractive(opts)
    end) then return true end

    EllesmereUI._apiImportSession = {
        str      = opts.importString,
        name     = type(opts.profileName) == "string" and opts.profileName or nil,
        source   = type(opts.source) == "string" and opts.source or nil,
        callback = type(opts.callback) == "function" and opts.callback or nil,
        state    = "pending",   -- pending -> active (import page up) -> done
    }
    -- Land on the Profiles page (opens the panel if needed). The page builder registers
    -- _ProfilesConsumeApiImport when it builds -- either during this navigation or from
    -- an earlier cached visit -- so after navigating, enter the import flow through the
    -- CURRENT build's registered entry. Never force a rebuild here: a rebuild
    -- mid-consume orphans the async decode's continuation on destroyed page frames.
    EllesmereUI:NavigateToElementSettings("_EUIProfiles", "Profiles")
    EllesmereUI._EnsureApiImportCloseHook()
    if EllesmereUI._ProfilesConsumeApiImport then
        EllesmereUI._ProfilesConsumeApiImport()
    end
    return true
end

--- Fire the session callback exactly once and clear the session. pcall'd so a
--- partner error can never break the import flow that invoked it.
function EllesmereUI._FinishApiImportSession(accepted)
    local s = EllesmereUI._apiImportSession
    if not s or s.state == "done" then return end
    s.state = "done"
    EllesmereUI._apiImportSession = nil
    if s.callback then pcall(s.callback, accepted and true or false) end
end

--- Decline-on-close: closing the options panel with a live session counts as
--- "no". Installed once on the main frame (ours, so HookScript is safe); the
--- success path finishes the session BEFORE hiding the panel, so this handler
--- only ever fires for genuine user closes.
do
    local hooked = false
    function EllesmereUI._EnsureApiImportCloseHook()
        if hooked then return end
        local mf = EllesmereUI._mainFrame
        if not mf then return end  -- panel not built yet; consumer retries
        hooked = true
        mf:HookScript("OnHide", function()
            local s = EllesmereUI._apiImportSession
            if not s or s.state == "done" then return end
            -- Combat auto-close is not a decision: keep the session so it
            -- resumes when the panel reopens out of combat.
            if InCombatLockdown() then return end
            EllesmereUI._FinishApiImportSession(false)
            -- Clear the stale import page out of the cached Profiles wrapper
            -- so reopening the panel shows the normal Profiles view.
            if EllesmereUI._ProfilesResetToMain then pcall(EllesmereUI._ProfilesResetToMain) end
        end)
    end
end

-------------------------------------------------------------------------------
--  Silent partner-installer import (public API, additive)
--
--  Ports a creator's export string EXACTLY for installer addons that own the
--  whole setup (no EUI dialogs); the interactive dialog flow is untouched.
--  Fonts, custom colors, accent, CDM spell layouts, overrides, the
--  window/tooltip skin bundle and UI scale all apply as carried (presence is
--  consent), so the recipient lands on the creator's complete look.
--
--  opts:
--    importString  (required) the creator's export string.
--    profileName   (required) target profile name.
--    disableAddons (optional) suite child FOLDER names the pack replaces with
--                  external addons. Strips them from the payload (addon blobs
--                  incl. hosted sub-modules; CDM spell layouts if the CDM
--                  module is listed; the window/tooltip skin bundle if the skin
--                  module is listed); filters cross-module layout relationships
--                  down to kept modules so no anchor or size-match edge can
--                  reference a module that will have no frames; after a
--                  successful import disables those folders and ENABLES every
--                  other suite child (authoritative list -- children added after
--                  a pack shipped enable by default), recording the bags choice
--                  so the bag-addon auto-disable respects the pack's
--                  composition. The shared-services shim and the parent addon
--                  are load-bearing for every child and are never disabled.
--    cleanSlate    (default true) delete an existing profile of the same name
--                  first: importing onto an existing name inherits its
--                  name-keyed external buckets (CDM spell store, spec
--                  assignments, sync targets), and DeleteProfile is the one
--                  path that purges them all.
--    applyUIScale  (default true) false strips the string's UI scale so the
--                  user keeps their own.
--    autoAssignSpecs (default false) true keeps the exporter's spec->profile
--                  assignments; headless presence would apply them, so
--                  installers opt in deliberately.
--
--  Returns ok, err. NEVER reloads: the caller owns the ReloadUI at the end of
--  its own flow (addon enable/disable state also only applies then).
-------------------------------------------------------------------------------
function EllesmereUI.ImportProfileSilent(opts)
    if type(opts) ~= "table" or type(opts.importString) ~= "string"
        or opts.importString == "" then
        return false, "invalid arguments"
    end
    if type(opts.profileName) ~= "string" or opts.profileName == "" then
        return false, "profileName is required"
    end
    if InCombatLockdown() then return false, "in combat" end
    local profileName = opts.profileName

    -- Decode once and hand ImportProfile the TABLE. Never re-encode a decoded
    -- payload: a serializer round trip is not identity on decoded content.
    local payload = EllesmereUI.DecodeImportString(opts.importString)
    if type(payload) ~= "table" or type(payload.data) ~= "table" then
        return false, "could not decode import string"
    end
    -- ImportProfile refuses these too, but only after the clean slate below.
    if payload.type ~= "full" then return false, NoProfileReason(payload) end

    -- Normalize + guard the disable set.
    local disable
    if type(opts.disableAddons) == "table" then
        disable = {}
        for _, folder in ipairs(opts.disableAddons) do
            if type(folder) == "string" then disable[folder] = true end
        end
        disable["EllesmereUI"] = nil
    end

    if disable then
        -- Partition profile-data modules into stripped vs kept (canonical keys,
        -- matching the payload), resolving hosted sub-modules through their host addon.
        local keepCanon, stripCanon = {}, {}
        for _, e in ipairs(ADDON_DB_MAP) do
            local canon = FOLDER_TO_CANON[e.folder] or e.folder
            if disable[e.folder] or (e.hostAddon and disable[e.hostAddon]) then
                stripCanon[canon] = true
            else
                keepCanon[canon] = true
            end
        end
        if payload.data.addons then
            for canon in pairs(stripCanon) do
                payload.data.addons[canon] = nil
            end
        end
        -- CDM spell layouts live outside the addon blob.
        if disable["EllesmereUICooldownManager"] then
            payload.data.cdmSpells = nil
        end
        -- The account-global window/tooltip skin bundle and the settings on the
        -- profile root belong to the skin module; a pack that replaces it must
        -- not apply them.
        if disable["EllesmereUIBlizzardSkin"] then
            EllesmereUI.PayloadPickSkins(payload.data, false)
            payload.data.blizzSkinGlobals      = nil
            payload.data.applyBlizzSkinGlobals = nil
        end
        -- Keep only layout relationships whose endpoints both survive: the
        -- same per-element filter the import dialog applies on deselection.
        local ul = payload.data.unlockLayout
        if ul then
            local meta = payload.data.unlockLayoutMeta
            local k2f = EllesmereUI.BuildImportKeyToFolder(ul, meta and meta.keyToFolder)
            payload.data.unlockLayout = EllesmereUI.FilterLayoutToFolders(ul, keepCanon, k2f)
        end
    end
    -- Meta is transport-only; never let it persist into the profile.
    payload.data.unlockLayoutMeta = nil

    if opts.applyUIScale == false then
        payload.data.uiScale      = nil
        payload.data.applyUIScale = nil
    end
    if not opts.autoAssignSpecs then
        payload.data.assignedSpecs = nil
    end

    -- Clean slate (see doc block above).
    if opts.cleanSlate ~= false then
        local db = GetProfilesDB()
        if db.profiles and db.profiles[profileName] then
            -- Automatic backup of the profile about to be replaced; the
            -- import below then no longer finds the name (no second one).
            EllesmereUI.ProfileBackup_Take("import", nil, "profile", profileName)
            EllesmereUI.DeleteProfile(profileName)
        end
    end

    local ok, err, status = EllesmereUI.ImportProfile(payload, profileName)
    if not ok then return false, err end

    -- Apply the pack's folder composition (takes effect at the caller's
    -- reload). Enabling sweeps the whole suite so children added after a
    -- pack shipped default ON instead of ending up in neither set.
    if disable and C_AddOns and C_AddOns.EnableAddOn then
        local exists = C_AddOns.DoesAddOnExist
        local seen = {}
        local function apply(folder)
            if seen[folder] then return end
            seen[folder] = true
            if exists and not exists(folder) then return end
            if disable[folder] then
                C_AddOns.DisableAddOn(folder)
            else
                C_AddOns.EnableAddOn(folder)
            end
        end
        for _, e in ipairs(ADDON_DB_MAP) do
            apply(e.hostAddon or e.folder)
        end
        -- The pack made the bags decision; keep the bag-addon auto-disable
        -- from overriding it later.
        if EllesmereUIDB then EllesmereUIDB.bagsUserChosen = true end
    end

    return true, nil, status
end

-------------------------------------------------------------------------------
--  External installer registration
--  A partner installer that owns the whole first-run experience calls this at
--  its ADDON_LOADED (every session). While registered, the suite's own
--  first-run setup wizard (EllesmereUI_SetupWizard.lua) stays silent -- its
--  reload-handshake flag still arms, so first-run popups stay quiet until the
--  installer's import completes (the import stamps first-install state and
--  settles the wizard). Fail-open: if the installer never imports, the wizard
--  returns on a later login without a registration.
-------------------------------------------------------------------------------
function EllesmereUI.RegisterExternalInstaller(displayName)
    EllesmereUI._externalInstaller = (type(displayName) == "string" and displayName ~= "")
        and displayName or true
end

