if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_ClickCast.lua
--  Click-casting: per-spec bindings + global target/menu/macro defaults.
--  Two paths: (1) Frame-based -- WrapScript OnEnter/OnLeave sets keyboard
--  bindings via SetBindingClick; clicks use direct attribute setting.
--  (2) Hovercast -- persistent bindings on a dedicated secure button
--  targeting @mouseover, friend/harm filtered via macro conditionals.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
-- The options page pool's table (EllesmereUI_PixelPerfect.lua makes it; the
-- options addon fills it in place): read through this file local, never the
-- public slot.
local POOL = EllesmereUI._Pool

local pairs        = pairs
local ipairs       = ipairs
local tinsert      = table.insert
local tremove      = table.remove
local wipe         = wipe
local format       = string.format
local tostring     = tostring
local type         = type
local floor        = math.floor
local max          = math.max
local CreateFrame  = CreateFrame
local InCombatLockdown = InCombatLockdown
local IsInGroup        = IsInGroup
local IsInRaid         = IsInRaid
local IsInInstance     = IsInInstance
local IsShiftKeyDown   = IsShiftKeyDown
local IsControlKeyDown = IsControlKeyDown
local IsAltKeyDown     = IsAltKeyDown
local C_Spell      = C_Spell
local C_SpellBook  = C_SpellBook
local C_Timer      = C_Timer
local GetMacroInfo = GetMacroInfo
local GetMacroBody = GetMacroBody
local GetMacroIndexByName = GetMacroIndexByName
local GetNumMacros = GetNumMacros
local MAX_ACCOUNT_MACROS = Constants.MacroConsts.MAX_ACCOUNT_MACROS

-------------------------------------------------------------------------------
--  Constants
-------------------------------------------------------------------------------
local MODIFIER_KEYS = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true,
    LALT = true, RALT = true, LMETA = true, RMETA = true,
}

local MOUSE_BUTTON_MAP = {
    LeftButton   = "BUTTON1",
    RightButton  = "BUTTON2",
    MiddleButton = "BUTTON3",
    Button4      = "BUTTON4",
    Button5      = "BUTTON5",
}

local ACTION_ICONS = {
    target  = 132212,
    menu    = 5341597,
    macro   = 134400,
    dispel  = 135894,   -- Dispel Magic icon
    external = 135966,  -- Blessing of Sacrifice icon
}

-- Dispel spells by class (friendly dispels only). One entry per spec that has a
-- distinct spell; ClassPresetSpells drops the ones this character has not got
-- before they reach the macro.
local DISPEL_SPELLS = {
    { id = 527,    name = "Purify",        class = "PRIEST" },  -- Disc & Holy
    { id = 213634, name = "Purify Disease", class = "PRIEST" }, -- Shadow
    { id = 115450, name = "Detox",         class = "MONK" },  -- Mistweaver
    { id = 218164, name = "Detox",         class = "MONK" },  -- Brewmaster & Windwalker
    { id = 4987,   name = "Cleanse",       class = "PALADIN" },  -- Holy
    { id = 213644, name = "Cleanse Toxins", class = "PALADIN" }, -- Prot & Ret (Cleanse is Holy-only)
    { id = 88423,  name = "Nature's Cure", class = "DRUID" },  -- Resto
    { id = 2782,   name = "Remove Corruption", class = "DRUID" }, -- Guardian, Feral & Balance
    { id = 77130,  name = "Purify Spirit", class = "SHAMAN" },  -- Resto
    { id = 51886,  name = "Cleanse Spirit", class = "SHAMAN" }, -- Ele & Enh
    { id = 360823, name = "Naturalize",    class = "EVOKER" },  -- Pres
    { id = 365585, name = "Expunge",       class = "EVOKER" },  -- Aug & Dev
    { id = 89808,  name = "Singe Magic",   class = "WARLOCK", pet = true }, -- Imp
    { id = 475,    name = "Remove Curse",  class = "MAGE" },  -- All specs (Curse only)
}

-- External defensive spells by class
local EXTERNAL_SPELLS = {
    { id = 33206,  name = "Pain Suppression",      class = "PRIEST" },  -- Disc
    { id = 47788,  name = "Guardian Spirit",        class = "PRIEST" },  -- Holy
    { id = 102342, name = "Ironbark",              class = "DRUID" },  -- Resto
    { id = 6940,   name = "Blessing of Sacrifice",  class = "PALADIN" },
    { id = 357170, name = "Time Dilation",          class = "EVOKER" },  -- Pres
    { id = 116849, name = "Life Cocoon",            class = "MONK" },  -- Mistweaver
}

