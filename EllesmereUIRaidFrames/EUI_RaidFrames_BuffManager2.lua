if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_RaidFrames_BuffManager2.lua
-- 12.1 Buff Manager v2: the spell -> filter -> indicator model.
-- FILTERS are named spell sets: presets ship with the addon (rename/delete
-- locked, curated lists), users add custom filters and spell IDs, every spell
-- has an on/off checkbox. INDICATORS consume filters and/or direct spells;
-- the runtime set is the UNION of direct spells and assigned filters' enabled
-- spells. Buff spellID filtering is engine-legal on friendly units (helpful
-- auras on assistable targets pass the identity gate). Class tags are UI
-- grouping ONLY: the runtime includes every enabled spell, since externals/
-- raid CDs are cast BY other classes. There is NO base grid for buffs (unlike
-- the Debuff Manager); three ordinary indicator groups seed per spec instead:
-- "Defensives & Utility" (Defensives + Raid CDs + Utility + Externals)
-- center, "Core Healing Buffs" top left, "Lesser Healing Buffs" top right.
-- The Defensives & Utility group's position migrates from the retired
-- defensives-row setting; brand-new profiles default to center.
--
-- WIPE STRATEGY: v2 reads ONLY p.bm2. The legacy BM keys (bmIndicators/
-- bmSimple/bmDisplayMode, override-banked configs) are LEFT INTACT and
-- ignored: profiles are shared with the 12.0 client through SavedVariables,
-- so wiping them here would destroy the user's retail Buff Manager. Physical
-- deletion belongs to the at-launch cleanup pass.

local _, ns = ...
local EllesmereUI = _G.EllesmereUI
-- WoW Forever one-time buff clear (EllesmereUI_Migration.lua); nil on every
-- other client.
local FVBW = EllesmereUI.FvBW

-------------------------------------------------------------------------------
-- Preset filter definitions
-------------------------------------------------------------------------------
-- Preset identity/order and the curated spell lists live in the parent's
-- shared catalogue (EllesmereUI_BuffPresets.lua) -- THE single curation
-- source, also consumed (alt-flattened) by Player Aura Bars' filter seed.
-- Add or edit curated ids THERE, never here.
local PRESET_FILTERS = EllesmereUI.BUFF_PRESETS.filters
ns.BM2_PRESET_FILTERS = PRESET_FILTERS

-- Curated spell lists: see the parent catalogue (shape documented there).
local DEFAULT_FILTER_SPELLS = EllesmereUI.BUFF_PRESETS.spells
ns.BM2_DEFAULT_FILTER_SPELLS = DEFAULT_FILTER_SPELLS

-- Profiles shared between retail and WoW Forever: the other client's curated
-- ids per preset key, and the preset keys only that client offers (see the
-- parent catalogue). Preset filters keep both stored untouched; here they are
-- inert and hidden.
local OTHER_IDS = EllesmereUI.BUFF_PRESET_OTHER_IDS
local OTHER_ONLY_PRESETS = {}
do
    local offered = {}
    for i = 1, #PRESET_FILTERS do offered[PRESET_FILTERS[i].key] = true end
    local other = EllesmereUI.BUFF_PRESET_OTHER_FILTERS
    for i = 1, #other do
        if not offered[other[i].key] then OTHER_ONLY_PRESETS[other[i].key] = true end
    end
end

-- A stored preset filter only the other client offers: kept untouched for
-- the profile's next visit there, invisible to every list and lookup here.
local function OtherClientPreset(f)
    local key = f.preset
    return key ~= nil and OTHER_ONLY_PRESETS[key] == true
end

-- A spell a preset filter keeps only because the other client's catalogue
-- curates it there (not curated here, not user-added): its stored state
-- waits for that client, and here it counts as absent -- no editor row, no
-- resolution, no filter color.
local function OtherClientSpell(f, id)
    local key = f.preset
    local other = key and OTHER_IDS[key]
    if not (other and other[id]) then return false end
    local curated = DEFAULT_FILTER_SPELLS[key]
    return not (curated and curated[id]) and not (f.custom and f.custom[id])
end
ns.BM2_OtherClientSpell = OtherClientSpell