-- This class's preset entries, narrowed to what the character can cast. A /cast
-- line naming a spell they have not got matches its condition and then casts
-- nothing, eating the fallback the next line was there to be, so an unavailable
-- entry has to be dropped rather than ordered last. Empty falls back to the
-- unfiltered list: the book can lag the first apply at login, so "nothing
-- available" is as likely stale as true, and an all-unknown list shadows
-- nothing anyway. Singe Magic is exempt -- the pet book holds only the
-- summoned demon's spells.
local function ClassPresetSpells(spellList, class)
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local canCheck = C_SpellBook.IsSpellInSpellBook and bank
    local usable, all = {}, {}
    for _, sp in ipairs(spellList) do
        if sp.class == class then
            all[#all + 1] = sp
            if sp.pet or not canCheck or C_SpellBook.IsSpellInSpellBook(sp.id, bank, true) then
                usable[#usable + 1] = sp
            end
        end
    end
    return #usable > 0 and usable or all
end

-- The dispels the Dispels key casts: this class's preset entries, and on WoW
-- Forever only the first of them (see the Forever list below). The list is a
-- fresh table per call, so it is cut in place.
local function DispelPresetSpells(class)
    local list = ClassPresetSpells(DISPEL_SPELLS, class)
    if EllesmereUI.IS_FOREVER then
        for i = #list, 2, -1 do list[i] = nil end
    end
    return list
end

-- Resurrection spells by class: single (ooc), group (ooc), battle (combat)
local REZ_BY_CLASS = {
    PRIEST      = { single = 2006,   group = 212036 },
    PALADIN     = { single = 7328,   group = 212056, battle = 391054 },
    SHAMAN      = { single = 2008,   group = 212048 },
    DRUID       = { single = 50769,  group = 212040, battle = 20484 },
    MONK        = { single = 115178, group = 212051 },
    EVOKER      = { single = 361227, group = 361178 },
    DEATHKNIGHT = { battle = 61999 },
    WARLOCK     = { battle = 20707 },
}

-- Combat rez items, best first: a class with no battle rez falls back to the
-- first one carried (Dynamic Rez and Smart Rez). Emergency Soul Link, both
-- crafted ranks (the higher one casts faster).
local REZ_ITEMS = { 269586, 248486 }

-- WoW Forever: the vanilla spells. An entry's alts are its higher ranks and a
-- rez slot lists every rank ID, rank 1 first; /cast by name casts the highest
-- rank the character knows. Each class's dispels are in priority order and the
-- Dispels key casts only the first one the character knows (DispelPresetSpells):
-- a dispel casts even with nothing to remove and starts the GCD, so a later line
-- could never fire (the others can be bound as spell bindings). Paladin is the
-- only class with an external, and there is no group rez, no Warlock entry and
-- no combat rez item.
if EllesmereUI.IS_FOREVER then
    DISPEL_SPELLS = {
        { id = 527,   name = "Dispel Magic",        class = "PRIEST", alts = { 988 } },
        { id = 552,   name = "Abolish Disease",     class = "PRIEST" },
        { id = 528,   name = "Cure Disease",        class = "PRIEST" },   -- before Dispel Magic is learned
        { id = 4987,  name = "Cleanse",             class = "PALADIN" },
        { id = 1152,  name = "Purify",              class = "PALADIN" },  -- before Cleanse is learned
        { id = 2782,  name = "Remove Curse",        class = "DRUID" },
        { id = 2893,  name = "Abolish Poison",      class = "DRUID" },
        { id = 8946,  name = "Cure Poison",         class = "DRUID" },    -- before Remove Curse is learned
        { id = 526,   name = "Cure Poison",         class = "SHAMAN" },
        { id = 2870,  name = "Cure Disease",        class = "SHAMAN" },
        { id = 475,   name = "Remove Lesser Curse", class = "MAGE" },
        { id = 19505, name = "Devour Magic",        class = "WARLOCK", pet = true, alts = { 19731, 19734, 19736 } }, -- Felhunter
    }
    EXTERNAL_SPELLS = {
        { id = 6940, name = "Blessing of Sacrifice",  class = "PALADIN", alts = { 20729 } },
        { id = 1022, name = "Blessing of Protection", class = "PALADIN", alts = { 5599, 10278 } },
    }
    REZ_BY_CLASS = {
        PRIEST  = { single = { 2006, 2010, 10880, 10881, 20770 } },
        PALADIN = { single = { 7328, 10322, 10324, 20772, 20773 } },
        SHAMAN  = { single = { 2008, 20609, 20610, 20776, 20777 } },
        DRUID   = { single = { 437138, 1237948, 1237949, 1237950, 1237951 },  -- Revive
                    battle = { 20484, 20739, 20742, 20747, 20748 } },
    }
    REZ_ITEMS = {}
end

-- Every rez spell ID across all classes; exempt from the exists/nodead corpse
-- filter in macro building (corpses are a rez's only valid target). A kit slot
-- holds one spell ID or a list of rank IDs.
local REZ_SPELL_IDS = {}
for _, kit in pairs(REZ_BY_CLASS) do
    for _, slot in pairs(kit) do
        if type(slot) == "table" then
            for _, sid in ipairs(slot) do REZ_SPELL_IDS[sid] = true end
        else
            REZ_SPELL_IDS[slot] = true
        end
    end
end

-- Union of every dispel/external/rez spell ID, alternate ranks included
-- (exposed as ns.CC_PRESET_SPELL_IDS)
local PRESET_SPELL_IDS = {}
for _, list in ipairs({ DISPEL_SPELLS, EXTERNAL_SPELLS }) do
    for _, s in ipairs(list) do
        PRESET_SPELL_IDS[s.id] = true
        if s.alts then
            for _, alt in ipairs(s.alts) do PRESET_SPELL_IDS[alt] = true end
        end
    end
end
for sid in pairs(REZ_SPELL_IDS) do PRESET_SPELL_IDS[sid] = true end
ns.CC_PRESET_SPELL_IDS = PRESET_SPELL_IDS

-- True when a binding is a rez spell (by stored ID, with a name fallback for
-- legacy bindings saved before IDs were stored). Fallback name lookup is cached
-- ONCE: per-binding/per-frame GetSpellName calls during the login enable-flush
-- multiply into thousands (40+ frames x many bindings), and the enable-flush is
-- a SINGLE synchronous execution shared by every module, so this can trip the
-- "script ran too long" watchdog on /reload.
local _rezNames
local function RezNameSet()
    if _rezNames then return _rezNames end
    if not (C_Spell and C_Spell.GetSpellName) then return nil end
    local set, resolved = {}, false
    for sid in pairs(REZ_SPELL_IDS) do
        local n = C_Spell.GetSpellName(sid)
        if n then set[n] = true; resolved = true end
    end
    -- Only latch the cache once something resolved: spell data can be cold this
    -- early in login, and freezing an empty set would break the fallback for good.
    if resolved then _rezNames = set end
    return set
end

local function IsRezSpellBinding(binding)
    if type(binding.spellID) == "number" and REZ_SPELL_IDS[binding.spellID] then
        return true
    end
    local bn = binding.spell
    if type(bn) == "string" then
        local names = RezNameSet()
        return names ~= nil and names[bn] == true
    end
    return false
end

local KEY_DISPLAY = {
    BUTTON1 = "Left Click",  BUTTON2 = "Right Click", BUTTON3 = "Middle Click",
    BUTTON4 = "Mouse 4",     BUTTON5 = "Mouse 5",
    MOUSEWHEELUP = "Wheel Up", MOUSEWHEELDOWN = "Wheel Down",
}

-------------------------------------------------------------------------------
--  State
-------------------------------------------------------------------------------
local header           = nil   -- SecureHandlerStateTemplate (frame bindings + eui_cc driver)
local bindProxy          = nil   -- SecureActionButtonTemplate (unnamed frame fallback)
local globalBtn        = nil   -- SecureActionButtonTemplate (hovercast bindings)
local registeredFrames = {}
local ownedFrames      = {}
-- Captures each frame's native left-click target attributes (type1, the *type1 wildcard
-- and its macrotext) on first register, so DoUnregisterFrame restores them exactly: our
-- own unit buttons get back what EllesmereUI.SetLeftClickTarget gave them, another
-- addon's frame whatever it had. Weak-keyed so dead frames drop out.
local originalTargetAttrs = setmetatable({}, { __mode = "k" })
local regQueue         = {}
local unregQueue       = {}
local pendingApply     = false
local lastRosterCtx    = nil  -- content gate: last context a roster update saw
local ccInitialized    = false
local ccEventFrame     = nil
local lastBindingCount = 0
local lastHoverCount   = 0
local wheelBound       = false -- an active binding is on the mouse wheel
local pendingSetEnabled = nil  -- deferred CC_SetEnabled value when toggled in combat

-------------------------------------------------------------------------------
--  Data access
-------------------------------------------------------------------------------
local function GetClickCastDB()
    local db = ns.db
    if not db then return nil end
    if not db.sv.clickCast then
        db.sv.clickCast = {
            enabled    = false,
            allFrames  = true,
            downClick  = true,
            specs      = {},
            globals    = {
                { key = "BUTTON1",  type = "target",   enabled = true },
                { key = "BUTTON2",  type = "menu",     enabled = true },
                { type = "dispel",   enabled = true },
                { type = "dynamicrez", enabled = true },
                { type = "external", enabled = true },
                { type = "trinket1", enabled = true },
                { type = "trinket2", enabled = true },
            },
        }
    end
    local cc = db.sv.clickCast
    return cc
end

-- For EllesmereUI._RunConflictCheck: true while the click-cast conflict popup is
-- unanswered (CC_Init sets cliqueAsk).
_G._ERF_ClickCastChoicePending = function()
    local cc = GetClickCastDB()
    return (cc and cc.cliqueAsk) or false
end

-- The player's answer; turning click-casting on takes effect with the caller's reload.
_G._ERF_ChooseClickCast = function(useHoverCast)
    local cc = GetClickCastDB()
    if not cc then return end
    cc.cliqueAsk = nil
    cc.enabled = useHoverCast
end

-- The namespaced lookups (the legacy globals are not registered on WoW
-- Forever). A spec-less character answers id 0 there; that is "no spec".
local function GetCurrentSpecID()
    local idx = C_SpecializationInfo.GetSpecialization()
    local id = idx and (C_SpecializationInfo.GetSpecializationInfo(idx))
    return (id and id ~= 0) and id or nil
end
local function GetCurrentSpecName()
    if not GetCurrentSpecID() then return "No Spec" end
    local _, n = C_SpecializationInfo.GetSpecializationInfo(C_SpecializationInfo.GetSpecialization())
    return n or "No Spec"
end
local function GetCurrentSpecIcon()
    local idx = GetCurrentSpecID() and C_SpecializationInfo.GetSpecialization()
    if idx then local _, _, _, ic = C_SpecializationInfo.GetSpecializationInfo(idx); return ic end
    return nil
end

local function GetSpecBindings(specID)
    local cc = GetClickCastDB()
    if not cc then return {} end
    specID = specID or GetCurrentSpecID()
    if specID and cc.specs[specID] then return cc.specs[specID] end
    return {}
end

local function GetGlobalBindings()
    local cc = GetClickCastDB()
    return cc and cc.globals or {}
end

-- Content gate. binding.groupCtx is the set of contexts a binding is active in.
-- In a context that is switched off the binding is never applied so the key falls
-- through to whatever the player normally has bound.
local CC_CTX_ORDER = { "solo", "party", "raid", "pvp" }

local function CtxEnabled(binding, ctx)
    local set = binding.groupCtx
    if not set then return true end
    return set[ctx] == true
end

-- The context the player is in right now.
local function CurrentCtx()
    local _, instType = IsInInstance()
    if instType == "pvp" or instType == "arena" then return "pvp" end
    if IsInRaid() then return "raid" end
    if IsInGroup() then return "party" end
    return "solo"
end

-- True when a binding's content gate matches the context the player is in now.
local function MatchesGroupCtx(binding)
    return CtxEnabled(binding, CurrentCtx())
end

-- Hovercast mode. binding.hovercast is:
--   false / nil -> frame clicks only (attributes live on the unit frames)
--   true        -> the global @mouseover override button only
--   "both"      -> applied through BOTH paths
local function IsHoverBinding(binding)
    return binding.hovercast and true or false
end
local function IsFrameBinding(binding)
    return (not binding.hovercast) or binding.hovercast == "both"
end

function ns.CC_GetBindingUnitType(binding)
    local friendly, enemy = binding.hoverFriendly, binding.hoverEnemy
    if friendly == false and enemy == false then return "none" end
    -- The Friendly checkbox is default-on in the UI, so an omitted value is
    -- friendly unless Enemy is explicitly enabled as well. Enemy is opt-in.
    friendly = friendly ~= false
    enemy = enemy == true
    if friendly and not enemy then return "friendly" end
    if enemy and not friendly then return "harmful" end
    return "both"
end

-- Two spell bindings may share a key when their existing Friendly/Enemy
-- checkboxes select opposite reactions. Combine those branches into one macro.
local function IsReactionBinding(binding)
    return binding and (binding.type == "spell" or binding.type == "item"
        or (binding.type == "macro" and binding.hovercast))
end

local function IsBindingActive(binding)
    return binding.enabled ~= false
        and (not IsReactionBinding(binding) or ns.CC_GetBindingUnitType(binding) ~= "none")
end

-- A spell binding the character cannot cast right now (the other options of a
-- choice node, a talent swapped out, a loadout without it) stays saved -- the
-- next loadout may bring it back -- but it cannot own a key against a spell
-- they do have, raises no conflict warning, and its tile dims. Pet-book spells
-- read as unknown from the player book, so the preset pet spells are exempt,
-- and a binding with no stored id cannot be judged, so it counts as known.
local PET_SPELL_IDS = {}
for _, sp in ipairs(DISPEL_SPELLS) do
    if sp.pet then
        PET_SPELL_IDS[sp.id] = true
        if sp.alts then
            for _, alt in ipairs(sp.alts) do PET_SPELL_IDS[alt] = true end
        end
    end
end

local function IsSpellIDKnown(id)
    if type(id) ~= "number" or id <= 0 or PET_SPELL_IDS[id] then return true end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if not (C_SpellBook.IsSpellInSpellBook and bank) then return true end
    if C_SpellBook.IsSpellInSpellBook(id, bank, true) then return true end
    -- The saved id may be an override of a base spell the book lists instead.
    local baseId = C_Spell.GetBaseSpell and C_Spell.GetBaseSpell(id)
    if type(baseId) == "number" and baseId > 0 and baseId ~= id then
        return C_SpellBook.IsSpellInSpellBook(baseId, bank, true) and true or false
    end
    return false
end

local function IsBindingKnown(binding)
    if not binding then return false end
    if binding.type == "spell" then
        if IsSpellIDKnown(binding.spellID) then return true end
        return binding.harmfulSpellID ~= nil and IsSpellIDKnown(binding.harmfulSpellID)
    elseif binding.type == "reaction" then
        return IsBindingKnown(binding.friendlyAction) or IsBindingKnown(binding.harmfulAction)
    end
    return true
end

function ns.CC_AreComplementaryReactionBindings(a, b)
    if not IsReactionBinding(a) or not IsReactionBinding(b)
        or a.key ~= b.key or a.harmfulSpell or b.harmfulSpell then return false end
    if not ((a.type == "spell" and (b.type == "spell" or b.type == "item"))
        or (a.type == "item" and b.type == "spell")) then return false end
    if not ((IsFrameBinding(a) and IsFrameBinding(b))
        or (IsHoverBinding(a) and IsHoverBinding(b)))
        or (a.oocOnly or false) ~= (b.oocOnly or false) then return false end
    local aReaction, bReaction = ns.CC_GetBindingUnitType(a), ns.CC_GetBindingUnitType(b)
    return (aReaction == "friendly" and bReaction == "harmful")
        or (aReaction == "harmful" and bReaction == "friendly")
end

function ns.CC_AreComplementarySpellBindings(a, b)
    if not a or not b or a.type ~= "spell" or b.type ~= "spell" then return false end
    return ns.CC_AreComplementaryReactionBindings(a, b)
end

function ns.CC_MergeComplementarySpellBindings(bindings)
    local result = {}
    for _, binding in ipairs(bindings) do
        local merged = false
        for i, previous in ipairs(result) do
            if ns.CC_AreComplementarySpellBindings(previous, binding) then
                local friendly = ns.CC_GetBindingUnitType(previous) == "friendly" and previous or binding
                local harmful = friendly == previous and binding or previous
                local combined = {}
                for key, value in pairs(friendly) do combined[key] = value end
                combined.harmfulSpell = harmful.spell
                combined.harmfulSpellID = harmful.spellID
                combined.harmfulIcon = harmful.icon
                combined.harmfulRankPinned = harmful.rankPinned
                combined.hoverFriendly = true
                combined.hoverEnemy = true
                combined.smartRez = friendly.smartRez or harmful.smartRez
                result[i] = combined
                merged = true
                break
            end
        end
        if not merged then result[#result + 1] = binding end
    end
    return result
end

-- A spell and an equipped item can safely share a complementary reaction key by
-- becoming one macro. Custom macro bodies remain separate because their actions
-- cannot be safely nested behind a reaction conditional.
function ns.CC_MergeComplementaryItemSpellBindings(bindings)
    local result = {}
    for _, binding in ipairs(bindings) do
        local merged = false
        for i, previous in ipairs(result) do
            if ns.CC_AreComplementaryReactionBindings(previous, binding)
                and previous.type ~= binding.type then
                local friendly = ns.CC_GetBindingUnitType(previous) == "friendly" and previous or binding
                local harmful = friendly == previous and binding or previous
                local spell = friendly.type == "spell" and friendly or harmful
                result[i] = {
                    type = "reaction",
                    key = friendly.key,
                    hovercast = friendly.hovercast,
                    oocOnly = friendly.oocOnly,
                    friendlyAction = friendly,
                    harmfulAction = harmful,
                    smartRez = friendly.smartRez or harmful.smartRez,
                    spell = spell.spell,
                    spellID = spell.spellID,
                }
                merged = true
                break
            end
        end
        if not merged then result[#result + 1] = binding end
    end
    return result
end

-- A binding configured for both dispatch paths must participate in each path's
-- merge/conflict resolution separately. This is only a runtime projection: the
-- saved binding remains a single entry in the editor.
local function ExpandBothPathBindings(bindings)
    local result = {}
    for _, binding in ipairs(bindings) do
        if binding.hovercast == "both" then
            local frameBinding, hoverBinding = {}, {}
            for key, value in pairs(binding) do
                frameBinding[key] = value
                hoverBinding[key] = value
            end
            frameBinding.hovercast = false
            hoverBinding.hovercast = true
            result[#result + 1] = frameBinding
            result[#result + 1] = hoverBinding
        else
            result[#result + 1] = binding
        end
    end
    return result
end

-- A warning may remain for two same-reaction bindings, but only one secure
-- action can own a key. Mergeable opposite-reaction spell/item pairs have
-- already become one macro; any remaining same-key action would overwrite the
-- secure attribute, so keep the first resolved action so a later conflict
-- cannot overwrite a valid complementary spell pair. The one exception: a
-- spell the character has not got casts nothing, so a same-key action they do
-- have takes the key off it.
function ns.CC_FilterConflictingBindings(bindings)
    local result = {}
    for _, binding in ipairs(bindings) do
        local conflicts = false
        for i, previous in ipairs(result) do
            if binding.key == previous.key
                and ((IsFrameBinding(binding) and IsFrameBinding(previous))
                    or (IsHoverBinding(binding) and IsHoverBinding(previous))) then
                conflicts = true
                if not IsBindingKnown(previous) and IsBindingKnown(binding) then
                    result[i] = binding
                end
                break
            end
        end
        if not conflicts then result[#result + 1] = binding end
    end
    return result
end

-- Merges globals + current spec (spec wins key conflicts, unless the spec
-- spell is one the character has not got: the global then competes for the key
-- and the conflict filter hands it over); only enabled bindings; gated on the
-- master enable toggle.
local function GetActiveBindings()
    local cc = GetClickCastDB()
    if not cc or not cc.enabled then return {} end
    local result, usedKeys, specBindings = {}, {}, {}
    for _, b in ipairs(GetSpecBindings()) do
        if IsBindingActive(b) and b.key and MatchesGroupCtx(b) then
            result[#result + 1] = b
            specBindings[#specBindings + 1] = b
            if IsBindingKnown(b) then usedKeys[b.key] = true end
        end
    end
    for _, b in ipairs(cc.globals) do
        local keepGlobal = not usedKeys[b.key]
        if not keepGlobal then
            for _, specBinding in ipairs(specBindings) do
                if ns.CC_AreComplementaryReactionBindings(specBinding, b) then
                    keepGlobal = true
                    break
                end
            end
        end
        if IsBindingActive(b) and b.key and keepGlobal and MatchesGroupCtx(b) then
            result[#result + 1] = b
        end
    end
    result = ExpandBothPathBindings(result)
    result = ns.CC_MergeComplementarySpellBindings(result)
    result = ns.CC_MergeComplementaryItemSpellBindings(result)
    return ns.CC_FilterConflictingBindings(result)
end

-- Talent and loadout swaps change which saved spells the character has got,
-- and SPELLS_CHANGED is their edge (it also fires on every zone-in and spell
-- learn). Only the known/unknown pattern of the enabled spell bindings decides
-- a key, so an event that leaves the pattern as applied re-applies nothing,
-- and the event is listened for only while an enabled spell binding (or a
-- warlock's Dispels binding) exists.
local knownSig = ""
local sigParts = {}
local watchCommandDemon = false
local function ComputeKnownSignature()
    watchCommandDemon = false
    local cc = GetClickCastDB()
    if not cc or not cc.enabled then return "" end
    wipe(sigParts)
    local hasDispel = false
    for _, b in ipairs(GetSpecBindings()) do
        if b.key and IsBindingActive(b) then
            if b.type == "spell" then
                sigParts[#sigParts + 1] = IsBindingKnown(b) and "1" or "0"
            elseif b.type == "dispel" then
                hasDispel = true
            end
        end
    end
    for _, b in ipairs(cc.globals) do
        if b.key and IsBindingActive(b) then
            if b.type == "spell" then
                sigParts[#sigParts + 1] = IsBindingKnown(b) and "1" or "0"
            elseif b.type == "dispel" then
                hasDispel = true
            end
        end
    end
    -- The Dispels macro casts Command Demon only while it overrides to Singe Magic.
    if hasDispel and select(2, UnitClass("player")) == "WARLOCK" then
        watchCommandDemon = true
        sigParts[#sigParts + 1] = "|" .. (C_Spell.GetOverrideSpell(119898) or 0)
    end
    -- WoW Forever: the Dispels key casts the first dispel the character knows,
    -- so learning a better one (or the book filling in after login) rebuilds it.
    if hasDispel and EllesmereUI.IS_FOREVER then
        local sp = DispelPresetSpells(select(2, UnitClass("player")))[1]
        sigParts[#sigParts + 1] = "|d" .. (sp and sp.id or 0)
    end
    return table.concat(sigParts)
end

-------------------------------------------------------------------------------
--  Key utilities
-------------------------------------------------------------------------------
local function GetModifierPrefix()
    local p = ""
    if IsAltKeyDown() then p = p .. "ALT-" end
    if IsControlKeyDown() then p = p .. "CTRL-" end
    if IsShiftKeyDown() then p = p .. "SHIFT-" end
    -- Command uses META; the Mac-only API is optional on other platforms.
    if IsMetaKeyDown and IsMetaKeyDown() then p = p .. "META-" end
    return p
end
-- Exposed so the keybind-capture button uses this SAME canonical order (WoW matches
-- bindings/clicks in ALT-CTRL-SHIFT-META order). A non-canonical order silently fails to
-- match on double-modifier binds (single-modifier binds are order-independent).
ns.CC_GetModifierPrefix = GetModifierPrefix

function ns.CC_CaptureKey(rawKey)
    if MODIFIER_KEYS[rawKey] or rawKey == "ESCAPE" or rawKey == "UNKNOWN" then return nil end
    -- Keep the raw casing: some clients send lowercase umlauts and binds must match it.
    local key = MOUSE_BUTTON_MAP[rawKey] or rawKey
    return GetModifierPrefix() .. key
end

-- Parses "ALT-CTRL-SHIFT-KEY": modifiers are peeled from the FRONT as known
-- prefixes (never split on "-") because the key itself can BE "-" (minus key) --
-- splitting on "-" would leave key nil and crash for that bind (or CTRL--).
local function ParseKeyString(keyStr)
    if not keyStr or keyStr == "" then
        return { modifiers = "", key = "", isMouseButton = false, buttonNum = nil, full = keyStr or "" }
    end
    local rest, mods = keyStr, ""
    while true do
        local pre = (rest:sub(1, 4) == "ALT-" and "ALT-")
                 or (rest:sub(1, 5) == "CTRL-" and "CTRL-")
                 or (rest:sub(1, 6) == "SHIFT-" and "SHIFT-")
                 or (rest:sub(1, 5) == "META-" and "META-")
        if pre and #rest > #pre then
            mods = mods .. pre
            rest = rest:sub(#pre + 1)
        else
            break
        end
    end
    local key = rest
    local isMouse = key:match("^BUTTON%d+$") or key == "MOUSEWHEELUP" or key == "MOUSEWHEELDOWN"
    local btnNum = key:match("^BUTTON(%d+)$")
    return { modifiers = mods, key = key, isMouseButton = isMouse ~= nil,
             buttonNum = btnNum and tonumber(btnNum), full = keyStr }
end

function ns.CC_FormatKey(keyStr)
    if not keyStr or keyStr == "" then return "" end
    -- ParseKeyString handles key == "-" (minus key); modifiers is a run of
    -- "MOD-" tokens and never contains a bare "-".
    local parsed = ParseKeyString(keyStr)
    local display = {}
    for m in parsed.modifiers:gmatch("([^-]+)") do
        display[#display + 1] = m == "SHIFT" and "Shift" or m == "CTRL" and "Ctrl" or m == "ALT" and "Alt" or m == "META" and "Cmd" or m
    end
    display[#display + 1] = EllesmereUI.L(KEY_DISPLAY[parsed.key]) or parsed.key
    return table.concat(display, " + ")
end
ns.CC_ParseKeyString = ParseKeyString

-- Native click prefixes omit META, so Command-clicks need virtual buttons.
local function UsesDirectClickAttributes(parsed)
    return parsed.isMouseButton and parsed.buttonNum and parsed.buttonNum <= 5
        and not parsed.modifiers:find("META-", 1, true)
end

local function IsWheelKey(key)
    return key ~= nil and key:find("MOUSEWHEEL", 1, true) ~= nil
end

-- Heals saved keys with non-canonical modifier order (WoW matches ALT-CTRL-SHIFT; other
-- orders silently fail double-modifier binds). Rewrites DB tables in place. Called once
-- at the top of CC_ApplyBindings (load/bind-change/spec-change/ profile-swap only,
-- never per-frame/combat); no-op once canonical -- zero steady-state cost.
local function NormalizeSavedBindingKeys()
    local cc = GetClickCastDB()
    if not cc then return end
    local function canon(b)
        if not b.key or b.key == "" then return end
        local parsed = ParseKeyString(b.key)
        if parsed.modifiers == "" then return end  -- no modifiers -> nothing to reorder
        local p = ""
        if parsed.modifiers:find("ALT-",   1, true) then p = p .. "ALT-"   end
        if parsed.modifiers:find("CTRL-",  1, true) then p = p .. "CTRL-"  end
        if parsed.modifiers:find("SHIFT-", 1, true) then p = p .. "SHIFT-" end
        if parsed.modifiers:find("META-",  1, true) then p = p .. "META-"  end
        local canonical = p .. parsed.key
        if canonical ~= b.key then b.key = canonical end
    end
    if cc.specs then
        for _, list in pairs(cc.specs) do
            if type(list) == "table" then
                for _, b in ipairs(list) do canon(b) end
            end
        end
    end
    if cc.globals then
        for _, b in ipairs(cc.globals) do canon(b) end
    end
end

-------------------------------------------------------------------------------
--  Macro / spell helpers
-------------------------------------------------------------------------------
-- Macrotext: spells wrap @mouseover+friend/harm+nocombat; macros read the saved
-- body (+ optional /stopmacro [combat]). MOUNT_GUARD appends to hovercast
-- conditionals so nothing is cast while mounted or flying. The keys themselves
-- are given back then, and in a vehicle (eui_hover_set, CC_ApplyBindings).
local MOUNT_GUARD = ",nomounted,noflying"

-- Resolves a spell binding to its BASE spell NAME (via stored spellID): casting the
-- base name auto-resolves to whatever talent/hero-talent/proc override is active, while
-- casting the override name directly fails without it. Works for existing and new
-- bindings with no DB rewrite; the binding still DISPLAYS the name the user picked.
local function ResolveCastSpellName(binding)
    local id = binding.spellID
    if type(id) == "number" and id > 0 and C_Spell and C_Spell.GetBaseSpell then
        local baseId = C_Spell.GetBaseSpell(id)
        if type(baseId) == "number" and baseId > 0 and baseId ~= id then
            local n = C_Spell.GetSpellName and C_Spell.GetSpellName(baseId)
            if n then return n end
        end
    end
    return binding.spell
end

local function ResolveHarmfulSpellName(binding)
    local id = binding.harmfulSpellID
    if type(id) == "number" and id > 0 and C_Spell and C_Spell.GetBaseSpell then
        local baseId = C_Spell.GetBaseSpell(id)
        if type(baseId) == "number" and baseId > 0 and baseId ~= id then
            local name = C_Spell.GetSpellName and C_Spell.GetSpellName(baseId)
            if name then return name end
        end
    end
    return binding.harmfulSpell
end

-- WoW Forever spell ranks: /cast by name always casts the highest rank the
-- character knows, so a binding picked from a LOWER rank (binding.rankPinned,
-- its spellID is that rank; harmfulRankPinned for a merged harmful half) casts
-- through a hidden per-rank proxy button instead: CastSpellByID on the exact
-- rank, the path Blizzard's own rank flyout takes, reached by a
-- "/click [conditions] <proxy>" line so every macro condition still applies.
-- A binding picked from the top rank stays unpinned and follows the highest
-- rank as the character learns more. Never set and never read off Forever.
local RANKS = EllesmereUI.IS_FOREVER == true
local rankProxies = {}
local function PinnedRankID(binding, harmful)
    if not RANKS then return nil end
    local id
    if harmful then
        id = binding.harmfulRankPinned and binding.harmfulSpellID
    else
        id = binding.rankPinned and binding.spellID
    end
    if type(id) == "number" and id > 0 then return id end
    return nil
end

-- The proxy's global name is deterministic, so a macro can name it before the
-- button exists. Built out of combat only; every caller writes secure
-- attributes, which are out-of-combat writes themselves.
local function RankProxyName(id, onSelf)
    local name = (onSelf and "EUIClickCastRankSelf" or "EUIClickCastRank") .. id
    if not rankProxies[name] and not InCombatLockdown() then
        local p = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
        p:SetSize(1, 1)
        p:SetAlpha(0)
        p:EnableMouse(false)
        p:RegisterForClicks("AnyUp")
        p:SetAttribute("type", "spell")
        for i = 1, 5 do p:SetAttribute("type" .. i, "spell") end
        p:SetAttribute("spell", id)
        p:SetAttribute("unit", onSelf and "player" or "mouseover")
        -- Act on the up-click the /click delivers, whatever the cast-on-key-down setting.
        p:SetAttribute("useOnKeyDown", false)
        rankProxies[name] = p
    end
    return name
end

-- One cast line for a spell binding (harmful = its merged harmful half) under
-- the bracketed condition string condStr: /cast by name, or /click to the
-- rank proxy while that half is pinned to a rank. Nil when there is no spell.
local function SpellCastLine(binding, condStr, harmful, onSelf)
    local id = PinnedRankID(binding, harmful)
    if id then return "/click " .. condStr .. " " .. RankProxyName(id, onSelf) end
    local name
    if harmful then name = ResolveHarmfulSpellName(binding) else name = ResolveCastSpellName(binding) end
    if not name then return nil end
    return "/cast " .. condStr .. " " .. name
end

-- Hovercast "Self Cast Without Target": a helpful, non-rez spell binding whose
-- press casts on the player when no fitting unit is under the mouse.
local function IsSelfCastSpell(b)
    if not (b and b.type == "spell" and IsHoverBinding(b)) or IsRezSpellBinding(b) then return false end
    local id = b.spellID
    return type(id) == "number" and C_Spell.IsSpellHelpful and C_Spell.IsSpellHelpful(id) == true or false
end

-- Friendly only: with Enemy on, the mouseover line would already take an enemy.
function ns.CC_CanSelfCast(b)
    return IsSelfCastSpell(b) and ns.CC_GetBindingUnitType(b) == "friendly"
end

local function HasSelfFallback(b)
    if not b then return false end
    if b.type == "reaction" then
        return b.friendlyAction.selfCast and IsSelfCastSpell(b.friendlyAction) or false
    end
    if not b.selfCast then return false end
    if b.harmfulSpell then return IsSelfCastSpell(b) end
    return ns.CC_CanSelfCast(b)
end

-- The macro builders' test. Off for one rebuild in BuildMacroText when Smart
-- Rez and the self fallback do not fit the macro cap together.
local selfFallbackOff = false
local function WantSelfFallback(b)
    return not selfFallbackOff and HasSelfFallback(b)
end

-- Appended after a binding's mouseover lines: /stopmacro ends the press when one
-- of those lines had a unit to take it, so only one cast ever goes out.
local function SelfFallbackText(spellBinding, stopConds, oocOnly, guard)
    local tail = (oocOnly and ",nocombat" or "") .. guard
    local line = SpellCastLine(spellBinding, "[@player" .. tail .. "]", false, true)
    if not line then return nil end
    return "/stopmacro " .. stopConds .. "\n" .. line
end

-- The rank a pinned WoW Forever binding casts ("Rank 2"), for display; nil for
-- every other binding and while the spell's text is not loaded.
function ns.CC_GetBindingRankText(b)
    local id = b and b.type == "spell" and PinnedRankID(b)
    if not id then return nil end
    local sub = C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
    if sub and sub ~= "" then return sub end
    return nil
end

-- The "already bound" key of a spell picker entry or binding: a pinned WoW
-- Forever rank dims only its own rank, anything else its name.
function ns.CC_SpellBoundKey(id, name, pinned)
    if RANKS and pinned and id then return "#" .. id end
    return name
end

-- True when a picker entry is already bound: by its own key, or (WoW Forever)
-- by a binding pinned to exactly this rank -- bindings are account-wide, so
-- another character's lower rank can be this one's top rank.
function ns.CC_IsSpellBound(set, id, name, lowRank)
    return set[ns.CC_SpellBoundKey(id, name, lowRank)] or (RANKS and id and set["#" .. id]) or false
end

-- Picker tooltip for a WoW Forever ranked spell entry; false when the entry
-- carries no rank (the caller keeps its own tooltip, if any).
function ns.CC_RankTip(owner, item)
    if not (item and (item.lowRank or item.ranked)) then return false end
    local text
    if item.lowRank then
        text = item.rankText and (item.name .. " (" .. item.rankText .. ")") or item.name
    else
        text = item.name .. "\n" .. EllesmereUI.L("Always casts your highest rank.")
    end
    EllesmereUI.ShowWidgetTooltip(owner, text)
    return true
end

local function BuildReactionMacroText(binding, guard)
    local lines = {}
    local function AddAction(part, reaction)
        if part.type == "spell" then
            local conds = { "@mouseover", reaction }
            if not IsRezSpellBinding(part) then
                conds[#conds + 1] = "exists"
                conds[#conds + 1] = "nodead"
            end
            if binding.oocOnly then conds[#conds + 1] = "nocombat" end
            local line = SpellCastLine(part, "[" .. table.concat(conds, ",") .. guard .. "]")
            if not line then return end
            lines[#lines + 1] = line
        elseif part.type == "item" then
            local target = part.itemSlot or part.itemName
            if not target then return end
            local conds = { "@mouseover", reaction, "exists", "nodead" }
            if binding.oocOnly then conds[#conds + 1] = "nocombat" end
            lines[#lines + 1] = "/use [" .. table.concat(conds, ",") .. guard .. "] " .. target
        end
    end
    AddAction(binding.friendlyAction, "help")
    AddAction(binding.harmfulAction, "harm")
    if #lines == 0 then return nil end
    if WantSelfFallback(binding) then
        lines[#lines + 1] = SelfFallbackText(binding.friendlyAction,
            "[@mouseover,help][@mouseover,harm]", binding.oocOnly, guard)
    end
    return table.concat(lines, "\n")
end

-- The combat rez item a class with no battle rez falls back to: the first one
-- carried, or nil.
local function CarriedRezItem()
    local _, pClass = UnitClass("player")
    local kit = REZ_BY_CLASS[pClass]
    if kit and kit.battle then return nil end
    for i = 1, #REZ_ITEMS do
        if C_Item.GetItemCount(REZ_ITEMS[i]) > 0 then return REZ_ITEMS[i] end
    end
    return nil
end

-- The item the rez lines use, read once per CC_ApplyBindings (only while a
-- rez binding could use it); the bag listener re-applies when it changes.
local rezItemID = nil

-- Builds dynamic-rez /cast lines (used by the dynamicrez binding type + Smart
-- Rez). Returns a list of macro lines (possibly empty) or nil when the class
-- has no rez kit and carries no combat rez item. Never includes /stopmacro --
-- caller adds that for oocOnly.
-- standalone marks the dedicated rez binding, where these lines are the whole
-- macro rather than a [dead] prefix in front of somebody else's action. noItem
-- leaves the combat rez item out (a Smart Rez macro short of room).
local function BuildRezLines(binding, guard, standalone, noItem)
    local _, pClass = UnitClass("player")
    local kit = REZ_BY_CLASS[pClass]
    local item = not noItem and rezItemID
    if not kit and not item then return nil end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    -- A slot is one spell ID or a list of rank IDs. The first rank found in the
    -- book answers: every rank shares the name, and /cast by name casts the
    -- highest rank known.
    local function Known(sid)
        if not sid then return nil end
        if type(sid) == "table" then
            for i = 1, #sid do
                local name = Known(sid[i])
                if name then return name end
            end
            return nil
        end
        if C_SpellBook.IsSpellInSpellBook and bank then
            if not C_SpellBook.IsSpellInSpellBook(sid, bank, true) then return nil end
        end
        return C_Spell.GetSpellName and C_Spell.GetSpellName(sid)
    end
    local battleName = kit and Known(kit.battle)
    local groupName  = kit and Known(kit.group)
    local singleName = kit and Known(kit.single)
    local lines = {}
    -- [combat] only when there is an out-of-combat rez after it to be the answer
    -- instead. A death knight or a warlock, whose only rez IS the battle one,
    -- would otherwise cast nothing out of combat -- where that spell works
    -- perfectly well, so theirs takes oocOnly's [nocombat] rather than dropping.
    -- That conditional has to live on the line: Smart Rez prepends these ahead of
    -- the base macro, and so ahead of its /stopmacro [combat].
    local hasOOCRez = groupName or singleName
    if battleName and not (hasOOCRez and binding.oocOnly) then
        local combatCond = ""
        if hasOOCRez then
            combatCond = ",combat"
        elseif binding.oocOnly then
            combatCond = ",nocombat"
        end
        lines[#lines + 1] = "/cast [@mouseover,help,dead" .. combatCond .. guard .. "] " .. battleName
    elseif item and not binding.oocOnly then
        -- No battle rez in the class: the carried combat rez item instead.
        lines[#lines + 1] = "/use [@mouseover,help,dead,combat" .. guard .. "] item:" .. item
    end
    if groupName then
        lines[#lines + 1] = "/cast [@mouseover,help,dead,nocombat" .. guard .. "] " .. groupName
    elseif singleName then
        lines[#lines + 1] = "/cast [@mouseover,help,dead,nocombat" .. guard .. "] " .. singleName
    end
    -- Soulstone also pre-buffs a LIVING ally, which the [dead] lines above can
    -- never reach. Standalone only: Smart Rez prepends these lines to another
    -- action and depends on all of them failing on a living unit.
    if standalone and pClass == "WARLOCK" and battleName then
        local oocCond = binding.oocOnly and ",nocombat" or ""
        lines[#lines + 1] = "/cast [@mouseover,help,exists,nodead" .. oocCond .. guard .. "] " .. battleName
    end
    return lines
end

-- A macro binding's macro index, or nil. An account macro and a character
-- macro may share a name, and GetMacroIndexByName then returns either one,
-- so a binding records the tab it was picked from (macroChar true or false)
-- and is looked up in that tab only: with its own macro gone it casts
-- nothing rather than a namesake. Bindings saved before that (macroChar nil)
-- look in the account tab first, then up by name.
local function GetBindingMacroIndex(b)
    local name = b.macroName
    if not name then return nil end
    local numAccount, numChar = GetNumMacros()
    local first, last = 1, numAccount or 0
    if b.macroChar then
        first, last = MAX_ACCOUNT_MACROS + 1, MAX_ACCOUNT_MACROS + (numChar or 0)
    end
    for i = first, last do
        if GetMacroInfo(i) == name then return i end
    end
    if b.macroChar ~= nil then return nil end
    local idx = GetMacroIndexByName(name)
    if idx and idx > 0 then return idx end
    return nil
end

-- The pickers' "already bound" key for a macro: its name within its own tab,
-- so a bound character macro does not dim an account macro of the same name.
local function MacroBoundKey(name, isChar)
    return (isChar and "char:" or "account:") .. name
end

-- Marks a binding's macro as bound, in the tab it resolves to.
local function MarkBoundMacro(set, b)
    local idx = b.macroName and GetBindingMacroIndex(b)
    if idx then set[MacroBoundKey(b.macroName, idx > MAX_ACCOUNT_MACROS)] = true end
end

-- Builds base macrotext (no Smart Rez). Returns nil when no macro wrapping is
-- needed (applied as a direct spell instead).
local function BuildBaseMacroText(binding)
    local isHC = binding.hovercast
    local guard = isHC and MOUNT_GUARD or ""

    if binding.type == "reaction" then
        return BuildReactionMacroText(binding, guard)
    elseif binding.type == "spell" then
        local name = ResolveCastSpellName(binding)
        if not name then return nil end
        local isRez = IsRezSpellBinding(binding)
        local unitType = ns.CC_GetBindingUnitType(binding)
        local conds = { "@mouseover" }
        if binding.harmfulSpell then
            local harmfulName = ResolveHarmfulSpellName(binding)
            if harmfulName then
                local lines = {}
                local function AddReactionLine(reaction, harmful)
                    local reactionEnabled = (reaction == "help" and unitType ~= "harmful")
                        or (reaction == "harm" and unitType ~= "friendly")
                    if not reactionEnabled then return end
                    local reactionConds = { "@mouseover", reaction }
                    if not isRez then
                        reactionConds[#reactionConds + 1] = "exists"
                        reactionConds[#reactionConds + 1] = "nodead"
                    end
                    if binding.oocOnly then reactionConds[#reactionConds + 1] = "nocombat" end
                    lines[#lines + 1] = SpellCastLine(binding,
                        "[" .. table.concat(reactionConds, ",") .. guard .. "]", harmful)
                end
                AddReactionLine("help", false)
                AddReactionLine("harm", true)
                if #lines == 0 then return nil end
                if WantSelfFallback(binding) then
                    lines[#lines + 1] = SelfFallbackText(binding,
                        "[@mouseover,help][@mouseover,harm]", binding.oocOnly, guard)
                end
                return table.concat(lines, "\n")
            end
        end
        if unitType == "friendly" then
            conds[#conds + 1] = "help"
        elseif unitType == "harmful" then
            conds[#conds + 1] = "harm"
        end
        -- exists,nodead: without it, a gone/dead hovered unit lets the cast fall
        -- through to Blizzard default targeting -- with auto self-cast on, it
        -- lands on the player instead of being dropped. Rez spells are exempt
        -- (corpses are their only valid target).
        if not isRez then
            conds[#conds + 1] = "exists"
            conds[#conds + 1] = "nodead"
        end
        if binding.oocOnly then
            conds[#conds + 1] = "nocombat"
        end
        -- A frame-click rez binding with no other conditions needs no macro
        -- wrapping; it is applied as a direct spell attribute instead.
        if isRez and not isHC and #conds == 1 then
            return nil
        end
        local line = SpellCastLine(binding, "[" .. table.concat(conds, ",") .. guard .. "]")
        if line and WantSelfFallback(binding) then
            local fallback = SelfFallbackText(binding, "[@mouseover,help]", binding.oocOnly, guard)
            if fallback then line = line .. "\n" .. fallback end
        end
        return line
    elseif binding.type == "macro" then
        local idx = GetBindingMacroIndex(binding)
        if not idx then return nil end
        local body = GetMacroBody(idx)
        if not body then return nil end
        if binding.oocOnly then
            body = "/stopmacro [combat]\n" .. body
        end
        if isHC then
            body = "/stopmacro [mounted][flying]\n" .. body
            -- User macro bodies cannot fold friend/harm conditions into their
            -- own commands, so Hovercast gates the whole macro instead.
            local unitType = ns.CC_GetBindingUnitType(binding)
            if unitType == "none" then return "/stopmacro" end
            if unitType == "friendly" then
                body = "/stopmacro [@mouseover,nohelp]\n" .. body
            elseif unitType == "harmful" then
                body = "/stopmacro [@mouseover,noharm]\n" .. body
            end
        end
        return body
    elseif binding.type == "item" then
        local target = binding.itemSlot or binding.itemName
        if not target then return nil end
        local unitType = ns.CC_GetBindingUnitType(binding)
        local reaction = unitType == "friendly" and ",help"
            or unitType == "harmful" and ",harm"
            or ""
        local cmd = "/use [@mouseover" .. reaction .. ",exists,nodead" .. guard .. "] " .. target
        if binding.oocOnly then
            cmd = "/stopmacro [combat]\n" .. cmd
        end
        return cmd
    elseif binding.type == "trinket1" or binding.type == "trinket2" then
        local slot = binding.type == "trinket1" and 13 or 14
        local cmd = "/use [@mouseover,exists,nodead" .. guard .. "] " .. slot
        if binding.oocOnly then
            cmd = "/stopmacro [combat]\n" .. cmd
        end
        return cmd
    elseif binding.type == "dynamicrez" then
        local lines = BuildRezLines(binding, guard, true)
        if not lines or #lines == 0 then return nil end
        if binding.oocOnly then
            table.insert(lines, 1, "/stopmacro [combat]")
        end
        return table.concat(lines, "\n")
    elseif binding.type == "dispel" or binding.type == "external" then
        local _, pClass = UnitClass("player")
        local spells = binding.type == "dispel" and DispelPresetSpells(pClass)
            or ClassPresetSpells(EXTERNAL_SPELLS, pClass)
        local lines = {}
        if binding.oocOnly then
            lines[#lines + 1] = "/stopmacro [combat]"
        end
        for _, sp in ipairs(spells) do
            -- /cast resolves by localized name; hardcoded English sp.name would
            -- silently fail on non-English clients. Fall back to sp.name only if
            -- the API is unavailable/empty.
            local castID = sp.id
            -- Singe Magic goes through Command Demon while that overrides to it (Imp
            -- out or sacrificed): a sacrificed Imp's is reachable no other way.
            if sp.pet then
                local commandName = C_Spell.GetSpellName(C_Spell.GetOverrideSpell(119898) or 119898)
                if commandName and commandName == C_Spell.GetSpellName(sp.id) then
                    castID = 119898
                end
            end
            local castName = (C_Spell.GetSpellName and C_Spell.GetSpellName(castID)) or sp.name
            lines[#lines + 1] = "/cast [@mouseover,exists,nodead" .. guard .. "] " .. castName
        end
        if #lines == 0 then return nil end
        return table.concat(lines, "\n")
    end
    return nil
end

-- Clear Stuck Spell Targeting (HoverCast page, cc.clearTargeting, on unless
-- switched off). A cast on a unit the spell cannot take (a priest in Spirit of
-- Redemption) leaves the spell waiting for a target, which swallows the next
-- press. Each cast line this file writes is led by /stopspelltarget under the
-- same conditions, so a press that is about to cast first drops a spell still
-- waiting -- what Blizzard's own mouseover casting does before a mouseover
-- cast. The clear goes BEFORE the cast, never after it: a ground-targeted
-- spell ignores @mouseover and opens its placement circle, which a clear after
-- the cast would close at once. SpellStopTargeting is protected, so a secure
-- macro line is the only way to reach it.
local function ClearTargetingOn()
    local cc = GetClickCastDB()
    return not (cc and cc.clearTargeting == false)
end

-- Macro text -> the same text with its clears; the whole input is the key.
-- ResolveBinding runs for every binding on every frame (registration bursts,
-- CC_ApplyBindings), so each repeat of a binding's identical macro is one
-- lookup. Wiped at every apply, so texts an edit retired do not pile up.
local clearMemo = {}

local function AddTargetingClears(text)
    if not text or not ClearTargetingOn() then return text end
    local hit = clearMemo[text]
    if hit then return hit end
    local out, seen = {}, {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local cond = line:match("^/cast%s+(%b[])") or line:match("^/use%s+(%b[])")
            or line:match("^/click%s+(%b[])")
        -- One clear per condition set: a dispel list repeats the same
        -- conditions on every line, and the first clear already covers them.
        if cond and not seen[cond] then
            seen[cond] = true
            out[#out + 1] = "/stopspelltarget " .. cond
        end
        out[#out + 1] = line
    end
    local result = table.concat(out, "\n")
    clearMemo[text] = result
    return result
end

-- Secure macro text is capped at 255 characters, the macro limit, and an
-- action button's macrotext is held to it too: a binding macro past the cap
-- does not run as written, and its own action is the line that goes. Counted
-- in bytes. A HoverCast macro over the cap trades the mount guard on every
-- conditional for one leading /stopmacro, which runs the same.
local MACRO_MAX = 255
local GUARD_STOP = "/stopmacro [mounted][flying]\n"
local function FitMacro(text, hover)
    if not text or #text <= MACRO_MAX then return text end
    if hover then
        local body = text:gsub("/stopmacro %[mounted%]%[flying%]\n", "")
        body = body:gsub(",nomounted,noflying%]", "]")
        local compact = GUARD_STOP .. body
        if #compact <= MACRO_MAX then return compact end
    end
    return nil
end

-- A player's own macro that does not fit behind its HoverCast guards: the guards
-- in one /stopmacro and the macro's # lines (icon and tooltip, they run nothing)
-- left out; then without the mount guard too, since the key itself is given back
-- while mounted or flying (eui_hoverguard, CC_ApplyBindings). The commands stay
-- whole; nil when they still do not fit (over about 220 characters).
local function FitUserMacro(binding)
    local idx = GetBindingMacroIndex(binding)
    local body = idx and GetMacroBody(idx)
    if not body then return nil end
    body = ("\n" .. body):gsub("\n#[^\n]*", ""):gsub("^\n", "")
    local unitType = ns.CC_GetBindingUnitType(binding)
    local stop = (unitType == "friendly" and "[@mouseover,nohelp]" or unitType == "harmful" and "[@mouseover,noharm]" or "")
        .. (binding.oocOnly and "[combat]" or "")
    local text = "/stopmacro " .. stop .. "[mounted][flying]\n" .. body
    if #text <= MACRO_MAX then return text end
    text = (stop ~= "" and "/stopmacro " .. stop .. "\n" or "") .. body
    return #text <= MACRO_MAX and text or nil
end

-- Wraps base macrotext with Smart Rez: when binding.smartRez is set, dynamic-rez
-- /cast lines are prepended (they fail their [dead] condition on a living unit,
-- so the macro falls through to the normal action). Every result fits the
-- macro cap: the clears go first, then Smart Rez's combat rez item, then the
-- Self Cast Without Target fallback, then Smart Rez itself, never the binding's
-- own action.
local function BuildMacroText(binding)
    local hover = binding.hovercast and true or false
    local plain = BuildBaseMacroText(binding)
    -- A user macro body is theirs: only the lines this file writes get clears.
    local cleared = plain
    if binding.type ~= "macro" then cleared = AddTargetingClears(plain) end
    local base = FitMacro(cleared, hover) or FitMacro(plain, hover)
        or (hover and binding.type == "macro" and FitUserMacro(binding)) or plain
    if not binding.smartRez then return base end
    -- A pinned WoW Forever rez rank is the rez itself: the by-name rez lines
    -- would cast the top rank ahead of it on every dead target.
    if PinnedRankID(binding) and IsRezSpellBinding(binding) then return base end
    -- Smart Rez never applies to non-cast bindings or the rez binding itself.
    if binding.type == "target" or binding.type == "menu" or binding.type == "dynamicrez" then
        return base
    end
    local guard = hover and MOUNT_GUARD or ""
    local rez = BuildRezLines(binding, guard)
    if not rez or #rez == 0 then return base end
    -- A plain spell binding produces no base macro (applied as a direct spell);
    -- convert it to a macro so the rez lines can lead, then cast on the same unit.
    if not plain and binding.type == "spell" then
        plain = SpellCastLine(binding, "[@mouseover,exists,nodead" .. guard .. "]")
        cleared = AddTargetingClears(plain)
    end
    local function Join(rezText, action)
        if action then return rezText .. "\n" .. action end
        return rezText
    end
    -- The richest form that fits: clears on every line, then on the action
    -- only, then none, then without the combat rez item.
    local rezText = table.concat(rez, "\n")
    local function RezFit(p, c)
        local t = FitMacro(Join(AddTargetingClears(rezText), c), hover)
            or FitMacro(Join(rezText, c), hover)
            or FitMacro(Join(rezText, p), hover)
        if not t and rezItemID then
            local spells = BuildRezLines(binding, guard, false, true)
            if spells and #spells > 0 then
                t = FitMacro(Join(table.concat(spells, "\n"), p), hover)
            end
        end
        return t
    end
    local text = RezFit(plain, cleared)
    -- Self Cast Without Target and Smart Rez over the cap together: the rez
    -- lines stay and the self fallback goes (the press then casts nothing on
    -- you), as Smart Rez kept its lines on this key before the option.
    if not text and HasSelfFallback(binding) then
        selfFallbackOff = true
        local ok, p = pcall(BuildBaseMacroText, binding)
        selfFallbackOff = false
        if ok then
            if not p and binding.type == "spell" then
                p = SpellCastLine(binding, "[@mouseover,exists,nodead" .. guard .. "]")
            end
            if p then
                text = RezFit(p, binding.type ~= "macro" and AddTargetingClears(p) or p)
            end
        end
    end
    return text or base
end

function ns.CC_GetBindingIcon(b)
    if b.type == "dispel" then
        local _, pc = UnitClass("player")
        for _, sp in ipairs(DispelPresetSpells(pc)) do
            local tex = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sp.id)
            if tex then return tex end
        end
        return ACTION_ICONS.dispel
    elseif b.type == "external" then
        local _, pc = UnitClass("player")
        for _, sp in ipairs(ClassPresetSpells(EXTERNAL_SPELLS, pc)) do
            local tex = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sp.id)
            if tex then return tex end
        end
        return ACTION_ICONS.external
    elseif b.type == "trinket1" then
        return GetInventoryItemTexture("player", 13) or 134400
    elseif b.type == "trinket2" then
        return GetInventoryItemTexture("player", 14) or 134400
    elseif b.type == "dynamicrez" then
        local _, pc = UnitClass("player")
        local kit = REZ_BY_CLASS[pc]
        if kit then
            local sid = kit.battle or kit.group or kit.single
            if type(sid) == "table" then sid = sid[1] end
            if sid then
                local tex = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)
                if tex then return tex end
            end
        end
        return 136080
    end
    if b.icon then return b.icon end
    if b.spellID then
        local info = C_Spell.GetSpellInfo(b.spellID)
        if info and info.iconID then return info.iconID end
    end
    if b.spell then
        local info = C_Spell.GetSpellInfo(b.spell)
        if info and info.iconID then return info.iconID end
    end
    if b.macroName then
        local idx = GetBindingMacroIndex(b)
        if idx then
            local _, iconTex = GetMacroInfo(idx)
            if iconTex then return iconTex end
        end
    end
    if b.itemSlot then
        local tex = GetInventoryItemTexture("player", b.itemSlot)
        if tex then return tex end
    end
    return ACTION_ICONS[b.type] or 134400
end

function ns.CC_GetBindingName(b)
    if b.type == "target" then return EllesmereUI.L("Target Unit") end
    if b.type == "menu" then return EllesmereUI.L("Context Menu") end
    if b.type == "trinket1" then return EllesmereUI.L("Trinket 1") end
    if b.type == "trinket2" then return EllesmereUI.L("Trinket 2") end
    if b.type == "dynamicrez" then return EllesmereUI.L("Dynamic Rez") end
    if b.type == "spell" then return b.spell or EllesmereUI.L("Unknown Spell") end
    if b.type == "macro" then
        if not b.macroName then return EllesmereUI.L("Unknown Macro") end
        -- A character macro reads "(C) name", as in the pickers, so it is told
        -- apart from an account macro of the same name. A binding saved before
        -- the tab was recorded shows the tab it resolves to.
        local isChar = b.macroChar
        if isChar == nil then
            local idx = GetBindingMacroIndex(b)
            isChar = idx ~= nil and idx > MAX_ACCOUNT_MACROS
        end
        return isChar and ("(C) " .. b.macroName) or b.macroName
    end
    if b.type == "item" then
        if b.itemSlot then
            local itemID = GetInventoryItemID("player", b.itemSlot)
            if itemID then
                local name = C_Item.GetItemInfo(itemID)
                if name then return name end
            end
        end
        return b.itemName or EllesmereUI.L("Unknown Item")
    end
    if b.type == "dispel" then return EllesmereUI.L("Dispels") end
    if b.type == "external" then return EllesmereUI.L("Externals") end
    return EllesmereUI.L("Unknown")
end

-- Spell enumeration (class/spec spells, non-passive, non-general). WoW Forever
-- lists every rank of a spell as its own spellbook item and each keeps its entry
-- (a lower rank can own a key of its own): a lower rank carries lowRank and its
-- rank text, the top rank of a ranked spell carries ranked, and the ranks of one
-- spell sort together, top rank first. topOnly drops the lower ranks.
function ns.CC_GetClassSpells(topOnly)
    local spells = {}
    if not C_SpellBook then return spells end
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    if not bank then return spells end

    local numTabs = C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetNumSpellBookSkillLines() or 0
    local seen = {}
    local lowNames = {} -- WoW Forever: names that have lower ranks

    for tab = 1, numTabs do
        local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(tab)
        if lineInfo then
            local tabName = lineInfo.name or ""
            local isGeneral = (tabName == "General" or tabName == GENERAL or tabName == "")
            local isOffSpec = lineInfo.offSpecID and lineInfo.offSpecID ~= 0

            if not isGeneral and not isOffSpec and not lineInfo.shouldHide then
                local offset = lineInfo.itemIndexOffset or 0
                local count = lineInfo.numSpellBookItems or 0
                for si = offset + 1, offset + count do
                    local spellType, actionId, spellId = C_SpellBook.GetSpellBookItemType(si, bank)
                    if spellType == Enum.SpellBookItemType.Spell then
                        local sid = spellId or actionId
                        if sid and not seen[sid] then
                            local isPassive = C_Spell.IsSpellPassive and C_Spell.IsSpellPassive(sid)
                            if not isPassive then
                                seen[sid] = true
                                local name = C_Spell.GetSpellName and C_Spell.GetSpellName(sid)
                                local icon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(sid)
                                if name then
                                    local sp = { id = sid, name = name, icon = icon }
                                    if RANKS then
                                        if C_SpellBook.IsSpellBookItemLowRank
                                            and C_SpellBook.IsSpellBookItemLowRank(si, bank) then
                                            sp.lowRank = true
                                        end
                                        local info = C_SpellBook.GetSpellBookItemInfo
                                            and C_SpellBook.GetSpellBookItemInfo(si, bank)
                                        local sub = info and info.subName
                                        if (not sub or sub == "") and C_Spell.GetSpellSubtext then
                                            sub = C_Spell.GetSpellSubtext(sid)
                                        end
                                        if sub and sub ~= "" then
                                            sp.rankText = sub
                                            sp.rankNum = tonumber(sub:match("(%d+)"))
                                        end
                                    end
                                    if not (topOnly and sp.lowRank) then
                                        spells[#spells + 1] = sp
                                    end
                                    if sp.lowRank then lowNames[name] = true end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not RANKS then
        table.sort(spells, function(a, b) return a.name < b.name end)
        return spells
    end
    for i = 1, #spells do
        local sp = spells[i]
        if not sp.lowRank and lowNames[sp.name] then sp.ranked = true end
    end
    table.sort(spells, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        if (a.lowRank or false) ~= (b.lowRank or false) then return not a.lowRank end
        local ra, rb = a.rankNum or 0, b.rankNum or 0
        if ra ~= rb then return ra > rb end
        return a.id > b.id
    end)
    return spells
end

-- Macro enumeration
function ns.CC_GetGlobalMacros()
    local macros = {}
    local numGlobal = select(1, GetNumMacros()) or 0
    for i = 1, numGlobal do
        local name, iconTex, body = GetMacroInfo(i)
        if name and EllesmereUI.MacroUsableHere(i) then
            macros[#macros + 1] = { index = i, name = name, icon = iconTex, isGlobal = true }
        end
    end
    return macros
end

function ns.CC_GetAllMacros()
    local macros = ns.CC_GetGlobalMacros()
    local _, numChar = GetNumMacros()
    numChar = numChar or 0
    for i = MAX_ACCOUNT_MACROS + 1, MAX_ACCOUNT_MACROS + numChar do
        local name, iconTex, body = GetMacroInfo(i)
        if name and EllesmereUI.MacroUsableHere(i) then
            macros[#macros + 1] = { index = i, name = name, icon = iconTex, isGlobal = false }
        end
    end
    return macros
end

-- Item enumeration: equipped/bag items that have an on-use effect (trinkets etc).
local EQUIP_SLOTS = {
    { slot = 13, label = "Trinket 1" },
    { slot = 14, label = "Trinket 2" },
    { slot = 1,  label = "Head" },
    { slot = 2,  label = "Neck" },
    { slot = 15, label = "Back" },
    { slot = 10, label = "Hands" },
    { slot = 6,  label = "Waist" },
    { slot = 16, label = "Main Hand" },
    { slot = 17, label = "Off Hand" },
}

function ns.CC_GetEquippedItems()
    local items = {}
    local seen = {}
    for _, info in ipairs(EQUIP_SLOTS) do
        local itemID = GetInventoryItemID("player", info.slot)
        if itemID then
            local itemName, _, _, _, _, _, _, _, _, itemIcon = C_Item.GetItemInfo(itemID)
            if itemName then
                local spellName = C_Item.GetItemSpell(itemID)
                if spellName then
                    seen[itemID] = true
                    items[#items + 1] = {
                        name = itemName,
                        icon = itemIcon or GetInventoryItemTexture("player", info.slot),
                        itemSlot = info.slot,
                        slotLabel = info.label,
                        itemID = itemID,
                    }
                end
            end
        end
    end
    -- Bag on-use items (potions, healthstones, consumables, etc.)
    if C_Container then
        for bag = 0, Enum.BagIndex.ReagentBag do
            local numSlots = C_Container.GetContainerNumSlots(bag)
            for slot = 1, numSlots do
                local containerInfo = C_Container.GetContainerItemInfo(bag, slot)
                if containerInfo and containerInfo.itemID and not seen[containerInfo.itemID] then
                    local itemID = containerInfo.itemID
                    local spellName = C_Item.GetItemSpell(itemID)
                    if spellName then
                        seen[itemID] = true
                        local itemName, _, _, _, _, _, _, _, _, itemIcon = C_Item.GetItemInfo(itemID)
                        if itemName then
                            items[#items + 1] = {
                                name = itemName,
                                icon = itemIcon or containerInfo.iconFileID,
                                itemName = itemName,
                                itemID = itemID,
                            }
                        end
                    end
                end
            end
        end
    end
    return items
end

-------------------------------------------------------------------------------
--  Attribute generation helpers
-------------------------------------------------------------------------------
local function ModPrefixForAttr(modsStr)
    if not modsStr or modsStr == "" then return "" end
    return modsStr:lower()
end

-- Sets a secure "type" attribute, gated OOC via a combat driver when oocOnly:
-- menu/target have no macro conditional (unlike spell/macro), so the attribute
-- itself must switch -- real action OOC, inert "none" in combat. "none" (never
-- nil) matters: unit buttons default *type2="macro" (menu proxy; see
-- AttachSecureUnitMenu), and the secure resolver falls back to that wildcard
-- whenever type<N> is nil, so "none" (not nil) suppresses it. OOC-only call
-- site (InCombatLockdown guards in DoRegisterFrame/CC_ApplyBindings);
-- unregisters the driver first so a stale one can't survive a type change.
local function SetGatedType(frame, attrName, value, oocOnly)
    UnregisterAttributeDriver(frame, attrName)
    if oocOnly then
        RegisterAttributeDriver(frame, attrName, "[combat] none; " .. value)
    else
        frame:SetAttribute(attrName, value)
    end
end

-- Apply click (mouse button 1-5) attributes on a frame for one binding.
local function SetClickAttr(frame, parsed, actionType, spellOrMacro, macrotext, oocOnly)
    local prefix = ModPrefixForAttr(parsed.modifiers)
    local suffix = tostring(parsed.buttonNum)
    local typeAttr = prefix .. "type" .. suffix
    -- 12.0.7+ gates a raw "togglemenu" on unit buttons (insecure reopen taints
    -- protected items); route through the secure proxy instead. TRANSPORT: the
    -- "click" action itself crashes on a Blizzard typo (SecureTemplates.lua:564,
    -- aspect check on the mouse-button string) -- use a "/click <proxy>" macro.
    if actionType == "togglemenu" and EllesmereUI.GetSecureMenuMacro then
        SetGatedType(frame, typeAttr, "macro", oocOnly)
        frame:SetAttribute(prefix .. "macrotext" .. suffix, EllesmereUI.GetSecureMenuMacro(frame))
        return
    end
    -- 12.0.7+ also gates raw "target" on unit buttons, EXCEPT plain unmodified
    -- left-click (button 1), which still targets via Blizzard's native
    -- Interaction click-binding -- leave that one direct, route every other
    -- target binding through the ungated "click" proxy.
    if actionType == "target" and (suffix ~= "1" or prefix ~= "") then
        SetGatedType(frame, typeAttr, "macro", oocOnly)
        frame:SetAttribute(prefix .. "macrotext" .. suffix, EllesmereUI.GetSecureTargetMacro(frame))
        return
    end
    -- Raw action type. Only menu/target honor oocOnly via the combat driver;
    -- spell/macro carry their own conditional in the macro text.
    local gate = oocOnly and (actionType == "togglemenu" or actionType == "target")
    SetGatedType(frame, typeAttr, actionType, gate)
    if actionType == "spell" then
        frame:SetAttribute(prefix .. "spell" .. suffix, spellOrMacro or "")
    elseif actionType == "macro" then
        frame:SetAttribute(prefix .. "macrotext" .. suffix, macrotext or "")
    end
end

local function ClearClickAttr(frame, parsed)
    local prefix = ModPrefixForAttr(parsed.modifiers)
    local suffix = tostring(parsed.buttonNum)
    UnregisterAttributeDriver(frame, prefix .. "type" .. suffix)
    frame:SetAttribute(prefix .. "type" .. suffix, nil)
    frame:SetAttribute(prefix .. "spell" .. suffix, nil)
    frame:SetAttribute(prefix .. "macrotext" .. suffix, nil)
    frame:SetAttribute(prefix .. "clickbutton" .. suffix, nil)
end

-- Apply keyboard binding attributes on a frame (virtual button suffix).
local function SetKeyAttr(frame, idx, actionType, spellOrMacro, macrotext, oocOnly)
    local suffix = "eui_" .. idx
    local typeAttr = "type-" .. suffix
    -- Route a "menu" keybind through the secure proxy (see SetClickAttr for
    -- why this uses the /click macro transport instead of the click action).
    if actionType == "togglemenu" and EllesmereUI.GetSecureMenuMacro then
        SetGatedType(frame, typeAttr, "macro", oocOnly)
        frame:SetAttribute("macrotext-" .. suffix, EllesmereUI.GetSecureMenuMacro(frame))
        return
    end
    -- A "target" keybind is never plain left-click, so it always hits the 12.0.7
    -- gate -- route it through the ungated "click" proxy (see SetClickAttr).
    if actionType == "target" then
        SetGatedType(frame, typeAttr, "macro", oocOnly)
        frame:SetAttribute("macrotext-" .. suffix, EllesmereUI.GetSecureTargetMacro(frame))
        return
    end
    -- Only menu/target honor oocOnly via the combat driver (see SetClickAttr).
    local gate = oocOnly and (actionType == "togglemenu" or actionType == "target")
    SetGatedType(frame, typeAttr, actionType, gate)
    if actionType == "spell" then
        frame:SetAttribute("spell-" .. suffix, spellOrMacro or "")
    elseif actionType == "macro" then
        frame:SetAttribute("macrotext-" .. suffix, macrotext or "")
    end
end

local function ClearKeyAttrs(frame, count)
    for i = 1, count do
        local suffix = "eui_" .. i
        UnregisterAttributeDriver(frame, "type-" .. suffix)
        frame:SetAttribute("type-" .. suffix, nil)
        frame:SetAttribute("spell-" .. suffix, nil)
        frame:SetAttribute("macrotext-" .. suffix, nil)
        frame:SetAttribute("clickbutton-" .. suffix, nil)
    end
end

-- Same for hovercast global button
local function ClearHoverAttrs(btn, count)
    for i = 1, count do
        local suffix = "eui_hc_" .. i
        UnregisterAttributeDriver(btn, "type-" .. suffix)
        btn:SetAttribute("type-" .. suffix, nil)
        btn:SetAttribute("spell-" .. suffix, nil)
        btn:SetAttribute("macrotext-" .. suffix, nil)
        btn:SetAttribute("unit-" .. suffix, nil)
    end
end

-- Resolves a binding to actionType, spellOrMacroName, macrotext for attribute setting.
local function ResolveBinding(b)
    if b.type == "target" then return "target", nil, nil end
    if b.type == "menu" then return "togglemenu", nil, nil end

    local mt = BuildMacroText(b)
    if mt then
        return "macro", nil, mt
    end

    if b.type == "spell" then
        -- A pinned WoW Forever rank goes by id: the secure spell action casts a
        -- numeric attribute with CastSpellByID, so exactly that rank.
        local rankID = PinnedRankID(b)
        return "spell", rankID and tostring(rankID) or ResolveCastSpellName(b), nil
    elseif b.type == "macro" then
        local idx = GetBindingMacroIndex(b)
        if idx then
            local body = GetMacroBody(idx)
            return "macro", nil, body
        end
        return nil, nil, nil
    end
    return nil, nil, nil
end

-- Route physical Command-clicks through the original secure action handler.
local function IsCommandClick(parsed)
    return parsed.buttonNum and parsed.modifiers:find("META-", 1, true)
end

local COMMAND_CLICK_BODY = [[
    -- Restricted snippets expose the macro parser, but not IsMetaKeyDown.
    if not SecureCmdOptionParse("[mod:meta] yes") then return end
    local p = ""
    if IsAltKeyDown() then p = p .. "ALT-" end
    if IsControlKeyDown() then p = p .. "CTRL-" end
    if IsShiftKeyDown() then p = p .. "SHIFT-" end
    local n = button == "LeftButton" and "1"
        or button == "RightButton" and "2"
        or button == "MiddleButton" and "3"
        or button:match("^Button(%d+)$")
    if n then
        local route = self:GetAttribute("eui_cmdclick_" .. p .. "META-BUTTON" .. n)
        if route then return route end
    end
]]

-- Takes this header's wrapper off frame's script wherever it sits. UnwrapScript
-- only ever pops the TOP wrapper, whoever made it, so another addon's wrappers
-- above ours come off first and go back on, in their order, once ours is gone.
-- Out of combat only, like every caller.
local function UnwrapOwn(frame, script)
    local above
    while true do
        local h, pre, post = header:UnwrapScript(frame, script)
        if not h or h == header then break end
        above = above or {}
        above[#above + 1] = { h, pre, post }
    end
    if above then
        for i = #above, 1, -1 do
            local w = above[i]
            SecureHandlerWrapScript(frame, script, w[1], w[2], w[3])
        end
    end
end

local commandClickAttrs

local function ConfigureCommandClicks(frame, bindings)
    local previous = commandClickAttrs and commandClickAttrs[frame]
    if previous then
        for _, attr in ipairs(previous) do
            frame:SetAttribute(attr, nil)
        end
    end
    local attrs
    -- Frame bindings go last, so a frame binding wins a Command-click it shares
    -- with a hover one on the frame, as it wins a shared key or plain click.
    for pass = 1, 2 do
        for i, b in ipairs(bindings) do
            if b.key and b.key:find("META-", 1, true) then
                local parsed = ParseKeyString(b.key)
                if IsCommandClick(parsed) and (pass == 1 and IsHoverBinding(b)
                    or pass == 2 and IsFrameBinding(b)) then
                    local aType, spellName, macrotext = ResolveBinding(b)
                    if aType then
                        SetKeyAttr(frame, i, aType, spellName, macrotext, b.oocOnly)
                        local attr = "eui_cmdclick_" .. b.key
                        frame:SetAttribute(attr, "eui_" .. i)
                        if not attrs then attrs = {} end
                        attrs[#attrs + 1] = attr
                    end
                end
            end
        end
    end
    if attrs then
        if not previous then
            header:WrapScript(frame, "OnClick", COMMAND_CLICK_BODY)
        end
        if not commandClickAttrs then
            commandClickAttrs = setmetatable({}, { __mode = "k" })
        end
        commandClickAttrs[frame] = attrs
    elseif previous then
        UnwrapOwn(frame, "OnClick")
        commandClickAttrs[frame] = nil
        if not next(commandClickAttrs) then commandClickAttrs = nil end
    end
end

-- OnEnter/OnLeave secure script generation (frame-based keyboard bindings).
-- Returns enterScript, leaveScript, kbClearLines. kbClearLines uses
-- self:ClearBinding (state-driver context, self=header); leaveScript uses
-- control:ClearBinding (WrapScript context, control=header).
local function GenerateKeyBindSnippets(bindings)
    local enter, leave, selfClear = {}, {}, {}
    local kbBindings = {}
    for i, b in ipairs(bindings) do
        if IsFrameBinding(b) then
            local parsed = ParseKeyString(b.key)
            if not UsesDirectClickAttributes(parsed) then
                kbBindings[#kbBindings + 1] = { binding = b, index = i, parsed = parsed }
            end
        end
    end
    if #kbBindings == 0 then return "", "", selfClear end

    enter[#enter + 1] = [[local name = self:GetName()]]
    enter[#enter + 1] = [[local target = name]]
    enter[#enter + 1] = [[if not name then]]
    enter[#enter + 1] = [[    local sc = control:GetFrameRef("bindProxy")]]
    enter[#enter + 1] = [[    sc:SetAttribute("unit", self:GetAttribute("unit"))]]
    enter[#enter + 1] = [[    target = "EUIClickCastBindProxy"]]
    enter[#enter + 1] = [[end]]

    -- Set/clear bindings on CONTROL (header) so both OnLeave and the
    -- state driver failsafe can clear them (same owner).
    for _, kb in ipairs(kbBindings) do
        local suffix = "eui_" .. kb.index
        enter[#enter + 1] = format([[control:SetBindingClick(true, %q, target, %q)]], kb.binding.key, suffix)
    end
    for _, kb in ipairs(kbBindings) do
        leave[#leave + 1] = format([[control:ClearBinding(%q)]], kb.binding.key)
        selfClear[#selfClear + 1] = format([[self:ClearBinding(%q)]], kb.binding.key)
    end
    return table.concat(enter, "\n"), table.concat(leave, "\n"), selfClear
end

-------------------------------------------------------------------------------
--  Frame registration
-------------------------------------------------------------------------------
local wrappedFrames = {}
local externalFrames = {}
local ccHookInstalled = false

-- Third-party interop: while OFF, frames are handed to any other ClickCastFrames
-- consumer via the global table without touching their click attributes, so
-- right-click stays Blizzard-default. No-ops once our proxy owns the table.
local function AddFrameToClickCast(frame)
    if ccHookInstalled or not frame then return end
    if type(ClickCastFrames) ~= "table" then ClickCastFrames = {} end
    if ClickCastFrames[frame] == nil then ClickCastFrames[frame] = true end
end
local function RemoveFrameFromClickCast(frame)
    if ccHookInstalled or not frame then return end
    if type(ClickCastFrames) == "table" and ClickCastFrames[frame] then
        ClickCastFrames[frame] = nil  -- tells the other consumer to drop its bindings
    end
end

local function GetClickDirection()
    local cc = GetClickCastDB()
    -- Down-click only applies while enabled; disabled must stay "AnyUp" so
    -- right-click fires on the up-stroke like Blizzard's default (a down-stroke
    -- togglemenu would open then instantly dismiss on the trailing up event).
    return (cc and cc.enabled and cc.downClick) and "AnyDown" or "AnyUp"
end

-- The unbound-click defaults under click casting. A unit button is created with
-- left = target (type1, plus the *type1 wildcard through the target proxy for a
-- held modifier) and the menu on right (the *type2 wildcard through the menu
-- proxy). A plain left or right click with no binding does nothing: clearing the
-- wildcards alone isn't enough (type1 survives, and nil type1 falls through to
-- Blizzard's native left-click-targets), so an unbound button gets inert
-- type1/type2="none" instead (non-nil, unrecognized -> does nothing, suppresses
-- the fallback). While plain left is bound to Target, or plain right to Menu (and
-- not Out of Combat Only), its wildcard stays, so a modified click with no
-- binding of its own does the same; otherwise the wildcard goes and such a click
-- does nothing. Bound buttons keep their own type<N> from SetClickAttr. Own secure
-- frame, OOC only -> no taint risk. plan is the bindings' ResolvePlan (keys
-- already parsed).
local function NeutralizeDefaultClicks(frame, plan)
    local b1, b2, leftTarget, rightMenu = false, false, false, false
    for i = 1, #plan do
        local r = plan[i]
        if r.frame then
            local parsed = r.parsed
            if parsed.isMouseButton and parsed.modifiers == "" then
                if parsed.buttonNum == 1 then
                    b1 = true
                    leftTarget = r.aType == "target" and not r.b.oocOnly
                elseif parsed.buttonNum == 2 then
                    b2 = true
                    rightMenu = r.aType == "togglemenu" and not r.b.oocOnly
                end
            end
        end
    end
    -- Left-click bound to Target keeps targeting with a modifier held (a held Shift for a
    -- keybind); a modifier+left binding of its own still wins over the wildcard.
    if leftTarget then
        EllesmereUI.SetLeftClickTarget(frame)
    else
        frame:SetAttribute("*type1", nil)
        frame:SetAttribute("*macrotext1", nil)
    end
    -- Same for right-click bound to Menu: the secure menu proxy opens with a modifier held.
    local menuMacro = rightMenu and EllesmereUI.GetSecureMenuMacro(frame)
    frame:SetAttribute("*type2", menuMacro and "macro" or nil)
    frame:SetAttribute("*macrotext2", menuMacro or nil)
    frame:SetAttribute("*clickbutton2", nil)
    if not b1 then frame:SetAttribute("type1", "none") end
    if not b2 then frame:SetAttribute("type2", "none") end
end

-- A binding list parsed and resolved once: what a binding writes is the same on
-- every frame, so the per-frame loops read it from here. Per binding: its parsed
-- key, whether that key is a direct mouse-button click, its cast paths, the
-- resolved action and, for HoverCast, the global button's macro.
local function ResolvePlan(bindings)
    local plan = {}
    for i, b in ipairs(bindings) do
        local parsed = ParseKeyString(b.key)
        local aType, spellName, macrotext = ResolveBinding(b)
        local hover = IsHoverBinding(b)
        local hoverMT
        if hover then
            if aType == "spell" then
                hoverMT = BuildMacroText(b)
                if not hoverMT then
                    hoverMT = AddTargetingClears(SpellCastLine(b, "[@mouseover" .. MOUNT_GUARD .. "]"))
                        or ("/cast [@mouseover" .. MOUNT_GUARD .. "] ")
                end
            elseif aType == "macro" then
                hoverMT = macrotext or ""
            end
        end
        plan[i] = {
            b = b, parsed = parsed, direct = UsesDirectClickAttributes(parsed),
            frame = IsFrameBinding(b), hover = hover,
            aType = aType, spellName = spellName, macrotext = macrotext, hoverMT = hoverMT,
        }
    end
    return plan
end

-- Everything an apply writes from a plan as one string: each binding's key,
-- cast paths, combat gate and resolved action in list order (a keyboard
-- binding's virtual button is its position), and the HoverCast macro. Two plans
-- that write the same attributes give the same string.
local planParts = {}
local function PlanSignature(plan)
    wipe(planParts)
    for i = 1, #plan do
        local r = plan[i]
        local b = r.b
        planParts[#planParts + 1] = b.key or ""
        planParts[#planParts + 1] = tostring(b.hovercast)
        planParts[#planParts + 1] = b.oocOnly and "1" or "0"
        planParts[#planParts + 1] = r.aType or ""
        planParts[#planParts + 1] = r.spellName or ""
        planParts[#planParts + 1] = r.macrotext or ""
        planParts[#planParts + 1] = r.hoverMT or ""
    end
    return table.concat(planParts, "\31")
end

-- The last apply's PlanSignature and binding list, which every registered frame
-- carries. A registration that paints a frame from a list resolving to anything
-- else sets regDrift: that frame then holds bindings the others lack, so the
-- next apply repaints every frame.
local appliedSig, appliedList
local regDrift = false

-- The mouse-button keys written on the frames since the last repaint, key string ->
-- parsed key. Kept apart from the bindings, whose tables the editor changes in place.
local paintedClicks = {}

-- Active-binding list shared across one synchronous registration burst (the
-- CompactUnitFrame hook firing per frame inside one Blizzard rebuild, the
-- init/regen queue drains, the all-frames sweep). GetActiveBindings walks and
-- merges the whole binding set, so recomputing it per frame dominated those
-- bursts. A burst never spans a render frame (GetTime stamp), and
-- CC_ApplyBindings -- where every settings write ends -- refreshes it in place.
local burst = {}
burst.Get = function()
    local now = GetTime()
    if burst.at ~= now then
        burst.at = now
        burst.list = GetActiveBindings()
    end
    return burst.list
end
-- The burst list's plan and signature, resolved once per list.
burst.Plan = function()
    local list = burst.Get()
    if burst.planList ~= list then
        burst.planList = list
        burst.plan = ResolvePlan(list)
        burst.sig = PlanSignature(burst.plan)
    end
    return burst.plan, list
end

local function DoRegisterFrame(frame)
    if not frame or not frame.RegisterForClicks then return end
    if not header then return end
    -- Hard guarantee: while disabled, ZERO frames touched (no RegisterForClicks/
    -- WrapScript/attribute writes) -- clicks never change unless the user enables.
    local cc = GetClickCastDB()
    if not (cc and cc.enabled) then return end
    -- No early-out on registeredFrames[frame]: re-registration MUST re-apply click
    -- attributes. EUI frames first register mid-spawn (via oUF's ClickCastFrames add);
    -- SetupUnitMenu then re-attaches the secure menu (AttachSecureUnitMenu wipes type2
    -- and re-sets the *type2 menu wildcard) and re-adds the frame -- short-circuiting
    -- would leave the menu in charge and silently revert bound right-clicks every
    -- login/reload. Every step below is idempotent/self-guarded.
    registeredFrames[frame] = true
    -- Captures native left-click target attrs ONCE so DoUnregisterFrame restores
    -- them exactly across cycles.
    if originalTargetAttrs[frame] == nil then
        originalTargetAttrs[frame] = {
            type1      = frame:GetAttribute("type1"),
            starType1  = frame:GetAttribute("*type1"),
            starMacro1 = frame:GetAttribute("*macrotext1"),
        }
    end
    frame:RegisterForClicks(GetClickDirection())
    if frame.EnableMouseWheel then frame:EnableMouseWheel(true) end
    if not wrappedFrames[frame] then
        wrappedFrames[frame] = true
        header:WrapScript(frame, "OnEnter", [[
            -- Record the hovered EUI frame (the state-driver clear guard reads it),
            -- SET the hover override binding right now if it isn't already active,
            -- so a keypress on arrival can never lose the race against the binding
            -- being set. The per-frame keyboard setup goes last so a frame binding
            -- wins a key it shares with a hover one on the frame, as clicks do.
            eui_hoverframe = self
            eui_iconhold = nil
            if not eui_hoveractive then
                control:RunAttribute("eui_hover_set")
                eui_hoveractive = true
            end
            control:RunFor(self, control:GetAttribute("eui_setup_onenter"))
        ]])
        header:WrapScript(frame, "OnLeave", [[
            -- Forget the hovered frame (so the guard stops protecting it) and run
            -- the per-frame keyboard teardown. The hover binding itself is left to
            -- the guarded state driver so moving onto a non-EUI frame keeps it;
            -- a hover key the teardown just cleared (shared key) is set again.
            -- Still inside the rect (an aura icon or other child took the mouse)
            -- with frame keys to keep: the eui_cc driver checks it ("hold"
            -- forces a re-check) and tears down on leave.
            local kbLeave = control:GetAttribute("eui_setup_onleave")
            if kbLeave and kbLeave ~= "" and self:IsUnderMouse() then
                eui_iconhold = self
                control:SetAttribute("state-eui_cc", "hold")
                return
            end
            if eui_hoverframe == self then eui_hoverframe = nil end
            control:RunFor(self, control:GetAttribute("eui_setup_onleave"))
            if eui_hoveractive then control:RunAttribute("eui_hover_shared") end
            control:RunAttribute("eui_hover_always")
        ]])
    end

    local plan, bindings = burst.Plan()
    for i = 1, #plan do
        local r = plan[i]
        if r.frame and r.b.key and r.aType then
            if r.direct then
                paintedClicks[r.b.key] = r.parsed
                SetClickAttr(frame, r.parsed, r.aType, r.spellName, r.macrotext, r.b.oocOnly)
            else
                SetKeyAttr(frame, i, r.aType, r.spellName, r.macrotext, r.b.oocOnly)
            end
        end
    end

    ConfigureCommandClicks(frame, bindings)

    -- Neutralize unbound left-click target / right-click menu defaults (see
    -- NeutralizeDefaultClicks); restored in DoUnregisterFrame on disable.
    NeutralizeDefaultClicks(frame, plan)

    if bindings ~= appliedList and burst.sig ~= appliedSig then regDrift = true end
end

local function DoUnregisterFrame(frame)
    if not registeredFrames[frame] then return end
    registeredFrames[frame] = nil

    for _, parsed in pairs(paintedClicks) do ClearClickAttr(frame, parsed) end
    ConfigureCommandClicks(frame, {})
    ClearKeyAttrs(frame, lastBindingCount)

    -- Restores the frame's NATIVE left-click target attrs captured at register
    -- time (type1, the *type1 wildcard and its macrotext; never forced to target).
    -- Menu's *type2/*macrotext2 are restored by AttachSecureUnitMenu.
    local o = originalTargetAttrs[frame]
    if o then
        frame:SetAttribute("type1", o.type1)
        frame:SetAttribute("*type1", o.starType1)
        frame:SetAttribute("*macrotext1", o.starMacro1)
    else
        -- Never captured (shouldn't happen): fall back to the raid default.
        EllesmereUI.SetLeftClickTarget(frame)
    end
    if frame._ptOwner then
        -- A party target frame has no right-click menu of its own.
        frame:SetAttribute("type2", nil)
        frame:SetAttribute("*type2", nil)
        frame:SetAttribute("*macrotext2", nil)
    elseif EllesmereUI.AttachSecureUnitMenu then
        EllesmereUI.AttachSecureUnitMenu(frame)
    else
        frame:SetAttribute("type2", "togglemenu")
    end
    -- Fully reverts click registration and removes our OnEnter/OnLeave wraps, so
    -- the frame behaves exactly as before click-casting touched it (right-click
    -- must never be left broken after a disable).
    if frame.RegisterForClicks then frame:RegisterForClicks("AnyUp") end
    if frame.EnableMouseWheel then frame:EnableMouseWheel(false) end
    if wrappedFrames[frame] then
        wrappedFrames[frame] = nil
        if header and header.UnwrapScript then
            pcall(UnwrapOwn, frame, "OnEnter")
            pcall(UnwrapOwn, frame, "OnLeave")
        end
    end
end

-------------------------------------------------------------------------------
--  Tooltip-modifier eaters (Debuff Manager "Shown on Modifier"): secure unit
--  sub-buttons laid over a unit button's debuff band. Wrapped by THIS header
--  regardless of the enabled state (the peek needs the hover tracking even
--  with click-casting off) with the standard enter/leave bodies plus:
--   * an enter-time unit sync -- the engine's mouseover reads the frame's own
--     "unit" attribute, useparent-unit only serves the Lua action path; and
--   * the peek: if the tooltip modifier is already held on entry, the unit
--     button's eaters hide so the hover falls through to the aura buttons.
--  The "eui_tipmod" state driver on this header lifts only the HOVERED unit's
--  eaters on a modifier edge (one macro-conditional check per press, nothing
--  else) and re-shows them on release. wrappedFrames is set here first,
--  so DoRegisterFrame (click attributes when enabled) never wraps them twice.
-------------------------------------------------------------------------------
local tipEaters = setmetatable({}, { __mode = "k" })
local pendingTipSync = false
local pendingTipKey = nil

local TIP_ENTER_BODY = [[
    local p = self:GetParent()
    if p then self:SetAttribute("unit", p:GetAttribute("unit")) end
    eui_hoverframe = self
    eui_iconhold = nil
    if not eui_hoveractive then
        control:RunAttribute("eui_hover_set")
        eui_hoveractive = true
    end
    control:RunFor(self, control:GetAttribute("eui_setup_onenter"))
    local k = control:GetAttribute("eui_tipmod_key")
    if k and ((k == "shift" and IsShiftKeyDown())
         or (k == "control" and IsControlKeyDown())
         or (k == "alt" and IsAltKeyDown())) then
        eui_tiphost = p
        control:RunAttribute("eui_tip_lift")
    end
]]
local TIP_LEAVE_BODY = [[
    if eui_hoverframe == self then eui_hoverframe = nil end
    control:RunFor(self, control:GetAttribute("eui_setup_onleave"))
    if eui_hoveractive then control:RunAttribute("eui_hover_shared") end
    control:RunAttribute("eui_hover_always")
]]

local function WrapTipEater(frame)
    if wrappedFrames[frame] then return end
    wrappedFrames[frame] = true
    header:WrapScript(frame, "OnEnter", TIP_ENTER_BODY)
    header:WrapScript(frame, "OnLeave", TIP_LEAVE_BODY)
    header:SetFrameRef("eui_tipadd", frame)
    header:Execute([[
        local f = self:GetFrameRef("eui_tipadd")
        local host = f:GetParent()
        eui_tipsets = eui_tipsets or newtable()
        local set = eui_tipsets[host] or newtable()
        eui_tipsets[host] = set
        set[#set + 1] = f
    ]])
end

-- Runs before every registration sweep (init, enable, regen) so an eater is
-- always wrapped with ITS bodies before DoRegisterFrame could reach it.
local function SyncTipEaters()
    if not (ccInitialized and header) then return end
    for frame in pairs(tipEaters) do WrapTipEater(frame) end
end

function ns.CC_RegisterTipEater(frame)
    tipEaters[frame] = true
    if InCombatLockdown() then
        pendingTipSync = true
    else
        SyncTipEaters()
    end
    -- Click attributes follow the enabled state like any owned unit button
    -- (self-queues to regen in combat; the sync above runs first there).
    ns.CC_RegisterFrame(frame)
end

-- A parked eater must never be re-shown by the peek: drop the header's
-- references to it. Out-of-combat only (Execute), like parking itself.
function ns.CC_ReleaseTipEater(frame)
    if not (tipEaters[frame] and ccInitialized and header) then return end
    header:SetFrameRef("eui_tipclear", frame)
    header:Execute([[
        local f = self:GetFrameRef("eui_tipclear")
        if eui_tippeeked then eui_tippeeked[f] = nil end
        if eui_hoverframe == f then eui_hoverframe = nil end
    ]])
end

-- The tooltip modifier ("shift" / "control" / "alt"), nil to disarm. Header
-- writes, so out-of-combat only; before init the key parks until CC_Init.
function ns.CC_SetTipModKey(key)
    if not (ccInitialized and header) then pendingTipKey = key or false; return end
    UnregisterStateDriver(header, "eui_tipmod")
    header:SetAttribute("eui_tipmod_key", key)
    if not key then
        header:Execute([[
            if eui_tippeeked then
                for f in pairs(eui_tippeeked) do f:Show() end
                eui_tippeeked = nil
            end
        ]])
        return
    end
    -- Lifts every eater of a unit button at once: one that gets the mouse because
    -- another hid runs no secure OnEnter (no mouse motion), so it cannot lift itself.
    header:SetAttribute("eui_tip_lift", [[
        local set = eui_tiphost and eui_tipsets and eui_tipsets[eui_tiphost]
        if not set then return end
        eui_tippeeked = eui_tippeeked or newtable()
        for i = 1, #set do
            local f = set[i]
            if f:IsShown() then
                eui_tippeeked[f] = true
                f:Hide()
            end
        end
    ]])
    header:SetAttribute("_onstate-eui_tipmod", [[
        if newstate == "held" then
            local f = eui_hoverframe
            if f and f:GetAttribute("eui_tipeater") then f = f:GetParent() end
            eui_tiphost = f
            self:RunAttribute("eui_tip_lift")
        elseif eui_tippeeked then
            for f in pairs(eui_tippeeked) do f:Show() end
            eui_tippeeked = nil
        end
    ]])
    local cond = (key == "control") and "ctrl" or key
    RegisterStateDriver(header, "eui_tipmod", "[mod:" .. cond .. "] held; shown")
end

function ns.CC_RegisterFrame(frame)
    -- Records ownership (for a later enable) without touching click behavior.
    ownedFrames[frame] = true
    local cc = GetClickCastDB()
    if not (cc and cc.enabled) then
        -- OFF: defer to any other consumer via the global ClickCastFrames table
        -- without touching click attributes, so right-click stays Blizzard-default.
        AddFrameToClickCast(frame)
        return
    end
    if not ccInitialized then tinsert(regQueue, frame); return end
    if InCombatLockdown() then tinsert(regQueue, frame); return end
    DoRegisterFrame(frame)
end

function ns.CC_UnregisterFrame(frame)
    if InCombatLockdown() then tinsert(unregQueue, frame); return end
    DoUnregisterFrame(frame)
end

local function RegisterExternalFrame(frame)
    if not ccInitialized then tinsert(regQueue, frame); return end
    local cc = GetClickCastDB()
    -- Only touches external/Blizzard frames when BOTH enabled and allFrames
    -- (externalFrames already recorded the frame, so enabling later picks it up).
    if not cc or not cc.enabled or not cc.allFrames then return end
    if InCombatLockdown() then tinsert(regQueue, frame); return end
    DoRegisterFrame(frame)
end

-- Forward-declared (defined below) so CC_SetAllFrames can register the static
-- Blizzard list at runtime.
local RegisterBlizzardFrames

function ns.CC_SetAllFrames(enabled)
    local cc = GetClickCastDB()
    if not cc then return end
    cc.allFrames = enabled
    if InCombatLockdown() then pendingApply = true; return end
    if enabled then
        -- Grabs the static Blizzard list + installs the CompactUnitFrame hook.
        -- Idempotent (self-gates, skips already-registered, hook installs once).
        if RegisterBlizzardFrames then RegisterBlizzardFrames() end
        for frame in pairs(externalFrames) do
            if not registeredFrames[frame] and not ownedFrames[frame] then
                DoRegisterFrame(frame)
            end
        end
        ns.CC_ApplyBindings()
    else
        for frame in pairs(registeredFrames) do
            if not ownedFrames[frame] then DoUnregisterFrame(frame) end
        end
    end
end

-- Trigger Bindings on Down for the two buttons that bound keys click (a unit
-- frame follows it through RegisterForClicks). A wheel notch has no release, so
-- the wheel keys all click the bind proxy, which keeps the game's own edge while
-- one is bound and the switch is off.
local function SyncKeyEdge()
    if not ccInitialized then return end
    local cc = GetClickCastDB()
    local down = (cc and cc.downClick) and true or false
    globalBtn:SetAttribute("useOnKeyDown", down)
    if wheelBound and not down then down = nil end
    bindProxy:SetAttribute("useOnKeyDown", down)
end

function ns.CC_SetDownClick(enabled)
    local cc = GetClickCastDB()
    if not cc then return end
    cc.downClick = enabled
    if InCombatLockdown() then pendingApply = true; return end
    SyncKeyEdge()
    local dir = enabled and "AnyDown" or "AnyUp"
    for frame in pairs(registeredFrames) do
        if frame.RegisterForClicks then
            frame:RegisterForClicks(dir)
        end
    end
end

-- ClickCastFrames hook
local function SetupClickCastFramesHook()
    -- Installs exactly once, only after the user enables (CC_Init/CC_SetEnabled),
    -- so a fresh disabled install never replaces the global table or perturbs others.
    if ccHookInstalled then return end
    ccHookInstalled = true
    local oldCCF = ClickCastFrames
    ClickCastFrames = setmetatable({}, {
        __newindex = function(t, frame, value)
            if value == nil or value == false then
                externalFrames[frame] = nil
                if not ownedFrames[frame] then ns.CC_UnregisterFrame(frame) end
            else
                externalFrames[frame] = true
                if not ownedFrames[frame] then RegisterExternalFrame(frame) end
            end
        end,
        __index = function(t, frame) return registeredFrames[frame] or nil end,
    })
    if oldCCF then
        for frame, val in pairs(oldCCF) do
            if val then
                externalFrames[frame] = true
                if not ownedFrames[frame] then RegisterExternalFrame(frame) end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Apply bindings to all registered frames + global button
-------------------------------------------------------------------------------
-- Writes a plan on every registered frame and the bind proxy: the keys painted
-- before come off first, then each frame binding, the Command-click routes and
-- the unbound-click defaults go on.
local function RepaintFrames(plan, bindings)
    for frame in pairs(registeredFrames) do
        for _, parsed in pairs(paintedClicks) do ClearClickAttr(frame, parsed) end
        ClearKeyAttrs(frame, lastBindingCount)
    end
    ClearKeyAttrs(bindProxy, lastBindingCount)
    wipe(paintedClicks)
    for i = 1, #plan do
        local r = plan[i]
        if r.frame and r.aType and r.direct then paintedClicks[r.b.key] = r.parsed end
    end

    for frame in pairs(registeredFrames) do
        for i = 1, #plan do
            local r = plan[i]
            if r.frame and r.aType then
                if r.direct then
                    SetClickAttr(frame, r.parsed, r.aType, r.spellName, r.macrotext, r.b.oocOnly)
                else
                    SetKeyAttr(frame, i, r.aType, r.spellName, r.macrotext, r.b.oocOnly)
                end
            end
        end
        ConfigureCommandClicks(frame, bindings)
        -- Re-neutralize unbound left/right defaults (the clear pass above may
        -- have stripped a previous binding's type<N>).
        NeutralizeDefaultClicks(frame, plan)
    end
    -- Bind proxy gets keyboard attrs too (unnamed frame fallback)
    for i = 1, #plan do
        local r = plan[i]
        if r.frame and r.aType and not r.direct then
            SetKeyAttr(bindProxy, i, r.aType, r.spellName, r.macrotext, r.b.oocOnly)
        end
    end
end

-- The bound macros as the last apply read them: for each macro binding, the
-- macro it finds (its index, or "-" while none matches) and that macro's body.
-- Empty while no active binding is a macro. UPDATE_MACROS re-applies only
-- when this changes, so an edit to a macro no binding uses costs one read.
local macroSig = ""
local macroParts = {}
local function MacroSignature(bindings)
    wipe(macroParts)
    for _, b in ipairs(bindings) do
        if b.type == "macro" then
            local idx = GetBindingMacroIndex(b)
            macroParts[#macroParts + 1] = idx and (idx .. "\30" .. (GetMacroBody(idx) or "")) or "-"
        end
    end
    return table.concat(macroParts, "\31")
end

function ns.CC_ApplyBindings()
    if not ccInitialized then pendingApply = true; return end
    if InCombatLockdown() then pendingApply = true; return end

    -- Self-heals non-canonical modifier-order keys before reading active set
    -- (so GetActiveBindings' de-dup also sees canonical keys).
    NormalizeSavedBindingKeys()
    wipe(clearMemo)

    local bindings = GetActiveBindings()
    -- Fresh list becomes the burst list: any registration later this frame
    -- reads the post-write set.
    burst.at, burst.list = GetTime(), bindings

    knownSig = ComputeKnownSignature()
    if knownSig ~= "" then
        ccEventFrame:RegisterEvent("SPELLS_CHANGED")
    else
        ccEventFrame:UnregisterEvent("SPELLS_CHANGED")
    end
    if watchCommandDemon then
        ccEventFrame:RegisterUnitEvent("UNIT_PET", "player")
    else
        ccEventFrame:UnregisterEvent("UNIT_PET")
    end

    -- Combat rez item: bags are watched only for a class with no battle rez
    -- that has a Dynamic Rez or Smart Rez binding.
    local wantRezItem = false
    if REZ_ITEMS[1] then
        local _, pClass = UnitClass("player")
        local kit = REZ_BY_CLASS[pClass]
        if not (kit and kit.battle) then
            for _, b in ipairs(bindings) do
                if b.type == "dynamicrez" or b.smartRez then wantRezItem = true; break end
            end
        end
    end
    rezItemID = wantRezItem and CarriedRezItem() or nil
    if wantRezItem then
        ccEventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
    else
        ccEventFrame:UnregisterEvent("BAG_UPDATE_DELAYED")
    end

    -- A macro binding carries a copy of its macro's text, so macros are watched
    -- only while an active binding is one: an edit, rename or delete re-applies.
    macroSig = MacroSignature(bindings)
    if macroSig ~= "" then
        ccEventFrame:RegisterEvent("UPDATE_MACROS")
    else
        ccEventFrame:UnregisterEvent("UPDATE_MACROS")
    end

    -- A "both" binding is a frame binding AND a hover binding: frame attributes
    -- for clicks on the frames, plus the hover override for nameplates / world
    -- units.
    local plan = ResolvePlan(bindings)
    local sig = PlanSignature(plan)
    burst.planList, burst.plan, burst.sig = bindings, plan, sig
    -- The frames already carry this plan unless it differs from the last apply's
    -- or a registration painted another: a spell swap that hands a key to a
    -- binding casting the same base spell (Holy Armaments flips which of its
    -- pair is known) repaints no frame. The header part below always runs: its
    -- teardown also clears override bindings a loading screen left set (the
    -- PLAYER_ENTERING_WORLD re-apply).
    if sig ~= appliedSig or regDrift then RepaintFrames(plan, bindings) end

    local enterScript, leaveScript, kbClearLines = GenerateKeyBindSnippets(bindings)
    header:SetAttribute("eui_setup_onenter", enterScript)
    header:SetAttribute("eui_setup_onleave", leaveScript)

    ---------------------------------------------------------------
    -- Hovercast + frame keyboard failsafe, unified on ONE header state driver
    -- (eui_cc, [@mouseover,exists]). Override is SET instantly on the frame's
    -- OnEnter (eui_hover_set) so a keypress on arrival never loses the race; the
    -- driver ALSO sets on "on" (covers non-EUI targets like nameplates with no
    -- OnEnter wrap) and on "off" clears + runs the keyboard failsafe, GUARDED
    -- so a transient exists==0 flicker (common in follower dungeons) while the
    -- last-hovered frame is still under the cursor can't strand it cleared.
    -- eui_hoveractive gates SetBindingClick to the become-active edge only
    -- (zero extra writes on mouse sweep). globalBtn's macro re-evaluates at
    -- cast time, so a press fires on whatever's hovered.
    -- While mounted, flying, in a vehicle or on an override bar the macro keys
    -- are left to the game: eui_hover_set reads that itself (eui_hoverguard) and
    -- clears them instead, and the driver's "guard" state runs it again when
    -- that changes with a unit under the cursor. Target and Menu keys carry no
    -- macro and stay, as self-cast keys do.
    ---------------------------------------------------------------
    -- Retires the previous driver(s) and wipes prior override bindings
    -- (teardown also resets eui_hoveractive), then rebuilds.
    UnregisterStateDriver(header, "eui_cc")
    UnregisterStateDriver(header, "eui_fbs")     -- legacy: split failsafe driver
    UnregisterStateDriver(globalBtn, "eui_mo")   -- legacy: globalBtn hover driver
    if header._ccClearScript then
        pcall(function() header:Execute(header._ccClearScript) end)
    end
    ClearHoverAttrs(globalBtn, lastHoverCount)
    ClearHoverAttrs(bindProxy, lastHoverCount)

    local hoverSetLines = {}
    local hoverClearLines = {}
    local hoverSharedLines = {}
    local hoverAlwaysLines = {}
    local guardKeys = false

    -- Keys the per-frame keyboard setup/teardown also writes on this header.
    local frameKeys = {}
    wheelBound = false
    for _, b in ipairs(bindings) do
        if IsWheelKey(b.key) then wheelBound = true end
        if IsFrameBinding(b) and b.key and not UsesDirectClickAttributes(ParseKeyString(b.key)) then
            frameKeys[b.key] = true
        end
    end
    SyncKeyEdge()

    local hi = 0
    for i = 1, #plan do
        local r = plan[i]
        if r.hover then
            hi = hi + 1
            local suffix = "eui_hc_" .. hi
            local aType = r.aType
            if aType then
                local mt = r.hoverMT
                local btn = IsWheelKey(r.b.key) and bindProxy or globalBtn
                if mt then
                    btn:SetAttribute("type-" .. suffix, "macro")
                    btn:SetAttribute("macrotext-" .. suffix, mt)
                else
                    -- menu/target carry no macro conditional, so honor oocOnly via
                    -- the combat driver (present out of combat, cleared in combat).
                    SetGatedType(btn, "type-" .. suffix, aType,
                        r.b.oocOnly and (aType == "togglemenu" or aType == "target"))
                end
                local always = mt and HasSelfFallback(r.b)
                -- A secure button drops the click when its unit does not exist.
                btn:SetAttribute("unit-" .. suffix, always and "player" or "mouseover")
                -- Routes the key/button to that button for EVERY action type
                -- (not just spell/macro): it is a SecureActionButton,
                -- which the 12.0.7 SecureUnitButton menu gate does NOT touch, so
                -- togglemenu/target work here once the click is routed to it.
                local setLine = string.format(
                    [[self:SetBindingClick(true, %q, %q, %q)]],
                    r.b.key, btn:GetName(), suffix)
                if mt and not always then
                    guardKeys = true
                    setLine = string.format(
                        [[if eui_hoverguard then self:ClearBinding(%q) else %s end]],
                        r.b.key, setLine)
                end
                hoverSetLines[#hoverSetLines + 1] = setLine
                if frameKeys[r.b.key] then
                    hoverSharedLines[#hoverSharedLines + 1] = hoverSetLines[#hoverSetLines]
                end
                -- Self-cast keys stay bound with no unit under the mouse.
                if always then
                    hoverAlwaysLines[#hoverAlwaysLines + 1] = hoverSetLines[#hoverSetLines]
                else
                    hoverClearLines[#hoverClearLines + 1] = string.format(
                        [[self:ClearBinding(%q)]], r.b.key)
                end
            end
        end
    end

    -- Hover set/clear bodies: stored as header attributes, invoked via
    -- RunAttribute from both the OnEnter wrap and the state driver, so they
    -- always run with self=header (owner of the override bindings).
    local hoverSet = table.concat(hoverSetLines, "\n")
    if guardKeys then
        hoverSet = [[eui_hoverguard = SecureCmdOptionParse("[mounted][flying][vehicleui][overridebar] guard") == "guard"]]
            .. "\n" .. hoverSet
    end
    header:SetAttribute("eui_hover_set", hoverSet)
    header:SetAttribute("eui_hover_clear", table.concat(hoverClearLines, "\n"))
    header:SetAttribute("eui_hover_shared", table.concat(hoverSharedLines, "\n"))
    local hoverAlways = table.concat(hoverAlwaysLines, "\n")
    header:SetAttribute("eui_hover_always", hoverAlways)

    -- Teardown (next rebuild): self:ClearBindings() wipes every override this
    -- header owns in one shot (safe -- they re-establish on next hover). A
    -- per-key list is fragile: when the LAST binding is unbound the state driver
    -- isn't re-registered (gate below), so it could miss an override still
    -- active from an in-progress hover, stuck firing until /reload.
    header._ccClearScript = "self:ClearBindings()\neui_hoveractive = false\neui_hoverguard = false"

    -- Self-cast keys are bound before the driver registers: registering resolves
    -- it at once, and its "on" pass then gives a key a Frames binding shares
    -- back to the frame under the cursor.
    if hoverAlways ~= "" then header:Execute(hoverAlways) end

    if #hoverSetLines > 0 or #kbClearLines > 0 then
        local fbFailsafe = table.concat(kbClearLines, "\n")
        header:SetAttribute("_onstate-eui_cc", [[
            if newstate == "hold" then return end
            -- Frame kept over an aura icon (mouseover stays its unit): re-check
            -- each driver pass; any other unit or none runs its teardown.
            if eui_iconhold then
                local f = eui_iconhold
                if (newstate == "on" or newstate == "guard") and f:IsUnderMouse() then
                    self:SetAttribute("state-eui_cc", "hold")
                else
                    eui_iconhold = nil
                    if eui_hoverframe == f then eui_hoverframe = nil end
                    self:RunFor(f, self:GetAttribute("eui_setup_onleave"))
                    if eui_hoveractive then self:RunAttribute("eui_hover_shared") end
                    self:RunAttribute("eui_hover_always")
                end
            end
            if newstate == "on" or newstate == "guard" then
                if not eui_hoveractive or (eui_hoverguard or false) ~= (newstate == "guard") then
                    self:RunAttribute("eui_hover_set")
                    eui_hoveractive = true
                    -- A rebuild under the cursor wiped the hovered frame's keys too.
                    if eui_hoverframe and eui_hoverframe:IsUnderMouse() then
                        self:RunFor(eui_hoverframe, self:GetAttribute("eui_setup_onenter"))
                    end
                end
            elseif not (eui_hoverframe and eui_hoverframe:IsUnderMouse()) then
                self:RunAttribute("eui_hover_clear")
                eui_hoveractive = false
                ]] .. fbFailsafe .. [[

                self:RunAttribute("eui_hover_always")
            end
        ]])
        -- State values are deliberately non-numeric: Blizzard's driver coerces
        -- with tonumber(newValue) or newValue, so a "1; 0" driver would arrive as
        -- NUMBER 1 and never match quoted "1" -- leaving nameplates (whose only
        -- path is this driver) permanently unbound.
        -- The driver only writes a CHANGED state and the teardown above cleared
        -- the bindings without touching it: reset it so a rebuild while a unit is
        -- moused over still delivers "on".
        header:SetAttribute("state-eui_cc", nil)
        RegisterStateDriver(header, "eui_cc", guardKeys
            and "[@mouseover,exists,nomounted,noflying,novehicleui,nooverridebar] on; [@mouseover,exists] guard; off"
            or "[@mouseover,exists] on; off")
    end

    lastBindingCount = #bindings
    lastHoverCount = hi
    appliedSig, appliedList, regDrift = sig, bindings, false
end

-------------------------------------------------------------------------------
--  Binding CRUD
-------------------------------------------------------------------------------
function ns.CC_AddSpecBinding(binding)
    local cc = GetClickCastDB()
    if not cc then return end
    local specID = GetCurrentSpecID()
    if not specID then return end
    if not cc.specs[specID] then cc.specs[specID] = {} end
    if binding.enabled == nil then binding.enabled = true end
    tinsert(cc.specs[specID], binding)
    ns.CC_ApplyBindings()
end

-- Takes the binding itself: a page drawn before a spec change still shows the
-- old spec's tiles, whose indexes mean other bindings in the current list.
function ns.CC_RemoveSpecBinding(binding)
    local cc = GetClickCastDB()
    if not cc then return end
    local specID = GetCurrentSpecID()
    local list = specID and cc.specs[specID]
    if not list then return end
    for i = 1, #list do
        if list[i] == binding then
            tremove(list, i)
            ns.CC_ApplyBindings()
            return
        end
    end
end

function ns.CC_AddGlobalBinding(binding)
    local cc = GetClickCastDB()
    if not cc then return end
    if binding.enabled == nil then binding.enabled = true end
    tinsert(cc.globals, binding)
    ns.CC_ApplyBindings()
end

function ns.CC_RemoveGlobalBinding(index)
    local cc = GetClickCastDB()
    if not cc then return end
    tremove(cc.globals, index)
    ns.CC_ApplyBindings()
end

-- Expose getters
ns.CC_GetActiveBindings  = GetActiveBindings
ns.CC_GetSpecBindings    = GetSpecBindings
ns.CC_GetGlobalBindings  = GetGlobalBindings
ns.CC_GetCurrentSpecID   = GetCurrentSpecID
ns.CC_GetCurrentSpecName = GetCurrentSpecName
ns.CC_GetCurrentSpecIcon = GetCurrentSpecIcon
ns.CC_GetClickCastDB     = GetClickCastDB

-- Bindings only compete when their key is dispatched through at least one of
-- the same paths. Frame-only and hover-only bindings may therefore share a key;
-- a "both" binding overlaps either path.
local function BindingsShareCastPath(a, b)
    return (IsFrameBinding(a) and IsFrameBinding(b))
        or (IsHoverBinding(a) and IsHoverBinding(b))
end

-- The current spec's binding that takes the key off a global binding right now,
-- or nil. The same test as GetActiveBindings: a spec binding takes the whole
-- key, whichever paths the two are cast on.
local function GetReplacingSpecBinding(globalBinding)
    if not (globalBinding.key and IsBindingActive(globalBinding)
        and MatchesGroupCtx(globalBinding)) then return nil end
    local replacing
    for _, b in ipairs(GetSpecBindings()) do
        if b.key == globalBinding.key and IsBindingActive(b) and MatchesGroupCtx(b) then
            if ns.CC_AreComplementaryReactionBindings(b, globalBinding) then return nil end
            if not replacing and IsBindingKnown(b) then replacing = b end
        end
    end
    return replacing
end

local function SpecReplacesGlobal(specBinding, globalBinding)
    return IsBindingKnown(specBinding) and MatchesGroupCtx(specBinding)
        and GetReplacingSpecBinding(globalBinding) ~= nil
end

-- Two bindings whose Active In choices share no content are never applied at
-- the same time, so neither can take the other's key.
local function BindingsShareCtx(a, b)
    for _, ctx in ipairs(CC_CTX_ORDER) do
        if CtxEnabled(a, ctx) and CtxEnabled(b, ctx) then return true end
    end
    return false
end

-- Calls fn for every OTHER active binding sharing the key, cast path and some
-- Active In content, over the globals and the active spec only (other specs
-- are never active at the same time). With side (the list excludeBinding is in,
-- "global" or "spec") a spec binding and a global one it replaces count across
-- cast paths too. fn gets the binding and its list ("global" or "spec");
-- returning true stops the walk; returns whether it stopped.
local function ForEachKeySharer(excludeBinding, fn, side)
    local keyStr = excludeBinding.key
    local cc = keyStr and GetClickCastDB()
    if not cc then return false end
    for _, b in ipairs(cc.globals) do
        if b ~= excludeBinding and IsBindingActive(b) and b.key == keyStr
            and BindingsShareCtx(excludeBinding, b)
            and (BindingsShareCastPath(excludeBinding, b)
                or (side == "spec" and SpecReplacesGlobal(excludeBinding, b))) and fn(b, "global") then
            return true
        end
    end
    local specID = GetCurrentSpecID()
    local activeList = specID and cc.specs[specID]
    if activeList then
        for _, b in ipairs(activeList) do
            if b ~= excludeBinding and IsBindingActive(b) and b.key == keyStr
                and BindingsShareCtx(excludeBinding, b)
                and (BindingsShareCastPath(excludeBinding, b)
                    or (side == "global" and SpecReplacesGlobal(b, excludeBinding))) and fn(b, "spec") then
                return true
            end
        end
    end
    return false
end

-- Finds all bindings (excluding the given one, which is in the side list) that
-- compete for its key; returns a list of names or an empty table. A spell the
-- character has not got never owns the key, so it neither raises nor receives a
-- conflict. A preset, Target Unit, Context Menu or Frames macro competes in its
-- own list only, where one of the two never fires; a global one that a spec
-- binding takes the key from dims instead (GetReplacingSpecBinding).
local function FindKeyConflicts(keyStr, excludeBinding, side)
    if not keyStr or not IsBindingKnown(excludeBinding) then return {} end
    local conflicts = {}
    local ownList = not IsReactionBinding(excludeBinding)
    ForEachKeySharer(excludeBinding, function(b, list)
        if ownList and list ~= side then return end
        if not ns.CC_AreComplementaryReactionBindings(excludeBinding, b) and IsBindingKnown(b) then
            -- A pinned WoW Forever rank is listed with its rank.
            local rank = ns.CC_GetBindingRankText(b)
            conflicts[#conflicts + 1] = rank and (ns.CC_GetBindingName(b) .. " (" .. rank .. ")")
                or ns.CC_GetBindingName(b)
        end
    end, side)
    return conflicts
end

-- An untalented spell only dims when another binding shares its key: that is
-- the one that lost its key. Alone on a key it looks like any other binding.
local function AnyTrue() return true end
local function IsShadowedBinding(binding)
    return not IsBindingKnown(binding) and ForEachKeySharer(binding, AnyTrue)
end

-------------------------------------------------------------------------------
--  Enable / disable sweep
-------------------------------------------------------------------------------
-- Registers the Blizzard default unit frames + party pool + dynamic raid frames.
-- Self-gated on enabled+allFrames (via RegisterExternalFrame); the CompactUnitFrame
-- hook installs at most once.
local blizzHookInstalled = false
-- Assigns to the forward-declared upvalue above (so CC_SetAllFrames can call it).
function RegisterBlizzardFrames()
    local cc = GetClickCastDB()
    if not (cc and cc.enabled and cc.allFrames) then return end
    local blizzNames = {
        "PlayerFrame", "TargetFrame", "TargetFrameToT",
        "FocusFrame", "FocusFrameToT", "PetFrame",
    }
    for i = 1, 5 do blizzNames[#blizzNames + 1] = "Boss" .. i .. "TargetFrame" end
    for _, name in ipairs(blizzNames) do
        local f = _G[name]
        if f then
            externalFrames[f] = true
            RegisterExternalFrame(f)
        end
    end
    if PartyFrame and PartyFrame.PartyMemberFramePool then
        for mf in PartyFrame.PartyMemberFramePool:EnumerateActive() do
            externalFrames[mf] = true
            RegisterExternalFrame(mf)
            if mf.PetFrame then
                externalFrames[mf.PetFrame] = true
                RegisterExternalFrame(mf.PetFrame)
            end
        end
    end
    -- CompactUnitFrames (Blizzard raid frames) are created dynamically; the hook
    -- installs once and self-gates via RegisterExternalFrame (enabled+allFrames).
    if not blizzHookInstalled and CompactUnitFrame_SetUpFrame then
        blizzHookInstalled = true
        hooksecurefunc("CompactUnitFrame_SetUpFrame", function(frame)
            if not frame then return end
            if frame.IsForbidden and frame:IsForbidden() then return end
            -- Frames the raid module parked under its hidden parent (the whole
            -- CompactRaidFrameContainer, the raid-style party members) can never
            -- be clicked, yet Blizzard re-runs SetUpFrame on every one of them
            -- for every roster change -- a full binding pass per hidden frame
            -- per roster event, all wasted. Skip them; a frame that later leaves
            -- the hidden parent registers on its next SetUpFrame.
            local hiddenParent = ns._blizzHiddenParent
            if hiddenParent then
                local p, depth = frame:GetParent(), 0
                while p and depth < 6 do
                    if p == hiddenParent then return end
                    p = p:GetParent()
                    depth = depth + 1
                end
            end
            local ok, name = pcall(frame.GetName, frame)
            if ok and name and not name:match("^NamePlate") then
                externalFrames[frame] = true
                RegisterExternalFrame(frame)
            end
        end)
    end
end

-- Toggles click-casting with a full register/restore sweep: enabling installs
-- the global hook + registers owned/external frames; disabling returns EVERY
-- touched frame to native click behavior (right-click never left broken).
-- Defers to PLAYER_REGEN_ENABLED in combat.
function ns.CC_SetEnabled(enabled)
    local cc = GetClickCastDB()
    if not cc then return end
    cc.enabled = enabled
    if not ccInitialized then return end
    if InCombatLockdown() then pendingSetEnabled = enabled; pendingApply = true; return end
    if enabled then
        -- Hand owned frames back to any other consumer before taking over, so it
        -- drops its bindings and we don't double-bind. Must run BEFORE the proxy
        -- replaces the global table (RemoveFrameFromClickCast no-ops once it has).
        for frame in pairs(ownedFrames) do RemoveFrameFromClickCast(frame) end
        SetupClickCastFramesHook()
        SyncTipEaters()
        for frame in pairs(ownedFrames) do
            if not registeredFrames[frame] then DoRegisterFrame(frame) end
        end
        if cc.allFrames then
            RegisterBlizzardFrames()
            for frame in pairs(externalFrames) do
                if not registeredFrames[frame] and not ownedFrames[frame] then
                    DoRegisterFrame(frame)
                end
            end
        end
        ns.CC_ApplyBindings()
    else
        -- Clears applied attributes first (CC_ApplyBindings uses the last-applied
        -- set), then reverts every frame to native (type1/type2, AnyUp, wheel, wraps).
        ns.CC_ApplyBindings()
        local list = {}
        for frame in pairs(registeredFrames) do list[#list + 1] = frame end
        for _, frame in ipairs(list) do DoUnregisterFrame(frame) end
        -- The unregister above dropped the eaters' wraps with everyone else's;
        -- the peek needs them back even with click-casting off.
        SyncTipEaters()
    end
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
-- Spec data can lag PLAYER_ENTERING_WORLD by a few frames at login; applying
-- bindings too early drops SPEC-scoped bindings to GLOBAL with nothing to
-- re-apply them (PLAYER_SPECIALIZATION_CHANGED doesn't fire on plain login).
-- Polls until GetCurrentSpecID resolves, then reapplies; safe with no spec
-- (cap stops the poll; a later spec pick fires the event instead).
local specReadyTicker
local function ReapplyWhenSpecReady()
    if InCombatLockdown() then pendingApply = true; return end
    -- WoW Forever characters have no spec to wait for.
    if GetCurrentSpecID() or EllesmereUI.IS_FOREVER then ns.CC_ApplyBindings(); return end
    -- Spec not ready: only start the readiness poll when enabled -- a disabled
    -- install has nothing to re-apply, so polling would be idle cost otherwise.
    local cc = GetClickCastDB()
    if not (cc and cc.enabled) then return end
    if specReadyTicker then return end
    local tries = 0
    specReadyTicker = C_Timer.NewTicker(0.25, function(t)
        tries = tries + 1
        if GetCurrentSpecID() then
            t:Cancel(); specReadyTicker = nil
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        elseif tries >= 20 then  -- ~5s safety cap: the char has no spec
            t:Cancel(); specReadyTicker = nil
            -- Still apply: the global bindings do not need a spec (WoW Forever
            -- characters and low-level ones have none).
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        end
    end)
end

local function OnCCEvent(self, event)
    if event == "PLAYER_REGEN_ENABLED" then
        local cc = GetClickCastDB()
        -- Eater wraps first: DoRegisterFrame below must find them already wrapped.
        if pendingTipSync then pendingTipSync = false; SyncTipEaters() end
        -- Apply a deferred enable/disable sweep that was requested during combat.
        if pendingSetEnabled ~= nil then
            local v = pendingSetEnabled
            pendingSetEnabled = nil
            ns.CC_SetEnabled(v)
        end
        local enabled = cc and cc.enabled
        local allF = cc and cc.allFrames
        for _, frame in ipairs(regQueue) do
            -- Never register while disabled (DoRegisterFrame also self-gates).
            if enabled and (ownedFrames[frame] or allF) then DoRegisterFrame(frame) end
        end
        wipe(regQueue)
        for _, frame in ipairs(unregQueue) do DoUnregisterFrame(frame) end
        wipe(unregQueue)
        if pendingApply then pendingApply = false; ns.CC_ApplyBindings() end
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
    elseif event == "SPELLS_CHANGED" or event == "UNIT_PET" then
        -- A talent or loadout swap that moved a bound spell in or out of the
        -- book; the apply re-resolves which binding owns each key.
        if ComputeKnownSignature() ~= knownSig then
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        -- Re-applies only when the carried combat rez item changed.
        if CarriedRezItem() ~= rezItemID then
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        end
    elseif event == "UPDATE_MACROS" then
        -- A macro was created, edited, renamed or deleted: re-applies only when a
        -- bound macro now resolves or reads differently.
        if MacroSignature(GetActiveBindings()) ~= macroSig then
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- Solo <-> party <-> raid transitions change which bindings are active.
        -- GROUP_ROSTER_UPDATE fires every join, leave, promote and zone-in, so
        -- only act when the context changed.
        local ctx = CurrentCtx()
        if ctx ~= lastRosterCtx then
            lastRosterCtx = ctx
            if not InCombatLockdown() then ns.CC_ApplyBindings() else pendingApply = true end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Reapplies after zone/loading (OnLeave may not fire during transitions,
        -- so stuck frame-bindings need clearing); waits for spec via
        -- ReapplyWhenSpecReady so login doesn't drop spec-scoped bindings to global.
        ReapplyWhenSpecReady()
    end
end

-------------------------------------------------------------------------------
--  Init
-------------------------------------------------------------------------------
function ns.CC_Init()
    if ccInitialized then return end
    if not ns.db then return end
    -- The other addon would bind the same clicks, so click-casting goes off. cliqueAsk stays until the
    -- login popup is answered, or turns click-casting back on once the conflict is gone.
    local ccDB = GetClickCastDB()
    if C_AddOns.IsAddOnLoaded("Clique") then
        if ccDB.enabled then ccDB.enabled, ccDB.cliqueAsk = false, true end
    elseif ccDB.cliqueAsk then
        ccDB.enabled, ccDB.cliqueAsk = true, nil
    end

    -- StateTemplate (not BaseTemplate): only it carries the OnAttributeChanged script
    -- (SecureHandler_StateOnAttributeChanged) that dispatches "_onstate-<id>" -- under
    -- BaseTemplate the driver would write the state but nothing listens, so hovercast
    -- would only work via the OnEnter wrap (everywhere except nameplates). Same
    -- SecureHandler_OnLoad, so Execute/ WrapScript/RunAttribute are unchanged.
    header = CreateFrame("Frame", "EUIClickCastHeader", UIParent, "SecureHandlerStateTemplate")
    ns._ccHeader = header

    bindProxy = CreateFrame("Button", "EUIClickCastBindProxy", UIParent,
        "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
    bindProxy:RegisterForClicks("AnyDown", "AnyUp")
    bindProxy:SetSize(1, 1); bindProxy:SetAlpha(0)
    bindProxy:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -100, 100)
    bindProxy:Show()
    ns._ccBindProxy = bindProxy
    header:SetFrameRef("bindProxy", bindProxy)

    globalBtn = CreateFrame("Button", "EUIClickCastGlobalBtn", UIParent,
        "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
    globalBtn:RegisterForClicks("AnyDown", "AnyUp")
    globalBtn:EnableMouse(false)
    globalBtn:SetSize(1, 1); globalBtn:SetAlpha(0)
    globalBtn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -200, 100)
    globalBtn:Show()
    ns._ccGlobalBtn = globalBtn

    header:SetAttribute("eui_setup_onenter", "")
    header:SetAttribute("eui_setup_onleave", "")
    header:SetAttribute("eui_hover_set", "")
    header:SetAttribute("eui_hover_clear", "")
    header:SetAttribute("eui_hover_shared", "")
    header:SetAttribute("eui_hover_always", "")

    -- Shell-pool adoption (ns.TakeShell, main file) so this frame's event tree
    -- bills to click-cast, not the parent addon's lifecycle dispatch.
    ccEventFrame = (ns.TakeShell and ns.TakeShell()) or CreateFrame("Frame")
    ccEventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    -- The player's own spec only: unfiltered, every group member's spec change
    -- re-applied every binding.
    ccEventFrame:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    ccEventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    ccEventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    ccEventFrame:SetScript("OnEvent", OnCCEvent)

    ccInitialized = true

    -- Tooltip-modifier eaters: wrapped whatever the enabled state (before the
    -- registration sweep below), and a key parked before init applies now.
    SyncTipEaters()
    if pendingTipKey ~= nil then
        local k = pendingTipKey
        pendingTipKey = nil
        ns.CC_SetTipModKey(k or nil)
    end

    -- Only touches frames when enabled: a fresh/default install registers
    -- nothing, so clicks stay Blizzard-default. Enabling later runs the same
    -- sweep via CC_SetEnabled.
    local cc = GetClickCastDB()
    if cc and cc.enabled then
        SetupClickCastFramesHook()
        for _, frame in ipairs(regQueue) do DoRegisterFrame(frame) end
        wipe(regQueue)
        ns.CC_ApplyBindings()
        RegisterBlizzardFrames()
    else
        wipe(regQueue)
    end
end

-------------------------------------------------------------------------------
--  Reused option surfaces: the three picker popups (Add Global Binding, Add
--  New, Quickbind) and the spell strip are built once per session and
--  re-dressed on every open or page build. Their icon cells are pooled by
--  index: a refill re-dresses the cells it needs and hides the rest.
-------------------------------------------------------------------------------
local ccPickers = {}

local function CC_GetActionItems()
    return {
        { type = "target", name = EllesmereUI.L("Target Unit"), icon = ACTION_ICONS.target },
        { type = "menu", name = EllesmereUI.L("Context Menu"), icon = ACTION_ICONS.menu },
    }
end

-- Picker grid cell i on child, made on first use: a button holding a 32px
-- icon and a hidden accent hover border (its label comes with its first use).
local function CC_PickerCell(child, i, PP, accent)
    local cells = child._cells
    if not cells then cells = {}; child._cells = cells end
    local cell = cells[i]
    if cell then return cell end
    cell = CreateFrame("Button", nil, child)
    local iconFr = CreateFrame("Frame", nil, cell)
    iconFr:SetSize(32, 32)
    local iconTx = iconFr:CreateTexture(nil, "ARTWORK")
    iconTx:SetAllPoints()
    iconTx:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local iconBd = CreateFrame("Frame", nil, iconFr)
    iconBd:SetAllPoints()
    iconBd:SetFrameLevel(iconFr:GetFrameLevel() + 1)
    iconBd:Hide()
    if PP then PP.CreateBorder(iconBd, accent.r, accent.g, accent.b, 1, 2) end
    cell._icon, cell._tex, cell._bd = iconFr, iconTx, iconBd
    cells[i] = cell
    return cell
end

-- Picker grid divider line above row r (r >= 1), made on first use.
local function CC_PickerDivider(child, r, PP)
    local divs = child._divs
    if not divs then divs = {}; child._divs = divs end
    local div = divs[r]
    if not div then
        div = child:CreateTexture(nil, "ARTWORK")
        div:SetColorTexture(1, 1, 1, 0.06)
        if PP then PP.DisablePixelSnap(div) end
        divs[r] = div
    end
    return div
end

-- Replays OnEnter on the first of cells 1..n that holds the mouse focus: a
-- cell reused in place keeps the focus, so it never gets the OnEnter a new
-- cell under the cursor would. Returns true when one did.
local function CC_ReplayFocusEnter(cells, n)
    local foci = GetMouseFoci and GetMouseFoci()
    if not (cells and foci) then return false end
    for k = 1, #foci do
        local f = foci[k]
        for i = 1, n do
            if cells[i] == f then
                local onEnter = f:GetScript("OnEnter")
                if onEnter then onEnter(f) end
                return true
            end
        end
    end
    return false
end

-- Ends a picker refill of n cells over rows rows: hides the unused cells and
-- divider lines, then replays the focused cell's OnEnter.
local function CC_PickerFinish(child, n, rows)
    local cells = child._cells
    if cells then
        for i = n + 1, #cells do cells[i]:Hide() end
    end
    local divs = child._divs
    if divs then
        for r = max(rows, 1), #divs do divs[r]:Hide() end
    end
    CC_ReplayFocusEnter(cells, n)
end

-------------------------------------------------------------------------------
--  Options Page Builder
--  Layout: Left sidebar (Global) | Center (Options + Per-Binding) | Right sidebar (Spec)
--  Sidebars are 1:1 replica of Buff Manager tile style.
-------------------------------------------------------------------------------
function ns.CC_BuildPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local db = ns.db
    if not db then return 0 end
    -- Options page pool (EllesmereUI_FramePool.lua): everything below builds on
    -- the page's kept root, so the next render hands the same frames out again
    -- (in creation order) instead of making new ones. The session-wide picker
    -- popups and the spell strip hang from UIParent and the panel: plain new frames.
    local CreateFrame = POOL.CreateFrame
    -- A handler's own tail after a setter that renders the page again stops once
    -- its widget was dressed again (that render painted it, maybe as another row's).
    local PoolGen = POOL.Gen

    local cc = GetClickCastDB()
    if not cc then return 0 end

    local fontPath = (EllesmereUI.GetFontPath("raidFrames")) or "Fonts\\FRIZQT__.TTF"
    local outlineFlag = (EllesmereUI.GetFontOutlineFlag("raidFrames")) or ""
    local useShadow = not EllesmereUI.GetFontUseShadow or EllesmereUI.GetFontUseShadow("raidFrames")
    local accentColor = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }

    -- The page root bypasses the scroll system (like BM does)
    local scrollFrame = EllesmereUI._scrollFrame
    if not scrollFrame then return 0 end
    local visibleH = scrollFrame:GetHeight()
    local parentW = scrollFrame:GetWidth()

    -- The refreshers this render registers replace the previous render's (it
    -- runs outside a page pass too: RebuildPage, the deferred renders).
    EllesmereUI._BeginRootRender("rf.cc")
    if ns._ccGridPopup then ns._ccGridPopup:Hide(); ns._ccGridPopup = nil end
    if ns._ccSpecPopup then ns._ccSpecPopup:Hide(); ns._ccSpecPopup = nil end
    -- QB popup is NOT cleaned up here -- it stays open during rebuilds
    -- The spell strip (parented to the panel) is re-dressed further down.
    if ns._ccSpellStrip then ns._ccSpellStrip:Hide() end

    -- One root for the session (the options page pool): every render dresses
    -- it again, and its reset is the previous render's teardown.
    local root = POOL.Kept(ns, "ccRoot", "Frame", scrollFrame)
    root:SetSize(parentW, visibleH)
    root:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 0, 0)
    root:SetFrameLevel(scrollFrame:GetFrameLevel() + 1)
    ns._ccRoot = root

    local TILE_H       = 56
    local ICON_SZ      = 36
    local ADD_BTN_H    = 30
    local ADD_BTN_PAD  = 10
    local SPELL_STRIP_W = 57  -- narrow spell icon strip (outside the root, on EUI window edge)
    local SIDEBAR_PCT  = 0.24
    local sidebarW     = floor(parentW * SIDEBAR_PCT)
    local centerW      = parentW - sidebarW * 2

    -- StyleFont dresses a font string the way MakeFont makes one; the reused
    -- picker strings are re-dressed with it on every open.
    local function StyleFont(fs, size, r, g, b, a)
        EllesmereUI.PrimeFontShadow(fs, outlineFlag == "" and useShadow)
        fs:SetFont(fontPath, size, outlineFlag)
        fs:SetTextColor(r or 1, g or 1, b or 1, a or 1)
    end
    local function MakeFont(p, size, r, g, b, a)
        local fs = p:CreateFontString(nil, "OVERLAY")
        StyleFont(fs, size, r, g, b, a)
        return fs
    end

    -- Dresses pooled picker cell i of child for one grid slot the way a new
    -- cell starts: icon (dimmed when already bound), hidden hover border, and
    -- the label (text; nil when its row has none) lblGap above the icon.
    -- Returns the cell, its hover border and its label.
    local function DressPickerCell(child, i, x, y, w, h, icon, dimmed, text, lblSize, lblGap)
        local cell = CC_PickerCell(child, i, PP, accentColor)
        cell:SetSize(w, h)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", child, "TOPLEFT", x, y)
        cell:Show()
        local iconFr, iconTx, iconBd = cell._icon, cell._tex, cell._bd
        iconTx:SetTexture(icon or 134400)
        iconTx:SetAlpha(dimmed and 0.3 or 1)
        iconBd:Hide()
        if PP then PP.SetBorderColor(iconBd, accentColor.r, accentColor.g, accentColor.b, 1) end
        iconFr:ClearAllPoints()
        local lbl = cell._lbl
        if text then
            if lbl then
                StyleFont(lbl, lblSize, 1, 1, 1, dimmed and 0.3 or 0.7)
            else
                lbl = MakeFont(cell, lblSize, 1, 1, 1, dimmed and 0.3 or 0.7)
                cell._lbl = lbl
            end
            lbl:SetAlpha(1)
            lbl:ClearAllPoints()
            lbl:SetPoint("TOP", cell, "TOP", 0, 0)
            lbl:SetWidth(w + 4)
            lbl:SetJustifyH("CENTER"); lbl:SetWordWrap(false)
            lbl:SetText(text)
            lbl:Show()
            iconFr:SetPoint("TOP", lbl, "BOTTOM", 0, -lblGap)
            return cell, iconBd, lbl
        end
        if lbl then lbl:Hide() end
        iconFr:SetPoint("TOP", cell, "TOP", 0, 0)
        return cell, iconBd, nil
    end

    -- Selected binding state (persists across rebuilds via namespace)
    local selectedBinding = nil
    local selectedSide = ns._ccSelSide
    local selectedIndex = ns._ccSelIndex
    if selectedSide == "global" and selectedIndex then
        selectedBinding = cc.globals[selectedIndex]
    elseif selectedSide == "spec" and selectedIndex then
        local sb = GetSpecBindings()
        selectedBinding = sb[selectedIndex]
    end

    -- Lookup sets for already-bound spells/macros/items (used to dim in popups + strip)
    local boundSpells, boundMacros, boundItems = {}, {}, {}
    for _, b in ipairs(GetGlobalBindings()) do
        if b.spell then boundSpells[ns.CC_SpellBoundKey(b.spellID, b.spell, b.rankPinned)] = true end
        MarkBoundMacro(boundMacros, b)
        local itemKey = b.itemSlot or b.itemName
        if itemKey then boundItems[itemKey] = true end
    end
    for _, b in ipairs(GetSpecBindings()) do
        if b.spell then boundSpells[ns.CC_SpellBoundKey(b.spellID, b.spell, b.rankPinned)] = true end
        MarkBoundMacro(boundMacros, b)
        local itemKey = b.itemSlot or b.itemName
        if itemKey then boundItems[itemKey] = true end
    end
    local _, pClass = UnitClass("player")
    local hasDispel, hasExternal, hasDynamicRez = false, false, false
    for _, gb in ipairs(GetGlobalBindings()) do
        if gb.enabled and gb.key then
            if gb.type == "dispel" then hasDispel = true end
            if gb.type == "external" then hasExternal = true end
            if gb.type == "dynamicrez" then hasDynamicRez = true end
        end
    end
    if hasDispel then
        for _, sp in ipairs(DispelPresetSpells(pClass)) do
            -- Matches the localized name stored by the spell picker, so
            -- "already bound" dimming works on non-English clients.
            local n = (C_Spell.GetSpellName and C_Spell.GetSpellName(sp.id)) or sp.name
            boundSpells[n] = true
        end
    end
    if hasExternal then
        for _, sp in ipairs(ClassPresetSpells(EXTERNAL_SPELLS, pClass)) do
            local n = (C_Spell.GetSpellName and C_Spell.GetSpellName(sp.id)) or sp.name
            boundSpells[n] = true
        end
    end
    if hasDynamicRez then
        local kit = REZ_BY_CLASS[pClass]
        if kit then
            for _, slot in pairs(kit) do
                -- Every rank of a slot shares one name.
                local sid = type(slot) == "table" and slot[1] or slot
                local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(sid)
                if name then boundSpells[name] = true end
            end
        end
    end

    -- Keybind capture button builder (Party Mode pattern).
    local function BuildKeybindButton(parentFrame, width, getCurrentKey, onKeySet, onKeyClear)
        local KB_H = 30
        local kbBtn = CreateFrame("Button", nil, parentFrame)
        kbBtn:SetSize(width, KB_H)
        kbBtn:SetFrameLevel(parentFrame:GetFrameLevel() + 2)
        kbBtn:RegisterForClicks("AnyUp")
        local kbBg = EllesmereUI.SolidTex(kbBtn, "BACKGROUND",
            EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
        kbBg:SetAllPoints()
        kbBtn._border = EllesmereUI.MakeRoundedBorder(kbBtn, 1, 1, 1, EllesmereUI.DD_BRD_A, kbBg)
        local kbLbl = EllesmereUI.MakeFont(kbBtn, 13, nil, 1, 1, 1)
        kbLbl:SetAlpha(EllesmereUI.DD_TXT_A)
        kbLbl:SetPoint("CENTER")

        local listening = false
        local function RefreshLabel()
            local key = getCurrentKey and getCurrentKey()
            kbLbl:SetText(key and ns.CC_FormatKey(key) or EllesmereUI.L("Not Bound"))
        end
        RefreshLabel()

        local OnWheel  -- set below; on the button only while listening

        local function RestingLook()
            kbBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
            if kbBtn._border and kbBtn._border.SetColor then kbBtn._border:SetColor(1, 1, 1, EllesmereUI.DD_BRD_A) end
        end

        -- Stops capturing: disables keyboard + wheel so the page scrolls
        -- normally again. A wheel script takes the wheel by itself (Blizzard's
        -- own key binding capture turns it on and off this way), so it goes too.
        local function StopListening()
            listening = false
            kbBtn:EnableKeyboard(false)
            kbBtn:SetScript("OnMouseWheel", nil)
            kbBtn:EnableMouseWheel(false)
            -- OnLeave keeps the hover look while listening; drop it once capture ends.
            if not kbBtn:IsMouseOver() then RestingLook() end
            RefreshLabel()
        end

        -- Runs a key setter; false once it rendered the page again: that
        -- render dressed this button again (maybe as another row's), painted
        -- it and dropped the capture (the row's OnHide below).
        local function SetKey(fn, v)
            local gen = PoolGen(kbBtn)
            if fn then fn(v) end
            return PoolGen(kbBtn) == gen
        end

        kbBtn:SetScript("OnClick", function(self, button)
            if not listening then
                if button == "LeftButton" then
                    listening = true
                    kbLbl:SetText(EllesmereUI.L("Press a key, click, or scroll..."))
                    kbBtn:EnableKeyboard(true)
                    kbBtn:SetScript("OnMouseWheel", OnWheel)
                    kbBtn:EnableMouseWheel(true)
                elseif button == "RightButton" then
                    if SetKey(onKeyClear) then RefreshLabel() end
                end
                return
            end
            -- While listening, any click is a binding (including bare left-click).
            local mods = ns.CC_GetModifierPrefix()
            local normalized = MOUSE_BUTTON_MAP[button] or ("BUTTON" .. (button:match("%d+") or button))
            if SetKey(onKeySet, mods .. normalized) then StopListening() end
        end)

        kbBtn:SetScript("OnKeyDown", function(self, key)
            -- SetPropagateKeyboardInput is blocked in combat on every frame; the
            -- page closes as combat starts, so this stands aside like the
            -- Quickbind cells.
            if InCombatLockdown() then return end
            if not listening then self:SetPropagateKeyboardInput(true); return end
            if MODIFIER_KEYS[key] then
                self:SetPropagateKeyboardInput(true); return
            end
            self:SetPropagateKeyboardInput(false)
            if key == "ESCAPE" then
                StopListening(); return
            end
            local captured = ns.CC_CaptureKey(key)
            if not captured then return end
            if SetKey(onKeySet, captured) then StopListening() end
        end)

        -- Scroll-wheel binding only via this capture button (never Quickbind);
        -- wheel is taken only while listening (OnClick sets this handler,
        -- StopListening clears it). MOUSEWHEELUP/DOWN bind through the keybind
        -- path (SetBindingClick), same as keyboard keys.
        OnWheel = function(self, delta)
            if not listening then return end
            local mods = ns.CC_GetModifierPrefix()
            local wheel = delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"
            if SetKey(onKeySet, mods .. wheel) then StopListening() end
        end

        kbBtn:SetScript("OnEnter", function(self)
            kbBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_HA)
            if kbBtn._border and kbBtn._border.SetColor then kbBtn._border:SetColor(1, 1, 1, 0.3) end
            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Left-click to set keybind.\nRight-click to clear."))
        end)
        kbBtn:SetScript("OnLeave", function()
            EllesmereUI.HideWidgetTooltip()
            if not listening then RestingLook() end
        end)

        parentFrame:SetScript("OnHide", function()
            if listening then StopListening() end
        end)

        kbBtn._refresh = RefreshLabel
        return kbBtn
    end

    -- Every tile's marks painter, so a setting that changes which bindings run
    -- updates the marks in place where a render would close its open list.
    local tileMarks = {}
    local function ApplyAndPaintMarks()
        ns.CC_ApplyBindings()
        for _, paint in ipairs(tileMarks) do paint() end
    end

    -- Sidebar tile builder (BM replica).
    local function BuildTile(scrollChild, tileY, binding, isSelected, side, idx, onSelect, onDelete)
        local tile = CreateFrame("Button", nil, scrollChild)
        tile:SetSize(sidebarW, TILE_H)
        tile:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, tileY)
        tile:SetFrameLevel(scrollChild:GetFrameLevel() + 1)

        local tileBg = tile:CreateTexture(nil, "BACKGROUND")
        tileBg:SetAllPoints()
        tileBg:SetColorTexture(1, 1, 1, isSelected and 0.06 or 0)

        if isSelected then
            local accent = tile:CreateTexture(nil, "ARTWORK", nil, 2)
            accent:SetSize(2, TILE_H)
            accent:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
            accent:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1)
        end

        local iconFrame = CreateFrame("Frame", nil, tile)
        iconFrame:SetSize(ICON_SZ, ICON_SZ)
        iconFrame:SetPoint("LEFT", tile, "LEFT", 8, 0)
        local iconTex = iconFrame:CreateTexture(nil, "ARTWORK")
        iconTex:SetAllPoints()
        iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        iconTex:SetTexture(ns.CC_GetBindingIcon(binding))
        if PP then
            local iBdr = CreateFrame("Frame", nil, iconFrame)
            iBdr:SetAllPoints(); iBdr:SetFrameLevel(iconFrame:GetFrameLevel() + 1)
            PP.CreateBorder(iBdr, 0, 0, 0, 0.6, 1)
        end

        local textX = 8 + ICON_SZ + 8
        local title = MakeFont(tile, 13, 1, 1, 1, 1)
        title:SetPoint("TOPLEFT", tile, "TOPLEFT", textX, -8)
        title:SetPoint("RIGHT", tile, "RIGHT", -30, 0)
        title:SetJustifyH("LEFT"); title:SetWordWrap(false)
        title:SetText(EllesmereUI.L(ns.CC_GetBindingName(binding)))

        local keySub = MakeFont(tile, 11, 0.75, 0.75, 0.75, 0.65)
        keySub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
        keySub:SetPoint("RIGHT", tile, "RIGHT", -30, 0)
        keySub:SetJustifyH("LEFT"); keySub:SetWordWrap(false)
        -- A pinned WoW Forever rank names its rank beside the key.
        local rankTxt = ns.CC_GetBindingRankText(binding)
        keySub:SetText((binding.key and ns.CC_FormatKey(binding.key) or EllesmereUI.L("Not Bound"))
            .. (rankTxt and ("  -  " .. rankTxt) or ""))

        local untalented, replacedBy, warning, warningTooltip
        local function PaintMarks()
            -- A spell the character has not got right now dims when another binding
            -- took its key; the binding stays for the loadout that has it.
            untalented = (side == "spec" or side == "global") and IsShadowedBinding(binding)
            -- So does a global binding whose key a binding of the shown spec took.
            replacedBy = side == "global" and GetReplacingSpecBinding(binding)
            local dim = untalented or replacedBy
            iconTex:SetAlpha(dim and 0.35 or 1)
            title:SetAlpha(dim and 0.45 or 1)
            keySub:SetAlpha(dim and 0.45 or 1)
            -- SetAlpha also writes a text color's alpha: the key line's own goes back.
            if not dim then keySub:SetTextColor(0.75, 0.75, 0.75, 0.65) end

            -- Complementary Friendly/Harmful spell pairs may share a key. Mark only
            -- real collisions, positioned in the sidebar action area so the marker
            -- never obscures the spell icon.
            if warning then warning:Hide() end
            if not ((side == "spec" or side == "global")
                and IsBindingActive(binding) and binding.key) then return end
            local conflicts = FindKeyConflicts(binding.key, binding, side)
            if #conflicts == 0 then return end
            local lines = {
                EllesmereUI.L("Conflicting Keybind"),
                EllesmereUI.Lf("%s is also assigned to:", ns.CC_FormatKey(binding.key)),
            }
            for _, name in ipairs(conflicts) do
                lines[#lines + 1] = "- " .. EllesmereUI.L(name)
            end
            warningTooltip = table.concat(lines, "\n")
            if not warning then
                warning = CreateFrame("Button", nil, tile)
                warning:SetSize(18, 18)
                warning:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -26, -7)
                warning:SetFrameLevel(tile:GetFrameLevel() + 2)
                local warningText = MakeFont(warning, 15, 1, 0.25, 0.15, 1)
                warningText:SetAllPoints()
                warningText:SetJustifyH("CENTER")
                warningText:SetText("!")
                warning:SetScript("OnEnter", function(self)
                    EllesmereUI.ShowWidgetTooltip(self, warningTooltip, {
                        color = { 1, 0.25, 0.15, 0.9 },
                        justify = "LEFT",
                        width = 250,
                    })
                end)
                warning:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                warning:SetScript("OnClick", function() onSelect(side, idx) end)
            end
            warning:Show()
        end
        PaintMarks()
        tileMarks[#tileMarks + 1] = PaintMarks

        if onDelete then
            local delBtn = CreateFrame("Button", nil, tile)
            delBtn:SetSize(16, 16)
            delBtn:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -8, -8)
            delBtn:SetFrameLevel(tile:GetFrameLevel() + 2)
            local delTex = delBtn:CreateTexture(nil, "ARTWORK")
            delTex:SetAllPoints()
            EllesmereUI.SetDeleteIcon(delTex)
            delTex:SetDesaturated(true)
            delTex:SetVertexColor(0.75, 0.75, 0.75)
            delTex:SetAlpha(0.5)
            delBtn:SetScript("OnEnter", function() delTex:SetAlpha(0.9) end)
            delBtn:SetScript("OnLeave", function() delTex:SetAlpha(0.5) end)
            delBtn:SetScript("OnClick", function() onDelete(idx) end)
        end

        local sep = tile:CreateTexture(nil, "ARTWORK")
        sep:SetHeight(1)
        sep:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
        sep:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", 0, 0)
        sep:SetColorTexture(1, 1, 1, 0.04)

        -- WoW Forever: the Dispels key casts one cure (DispelPresetSpells), which
        -- changes as the character learns a better one, so its tooltip names it.
        local dispelTip = binding.type == "dispel" and EllesmereUI.IS_FOREVER
        tile:SetScript("OnClick", function() onSelect(side, idx) end)
        tile:SetScript("OnEnter", function(self)
            if not isSelected then tileBg:SetColorTexture(1, 1, 1, 0.04) end
            if untalented then
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Not currently talented"), { width = 250 })
            elseif replacedBy then
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Overridden by:") .. " "
                    .. EllesmereUI.L(ns.CC_GetBindingName(replacedBy))
                    .. " (" .. EllesmereUI.L("Spec Bindings") .. ")", { width = 250 })
            elseif dispelTip then
                local sp = DispelPresetSpells(select(2, UnitClass("player")))[1]
                local name = sp and (C_Spell.GetSpellName(sp.id) or sp.name)
                if name then
                    local tip = EllesmereUI.Lf("Casts %s only. Add your other cures as bindings of their own.", name)
                    EllesmereUI.ShowWidgetTooltip(self, tip, { width = 250 })
                end
            end
        end)
        tile:SetScript("OnLeave", function()
            if not isSelected then tileBg:SetColorTexture(1, 1, 1, 0) end
            if untalented or replacedBy or dispelTip then EllesmereUI.HideWidgetTooltip() end
        end)

        return tile
    end

    -- Icon grid popup builder. side: "left" or "right"; sidebarFrame: the
    -- sidebar outer frame for anchoring.
    local function BuildIconGridPopup(anchorBtn, sidebarFrame, side, items, onSelect)
        local GRID_COLS = 5
        local ICON_SZ2 = 32
        local CELL_W = 48         -- horizontal slot width (text truncates here)
        local COL_GAP = 19       -- horizontal gap between columns
        local LABEL_FONT = 10
        local LABEL_GAP = 4      -- gap between label bottom and icon top
        local ROW_GAP = 8        -- gap between rows (contains divider)
        local DIV_H = 1
        local INSET = 15

        local gridRows = math.ceil(#items / GRID_COLS)
        local rowHasText = {}
        for r = 0, gridRows - 1 do
            rowHasText[r] = false
            for c = 0, GRID_COLS - 1 do
                local idx = r * GRID_COLS + c + 1
                if items[idx] and items[idx].name and items[idx].name ~= "" then
                    rowHasText[r] = true; break
                end
            end
        end

        -- LABEL_H ~= 14px for font 10 (measured once, not re-measured per row).
        local LABEL_H = 14
        local rowY = {}     -- [r] = top Y of this row (negative, from top)
        local rowH = {}     -- [r] = height of this row
        local curY = 0
        for r = 0, gridRows - 1 do
            if r > 0 then curY = curY + ROW_GAP end  -- gap (+ divider) between rows
            rowY[r] = -curY
            if rowHasText[r] then
                rowH[r] = LABEL_H + LABEL_GAP + ICON_SZ2
            else
                rowH[r] = ICON_SZ2
            end
            curY = curY + rowH[r]
        end
        local innerW = GRID_COLS * CELL_W + (GRID_COLS - 1) * COL_GAP
        local innerH = max(curY, 40)

        local popupW = innerW + INSET * 2
        local rootBottom = root:GetBottom() or 0
        local btnTop = anchorBtn:GetTop() or 0
        local maxH = btnTop - rootBottom
        local popupH = min(innerH + INSET * 2, maxH, 400)

        local popup = CreateFrame("Frame", nil, UIParent)
        popup:Hide()  -- start hidden so Show() triggers OnShow
        popup:SetSize(popupW, popupH)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetFrameLevel(200)

        if side == "left" then
            popup:SetPoint("TOPLEFT", sidebarFrame, "TOPRIGHT", 0, -(anchorBtn:GetTop() - sidebarFrame:GetTop()))
        else
            popup:SetPoint("TOPRIGHT", sidebarFrame, "TOPLEFT", 0, -(anchorBtn:GetTop() - sidebarFrame:GetTop()))
        end

        local popBg = popup:CreateTexture(nil, "BACKGROUND")
        popBg:SetAllPoints()
        popBg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
        popup:EnableMouse(true)
        EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, popBg)
        ns._ccGridPopup = popup

        local scroll = CreateFrame("ScrollFrame", nil, popup)
        scroll:SetPoint("TOPLEFT", popup, "TOPLEFT", INSET, -INSET)
        scroll:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -INSET, INSET)
        scroll:SetFrameLevel(popup:GetFrameLevel() + 2)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(innerW, innerH)
        scroll:SetScrollChild(child)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local s = self:GetVerticalScroll()
            local mx = max(0, child:GetHeight() - self:GetHeight())
            self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
        end)

        for i, item in ipairs(items) do
            local col = (i - 1) % GRID_COLS
            local r = floor((i - 1) / GRID_COLS)
            local cx = col * (CELL_W + COL_GAP)
            local cy = rowY[r]
            local hasText = rowHasText[r]
            local cellH = rowH[r]

            local pxSnap = ns.PixelSnap or function(v) return v end

            if col == 0 and r > 0 then
                local divY = cy + ROW_GAP / 2
                local div = child:CreateTexture(nil, "ARTWORK")
                div:SetHeight(pxSnap(1))
                div:SetPoint("TOPLEFT", child, "TOPLEFT", 0, divY)
                div:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, divY)
                div:SetColorTexture(1, 1, 1, 0.06)
                if PP then PP.DisablePixelSnap(div) end
            end

            local cell = CreateFrame("Button", nil, child)
            cell:SetSize(CELL_W, cellH)
            cell:SetPoint("TOPLEFT", child, "TOPLEFT", cx, cy)

            local iconFrame = CreateFrame("Frame", nil, cell)
            iconFrame:SetSize(ICON_SZ2, ICON_SZ2)
            local iconTex = iconFrame:CreateTexture(nil, "ARTWORK")
            iconTex:SetAllPoints()
            iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            iconTex:SetTexture(item.icon or 134400)

            local iconBdr = CreateFrame("Frame", nil, iconFrame)
            iconBdr:SetAllPoints()
            iconBdr:SetFrameLevel(iconFrame:GetFrameLevel() + 1)
            iconBdr:Hide()
            if PP then PP.CreateBorder(iconBdr, accentColor.r, accentColor.g, accentColor.b, 1, 2) end

            local cellLbl = nil
            if hasText and item.name and item.name ~= "" then
                cellLbl = MakeFont(cell, LABEL_FONT, 1, 1, 1, 0.7)
                cellLbl:SetPoint("TOP", cell, "TOP", 0, 0)
                cellLbl:SetWidth(CELL_W + 4)
                cellLbl:SetJustifyH("CENTER"); cellLbl:SetWordWrap(false)
                cellLbl:SetText(item.name)
                iconFrame:SetPoint("TOP", cellLbl, "BOTTOM", 0, -LABEL_GAP)
            else
                iconFrame:SetPoint("TOP", cell, "TOP", 0, 0)
            end

            cell:SetScript("OnEnter", function()
                iconBdr:Show()
                if cellLbl then cellLbl:SetAlpha(1) end
            end)
            cell:SetScript("OnLeave", function()
                iconBdr:Hide()
                if cellLbl then cellLbl:SetAlpha(0.7) end
            end)
            cell:SetScript("OnClick", function()
                onSelect(item)
                popup:Hide()
            end)
        end

        -- Auto-close on click outside (dropdown pattern: poll IsMouseButtonDown)
        popup:SetScript("OnShow", function(p)
            p:SetScript("OnUpdate", function(m)
                if not m:IsMouseOver() and not anchorBtn:IsMouseOver()
                   and IsMouseButtonDown("LeftButton") then
                    m:Hide()
                end
            end)
        end)
        popup:SetScript("OnHide", function(p)
            p:SetScript("OnUpdate", nil)
            if ns._ccGridPopup == p then ns._ccGridPopup = nil end
        end)

        popup:Show()
        return popup
    end

    -- Page rebuild (called on selection change, add, delete, toggle): the
    -- render again, on the same kept root. The root stays shown until the
    -- render resets it (that reset is the teardown), so the frame under the
    -- cursor, dressed again in place, gets its OnEnter back from the pool.
    local function RebuildPage()
        -- Hides any open popups (QB stays open -- it's parented to UIParent).
        if ns._ccGridPopup then ns._ccGridPopup:Hide(); ns._ccGridPopup = nil end
        if ns._ccSpecPopup then ns._ccSpecPopup:Hide(); ns._ccSpecPopup = nil end
        ns.CC_BuildPage(pageName, parent, yOffset)
    end

    local function SelectBinding(side, idx)
        ns._ccSelSide = side
        ns._ccSelIndex = idx
        RebuildPage()
    end

    -- Runs fn, a write to the click-cast store, as one undo step. tag: the
    -- binding's name. after: applies the restored store on undo and redo
    -- (nil: the bindings).
    local function UndoStep(label, tag, fn, after)
        EllesmereUI._UndoDo(root, label, tag, GetClickCastDB, after or ns.CC_ApplyBindings, fn)
    end
    -- after for an add or delete: the selection is a list position, which may
    -- name another binding once the list is back.
    local function AfterListUndo()
        ns._ccSelSide = nil; ns._ccSelIndex = nil
        ns.CC_ApplyBindings()
    end

    ---------------------------------------------------------------------------
    --  LEFT SIDEBAR (Global Bindings)
    ---------------------------------------------------------------------------
    local leftOuter = CreateFrame("Frame", nil, root)
    leftOuter:SetSize(sidebarW, visibleH)
    leftOuter:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    leftOuter:SetFrameLevel(root:GetFrameLevel() + 1)
    local leftBg = leftOuter:CreateTexture(nil, "BACKGROUND")
    leftBg:SetAllPoints(); leftBg:SetColorTexture(0, 0, 0, 0.25)

    local leftHeader = MakeFont(leftOuter, 13, 1, 1, 1, 0.75)
    leftHeader:SetPoint("TOP", leftOuter, "TOP", 0, -18)
    leftHeader:SetText(EllesmereUI.L("Global Bindings"))

    local leftScroll = CreateFrame("ScrollFrame", nil, leftOuter)
    leftScroll:SetPoint("TOPLEFT", leftOuter, "TOPLEFT", 0, -38)
    leftScroll:SetPoint("BOTTOMRIGHT", leftOuter, "BOTTOMRIGHT", 0, 0)
    leftScroll:SetFrameLevel(leftOuter:GetFrameLevel() + 1)
    local leftChild = CreateFrame("Frame", nil, leftScroll)
    leftChild:SetWidth(sidebarW)
    leftScroll:SetScrollChild(leftChild)
    leftScroll:EnableMouseWheel(true)
    leftScroll:SetScript("OnMouseWheel", function(self, delta)
        local s = self:GetVerticalScroll()
        local mx = max(0, leftChild:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
    end)

    local leftY = 0
    local globals = GetGlobalBindings()
    for i, gb in ipairs(globals) do
        local isSel = selectedSide == "global" and selectedIndex == i
        local canDelete = gb.customAction or (gb.type ~= "target" and gb.type ~= "menu" and gb.type ~= "dispel" and gb.type ~= "external" and gb.type ~= "trinket1" and gb.type ~= "trinket2" and gb.type ~= "dynamicrez")
        BuildTile(leftChild, leftY, gb, isSel, "global", i,
            SelectBinding,
            canDelete and function(idx2)
                UndoStep("Delete", EllesmereUI.L(ns.CC_GetBindingName(gb)),
                    function() ns.CC_RemoveGlobalBinding(idx2) end, AfterListUndo)
                ns._ccSelSide = nil; ns._ccSelIndex = nil
                RebuildPage()
            end or nil)
        leftY = leftY - TILE_H
    end

    local addGlobalBtn = CreateFrame("Button", nil, leftChild)
    addGlobalBtn:SetSize(floor(sidebarW * 0.8), ADD_BTN_H)
    addGlobalBtn:SetPoint("TOP", leftChild, "TOPLEFT", sidebarW / 2, leftY - ADD_BTN_PAD)
    addGlobalBtn:SetFrameLevel(leftChild:GetFrameLevel() + 1)
    local agBg = addGlobalBtn:CreateTexture(nil, "BACKGROUND")
    agBg:SetAllPoints(); agBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    EllesmereUI.RoundBody(addGlobalBtn, agBg)
    local agLbl = MakeFont(addGlobalBtn, 12, 1, 1, 1, 1)
    agLbl:SetPoint("CENTER"); agLbl:SetText(EllesmereUI.L("Add Global Binding"))
    addGlobalBtn:SetScript("OnEnter", function() agBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
    addGlobalBtn:SetScript("OnLeave", function() agBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)

    addGlobalBtn:SetScript("OnClick", function()
        if ns._ccGridPopup and ns._ccGridPopup:IsShown() then ns._ccGridPopup:Hide(); return end

        local INSETG = 15
        local innerGridWG = 5 * 48 + 4 * 19
        local popupWG = innerGridWG + INSETG * 2
        local popupHG = 400

        -- Built on the first open; every open re-dresses it.
        local ui = ccPickers.global
        if not ui then
            local popup = CreateFrame("Frame", nil, UIParent)
            popup:Hide()
            popup:SetSize(popupWG, popupHG)
            popup:SetFrameStrata("FULLSCREEN_DIALOG")
            popup:SetFrameLevel(200)
            local pBg = popup:CreateTexture(nil, "BACKGROUND")
            pBg:SetAllPoints(); pBg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
            popup:EnableMouse(true)
            EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, pBg)

            -- The shared segment switch; each open sets the mode and the handler
            -- (its build refreshes once, before ccPickers holds this popup).
            local tabsG, _, tabsRefreshG = EllesmereUI.BuildSegmentedControl({
                parent = popup, square = true, height = 26, width = popupWG - INSETG * 2,
                undo = false,
                keys = { "macro", "item", "action" },
                labels = { macro = "Macros", item = "Items", action = "Actions" },
                getChecked = function(key) local u = ccPickers.global; return u ~= nil and u.mode == key end,
                onToggle = function(key) ccPickers.global.onTab(key) end,
            })
            tabsG:SetPoint("TOPLEFT", popup, "TOPLEFT", INSETG, -INSETG)

            local gridScrollG = CreateFrame("ScrollFrame", nil, popup)
            gridScrollG:SetPoint("TOPLEFT", popup, "TOPLEFT", INSETG, -(INSETG + 40))
            gridScrollG:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -INSETG, INSETG)
            gridScrollG:SetFrameLevel(popup:GetFrameLevel() + 2)
            local gridChildG = CreateFrame("Frame", nil, gridScrollG)
            gridChildG:SetWidth(innerGridWG)
            gridScrollG:SetScrollChild(gridChildG)
            gridScrollG:EnableMouseWheel(true)
            gridScrollG:SetScript("OnMouseWheel", function(self, delta)
                local s = self:GetVerticalScroll()
                local mx = max(0, gridChildG:GetHeight() - self:GetHeight())
                self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
            end)

            popup:SetScript("OnHide", function(p)
                p:SetScript("OnUpdate", nil)
                if ns._ccGridPopup == p then ns._ccGridPopup = nil end
            end)

            ui = {
                popup = popup, scroll = gridScrollG, child = gridChildG,
                tabsRefresh = tabsRefreshG,
            }
            ccPickers.global = ui
        end
        local popup, gridScrollG, gridChildG = ui.popup, ui.scroll, ui.child
        -- Left edge flush with right edge of left sidebar, centered vertically on the add button
        local btnMidYG = select(2, addGlobalBtn:GetCenter()) or 0
        local sidebarMidYG = select(2, leftOuter:GetCenter()) or 0
        local offsetYG = btnMidYG - sidebarMidYG
        -- Clamp so popup bottom doesn't go below root (EUI window)
        local rootBot = root:GetBottom() or 0
        local popupBotG = btnMidYG - popupHG / 2
        if popupBotG < rootBot then offsetYG = offsetYG + (rootBot - popupBotG) end
        popup:ClearAllPoints()
        popup:SetPoint("LEFT", leftOuter, "RIGHT", 0, offsetYG)
        ns._ccGridPopup = popup
        gridScrollG:SetVerticalScroll(0)

        ui.mode = "macro"

        -- Reuse the same grid constants as BuildIconGridPopup
        local GCG = 5; local ISZG = 32; local CWG = 48; local CGAPG = 19
        local LFONTG = 10; local LGAPG = 4; local RGAPG = 8; local LHG = 14

        local function PopulateGridG(itemsG, onItemClick)
            local totalRowsG = math.ceil(#itemsG / GCG)
            local rhtG = {}
            for r = 0, totalRowsG - 1 do
                rhtG[r] = false
                for c = 0, GCG - 1 do
                    local ii = r * GCG + c + 1
                    if itemsG[ii] and itemsG[ii].name and itemsG[ii].name ~= "" then rhtG[r] = true; break end
                end
            end
            local rYG, rHG = {}, {}
            local cYG = 0
            for r = 0, totalRowsG - 1 do
                if r > 0 then cYG = cYG + RGAPG end
                rYG[r] = -cYG
                rHG[r] = rhtG[r] and (LHG + LGAPG + ISZG) or ISZG
                cYG = cYG + rHG[r]
            end
            local pxSnapG = ns.PixelSnap or function(v) return v end
            for i, itm in ipairs(itemsG) do
                local col = (i - 1) % GCG
                local r = floor((i - 1) / GCG)
                local cx = col * (CWG + CGAPG)
                local cy = rYG[r]
                if col == 0 and r > 0 then
                    local div = CC_PickerDivider(gridChildG, r, PP)
                    div:SetHeight(pxSnapG(1)); div:ClearAllPoints()
                    div:SetPoint("TOPLEFT", gridChildG, "TOPLEFT", 0, cy + RGAPG / 2)
                    div:SetPoint("TOPRIGHT", gridChildG, "TOPRIGHT", 0, cy + RGAPG / 2)
                    div:Show()
                end
                local dimmedG = (itm.macroName and boundMacros[MacroBoundKey(itm.macroName, itm.macroChar)])
                    or boundItems[itm.itemSlot or itm.itemName]
                local cell, iconBd, cellLbl = DressPickerCell(gridChildG, i, cx, cy, CWG, rHG[r],
                    itm.icon, dimmedG, rhtG[r] and itm.name and itm.name ~= "" and itm.name or nil,
                    LFONTG, LGAPG)
                cell:SetScript("OnEnter", function() iconBd:Show(); if cellLbl then cellLbl:SetAlpha(1) end end)
                cell:SetScript("OnLeave", function() iconBd:Hide(); if cellLbl then cellLbl:SetAlpha(0.7) end end)
                cell:SetScript("OnClick", function()
                    UndoStep("Add", itm.name, function() onItemClick(itm) end, AfterListUndo)
                    popup:Hide()
                end)
            end
            gridChildG:SetHeight(max(10, cYG))
            CC_PickerFinish(gridChildG, #itemsG, totalRowsG)
        end

        local function UpdateToggleG()
            ui.tabsRefresh()
            gridScrollG:SetVerticalScroll(0)
            if ui.mode == "macro" then
                local macros = ns.CC_GetGlobalMacros()
                local mItems = {}
                for _, m in ipairs(macros) do
                    mItems[#mItems + 1] = { name = m.name, icon = m.icon, macroName = m.name, macroChar = false }
                end
                PopulateGridG(mItems, function(itm)
                    -- Macros default to BOTH reactions (unlike spells, which
                    -- default friendly-only for the click-cast healing case): a
                    -- macro is general-purpose (e.g. mouseover focus/target), so
                    -- friendly-only would leave it dead on enemies.
                    ns.CC_AddGlobalBinding({ type = "macro", macroName = itm.macroName, macroChar = itm.macroChar, icon = itm.icon,
                        enabled = true, oocOnly = false, hovercast = false, hoverFriendly = true, hoverEnemy = true })
                    ns._ccSelSide = "global"; ns._ccSelIndex = #(GetGlobalBindings()); RebuildPage()
                end)
            elseif ui.mode == "item" then
                local eqItems = ns.CC_GetEquippedItems()
                PopulateGridG(eqItems, function(itm)
                    ns.CC_AddGlobalBinding({ type = "item", itemSlot = itm.itemSlot, itemName = itm.name, icon = itm.icon,
                        enabled = true, oocOnly = false, hovercast = false, hoverFriendly = true, hoverEnemy = true })
                    ns._ccSelSide = "global"; ns._ccSelIndex = #(GetGlobalBindings()); RebuildPage()
                end)
            else -- "action"
                PopulateGridG(CC_GetActionItems(), function(itm)
                    ns.CC_AddGlobalBinding({ type = itm.type, customAction = true,
                        enabled = true, oocOnly = false, hovercast = false })
                    ns._ccSelSide = "global"; ns._ccSelIndex = #(GetGlobalBindings()); RebuildPage()
                end)
            end
        end
        UpdateToggleG()

        ui.onTab = function(key) ui.mode = key; UpdateToggleG() end

        popup:SetScript("OnShow", function(p)
            p:SetScript("OnUpdate", function(m)
                if not m:IsMouseOver() and not addGlobalBtn:IsMouseOver() and IsMouseButtonDown("LeftButton") then m:Hide() end
            end)
        end)
        popup:Show()
    end)
    leftY = leftY - ADD_BTN_PAD - ADD_BTN_H - 10
    leftChild:SetHeight(max(10, math.abs(leftY)))

    local stickyLeftBg = CreateFrame("Frame", nil, leftOuter)
    stickyLeftBg:SetHeight(ADD_BTN_H + 20)
    stickyLeftBg:SetPoint("BOTTOMLEFT", leftOuter, "BOTTOMLEFT", 0, 0)
    stickyLeftBg:SetPoint("BOTTOMRIGHT", leftOuter, "BOTTOMRIGHT", 0, 0)
    stickyLeftBg:SetFrameLevel(leftOuter:GetFrameLevel() + 4)
    local slbTex = stickyLeftBg:CreateTexture(nil, "BACKGROUND")
    slbTex:SetAllPoints(); slbTex:SetColorTexture(17/255, 15/255, 12/255, 1)
    stickyLeftBg:Hide()

    local stickyGlobalBtn = CreateFrame("Button", nil, leftOuter)
    stickyGlobalBtn:SetSize(floor(sidebarW * 0.8), ADD_BTN_H)
    stickyGlobalBtn:SetPoint("BOTTOM", leftOuter, "BOTTOM", 0, 10)
    stickyGlobalBtn:SetFrameLevel(leftOuter:GetFrameLevel() + 5)
    local sgBg = stickyGlobalBtn:CreateTexture(nil, "BACKGROUND")
    sgBg:SetAllPoints(); sgBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    EllesmereUI.RoundBody(stickyGlobalBtn, sgBg)
    local sgLbl = MakeFont(stickyGlobalBtn, 12, 1, 1, 1, 1)
    sgLbl:SetPoint("CENTER"); sgLbl:SetText(EllesmereUI.L("Add Global Binding"))
    stickyGlobalBtn:SetScript("OnEnter", function() sgBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
    stickyGlobalBtn:SetScript("OnLeave", function() sgBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)
    stickyGlobalBtn:SetScript("OnClick", function()
        if ns._ccGridPopup and ns._ccGridPopup:IsShown() then ns._ccGridPopup:Hide(); return end
        addGlobalBtn:Click()
    end)
    stickyGlobalBtn:Hide()

    -- Button bottom in scroll child space (positive downward)
    local globalBtnBottom = math.abs(leftY)
    local function UpdateLeftSticky()
        local scrollVal = leftScroll:GetVerticalScroll()
        local viewH = leftScroll:GetHeight()
        if globalBtnBottom > scrollVal + viewH then
            stickyLeftBg:Show(); stickyGlobalBtn:Show()
            addGlobalBtn:SetAlpha(0)
        else
            stickyLeftBg:Hide(); stickyGlobalBtn:Hide()
            addGlobalBtn:SetAlpha(1)
        end
    end
    local origLeftWheel = leftScroll:GetScript("OnMouseWheel")
    leftScroll:SetScript("OnMouseWheel", function(self, delta)
        origLeftWheel(self, delta)
        UpdateLeftSticky()
    end)
    UpdateLeftSticky()

    ---------------------------------------------------------------------------
    --  RIGHT SIDEBAR (Spec Bindings)
    ---------------------------------------------------------------------------
    local rightOuter = CreateFrame("Frame", nil, root)
    rightOuter:SetSize(sidebarW, visibleH)
    rightOuter:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, 0)
    rightOuter:SetFrameLevel(root:GetFrameLevel() + 1)
    local rightBg = rightOuter:CreateTexture(nil, "BACKGROUND")
    rightBg:SetAllPoints(); rightBg:SetColorTexture(0, 0, 0, 0.25)

    local rightHeader = MakeFont(rightOuter, 13, 1, 1, 1, 0.75)
    rightHeader:SetPoint("TOP", rightOuter, "TOP", 0, -18)
    rightHeader:SetText(EllesmereUI.L("Spec Bindings"))

    local rightScroll = CreateFrame("ScrollFrame", nil, rightOuter)
    rightScroll:SetPoint("TOPLEFT", rightOuter, "TOPLEFT", 0, -38)
    rightScroll:SetPoint("BOTTOMRIGHT", rightOuter, "BOTTOMRIGHT", 0, 0)
    rightScroll:SetFrameLevel(rightOuter:GetFrameLevel() + 1)
    local rightChild = CreateFrame("Frame", nil, rightScroll)
    rightChild:SetWidth(sidebarW)
    rightScroll:SetScrollChild(rightChild)
    rightScroll:EnableMouseWheel(true)
    rightScroll:SetScript("OnMouseWheel", function(self, delta)
        local s = self:GetVerticalScroll()
        local mx = max(0, rightChild:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
    end)

    local rightY = 0
    local specBinds = GetSpecBindings()
    for i, sb in ipairs(specBinds) do
        local isSel = selectedSide == "spec" and selectedIndex == i
        BuildTile(rightChild, rightY, sb, isSel, "spec", i,
            SelectBinding,
            function()
                UndoStep("Delete", EllesmereUI.L(ns.CC_GetBindingName(sb)),
                    function() ns.CC_RemoveSpecBinding(sb) end, AfterListUndo)
                ns._ccSelSide = nil; ns._ccSelIndex = nil
                RebuildPage()
            end)
        rightY = rightY - TILE_H
    end

    local btnW = floor(sidebarW * 0.42)
    local addSpecBtn = CreateFrame("Button", nil, rightChild)
    addSpecBtn:SetSize(btnW, ADD_BTN_H)
    addSpecBtn:SetPoint("TOPLEFT", rightChild, "TOPLEFT", floor((sidebarW - btnW * 2 - 8) / 2), rightY - ADD_BTN_PAD)
    addSpecBtn:SetFrameLevel(rightChild:GetFrameLevel() + 1)
    local asBg = addSpecBtn:CreateTexture(nil, "BACKGROUND")
    asBg:SetAllPoints(); asBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    EllesmereUI.RoundBody(addSpecBtn, asBg)
    local asLbl = MakeFont(addSpecBtn, 11, 1, 1, 1, 1)
    asLbl:SetPoint("CENTER"); asLbl:SetText(EllesmereUI.L("Add New"))
    addSpecBtn:SetScript("OnEnter", function() asBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
    addSpecBtn:SetScript("OnLeave", function() asBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)

    local qbBtn = CreateFrame("Button", nil, rightChild)
    qbBtn:SetSize(btnW, ADD_BTN_H)
    qbBtn:SetPoint("LEFT", addSpecBtn, "RIGHT", 8, 0)
    qbBtn:SetFrameLevel(rightChild:GetFrameLevel() + 1)
    local qbBg = qbBtn:CreateTexture(nil, "BACKGROUND")
    qbBg:SetAllPoints(); qbBg:SetColorTexture(0.25, 0.25, 0.25, 0.6)
    EllesmereUI.RoundBody(qbBtn, qbBg)
    local qbLbl = MakeFont(qbBtn, 11, 1, 1, 1, 0.5)
    qbLbl:SetPoint("CENTER"); qbLbl:SetText(EllesmereUI.L("Quickbind"))
    qbBtn:SetScript("OnEnter", function() qbBg:SetColorTexture(0.35, 0.35, 0.35, 0.8); qbLbl:SetAlpha(0.9) end)
    qbBtn:SetScript("OnLeave", function() qbBg:SetColorTexture(0.25, 0.25, 0.25, 0.6); qbLbl:SetAlpha(0.5) end)

    qbBtn:SetScript("OnClick", function()
        if ns._ccQBPopup and ns._ccQBPopup:IsShown() then ns._ccQBPopup:Hide(); return end

        local QB_INSET = 15
        local QB_COLS = 5
        local QB_ICON = 32
        local QB_CELL = 48
        local QB_CGAP = 19
        local QB_LFONT = 10
        local QB_LGAP = 4
        local QB_RGAP = 8
        local QB_LH = 14
        local innerGridWQB = QB_COLS * QB_CELL + (QB_COLS - 1) * QB_CGAP
        local popupWQB = innerGridWQB + QB_INSET * 2
        local popupHQB = 400

        -- Built on the first open; every open re-dresses it.
        local ui = ccPickers.qb
        if not ui then
            local dimmer = CreateFrame("Frame", nil, UIParent)
            dimmer:Hide()
            dimmer:SetFrameStrata("FULLSCREEN")
            dimmer:SetAllPoints()
            dimmer:EnableMouse(true)
            local dimBg = dimmer:CreateTexture(nil, "BACKGROUND")
            dimBg:SetAllPoints(); dimBg:SetColorTexture(0, 0, 0, 0.6)

            local popup = CreateFrame("Frame", nil, dimmer)
            popup:SetSize(popupWQB, popupHQB)
            popup:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
            popup:SetFrameStrata("FULLSCREEN_DIALOG")
            popup:SetFrameLevel(200)
            popup:EnableMouse(true)

            local pBg = popup:CreateTexture(nil, "BACKGROUND")
            pBg:SetAllPoints(); pBg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
            EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, pBg)

            local titleLbl = MakeFont(popup, 13, 1, 1, 1, 0.9)
            titleLbl:SetPoint("TOP", popup, "TOP", 0, -QB_INSET)
            titleLbl:SetText(EllesmereUI.L("Quickbind: hover a spell, press a key"))

            local toggleTopQB = -(QB_INSET + 22)

            -- The shared segment switch; each open sets the mode and the handler.
            local tabsQB, _, tabsRefreshQB = EllesmereUI.BuildSegmentedControl({
                parent = popup, square = true, height = 26, width = popupWQB - QB_INSET * 2,
                undo = false,
                keys = { "spell", "macro", "item" },
                labels = { spell = "Spells", macro = "Macros", item = "Items" },
                getChecked = function(key) local u = ccPickers.qb; return u ~= nil and u.mode == key end,
                onToggle = function(key) ccPickers.qb.onTab(key) end,
            })
            tabsQB:SetPoint("TOPLEFT", popup, "TOPLEFT", QB_INSET, toggleTopQB)

            local gridScrollQB = CreateFrame("ScrollFrame", nil, popup)
            gridScrollQB:SetPoint("TOPLEFT", popup, "TOPLEFT", QB_INSET, toggleTopQB - 36)
            gridScrollQB:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -QB_INSET, QB_INSET + 38)
            gridScrollQB:SetFrameLevel(popup:GetFrameLevel() + 2)
            local gridChildQB = CreateFrame("Frame", nil, gridScrollQB)
            gridChildQB:SetWidth(innerGridWQB)
            gridScrollQB:SetScrollChild(gridChildQB)
            gridScrollQB:EnableMouseWheel(true)
            gridScrollQB:SetScript("OnMouseWheel", function(self, delta)
                local s = self:GetVerticalScroll()
                local mx = max(0, gridChildQB:GetHeight() - self:GetHeight())
                self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
            end)

            local doneBtn = CreateFrame("Button", nil, popup)
            doneBtn:SetSize(100, 30)
            doneBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, QB_INSET)
            doneBtn:SetFrameLevel(popup:GetFrameLevel() + 3)
            local doneBg = doneBtn:CreateTexture(nil, "BACKGROUND")
            doneBg:SetAllPoints(); doneBg:SetColorTexture(0.25, 0.25, 0.25, 0.6)
            EllesmereUI.RoundBody(doneBtn, doneBg)
            local doneLbl = MakeFont(doneBtn, 11, 1, 1, 1, 0.5)
            doneLbl:SetPoint("CENTER"); doneLbl:SetText(EllesmereUI.L("Done"))
            doneBtn:SetScript("OnEnter", function() doneBg:SetColorTexture(0.35, 0.35, 0.35, 0.8); doneLbl:SetAlpha(0.9) end)
            doneBtn:SetScript("OnLeave", function() doneBg:SetColorTexture(0.25, 0.25, 0.25, 0.6); doneLbl:SetAlpha(0.5) end)
            doneBtn:SetScript("OnClick", function() dimmer:Hide() end)

            dimmer:SetScript("OnMouseDown", function(self, button)
                if not popup:IsMouseOver() then dimmer:Hide() end
            end)
            -- Closes as combat starts, with the settings window: its cells take
            -- the keyboard on hover, which combat forbids. Listens only while open
            -- (the OnHide below unregisters).
            dimmer:SetScript("OnShow", function(self) self:RegisterEvent("PLAYER_REGEN_DISABLED") end)
            dimmer:SetScript("OnEvent", function(self) self:Hide() end)

            ui = {
                dimmer = dimmer, title = titleLbl, scroll = gridScrollQB, child = gridChildQB,
                tabsRefresh = tabsRefreshQB,
                doneBg = doneBg, doneLbl = doneLbl,
            }
            ccPickers.qb = ui
        end
        local dimmer, gridScrollQB, gridChildQB = ui.dimmer, ui.scroll, ui.child
        ns._ccQBPopup = dimmer
        StyleFont(ui.title, 13, 1, 1, 1, 0.9)
        StyleFont(ui.doneLbl, 11, 1, 1, 1, 0.5)
        ui.doneLbl:SetAlpha(1)
        ui.doneBg:SetColorTexture(0.25, 0.25, 0.25, 0.6)
        gridScrollQB:SetVerticalScroll(0)

        ui.mode = "spell"

        -- Hovered item reference (set by cell OnEnter/OnLeave)
        local hoveredItem = nil

        local UpdateToggleQB
        local function PopulateGridQB(items3)
            hoveredItem = nil
            local totalRows = math.ceil(#items3 / QB_COLS)
            local rht3 = {}
            for r = 0, totalRows - 1 do
                rht3[r] = false
                for c = 0, QB_COLS - 1 do
                    local ii = r * QB_COLS + c + 1
                    if items3[ii] and items3[ii].name and items3[ii].name ~= "" then rht3[r] = true; break end
                end
            end
            local rY3, rH3 = {}, {}
            local cY3 = 0
            for r = 0, totalRows - 1 do
                if r > 0 then cY3 = cY3 + QB_RGAP end
                rY3[r] = -cY3
                rH3[r] = rht3[r] and (QB_LH + QB_LGAP + QB_ICON) or QB_ICON
                cY3 = cY3 + rH3[r]
            end
            local pxSnap3 = ns.PixelSnap or function(v) return v end
            for i, item in ipairs(items3) do
                local col = (i - 1) % QB_COLS
                local r = floor((i - 1) / QB_COLS)
                local cx = col * (QB_CELL + QB_CGAP)
                local cy = rY3[r]
                if col == 0 and r > 0 then
                    local div = CC_PickerDivider(gridChildQB, r, PP)
                    div:SetHeight(pxSnap3(1)); div:ClearAllPoints()
                    div:SetPoint("TOPLEFT", gridChildQB, "TOPLEFT", 0, cy + QB_RGAP / 2)
                    div:SetPoint("TOPRIGHT", gridChildQB, "TOPRIGHT", 0, cy + QB_RGAP / 2)
                    div:Show()
                end
                local dimmed3 = (item.id and ns.CC_IsSpellBound(boundSpells, item.id, item.name, item.lowRank))
                    or (item.macroName and boundMacros[MacroBoundKey(item.macroName, item.macroChar)])
                    or boundItems[item.itemSlot or item.itemName]
                -- A WoW Forever lower rank labels itself by its rank.
                local cell, iconBd, cellLbl3 = DressPickerCell(gridChildQB, i, cx, cy, QB_CELL, rH3[r],
                    item.icon, dimmed3,
                    rht3[r] and item.name and item.name ~= "" and (item.lowRank and item.rankText or item.name) or nil,
                    QB_LFONT, QB_LGAP)
                cell:RegisterForClicks("AnyUp")
                cell:EnableKeyboard(false)
                cell:SetScript("OnEnter", function()
                    iconBd:Show()
                    if cellLbl3 then cellLbl3:SetAlpha(1) end
                    hoveredItem = item
                    if not InCombatLockdown() then cell:EnableKeyboard(true) end
                    ns.CC_RankTip(cell, item)
                end)
                cell:SetScript("OnLeave", function()
                    iconBd:Hide()
                    if cellLbl3 then cellLbl3:SetAlpha(dimmed3 and 0.3 or 0.7) end
                    hoveredItem = nil
                    if not InCombatLockdown() then cell:EnableKeyboard(false) end
                    if item.lowRank or item.ranked then EllesmereUI.HideWidgetTooltip() end
                end)
                -- Key press while hovering: bind this item to that key
                cell:SetScript("OnKeyDown", function(self, key)
                    if InCombatLockdown() then return end
                    if MODIFIER_KEYS[key] then self:SetPropagateKeyboardInput(true); return end
                    if key == "ESCAPE" then self:SetPropagateKeyboardInput(false); dimmer:Hide(); return end
                    self:SetPropagateKeyboardInput(false)
                    local captured = ns.CC_CaptureKey(key)
                    if not captured or not hoveredItem then return end
                    local binding
                    if hoveredItem.id then
                        binding = { type = "spell", spell = hoveredItem.name, spellID = hoveredItem.id,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true, rankPinned = hoveredItem.lowRank }
                    elseif hoveredItem.macroName then
                        binding = { type = "macro", macroName = hoveredItem.macroName,
                            macroChar = hoveredItem.macroChar,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true }
                    elseif hoveredItem.itemSlot or hoveredItem.itemName then
                        binding = { type = "item", itemSlot = hoveredItem.itemSlot, itemName = hoveredItem.name,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true }
                    end
                    if binding then
                        UndoStep("Add", hoveredItem.name,
                            function() ns.CC_AddSpecBinding(binding) end, AfterListUndo)
                        if hoveredItem.macroName then boundMacros[MacroBoundKey(hoveredItem.macroName, hoveredItem.macroChar)] = true
                        elseif binding.type == "item" then boundItems[binding.itemSlot or binding.itemName] = true
                        else boundSpells[ns.CC_SpellBoundKey(hoveredItem.id, hoveredItem.name or "",
                            hoveredItem.lowRank)] = true end
                        UpdateToggleQB()
                        RebuildPage()
                    end
                end)
                -- Mouse click while hovering: bind with modifier+button
                cell:SetScript("OnClick", function(self, button)
                    if not hoveredItem then return end
                    local mods = GetModifierPrefix()
                    local normalized = MOUSE_BUTTON_MAP[button] or ("BUTTON" .. (button:match("%d+") or button))
                    local captured = mods .. normalized
                    local binding
                    if hoveredItem.id then
                        binding = { type = "spell", spell = hoveredItem.name, spellID = hoveredItem.id,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true, rankPinned = hoveredItem.lowRank }
                    elseif hoveredItem.macroName then
                        binding = { type = "macro", macroName = hoveredItem.macroName,
                            macroChar = hoveredItem.macroChar,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true }
                    elseif hoveredItem.itemSlot or hoveredItem.itemName then
                        binding = { type = "item", itemSlot = hoveredItem.itemSlot, itemName = hoveredItem.name,
                            icon = hoveredItem.icon, key = captured, enabled = true,
                            hoverFriendly = true, hoverEnemy = true }
                    end
                    if binding then
                        UndoStep("Add", hoveredItem.name,
                            function() ns.CC_AddSpecBinding(binding) end, AfterListUndo)
                        if hoveredItem.macroName then boundMacros[MacroBoundKey(hoveredItem.macroName, hoveredItem.macroChar)] = true
                        elseif binding.type == "item" then boundItems[binding.itemSlot or binding.itemName] = true
                        else boundSpells[ns.CC_SpellBoundKey(hoveredItem.id, hoveredItem.name or "",
                            hoveredItem.lowRank)] = true end
                        UpdateToggleQB()
                        RebuildPage()
                    end
                end)
            end
            gridChildQB:SetHeight(max(10, cY3))
            CC_PickerFinish(gridChildQB, #items3, totalRows)
        end

        function UpdateToggleQB()
            ui.tabsRefresh()
            if ui.mode == "spell" then
                PopulateGridQB(ns.CC_GetClassSpells())
            elseif ui.mode == "macro" then
                local macros = ns.CC_GetAllMacros()
                local mItems = {}
                for _, m in ipairs(macros) do
                    local prefix = m.isGlobal and "" or "(C) "
                    mItems[#mItems + 1] = { name = prefix .. m.name, icon = m.icon, macroName = m.name,
                        macroChar = not m.isGlobal }
                end
                PopulateGridQB(mItems)
            else
                PopulateGridQB(ns.CC_GetEquippedItems())
            end
        end
        UpdateToggleQB()

        ui.onTab = function(key) ui.mode = key; UpdateToggleQB() end

        dimmer:SetScript("OnHide", function(self)
            self:UnregisterEvent("PLAYER_REGEN_DISABLED")
            if ns._ccQBPopup == dimmer then ns._ccQBPopup = nil end
            -- A close in combat rebuilds the page once combat ends.
            if InCombatLockdown() then
                ns.CombatQueue.Defer("CC_QuickbindPage", RebuildPage)
            else
                RebuildPage()
            end
        end)

        dimmer:Show()
    end)

    addSpecBtn:SetScript("OnClick", function()
        if ns._ccSpecPopup and ns._ccSpecPopup:IsShown() then ns._ccSpecPopup:Hide(); return end

        -- Same grid metrics as BuildIconGridPopup (48px cells, 19px gaps)
        local INSET3 = 15
        local innerGridW3 = 5 * 48 + 4 * 19
        local popupW = innerGridW3 + INSET3 * 2
        local popupH2 = 400
        local INSET2 = 15

        -- Built on the first open; every open re-dresses it.
        local ui = ccPickers.spec
        if not ui then
            local popup = CreateFrame("Frame", nil, UIParent)
            popup:Hide()  -- start hidden so Show() triggers OnShow
            popup:SetSize(popupW, popupH2)
            popup:SetFrameStrata("FULLSCREEN_DIALOG")
            popup:SetFrameLevel(200)
            local pBg = popup:CreateTexture(nil, "BACKGROUND")
            pBg:SetAllPoints(); pBg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
            popup:EnableMouse(true)
            EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, pBg)

            -- The shared segment switch; each open sets the mode and the handler.
            local tabs, _, tabsRefresh = EllesmereUI.BuildSegmentedControl({
                parent = popup, square = true, height = 26, width = popupW - INSET2 * 2,
                undo = false,
                keys = { "spell", "macro", "item", "action" },
                labels = { spell = "Spells", macro = "Macros", item = "Items", action = "Actions" },
                getChecked = function(key) local u = ccPickers.spec; return u ~= nil and u.mode == key end,
                onToggle = function(key) ccPickers.spec.onTab(key) end,
            })
            tabs:SetPoint("TOPLEFT", popup, "TOPLEFT", INSET2, -INSET2)

            -- Grid scroll area (inset on all sides, below toggle row)
            local gridScroll = CreateFrame("ScrollFrame", nil, popup)
            gridScroll:SetPoint("TOPLEFT", popup, "TOPLEFT", INSET2, -(INSET2 + 40))
            gridScroll:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -INSET2, INSET2)
            gridScroll:SetFrameLevel(popup:GetFrameLevel() + 2)
            local innerGridW = popupW - INSET2 * 2
            local gridChild = CreateFrame("Frame", nil, gridScroll)
            gridChild:SetWidth(innerGridW)
            gridScroll:SetScrollChild(gridChild)
            gridScroll:EnableMouseWheel(true)
            gridScroll:SetScript("OnMouseWheel", function(self, delta)
                local s = self:GetVerticalScroll()
                local mx = max(0, gridChild:GetHeight() - self:GetHeight())
                self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
            end)

            popup:SetScript("OnHide", function(p)
                p:SetScript("OnUpdate", nil)
                if ns._ccSpecPopup == p then ns._ccSpecPopup = nil end
            end)

            ui = {
                popup = popup, scroll = gridScroll, child = gridChild,
                tabsRefresh = tabsRefresh,
            }
            ccPickers.spec = ui
        end
        local popup, gridScroll, gridChild = ui.popup, ui.scroll, ui.child
        -- Right edge flush with left edge of right sidebar, centered vertically on the add button
        local btnMidY = select(2, addSpecBtn:GetCenter()) or 0
        local sidebarMidY = select(2, rightOuter:GetCenter()) or 0
        local offsetY = btnMidY - sidebarMidY
        -- Clamp so popup bottom doesn't go below root (EUI window)
        local rootBotR = root:GetBottom() or 0
        local popupBotR = btnMidY - popupH2 / 2
        if popupBotR < rootBotR then offsetY = offsetY + (rootBotR - popupBotR) end
        popup:ClearAllPoints()
        popup:SetPoint("RIGHT", rightOuter, "LEFT", 0, offsetY)

        ns._ccSpecPopup = popup
        gridScroll:SetVerticalScroll(0)

        ui.mode = "spell"

        local GC2 = 5
        local ISZ2 = 32
        local CW2 = 48
        local CGAP2 = 19
        local LFONT2 = 10
        local LGAP2 = 4
        local RGAP2 = 8
        local LH2 = 14

        local function PopulateGrid(items2, onItemClick)
            local totalRows2 = math.ceil(#items2 / GC2)
            local rht = {}
            for r = 0, totalRows2 - 1 do
                rht[r] = false
                for c = 0, GC2 - 1 do
                    local ii = r * GC2 + c + 1
                    if items2[ii] and items2[ii].name and items2[ii].name ~= "" then
                        rht[r] = true; break
                    end
                end
            end
            local rY2, rH2 = {}, {}
            local cY2 = 0
            for r = 0, totalRows2 - 1 do
                if r > 0 then cY2 = cY2 + RGAP2 end
                rY2[r] = -cY2
                rH2[r] = rht[r] and (LH2 + LGAP2 + ISZ2) or ISZ2
                cY2 = cY2 + rH2[r]
            end

            local pxSnap2 = ns.PixelSnap or function(v) return v end

            for i, item in ipairs(items2) do
                local col = (i - 1) % GC2
                local r = floor((i - 1) / GC2)
                local cx = col * (CW2 + CGAP2)
                local cy = rY2[r]

                if col == 0 and r > 0 then
                    local divY = cy + RGAP2 / 2
                    local div = CC_PickerDivider(gridChild, r, PP)
                    div:SetHeight(pxSnap2(1)); div:ClearAllPoints()
                    div:SetPoint("TOPLEFT", gridChild, "TOPLEFT", 0, divY)
                    div:SetPoint("TOPRIGHT", gridChild, "TOPRIGHT", 0, divY)
                    div:Show()
                end

                local dimmed = (item.id and ns.CC_IsSpellBound(boundSpells, item.id, item.name, item.lowRank))
                    or (item.macroName and boundMacros[MacroBoundKey(item.macroName, item.macroChar)])
                    or boundItems[item.itemSlot or item.itemName]
                -- A WoW Forever lower rank labels itself by its rank.
                local cell, iconBdr2, cellLbl2 = DressPickerCell(gridChild, i, cx, cy, CW2, rH2[r],
                    item.icon, dimmed,
                    rht[r] and item.name and item.name ~= "" and (item.lowRank and item.rankText or item.name) or nil,
                    LFONT2, LGAP2)

                cell:SetScript("OnEnter", function()
                    iconBdr2:Show()
                    if cellLbl2 then cellLbl2:SetAlpha(1) end
                    ns.CC_RankTip(cell, item)
                end)
                cell:SetScript("OnLeave", function()
                    iconBdr2:Hide()
                    if cellLbl2 then cellLbl2:SetAlpha(0.7) end
                    if item.lowRank or item.ranked then EllesmereUI.HideWidgetTooltip() end
                end)
                cell:SetScript("OnClick", function()
                    UndoStep("Add", item.name, function() onItemClick(item) end, AfterListUndo)
                    popup:Hide()
                end)
            end
            gridChild:SetHeight(max(10, cY2))
            CC_PickerFinish(gridChild, #items2, totalRows2)
        end

        local function UpdateToggle()
            ui.tabsRefresh()
            gridScroll:SetVerticalScroll(0)

            if ui.mode == "spell" then
                local spells = ns.CC_GetClassSpells()
                PopulateGrid(spells, function(item)
                    ns.CC_AddSpecBinding({
                        type = "spell", spell = item.name, spellID = item.id, icon = item.icon,
                        enabled = true, oocOnly = false, hovercast = false,
                        hoverFriendly = true, hoverEnemy = true,
                        -- A WoW Forever lower rank keeps casting that rank.
                        rankPinned = item.lowRank,
                    })
                    ns._ccSelSide = "spec"; ns._ccSelIndex = #(GetSpecBindings()); RebuildPage()
                end)
            elseif ui.mode == "macro" then
                local macros = ns.CC_GetAllMacros()
                local mItems = {}
                for _, m in ipairs(macros) do
                    local prefix = m.isGlobal and "" or "(C) "
                    mItems[#mItems + 1] = { name = prefix .. m.name, icon = m.icon, macroName = m.name,
                        macroChar = not m.isGlobal }
                end
                PopulateGrid(mItems, function(item)
                    ns.CC_AddSpecBinding({
                        type = "macro", macroName = item.macroName, macroChar = item.macroChar, icon = item.icon,
                        enabled = true, oocOnly = false, hovercast = false,
                        -- Both reactions: see the global macro add above.
                        hoverFriendly = true, hoverEnemy = true,
                    })
                    ns._ccSelSide = "spec"; ns._ccSelIndex = #(GetSpecBindings()); RebuildPage()
                end)
            elseif ui.mode == "item" then
                local eqItems = ns.CC_GetEquippedItems()
                PopulateGrid(eqItems, function(item)
                    ns.CC_AddSpecBinding({
                        type = "item", itemSlot = item.itemSlot, itemName = item.name, icon = item.icon,
                        enabled = true, oocOnly = false, hovercast = false,
                        hoverFriendly = true, hoverEnemy = true,
                    })
                    ns._ccSelSide = "spec"; ns._ccSelIndex = #(GetSpecBindings()); RebuildPage()
                end)
            else -- "action"
                PopulateGrid(CC_GetActionItems(), function(item)
                    ns.CC_AddSpecBinding({
                        type = item.type, enabled = true, oocOnly = false, hovercast = false,
                    })
                    ns._ccSelSide = "spec"; ns._ccSelIndex = #(GetSpecBindings()); RebuildPage()
                end)
            end
        end
        UpdateToggle()

        ui.onTab = function(key) ui.mode = key; UpdateToggle() end

        -- Auto-close on click outside (dropdown pattern: poll IsMouseButtonDown)
        popup:SetScript("OnShow", function(p)
            p:SetScript("OnUpdate", function(m)
                if not m:IsMouseOver() and not addSpecBtn:IsMouseOver()
                   and IsMouseButtonDown("LeftButton") then
                    m:Hide()
                end
            end)
        end)

        popup:Show()
    end)

    rightY = rightY - ADD_BTN_PAD - ADD_BTN_H - 10
    rightChild:SetHeight(max(10, math.abs(rightY)))

    local stickyRightBg = CreateFrame("Frame", nil, rightOuter)
    stickyRightBg:SetHeight(ADD_BTN_H + 20)
    stickyRightBg:SetPoint("BOTTOMLEFT", rightOuter, "BOTTOMLEFT", 0, 0)
    stickyRightBg:SetPoint("BOTTOMRIGHT", rightOuter, "BOTTOMRIGHT", 0, 0)
    stickyRightBg:SetFrameLevel(rightOuter:GetFrameLevel() + 4)
    local srbTex = stickyRightBg:CreateTexture(nil, "BACKGROUND")
    srbTex:SetAllPoints(); srbTex:SetColorTexture(17/255, 15/255, 12/255, 1)
    stickyRightBg:Hide()

    local stickySpecBtn = CreateFrame("Button", nil, rightOuter)
    stickySpecBtn:SetSize(btnW, ADD_BTN_H)
    stickySpecBtn:SetPoint("BOTTOMLEFT", rightOuter, "BOTTOMLEFT", floor((sidebarW - btnW * 2 - 8) / 2), 10)
    stickySpecBtn:SetFrameLevel(rightOuter:GetFrameLevel() + 5)
    local ssBg = stickySpecBtn:CreateTexture(nil, "BACKGROUND")
    ssBg:SetAllPoints(); ssBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    EllesmereUI.RoundBody(stickySpecBtn, ssBg)
    local ssLbl = MakeFont(stickySpecBtn, 11, 1, 1, 1, 1)
    ssLbl:SetPoint("CENTER"); ssLbl:SetText(EllesmereUI.L("Add New"))
    stickySpecBtn:SetScript("OnEnter", function() ssBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
    stickySpecBtn:SetScript("OnLeave", function() ssBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)
    stickySpecBtn:SetScript("OnClick", function()
        if ns._ccSpecPopup and ns._ccSpecPopup:IsShown() then ns._ccSpecPopup:Hide(); return end
        addSpecBtn:Click()
    end)

    local stickyQBBtn = CreateFrame("Button", nil, rightOuter)
    stickyQBBtn:SetSize(btnW, ADD_BTN_H)
    stickyQBBtn:SetPoint("LEFT", stickySpecBtn, "RIGHT", 8, 0)
    stickyQBBtn:SetFrameLevel(rightOuter:GetFrameLevel() + 5)
    local sqBg = stickyQBBtn:CreateTexture(nil, "BACKGROUND")
    sqBg:SetAllPoints(); sqBg:SetColorTexture(0.25, 0.25, 0.25, 0.6)
    EllesmereUI.RoundBody(stickyQBBtn, sqBg)
    local sqLbl = MakeFont(stickyQBBtn, 11, 1, 1, 1, 0.5)
    sqLbl:SetPoint("CENTER"); sqLbl:SetText(EllesmereUI.L("Quickbind"))
    stickyQBBtn:SetScript("OnEnter", function() sqBg:SetColorTexture(0.35, 0.35, 0.35, 0.8); sqLbl:SetAlpha(0.9) end)
    stickyQBBtn:SetScript("OnLeave", function() sqBg:SetColorTexture(0.25, 0.25, 0.25, 0.6); sqLbl:SetAlpha(0.5) end)
    stickyQBBtn:SetScript("OnClick", function() qbBtn:Click() end)

    stickySpecBtn:Hide()
    stickyQBBtn:Hide()

    local rightBtnBottom = math.abs(rightY)
    local function UpdateRightSticky()
        local scrollVal = rightScroll:GetVerticalScroll()
        local viewH = rightScroll:GetHeight()
        if rightBtnBottom > scrollVal + viewH then
            stickyRightBg:Show(); stickySpecBtn:Show(); stickyQBBtn:Show()
            addSpecBtn:SetAlpha(0); qbBtn:SetAlpha(0)
        else
            stickyRightBg:Hide(); stickySpecBtn:Hide(); stickyQBBtn:Hide()
            addSpecBtn:SetAlpha(1); qbBtn:SetAlpha(1)
        end
    end
    local origRightWheel = rightScroll:GetScript("OnMouseWheel")
    rightScroll:SetScript("OnMouseWheel", function(self, delta)
        origRightWheel(self, delta)
        UpdateRightSticky()
    end)
    UpdateRightSticky()

    ---------------------------------------------------------------------------
    --  CENTER CONTENT
    --  Uses the standard EUI row pattern: ROW_H=50 frames with RowBg,
    --  SIDE_PAD=20, label on left, control on right.
    ---------------------------------------------------------------------------
    local centerScroll = CreateFrame("ScrollFrame", nil, root)
    centerScroll:SetSize(centerW, visibleH)
    centerScroll:SetPoint("TOPLEFT", leftOuter, "TOPRIGHT", 0, 0)
    centerScroll:SetFrameLevel(root:GetFrameLevel() + 1)
    local centerFrame = CreateFrame("Frame", nil, centerScroll)
    centerFrame:SetSize(centerW, visibleH)
    centerFrame:SetFrameLevel(centerScroll:GetFrameLevel() + 1)
    centerScroll:SetScrollChild(centerFrame)
    local function CenterWheel(_, delta)
        -- Shift + wheel steps the Window Scale, as over the rest of the panel.
        if EllesmereUI._ShiftWheelScale(delta) then return end
        local s = centerScroll:GetVerticalScroll()
        local mx = max(0, centerFrame:GetHeight() - centerScroll:GetHeight())
        centerScroll:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
    end
    centerScroll:EnableMouseWheel(true)
    centerScroll:SetScript("OnMouseWheel", CenterWheel)

    local C_PAD = 16           -- padding inside center panel
    local ROW_H = 50           -- standard row height (matches Party Mode)
    local SIDE_PAD = 20        -- padding inside each row
    local rowW = centerW - C_PAD * 2  -- row width
    local centerY = 0
    -- Everything below Enable Click Casting gates on it; rows parent to bodyHost
    -- so a dimmable container can be swapped in after that first row.
    local bodyHost = centerFrame

    local function MakeRow(yPos)
        local row = CreateFrame("Frame", nil, bodyHost)
        PP.Size(row, rowW, ROW_H)
        PP.Point(row, "TOPLEFT", bodyHost, "TOPLEFT", C_PAD, yPos)
        EllesmereUI.RowBg(row, bodyHost)
        return row
    end

    local function RowLabel(row, text)
        local lbl = EllesmereUI.MakeFont(row, 14, nil,
            EllesmereUI.TEXT_WHITE_R, EllesmereUI.TEXT_WHITE_G, EllesmereUI.TEXT_WHITE_B)
        PP.Point(lbl, "LEFT", row, "LEFT", SIDE_PAD, 0)
        lbl:SetText(EllesmereUI.L(text))
        return lbl
    end

    local function RowToggle(row, getValue, setValue)
        local toggleW, toggleH = 36, 18
        local pill = CreateFrame("Button", nil, row)
        pill:SetSize(toggleW, toggleH)
        PP.Point(pill, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
        pill:SetFrameLevel(row:GetFrameLevel() + 2)
        -- Pill and knob on a pixel layer, as the settings toggle draws them.
        local L = EllesmereUI.MakePixelLayer(pill, EllesmereUI.TogglePillFit)
        local pillBg = L._frame:CreateTexture(nil, "BACKGROUND"); pillBg:SetAllPoints(L._frame)
        local knob = L._frame:CreateTexture(nil, "OVERLAY")
        L.track, L.knob, L.pad = pillBg, knob, 2
        local function Refresh()
            local on = getValue()
            if on then
                pillBg:SetVertexColor(accentColor.r, accentColor.g, accentColor.b, 1)
                knob:SetVertexColor(1, 1, 1, 1)
            else
                pillBg:SetVertexColor(0.25, 0.25, 0.25, 1)
                knob:SetVertexColor(0.5, 0.5, 0.5, 1)
            end
            local pad = L.padPx
            if pad then
                knob:ClearAllPoints()
                knob:SetPoint("TOPLEFT", L._frame, "TOPLEFT", on and (L.wp - pad - L.d) or pad, -pad)
            end
        end
        L.apply = Refresh
        L:Fit()
        Refresh()
        pill:SetScript("OnClick", function()
            local gen = PoolGen(pill)
            setValue(not getValue())
            -- A setter that renders the page again dressed this pill again
            -- (maybe as another row's): that render painted it.
            if PoolGen(pill) == gen then Refresh() end
        end)
        return pill, Refresh
    end

    -------------------------------------------------------------------
    --  GLOBAL OPTIONS section
    -------------------------------------------------------------------
    -- Accent-colored, matches W:SectionHeader style.
    do
        centerY = centerY - 6
        local secH = 33
        local secLabel = MakeFont(centerFrame, 11, 1, 1, 1, 0.75)
        secLabel:SetPoint("TOPLEFT", centerFrame, "TOPLEFT", C_PAD, centerY - 14)
        secLabel:SetText(EllesmereUI.L("GLOBAL OPTIONS"))
        local secLine = centerFrame:CreateTexture(nil, "ARTWORK")
        secLine:SetHeight(1)
        secLine:SetPoint("LEFT", secLabel, "RIGHT", 8, 0)
        secLine:SetPoint("RIGHT", centerFrame, "RIGHT", -C_PAD, 0)
        secLine:SetColorTexture(1, 1, 1, 0.08)
        centerY = centerY - secH
    end

    -- Row 1: Enable Click Casting (everything else gates on it). Locked while a
    -- conflicting click-cast addon is loaded (checked below) -- both would bind
    -- clicks on the same frames. That addon's loaded state can't change without
    -- a /reload, so this one-time check is authoritative for the session. Only
    -- an off toggle locks (CC_Init switches it off at login): one that still
    -- reads on stays clickable, so it can always be turned off.
    do
        local row = MakeRow(centerY)
        local lbl = RowLabel(row, "Enable Click Casting")
        local pill = RowToggle(row,
            function() return cc.enabled end,
            function(v)
                UndoStep("Enable Click Casting", nil, function() ns.CC_SetEnabled(v) end,
                    function() ns.CC_SetEnabled(cc.enabled) end)
                EllesmereUI:RefreshPage(true)
            end)
        if not cc.enabled and C_AddOns.IsAddOnLoaded("Clique") then
            lbl:SetAlpha(0.4)
            pill:SetAlpha(0.3)
            pill:SetScript("OnClick", nil)  -- non-interactive while the other addon owns clicks
            pill:SetScript("OnEnter", function(self)
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L('Please disable the addon "Clique" to use this feature.'))
            end)
            pill:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        end
        centerY = centerY - ROW_H
    end

    -- Holds every gated center control: dimmed + click-blocked when click-casting
    -- is off; everything below builds into this instead of centerFrame.
    local centerBody = CreateFrame("Frame", nil, centerFrame)
    centerBody:SetAllPoints(centerFrame)
    centerBody:SetFrameLevel(centerFrame:GetFrameLevel() + 1)
    bodyHost = centerBody
    local gatedTop = centerY  -- Y just below the Enable row; the gated region starts here

    do
        local row = MakeRow(centerY)
        RowLabel(row, "Trigger Bindings on Down")
        RowToggle(row,
            function() return cc.downClick end,
            function(v)
                UndoStep("Trigger Bindings on Down", nil, function() ns.CC_SetDownClick(v) end,
                    function() ns.CC_SetDownClick(cc.downClick) end)
            end)
        centerY = centerY - ROW_H
    end

    -- Clear Stuck Spell Targeting (AddTargetingClears): every binding's macro
    -- changes, so a switch re-applies them all.
    do
        local row = MakeRow(centerY)
        RowLabel(row, "Clear Stuck Spell Targeting")
        RowToggle(row,
            function() return cc.clearTargeting ~= false end,
            function(v)
                UndoStep("Clear Stuck Spell Targeting", nil, function()
                    if v then cc.clearTargeting = nil else cc.clearTargeting = false end
                    ns.CC_ApplyBindings()
                end)
            end)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Before a binding casts, cancel any spell still waiting for a target (the glowing hand cursor left by a cast on a unit it can't take), so the press casts instead of being swallowed."))
        end)
        row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        centerY = centerY - ROW_H
    end

    do
        local row = MakeRow(centerY)
        RowLabel(row, "Mouseover Frames")
        local mfValues = { all = "All Unit Frames", rf = "EUI Raid & Party Frames" }
        local mfOrder = { "all", "rf" }
        local ddCtrl = EllesmereUI.BuildDropdownControl(
            row, 190, row:GetFrameLevel() + 2,
            mfValues, mfOrder,
            function() return cc.allFrames and "all" or "rf" end,
            function(v) ns.CC_SetAllFrames(v == "all") end)
        PP.Point(ddCtrl, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
        centerY = centerY - ROW_H
    end

    -------------------------------------------------------------------
    --  PER-SPELL OPTIONS section
    -------------------------------------------------------------------
    do
        centerY = centerY - 12
        local secH = 33
        local secLabel = MakeFont(bodyHost, 11, 1, 1, 1, 0.75)
        secLabel:SetPoint("TOPLEFT", bodyHost, "TOPLEFT", C_PAD, centerY - 14)
        secLabel:SetText(EllesmereUI.L("PER-SPELL OPTIONS"))
        local secLine = bodyHost:CreateTexture(nil, "ARTWORK")
        secLine:SetHeight(1)
        secLine:SetPoint("LEFT", secLabel, "RIGHT", 8, 0)
        secLine:SetPoint("RIGHT", bodyHost, "RIGHT", -C_PAD, 0)
        secLine:SetColorTexture(1, 1, 1, 0.08)
        centerY = centerY - secH
    end

    if selectedBinding then
        local function BindingStep(label, fn)
            UndoStep(label, EllesmereUI.L(ns.CC_GetBindingName(selectedBinding)), fn)
        end

        -- Editing title with icon (centered, type label above name)
        do
            centerY = centerY - 10
            local titleRow = CreateFrame("Frame", nil, bodyHost)
            titleRow:SetSize(rowW, 44)
            titleRow:SetPoint("TOPLEFT", bodyHost, "TOPLEFT", C_PAD, centerY)

            local typeStr = "Spell"
            if selectedBinding.type == "macro" then typeStr = "Macro"
            elseif selectedBinding.type == "item" then typeStr = "Item"
            elseif selectedBinding.type == "target" then typeStr = "Action"
            elseif selectedBinding.type == "menu" then typeStr = "Action"
            elseif selectedBinding.type == "dispel" then typeStr = "Preset"
            elseif selectedBinding.type == "external" then typeStr = "Preset"
            end
            local tType = MakeFont(titleRow, 11, 1, 1, 1, 0.4)
            -- A pinned WoW Forever rank names its rank beside the type.
            local rankTxt = ns.CC_GetBindingRankText(selectedBinding)
            tType:SetText(EllesmereUI.L(typeStr) .. (rankTxt and ("  -  " .. rankTxt) or ""))

            local tName = MakeFont(titleRow, 15, 1, 1, 1, 0.9)
            tName:SetText(EllesmereUI.L(ns.CC_GetBindingName(selectedBinding)))

            local typeW = tType:GetStringWidth()
            local nameW = tName:GetStringWidth()
            local textW = max(typeW, nameW)
            local iconSz = 32
            local gap = 10
            local totalW = iconSz + gap + textW

            local tIcon = titleRow:CreateTexture(nil, "ARTWORK")
            tIcon:SetSize(iconSz, iconSz)
            tIcon:SetPoint("LEFT", titleRow, "CENTER", -totalW / 2, 0)
            tIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            tIcon:SetTexture(ns.CC_GetBindingIcon(selectedBinding))

            tType:ClearAllPoints()
            tType:SetPoint("TOPLEFT", tIcon, "TOPRIGHT", gap, 0)
            tName:ClearAllPoints()
            tName:SetPoint("BOTTOMLEFT", tIcon, "BOTTOMRIGHT", gap, 0)

            centerY = centerY - 53
        end

        -- Keybind row (Party Mode style button)
        do
            local row = MakeRow(centerY)
            RowLabel(row, "Keybind")
            -- The render is part of the step: it turns Cast On back to Frames
            -- for a bare left / right click.
            local function ApplyKey(newKey)
                BindingStep("Keybind", function()
                    selectedBinding.key = newKey
                    ns.CC_ApplyBindings()
                    RebuildPage()
                end)
            end
            local kbBtn = BuildKeybindButton(row, 180,
                function() return selectedBinding.key end,
                function(newKey)
                    ApplyKey(newKey)
                end,
                function()
                    ApplyKey(nil)
                end)
            PP.Point(kbBtn, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
            centerY = centerY - ROW_H
        end

        -- Smart Rez row: dead unit runs dynamic rez, living unit fires the
        -- binding's normal action. Only for macro-expressible actions (a [dead]
        -- /cast can lead); target/menu excluded -- no macro fallback (BuildMacroText).
        do
            local t = selectedBinding.type
            local canSmartRez = t == "spell" or t == "macro" or t == "item"
                or t == "dispel" or t == "external"
                or t == "trinket1" or t == "trinket2"
            if canSmartRez then
                local row = MakeRow(centerY)
                RowLabel(row, "Enable Dynamic Rez")
                RowToggle(row,
                    function() return selectedBinding.smartRez end,
                    function(v)
                        BindingStep("Enable Dynamic Rez", function()
                            selectedBinding.smartRez = v; ns.CC_ApplyBindings()
                        end)
                    end)
                centerY = centerY - ROW_H
            end
        end

        local hasAdvancedOpts = selectedBinding.type == "spell" or selectedBinding.type == "macro"
            or selectedBinding.type == "item" or selectedBinding.type == "dispel" or selectedBinding.type == "external"
            or selectedBinding.type == "trinket1" or selectedBinding.type == "trinket2"
            or selectedBinding.type == "dynamicrez"
        -- OOC-Only applies to spell/macro AND menu/target (suppresses the
        -- context menu / targeting in combat); menu/target's combat-gating is
        -- enforced securely via an attribute driver (see SetGatedType).
        if hasAdvancedOpts or selectedBinding.type == "menu" or selectedBinding.type == "target" then
            local row = MakeRow(centerY)
            local oocLabel = "Only Cast Out of Combat"
            if selectedBinding.type == "menu" then
                oocLabel = "Only Open Menu Out of Combat"
            elseif selectedBinding.type == "target" then
                oocLabel = "Only Target Out of Combat"
            end
            RowLabel(row, oocLabel)
            RowToggle(row,
                function() return selectedBinding.oocOnly end,
                function(v)
                    BindingStep(oocLabel, function()
                        selectedBinding.oocOnly = v; ApplyAndPaintMarks()
                    end)
                end)
            centerY = centerY - ROW_H
        end

        -- Content gate row: which content this binding is active in.
        -- Outside the chosen contexts the binding is simply not applied, so
        -- its key keeps doing whatever the player normally has bound.
        do
            local row = MakeRow(centerY)
            RowLabel(row, "Active In")
            -- Same checkbox dropdown the buff manager's filter pickers use, so
            -- any combination of Solo / Party / Raid can be ticked. It renders
            -- the summary itself ("All" when everything is on, "None" when
            -- nothing is). groupCtx stays nil while all three are on -- that is
            -- the default, so untouched bindings store nothing.
            local ctxItems = {
                { key = "solo",  label = "Solo",
                  tooltip = "Active while you are not in a group." },
                { key = "party", label = "Party",
                  tooltip = "Active in a PvE party." },
                { key = "raid",  label = "Raid",
                  tooltip = "Active in a PvE raid." },
                { key = "pvp",   label = "PvP",
                  tooltip = "Active in battlegrounds and arenas." },
            }
            local cbDD = EllesmereUI.BuildVisOptsCBDropdown(
                row, 160, row:GetFrameLevel() + 2,
                ctxItems,
                function(key) return CtxEnabled(selectedBinding, key) end,
                function(key, v)
                    -- nil means all-on, so materialize the full set before the
                    -- first tick turns one context off; collapse back to nil
                    -- once everything is on again.
                    local set = selectedBinding.groupCtx
                    if not set then
                        set = {}
                        for _, c in ipairs(CC_CTX_ORDER) do set[c] = true end
                        selectedBinding.groupCtx = set
                    end
                    set[key] = v and true or false
                    local n = 0
                    for _, c in ipairs(CC_CTX_ORDER) do
                        if set[c] == true then n = n + 1 end
                    end
                    if n == #CC_CTX_ORDER then selectedBinding.groupCtx = nil end
                    ApplyAndPaintMarks()
                end,
                nil, #CC_CTX_ORDER, nil, nil, nil, { undoDeep = function() return selectedBinding end, undoAfter = function() if ns.CC_ApplyBindings then ns.CC_ApplyBindings() end end })
            PP.Point(cbDD, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
            centerY = centerY - ROW_H
        end

        if hasAdvancedOpts then
            -- Hovercast row: a dropdown rather than a third toggle so the row
            -- count (and the page height) is unchanged -- the center column has
            -- no spare row.
            -- Hovercast is unavailable for bare left/right click, so those two
            -- entries are shown disabled with the reason as a tooltip.
            do
                local row = MakeRow(centerY)
                local isBareMouseBtn = selectedBinding.key == "BUTTON1" or selectedBinding.key == "BUTTON2"
                RowLabel(row, "Cast On")
                if isBareMouseBtn and selectedBinding.hovercast then
                    selectedBinding.hovercast = false
                    ApplyAndPaintMarks()
                end
                local hcValues = {
                    frames = "Frames",
                    units  = "Mouseover",
                    both   = "Frames and Mouseover",
                }
                local hcOrder = { "frames", "units", "both" }
                local ddCtrl = EllesmereUI.BuildDropdownControl(
                    row, 160, row:GetFrameLevel() + 2,
                    hcValues, hcOrder,
                    function()
                        if selectedBinding.hovercast == "both" then return "both" end
                        return selectedBinding.hovercast and "units" or "frames"
                    end,
                    function(v)
                        selectedBinding.hovercast = (v == "both" and "both")
                            or (v == "units" and true) or false
                        ns.CC_ApplyBindings()
                        RebuildPage()
                    end,
                    function(key)
                        if isBareMouseBtn and key ~= "frames" then
                            return EllesmereUI.L("Hovercast is not available for unmodified left/right click")
                        end
                        return false
                    end)
                PP.Point(ddCtrl, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
                centerY = centerY - ROW_H
            end

            -- Spell and item reactions use the same Friendly/Enemy toggles as
            -- Hovercast. Frame-only custom macros cannot safely share a key
            -- with a complementary action, so they do not expose reactions.
            -- The other types' macros do not read the reaction at all.
            if IsReactionBinding(selectedBinding) then
                do
                    local row = MakeRow(centerY)
                    RowLabel(row, "    Unit Types")
                    local ePill = RowToggle(row,
                        function() return selectedBinding.hoverEnemy == true end,
                        function(v)
                            BindingStep("Enemy", function()
                                selectedBinding.hoverEnemy = v
                                ns.CC_ApplyBindings()
                            end)
                            RebuildPage()
                        end)
                    local eLbl = MakeFont(row, 13, 1, 1, 1, 0.8)
                    eLbl:SetPoint("RIGHT", ePill, "LEFT", -8, 0)
                    eLbl:SetText(EllesmereUI.L("Enemy"))

                    local fPill = RowToggle(row,
                        function() return selectedBinding.hoverFriendly ~= false end,
                        function(v)
                            BindingStep("Friendly", function()
                                selectedBinding.hoverFriendly = v
                                ns.CC_ApplyBindings()
                            end)
                            RebuildPage()
                        end)
                    fPill:ClearAllPoints()
                    PP.Point(fPill, "RIGHT", eLbl, "LEFT", -18, 0)
                    local fLbl = MakeFont(row, 13, 1, 1, 1, 0.8)
                    fLbl:SetPoint("RIGHT", fPill, "LEFT", -8, 0)
                    fLbl:SetText(EllesmereUI.L("Friendly"))
                    centerY = centerY - ROW_H
                end
                if selectedBinding.type == "spell" or selectedBinding.type == "item" then
                    local note = MakeFont(bodyHost, 11, 1, 1, 1, 0.45)
                    note:SetPoint("TOPLEFT", bodyHost, "TOPLEFT", C_PAD + SIDE_PAD + 20, centerY - 5)
                    note:SetText(EllesmereUI.L("Disabling both disables this binding."))
                    centerY = centerY - 22
                end
                if ns.CC_CanSelfCast(selectedBinding) then
                    local row = MakeRow(centerY)
                    RowLabel(row, "Self Cast Without Target")
                    local scPill
                    scPill = RowToggle(row,
                        function() return selectedBinding.selfCast == true end,
                        function(v)
                            local b = selectedBinding
                            EllesmereUI._UndoDo(scPill, EllesmereUI.L("Self Cast Without Target"), nil,
                                function() return b end, function() ns.CC_ApplyBindings() end,
                                function() b.selfCast = v or nil end)
                            ns.CC_ApplyBindings()
                        end)
                    row:EnableMouse(true)
                    row:SetScript("OnEnter", function(self)
                        EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("When the mouse is over an enemy or no unit at all, this key casts the spell on yourself. Whatever else the key is bound to no longer fires."))
                    end)
                    row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                    centerY = centerY - ROW_H
                end
            end
        end
    else
        local hint = MakeFont(bodyHost, 12, 1, 1, 1, 0.25)
        hint:SetPoint("TOP", bodyHost, "TOP", 0, centerY - 50)
        hint:SetJustifyH("CENTER")
        hint:SetText(EllesmereUI.L("Select a binding from either sidebar to edit its options"))
    end

    -- SPELL STRIP (right edge, always visible): narrow scrollable column of
    -- class/spec spell icons. Click to add. Built on the first page build and
    -- re-dressed on every later one; its icon cells are pooled by index.
    do
        local SS_ICON = 32
        local SS_PAD = 10
        local SS_GAP = 4

        -- Parent to the EUI panel (outside the scroll system) so it's flush with the window edge
        local euiPanel = scrollFrame:GetParent()
        local host = euiPanel or root
        local stripOuter = ns._ccSpellStrip
        if not stripOuter then
            stripOuter = CreateFrame("Frame", nil, host)
            -- Held across renders: never handed out again by the options page
            -- pool should it be made on a pool host (a no-op on the panel).
            POOL.Keep(stripOuter)
            stripOuter:SetFrameLevel(host:GetFrameLevel() + 10)
            local stripBg = stripOuter:CreateTexture(nil, "BACKGROUND")
            stripBg:SetAllPoints(); stripBg:SetColorTexture(0, 0, 0, 0.6)
            local stripOverlay = CreateFrame("Frame", nil, stripOuter)
            stripOverlay:SetAllPoints()
            stripOverlay:SetFrameLevel(stripOuter:GetFrameLevel() + 20)
            stripOverlay:EnableMouse(false)
            local overlayTex = stripOverlay:CreateTexture(nil, "OVERLAY")
            overlayTex:SetAllPoints(); overlayTex:SetColorTexture(0, 0, 0, 0.5)
            -- Hover look, applied once per frame; a page build drops a queued
            -- update by clearing _pending.
            local function StripUpdate()
                if not stripOuter._pending then return end
                stripOuter._pending = false
                if stripOuter._wantHover then
                    stripOuter:SetAlpha(1); overlayTex:SetAlpha(0)
                else
                    stripOuter:SetAlpha(0.35); overlayTex:SetAlpha(0.5)
                end
            end
            local function StripEnter()
                stripOuter._wantHover = true
                if not stripOuter._pending then stripOuter._pending = true; C_Timer.After(0, StripUpdate) end
            end
            local function StripLeave()
                stripOuter._wantHover = false
                if not stripOuter._pending then stripOuter._pending = true; C_Timer.After(0, StripUpdate) end
            end

            stripOuter:SetScript("OnEnter", StripEnter)
            stripOuter:SetScript("OnLeave", StripLeave)

            local stripScroll = CreateFrame("ScrollFrame", nil, stripOuter)
            stripScroll:SetPoint("TOPLEFT", stripOuter, "TOPLEFT", 0, -SS_PAD)
            stripScroll:SetPoint("BOTTOMRIGHT", stripOuter, "BOTTOMRIGHT", 0, SS_PAD)
            stripScroll:SetFrameLevel(stripOuter:GetFrameLevel() + 1)
            local stripChild = CreateFrame("Frame", nil, stripScroll)
            stripChild:SetWidth(SPELL_STRIP_W)
            stripScroll:SetScrollChild(stripChild)
            stripScroll:EnableMouseWheel(true)
            stripScroll:SetScript("OnMouseWheel", function(self, delta)
                local s = self:GetVerticalScroll()
                local mx = max(0, stripChild:GetHeight() - self:GetHeight())
                self:SetVerticalScroll(max(0, min(mx, s - delta * 30)))
            end)

            stripOuter._overlay, stripOuter._overlayTex = stripOverlay, overlayTex
            stripOuter._scroll, stripOuter._child = stripScroll, stripChild
            stripOuter._enter, stripOuter._leave = StripEnter, StripLeave
            stripOuter._cells = {}
            ns._ccSpellStrip = stripOuter
        end
        -- Every build starts the strip from the look a new one has: resting
        -- alpha, scrolled to the top, no queued hover update.
        if stripOuter:GetParent() ~= host then stripOuter:SetParent(host) end
        stripOuter:SetSize(SPELL_STRIP_W, visibleH)
        stripOuter:ClearAllPoints()
        stripOuter:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", 0, 0)
        stripOuter:SetFrameLevel(host:GetFrameLevel() + 10)
        stripOuter._overlay:SetFrameLevel(stripOuter:GetFrameLevel() + 20)
        stripOuter._scroll:SetFrameLevel(stripOuter:GetFrameLevel() + 1)
        stripOuter._pending = false
        stripOuter._wantHover = false
        stripOuter:SetAlpha(0.35)
        stripOuter._overlayTex:SetAlpha(1)
        local stripScroll, stripChild = stripOuter._scroll, stripOuter._child
        local StripEnter, StripLeave = stripOuter._enter, stripOuter._leave
        local cells = stripOuter._cells
        stripScroll:SetVerticalScroll(0)
        stripOuter:Show()

        -- Icons only here: a WoW Forever spell shows its top rank alone (the
        -- lower ranks are picked from the Add and Quickbind grids, which label them).
        local spells = ns.CC_GetClassSpells(true)
        local stripY = 0
        for i, sp in ipairs(spells) do
            local cell = cells[i]
            if not cell then
                cell = CreateFrame("Button", nil, stripChild)
                cell:SetSize(SS_ICON, SS_ICON)
                local iconTex = cell:CreateTexture(nil, "ARTWORK")
                iconTex:SetAllPoints()
                iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                local iconBdr = CreateFrame("Frame", nil, cell)
                iconBdr:SetAllPoints()
                iconBdr:SetFrameLevel(cell:GetFrameLevel() + 1)
                iconBdr:Hide()
                if PP then PP.CreateBorder(iconBdr, accentColor.r, accentColor.g, accentColor.b, 1, 2) end
                cell._tex, cell._bd = iconTex, iconBdr
                cells[i] = cell
            end
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", stripChild, "TOPLEFT", 10, stripY)
            cell:Show()

            local iconTex, iconBdr = cell._tex, cell._bd
            iconTex:SetTexture(sp.icon or 134400)
            local alreadyBound = ns.CC_IsSpellBound(boundSpells, sp.id, sp.name)
            iconTex:SetAlpha(alreadyBound and 0.3 or 1)
            iconBdr:Hide()
            if PP then PP.SetBorderColor(iconBdr, accentColor.r, accentColor.g, accentColor.b, 1) end

            cell:SetScript("OnEnter", function()
                iconBdr:Show()
                StripEnter()
                if not ns.CC_RankTip(cell, sp) then EllesmereUI.ShowWidgetTooltip(cell, sp.name) end
            end)
            cell:SetScript("OnLeave", function()
                iconBdr:Hide()
                StripLeave()
                EllesmereUI.HideWidgetTooltip()
            end)
            cell:SetScript("OnClick", function()
                UndoStep("Add", sp.name, function()
                    ns.CC_AddSpecBinding({
                        type = "spell", spell = sp.name, spellID = sp.id, icon = sp.icon,
                        enabled = true, oocOnly = false, hovercast = false,
                        hoverFriendly = true, hoverEnemy = true,
                    })
                end, AfterListUndo)
                ns._ccSelSide = "spec"
                ns._ccSelIndex = #(GetSpecBindings())
                RebuildPage()
            end)

            stripY = stripY - (SS_ICON + SS_GAP)
        end
        for i = #spells + 1, #cells do cells[i]:Hide() end
        stripChild:SetHeight(max(10, math.abs(stripY)))
        -- A strip frame holding the mouse focus is reused in place, so it never
        -- gets the OnEnter a new strip would: replay it.
        if not CC_ReplayFocusEnter(cells, #spells) then
            local foci = GetMouseFoci and GetMouseFoci()
            if foci then
                for k = 1, #foci do
                    if foci[k] == stripOuter then StripEnter(); break end
                end
            end
        end
    end

    -- Click-casting off: whole UI gates on Enable. Sidebars dim to 60% alpha +
    -- swallow clicks via a black overlay; center's gated body dims + blocks
    -- clicks (the Enable row itself stays interactive on centerFrame above).
    if not cc.enabled then
        for _, sb in ipairs({ leftOuter, rightOuter }) do
            sb:SetAlpha(0.6)
            local ov = CreateFrame("Frame", nil, root)
            ov:SetAllPoints(sb)
            ov:SetFrameLevel(sb:GetFrameLevel() + 100)
            ov:EnableMouse(true)
            ov:EnableMouseWheel(true)
            ov:SetScript("OnMouseWheel", function() end)
            local ovTex = ov:CreateTexture(nil, "OVERLAY")
            ovTex:SetAllPoints()
            ovTex:SetColorTexture(.08, .08, .08, 0.4)
        end

        centerBody:SetAlpha(0.4)
        -- Block only the gated region (below the Enable row) so the toggle stays usable.
        local blocker = CreateFrame("Frame", nil, centerBody)
        blocker:SetPoint("TOPLEFT", centerBody, "TOPLEFT", 0, gatedTop)
        blocker:SetPoint("BOTTOMRIGHT", centerBody, "BOTTOMRIGHT", 0, 0)
        blocker:SetFrameLevel(centerBody:GetFrameLevel() + 100)
        blocker:EnableMouse(true)
        blocker:EnableMouseWheel(true)
        blocker:SetScript("OnMouseWheel", CenterWheel)
    end

    -- A render keeps the scroll offset while the same binding stays selected.
    centerFrame:SetHeight(max(visibleH, 16 - centerY))
    local selKey = tostring(selectedSide) .. ":" .. tostring(selectedIndex)
    local keep = ns._ccCenterScroll
    if not keep or keep.sel ~= selKey then
        keep = { sel = selKey, offset = 0 }
        ns._ccCenterScroll = keep
    end
    keep.offset = min(keep.offset, max(0, centerFrame:GetHeight() - visibleH))
    centerScroll:SetVerticalScroll(keep.offset)
    centerScroll:SetScript("OnVerticalScroll", function(_, value) keep.offset = value end)

    EllesmereUI._EndRootRender("rf.cc")
    return 0  -- bypass framework scroll (custom root)
end