-- Primary -> alternates, built from the curated data at load. Resolution
-- expands every primary so alternates follow their primary's checkbox state.
local PRESET_ALTS = {}
local PRESET_RANK_AURAS, PRESET_RANKS, PRESET_RANK_BOOK_NAMES
-- Class tag per curated spell (alternates inherit the primary's); drives
-- class-aware display picks like the sidebar tile icon.
local SPELL_CLASS = {}
for _, spells in pairs(DEFAULT_FILTER_SPELLS) do
    for id, info in pairs(spells) do
        if info.alts then PRESET_ALTS[id] = info.alts end
        if info.class then
            SPELL_CLASS[id] = info.class
            if info.alts then
                for i = 1, #info.alts do SPELL_CLASS[info.alts[i]] = info.class end
            end
        end
    end
end
ns.BM2_PresetAlts = PRESET_ALTS
ns.BM2_SpellClass = SPELL_CLASS
-- WoW Forever: alternate -> primary over the curated families (disjoint on
-- that catalogue). A direct pick or user filter holding a rank alternate
-- resolves to its family's primary, so it keeps matching every rank, unless
-- Choose Spell Ranks narrows it to chosen ranks. nil on every other client.
if EllesmereUI.IS_FOREVER == true then
    local ap = {}
    for id, alts in pairs(PRESET_ALTS) do
        for i = 1, #alts do ap[alts[i]] = id end
    end
    ns.BM2_ForeverAltPrimary = ap
end

local function InitRankData()
    if PRESET_RANKS then return end
    PRESET_RANKS, PRESET_RANK_AURAS, PRESET_RANK_BOOK_NAMES = {}, {}, {}
    for _, spells in pairs(DEFAULT_FILTER_SPELLS) do
        for id, info in pairs(spells) do
            if info.rankAuras then PRESET_RANK_AURAS[id] = info.rankAuras end
            if info.rankBookByName then PRESET_RANK_BOOK_NAMES[id] = true end
            if info.ranks then
                for rank, ids in ipairs(info.ranks) do
                    for i = 1, #ids do PRESET_RANKS[ids[i]] = rank end
                end
            end
        end
    end
end

local function SpellRank(id)
    InitRankData()
    if PRESET_RANKS[id] then return PRESET_RANKS[id] end
    if not (C_Spell and C_Spell.GetSpellSubtext) then return nil end
    local text = C_Spell.GetSpellSubtext(id)
    return text and tonumber(text:match("%d+")) or nil
end

function ns.BM2_ForeverPrimary(id)
    local ap = ns.BM2_ForeverAltPrimary
    return (ap and ap[id]) or id
end

-- knownRanks[id] = the answer asked; knownQuery[id] = its by-name rank (0 = none),
-- false when asked by ID alone, so SPELLS_CHANGED can ask the same again.
local knownRanks, knownNames, knownQuery
local rankSpellCache, knownRankSpellCache
local knownRankWatch
local knownRankFrame
local KnownRanksMoved
local function RefreshKnownRanks()
    if knownRankWatch and ns.RFC_ReloadAll then ns.RFC_ReloadAll() end
end
local function WatchKnownRanks(active)
    if not EllesmereUI.IS_FOREVER or knownRankWatch == active then return end
    if not knownRankFrame then
        if not active then return end
        knownRankFrame = CreateFrame("Frame")
        -- Reload only when a rank resolution asked about changed (training, a
        -- talent); every other SPELLS_CHANGED re-asks those few ids and stops.
        knownRankFrame:SetScript("OnEvent", function()
            local old, query = knownRanks, knownQuery
            knownRanks, knownNames, knownQuery = nil, nil, nil
            if old and not KnownRanksMoved(old, query) then return end
            knownRankSpellCache = nil
            if InCombatLockdown() then
                ns.CombatQueue.Defer("BM2KnownRanks", RefreshKnownRanks)
            else
                RefreshKnownRanks()
            end
        end)
    end
    knownRankWatch = active
    knownRankSpellCache = nil
    knownRanks, knownNames, knownQuery = nil, nil, nil
    if active then
        knownRankFrame:RegisterEvent("SPELLS_CHANGED")
    else
        knownRankFrame:UnregisterEvent("SPELLS_CHANGED")
    end
end

local function PlayerKnowsRank(id, rank, byName)
    knownRanks = knownRanks or {}
    if knownRanks[id] ~= nil then return knownRanks[id] end
    local known = C_SpellBook.IsSpellKnown(id)
    if not known and byName then
        if not knownNames then
            knownNames = {}
            for _, spell in ipairs(ns.CC_GetClassSpells(false)) do
                local ranks = knownNames[spell.name]
                if not ranks then ranks = {}; knownNames[spell.name] = ranks end
                ranks[spell.rankNum or 0] = true
            end
        end
        local name = C_Spell.GetSpellName(id)
        known = name and knownNames[name] and knownNames[name][rank or 0] or false
    end
    knownRanks[id] = known and true or false
    knownQuery = knownQuery or {}
    knownQuery[id] = byName and (rank or 0) or false
    return knownRanks[id]
end

KnownRanksMoved = function(old, query)
    for id, was in pairs(old) do
        local q = query and query[id]
        if PlayerKnowsRank(id, q or nil, q ~= nil and q ~= false) ~= was then return true end
    end
    return false
end

-- A rank can have multiple aura ids; keep them together in one candidate slot.
function ns.BM2_ForeverRankSpell(id, choice, knownOnly)
    local primary = ns.BM2_ForeverPrimary(id)
    local cache
    if knownOnly then cache = knownRankSpellCache else cache = rankSpellCache end
    local cacheable = choice ~= nil and (not knownOnly or knownRankWatch)
    local cached = cacheable and cache and cache[primary] and cache[primary][choice]
    if cached then return cached.id, cached.includes end
    InitRankData()
    local byName = PRESET_RANK_BOOK_NAMES[primary]
    local alts = PRESET_ALTS[primary]
    local byRank, highest, complete = {}, nil, true
    local function Add(sid)
        local rank = SpellRank(sid)
        if rank then
            local ids = byRank[rank]
            if not ids then ids = {}; byRank[rank] = ids end
            ids[#ids + 1] = sid
            if (not knownOnly or PlayerKnowsRank(sid, rank, byName)) and (not highest or rank > highest) then
                highest = rank
            end
        else
            complete = false
        end
    end
    Add(primary)
    if alts then
        for i = 1, #alts do Add(alts[i]) end
    end
    if not highest then
        if knownOnly and PlayerKnowsRank(primary, nil, byName) then return primary, { [primary] = true } end
        return nil
    end
    local wanted = type(choice) == "number" and byRank[choice] and choice or highest
    local ids = byRank[wanted]
    local include = {}
    local auraMap = PRESET_RANK_AURAS[primary]
    for i = 1, #ids do
        include[ids[i]] = true
        local auras = auraMap and auraMap[ids[i]]
        if auras then
            for j = 1, #auras do include[auras[j]] = true end
        end
    end
    -- Spell data may still be loading; don't cache a partially known family.
    if cacheable and complete then
        if not cache then
            cache = {}
            if knownOnly then knownRankSpellCache = cache else rankSpellCache = cache end
        end
        cache[primary] = cache[primary] or {}
        cache[primary][choice] = { id = ids[1], includes = include }
    end
    return ids[1], include
end

function ns.BM2_ForeverOrderSpell(ind, id, resolved)
    if not ns.BM2_RanksEnabled() then return ns.BM2_ForeverPrimary(id) end
    if resolved and not ns.BM2_HasDefaultFilter(ind) then
        local primary = ns.BM2_ForeverPrimary(id)
        for i = 1, #resolved do
            if ns.BM2_ForeverPrimary(resolved[i]) == primary then return resolved[i] end
        end
    end
    local choice = not ns.BM2_HasDefaultFilter(ind) and ind.foreverExtraRank
    return (choice and choice ~= "all"
        and ns.BM2_ForeverRankSpell(id, choice, choice == "highest" and ind.ownOnly == true))
        or ns.BM2_ForeverPrimary(id)
end

function ns.BM2_ForeverRankChoices(ind)
    local available = {}
    local function AddRank(id)
        local rank = SpellRank(id)
        if rank then available[rank] = true end
    end
    local function AddFamily(id)
        local primary = ns.BM2_ForeverPrimary(id)
        AddRank(primary)
        local alts = PRESET_ALTS[primary]
        if alts then
            for i = 1, #alts do AddRank(alts[i]) end
        end
    end
    for _, id in ipairs(ind and ind.spells or {}) do AddFamily(id) end
    local selected = ind and ind.foreverExtraRank
    local values = { all = "All Ranks", highest = "Highest Available" }
    if type(selected) == "number" then
        values[selected] = EllesmereUI.Lf("Rank %d", selected)
    end
    local order = { "all", "highest" }
    local ranks = {}
    for rank in pairs(available) do ranks[#ranks + 1] = rank end
    table.sort(ranks)
    for _, rank in ipairs(ranks) do
        values[rank] = EllesmereUI.Lf("Rank %d", rank)
        order[#order + 1] = rank
    end
    return values, order
end

local function SingleRank(id, includes)
    local rank = SpellRank(id)
    if not rank then return nil end
    if includes then
        for sid in pairs(includes) do
            local other = SpellRank(sid)
            if other and other ~= rank then return nil end
        end
    end
    return rank
end

function ns.BM2_RankLabel(id, name, includes)
    if not EllesmereUI.IS_FOREVER then return name end
    if includes and not SingleRank(id, includes) then return name end
    if C_Spell and C_Spell.GetSpellSubtext then
        local rank = C_Spell.GetSpellSubtext(id)
        if rank and rank ~= "" then return name .. " (" .. rank .. ")" end
    end
    InitRankData()
    local rank = PRESET_RANKS[id]
    if rank then return name .. " (" .. EllesmereUI.Lf("Rank %d", rank) .. ")" end
    return name
end

function ns.BM2_DirectExact(ind)
    if EllesmereUI.IS_FOREVER then return nil end
    return ind.exactSpells
end

function ns.BM2_IndicatorRank(ind)
    if not (ns.BM2_RanksEnabled() and ind.showRank == true)
        or ns.BM2_HasDefaultFilter(ind) then return nil end
    local spells = ind.spells
    if not (spells and #spells > 0 and ind.exactSpells) then return nil end
    local rank
    for i = 1, #spells do
        if not ind.exactSpells[spells[i]] then return nil end
        local aliases = ind.rankIncludes and ind.rankIncludes[spells[i]]
        local n = SingleRank(spells[i], aliases)
        if not n or (rank and rank ~= n) then return nil end
        rank = n
    end
    return rank and tostring(rank) or nil
end

-- Sorted array of every curated spell id: the Search Spells popup universe.
function ns.BM2_AllPresetSpells()
    local set = {}
    for _, spells in pairs(DEFAULT_FILTER_SPELLS) do
        for id in pairs(spells) do set[id] = true end
    end
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end

-------------------------------------------------------------------------------
-- Storage
-------------------------------------------------------------------------------
local function P()
    return ns.db and ns.db.profile
end

function ns.BM2_RanksEnabled()
    local p = P()
    return EllesmereUI.IS_FOREVER and p and p.bmSpellRanksEnabled == true or false
end

function ns.BM2_SyncRankProfile()
    if not ns.BM2_RanksEnabled() then WatchKnownRanks(false) end
end

function ns.BM2_SetRanksEnabled(enabled)
    local p = P()
    if not p then return end
    p.bmSpellRanksEnabled = enabled and true or nil
    if not enabled then WatchKnownRanks(false) end
    ns.BM2_Invalidate()
end

-------------------------------------------------------------------------------
-- One-shot legacy import (only while the profile has no bm2 store): legacy
-- Buff Manager buckets that were customized carry into v2 as direct-spell
-- indicators, grouping preserved 1:1; default buckets go to SeedSpec instead.
-------------------------------------------------------------------------------

local function LegacyCopy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = LegacyCopy(x) end
    return t
end

-- Spell arrays compare as SETS: only membership is user-editable, not order.
local function SameSpellSet(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then return false end
    local set = {}
    for i = 1, #a do set[a[i]] = true end
    for i = 1, #b do
        if not set[b[i]] then return false end
    end
    return true
end

local function SameValue(a, b)
    if type(a) == "table" and type(b) == "table" then
        for k, v in pairs(a) do
            if not SameValue(v, b[k]) then return false end
        end
        for k in pairs(b) do
            if a[k] == nil then return false end
        end
        return true
    end
    return a == b
end

-- Untouched = every field the stored indicator carries matches the freshly
-- built default (fields the default lacks are ignored). When in doubt migrate:
-- copying a near-default setup is harmless, dropping a customized one is not.
local function IndMatchesDefault(ind, def)
    if (ind.type or "icon") ~= "icon" then return false end
    if ind.position ~= def.position then return false end
    if not SameSpellSet(ind.spells, def.spells) then return false end
    for k, v in pairs(ind) do
        if k ~= "id" and k ~= "spells" and k ~= "position" then
            local dv = def[k]
            if dv ~= nil and not SameValue(v, dv) then return false end
        end
    end
    return true
end

local function IsDefaultBucket(specKey, list)
    local newInd = ns.BM_NewIndicator
    local presets = ns.BM_DefaultIndicators and ns.BM_DefaultIndicators[specKey]
    if not newInd or not presets then return #list == 0 end
    if #list ~= #presets then return false end
    for i = 1, #presets do
        local def = newInd("icon", presets[i].spells)
        def.position = presets[i].pos
        if presets[i].pos == "TOPRIGHT" then def.growDirection = "LEFT" end
        if not IndMatchesDefault(list[i], def) then return false end
    end
    return true
end

-- Frame Alpha has no 12.1 renderer (fading needs per-aura presence, secret in
-- combat) so those indicators drop; Frame Border migrates (containers render).
local IMPORT_SKIP_TYPES = { framealpha = true }

-- Legacy indicator -> v2: same shape, empty filter assignments, spells kept
-- as direct spells. Own-only is per-INDICATOR in v2, so the legacy per-spell
-- resolution (ownOnlySpells, else ownOnly, nil = own-only) collapses by
-- MAJORITY (tie = any-caster). Removed per-icon size offsets never carry
-- over; nil return = retired type.
local function ImportLegacyInd(ind)
    if IMPORT_SKIP_TYPES[ind.type or "icon"] then return nil end
    local v = LegacyCopy(ind)
    v.filters = {}
    local ownSpells = ind.ownOnlySpells
    local ownFallback = ind.ownOnly ~= false
    local total, ownCount = 0, 0
    for i = 1, #(ind.spells or {}) do
        local sid = ind.spells[i]
        local own
        if ownSpells and ownSpells[sid] ~= nil then
            own = ownSpells[sid]
        else
            own = ownFallback
        end
        total = total + 1
        if own then ownCount = ownCount + 1 end
    end
    v.ownOnly = ownCount > (total - ownCount)
    v.ownOnlySpells = nil
    v.sizeOffsets = nil
    return v
end

-- Legacy indicator array -> v2 list (nil if nothing survives the type skip).
function ns.BM2_ImportLegacyBucket(list)
    local out
    for i = 1, #(list or {}) do
        local v = ImportLegacyInd(list[i])
        if v then
            out = out or {}
            out[#out + 1] = v
        end
    end
    return out
end

-- bmIndicators-shaped legacy set -> v2 fork data { specs, seeded }. Simple-
-- grid sets convert to empty (no v2 home; every spec takes the starter
-- groups). Used by the profile one-shot and by override-layer conversion.
function ns.BM2_ConvertLegacySet(src, displayMode)
    local out = { specs = {}, seeded = {} }
    if type(src) ~= "table" or displayMode == "simple" then return out end
    for specKey, list in pairs(src) do
        -- Any customized bucket migrates, INCLUDING one customized down to
        -- nothing (all indicators deleted, or only retired types left): an
        -- empty seeded bucket preserves "no buff display" intent, where
        -- leaving it unseeded would force the starter groups back on.
        if type(list) == "table" and not IsDefaultBucket(specKey, list) then
            local inds = ns.BM2_ImportLegacyBucket(list) or {}
            local maxId = 0
            for i = 1, #inds do
                local id = tonumber(inds[i].id) or 0
                if id > maxId then maxId = id end
            end
            out.specs[specKey] = {
                nextId = math.max(1000001, maxId + 1),
                inds = inds,
            }
            out.seeded[specKey] = true
        end
    end
    return out
end

-- Legacy truth is LIVE bmIndicators, deliberately even while a BM override
-- fork is applied: the runtime pointer says live IS the fork, so the store
-- must mirror it (the first harvest banks live v2 data into the fork's
-- layer). Baseline and other forks convert lazily in _ERF_BM2ApplyLayer.
local function ImportLegacyProfile(p, b)
    local fork = ns.BM2_ConvertLegacySet(p.bmIndicators, p.bmDisplayMode)
    b.specs = fork.specs
    b.seeded = fork.seeded
end

local function Store()
    local p = P()
    if not p then return nil end
    local b = p.bm2
    -- WoW Forever: the one-time buff clear ("fvBuffWipe" is its frozen mark,
    -- EllesmereUI_Migration.lua). A missing store is built blank there, so the
    -- legacy one-shot below never runs on that client.
    if FVBW and not (b and b.fvBuffWipe) then
        local nb = FVBW.ClearBM(p)
        if nb then b = nb; ns.BM2_Invalidate() end
    end
    if not b then
        b = { filters = { nextId = 1, list = {} }, specs = {}, seeded = {} }
        p.bm2 = b
        ImportLegacyProfile(p, b)
    end
    return b
end

-------------------------------------------------------------------------------
-- Override-layer bridge (SpecOverrides BM layers). A fork's v2 payload is the
-- spec indicator sets + seeded map ONLY: the filter library stays shared
-- profile-wide, so custom filters and curated updates never diverge per fork.
-- Both hooks go through Store(), so the legacy one-shot always ran first.
-------------------------------------------------------------------------------

-- Snapshot of the live v2 fork data for layer harvests.
function _G._ERF_BM2HarvestFork()
    local b = Store()
    if not b then return nil end
    return { specs = LegacyCopy(b.specs), seeded = LegacyCopy(b.seeded) }
end

-- Preset v2 payloads for a fork created from scratch (SpecOverrides' create
-- popup). "default" = a fresh profile: nothing seeded, so SeedSpec lays down
-- the starter sets on first read. "empty" = every key SeedSpec would fill with
-- content (healer keys + the shared non-healer key) pre-seeded EMPTY, so nothing
-- renders anywhere until the user builds it; the additive group buckets start
-- empty either way.
function _G._ERF_BM2PresetFork(kind)
    local out = { specs = {}, seeded = {} }
    -- WoW Forever builds "default" exactly like "empty": nothing seeds there,
    -- and the pre-seeded payload reads blank on the other client as well
    -- (EllesmereUI_Migration.lua).
    if kind ~= "empty" and not (FVBW and FVBW.ClientOK()) then return out end
    local function Empty(key)
        out.specs[key] = { nextId = 1000001, inds = {} }
        out.seeded[key] = true
    end
    for _, spec in ipairs(ns.BM_HEALER_SPECS or {}) do
        if spec.key then Empty(spec.key) end
    end
    Empty("nonhealer")
    return out
end

-- Applies a BM layer's v2 payload into the live store, converting legacy-only
-- layers in place on first touch. layer.bm2 doubles as the conversion marker:
-- layers already carrying v2 data are never re-derived from legacy fields.
function _G._ERF_BM2ApplyLayer(layer)
    local b = Store()
    if not b or not layer then return end
    if not layer.bm2 then
        -- WoW Forever never converts legacy layers: it starts blank there.
        if not (FVBW and FVBW.BlankLayer(layer)) then
            layer.bm2 = ns.BM2_ConvertLegacySet(layer.indicators, layer.displayMode)
        end
    end
    wipe(b.specs)
    for k, v in pairs(layer.bm2.specs or {}) do b.specs[k] = LegacyCopy(v) end
    wipe(b.seeded)
    for k, v in pairs(layer.bm2.seeded or {}) do b.seeded[k] = v end
    -- WoW Forever: the starter seed reads which layer live now holds
    -- (EllesmereUI_Migration.lua).
    if FVBW then FVBW.Painted(layer) end
    ns.BM2_Invalidate()
end

-- Resolution cache generation: any filter/indicator edit bumps it.
local gen = 1
function ns.BM2_Invalidate()
    gen = gen + 1
end

-------------------------------------------------------------------------------
-- Filter registry
-------------------------------------------------------------------------------
local function FindPreset(b, key)
    for i = 1, #b.filters.list do
        if b.filters.list[i].preset == key then return b.filters.list[i] end
    end
end

-- Seeds missing preset filters and merges only NEW curated ids: an id the
-- filter has already seen keeps the user's checkbox state.
local function EnsureFilters()
    local b = Store()
    if not b then return nil end
    for i = 1, #PRESET_FILTERS do
        local def = PRESET_FILTERS[i]
        local f = FindPreset(b, def.key)
        if not f then
            f = { id = b.filters.nextId, name = def.name, preset = def.key,
                spells = {}, custom = {} }
            b.filters.nextId = b.filters.nextId + 1
            b.filters.list[#b.filters.list + 1] = f
        end
        local curated = DEFAULT_FILTER_SPELLS[def.key]
        if curated then
            for id, info in pairs(curated) do
                if f.spells[id] == nil and not f.custom[id] then
                    f.spells[id] = not info.disabled
                end
            end
        end
        -- Prune the other way: a spell REMOVED from curated data must leave
        -- existing profiles too, or its seeded state lingers forever, still
        -- resolving onto frames and undeletable in the Filter Editor (no
        -- f.custom membership = no remove control). f.custom spells and
        -- still-curated states stay, and so does every id the other client's
        -- catalogue curates under this preset: a profile shared with that
        -- client keeps those checkbox states for its next visit there
        -- (OtherClientSpell keeps them inert here). Clearing a key in pairs()
        -- is legal in 5.1.
        local other = OTHER_IDS[def.key]
        for id in pairs(f.spells) do
            if not (curated and curated[id]) and not f.custom[id]
                and not (other and other[id]) then
                f.spells[id] = nil
            end
        end
    end
    -- WoW Forever: the starter seed, decided once per store now that the
    -- preset filters exist ("fvBmSeed" is its frozen mark,
    -- EllesmereUI_Migration.lua). A marked store costs one field read.
    if FVBW and b.fvBmSeed == nil and FVBW.SeedStarter(P(), b) then
        ns.BM2_Invalidate()
    end
    return b
end

-- The filter list every picker and editor shows: the stored list itself, or,
-- on a client missing presets the other one offers, a fresh copy without them.
function ns.BM2_Filters()
    local b = EnsureFilters()
    if not b then return nil end
    local list = b.filters.list
    if next(OTHER_ONLY_PRESETS) == nil then return list end
    local out = {}
    for i = 1, #list do
        if not OtherClientPreset(list[i]) then out[#out + 1] = list[i] end
    end
    return out
end

-- nil for a preset only the other client offers: resolution, pickers and
-- colors treat an assignment to it as a dangling id.
function ns.BM2_GetFilter(id)
    local b = Store()
    if not b then return nil end
    for i = 1, #b.filters.list do
        local f = b.filters.list[i]
        if f.id == id then
            if OtherClientPreset(f) then return nil end
            return f
        end
    end
end

local function HasDefaultFilter(assigned)
    if not assigned then return false end
    for id, on in pairs(assigned) do
        local f = on and ns.BM2_GetFilter(id)
        if f and f.preset then return true end
    end
    return false
end

function ns.BM2_HasDefaultFilter(ind)
    return EllesmereUI.IS_FOREVER and (HasDefaultFilter(ind.filters) or HasDefaultFilter(ind.negFilters))
end

-- True for a stored filter id that belongs to a preset only the other client
-- offers (BM2_GetFilter returns nil for it); false for every other id,
-- dangling ones included. Always false while this client offers every preset.
function ns.BM2_HiddenPresetFilter(id)
    if next(OTHER_ONLY_PRESETS) == nil then return false end
    local b = Store()
    if not b then return false end
    for i = 1, #b.filters.list do
        local f = b.filters.list[i]
        if f.id == id then return OtherClientPreset(f) end
    end
    return false
end

local FilterExact
-- Choose Spell Ranks off (and every client but WoW Forever): the square
-- colors from before spell ranks, unchanged.
local function SquareFilterColorsWithoutRanks(ind)
    local fc = ind.filterColors
    if ind.type ~= "square" then return nil end
    -- WoW Forever: a rank alternate resolves to its family's primary
    -- (BM2_ResolveSpellsOwn), so colors key by that primary. nil elsewhere.
    local ap = ns.BM2_ForeverAltPrimary
    local fids
    if fc and ind.filters then
        for fid in pairs(ind.filters) do
            if fc[fid] then
                fids = fids or {}
                fids[#fids + 1] = fid
            end
        end
    end
    local merged
    if fids then
        table.sort(fids)
        for i = 1, #fids do
            local c = fc[fids[i]]
            local f = ns.BM2_GetFilter(fids[i])
            if f and f.spells then
                for id, on in pairs(f.spells) do
                    if on and not OtherClientSpell(f, id) then
                        local k = (ap and ap[id]) or id
                        merged = merged or {}
                        if merged[k] == nil then merged[k] = c end
                    end
                end
            end
        end
    end
    local sc = ind.spellColors
    if not merged then
        if not (ap and sc) then return nil end
        for id in pairs(sc) do
            if ap[id] then merged = {}; break end
        end
        if not merged then return nil end
    end
    if sc then
        local won
        for id, c in pairs(sc) do
            local k = ap and ap[id]
            if not k then
                merged[id] = c
            elseif sc[k] == nil and not (won and won[k] and won[k] < id) then
                merged[k] = c
                won = won or {}
                won[k] = id
            end
        end
    end
    return merged
end

-- Square per-FILTER colors (ind.filterColors[fid], options swatches): fan the
-- filter's color out to every enabled member so the whole per-spell color
-- machinery downstream (BmSquareColor, BmChainMode slot forcing, style keys)
-- consumes it unchanged. DIRECT per-spell colors overlay last (an explicit
-- pick wins); overlapping colored filters resolve in ascending fid order
-- (deterministic). Returns nil when no filter color exists, so plain
-- indicators keep their raw spellColors reference -- zero behavior change.
-- A single uniform filter color keeps chain GROUP mode (identical entries);
-- only genuinely mixed colors force per-spell slots, same as mixed direct
-- colors always did. Keyed by PRIMARY ids (alternates ride their primary's
-- include map and inherit its slot color); an exact id or a chosen rank keeps
-- its own id. resolvedExact / resolvedTargets: the caller's own
-- BM2_ResolveSpellsOwn answer (hasResolution), so it is not resolved twice.
function ns.BM2_SquareFilterColors(ind, resolvedExact, resolvedTargets, hasResolution)
    if not ns.BM2_RanksEnabled() then return SquareFilterColorsWithoutRanks(ind) end
    local fc = ind.filterColors
    if ind.type ~= "square" then return nil end
    if not (fc and next(fc)) and not (ind.spellColors and next(ind.spellColors)) then return nil end
    -- Unmarked WoW Forever alternates resolve to their family's primary.
    local ap = ns.BM2_ForeverAltPrimary
    local customRanks = ap and not ns.BM2_HasDefaultFilter(ind)
    local choice = customRanks and ind.foreverExtraRank
    local exact, targets = resolvedExact, resolvedTargets
    if not hasResolution and customRanks
        and ((ind.filters and next(ind.filters)) or (ind.negFilters and next(ind.negFilters))) then
        local _
        _, _, exact, _, targets = ns.BM2_ResolveSpellsOwn(ind)
    end
    local fids
    if fc and ind.filters then
        for fid in pairs(ind.filters) do
            if fc[fid] then
                fids = fids or {}
                fids[#fids + 1] = fid
            end
        end
    end
    local merged
    if fids then
        table.sort(fids)
        for i = 1, #fids do
            local c = fc[fids[i]]
            local f = ns.BM2_GetFilter(fids[i])
            if f and f.spells then
                for id, on in pairs(f.spells) do
                    if on and not OtherClientSpell(f, id) then
                        local k
                        if targets then
                            local entry = targets[fids[i]] and targets[fids[i]][id]
                            k = entry and entry.key
                        else
                            -- No custom resolution: no rank choice applies to a filter here.
                            local isExact = FilterExact(f, id)
                            k = (ap and not isExact and ap[id]) or id
                        end
                        if k then
                            merged = merged or {}
                            if merged[k] == nil then merged[k] = c end
                        end
                    end
                end
            end
        end
    end
    local sc = ind.spellColors
    local directTargets
    if ap and sc then
        local selectedRank = choice and choice ~= "all"
        if selectedRank and not targets and not hasResolution then exact = select(3, ns.BM2_ResolveSpellsOwn(ind)) end
        if selectedRank then
            directTargets = {}
            for _, id in ipairs(ind.spells or {}) do
                directTargets[id] = ns.BM2_ForeverRankSpell(id, choice,
                    choice == "highest" and ind.ownOnly == true)
            end
        end
    end
    if not merged then
        -- No filter color: the raw spellColors reference stands, unless a
        -- direct color sits under a rank alternate (WoW Forever).
        if not (ap and sc) then return nil end
        for id in pairs(sc) do
            if (directTargets and directTargets[id] and directTargets[id] ~= id)
                or (ap[id] and not (exact and exact[id])) then merged = {}; break end
        end
        if not merged then return nil end
    end
    if sc then
        local won -- primary -> the alternate whose direct color it holds
        for id, c in pairs(sc) do
            -- An alternate's direct color lands on its primary unless the
            -- primary has a direct color of its own; among alternates the
            -- lowest id wins.
            local target = directTargets and directTargets[id]
            local k = not target and ap and not (exact and exact[id]) and ap[id]
            if target then
                merged[target] = c
            elseif not k then
                merged[id] = c
            elseif sc[k] == nil and not (won and won[k] and won[k] < id) then
                merged[k] = c
                won = won or {}
                won[k] = id
            end
        end
    end
    return merged
end

function ns.BM2_AddFilter(name)
    local b = Store()
    if not b then return nil end
    local f = { id = b.filters.nextId, name = name or "New Filter",
        spells = {}, custom = {} }
    b.filters.nextId = b.filters.nextId + 1
    b.filters.list[#b.filters.list + 1] = f
    ns.BM2_Invalidate()
    return f
end

function ns.BM2_RenameFilter(id, name)
    local f = ns.BM2_GetFilter(id)
    if f and not f.preset and name and name ~= "" then f.name = name end
end

-- Presets cannot be deleted; deleting a custom filter also strips its
-- assignments from every indicator on every spec.
function ns.BM2_DeleteFilter(id)
    local b = Store()
    if not b then return end
    for i = #b.filters.list, 1, -1 do
        local f = b.filters.list[i]
        if f.id == id and not f.preset then
            table.remove(b.filters.list, i)
        end
    end
    for _, spec in pairs(b.specs) do
        for j = 1, #spec.inds do
            local ind = spec.inds[j]
            if ind.filters then ind.filters[id] = nil end
            if ind.negFilters then ind.negFilters[id] = nil end
        end
    end
    ns.BM2_Invalidate()
end

-- Checkbox state: true/false explicit; nil on a CUSTOM spell removes it,
-- its typed mark included.
function ns.BM2_SetSpellState(filterId, spellID, state)
    local f = ns.BM2_GetFilter(filterId)
    if not f then return end
    if state == nil and f.custom[spellID] then
        f.custom[spellID] = nil
        f.spells[spellID] = nil
        local fx = f.exact
        if fx then
            fx[spellID] = nil
            if next(fx) == nil then f.exact = nil end
        end
        if f.foreverRanks then
            f.foreverRanks[spellID] = nil
            if not next(f.foreverRanks) then f.foreverRanks = nil end
        end
    else
        f.spells[spellID] = state and true or false
    end
    ns.BM2_Invalidate()
end

-- A filter's own typed mark on id (f.exact[id], written by BM2_AddCustomSpell):
-- void where the filter's preset curates the id, since a curated spell
-- always keeps its family, and never read on WoW Forever, where a typed rank
-- stands for every rank of its spell (a mark that came with a profile from
-- retail included).
FilterExact = function(f, id)
    if EllesmereUI.IS_FOREVER == true then return false end
    local fx = f.exact
    if not (fx and fx[id]) then return false end
    local curated = f.preset and DEFAULT_FILTER_SPELLS[f.preset]
    return not (curated and curated[id])
end

-- An id kept only for the other client counts as absent: adding it makes it
-- the user's own on both clients. typed (the Filter Editor's Add Spell ID,
-- never its Search Spells pick or a copy from another library): the id tracks
-- that aura alone from now on (f.exact[id]), and typing one the filter
-- already holds as the user's own narrows it the same way; ids saved before
-- carry no mark and keep their family. No mark on WoW Forever, where a typed
-- rank stands for every rank of its spell; there, with Choose Spell Ranks on,
-- a new id on a user filter starts at All Ranks.
function ns.BM2_AddCustomSpell(filterId, spellID, typed)
    local f = ns.BM2_GetFilter(filterId)
    if not (f and spellID and spellID > 0) then return false end
    local mark = typed == true and EllesmereUI.IS_FOREVER ~= true
    if f.spells[spellID] ~= nil and not OtherClientSpell(f, spellID) then
        -- Already present: only a typed id not yet marked, and not one the
        -- filter's preset curates, changes anything.
        local curated = f.preset and DEFAULT_FILTER_SPELLS[f.preset]
        if not mark or (curated and curated[spellID]) or (f.exact and f.exact[spellID]) then
            return false
        end
    else
        f.custom[spellID] = true
        f.spells[spellID] = true
        if ns.BM2_RanksEnabled() and not f.preset then
            f.foreverRanks = f.foreverRanks or {}
            f.foreverRanks[spellID] = "all"
        end
    end

    if mark then
        f.exact = f.exact or {}
        f.exact[spellID] = true
    end
    ns.BM2_Invalidate()
    return true
end

function ns.BM2_SetFilterSpellRank(filterId, spellID, rank)
    local f = ns.BM2_GetFilter(filterId)
    if not (EllesmereUI.IS_FOREVER and f and not f.preset and f.spells[spellID] ~= nil) then return end
    f.foreverRanks = f.foreverRanks or {}
    f.foreverRanks[spellID] = rank
    ns.BM2_Invalidate()
end

-------------------------------------------------------------------------------
-- Spec indicators (seeding + access)
-------------------------------------------------------------------------------
-- WoW Forever: the Buff Manager spec a class acts as. While a spec override's
-- Buff Manager fork is live (outside a conditional's editing session), the
-- player's class acts as the spec that fork serves (published by Spec
-- Overrides, seeded from the saved pointer at the first read); otherwise
-- every class acts as its first spec. token nil = the player's class.
function ns.BM2_ForeverSpecID(token)
    if not EllesmereUI._SO_BmForkSeeded then EllesmereUI._SO_SeedForkSpec(false) end
    local fk = EllesmereUI.SpecOverrides_BmForkSpecID
    if fk and not EllesmereUI._bmSessionGid
       and (token == nil or token == EllesmereUI.SpecClassOf(fk)) then
        return fk
    end
    return EllesmereUI.ForeverClassSpec(token)
end
-- The bucket a class row edits: the healer key of a healer spec, else the
-- spec's own "spec<ID>" bucket (as on retail).
function ns.BM2_ForeverKey(token)
    local sid = ns.BM2_ForeverSpecID(token)
    if not sid then return nil end
    return (ns.BM_SpecKeyForSpecID and ns.BM_SpecKeyForSpecID(sid)) or ("spec" .. sid)
end

-- ACTIVE config key: the healer/Aug spec key on a tracked spec, else the shared
-- "nonhealer" bucket -- every spec outside the editor's healer list shares ONE
-- config (class-agnostic display; filters resolve it at runtime).
-- Resolved WITHOUT borrow (BM_SpecKeyForSpecID, never BM_CurrentSpecKey):
-- BM_CurrentSpecKey routes Ret/Prot -> Holy and Ele/Enh -> Resto, and v2 has no
-- castability strip to narrow a borrowed set, so borrowing here would hand
-- Ret/Prot Holy's FULL healer config and keep them out of the All Non
-- Healers/Aug bucket (maintainer ruling 2026-08-13: non-healer specs edit and
-- render the shared bucket).
function ns.BM2_SpecKey()
    -- WoW Forever: the same formula with the spec the class acts as.
    if EllesmereUI.IS_FOREVER then
        local sid = ns.BM2_ForeverSpecID()
        return (sid and ns.BM_SpecKeyForSpecID and ns.BM_SpecKeyForSpecID(sid)) or "nonhealer"
    end
    local specIdx = C_SpecializationInfo.GetSpecialization()
    local specID = specIdx and C_SpecializationInfo.GetSpecializationInfo(specIdx)
    return (specID and ns.BM_SpecKeyForSpecID and ns.BM_SpecKeyForSpecID(specID)) or "nonhealer"
end

local function PresetIdsByKey(b)
    local map = {}
    for i = 1, #b.filters.list do
        local f = b.filters.list[i]
        if f.preset then map[f.preset] = f.id end
    end
    return map
end

-- Seeds the starter groups: group 1 center, healing corners top-left/right.
local function SeedSpec(b, specKey)
    -- WoW Forever never runs this per-bucket seed: its own All Specs starter
    -- seed is placed once per store from EnsureFilters (EllesmereUI_Migration.lua).
    -- A seeded bucket with its arrays costs plain reads; anything else passes
    -- the gate once.
    if FVBW then
        local bk = b.seeded[specKey] and b.specs[specKey]
        if type(bk) == "table" and bk.inds and bk.nextId then return end
        if FVBW.SeedEmpty(b, specKey) then return end
    end
    if b.seeded[specKey] then return end
    b.seeded[specKey] = true
    local spec = b.specs[specKey]
    -- Id namespace offset: the legacy page's own global id counter is synced
    -- from LEGACY storage only, so v2 ids start far above its reachable range.
    if not spec then spec = { nextId = 1000001, inds = {} }; b.specs[specKey] = spec end

    -- Additive union buckets ("allspecs", the role groups "tanks"/"dps"/
    -- "healers", per-spec "spec<ID>") start EMPTY: nothing renders from them
    -- until the user builds something there, so existing setups are
    -- untouched by their arrival.
    if specKey == "allspecs" or specKey == "tanks" or specKey == "dps"
        or specKey == "healers" or specKey:match("^spec%d") then return end

    -- Resolved only for healer-key seeds (below the group early-return so
    -- group buckets never pay the scan, and so a caller that reached here
    -- through Store() without EnsureFilters cannot bake empty assignments).
    local pf = PresetIdsByKey(b)

    local g1 = {
        id = spec.nextId, enabled = true, type = "icon",
        name = "Defensives & Utility",
        -- Any-caster: externals/raid CDs are cast BY others.
        ownOnly = false,
        filters = {},
        spells = {},
        position = "CENTER", growDirection = "CENTER", size = 18,
    }
    if pf.defensives then g1.filters[pf.defensives] = true end
    if pf.raidcds then g1.filters[pf.raidcds] = true end
    if pf.utility then g1.filters[pf.utility] = true end
    if pf.externals then g1.filters[pf.externals] = true end
    spec.nextId = spec.nextId + 1
    spec.inds[#spec.inds + 1] = g1

    -- Healing-buff corners are healer-only and default own-only (the healer's
    -- OWN HoTs); the shared nonhealer bucket seeds group 1 alone.
    if specKey ~= "nonhealer" then
        local g2 = { id = spec.nextId, enabled = true, type = "icon",
            name = "Core Healing Buffs", ownOnly = true,
            filters = {}, spells = {},
            position = "TOPLEFT", growDirection = "RIGHT", size = 18 }
        if pf.coreheals then
            g2.filters[pf.coreheals] = true
        end
        spec.nextId = spec.nextId + 1
        spec.inds[#spec.inds + 1] = g2

        local g3 = { id = spec.nextId, enabled = true, type = "icon",
            name = "Lesser Healing Buffs", ownOnly = true,
            filters = {}, spells = {},
            position = "TOPRIGHT", growDirection = "LEFT", size = 18 }
        if pf.lesserheals then
            g3.filters[pf.lesserheals] = true
        end
        spec.nextId = spec.nextId + 1
        spec.inds[#spec.inds + 1] = g3
    end
end

-- key = healer spec key or "nonhealer" (editor); nil = player's ACTIVE key.
function ns.BM2_SpecInds(key)
    local b = EnsureFilters()
    if not b then return nil, nil end
    local specKey = key or ns.BM2_SpecKey()
    SeedSpec(b, specKey)
    local spec = b.specs[specKey]
    if spec then
        -- Token normalization: the BM machinery expects UPPERCASE position/
        -- growth tokens (lowercase breaks to defaults); healed on every read.
        for i = 1, #spec.inds do
            local ind = spec.inds[i]
            if ind.position then ind.position = string.upper(ind.position) end
            if ind.growDirection then ind.growDirection = string.upper(ind.growDirection) end
            -- Per-icon size offsets are removed: purge stale data.
            ind.sizeOffsets = nil
            -- Own-only is per-INDICATOR (per-source flags forced per-spell
            -- slot layout, which exploded at filter-union scale): collapse
            -- stale flags by MAJORITY of resolved own states, tie = any-caster.
            if ind.ownFilters or ind.ownExtras then
                local resolved, own = ns.BM2_ResolveSpellsOwn(ind)
                local ownCount = 0
                for j = 1, #resolved do
                    if own[resolved[j]] then ownCount = ownCount + 1 end
                end
                ind.ownOnly = ownCount > (#resolved - ownCount)
                ind.ownFilters = nil
                ind.ownExtras = nil
                ind.ownOnlySpells = nil
            elseif ind.ownOnly == nil then
                ind.ownOnly = false
            end
            -- Seed-name heal: rewrite only the untouched old group-1 name,
            -- never a user's own rename.
            if ind.name == "Defensive & Support CDs" then
                ind.name = "Defensives & Utility"
            end
        end
    end
    return spec and spec.inds or nil, specKey
end

-------------------------------------------------------------------------------
-- Per-spec disables of GROUP-bucket indicators ("allspecs"/"nonhealer"/
-- "tanks"/"dps"/"healers"). Stored on the CONCRETE bucket (a healer spec key,
-- or a non-healer spec's "spec<ID>" bucket) as inhDis["<group>:<id>"] = true.
-- The group indicator itself is untouched: every other spec keeps rendering
-- it, and re-enabling is a pure key delete.
-------------------------------------------------------------------------------
function ns.BM2_InhDisabled(concreteKey, groupKey, id)
    local b = Store()
    local spec = b and concreteKey and b.specs[concreteKey]
    local dis = spec and spec.inhDis
    return (dis and dis[groupKey .. ":" .. id]) and true or false
end

function ns.BM2_SetInhDisabled(concreteKey, groupKey, id, disabled)
    -- EnsureFilters (not bare Store): a healer key seeding here must see the
    -- preset filters or its starter groups would bake empty assignments.
    local b = EnsureFilters()
    if not (b and concreteKey and groupKey and id) then return end
    SeedSpec(b, concreteKey)
    local spec = b.specs[concreteKey]
    -- seeded[k] can outlive specs[k] (layer payloads/imports may prune empty
    -- bucket tables): re-create rather than index nil.
    if not spec then
        spec = { nextId = 1000001, inds = {} }
        b.specs[concreteKey] = spec
    end
    spec.inhDis = spec.inhDis or {}
    spec.inhDis[groupKey .. ":" .. id] = disabled and true or nil
    ns.BM2_Invalidate()
end

-- Deep-copies an indicator into another bucket (the right-click "Add To"
-- menu): full settings clone under a FRESH id from the TARGET bucket's
-- counter; the source is untouched. anchorTo is severed -- it references a
-- sibling id in the SOURCE bucket, which in the target would be an
-- unrelated indicator (or dangle).
function ns.BM2_CopyIndicator(srcInd, targetKey)
    local b = EnsureFilters()
    if not (b and srcInd and targetKey) then return nil end
    SeedSpec(b, targetKey)
    local spec = b.specs[targetKey]
    if not spec then
        spec = { nextId = 1000001, inds = {} }
        b.specs[targetKey] = spec
    end
    local v = LegacyCopy(srcInd)
    v.id = spec.nextId
    spec.nextId = spec.nextId + 1
    v.anchorTo = nil
    spec.inds[#spec.inds + 1] = v
    ns.BM2_Invalidate()
    return v
end

-- Deleting a GROUP indicator sweeps its per-spec disable keys from every
-- concrete bucket (stale keys are inert but would leak forever).
function ns.BM2_SweepInhDis(groupKey, id)
    local b = Store()
    if not b then return end
    local k = groupKey .. ":" .. id
    for _, spec in pairs(b.specs) do
        if spec.inhDis then spec.inhDis[k] = nil end
    end
end

-- key (optional) = the EDITED bucket; defaults to the player's active key.
function ns.BM2_AddIndicator(indType, key)
    local b = Store()
    if not b then return nil end
    local specKey = key or ns.BM2_SpecKey()
    SeedSpec(b, specKey)
    local spec = b.specs[specKey]
    -- Growth must match the position the way the Position dropdown derives it
    -- (TOPLEFT -> RIGHT): CENTER growth centers the run ON the anchor, so a
    -- corner + CENTER hangs half the icons off the frame (preview and live).
    local ind = { id = spec.nextId, enabled = true, type = indType or "icon",
        name = "New Indicator", filters = {}, spells = {},
        ownOnly = false,
        position = "TOPLEFT", growDirection = "RIGHT", size = 18 }
    if EllesmereUI.IS_FOREVER and ind.type == "icon" then ind.showRank = false end
    spec.nextId = spec.nextId + 1
    spec.inds[#spec.inds + 1] = ind
    ns.BM2_Invalidate()
    return ind
end

-------------------------------------------------------------------------------
-- Resolution: indicator -> effective spell array
-------------------------------------------------------------------------------
-- Whether a source that keeps the curated family brings id into the
-- indicator: a direct spell with no typed mark, or an assigned filter that
-- holds it switched on without one. Asked only for the few ids a source typed.
local function FamilySource(ind, id, rankIncludes)
    local ap = ns.BM2_ForeverAltPrimary
    if rankIncludes and rankIncludes[id] then return false end
    local sp = ind.spells
    if sp then
        local ex = ns.BM2_DirectExact(ind)
        local choice = ap and not ns.BM2_HasDefaultFilter(ind) and ind.foreverExtraRank
        for i = 1, #sp do
            local sid = sp[i]
            if (choice == "all" or (not choice and not (ex and ex[sid])))
                and ((ap and ap[sid]) or sid) == id then return true end
        end
    end
    if ind.filters then
        for fid in pairs(ind.filters) do
            local f = ns.BM2_GetFilter(fid)
            if f then
                if not ap then
                    if f.spells[id] and not FilterExact(f, id) and not OtherClientSpell(f, id) then
                        return true
                    end
                else
                    for sid, on in pairs(f.spells) do
                        if on and not FilterExact(f, sid) and not OtherClientSpell(f, sid)
                            and (ap[sid] or sid) == id then return true end
                    end
                end
            end
        end
    end
    return false
end

-- Filter edits invalidate this independently of mutable indicator spell lists.
local filterRankStates
local function FilterRankState(f)
    if not f.foreverRanks then return false end
    filterRankStates = filterRankStates or setmetatable({}, { __mode = "k" })
    local state = filterRankStates[f]
    if not state or state.gen ~= gen then
        state = { gen = gen }
        for id, rank in pairs(f.foreverRanks) do
            if f.spells[id] and rank ~= "all" then state.specific = true; break end
        end
        filterRankStates[f] = state
    end
    return state.specific
end

local function NeedsCustomRankResolution(ind)
    if ind.foreverExtraRank and ind.foreverExtraRank ~= "all" then return true end
    for pass = 1, 2 do
        local lane
        if pass == 1 then lane = ind.filters else lane = ind.negFilters end
        if lane then
            for fid in pairs(lane) do
                local f = ns.BM2_GetFilter(fid)
                if f and FilterRankState(f) then return true end
            end
        end
    end
    return false
end

-- Choose Spell Ranks with a rank choice on the indicator's Extra Spells or on
-- an assigned or hidden filter (NeedsCustomRankResolution): every source
-- becomes an entry keyed by the id its chosen ranks resolve to, holding the
-- ids those ranks match; a hidden filter's ids leave every entry no direct
-- spell holds. An entry a source keeps whole (All Ranks) stays a family;
-- the others come back exact, with their ids in rankIncludes. Returns as
-- BM2_ResolveSpellsOwn, plus targets (fid -> spell id -> its entry).
local function ResolveCustomFilterRanks(ind)
    local entries, direct, hidden, targets = {}, {}, {}, {}
    local choice = ind.foreverExtraRank
    local knownOnly = choice == "highest" and ind.ownOnly == true
    if knownOnly and not knownRankWatch then knownRanks, knownNames, knownQuery = nil, nil, nil end

    local function Source(id, rank, known)
        if type(rank) == "string" and rank ~= "all" and rank ~= "highest" then
            local key, includes = nil, {}
            for value in rank:gmatch("%d+") do
                local wanted = tonumber(value)
                local selected, aliases = ns.BM2_ForeverRankSpell(id, wanted, false)
                if selected and SpellRank(selected) == wanted then
                    key = key or selected
                    for sid in pairs(aliases) do includes[sid] = true end
                end
            end
            return key, includes, false
        end
        if rank and rank ~= "all" then
            local selected, includes = ns.BM2_ForeverRankSpell(id, rank, known)
            if selected then return selected, includes, false end
            if known then return nil end
        end
        local key = ns.BM2_ForeverPrimary(id)
        local includes = { [key] = true }
        local alts = PRESET_ALTS[key]
        if alts then for i = 1, #alts do includes[alts[i]] = true end end
        if ns.BM_PrimaryByAlt then
            for alt, primary in pairs(ns.BM_PrimaryByAlt) do
                if primary == key then includes[alt] = true end
            end
        end
        return key, includes, true
    end
    local function Add(id, rank, known, own, fid)
        local key, includes, wide = Source(id, rank, known)
        if not key then return end
        local entry = entries[key]
        if not entry then
            entry = { key = key, includes = {}, own = own and true or false }
            entries[key] = entry
        elseif not own then
            entry.own = false
        end
        entry.wide = entry.wide or wide
        for sid in pairs(includes) do
            entry.includes[sid] = true
            if not fid then direct[sid] = true end
        end
        if fid then
            targets[fid] = targets[fid] or {}
            targets[fid][id] = entry
        end
    end
    for _, id in ipairs(ind.spells or {}) do
        Add(id, choice, knownOnly, ind.ownExtras and ind.ownExtras[id])
    end
    for fid in pairs(ind.filters or {}) do
        local f = ns.BM2_GetFilter(fid)
        if f then
            for id, on in pairs(f.spells) do
                if on and not OtherClientSpell(f, id) then
                    Add(id, f.foreverRanks and f.foreverRanks[id], false,
                        ind.ownFilters and ind.ownFilters[fid], fid)
                end
            end
        end
    end
    for fid in pairs(ind.negFilters or {}) do
        local f = ns.BM2_GetFilter(fid)
        if f then
            for id, on in pairs(f.spells) do
                if on and not OtherClientSpell(f, id) then
                    local _, includes = Source(id, f.foreverRanks and f.foreverRanks[id], false)
                    for sid in pairs(includes) do hidden[sid] = true end
                end
            end
        end
    end
    local set, exact, rankIncludes, final = {}, {}, {}, {}
    for _, entry in pairs(entries) do
        local narrowed
        for id in pairs(entry.includes) do
            if hidden[id] and not direct[id] then
                entry.includes[id] = nil
                narrowed = true
            end
        end
        local key = entry.includes[entry.key] and entry.key or nil
        if not key then
            for id in pairs(entry.includes) do
                if not key or id < key then key = id end
            end
        end
        entry.key = key
        if key then
            if set[key] == nil then set[key] = entry.own
            elseif not entry.own then set[key] = false end
            local result = final[key]
            if not result then result = { includes = {} }; final[key] = result end
            result.wide = result.wide or (entry.wide and not narrowed)
            for id in pairs(entry.includes) do result.includes[id] = true end
        end
    end
    for key, entry in pairs(final) do
        if not entry.wide then exact[key], rankIncludes[key] = true, entry.includes end
    end
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out, set, next(exact) and exact or nil, next(rankIncludes) and rankIncludes or nil, targets
end

-- Choose Spell Ranks off (and every client but WoW Forever): the resolution
-- from before spell ranks, unchanged.
local function ResolveSpellsWithoutRanks(ind)
    local set = {} -- id -> own-only boolean
    -- WoW Forever: a rank alternate counts as its family's primary (nil on
    -- every other client). Per-extra own flags stay keyed by the stored id.
    local ap = ns.BM2_ForeverAltPrimary
    -- Typed marks are never read on WoW Forever, where a typed rank stands
    -- for every rank of its spell. typed = the ids some source marks, made
    -- only when one does.
    local typed
    if not ap and ind.exactSpells then
        typed = {}
        for id in pairs(ind.exactSpells) do typed[id] = true end
    end
    local function Add(id, own)
        local cur = set[id]
        if cur == nil then
            set[id] = own and true or false
        elseif cur and not own then
            set[id] = false
        end
    end
    if ind.spells then
        local oe = ind.ownExtras
        for i = 1, #ind.spells do
            local id = ind.spells[i]
            Add((ap and ap[id]) or id, oe and oe[id])
        end
    end
    if ind.filters then
        local of = ind.ownFilters
        for fid in pairs(ind.filters) do
            local f = ns.BM2_GetFilter(fid)
            if f then
                local fOwn = of and of[fid]
                local fx = (not ap) and f.exact or nil
                for id, on in pairs(f.spells) do
                    if on and not OtherClientSpell(f, id) then
                        Add((ap and ap[id]) or id, fOwn)
                        if fx and fx[id] then
                            typed = typed or {}
                            typed[id] = true
                        end
                    end
                end
            end
        end
    end
    -- Hide lane (ind.negFilters): hidden filters' enabled spells drop out of the
    -- union. Direct spell picks (ind.spells) win over the hide lane -- an explicit
    -- pick is the stronger statement. Excluded primaries never reach the engine
    -- include maps, so their alternates fall away with them.
    if ind.negFilters then
        local direct
        if ind.spells then
            direct = {}
            for i = 1, #ind.spells do
                local id = ind.spells[i]
                direct[(ap and ap[id]) or id] = true
            end
        end
        for fid in pairs(ind.negFilters) do
            local f = ns.BM2_GetFilter(fid)
            if f then
                for id, on in pairs(f.spells) do
                    local k = (ap and ap[id]) or id
                    if on and not (direct and direct[k])
                        and not OtherClientSpell(f, id) then set[k] = nil end
                end
            end
        end
    end
    -- Alternates are deliberately NOT in the resolved list: one entry per buff
    -- FAMILY, else the preview/slot layer renders the same buff once per
    -- talent/rank id. Alt ids ride the engine include maps instead
    -- (BmIncludeMap consults BM2_PresetAlts) so they still match their slot.
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    local exact
    if typed then
        for id in pairs(typed) do
            if set[id] ~= nil and not FamilySource(ind, id) then
                exact = exact or {}
                exact[id] = true
            end
        end
    end
    return out, set, exact
end

-- Union of direct spells + enabled spells of assigned filters, plus per-spell
-- OWNERSHIP: each source (filter or direct extra) has its own flag (ind.ownFilters[fid]
-- / ind.ownExtras[sid]); a spell from several sources is own-only ONLY if all say so
-- (show-all wins, the less restrictive intent). Alternates inherit their primary's
-- state. Returns (sortedList, ownMap, exactMap, rankIncludes), stable-sorted for
-- deterministic signatures. exactMap (nil when empty) holds the ids every source
-- typed (a direct one through BM2_SetSpellExact, a filter's through
-- BM2_AddCustomSpell): those match their own aura alone. One source that keeps
-- the family (a pick from Presets, a filter's curated or saved spell) and the
-- family counts. With Choose Spell Ranks on (WoW Forever), a chosen rank is
-- exact too and rankIncludes (nil when empty) maps it to the ids it matches;
-- off, the resolution is ResolveSpellsWithoutRanks.
-- Rebuilt every call (cheap: once per class per reload) because the LEGACY editor
-- mutates ind.spells without bumping the edit generation, so a generation-keyed cache
-- would serve stale unions after a spell edit.
function ns.BM2_ResolveSpellsOwn(ind)
    if not ns.BM2_RanksEnabled() then return ResolveSpellsWithoutRanks(ind) end
    local customRanks = EllesmereUI.IS_FOREVER and not ns.BM2_HasDefaultFilter(ind)
    if customRanks and ((ind.filters and next(ind.filters)) or (ind.negFilters and next(ind.negFilters)))
        and NeedsCustomRankResolution(ind) then
        return ResolveCustomFilterRanks(ind)
    end
    local set = {} -- id -> own-only boolean
    -- Unmarked WoW Forever alternates count as their family's primary.
    local ap = ns.BM2_ForeverAltPrimary
    local choice = ap and customRanks and ind.foreverExtraRank
    local knownOnly = choice == "highest" and ind.ownOnly == true
    if knownOnly and not knownRankWatch then knownRanks, knownNames, knownQuery = nil, nil, nil end
    local typed
    local rankIncludes
    local directExact = ns.BM2_DirectExact(ind)
    if directExact and not choice then
        typed = {}
        for id in pairs(directExact) do typed[id] = true end
    end
    local function Add(id, own)
        local cur = set[id]
        if cur == nil then
            set[id] = own and true or false
        elseif cur and not own then
            set[id] = false
        end
    end
    if ind.spells then
        local oe = ind.ownExtras
        for i = 1, #ind.spells do
            local id = ind.spells[i]
            local isExact = directExact and directExact[id]
            local selected, includes
            if choice and choice ~= "all" then
                selected, includes = ns.BM2_ForeverRankSpell(id, choice, knownOnly)
            end
            if selected then
                Add(selected, oe and oe[id])
                typed = typed or {}
                typed[selected] = true
                rankIncludes = rankIncludes or {}
                rankIncludes[selected] = includes
            elseif not knownOnly then
                if choice == "all" then isExact = false end
                Add((ap and not isExact and ap[id]) or id, oe and oe[id])
                if isExact and choice then
                    typed = typed or {}
                    typed[id] = true
                end
            end
        end
    end
    -- An assigned filter with a rank choice set resolves in
    -- ResolveCustomFilterRanks, so the filters here keep their families.
    if ind.filters then
        local of = ind.ownFilters
        for fid in pairs(ind.filters) do
            local f = ns.BM2_GetFilter(fid)
            if f then
                local fOwn = of and of[fid]
                for id, on in pairs(f.spells) do
                    if on and not OtherClientSpell(f, id) then
                        local isExact = FilterExact(f, id)
                        Add((ap and not isExact and ap[id]) or id, fOwn)
                        if isExact then
                            typed = typed or {}
                            typed[id] = true
                        end
                    end
                end
            end
        end
    end
    -- Hide lane (ind.negFilters): hidden filters' enabled spells drop out of the
    -- union. Direct spell picks (ind.spells) win over the hide lane -- an explicit
    -- pick is the stronger statement. Excluded primaries never reach the engine
    -- include maps, so their alternates fall away with them.
    -- A hide lane with a rank choice set resolves in ResolveCustomFilterRanks.
    if ind.negFilters and next(ind.negFilters) then
        local direct
        if ind.spells then
            direct = {}
            for i = 1, #ind.spells do
                local id = ind.spells[i]
                local isExact = choice ~= "all" and directExact and directExact[id]
                direct[(ap and not isExact and ap[id]) or id] = true
            end
        end
        for fid in pairs(ind.negFilters) do
            local f = ns.BM2_GetFilter(fid)
            if f then
                for id, on in pairs(f.spells) do
                    local isExact = FilterExact(f, id)
                    local k = (ap and not isExact and ap[id]) or id
                    if on and not (direct and direct[k])
                        and not OtherClientSpell(f, id) then set[k] = nil end
                end
            end
        end
    end
    -- Family alternates ride the engine include maps; exact ids retain their
    -- own entry and match only that aura.
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    local exact
    if typed then
        for id in pairs(typed) do
            if set[id] ~= nil and not FamilySource(ind, id, rankIncludes) then
                exact = exact or {}
                exact[id] = true
            end
        end
    end
    return out, set, exact, rankIncludes
end

function ns.BM2_ResolveSpells(ind)
    local out = ns.BM2_ResolveSpellsOwn(ind)
    return out
end

-- A spell ID typed through Custom Spell ID tracks that aura alone
-- (ind.exactSpells[id]); a pick from the Presets list, like a filter, keeps the
-- other ids of its curated family. Not written on WoW Forever, where a typed
-- rank stands for every rank of its spell; a mark that came with a profile
-- from retail still leaves with its entry there.
function ns.BM2_SetSpellExact(ind, id, exact)
    if exact then
        if EllesmereUI.IS_FOREVER == true then return end
        ind.exactSpells = ind.exactSpells or {}
        ind.exactSpells[id] = true
    elseif ind.exactSpells then
        ind.exactSpells[id] = nil
        if next(ind.exactSpells) == nil then ind.exactSpells = nil end
    end
end

-- The Custom Spell ID top action of an Extra Spells menu (the indicator
-- editor's and the New Indicator popup's): onID(id) takes each number
-- confirmed in its popup.
function ns.BM2_SpellIdAction(onID)
    return { isTopAction = true, label = "Custom Spell ID", onClick = function()
        EllesmereUI:ShowInputPopup({
            title = EllesmereUI.L("Add Spell ID"),
            message = ns.BM2_RanksEnabled()
                and EllesmereUI.L("Enter a spell ID. Extra Spells Rank controls which ranks are tracked.")
                or EllesmereUI.L("Enter the spell ID to track on this indicator."),
            placeholder = EllesmereUI.L("Spell ID"),
            confirmText = EllesmereUI.L("Add"),
            cancelText = EllesmereUI.L("Cancel"),
            onConfirm = function(text)
                local id = tonumber(text or "")
                if id and id > 0 then onID(id) end
            end,
        })
    end }
end

-- Preferred DISPLAY spell (sidebar tile icon etc.): a resolved spell the
-- player knows (IsSpellKnown, spec-accurate), else one curated for the
-- target class, else an "ALL" entry, else the first resolved spell.
-- classOverride = the EDITED bucket's class (dropdown selection), so tiles
-- face the spec being edited; nil = the player's class. The known-spell
-- pass only applies when the target class IS the player's -- IsSpellKnown
-- can't speak for other classes.
function ns.BM2_PreferredSpell(ind, classOverride)
    local resolved = ns.BM2_ResolveSpells(ind)
    if #resolved == 0 then return nil end
    if ns.BM2_RanksEnabled() and ind.spells and #ind.spells > 0 then
        local direct = ns.BM2_ResolveSpells({
            spells = ind.spells, foreverExtraRank = not ns.BM2_HasDefaultFilter(ind) and ind.foreverExtraRank,
            ownOnly = ind.ownOnly,
        })
        local present = {}
        for i = 1, #resolved do present[resolved[i]] = true end
        for i = 1, #direct do
            if present[direct[i]] then return direct[i] end
        end
    end
    local _, playerClass = UnitClass("player")
    local classFile = classOverride or playerClass
    local useKnown = classFile == playerClass
    local classPick, allPick
    for i = 1, #resolved do
        local id = resolved[i]
        if useKnown then
            -- One PRIMARY per family: the player may know only an alternate.
            if C_SpellBook.IsSpellKnown(id) then return id end
            local alts = PRESET_ALTS[id]
            if alts then
                for j = 1, #alts do
                    if C_SpellBook.IsSpellKnown(alts[j]) then return id end
                end
            end
        end
        local c = SPELL_CLASS[id]
        if not classPick and c == classFile then classPick = id end
        if not allPick and c == "ALL" then allPick = id end
    end
    return classPick or allPick or resolved[1]
end

-- Adapter for the containers runtime: legacy-shaped indicator list with
-- resolved spell arrays, recomputed per call (the legacy editor mutates
-- indicator tables directly, so an edit-generation cache is unsound).
-- Indicators resolving to EMPTY are skipped (empty include map = unverified
-- semantics). The views are STABLE, one per bucket + indicator id (its
-- position in the bucket's list when id-less), and refreshed IN PLACE: the
-- container machinery captures them in its per-button meta at build time and
-- re-reads them on every geometry fingerprint/anchor pass, so a fresh table
-- per call freezes position/growth edits until reload. Not keyed by the store
-- table: an override layer swap replaces every store indicator with a copy
-- (_ERF_BM2ApplyLayer) without changing the container signature. Bounded by
-- the indicators ever rendered this session. [bucket][id] -> view: the
-- per-button container builds call this too, so the key is the id itself (a
-- string only for id-less legacy rows).
local bm2ViewCache = {}

-- Show In as rendered: an Anchor To member continues its root's run, so the
-- terminal root's value decides (the member's own is not offered while it is
-- anchored). list = the indicator's own bucket (Anchor To links stay inside
-- it). nil = raid and party.
function ns.BM2_EffectiveShowIn(ind, list)
    local src = ind
    if list and src.anchorTo ~= nil then
        for _ = 1, #list do
            local tid = src.anchorTo
            if tid == nil then break end
            local nxt
            for j = 1, #list do
                if list[j].id == tid then nxt = list[j]; break end
            end
            if not nxt or nxt == ind then break end
            src = nxt
        end
    end
    return src.showIn
end

-- Evaluate whether an indicator's effective showIn renders for frameKind
-- ("party" | "raid") at raidSize (nil = editor preview, where any raid-eligible
-- indicator renders on the Raid side).
function ns.BM2_ShowInMatches(showIn, frameKind, raidSize)
    if not showIn or not frameKind then return true end
    if showIn == "party" then return frameKind == "party" end
    if showIn == "raid" then return frameKind == "raid" end
    if showIn == "raid_small" then
        return frameKind == "raid" and (raidSize == nil or raidSize <= 20)
    end
    if showIn == "raid_large" then
        return frameKind == "raid" and (raidSize == nil or raidSize > 20)
    end
    if showIn == "party_raid_small" then
        return frameKind == "party"
            or (frameKind == "raid" and (raidSize == nil or raidSize <= 20))
    end
    return true
end

local raidSizeShowInGen, raidSizeShowInStore, raidSizeShowInVal
function ns.BM2_HasRaidSizeShowIn()
    local b = Store()
    if not b or not b.specs then return false end
    if raidSizeShowInGen == gen and raidSizeShowInStore == b then
        return raidSizeShowInVal
    end
    local found = false
    for _, spec in pairs(b.specs) do
        local inds = spec and spec.inds
        if inds then
            for i = 1, #inds do
                local si = inds[i].showIn
                if si == "raid_small" or si == "raid_large" or si == "party_raid_small" then
                    found = true
                    break
                end
            end
        end
        if found then break end
    end
    raidSizeShowInGen, raidSizeShowInStore, raidSizeShowInVal = gen, b, found
    return found
end

-- frameKind ("raid" | "party", nil = every indicator): the frames asking.
-- raidSize (optional number): effective raid member count for <=20 / >20 filtering.
function ns.BM2_SpecIndicators(frameKind, raidSize)
    local ranksEnabled = ns.BM2_RanksEnabled()
    local inds, specKey = ns.BM2_SpecInds()
    -- Additive union buckets: "allspecs" renders for EVERY spec, the role
    -- group ("tanks"/"dps"/"healers") for specs of that role, and a spec
    -- outside the healer/Aug list also renders its own "spec<ID>" bucket on
    -- top of its active one (for those specs the active bucket IS "nonhealer"
    -- -- BM2_SpecKey resolves borrow-free, so Ret/Prot/Ele/Enh land here like
    -- every other non-healer). All are empty until the user fills them.
    local ownInds, allInds, roleInds
    local specIdx = not EllesmereUI.IS_FOREVER and C_SpecializationInfo.GetSpecialization()
    local specID = specIdx and C_SpecializationInfo.GetSpecializationInfo(specIdx)
    -- WoW Forever: the spec the class acts as (no role group there).
    if EllesmereUI.IS_FOREVER then specID = ns.BM2_ForeverSpecID() end
    local tracked = specID and ns.BM_SpecKeyForSpecID and ns.BM_SpecKeyForSpecID(specID) or nil
    -- WoW Forever: no role groups there, All Non Healers/Aug included -- an
    -- untracked class renders its own bucket and All Specs only.
    if EllesmereUI.IS_FOREVER and not tracked then inds = nil end
    if specID and not tracked then
        ownInds = ns.BM2_SpecInds("spec" .. specID)
    end
    allInds = ns.BM2_SpecInds("allspecs")
    local roleKey = specID and ns.BM_RoleBucketForSpecID and ns.BM_RoleBucketForSpecID(specID) or nil
    if roleKey then roleInds = ns.BM2_SpecInds(roleKey) end
    if not inds and not ownInds and not allInds and not roleInds then
        WatchKnownRanks(false)
        return nil, specKey, "custom"
    end
    -- Per-spec disables of group indicators live on the CONCRETE bucket:
    -- the healer spec key itself, or the non-healer spec's "spec<ID>".
    local concreteKey = tracked and specKey or (specID and ("spec" .. specID)) or nil
    local bStore = concreteKey and Store() or nil
    local cSpec = bStore and bStore.specs[concreteKey]
    local inhDis = cSpec and cSpec.inhDis or nil
    local out = {}
    local watchKnown = false
    -- idOffset disambiguates slot/chain/style keys across unioned buckets
    -- (every bucket allocates ids from the same 1000001 base) and shifts
    -- anchorTo identically so Anchor To links stay bucket-internal.
    -- groupKey marks a GROUP bucket's contribution: the active spec's
    -- per-spec disable set drops those indicators here (render side); the
    -- indicator itself is untouched for every other spec.
    local function Append(list, idOffset, groupKey, bucket)
        if not list then return end
        local views  -- this bucket's stable views, fetched on first use
        for i = 1, #list do
            local ind = list[i]
            local drop = groupKey and inhDis and inhDis[groupKey .. ":" .. ind.id]
            if ranksEnabled and not drop and ind.enabled and ind.type ~= "framealpha" and ind.ownOnly == true
                and ind.foreverExtraRank == "highest"
                and not ns.BM2_HasDefaultFilter(ind)
                and ind.spells and #ind.spells > 0 then
                watchKnown = true
            end
            if not drop and frameKind then
                local showIn = ns.BM2_EffectiveShowIn(ind, list)
                if not ns.BM2_ShowInMatches(showIn, frameKind, raidSize) then
                    drop = true
                end
            end
            local resolved, exact, rankIncludes, rankTargets
            if not drop then
                local _
                resolved, _, exact, rankIncludes, rankTargets = ns.BM2_ResolveSpellsOwn(ind)
            end
            if resolved and #resolved > 0 then
                if not views then
                    views = bm2ViewCache[bucket or "?"]
                    if not views then views = {}; bm2ViewCache[bucket or "?"] = views end
                end
                local viewKey = ind.id or ("x" .. i)
                local v = views[viewKey]
                if not v then v = {}; views[viewKey] = v end
                for k in pairs(v) do v[k] = nil end
                for k, val in pairs(ind) do v[k] = val end
                if not ranksEnabled then v.showRank = nil end
                v.spells = resolved
                -- Exact ids, which match their own aura alone (nil = every id
                -- keeps its curated family; BmIncludeMap reads it).
                v.exactSpells = exact
                v.rankIncludes = rankIncludes
                -- Per-filter square colors fan out into the view's spellColors
                -- (fresh merged table; readers reach it through the stable
                -- view, so the identity-stability contract holds).
                v.spellColors = ns.BM2_SquareFilterColors(ind, exact, rankTargets, true) or ind.spellColors
                -- Always explicit: the legacy nil-default (own-only TRUE)
                -- can't leak.
                v.ownOnly = ind.ownOnly == true
                v.ownOnlySpells = nil
                if idOffset then
                    if type(v.id) == "number" then v.id = v.id + idOffset end
                    if type(v.anchorTo) == "number" then v.anchorTo = v.anchorTo + idOffset end
                end
                out[#out + 1] = v
            end
        end
    end
    -- For non-healer specs the active bucket IS the All Non Healers/Aug
    -- group, so its rows honor the per-spec disable set too.
    Append(inds, nil, (not tracked) and "nonhealer" or nil, specKey)
    Append(ownInds, 1000000, nil, specID and ("spec" .. specID))
    Append(allInds, 2000000, "allspecs", "allspecs")
    Append(roleInds, 3000000, roleKey, roleKey)
    WatchKnownRanks(watchKnown)
    return out, specKey, "custom"
end

-------------------------------------------------------------------------------
-- Cross-module filter bridge (parent-published): the ONE-TIME filter copies
-- between this library and Player Aura Bars ride it (both Filter Editors'
-- copy buttons). Absence of the table = this module is off, and the
-- other side's button hides, so consumers must read it lazily at call time.
-- Mutators already Invalidate internally; Refresh repaints raid frames after
-- a copy lands new spell content here.
-------------------------------------------------------------------------------
EllesmereUI._BM2FilterBridge = {
    Filters        = function() return ns.BM2_Filters() end,
    GetFilter      = function(id) return ns.BM2_GetFilter(id) end,
    AddFilter      = function(name) return ns.BM2_AddFilter(name) end,
    SetSpellState  = function(id, spellID, state) return ns.BM2_SetSpellState(id, spellID, state) end,
    AddCustomSpell = function(id, spellID) return ns.BM2_AddCustomSpell(id, spellID) end,
    -- True for an id typed into filter f: it tracks that aura alone here,
    -- so a copy does not fan it out to its alternates.
    SpellExact     = function(f, id) return EllesmereUI.IS_FOREVER ~= true and FilterExact(f, id) end,
    PresetAlts     = function() return ns.BM2_PresetAlts end,
    CuratedSpells  = function(presetKey) return presetKey and DEFAULT_FILTER_SPELLS[presetKey] or nil end,
    -- True for an id a preset filter keeps only for the other client.
    OtherClientSpell = OtherClientSpell,
    Refresh        = function()
        if ns.BM2_Invalidate then ns.BM2_Invalidate() end
        if ns.ReloadFrames then ns.ReloadFrames() end
    end,
}


