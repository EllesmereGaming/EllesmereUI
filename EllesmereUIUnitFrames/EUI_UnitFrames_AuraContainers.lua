if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_UnitFrames_AuraContainers.lua
-- 12.1 aura displays for unit frames: AuraKit containers replace the oUF aura
-- element for migrated units. This file is a pure VIEW over the existing
-- per-unit settings keys -- zero migration, every current option keeps working.
--
-- Classification model: the old element fetched with a broad base filter and
-- union-OR'd the class toggles per aura. Containers cannot OR filters, so each
-- class is its own group, made mutually exclusive with '!' negation, declared
-- once up-front (groups are add-only) and enabled by flipping maxFrameCount.
-- Known behavior deltas vs the old element (documented for patch notes):
--   * icon caps apply per enabled class, not as one total across the union
--   * sorting applies within each class group, not across all shown icons
--   * on assistable units the spellID excludes (always-hidden, Hide
--     Exhaustion) work only for never-secret spells (the engine's identity
--     gate exempts them; Exhaustion/Sated are); enemy units filter exactly as
--     before

local _, ns = ...

local AK -- EllesmereUI.AuraKit, resolved at first use (parent loads first)
-- Born in this module's main chunk, so the aura containers it builds bill this
-- module (AuraKit's shared build scheduler).
local AKWorker = EllesmereUI.AuraKit.NewBuildWorker()

local AURA_ZOOM = 0.07
local FALLBACK_FONT = "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"

-- The Bloodlust lockouts: hidden while the unit's Hide Exhaustion (its Debuff
-- Filter, s.debuffHideExhaustion, nil = on) is on. Player Aura Bars' own Hide
-- Exhaustion reads the same set.
local SATED_DEBUFFS = {
    [57723] = true, [57724] = true, [80354] = true, [95809] = true,
    [160455] = true, [264689] = true, [390435] = true,
}
ns.UF_SatedDebuffs = SATED_DEBUFFS
local ALWAYS_HIDE_DEBUFFS = {
    [1254550] = true, -- Arcane Empowerment
    [308312]  = true, -- Time Trial Practice
}

-- Filter classes (verified 12.1 vocabulary = AuraUtil.AuraFilters; IMPORTANT
-- does not exist as a token). Token classes become groups made mutually
-- exclusive by negating the ENABLED classes before them in priority order --
-- negating disabled classes would eat auras that belong to an enabled class
-- (union semantics, not chain semantics). Candidate classes are engine
-- selectors that cannot be token-negated; they sit after the token chain and
-- partition by carrying complements between links (booleans, dispel-type
-- excludes, or a shrunk include map), so an aura matching several shown
-- classes renders once, in the highest class of one linear owner order -- see
-- BuildChain. Groups are additive and the container is never swapped: the
-- config pass re-sets each active group's filter string and candidates from
-- the current chain (ApplyGroupConfig).
local TOKEN_CLASSES = {
    { key = "raid",        token = "RAID",                    skey = "Raid" },
    { key = "raidcombat",  token = "RAID_IN_COMBAT",          skey = "RaidInCombat" },
    { key = "dispellable", token = "RAID_PLAYER_DISPELLABLE", skey = "Dispellable" },
    { key = "cc",          token = "CROWD_CONTROL",           skey = "CrowdControl" },
    { key = "bigdef",      token = "BIG_DEFENSIVE",           skey = "BigDefensive" },
    { key = "extdef",      token = "EXTERNAL_DEFENSIVE",      skey = "ExternalDefensive" },
    { key = "cancel",      token = "CANCELABLE",              skey = "Cancelable", buffOnly = true },
    -- Less common (debuffs): your own casts. LAST so every existing chain
    -- shape is byte-identical while it is unselected.
    { key = "castbyme",    token = "PLAYER",                  skey = "CastByMe",   debuffOnly = true },
}
local CANDIDATE_CLASSES = {
    -- Player-frame only: debuffs not caused by ANY player or player pet (engine
    -- boolean, evaluated secret-safe engine-side). The legacy !PLAYER token this
    -- replaced only excluded YOUR casts; the boolean also drops other players' noise
    -- (Sated, Forbearance, gateway debuffs). Sits FIRST so the classes below take the
    -- complementary boolean and own the player-caused leftovers (mirrors the old
    -- PLAYER-token handoff; see BuildChain).
    { key = "nonplayer", cand = { isFromPlayerOrPlayerPet = false }, skey = "NonPlayer",
      debuffOnly = true, playerUnitOnly = true },
    -- The complement of nonplayer on the SAME engine field; the options setters
    -- keep the two mutually exclusive across both lanes (BuildChain carries the
    -- complementary FALSE forward once this one is in the chain).
    { key = "anyplayer", cand = { isFromPlayerOrPlayerPet = true }, skey = "AnyPlayer",
      debuffOnly = true, playerUnitOnly = true },
    { key = "bossaura", cand = { isBossAura = true },     skey = "BossAura",     debuffOnly = true },
    { key = "roleaura", cand = { isRoleAura = true },     skey = "RoleAura",     debuffOnly = true },
    -- Debuffs the player's own class can apply (engine boolean).
    { key = "canapply", cand = { canApplyAura = true },   skey = "CanApply",     debuffOnly = true },
    -- Per-type dispels: BEFORE dispeltyped so a shown type forwards its exclude
    -- onto the typed record (which then shows the remaining types).
    { key = "magic",   cand = { includeDispelTypes = { Magic = true } },   skey = "DispelMagic",   debuffOnly = true },
    { key = "curse",   cand = { includeDispelTypes = { Curse = true } },   skey = "DispelCurse",   debuffOnly = true },
    { key = "poison",  cand = { includeDispelTypes = { Poison = true } },  skey = "DispelPoison",  debuffOnly = true },
    { key = "disease", cand = { includeDispelTypes = { Disease = true } }, skey = "DispelDisease", debuffOnly = true },
    { key = "bleed",   cand = { includeDispelTypes = { Bleed = true } },   skey = "DispelBleed",   debuffOnly = true },
    -- Important: two Blizzard importance concepts, combined per unit in BuildChain. The
    -- class default (isPriorityAura) is the raid-frame priority curation -- the concept
    -- for debuffs on FRIENDLY units (the player frame and Player Aura Bars use it
    -- alone; Raid Frames' DebuffManager uses the same flag). Non-player frames
    -- (target/focus/boss -- dynamically friendly OR hostile) render BOTH: this group
    -- plus a second one for nameplateShowPersonal (the flag default nameplates display
    -- by, covering enemies), partitioned so a doubly-flagged aura renders once
    -- (PRIORITY_NONPLAYER_CAND). The IMPORTANT filter TOKEN is NOT usable for any of
    -- this: per AuraUtil.lua it flags HELPFUL auras (enemy-nameplate buff
    -- importance), so HARMFUL|IMPORTANT is an empty set.
    { key = "priority", cand = { isPriorityAura = true }, skey = "PriorityAura", debuffOnly = true },
    { key = "steal",    cand = { isStealable = true },    skey = "Stealable",    buffOnly = true },
    -- Any debuff carrying a dispel type (Magic/Curse/Disease/Poison/Bleed),
    -- regardless of whether the PLAYER can remove it -- distinct from the
    -- "dispellable" token above (RAID_PLAYER_DISPELLABLE, dispellable-by-you
    -- only). Same native set Raid Frames' DebuffManager verifies against
    -- Blizzard's source (EUI_RaidFrames_DebuffManager.lua's TYPED_DEBUFFS) --
    -- kept as this module's own copy rather than a cross-addon reference.
    -- Set-valued candidate (includeDispelTypes takes a SET table, not a
    -- boolean); rides the same cand-table merge as every class above.
    -- Offered by Player Aura Bars and the player frame (both dropdowns list it
    -- through ns.PAB_ClassItems as "Dispels"); target/focus/boss never read it.
    { key = "dispeltyped",
      cand = { includeDispelTypes = { Magic = true, Curse = true, Disease = true, Poison = true, Bleed = true } },
      skey = "DispelTyped", debuffOnly = true },
}

-- Shared with EllesmereUIUnitFrames_PlayerAuraBars.lua: same class vocabulary, same
-- mutual-exclusion semantics (token classes negate every enabled class before them;
-- candidate classes are engine-side selectors carried as candidate-filter tables, incl.
-- the nonplayer complementary handoff). One source of truth so a class addition/removal
-- here cannot silently drift from what Player Aura Bars offers.
ns.UF_TokenClasses = TOKEN_CLASSES
ns.UF_CandidateClasses = CANDIDATE_CLASSES

-- Purgeable Buff Glow (target/focus buffs, s.buffPurgeGlow = a shared glow
-- style index). Which SPECIFIC buff is purgeable is unreadable on enemy data
-- in instanced PvP (a candidate compare on isStealable matches nothing
-- there), so the GROUP answers it: the buffs render as two groups split by
-- the engine-evaluated Dispellable token, and only the purgeable group wears
-- the glow style (see BuildChain / PurgeGlow.Register). Off, or on a
-- character with no offensive dispel, every chain stays byte-identical.
-- friendly[unit] = last assistable answer, watch[unit] = glow on for that unit
-- (both read by the friendly gate beside IncGate, below).
local PurgeGlow = { TOKEN = "RAID_PLAYER_DISPELLABLE", friendly = {}, watch = {} }

function PurgeGlow.On(unit, s)
    if unit == "player" then return false end
    local g = s and s.buffPurgeGlow
    if type(g) ~= "number" or g < 1 then return false end
    -- Nothing to glow while the buff row is hidden (Buff Display None and not
    -- riding the debuff stack): no split, no friendly watch. Showing it again
    -- is a settings change, so the reload re-reads this.
    if s.showBuffs == false and not (s.debuffAnchorBuffs == true and (s.debuffAnchor or "none") ~= "none") then
        return false
    end
    AK = AK or EllesmereUI.AuraKit
    if not (AK and AK.OffensiveDispelTypes) then return false end
    if not PurgeGlow.watching then
        PurgeGlow.watching = true
        -- A capability flip (talents, spec, pet) moves units between the split
        -- and the plain row; the reload is signature/fingerprint gated.
        AK.OnOffensiveDispelChange(function()
            if ns.UF_ReloadAllAuraContainers then ns.UF_ReloadAllAuraContainers() end
        end)
    end
    local magic, enrage = AK.OffensiveDispelTypes()
    return magic or enrage
end

-- Buff Tracked Auras: the target/focus Buff Filter's spell lists, the buff
-- side of Tracked Auras.
--   s.buffInclude      tri-state { [spellID] = true|false }, always shown
--   s.buffIncludeMine  MINE opt-in map (entry shows only your casts)
--   s.buffExclude      tri-state { [spellID] = true|false }, never shown
--   s.buffTrackedOnly  Only Tracked Auras: the include list is the display
-- The engine honours spell-ID candidates on HELPFUL auras only on units the
-- player can assist; on a hostile unit an include group would show every buff.
-- So the lists apply only while the unit is friendly (BuffTrack.Active), and a
-- hostile unit keeps the plain Buff Filter chain.
-- friendly[unit] = last assistable answer, watch[unit] = the unit has lists.
local BuffTrack = { friendly = {}, watch = {} }

-- Whether a tri-state Tracked Auras list ({ [spellID] = true|false }) has an
-- entry switched on. Both sides' lists ask it (HasActiveIncludes below).
local function AnyActive(list)
    if not list then return false end
    for _, v in pairs(list) do
        if v then return true end
    end
    return false
end

-- Configured for this unit (any list entry, or Only Tracked Auras), and the
-- buff row is showing (same visibility test as PurgeGlow.On).
function BuffTrack.On(unit, s)
    if unit ~= "target" and unit ~= "focus" then return false end
    if not s then return false end
    if s.showBuffs == false and not (s.debuffAnchorBuffs == true and (s.debuffAnchor or "none") ~= "none") then
        return false
    end
    return s.buffTrackedOnly == true or AnyActive(s.buffInclude)
        or AnyActive(s.buffExclude)
end

-- Important's SECOND group payload for NON-player frames (see the
-- priority class comment above): the nameplate-importance flag,
-- partitioned by isPriorityAura = false so an aura carrying BOTH flags
-- renders exactly once (the primary isPriorityAura group owns it). False-valued
-- candidate booleans are field-proven (Raid Frames DM subtract, the nonplayer handoff).
-- Static table: BuildChain runs per settings apply.
local PRIORITY_NONPLAYER_CAND = { nameplateShowPersonal = true, isPriorityAura = false }

-- Order-independent fingerprint of a candidate-filter table. The config pass re-sets
-- candidates on live groups (SetAuraGroupCandidateFilters clears the group and
-- re-parses). Lane-shaped and carried links embed their payload in the group KEY
-- (LaneKey), so each such payload is its own declared variant; plain keys whose
-- payload follows the enabled set (the Non-Player handoff and the flip-case links
-- that skip it) rely on that live retake (ApplyGroupConfig). Number-keyed sets
-- (spell ids) fingerprint as count:sum; string-keyed sets join outright.
local function CandFP(cf)
    if not cf then return "-" end
    local keys = {}
    for k in pairs(cf) do keys[#keys + 1] = k end
    table.sort(keys)
    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        local v = cf[k]
        if type(v) == "table" then
            local first = next(v)
            if type(first) == "number" then
                local n, sum = 0, 0
                for id in pairs(v) do
                    n = n + 1
                    sum = (sum + id) % 2147483647
                end
                parts[#parts + 1] = k .. "=" .. n .. ":" .. sum
            else
                local names = {}
                for name in pairs(v) do names[#names + 1] = tostring(name) end
                table.sort(names)
                parts[#parts + 1] = k .. "=" .. table.concat(names, "+")
            end
        else
            parts[#parts + 1] = k .. "=" .. tostring(v)
        end
    end
    return table.concat(parts, ",")
end

-- The "priority" candidate payload (isPriorityAura), shared by the
-- non-player debuff modes below and the class vocabulary above; its class
-- entry drives the player frame's Important ownership in BuildChain.
local PRIORITY_CAND, PRIORITY_CLASS
for i = 1, #CANDIDATE_CLASSES do
    if CANDIDATE_CLASSES[i].key == "priority" then
        PRIORITY_CLASS = CANDIDATE_CLASSES[i]
        PRIORITY_CAND = PRIORITY_CLASS.cand
    end
end

-- Larger Own Debuffs (target/focus): the caster is secret in combat, so each
-- content link splits on the PLAYER token into a large mine group, laid out
-- first, and a !PLAYER group. Include links keep the regular size.
local OwnBig = { SUFFIX = ":own", OTHER = ":oth" }

function OwnBig.On(unit, s)
    return (unit == "target" or unit == "focus") and s ~= nil and s.debuffOwnLarger == true
end

-- Unset: Debuff Size + 8, held to the Own Debuff Size slider's top (70).
function OwnBig.Size(s)
    return s.debuffOwnSize or math.min(70, (s.debuffSize or 22) + 8)
end

function OwnBig.Split(chain, s, unit)
    if not OwnBig.On(unit, s) then return chain end
    local out = {}
    for i = 1, #chain do
        local c = chain[i]
        local mine, other = false, false
        if not (c.inc or c.hidden) then
            for t = 1, #c.tokens do
                if c.tokens[t] == "PLAYER" then mine = true end
                if c.tokens[t] == "!PLAYER" then other = true end
            end
        end
        if c.inc or c.hidden or other then
            out[#out + 1] = c
        elseif mine then
            out[#out + 1] = { key = c.key .. OwnBig.SUFFIX, tokens = c.tokens, cand = c.cand,
                important = c.important, own = true }
        else
            local mT, oT = {}, {}
            for t = 1, #c.tokens do mT[t] = c.tokens[t]; oT[t] = c.tokens[t] end
            mT[#mT + 1] = "PLAYER"
            oT[#oT + 1] = "!PLAYER"
            out[#out + 1] = { key = c.key .. OwnBig.SUFFIX, tokens = mT, cand = c.cand,
                important = c.important, own = true }
            out[#out + 1] = { key = c.key .. OwnBig.OTHER, tokens = oT, cand = c.cand,
                important = c.important }
        end
    end
    return out
end

-- Non-player DEBUFF filter (target/focus/boss): ONE single-select mode,
-- a pure VIEW over the legacy keys -- nothing is rewritten on update.
--   s.debuffFilterMode      explicit pick from the Debuff Filter dropdown
--   else derived:  Important + Own Only checked -> "importantOwn"
--                  Important checked            -> "important"
--                  Own Only checked             -> "own" (the boss default)
--                  nothing                      -> "all"
-- Tracked Auras never enter the derivation: they are ADDITIONAL tracking in
-- every mode (caster scope = the per-entry MINE tag, never the filter), and
-- only the explicit "tracked" mode makes them the whole display.
local MODE_VALID = {
    all = true, tracked = true, own = true,
    important = true, importantOwn = true, importantOrOwn = true,
}
local function HasActiveIncludes(s)
    return AnyActive(s.debuffInclude)
end
local function DebuffFilterMode(s)
    local m = s.debuffFilterMode
    if m and MODE_VALID[m] then return m end
    local own = s.onlyPlayerDebuffs == true
    if s.debuffPriorityAura == true then
        if own then return "importantOwn" end
        return "important"
    end
    if own then return "own" end
    return "all"
end
ns.UF_DebuffFilterMode = DebuffFilterMode
ns.UF_DebuffHasIncludes = HasActiveIncludes

-- Tracked Auras include links (target/focus/boss): the unit's explicit
-- always-show spells, additive in every mode. Caster scope lives in the
-- filter STRING, so the two scopes are two links: "inc" any caster,
-- "incmine" your casts (PLAYER). Boss entries default to your casts with an
-- any-caster OPT-OUT map (s.debuffIncludeAnyCaster); target/focus entries
-- default to any caster with a MINE OPT-IN map (s.debuffIncludeMine). Each
-- key embeds its id-set fingerprint so list/tag edits declare a fresh
-- variant (stale ones park at 0); the cand overrides BOTH spell-ID sets in
-- the config sweep -- includeSpellIDs = the actives, excludeSpellIDs = {}
-- so the shared excludes (which hide the actives from every OTHER group,
-- see ApplyGroupConfig) never blank these.
-- One builder for both sides, the side's keys in a spec: the debuff lists
-- (target/focus/boss, the boss any-caster opt-out) and the Buff Tracked Auras
-- lists (target/focus only: MINE opt-in, no boss map). The group keys are
-- "<prefix>|" and "<prefix>mine|" ("inc" / "binc").
-- One Icon per Spell (the popup's switch, s[spec.one], unset = on): every
-- spell shown from any caster gets a link of its own, "<prefix>1|<id>", flagged
-- `one` and capped at one icon (the engine keeps its top sorted candidate), so
-- several casters' copies show once. allAny: the caller's catch-all shows the
-- tracked spells from any caster (Show All, a show-all buff row), so every
-- entry counts as any caster whatever its MINE tag.
local INC_DEBUFF = { list = "debuffInclude", mine = "debuffIncludeMine",
    anyCaster = "debuffIncludeAnyCaster", one = "debuffIncludeOneIcon", token = "HARMFUL", prefix = "inc" }
local INC_BUFF = { list = "buffInclude", mine = "buffIncludeMine",
    one = "buffIncludeOneIcon", token = "HELPFUL", prefix = "binc" }
local function OneIconOn(s, spec)
    return s[spec.one] ~= false
end
local function AppendIncludeLinks(chain, s, unit, spec, allAny)
    local inc = s[spec.list]
    if not inc then return end
    local isBoss = spec.anyCaster ~= nil and unit:match("^boss") ~= nil
    local anym = isBoss and s[spec.anyCaster] or nil
    local minem = (not isBoss) and s[spec.mine] or nil
    local m, mm
    for id, v in pairs(inc) do
        if v then
            local mine
            if allAny then
                mine = false
            elseif isBoss then
                mine = not (anym and anym[id])
            else
                mine = minem ~= nil and minem[id] == true
            end
            if mine then
                mm = mm or {}; mm[id] = true
            else
                m = m or {}; m[id] = true
            end
        end
    end
    if m and OneIconOn(s, spec) then
        local ids = {}
        for id in pairs(m) do ids[#ids + 1] = id end
        table.sort(ids)
        for i = 1, #ids do
            local id = ids[i]
            chain[#chain + 1] = { key = spec.prefix .. "1|" .. id, tokens = { spec.token },
                cand = { includeSpellIDs = { [id] = true }, excludeSpellIDs = {} }, inc = true, one = true }
        end
    elseif m then
        chain[#chain + 1] = { key = spec.prefix .. "|" .. CandFP({ includeSpellIDs = m }),
            tokens = { spec.token },
            cand = { includeSpellIDs = m, excludeSpellIDs = {} }, inc = true }
    end
    if mm then
        chain[#chain + 1] = { key = spec.prefix .. "mine|" .. CandFP({ includeSpellIDs = mm }),
            tokens = { spec.token, "PLAYER" },
            cand = { includeSpellIDs = mm, excludeSpellIDs = {} }, inc = true, mine = true }
    end
end

-- Non-player DEBUFF chain: a fixed, mutually exclusive group set per mode.
-- Own Only is the PLAYER filter token (the isFromPlayerOrPlayerPet candidate
-- matches ANY player's casts, not only yours), and
-- "Important or Own" partitions with !PLAYER so an aura renders once.
-- Important covers both importance concepts (see PRIORITY_NONPLAYER_CAND).
-- Every group is capped on its own (the engine has no shared cap, and a
-- group's contents are secret in combat), so Important or Own caps each of
-- its two important-from-others links (important = true) with Max Important
-- (s.maxImportantDebuffs, unset = Max Count; the two together can show twice
-- that) and your own with Max Count.
-- Show All emits no include links: the catch-all already shows the tracked
-- spells, and ApplyGroupConfig leaves them un-excluded when no link renders
-- them. With One Icon per Spell on, the tracked spells leave the catch-all for
-- their own one-icon links (from any caster, as the catch-all showed them).
-- Only Tracked Auras with an empty list = an empty chain = nothing.
local function NonPlayerDebuffChain(s, unit)
    local mode = DebuffFilterMode(s)
    local chain = {}
    if mode == "all" then
        chain[1] = { key = "all", tokens = { "HARMFUL" } }
        if OneIconOn(s, INC_DEBUFF) then AppendIncludeLinks(chain, s, unit, INC_DEBUFF, true) end
        return OwnBig.Split(chain, s, unit)
    end
    if mode == "own" then
        chain[1] = { key = "own", tokens = { "HARMFUL", "PLAYER" } }
    elseif mode == "important" then
        chain[1] = { key = "priority",   tokens = { "HARMFUL" }, cand = PRIORITY_CAND }
        chain[2] = { key = "prioritynp", tokens = { "HARMFUL" }, cand = PRIORITY_NONPLAYER_CAND }
    elseif mode == "importantOwn" then
        chain[1] = { key = "priorityown",   tokens = { "HARMFUL", "PLAYER" }, cand = PRIORITY_CAND }
        chain[2] = { key = "prioritynpown", tokens = { "HARMFUL", "PLAYER" }, cand = PRIORITY_NONPLAYER_CAND }
    elseif mode == "importantOrOwn" then
        chain[1] = { key = "own",           tokens = { "HARMFUL", "PLAYER" } }
        chain[2] = { key = "priorityoth",   tokens = { "HARMFUL", "!PLAYER" }, cand = PRIORITY_CAND, important = true }
        chain[3] = { key = "prioritynpoth", tokens = { "HARMFUL", "!PLAYER" }, cand = PRIORITY_NONPLAYER_CAND, important = true }
    end
    AppendIncludeLinks(chain, s, unit, INC_DEBUFF)
    return OwnBig.Split(chain, s, unit)
end

local function ClassEnabled(class, isBuff, s, unit)
    if class.buffOnly and not isBuff then return false end
    if class.debuffOnly and isBuff then return false end
    -- Player-frame-only classes: offered nowhere else in the UI, and a
    -- stale key on another unit's settings must have no effect.
    if class.playerUnitOnly and unit ~= "player" then return false end
    -- Non-player BUFF vocabulary is Stealable / Big Defensive / Dispellable only
    -- (zero-migration rule: retired checkbox keys go unread). Non-player DEBUFFS
    -- never reach the class system -- NonPlayerDebuffChain owns them.
    if isBuff and unit ~= "player" and class.key ~= "steal"
        and class.key ~= "bigdef" and class.key ~= "dispellable" then
        return false
    end
    local prefix = "debuff"
    if isBuff then prefix = "buff" end
    return s[prefix .. class.skey] == true
end

-- Hide-lane test (two-lane filter dropdowns): mirrors ClassEnabled's per-unit
-- vocabulary limits, reading the negative sets (s.buffNegClasses /
-- s.debuffNegClasses, keyed by class.skey). The options setters keep the two
-- lanes mutually exclusive; if stale data ever disagrees, show wins (the hidden
-- pass skips enabled classes).
local function ClassNegated(class, isBuff, s, unit)
    if class.buffOnly and not isBuff then return false end
    if class.debuffOnly and isBuff then return false end
    if class.playerUnitOnly and unit ~= "player" then return false end
    if isBuff and unit ~= "player" and class.key ~= "steal"
        and class.key ~= "bigdef" and class.key ~= "dispellable" then
        return false
    end
    local negs
    if isBuff then negs = s.buffNegClasses else negs = s.debuffNegClasses end
    return negs ~= nil and negs[class.skey] == true
end

-- Union of two dispel-type sets as a NEW table (vocabulary tables are shared
-- and never mutated); nil-safe on the accumulator.
local function MergeDispelTypes(acc, add)
    local out = {}
    if acc then for k, v in pairs(acc) do out[k] = v end end
    for k, v in pairs(add) do out[k] = v end
    return out
end
ns.UF_MergeDispelTypes = MergeDispelTypes

local function BuildChain(base, isBuff, s, unit)
    -- Non-player DEBUFFS run the mode model (one dropdown value, see
    -- NonPlayerDebuffChain). The class chain below serves the non-player BUFF
    -- elements and the player frame's debuff legacy path (PlayerDebuffChain
    -- delegates here for the class-checkbox model).
    if not isBuff and unit ~= "player" then return NonPlayerDebuffChain(s, unit) end
    local glowOn = isBuff and PurgeGlow.Active(unit, s)
    local chain, negations = {}, {}
    local subCand, negDispelTypes, npNegOwned, anyNegOwned

    -- HIDDEN PASS -- hide-lane classes join FIRST as parked links so their
    -- negations / forward excludes / inverted booleans reach every positive link
    -- (and the show-all catch-all below, when one is emitted). These link keys
    -- self-describe (tokens embedded, PlayerDebuffChain's convention) because
    -- their shapes change with the lane selection; with an empty hide lane this
    -- pass emits nothing and every legacy key below stays byte-identical.
    for i = 1, #TOKEN_CLASSES do
        local class = TOKEN_CLASSES[i]
        if ClassNegated(class, isBuff, s, unit) and not ClassEnabled(class, isBuff, s, unit) then
            local tokens = { base, class.token }
            for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
            chain[#chain + 1] = { key = class.key .. "|" .. table.concat(tokens, ""),
                tokens = tokens, hidden = true }
            negations[#negations + 1] = class.neg or ("!" .. class.token)
        end
    end
    for i = 1, #CANDIDATE_CLASSES do
        local class = CANDIDATE_CLASSES[i]
        local cc = class.cand
        if cc and ClassNegated(class, isBuff, s, unit) and not ClassEnabled(class, isBuff, s, unit) then
            -- Forward-capable candidate classes (dispeltyped's include map,
            -- nonplayer's complementary boolean) subtract through the hidden-link
            -- + forward-exclude route; pure boolean classes invert onto subCand
            -- (false-valued candidate booleans, field-proven).
            local forward = cc.includeDispelTypes ~= nil or cc.isFromPlayerOrPlayerPet ~= nil
            if forward then
                local tokens = { base }
                for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
                chain[#chain + 1] = { key = class.key .. "|" .. table.concat(tokens, ""),
                    tokens = tokens, cand = cc, hidden = true }
                if cc.includeDispelTypes then negDispelTypes = MergeDispelTypes(negDispelTypes, cc.includeDispelTypes) end
                if cc.isFromPlayerOrPlayerPet == false then npNegOwned = true
                elseif cc.isFromPlayerOrPlayerPet == true then anyNegOwned = true end
            else
                subCand = subCand or {}
                for k, v in pairs(cc) do
                    if type(v) == "boolean" then subCand[k] = not v end
                end
                -- Non-player "Important" renders through TWO groups (priority +
                -- prioritynp below); hiding it must exclude both faces.
                if class.key == "priority" and unit ~= "player" then
                    subCand.nameplateShowPersonal = false
                end
            end
        end
    end

    local lanesActive = #chain > 0 or subCand ~= nil
    -- Merge the hide lane's candidate-side exclusions over a positive/catch-all
    -- group's own cand (copy-on-write: the vocabulary tables are shared and must
    -- never be mutated). Identity-preserving no-op while the hide lane is empty.
    local function NegCand(baseCand)
        if not lanesActive then return baseCand end
        local out
        if baseCand then
            out = {}
            for k, v in pairs(baseCand) do out[k] = v end
        end
        if subCand then
            out = out or {}
            for k, v in pairs(subCand) do
                if out[k] == nil then out[k] = v end
            end
        end
        if negDispelTypes then
            out = out or {}
            local inc = out.includeDispelTypes
            if inc then
                -- A positive include map (typed dispels) shrinks by the hidden
                -- types; a per-type map never holds a hidden type (lanes are
                -- exclusive per class), so the copy is a no-op there.
                local m
                for T in pairs(negDispelTypes) do
                    if inc[T] then
                        m = m or MergeDispelTypes(nil, inc)
                        m[T] = nil
                    end
                end
                if m then out.includeDispelTypes = m end
            elseif out.excludeDispelTypes then
                -- A link already carrying shown types forward (see the positive
                -- pass) keeps them: the hidden types join the same exclude.
                out.excludeDispelTypes = MergeDispelTypes(out.excludeDispelTypes, negDispelTypes)
            else
                out.excludeDispelTypes = negDispelTypes
            end
        end
        if npNegOwned then
            out = out or {}
            if out.isFromPlayerOrPlayerPet == nil then out.isFromPlayerOrPlayerPet = true end
        elseif anyNegOwned then
            out = out or {}
            if out.isFromPlayerOrPlayerPet == nil then out.isFromPlayerOrPlayerPet = false end
        end
        return out
    end
    -- Lane-shaped links (and links carrying a partition from the positive pass,
    -- `carried`) get self-describing keys, so each payload is its own declared
    -- variant; legacy plain keys survive untouched configs byte-identically.
    local function LaneKey(key, tokens, cand, carried)
        if not (lanesActive or carried) then return key end
        return key .. "|" .. table.concat(tokens, "") .. "|" .. CandFP(cand)
    end

    -- POSITIVE PASS -- the legacy chain verbatim when the hide lane is empty
    -- (negations arrive pre-seeded with the hidden pass).
    for i = 1, #TOKEN_CLASSES do
        local class = TOKEN_CLASSES[i]
        if ClassEnabled(class, isBuff, s, unit) then
            local tokens = { base, class.token }
            for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
            local cand = NegCand(nil)
            local key = LaneKey(class.key, tokens, cand)
            -- Purgeable Buff Glow (own keys: a group's style is fixed). The
            -- Dispellable class IS the purgeable set, so its link wears the glow;
            -- any other shown token class (Big Defensive) splits into its
            -- purgeable part, glowing, and the rest -- unless Dispellable,
            -- shown before it or hidden, already took the purgeable buffs.
            local notPurge = "!" .. PurgeGlow.TOKEN
            local purgeTaken = false
            if glowOn and class.key ~= "dispellable" then
                for n = 1, #negations do
                    if negations[n] == notPurge then purgeTaken = true break end
                end
            end
            if glowOn and class.key == "dispellable" then
                chain[#chain + 1] = { key = key .. ":glow", tokens = tokens, cand = cand, glow = true }
            elseif glowOn and not purgeTaken then
                local gT = { base, class.token, PurgeGlow.TOKEN }
                local rT = { base, class.token, notPurge }
                for n = 1, #negations do
                    gT[#gT + 1] = negations[n]
                    rT[#rT + 1] = negations[n]
                end
                chain[#chain + 1] = { key = LaneKey(class.key .. ":glow", gT, cand), tokens = gT, cand = cand, glow = true }
                chain[#chain + 1] = { key = LaneKey(class.key .. ":rest", rT, cand), tokens = rT, cand = cand }
            else
                chain[#chain + 1] = { key = key, tokens = tokens, cand = cand }
            end
            negations[#negations + 1] = class.neg or ("!" .. class.token)
        end
    end
    -- Non-Player exclusivity handoff: once the nonplayer class (boolean
    -- isFromPlayerOrPlayerPet = false) is in the chain, every later
    -- candidate class carries the complementary TRUE so the two sides
    -- partition instead of double-displaying (an aura is shown by exactly
    -- one group; candidate booleans cannot be token-negated).
    -- EXCEPT Important, which OWNS its overlap with Non-Player (the owner Raid
    -- Frames and Player Aura Bars use): the Important link takes no handoff and
    -- the Non-Player link carries isPriorityAura = false instead, while
    -- Important is shown (the classes ranked above Important follow it; see
    -- the pre-scan below). Only the player frame offers Non-Player, so this
    -- never reaches another unit.
    local npOwned, anyOwned = false, false
    local prioShown = PRIORITY_CLASS ~= nil and ClassEnabled(PRIORITY_CLASS, isBuff, s, unit)
    -- A shown Important carries isPriorityAura = false onto every later link
    -- (the typed dispel class), so an Important typed debuff renders once.
    local prioOwned = false
    -- Shown Boss / Role / Can Apply rows carry their false boolean (isBossAura /
    -- isRoleAura / canApplyAura = false) onto every later link, so the owner
    -- order below Non-Player / From Any Player is Boss > Role > Can Apply >
    -- per-type > Important > Dispels.
    local boolCarry
    -- Shown per-type dispel maps forward an exclude onto later candidate links:
    -- the typed dispel class drops the shown types from its include map, and a
    -- later link with no include map (Important) carries them as
    -- excludeDispelTypes, so a type shown on its own renders once.
    local shownTypes
    -- Non-Player + Important: Important ranks ABOVE Non-Player, so every class
    -- ranked above Important (Boss, Role, Can Apply, the per-type dispel rows)
    -- must rank above Non-Player too, or the order cycles and an NPC Important
    -- debuff of a shown type (or an NPC Important Boss debuff) matches no link
    -- at all. Non-Player sits FIRST, so the pair is pre-scanned: those links skip
    -- the Non-Player handoff, and the Non-Player link excludes their types and
    -- carries their false booleans. Owner order then: Boss > Role > Can Apply >
    -- per-type > Important > Non-Player > Dispels (as Raid Frames and Player
    -- Aura Bars rank Important over Non-Player). Nothing changes unless
    -- Non-Player, Important and one of those rows are all shown.
    local flipTypes, flipBools, npFlip
    if prioShown then
        local npShown
        for i = 1, #CANDIDATE_CLASSES do
            local class = CANDIDATE_CLASSES[i]
            if class == PRIORITY_CLASS then break end
            if ClassEnabled(class, isBuff, s, unit) then
                if class.key == "nonplayer" then npShown = true
                elseif class.cand.includeDispelTypes then
                    flipTypes = MergeDispelTypes(flipTypes, class.cand.includeDispelTypes)
                elseif class.cand.isBossAura or class.cand.isRoleAura or class.cand.canApplyAura then
                    flipBools = flipBools or {}
                    for k, v in pairs(class.cand) do flipBools[k] = not v end
                end
            end
        end
        if npShown then npFlip = true else flipTypes, flipBools = nil, nil end
    end
    for i = 1, #CANDIDATE_CLASSES do
        local class = CANDIDATE_CLASSES[i]
        if ClassEnabled(class, isBuff, s, unit) then
            local tokens = { base }
            for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
            local cand = class.cand
            -- Set when one of the partitions below lands on this link: its
            -- payload then joins the key (see LaneKey), so a setup none of
            -- them touches keeps its legacy plain keys.
            local carried = false
            local owned = false -- cand is already this link's own copy
            local boolOwner = class.cand.isBossAura or class.cand.isRoleAura or class.cand.canApplyAura
            local skipNp = npOwned and (class.key == "priority"
                or (npFlip and boolOwner)
                or (flipTypes ~= nil and class.cand.includeDispelTypes ~= nil and class.key ~= "dispeltyped"))
            if (npOwned or anyOwned) and not skipNp then
                local src = cand
                cand = {}
                for k, v in pairs(src) do cand[k] = v end
                owned = true
                if cand.isFromPlayerOrPlayerPet == nil then cand.isFromPlayerOrPlayerPet = npOwned end
            end
            if (prioOwned or (prioShown and class.key == "nonplayer")) and cand.isPriorityAura == nil then
                if not owned then
                    local src = cand
                    cand = {}
                    for k, v in pairs(src) do cand[k] = v end
                    owned = true
                end
                cand.isPriorityAura = false
                carried = true
            end
            -- Boss / Role / Can Apply ownership: the false booleans of the shown
            -- rows before this link, or on the Non-Player link (always first, so
            -- nothing reaches it that way) the flip set pre-scanned above.
            local bools = boolCarry
            if class.key == "nonplayer" then bools = flipBools end
            -- A dispel-type link the Hide lane empties matches nothing, so it
            -- takes no carry and keeps its key.
            if bools and cand.includeDispelTypes and negDispelTypes then
                local live = false
                for T in pairs(cand.includeDispelTypes) do
                    if not negDispelTypes[T] then live = true break end
                end
                if not live then bools = nil end
            end
            if bools then
                for k, v in pairs(bools) do
                    if cand[k] == nil then
                        if not owned then
                            local src = cand
                            cand = {}
                            for sk, sv in pairs(src) do cand[sk] = sv end
                            owned = true
                        end
                        cand[k] = v
                        carried = true
                    end
                end
            end
            if class.key == "nonplayer" and flipTypes then
                if not owned then
                    local src = cand
                    cand = {}
                    for k, v in pairs(src) do cand[k] = v end
                    owned = true
                end
                cand.excludeDispelTypes = flipTypes
                carried = true
            end
            if shownTypes and not cand.includeDispelTypes and cand.excludeDispelTypes == nil then
                if not owned then
                    local src = cand
                    cand = {}
                    for k, v in pairs(src) do cand[k] = v end
                    owned = true
                end
                -- Never mutated after this (MergeDispelTypes builds new sets),
                -- so later links may share it.
                cand.excludeDispelTypes = shownTypes
                carried = true
            end
            if shownTypes and cand.includeDispelTypes then
                local inc = cand.includeDispelTypes
                local m
                for T in pairs(shownTypes) do
                    if inc[T] then
                        m = m or MergeDispelTypes(nil, inc)
                        m[T] = nil
                    end
                end
                if m then
                    local src = cand
                    cand = {}
                    for k, v in pairs(src) do cand[k] = v end
                    cand.includeDispelTypes = m
                end
            end
            cand = NegCand(cand)
            local link = { key = LaneKey(class.key, tokens, cand, carried), tokens = tokens, cand = cand }
            -- Stealable buffs are the player's own steal/purge targets: glow too.
            if glowOn and class.key == "steal" then
                link.key = link.key .. ":glow"
                link.glow = true
            end
            chain[#chain + 1] = link
            -- Important on non-player frames covers BOTH importance concepts (the
            -- unit's hostility is dynamic -- a target can be an ally or an enemy): a
            -- second group adds the nameplate-importance flag, partitioned against the
            -- primary isPriorityAura group (see PRIORITY_NONPLAYER_CAND). The nonplayer
            -- handoff never applies here (that class is player-frame only, so npOwned
            -- is always false off-player).
            if class.key == "priority" and unit ~= "player" then
                local pnp = NegCand(PRIORITY_NONPLAYER_CAND)
                chain[#chain + 1] = { key = LaneKey("prioritynp", tokens, pnp), tokens = tokens, cand = pnp }
            end
            if class.key == "nonplayer" then npOwned = true end
            if class.key == "anyplayer" then anyOwned = true end
            if class.key == "priority" then prioOwned = true end
            if boolOwner then
                boolCarry = boolCarry or {}
                for k, v in pairs(class.cand) do boolCarry[k] = not v end
            end
            if class.cand.includeDispelTypes and class.key ~= "dispeltyped" then
                shownTypes = MergeDispelTypes(shownTypes, class.cand.includeDispelTypes)
            end
        end
    end

    -- Hide lane with NOTHING positive on a non-player unit: the legacy show-all
    -- fallback (plain "all" group, ApplyGroupConfig) cannot carry the negations,
    -- so an explicit catch-all link takes its place -- everything minus the hide
    -- lane. Player frames keep PAB semantics: nothing positive = show nothing.
    -- Purgeable Buff Glow splits that show-all set (the "all" fallback or the
    -- catch-all) into the purgeable group, which wears the glow, and the rest;
    -- not while the Hide lane removes the Dispellable class (nothing to glow).
    if (lanesActive or glowOn) and unit ~= "player" then
        local hasPositive = false
        for i = 1, #chain do
            if not chain[i].hidden then hasPositive = true break end
        end
        if not hasPositive then
            local notPurge = "!" .. PurgeGlow.TOKEN
            local split = glowOn
            for n = 1, #negations do
                if negations[n] == notPurge then split = false end
            end
            local cand = NegCand(nil)
            if split then
                local gT, rT = { base, PurgeGlow.TOKEN }, { base, notPurge }
                for n = 1, #negations do
                    gT[#gT + 1] = negations[n]
                    rT[#rT + 1] = negations[n]
                end
                chain[#chain + 1] = { key = LaneKey("pglow", gT, cand), tokens = gT, cand = cand, glow = true }
                chain[#chain + 1] = { key = LaneKey("prest", rT, cand), tokens = rT, cand = cand }
            elseif lanesActive then
                local allTokens = { base }
                for n = 1, #negations do allTokens[#allTokens + 1] = negations[n] end
                chain[#chain + 1] = { key = LaneKey("nall", allTokens, cand), tokens = allTokens, cand = cand }
            end
        end
    end
    return chain
end

-- One-shot lane split for the player frame's two-lane filter dropdowns (stamp on
-- the player unit's settings table; an imported older profile lacks the stamp and
-- re-splits). Broad-mode selections were SUBTRACTING under the old one-lane model --
-- move them to the hide lane (s.buffNegFilters / s.debuffNegClasses) so rendering
-- is bit-identical; add-mode selections already mean SHOW and stay put.
local function EnsurePlayerAuraLanes(s)
    if s.auraFilterLanesV1 then return end
    s.auraFilterLanesV1 = true
    if (s.buffShowAll ~= false or s.buffHasDuration == true)
        and s.buffFilters and next(s.buffFilters) then
        s.buffNegFilters = s.buffFilters
        s.buffFilters = nil
    end
    if s.debuffShowAll ~= false then
        local neg
        local function Move(list)
            for i = 1, #list do
                local class = list[i]
                if not class.buffOnly and s["debuff" .. class.skey] == true then
                    neg = neg or {}
                    neg[class.skey] = true
                    s["debuff" .. class.skey] = nil
                end
            end
        end
        Move(TOKEN_CLASSES)
        Move(CANDIDATE_CLASSES)
        if neg then s.debuffNegClasses = neg end
    end
end
ns.UF_EnsurePlayerAuraLanes = EnsurePlayerAuraLanes

-- Player-frame buffs run the Player Aura Bars content model (the shared
-- PAB_Filters registry + All Buffs / Has Duration / Own Only, two-lane
-- semantics -- identical dropdown, identical engine behavior; see the
-- player branch in EUI_UnitFrames_Options.lua's Buff Filter slot). Keys:
--   buffShowAll     (nil = on) -- All Buffs
--   buffFilters     ([filterId] = true, SHOW lane, shared ns.PAB_Filters registry)
--   buffNegFilters  ([filterId] = true, HIDE lane)
--   buffSpells      ({ spellID, ... } -- reserved for Extra Spells parity)
--   buffHasDuration (true = hide permanent buffs, candidate maxDuration)
-- Chain keys embed each link's candidate fingerprint: payload changes
-- declare fresh variants through the existing sig/declare machinery and
-- stale variants park at 0. Hide-lane filters SUBTRACT their resolved
-- spells via the catch-all's excludeSpellIDs in the broad modes and drop
-- out of the include group's union in add mode (Extra Spells win over the
-- hide lane). The legacy buff class checkboxes no longer apply to the
-- player frame (stale class keys stay inert); an empty chain = add mode
-- with nothing selected = show nothing, exactly like an empty Player Aura
-- Bar.
local pbImportEnsured
local function PlayerBuffChain(s)
    EnsurePlayerAuraLanes(s)
    if not pbImportEnsured
        and ((s.buffFilters and next(s.buffFilters))
            or (s.buffNegFilters and next(s.buffNegFilters))) then
        -- Selected registry filters (either lane) need the curated presets
        -- materialized (idempotent; normally PAB/options do this, but PAB can
        -- be disabled while the player frame still uses the registry).
        pbImportEnsured = true
        if ns.PAB_ImportBM2Filters then ns.PAB_ImportBM2Filters() end
    end
    -- Curated spell families (a primary plus its alts: rank/talent ids and
    -- multi-state buffs whose aura swaps spell ID as it advances) expand at
    -- resolution, exactly as PAB_ResolveSpells does for this same shared filter
    -- registry, so the player frame and Player Aura Bars agree on what a filter
    -- tracks. An explicit false in the owning filter wins.
    local function ExpandBuffFamily(set, id, blocked)
        local fam = ns.PAB_SPELL_FAMILY and ns.PAB_SPELL_FAMILY[id]
        if not fam then return end
        for i = 1, #fam do
            local m = fam[i]
            if not (blocked and blocked[m] == false) then set[m] = true end
        end
    end
    local chain = {}
    local dur = s.buffHasDuration == true
    -- All Buffs and Has Duration are mutually exclusive broad-content modes (the
    -- options setters enforce it): either one builds the catch-all -- Has Duration's is
    -- narrowed to duration-carrying buffs by maxDuration below -- and checked filters
    -- SUBTRACT from it. With neither on, filters ADD through the spells group.
    local broad = s.buffShowAll ~= false or dur
    -- Blacklist (Edit Blacklist in the Filters dropdown): applied exactly while the
    -- dropdown offers it -- All Buffs or Has Duration on -- and excluded from every
    -- content group below, so a blacklisted spell never displays.
    local bl
    if s.buffBlacklist and next(s.buffBlacklist) and broad then
        bl = s.buffBlacklist
    end
    if broad then
        local cand
        local ex
        if s.buffNegFilters then
            for filterId in pairs(s.buffNegFilters) do
                local f = ns.PAB_GetFilter and ns.PAB_GetFilter(filterId)
                if f and f.spells then
                    -- Ids a preset keeps only for the other client never count
                    -- here (ns.PAB_OtherClientSpell), same as on Player Aura Bars.
                    for id, on in pairs(f.spells) do
                        if on and not ns.PAB_OtherClientSpell(f, id) then
                            ex = ex or {}
                            ex[id] = true
                            ExpandBuffFamily(ex, id, f.spells)
                        end
                    end
                end
            end
        end
        if bl then
            ex = ex or {}
            for id in pairs(bl) do ex[id] = true end
        end
        if ex then cand = { excludeSpellIDs = ex } end
        if dur then
            cand = cand or {}
            cand.maxDuration = math.huge
        end
        chain[#chain + 1] = { key = "pball|" .. CandFP(cand), tokens = { "HELPFUL" }, cand = cand }
    end
    local inc, n
    if s.buffSpells then
        for i = 1, #s.buffSpells do
            local id = s.buffSpells[i]
            inc = inc or {}
            if not inc[id] then
                inc[id] = true
                n = (n or 0) + 1
            end
            ExpandBuffFamily(inc, id)
        end
    end
    if not broad and s.buffFilters then
        for filterId in pairs(s.buffFilters) do
            local f = ns.PAB_GetFilter and ns.PAB_GetFilter(filterId)
            if f and f.spells then
                for id, on in pairs(f.spells) do
                    if on and not ns.PAB_OtherClientSpell(f, id) then
                        inc = inc or {}
                        if not inc[id] then
                            inc[id] = true
                            n = (n or 0) + 1
                        end
                        ExpandBuffFamily(inc, id, f.spells)
                    end
                end
            end
        end
    end
    -- Add-mode hide lane: drop hidden filters' spells from the union. Direct
    -- Extra Spells (s.buffSpells) win over the hide lane.
    if not broad and inc and s.buffNegFilters then
        local direct
        if s.buffSpells then
            direct = {}
            for i = 1, #s.buffSpells do
                direct[s.buffSpells[i]] = true
                ExpandBuffFamily(direct, s.buffSpells[i])
            end
        end
        -- Hidden filters expand as families too, or one hidden id of a family
        -- would leak its siblings; direct Extra Spells still win.
        local hide = {}
        for filterId in pairs(s.buffNegFilters) do
            local f = ns.PAB_GetFilter and ns.PAB_GetFilter(filterId)
            if f and f.spells then
                for id, on in pairs(f.spells) do
                    if on and not ns.PAB_OtherClientSpell(f, id) then
                        hide[id] = true
                        ExpandBuffFamily(hide, id, f.spells)
                    end
                end
            end
        end
        for id in pairs(hide) do
            if not (direct and direct[id]) then inc[id] = nil end
        end
        if next(inc) == nil then inc = nil end
    end
    if inc then
        local cand = { includeSpellIDs = inc }
        if dur then cand.maxDuration = math.huge end
        if bl then
            local m = {}
            for id in pairs(bl) do m[id] = true end
            cand.excludeSpellIDs = m
        end
        chain[#chain + 1] = { key = "pbsp|" .. CandFP(cand), tokens = { "HELPFUL" }, cand = cand }
    end
    return chain
end

-- Show-lane rows the player frame's Debuff Filter dropdown offers ([skey] = true,
-- from the same ns.PAB_ClassItems list the dropdown builds from). Match All combines
-- only these: a retired row's stale key would otherwise silently empty the display.
-- Static list, resolved once.
local matchVocab
local function MatchVocab()
    if matchVocab then return matchVocab end
    local items = ns.PAB_ClassItems and ns.PAB_ClassItems(false)
    if not items then return nil end
    local v = {}
    for i = 1, #items do
        if items[i].key then v[items[i].key] = true end
    end
    matchVocab = v
    return v
end

-- Match All for the player frame's debuffs (s.debuffFilterMatch == "all"; nil =
-- Match Any = the union BuildChain renders). Every Show pick ANDs into ONE group:
-- HARMFUL + every shown token + every shown candidate field, so a debuff renders at
-- most once and one group replaces N. The dispel types stay one OR'd axis (one
-- includeDispelTypes set; Dispels ANDed onto it changes nothing), and the Hide lane
-- is a plain veto on the same group (!TOKEN, false booleans, the Non-Player
-- opposite, excludeDispelTypes). Runs only with All Debuffs off and at least two
-- Show picks; otherwise returns nil and the caller builds today's chain unchanged.
-- Returns true plus the link, or true plus nil for picks that can never match
-- together (Non-Player with Cast By You, Cast By You with Hide From Any Player, a
-- dispel type with Hide Dispels): the chain is then empty and the options page
-- warns through ns.UF_DebuffMatchEmpty. Settings-apply time only.
local function PlayerDebuffMatch(s)
    if s.debuffFilterMatch ~= "all" or s.debuffShowAll ~= false then return nil end
    local vocab = MatchVocab()
    if not vocab then return nil end
    local neg = s.debuffNegClasses
    local picks = 0
    local tokens = { "HARMFUL" }
    local cand, hideBool = {}, nil
    local inc, exc, typedShown, playerTok, clash, dispTok
    for i = 1, #TOKEN_CLASSES do
        local class = TOKEN_CLASSES[i]
        if not class.buffOnly then
            if vocab[class.skey] and s["debuff" .. class.skey] == true then
                picks = picks + 1
                tokens[#tokens + 1] = class.token
                if class.key == "castbyme" then playerTok = true end
                if class.key == "dispellable" then dispTok = true end
            elseif neg and neg[class.skey] == true then
                tokens[#tokens + 1] = class.neg or ("!" .. class.token)
            end
        end
    end
    for i = 1, #CANDIDATE_CLASSES do
        local class = CANDIDATE_CLASSES[i]
        local cc = class.cand
        if cc and not class.buffOnly then
            if vocab[class.skey] and s["debuff" .. class.skey] == true then
                picks = picks + 1
                if class.key == "dispeltyped" then
                    typedShown = cc.includeDispelTypes
                elseif cc.includeDispelTypes then
                    inc = MergeDispelTypes(inc, cc.includeDispelTypes)
                else
                    for k, v in pairs(cc) do
                        -- Two picks on one field (stale data only: the setters keep
                        -- Non-Player and From Any Player exclusive) never match.
                        if cand[k] ~= nil and cand[k] ~= v then clash = true end
                        cand[k] = v
                    end
                end
            elseif neg and neg[class.skey] == true then
                if cc.includeDispelTypes then
                    exc = MergeDispelTypes(exc, cc.includeDispelTypes)
                else
                    hideBool = hideBool or {}
                    for k, v in pairs(cc) do
                        if type(v) == "boolean" then hideBool[k] = not v end
                    end
                end
            end
        end
    end
    if picks < 2 then return nil end
    if hideBool then
        for k, v in pairs(hideBool) do
            if cand[k] == nil then cand[k] = v end
        end
    end
    -- Dispels alone = every type; ANDed onto shown types it changes nothing.
    if typedShown and not inc then inc = MergeDispelTypes(nil, typedShown) end
    if inc then
        if exc then
            for T in pairs(exc) do inc[T] = nil end
        end
        if next(inc) == nil then clash = true end
        cand.includeDispelTypes = inc
    elseif exc then
        cand.excludeDispelTypes = exc
        -- Dispellable By You passes only debuffs of a dispellable type, so
        -- hiding all five leaves it nothing.
        if dispTok and exc.Magic and exc.Curse and exc.Disease and exc.Poison and exc.Bleed then
            clash = true
        end
    end
    -- PLAYER (Cast By You: you or your pet) inside isFromPlayerOrPlayerPet = false
    -- (a shown Non-Player, or a hidden From Any Player) is always empty.
    if playerTok and cand.isFromPlayerOrPlayerPet == false then clash = true end
    if clash then return true, nil end
    if next(cand) == nil then cand = nil end
    return true, { key = "pdand|" .. table.concat(tokens, "") .. "|" .. CandFP(cand),
        tokens = tokens, cand = cand }
end

-- Options-page empty warning: true when Match All is active and its picks can never
-- match together (the same test the chain builder uses, so the two never disagree).
function ns.UF_DebuffMatchEmpty(s)
    if not s then return false end
    local on, link = PlayerDebuffMatch(s)
    return on == true and link == nil
end

-- Player-frame debuffs run the Player Aura Bars debuff model (identical
-- dropdown, identical engine behavior; see the player branch of the
-- Debuff Filter slot in EUI_UnitFrames_Options.lua). Two-lane keys:
-- s.debuff<SKey> booleans = the SHOW lane (add mode via the legacy
-- class-chain model, which now also honors the hide lane through
-- BuildChain); s.debuffNegClasses = the HIDE lane, subtracting in both
-- modes -- under All Debuffs (s.debuffShowAll, nil = on) hidden classes
-- become parked links whose negations / forward excludes remove them from
-- the catch-all, and pure boolean classes invert onto the catch-all's
-- candidates (the shared complementary-boolean mechanism).
-- Link keys embed their token sets plus the catch-all's candidate fingerprint, so
-- every payload shape declares its own variant through the existing sig/declare
-- machinery and stale variants park at 0. The sated/ always-hide excludes ride the
-- catch-all's DECLARED candidates and its fingerprint. Match All (add mode only)
-- replaces the class chain with its one "pdand|" link (PlayerDebuffMatch), or with
-- nothing when its picks can never match.
local function PlayerDebuffChain(s)
    EnsurePlayerAuraLanes(s)
    -- Has Duration checked with no Show pick is the timed catch-all (Player Aura
    -- Bars parity): the All Debuffs path below, narrowed by ChainFor.
    local durAlone = false
    if s.debuffShowAll == false and s.debuffHasDuration == true then
        durAlone = true
        for i = 1, #TOKEN_CLASSES do
            if ClassEnabled(TOKEN_CLASSES[i], false, s, "player") then durAlone = false break end
        end
        if durAlone then
            for i = 1, #CANDIDATE_CLASSES do
                if ClassEnabled(CANDIDATE_CLASSES[i], false, s, "player") then durAlone = false break end
            end
        end
    end
    if s.debuffShowAll == false and not durAlone then
        local matchOn, link = PlayerDebuffMatch(s)
        if matchOn then return { link } end
        return BuildChain("HARMFUL", false, s, "player")
    end
    local chain, negations = {}, {}
    local subCand, excludeDispelTypes, npOwned, anyOwned
    local function Checked(class)
        if class.buffOnly then return false end
        local neg = s.debuffNegClasses
        return neg ~= nil and neg[class.skey] == true
    end
    for i = 1, #TOKEN_CLASSES do
        local class = TOKEN_CLASSES[i]
        if Checked(class) then
            local tokens = { "HARMFUL", class.token }
            for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
            chain[#chain + 1] = { key = class.key .. "|" .. table.concat(tokens, ""),
                tokens = tokens, hidden = true }
            negations[#negations + 1] = class.neg or ("!" .. class.token)
        end
    end
    for i = 1, #CANDIDATE_CLASSES do
        local class = CANDIDATE_CLASSES[i]
        local cc = class.cand
        if Checked(class) and cc then
            local forward = cc.includeDispelTypes ~= nil or cc.isFromPlayerOrPlayerPet ~= nil
            if forward then
                local tokens = { "HARMFUL" }
                for n = 1, #negations do tokens[#tokens + 1] = negations[n] end
                chain[#chain + 1] = { key = class.key .. "|" .. table.concat(tokens, ""),
                    tokens = tokens, cand = cc, hidden = true }
                if cc.includeDispelTypes then excludeDispelTypes = MergeDispelTypes(excludeDispelTypes, cc.includeDispelTypes) end
                if cc.isFromPlayerOrPlayerPet == false then npOwned = true
                elseif cc.isFromPlayerOrPlayerPet == true then anyOwned = true end
            else
                subCand = subCand or {}
                for k, v in pairs(cc) do
                    if type(v) == "boolean" then subCand[k] = not v end
                end
            end
        end
    end
    local ex = {}
    for id in pairs(ALWAYS_HIDE_DEBUFFS) do ex[id] = true end
    if s.debuffHideExhaustion ~= false then
        for id in pairs(SATED_DEBUFFS) do ex[id] = true end
    end
    local cand = { excludeSpellIDs = ex }
    if subCand then
        for k, v in pairs(subCand) do cand[k] = v end
    end
    if excludeDispelTypes then cand.excludeDispelTypes = excludeDispelTypes end
    if npOwned then cand.isFromPlayerOrPlayerPet = true
    elseif anyOwned then cand.isFromPlayerOrPlayerPet = false end
    local allTokens = { "HARMFUL" }
    for n = 1, #negations do allTokens[#allTokens + 1] = negations[n] end
    chain[#chain + 1] = { key = "pdall|" .. table.concat(allTokens, "") .. "|" .. CandFP(cand),
        tokens = allTokens, cand = cand }
    return chain
end

-- Buff Tracked Auras on a friendly unit: the tracked buffs show on top of the
-- Buff Filter. An empty (show-all) chain already shows them; a narrowed one
-- gets the include links, at any duration. With One Icon per Spell on, a
-- show-all row becomes its explicit catch-all plus one-icon links (from any
-- caster, as the catch-all showed them). allAny: the chain is a show-all row
-- Has Duration made explicit, so its links ignore the MINE tags too.
local function BuffTrackAdd(chain, isBuff, unit, s, allAny)
    if isBuff and BuffTrack.Active(unit, s) then
        if #chain > 0 then
            AppendIncludeLinks(chain, s, unit, INC_BUFF, allAny)
        elseif OneIconOn(s, INC_BUFF) and AnyActive(s.buffInclude) then
            chain[1] = { key = "all", tokens = { "HELPFUL" } }
            AppendIncludeLinks(chain, s, unit, INC_BUFF, true)
        end
    end
    return chain
end

-- An element's chain. Has Duration (s.debuffHasDuration on every unit,
-- s.buffDurOnly on target/focus/boss -- its own key: the player's broad-mode
-- s.buffHasDuration, run inside PlayerBuffChain, can already sit copied on
-- those units) is an AND-modifier on every link that shows content:
-- Blizzard's candidate maxDuration check, which drops an aura when
-- `duration > maxDuration or duration == 0`, so math.huge drops only the
-- permanent ones. The container evaluates it and it is not identity-gated,
-- so it holds on any unit, friendly or hostile, secret or not. Hide-lane links
-- (they render nothing) and Tracked Auras include links (explicit always-show
-- spells) keep their payload. A narrowed link's key gains "|dur", so the
-- variant declares fresh and the plain one parks at 0.
local function ChainFor(unit, base, s)
    local isBuff = base == "HELPFUL"
    local chain
    if unit == "player" and isBuff then
        return PlayerBuffChain(s)
    elseif unit == "player" then
        chain = PlayerDebuffChain(s)
    else
        -- Only Tracked Auras on a friendly unit: the include links are the
        -- whole display, at any duration. An empty list sets chain.none, which
        -- skips the show-all fallback in ApplyGroupConfig.
        if isBuff and s.buffTrackedOnly == true and BuffTrack.Active(unit, s) then
            chain = {}
            AppendIncludeLinks(chain, s, unit, INC_BUFF)
            if #chain == 0 then chain.none = true end
            return chain
        end
        chain = BuildChain(base, isBuff, s, unit)
    end
    local dur
    if isBuff then dur = s.buffDurOnly == true else dur = s.debuffHasDuration == true end
    if not dur then return BuffTrackAdd(chain, isBuff, unit, s) end
    -- Non-player buffs with nothing shown or hidden run the plain show-all
    -- group (ApplyGroupConfig); narrowed, it becomes an explicit link.
    local showAll = isBuff and #chain == 0
    if showAll then
        chain[1] = { key = "all", tokens = { base } }
    end
    -- Show All's catch-all is what shows the Tracked Auras there (no include
    -- links); narrowed, they get one include link of their own, from any
    -- caster as the catch-all showed them, at any duration. One Icon per Spell
    -- already gave them their own links (NonPlayerDebuffChain).
    if not isBuff and unit ~= "player" and DebuffFilterMode(s) == "all" and HasActiveIncludes(s)
        and not OneIconOn(s, INC_DEBUFF) then
        local m = {}
        for id, v in pairs(s.debuffInclude) do
            if v then m[id] = true end
        end
        chain[#chain + 1] = { key = "incall|" .. CandFP({ includeSpellIDs = m }),
            tokens = { "HARMFUL" }, cand = { includeSpellIDs = m, excludeSpellIDs = {} }, inc = true }
    end
    for i = 1, #chain do
        local c = chain[i]
        if not (c.hidden or c.inc) then
            local cand = { maxDuration = math.huge }
            if c.cand then
                for k, v in pairs(c.cand) do cand[k] = v end
                if cand.maxDuration == nil then cand.maxDuration = math.huge end
            end
            chain[i] = { key = c.key .. "|dur", tokens = c.tokens, cand = cand, glow = c.glow, mine = c.mine,
                important = c.important, own = c.own }
        end
    end
    return BuffTrackAdd(chain, isBuff, unit, s, showAll)
end

local function ChainSignature(chain)
    local sig = {}
    for i = 1, #chain do sig[i] = chain[i].key end
    return table.concat(sig, ",")
end

-- [unitKey] = { frame, buffs, debuffs, dispel, sig = {buffs=,debuffs=} }.
-- Entries carry `building = true` while the deferred stepper is still
-- constructing them; every reload/refresh path skips building entries (the
-- stepper's final stage clears the flag and runs the first real reload).
local registry = {}
ns.UF_AuraRegistry = registry -- read only, by Click to Edit Anything (EllesmereUIOptions/ClickToEdit_Parts/UnitFrames_Parts.lua)

-- Units whose build job is queued but has not run its first atom (the entry is
-- born there): a repeat request in between queues nothing more (the mini frames' lazy
-- build is asked on every reload pass).
local buildQueued = {}

-- The pet swap watcher (UNIT_PET), held by the pet's reload; its Sync is
-- defined below RefreshUnit.
local PetSwap = {}

-- The PLAYER_LOGIN shell stash lived here until 68914 made container
-- creation combat-legal (/euit3 field PASS): builds now birth their own
-- shells inline wherever the job runs, combat included.

-- A mini frame's (pet, targettarget, focustarget) aura settings: a read-only
-- VIEW over two live tables, nothing is copied into the profile. Placement, size
-- (Cropped Icons included: it sets the icon height) and the Location switches
-- are the frame's own; the aura look
-- comes from the frame its Copy Auras From names (ns.UF_MiniAuraTables); every
-- other key reads nil, so the frame keeps the runtime defaults for content
-- (every buff and debuff, Sated hidden, no Tracked Auras, no Purgeable Buff
-- Glow, no merge with the debuffs, no cast bar reserve) whatever either table
-- holds. Values per key:
--   1 = the mini frame's own key, 2 = the source frame's key, 3 = the source frame's
--   key unless that frame is the player (the player frame never shows it),
--   4 = the source frame's key only when that frame is the player (only the
--   player frame shows it).
-- A key the aura code newly reads for every unit lands here too, or a mini
-- frame reads nil for it.
local MINI_AURA_KEYS = {
    showBuffs = 1, buffAnchor = 1, debuffAnchor = 1,
    buffSize = 1, debuffSize = 1, buffGrowth = 1, debuffGrowth = 1,
    maxBuffs = 1, maxDebuffs = 1, buffMaxPerRow = 1, debuffMaxPerRow = 1,
    buffOffsetX = 1, buffOffsetY = 1, debuffOffsetX = 1, debuffOffsetY = 1,
    buffSpacingX = 1, buffSpacingY = 1, debuffSpacingX = 1, debuffSpacingY = 1,
    buffCropIcons = 1, debuffCropIcons = 1, buffCropPercent = 1, debuffCropPercent = 1,
    -- Show Tooltip For > Main Frames Auras writes it on the mini frames too.
    showAuraTooltips = 1,
    buffIconZoom = 2, debuffIconZoom = 2,
    auraBorderR = 2, auraBorderG = 2, auraBorderB = 2, auraBorderA = 2,
    auraBorderSize = 2, auraBorderSizePx = 2, auraBorderCornerRadius = 2, auraBorderTexture = 2,
    auraBorderTextureOffset = 2, auraBorderTextureOffsetY = 2,
    auraBorderTextureShiftX = 2, auraBorderTextureShiftY = 2,
    auraBorderBehind = 2, auraBorderBehindUnitFrame = 2, auraBorderDispelTextured = 2,
    debuffDispelBorder = 2, buffDispelBorder = 3,
    buffShowCooldownText = 2, buffCooldownTextSize = 2, buffCooldownTextPrecision = 2,
    buffCooldownTextColor = 2, buffCooldownTextOffsetX = 2, buffCooldownTextOffsetY = 2,
    buffStackTextSize = 2, buffStackTextColor = 2, buffStackTextPosition = 2,
    buffStackTextOffsetX = 2, buffStackTextOffsetY = 2,
    debuffShowCooldownText = 2, debuffCooldownTextSize = 2, debuffCooldownTextPrecision = 2,
    debuffCooldownTextColor = 2, debuffCooldownTextOffsetX = 2, debuffCooldownTextOffsetY = 2,
    debuffStackTextSize = 2, debuffStackTextColor = 2, debuffStackTextPosition = 2,
    debuffStackTextOffsetX = 2, debuffStackTextOffsetY = 2,
    debuffDispelUsePalette = 4,
}
local function NewMiniView()
    local live = { own = nil, src = nil, player = false }
    live.view = setmetatable({}, {
        __index = function(_, k)
            local c = MINI_AURA_KEYS[k]
            if c == 1 then return live.own[k] end
            if c == 2 or (c == 3 and not live.player) or (c == 4 and live.player) then
                return live.src[k]
            end
            return nil
        end,
        -- Read-only: the runtime writes only the player's table (EnsurePlayerAuraLanes).
        __newindex = function() end,
    })
    return live
end
local MINI_VIEWS = { pet = NewMiniView(), targettarget = NewMiniView(), focustarget = NewMiniView() }
-- Points the view at the current tables (a profile switch, import or layer
-- paint can replace either one) and returns it.
local function MiniAuraSettings(unit)
    local own, src, srcKey = ns.UF_MiniAuraTables(unit)
    if not (own and src) then return nil end
    local live = MINI_VIEWS[unit]
    live.own, live.src, live.player = own, src, srcKey == "player"
    return live.view
end

local function SettingsFor(unit)
    if MINI_VIEWS[unit] then return MiniAuraSettings(unit) end
    if ns.UF_GetSettings then return ns.UF_GetSettings(unit) end
    local db = ns.db
    if not db then return nil end
    local key = unit:match("^boss%d+$") and "boss" or unit
    return db.profile[key]
end
-- What the containers read for a unit (a mini frame's view, another unit's own
-- table): the mini frames' lazy build and the options preview read the same.
ns.UF_AuraSettings = SettingsFor

-- Anchor/growth tables: initial anchor, frame point + offset direction, and
-- the growth pair per anchor position.
local ANCHOR_IA = {
    topleft = "BOTTOMLEFT", topright = "BOTTOMRIGHT",
    bottomleft = "TOPLEFT", bottomright = "TOPRIGHT",
    left = "RIGHT", right = "LEFT",
}
local ANCHOR_FP = {
    topleft = { "TOPLEFT", 0, 1 }, topright = { "TOPRIGHT", 0, 1 },
    bottomleft = { "BOTTOMLEFT", 0, -1 }, bottomright = { "BOTTOMRIGHT", 0, -1 },
    left = { "LEFT", -1, 0 }, right = { "RIGHT", 1, 0 },
}
local AUTO_GROWTH = {
    topleft = { "RIGHT", "UP" }, topright = { "LEFT", "UP" },
    bottomleft = { "RIGHT", "DOWN" }, bottomright = { "LEFT", "DOWN" },
    left = { "LEFT", "DOWN" }, right = { "RIGHT", "DOWN" },
}
local EXPLICIT_GROWTH = {
    right = { "RIGHT", "UP" }, left = { "LEFT", "UP" },
    up = { "RIGHT", "UP" }, down = { "RIGHT", "DOWN" },
}

local function ResolveLayout(anchor, growth)
    anchor = anchor or "topleft"
    local ia = ANCHOR_IA[anchor] or "BOTTOMLEFT"
    local fp = ANCHOR_FP[anchor] or ANCHOR_FP.topleft
    local g
    if growth and growth ~= "auto" then g = EXPLICIT_GROWTH[growth] end
    g = g or AUTO_GROWTH[anchor] or AUTO_GROWTH.topleft
    return ia, fp[1], fp[2], fp[3], g[1], g[2]
end

-- One merged stack (non-boss), named by the element that leads it:
--   "buffs"   Anchor Buffs with Debuffs: buffs are the debuff stack's first
--             rows (debuffAnchorBuffs, while Debuff Display has a spot).
--   "debuffs" Anchor Debuffs with Buffs: debuffs are the buff stack's first
--             rows (buffAnchorDebuffs, while Buff Display has a spot).
-- nil = two stacks. The leader adopts the anchor, growth and offsets of the
-- other element (the owner) and keeps its own size and spacing; the owner's
-- container rides the leader's far edge, the owner's Spacing Y apart. A
-- profile holding both flags merges the first way. The options' Display
-- dropdowns read the same answer (ns.UF_AuraMergeLead).
local function MergeLead(unit, s)
    if unit:match("^boss") then return nil end
    if s.debuffAnchorBuffs == true and (s.debuffAnchor or "none") ~= "none" then return "buffs" end
    if s.buffAnchorDebuffs == true and s.showBuffs ~= false
        and (s.buffAnchor or "topleft") ~= "none" then return "debuffs" end
    return nil
end
ns.UF_AuraMergeLead = MergeLead

-- A merged stack whose rows grow away from the frame: the leading cells carry
-- the owner's row gap + the engine's 1-unit empty floor, so no leading auras =
-- no gap. 0 = off (also when a negative gap outweighs the floor: the rows then
-- keep their size). Second return: the leading element (MergeLead).
local function MergeSlack(unit, s)
    local lead = MergeLead(unit, s)
    if not lead then return 0, nil end
    local a, g, spY
    if lead == "buffs" then
        a, g, spY = s.debuffAnchor or "none", s.debuffGrowth, s.debuffSpacingY
    else
        a, g, spY = s.buffAnchor or "topleft", s.buffGrowth, s.buffSpacingY
    end
    local gY = select(6, ResolveLayout(a, g))
    local top = (a == "topleft" or a == "topright")
    local bottom = (a == "bottomleft" or a == "bottomright")
    if not ((top and gY == "UP") or (bottom and gY == "DOWN")) then return 0, lead end
    local slack = EllesmereUI.PP.FromPixels(spY or 1) + 1
    return slack > 0 and slack or 0, lead
end

-- Column cap from the growth SETTING string: a per-row cap below maxCount
-- wins; explicit vertical growth = one column; anything else = Max Per Row,
-- or maxCount while it is unset (what its slider shows). Never unlimited:
-- Max Count caps each group, not the container, so several active groups
-- (filters, the Purgeable Glow split, Max Important) would otherwise
-- stretch one row past it.
-- rowMax = Max Count; maxCount may be Max Important instead (ApplyGroupConfig).
-- Second return: true when the cap is a single row (not a grid or a column).
local function ResolveColumns(growth, maxCount, maxPerRow, rowMax)
    if maxPerRow and maxPerRow >= 1 and maxPerRow < maxCount then return maxPerRow, false end
    if growth == "up" or growth == "down" then return 1, false end
    if maxPerRow and maxPerRow >= 1 then return maxPerRow, true end
    return rowMax, true
end

local FLOWDIR = { RIGHT = nil, LEFT = nil, UP = nil, DOWN = nil } -- filled on first use
local function FlowDir(token)
    if FLOWDIR.RIGHT == nil then
        FLOWDIR.RIGHT = AnchorUtil.FlowDirection.Right
        FLOWDIR.LEFT = AnchorUtil.FlowDirection.Left
        FLOWDIR.UP = AnchorUtil.FlowDirection.Up
        FLOWDIR.DOWN = AnchorUtil.FlowDirection.Down
    end
    return FLOWDIR[token]
end

-- zoom (optional) overrides the default AURA_ZOOM crop; per-unit/per-category
-- Icon Zoom values flow in here, defaulting to AURA_ZOOM so unset = unchanged.
local function CropCoords(cropped, w, h, zoom)
    local z = zoom or AURA_ZOOM
    if cropped and w and h and w > 0 then
        local uSpan = 1 - 2 * z
        local vSpan = uSpan * (h / w)
        local v0 = 0.5 - vSpan / 2
        return { z, 1 - z, v0, 1 - v0 }
    end
    return { z, 1 - z, z, 1 - z }
end

local STACK_POINTS = {
    bottomright = { "BOTTOMRIGHT", -1 }, bottomleft = { "BOTTOMLEFT", 1 },
    topright = { "TOPRIGHT", -1 }, topleft = { "TOPLEFT", 1 },
    center = { "CENTER", 0 },
}

local function CK(c)
    if not c then return "-" end
    return string.format("%.3f,%.3f,%.3f",
        c.r or c[1] or 0, c.g or c[2] or 0, c.b or c[3] or 0)
end

-- Module text pass: fonts through the shared icon-text pipeline (outline slug
-- rules live there), duration text centered like cooldown countdown text.
-- Restyles hit every registered button, so SetFont is change-guarded (it
-- costs real time even with identical values; font key = path|size, so an
-- outline-only module font change slips until a size touch -- accepted,
-- same as the RF pass). The duration string is ALWAYS fonted, hidden or
-- not: the engine SetText()s every registered duration string on display
-- updates, and an unfonted FontString hard-errors inside that engine call
-- (visibility is handled by AuraKit via SetShown). Text color is likewise
-- change-guarded via CK() fingerprints (d.ufDurColor/d.ufStackColor) --
-- SetTextColor costs real time too, same reasoning as the font guard above.
local function ApplyUFText(button, d, style)
    if style.auraBorderAboveEffects or d.ufBorderAboveEffects then
        -- Only owned art/text hosts move; the restricted button is untouched.
        -- Stock styles hide the border instead of restoring its level.
        local level = d.borderHost:GetFrameLevel()
        if style.auraBorderAboveEffects then
            d.ufBorderBaseLevel = level
            level = math.max(level, (d.buttonFrameLevel or 1) + 20)
            d.borderHost:SetFrameLevel(level)
        else
            if not style.border and d.ufBorderBaseLevel then
                level = d.ufBorderBaseLevel
                d.borderHost:SetFrameLevel(level)
            end
            d.ufBorderBaseLevel = nil
        end
        d.dispelHolder:SetFrameLevel(level + 4)
        d.stackCarrier:SetFrameLevel(level + 5)
        d.akDispelLvl = level
        d.ufBorderAboveEffects = style.auraBorderAboveEffects or nil
    end
    local path = style.fontPath or FALLBACK_FONT
    if d.duration then
        local fontKey = path .. "|" .. (style.cdTextSize or 10)
        if d.ufDurFont ~= fontKey then
            d.ufDurFont = fontKey
            EllesmereUI.ApplyIconTextFont(d.duration, path, style.cdTextSize or 10, "unitFrames")
        end
        local c = style.cdTextColor
        local cKey = CK(c)
        if d.ufDurColor ~= cKey then
            d.ufDurColor = cKey
            d.duration:SetTextColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
        end
        -- Anchor change-guarded (stamp AFTER the calls): SetPoint with the
        -- button as the relative frame is policed by the 12.1 button access
        -- restriction while auras are secret; unchanged offsets must make
        -- zero button-involving calls so restyles stay live in-instance.
        local aKey = (style.cdOffX or 0) .. "|" .. (style.cdOffY or 0)
        if d.ufDurAnchor ~= aKey then
            d.duration:ClearAllPoints()
            d.duration:SetPoint("CENTER", button, "CENTER", style.cdOffX or 0, style.cdOffY or 0)
            d.ufDurAnchor = aKey
        end
        -- Duration formatter options are registered once when an AuraKit button
        -- is created. Re-register when the user changes the precision threshold;
        -- a normal style restyle alone does not change the engine binding.
        -- SAME stamp key + shape as MakeInitializer's creation write ("b" --
        -- UF styles never set durationShowSeconds -- plus the threshold), so
        -- untouched configs compare equal to the creation stamp and never
        -- rebind: zero cost while the feature is off.
        local wantFmt = "b" .. tostring(style.durationPrecisionThreshold or 0)
        if d.durationFmtS ~= wantFmt then
            local AK = EllesmereUI.AuraKit
            local opts = AK.BuildDurationTextOpts(
                AK.GetDurationFormatter(nil, style.durationPrecisionThreshold))
            local ok = AK.SetDurationTextSafe(button, d.duration, opts)
            if ok then d.durationFmtS = wantFmt end
        end
    end
    if d.stack then
        local fontKey = path .. "|" .. (style.stackSize or 14)
        if d.ufStackFont ~= fontKey then
            d.ufStackFont = fontKey
            EllesmereUI.ApplyIconTextFont(d.stack, path, style.stackSize or 14, "unitFrames")
        end
        local c = style.stackColor
        local cKey = CK(c)
        if d.ufStackColor ~= cKey then
            d.ufStackColor = cKey
            d.stack:SetTextColor(c and c.r or 1, c and c.g or 1, c and c.b or 1)
        end
        local sp = STACK_POINTS[style.stackPos or "bottomright"] or STACK_POINTS.bottomright
        local sKey = sp[1] .. "|" .. (sp[2] + (style.stackOffX or 0)) .. "|" .. (style.stackOffY or 0)
        if d.ufStackAnchor ~= sKey then
            d.stack:ClearAllPoints()
            d.stack:SetPoint(sp[1], button, sp[1], sp[2] + (style.stackOffX or 0), style.stackOffY or 0)
            d.ufStackAnchor = sKey
        end
    end
end

local function StyleKey(unit, base)
    return "uf:" .. unit .. ":" .. base
end

-- Settings fingerprints (same discipline as the RF containers file): every
-- engine setter is a dirty mark that costs real engine work even when the
-- value is unchanged, and a restyle touches every pre-created button of the
-- style (10-button engine batches per group add up fast). Reload paths
-- fingerprint what each pass reads and skip the work whose inputs did not
-- change. Numbers round to 2 decimals: scaled values carry float noise.
local ufFP = {}

local function FP(...)
    local n = select("#", ...)
    local t = {}
    for i = 1, n do
        local v = select(i, ...)
        if type(v) == "number" then
            t[i] = string.format("%.2f", v)
        else
            t[i] = tostring(v)
        end
    end
    return table.concat(t, "|")
end

-- Fingerprint of a BUILT style table (BuildStyle is a pure function of the settings, so
-- hashing its scalar output covers every input, including the boss-simple sizing and
-- scale). Constant cooldown/cancel fields are omitted; every user-configurable border
-- scalar must participate so layer-only edits schedule an immediate AuraKit restyle.
local function StyleTableFP(st, font)
    local tc = st.texCoord
    local b = st.border
    return FP(font, st.width, st.height, tc[1], tc[2], tc[3], tc[4],
        st.hideDurationText, st.durationPrecisionThreshold, st.cdTextSize, CK(st.cdTextColor), st.cdOffX, st.cdOffY,
        st.stackSize, CK(st.stackColor), st.stackPos, st.stackOffX, st.stackOffY,
        b and b.texture, b and b.size, b and b.cornerRadius, b and b.edgePx, b and b[1], b and b[2], b and b[3], b and b[4],
        b and b.offsetX, b and b.offsetY, b and b.shiftX, b and b.shiftY,
        b and b.behind, b and b.behindUnitFrame, b and b.unitFrameLevel,
        st.auraBorderAboveEffects,
        st.noTooltips, st.blizzBorder, st.dispelBorder,
        -- Textured Dispel Ring (the ring's art key) and Use Dispel Colors (the
        -- palette fingerprint the color map was built from).
        st.dispelBorderTexture, st.dispelColorFP)
end

-- Declares one chain group and records it in the element's declared-set
-- registry (one group per chain key; containers are never swapped -- the
-- ever-used set accumulates, inactive groups sit at count 0, and the config
-- pass re-sets each active group's filter string). Used at creation and by
-- the additive reload path (AddAuraGroup on an existing container is
-- combat-legal -- probe T1/T1b).
local function DeclareElementGroup(container, declared, styleKey, key, tokens, cand)
    -- A declaration cut short after the engine registered the group (the
    -- client watchdog) left it unrecorded here: record it rather than add it
    -- again (a duplicate key asserts). The cut can also skip storing its
    -- layout, which the config pass sets on every active group.
    if container:HasAuraGroup(key) then
        declared[key] = { cand = cand or false }
        return
    end
    AK.AddGroupToContainer(container, {
        key = key, filter = tokens, maxFrameCount = 0, style = styleKey,
        -- Candidates ride the declaration too: chain keys that embed a candidate
        -- fingerprint bring a changed payload here as a fresh variant, and the
        -- config pass live-sets candidates on top (the shared debuff excludes).
        candidateFilters = cand or nil,
    })
    declared[key] = { cand = cand or false }
end

-- Explicit either/or (never `cond and a or b`: a falsy setting must not fall
-- through to the other element's key).
local function Pick(isBuff, a, b)
    if isBuff then return a end
    return b
end

-- Boss "simple" side display: returns whether it is on and which side.
local function BossSimple(unit, base, s)
    if not unit:match("^boss") then return false, "none" end
    local mode
    if base == "HELPFUL" then
        mode = ns.GetBossSimpleBuffMode and ns.GetBossSimpleBuffMode(s) or "none"
    else
        mode = ns.GetBossSimpleDebuffMode and ns.GetBossSimpleDebuffMode(s) or "none"
    end
    return mode ~= "none", mode
end

-- Whether one element of a unit shows: buffs unless Buff Display is None,
-- or while a boss Simple Buff Display or Anchor Buffs with Debuffs renders
-- them; debuffs while Debuff Display is not None or a boss Simple Debuff
-- Display or Anchor Debuffs with Buffs renders them. The one test the build
-- stepper, the reload's group declaration and the config pass share: an
-- element that is off declares no groups (each is an eager engine batch)
-- until a reload sees it on.
local function SideOn(unit, base, s)
    if base == "HELPFUL" then
        if s.showBuffs ~= false or BossSimple(unit, base, s) then return true end
        return MergeLead(unit, s) == "buffs"
    end
    if (s.debuffAnchor or "none") ~= "none" or BossSimple(unit, base, s) then return true end
    return MergeLead(unit, s) == "debuffs"
end
ns.UF_AuraSideOn = SideOn

-- Player weapon enchant cells (AnchorContainer declares them): they flow
-- ahead of the buffs in the same row, so a capped row widens by the cells
-- showing (only duration-bearing ones, hidePermanent). Equipment state, not
-- aura data: no secret values, in restricted combat either.
local WeaponCells = {}

-- On = the buff row is in a broad mode, which declares the cells.
function WeaponCells.On(unit, base, s)
    return unit == "player" and base == "HELPFUL" and SideOn(unit, base, s)
        and (s.buffShowAll ~= false or s.buffHasDuration == true)
end

-- Shown = the cells render on the player buff row: the engine cannot
-- undeclare them, so once declared (AnchorContainer stamps the container)
-- they stay after a switch out of the broad modes until the next /reload.
function WeaponCells.Shown(unit, base, s)
    if WeaponCells.On(unit, base, s) then return true end
    local entry = registry.player
    return unit == "player" and base == "HELPFUL" and WeaponCells.declared ~= nil
        and entry ~= nil and entry.buffs == WeaponCells.declared and SideOn(unit, base, s)
end

-- Player Aura Bars' count (all three slots: AK declares them all here).
function WeaponCells.Count()
    return ns.PAB_ActiveEnchantCount and ns.PAB_ActiveEnchantCount(3) or 0
end

-- Registered only while the cells are on; the count is change-guarded
-- (WEAPON_ENCHANT_CHANGED also fires for charge ticks). The count rides the
-- player buff fingerprint, so the reload re-runs only that config pass.
-- n = the current count when the caller already has it.
function WeaponCells.Sync(want, n)
    local f = WeaponCells.frame
    if want then
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", function()
                local entry = registry.player
                -- Player frame no longer ours (source switched away without a
                -- /reload): nothing to widen, stop listening.
                if not (entry and entry.frame)
                    or (ns.GetUnitFrameSource and ns.GetUnitFrameSource("player") ~= "eui") then
                    WeaponCells.Sync(false)
                    return
                end
                local n = WeaponCells.Count()
                if n == WeaponCells.last then return end
                WeaponCells.last = n
                if ns.UF_ReloadAuraContainers then
                    ns.UF_ReloadAuraContainers(entry.frame, "player")
                end
            end)
            WeaponCells.frame = f
        end
        WeaponCells.last = n or WeaponCells.Count()
        f:RegisterEvent("WEAPON_ENCHANT_CHANGED")
        f:RegisterEvent("WEAPON_SLOT_CHANGED")
    elseif f then
        f:UnregisterAllEvents()
        WeaponCells.last = nil
    end
end

-- Element pixel size; boss simple mode matches the frame's bar-stack height.
-- own: the Larger Own Debuffs size (OwnBig) instead of Debuff Size.
local function ElementSize(unit, base, s, own)
    local isBuff = (base == "HELPFUL")
    local size = Pick(isBuff, s.buffSize, s.debuffSize) or 22
    if own then size = OwnBig.Size(s) end
    local simpleOn = BossSimple(unit, base, s)
    local PP = EllesmereUI.PP
    local m = PP.mult or 1
    if simpleOn then
        local powerPos = s.powerPosition or "below"
        local powerH = 0
        if powerPos == "below" or powerPos == "above" then powerH = s.powerHeight or 0 end
        size = PP.Scale((s.healthHeight or 0) + powerH)
    elseif m ~= 1 then
        -- Whole physical pixels (nearest, as Player Aura Bars): AuraKit's border
        -- strips skip pixel snapping while the icon texture snaps, so a
        -- fractional far edge leaves the border off the icon at a
        -- non-pixel-perfect scale.
        size = PP.FromPixels(PP.ToPixels(size))
    end
    -- Cropped Icons: (1 - 2 x Adjust Crop) of the width tall, in whole
    -- physical pixels (unset = 10%, the 80% tall icon).
    local cropped = (not simpleOn) and Pick(isBuff, s.buffCropIcons, s.debuffCropIcons)
    local h = size
    if cropped then
        h = math.floor(size / m * EllesmereUI.CropFactor(Pick(isBuff, s.buffCropPercent, s.debuffCropPercent)) + 0.5) * m
    end
    return size, h, cropped
end

-- Use Dispel Colors (player debuffs): the Dispel Colors palette as the engine's
-- customDispelColorMap plus its fingerprint. Assigned below the dispel slot table
-- it reads.
local PlayerDispelPalette

local function BuildStyle(unit, base, s, unitFrame, own)
    local isBuff = (base == "HELPFUL")
    local size, h, cropped = ElementSize(unit, base, s, own)
    local p = Pick(isBuff, "buff", "debuff")

    -- Boss simple side displays read their own cooldown-text keys; the duration
    -- offsets fall back to the regular ones while unset (ns.GetBossSimpleCdTextOffset).
    local simpleOn = BossSimple(unit, base, s)
    local showCdKey, cdSizeKey = p .. "ShowCooldownText", p .. "CooldownTextSize"
    local cdSizeDefault = 10
    local cdOffX, cdOffY
    if simpleOn then
        local cap = (p:gsub("^%l", string.upper))
        showCdKey = "simple" .. cap .. "ShowCooldownText"
        cdSizeKey = "simple" .. cap .. "CooldownTextSize"
        cdSizeDefault = 14
        cdOffX, cdOffY = ns.GetBossSimpleCdTextOffset(s, isBuff)
    else
        cdOffX, cdOffY = s[p .. "CooldownTextOffsetX"] or 0, s[p .. "CooldownTextOffsetY"] or 0
    end

    -- Blizzard Style: buffs borderless like the stock frames, debuffs on the
    -- engine-stamped stock dispel border (AuraKit blizzBorder); no EUI ring.
    local blizz = ns.UF_Blizz and ns.UF_Blizz() or false
    local border, dispel, blizzBorder, dispelTex, dcMap, dcFP
    if blizz then
        if not isBuff then dispel = true; blizzBorder = true end
    else
        border = {
            s.auraBorderR or 0, s.auraBorderG or 0, s.auraBorderB or 0, s.auraBorderA or 1,
            size = s.auraBorderSize or 1,
            cornerRadius = s.auraBorderCornerRadius,
            texture = s.auraBorderTexture or "solid",
            -- Exact size (nil = the legacy step path); a pure function of the three
            -- keys, so the built-style fingerprint above covers it.
            edgePx = EllesmereUI.BorderPx(s.auraBorderSizePx, s.auraBorderSize or 1, s.auraBorderTexture or "solid"),
            offsetX = s.auraBorderTextureOffset,
            offsetY = s.auraBorderTextureOffsetY,
            shiftX = s.auraBorderTextureShiftX,
            shiftY = s.auraBorderTextureShiftY,
            behind = s.auraBorderBehind,
            behindUnitFrame = s.auraBorderBehindUnitFrame,
            unitFrameLevel = unitFrame and unitFrame:GetFrameLevel() or 1,
        }
        -- Dispel-type border recolor (per-unit debuffDispelBorder): the engine
        -- shows the ring only on typed (dispellable) debuffs and tints it per
        -- dispel type, in its own colors or, with the player's Use Dispel
        -- Colors, in the Dispel Colors palette handed over as
        -- customDispelColorMap (below). No aura data is read either way.
        dispel = (not isBuff and s.debuffDispelBorder) and true or nil
        -- Buffs on target/focus/boss (opt-in): the same engine ring, tinted by
        -- the buff's dispel type (Magic blue). Untyped buffs get no ring.
        if isBuff and unit ~= "player" and s.buffDispelBorder == true then
            dispel = true
        end
        -- Textured Dispel Ring (per-unit, player/target/focus): AuraKit draws the ring
        -- in the aura border's own art on the aura border's geometry (style.border)
        -- instead of flat strips, and keeps the strips by itself for a size-0 border.
        if dispel and s.auraBorderDispelTextured == true
            and border.texture ~= "solid" and border.texture ~= "" then
            dispelTex = border.texture
        end
        -- Use Dispel Colors: the player's rings, and a mini frame's while it copies
        -- the player frame's aura look (its view hands the key on only then).
        if dispel and not isBuff and (unit == "player" or MINI_VIEWS[unit]) and s.debuffDispelUsePalette == true then
            dcMap, dcFP = PlayerDispelPalette()
        end
    end

    return {
        width = size,
        height = h,
        -- Blizzard Style: zoom 0 -- the stock frames draw the whole icon, and
        -- the icon art's own dark edge is the border a stock buff shows.
        texCoord = CropCoords(cropped, size, h, blizz and 0 or Pick(isBuff, s.buffIconZoom, s.debuffIconZoom)),
        border = border,
        blizzBorder = blizzBorder,
        -- Weapon enchant buttons mirror this style: the stock purple ring.
        blizzEnchant = blizz or nil,
        cooldownReverse = true,
        cooldownDrawEdge = false,
        noDefaultFonts = true,
        hideDurationText = not s[showCdKey],
        durationPrecisionThreshold = tonumber(s[p .. "CooldownTextPrecision"]),
        cdTextSize = s[cdSizeKey] or cdSizeDefault,
        cdTextColor = s[p .. "CooldownTextColor"],
        cdOffX = cdOffX,
        cdOffY = cdOffY,
        stackSize = s[p .. "StackTextSize"] or 14,
        stackColor = s[p .. "StackTextColor"],
        stackPos = s[p .. "StackTextPosition"],
        stackOffX = s[p .. "StackTextOffsetX"] or 0,
        stackOffY = s[p .. "StackTextOffsetY"] or 0,
        cancelButtons = (unit == "player" and isBuff) and "RightButtonUp" or nil,
        -- Show Tooltip For -> Buffs & Debuffs (per-unit, default on). Motion
        -- goes off with the tooltips; clicks (player buff cancel) unaffected.
        noTooltips = (s.showAuraTooltips == false) or nil,
        dispelBorder = dispel,
        dispelHelpful = (isBuff and dispel) or nil,
        dispelBorderTexture = dispelTex,
        dispelColorMap = dcMap,
        dispelColorFP = dcFP,
        -- Resolved once per (fingerprint-gated) style rebuild instead of on
        -- every ApplyUFText call -- GetFontPath's result only changes when
        -- font settings change, which already forces a fresh style table.
        fontPath = (EllesmereUI.GetFontPath("unitFrames")) or FALLBACK_FONT,
        auraBorderAboveEffects = s.auraBorderAboveEffects == true and unit:match("^boss")
            and ns.UF_BossAuraBorderAboveEffects(s) or nil,
        applyExtra = ApplyUFText,
    }
end

-- Purgeable Buff Glow style: the buff element's style plus the glow, on its
-- own key so only the purgeable groups wear it. Every button of those groups
-- is purgeable by construction, so the glow rides the button's own
-- visibility -- no per-aura read, identical in and out of restricted content.
function PurgeGlow.StyleKey(unit)
    return StyleKey(unit, "HELPFUL") .. ":glow"
end

-- The glow families the menu offers: Pixel, the flipbooks and Blizzard Border.
PurgeGlow.NEED = { ants = true, flip = true, stealable = true }

function PurgeGlow.Extra(button, d, style)
    ApplyUFText(button, d, style)
    if not style.purgeSpec then return end
    local Glows = EllesmereUI.Glows
    local host = d.ufPurgeGlow
    if not host then
        -- The first call runs inside initializeFrame, the button's one legal
        -- window for parenting a new frame to it. Just below the text carrier.
        host = CreateFrame("Frame", nil, button)
        host:SetAllPoints(button)
        if style.auraBorderAboveEffects then
            host:SetFrameLevel(d.cooldown:GetFrameLevel() + 5)
        elseif d.stackCarrier then
            host:SetFrameLevel(d.stackCarrier:GetFrameLevel() - 1)
        else
            host:SetFrameLevel(button:GetFrameLevel() + 1)
        end
        host:EnableMouse(false)
        d.ufPurgeGlow = host
        Glows.PrewarmEngineHost(host, style.width, style.height, PurgeGlow.NEED)
    end
    -- Bound once: the button runs the glow's animations itself (12.1.5),
    -- Blizzard playing them while it shows a buff and stopping them when it
    -- has none. false where the button cannot (no API).
    if d.ufPurgeBound == nil then d.ufPurgeBound = Glows.BindEngineHost(host, button, d) end
    -- C-side animations only (engine-button subtree); Blizzard Border
    -- (static stealable art) renders through the same call. Bound, every
    -- button carries the glow. Unbound (no API), the animations play while
    -- hidden too, so only buttons the group can ever show run one.
    if d.ufPurgeBound or EllesmereUI.AuraKit.ButtonCanShow(button) then
        Glows.StartSpecGlow(host, style.purgeSpec, style.width, style.height, "engine")
    elseif host._euiGlowActive then
        Glows.StopGlow(host)
    end
end

-- Unset color = "default" mode: the suite's default look (gold).
function PurgeGlow.Spec(s)
    local c = s.buffPurgeGlowColor
    local mode = s.buffPurgeGlowColorMode or (c and "custom" or "default")
    local bgc = s.buffPurgeGlowBackgroundColor
    local spec = {
        style = s.buffPurgeGlow,
        lines = s.buffPurgeGlowLines, thickness = s.buffPurgeGlowThickness,
        speed = s.buffPurgeGlowSpeed,
        bg = s.buffPurgeGlowBackground == true or nil,
        bgR = bgc and bgc.r, bgG = bgc and bgc.g, bgB = bgc and bgc.b,
    }
    spec.r, spec.g, spec.b = EllesmereUI.Glows.ResolveColor(mode, c and c.r, c and c.g, c and c.b)
    -- Class mode: the palette color this spec (and Register's print) holds,
    -- for the colors-changed hook below the reload.
    if mode == "class" then PurgeGlow.ccR, PurgeGlow.ccG, PurgeGlow.ccB = spec.r, spec.g, spec.b end
    return spec
end
ns.UF_PurgeGlowSpec = PurgeGlow.Spec

-- Registers (and restyles on a fingerprint change) the glow style while the
-- glow is on. Runs before any glow group is declared: initializeFrame
-- consumes the style for the pre-created button batch.
function PurgeGlow.Register(unit, s, frame, font)
    if not PurgeGlow.On(unit, s) then return end
    local key = PurgeGlow.StyleKey(unit)
    local style = BuildStyle(unit, "HELPFUL", s, frame)
    local sp = PurgeGlow.Spec(s)
    style.purgeSpec = sp
    style.applyExtra = PurgeGlow.Extra
    local v = StyleTableFP(style, font) .. "|" .. FP(sp.style, sp.r, sp.g, sp.b, sp.lines,
        sp.thickness, sp.speed, sp.bg, sp.bgR, sp.bgG, sp.bgB)
    local st = ufFP[key]
    if not st then st = {}; ufFP[key] = st end
    if st.style ~= v then
        st.style = v
        AK.styles[key] = style
        AK.RestyleSoon(key)
    end
end

-- Larger Own Debuffs style; registered before any own group is declared.
function OwnBig.StyleKey(unit)
    return StyleKey(unit, "HARMFUL") .. OwnBig.SUFFIX
end

function OwnBig.Register(unit, s, frame, font)
    if not OwnBig.On(unit, s) then return end
    local key = OwnBig.StyleKey(unit)
    local style = BuildStyle(unit, "HARMFUL", s, frame, true)
    local v = StyleTableFP(style, font)
    local st = ufFP[key]
    if not st then st = {}; ufFP[key] = st end
    if st.style ~= v then
        st.style = v
        AK.styles[key] = style
        AK.RestyleSoon(key)
    end
end

-- Does the unit's cast bar occupy the strip directly below the frame -- the
-- space a bottom-anchored aura stack would otherwise take? Answered from LIVE
-- GEOMETRY, not from "has the user ever moved it": a bar that was free-moved in
-- unlock mode but still parks under its frame (the common case) keeps the
-- reserve, and only a bar genuinely somewhere else drops it.
--
-- The previous rule read ns.db, which is assigned one frame LATER than every
-- other input here (SetupOptionsPanel runs off C_Timer.After(0), while the
-- settings come from ns.UF_GetSettings, live since frame creation). Whether the
-- deferred container build landed before or after that frame decided the answer,
-- so the reserve differed between a cold login and a /reload with identical
-- saved data.
--
-- Fails toward KEEPING the reserve: no frame, no bounds yet (pre-layout) or a
-- unit with no movable cast bar of its own (boss) all answer true, which is what
-- the bottom-anchor path did before. The saved cast bar position lands on the
-- unlock system's deferred pass, so the settle timers further down re-run this
-- once the bar is actually where the user put it.
local CB_STRIP_SLACK = 8 -- physical pixels of tolerance on the strip's edges
local CB_FRAME_NAMES = {
    player = "EllesmereUIUnitFrames_Player",
    target = "EllesmereUIUnitFrames_Target",
    focus  = "EllesmereUIUnitFrames_Focus",
}
local function CastbarBelowFrame(unit, frame)
    if not CB_FRAME_NAMES[unit] then return true end
    frame = frame or _G[CB_FRAME_NAMES[unit]]
    local vb = 0
    if ns.UF_Blizz and ns.UF_Blizz() then
        -- Blizzard Style: the bar hangs off the frame's aura block (an engine
        -- anchor whose edges are secret values under aura restriction, so no
        -- Lua compare may touch them) and the bottom stacks reserve nothing
        -- for it, so the strip test is moot: report it below the frame without
        -- reading it. Without the layout aspect (ns.UF_LayoutAspectOK) the bar
        -- rests on the visible art's bottom instead, so the strip is measured
        -- from there.
        if ns.UF_LayoutAspectOK and ns.UF_LayoutAspectOK() then return true end
        local _, _, _, b = ns.UF_BlizzVis(frame)
        vb = b or 0
    end
    -- frame.Castbar is the status bar; its PARENT is the holder the unlock
    -- system moves (see CreateCastBar in EUI_UnitFrames_Castbar.lua).
    local cb = frame and frame.Castbar and frame.Castbar:GetParent()
    if not cb then return true end
    local fl, fr, fb = frame:GetLeft(), frame:GetRight(), frame:GetBottom()
    local cl, cr, ct, cbot = cb:GetLeft(), cb:GetRight(), cb:GetTop(), cb:GetBottom()
    if not (fl and fr and fb and cl and cr and ct and cbot) then return true end
    -- Physical pixels: the holder is positioned independently of the frame and
    -- can carry its own effective scale, so raw coordinates are not comparable.
    local fs, cs = frame:GetEffectiveScale(), cb:GetEffectiveScale()
    fl, fr, fb = fl * fs, fr * fs, (fb + vb) * fs
    cl, cr, ct, cbot = cl * cs, cr * cs, ct * cs, cbot * cs
    -- Beside the frame rather than under it: nothing to reserve.
    if cl >= fr or cr <= fl then return false end
    -- How far the bar's top edge hangs below the frame's bottom: 0 is flush, a
    -- hand-aligned bar is a few pixels either way. The reserve itself is a fixed
    -- -castbarHeight, so it only ever clears a bar sitting AT the frame's edge;
    -- once the drop reaches a full bar height the reserve would park the icons
    -- on top of the bar rather than above it, so the stack docks to the frame
    -- instead. Overlap into the frame stays allowed within the tolerance.
    local h = ct - cbot
    if h <= 0 then h = 14 end
    local drop = fb - ct
    return drop < h and drop >= -CB_STRIP_SLACK
end
ns.UF_CastbarBelowFrame = CastbarBelowFrame
-- Cross-addon: the options preview mirrors this decision so its layout matches
-- the live frames (EllesmereUIOptions/EUI_UnitFrames_Options.lua).
EllesmereUI.UF_CastbarBelowFrame = CastbarBelowFrame

-- A frame edge read as a plain number, or nil when it is unset or secret, so the
-- reserve below degrades to 0 instead of erroring on arithmetic.
local function secretNum(v)
    if v == nil or issecretvalue(v) then return nil end
    return v
end

-- How far the Resource Bars stack hangs below the PLAYER frame, in the frame's LOCAL
-- units (so it composes with the cast bar's -cbH). Resource Bars hands over the
-- stack's per-bar rects (EllesmereUI.ERB_PlayerStackBars: physical pixels, steady
-- through the combat/target/group visibility modes); this reserves the span down to
-- the lowest bar actually DOCKED under the frame, walking the chain so a bar sitting
-- elsewhere is never reserved. On WoW Forever the frame's own form power bar (a
-- druid's Power Type Mana + Form Power, EUI_UnitFrames_ForeverFormBar.lua) joins the
-- chain while it shows: it hangs under the power bar, outside the frame box.
local function ResourceStackBelowFrame(unit, frame)
    if unit ~= "player" then return 0 end
    frame = frame or _G[CB_FRAME_NAMES.player]
    local getBars = EllesmereUI.ERB_PlayerStackBars
    local formBar, reachT, reachB
    if ns.UF_ForeverFormBarShown then formBar, reachT, reachB = ns.UF_ForeverFormBarShown() end
    if not (frame and (getBars or formBar)) then return 0 end
    local bars = getBars and getBars()
    if formBar then
        local l, r = secretNum(formBar:GetLeft()), secretNum(formBar:GetRight())
        local t, b = secretNum(formBar:GetTop()), secretNum(formBar:GetBottom())
        if l and r and t and b then
            local s = formBar:GetEffectiveScale() or 1
            bars = bars or {}
            bars[#bars + 1] = { l = l * s, r = r * s, t = (t + reachT) * s, b = (b - reachB) * s }
        end
    end
    if not bars then return 0 end
    local fl = secretNum(frame:GetLeft())
    local fr = secretNum(frame:GetRight())
    local fb = secretNum(frame:GetBottom())
    if not (fl and fr and fb) then return 0 end
    local fs = frame:GetEffectiveScale() or 1
    if fs == 0 then fs = 1 end
    fl, fr, fb = fl * fs, fr * fs, fb * fs -- physical, matching the bar rects
    -- Walk the chain of bars actually DOCKED under the frame. Each must overlap the
    -- frame horizontally and dock to the boundary above it (the frame bottom first,
    -- then each docked bar's bottom). "Docked" mirrors CastbarBelowFrame: the gap from
    -- the boundary down to the bar's top is less than the bar's own height, and overlap
    -- up into the boundary is allowed within CB_STRIP_SLACK. A bar placed elsewhere
    -- (e.g. a bottom-center class resource while the power bar is docked) never joins
    -- the chain, so it is not reserved and the auras do not chase it down.
    local boundary, lowest, used = fb, nil, {}
    while true do
        local best, bestT, bestI
        for i = 1, #bars do
            local b = bars[i]
            if b and not used[i] and b.l < fr and b.r > fl then
                local h = b.t - b.b
                local drop = boundary - b.t
                if h > 0 and drop < h and drop >= -CB_STRIP_SLACK then
                    if not bestT or b.t > bestT then best, bestT, bestI = b, b.t, i end
                end
            end
        end
        if not best then break end
        used[bestI] = true
        if not lowest or best.b < lowest then lowest = best.b end
        boundary = best.b
    end
    if not lowest then return 0 end
    local gap = fb - lowest
    if gap <= 0 then return 0 end
    return gap / fs
end

-- Blizzard Style: point the frame's aura block (ns.UF_BlizzAuraBlock, the
-- edge a cast bar linked under the frame follows) at the lowest
-- bottom-anchored stack. `container` nil = this display is off; `ia` is its
-- anchor point and `xOff` its x offset from the frame's corner (the fixed
-- edge under `ia`), so the block's corner lands on the frame's own edge.
-- A merged stack (`lead`, MergeLead) sits at its owner's anchor with the
-- owner's container past the leading one: below it, above for upward growth.
-- Otherwise a bottom-anchored debuff stack wins over a bottom-anchored buff
-- stack. Nothing below: the visible art's bottom.
local function PointBlizzAuraBlock(frame, unit, s, isBuff, container, ia, xOff, lead, gY)
    if not (CB_FRAME_NAMES[unit] and ns.UF_BlizzAuraBlock and ns.UF_BlizzAuraBlock(frame)) then return end
    local dA, bA = s.debuffAnchor or "none", s.buffAnchor or "topleft"
    local dBottom = (dA == "bottomleft" or dA == "bottomright")
    local bBottom = (bA == "bottomleft" or bA == "bottomright") and s.showBuffs ~= false
    local lowestIsBuff
    if lead == "buffs" then
        if dBottom then lowestIsBuff = (gY == "UP") end
    elseif lead == "debuffs" then
        if bBottom then lowestIsBuff = (gY ~= "UP") end
    elseif dBottom then
        lowestIsBuff = false
    elseif bBottom then
        lowestIsBuff = true
    end
    if lowestIsBuff == nil then
        ns.UF_BlizzAuraBlockBottom(frame, nil)
    elseif container and lowestIsBuff == isBuff then
        local corner = (ia and ia:find("RIGHT", 1, true)) and "BOTTOMRIGHT" or "BOTTOMLEFT"
        ns.UF_BlizzAuraBlockBottom(frame, container, corner, -(xOff or 0))
    end
end

-- Container anchoring: mirrors the legacy element's SetPoint(ia, frame, fp,
-- ox + userX, oy + castbarPush + userY) with gap = 1.
-- other: the unit's container of the other element (debuffs for a HELPFUL
-- call, buffs for a HARMFUL one), which a merged stack's owner rides.
-- reanchorOnly (the footprint-watcher re-anchor path): re-run ONLY the geometry --
-- SetPoint + aura-block point -- and skip the one-time weapon-enchant declaration
-- below, which must not be re-issued every settle frame (the engine has no unregister).
local function AnchorContainer(container, frame, unit, base, s, other, reanchorOnly)
    local isBuff = (base == "HELPFUL")

    -- Boss simple side display: forced side anchoring flush with the frame
    -- top, growing away from the chosen edge, own offsets, no castbar push.
    local simpleOn, simpleMode = BossSimple(unit, base, s)
    if simpleOn then
        local ia, fp
        if simpleMode == "right" then ia, fp = "TOPLEFT", "TOPRIGHT" else ia, fp = "TOPRIGHT", "TOPLEFT" end
        local offX, offY
        if isBuff then
            offX, offY = ns.GetBossSimpleBuffOffset(s)
        else
            offX, offY = ns.GetBossSimpleDebuffOffset(s)
        end
        container:ClearAllPoints()
        container:SetPoint(ia, frame, fp, offX or 0, offY or 0)
        AK.SetContainerAnchor(container, ia)
        local gX = "LEFT"
        if simpleMode == "right" then gX = "RIGHT" end
        AK.SetContainerGrowth(container, FlowDir(gX), FlowDir("DOWN"))
        return simpleMode
    end

    local anchor = Pick(isBuff, s.buffAnchor, s.debuffAnchor)
    if anchor == nil then anchor = Pick(isBuff, "topleft", "none") end

    -- A merged stack (MergeLead, non-boss): the leading element adopts the
    -- owner's anchor/growth/offsets and becomes the stack's first rows; the
    -- owner's container then rides the LEADING CONTAINER's far edge. The engine
    -- re-sizes that container to its rows every layout pass, so the push is
    -- engine-driven -- full rows only, and no aura reads (secret-safe in combat). The
    -- merge OWNS the leader's visibility: Anchor Buffs with Debuffs renders buffs
    -- with Buff Display at None (showBuffs false), Anchor Debuffs with Buffs renders
    -- debuffs with Debuff Display at None -- the states the options store.
    local lead = MergeLead(unit, s)
    local leads = (lead == "buffs") == isBuff and lead ~= nil
    local rides = lead ~= nil and not leads
    if leads then
        if isBuff then anchor = s.debuffAnchor else anchor = s.buffAnchor or "topleft" end
    end
    if anchor == "none" then
        -- Player buffs hidden: the weapon enchants ride this container (see
        -- the declaration below), so ApplyGroupConfig's SetShown(false) takes
        -- them down with it -- nothing to retire here.
        PointBlizzAuraBlock(frame, unit, s, isBuff, nil, nil, nil, lead, nil)
        return anchor
    end

    local growth = Pick(isBuff, s.buffGrowth, s.debuffGrowth)
    if leads then growth = Pick(isBuff, s.debuffGrowth, s.buffGrowth) end
    local ia, fp, ox, oy, gX, gY = ResolveLayout(anchor, growth)

    -- Blizzard Style: the frame is the stock box with transparent padding round
    -- the art, so the anchors move in to the visible art's edges; and on the
    -- frames with a movable cast bar the bottom stacks no longer reserve the
    -- bar's strip -- the bar hangs below them instead, off the frame's aura
    -- block (ns.UF_BlizzAuraBlock), as the stock spell bar does.
    local vl, vr, vt, vb
    if ns.UF_BlizzVis then vl, vr, vt, vb = ns.UF_BlizzVis(frame) end
    if vl then
        if anchor == "topleft" or anchor == "bottomleft" or anchor == "left" then
            ox = ox + vl
        elseif anchor == "topright" or anchor == "bottomright" or anchor == "right" then
            ox = ox - vr
        end
        if anchor == "topleft" or anchor == "topright" then
            oy = oy - vt
        elseif anchor == "bottomleft" or anchor == "bottomright" then
            oy = oy + vb
        end
    end

    local cbOff = 0
    local showCb, cbH
    if unit == "player" then
        showCb, cbH = s.showPlayerCastbar, s.playerCastbarHeight
    else
        showCb, cbH = s.showCastbar, s.castbarHeight
    end
    -- Bottom anchors ONLY: they stack below the frame, where an attached cast
    -- bar hangs, so they reserve its height. Side anchors (left/right) are
    -- vertically CENTERED on the frame and clear the bar by construction --
    -- including them here pushed centered icons DOWN by the full bar height
    -- (field case: boss left-anchored debuffs sat ~castbarHeight low). The
    -- oUF-element anchor path has always been bottom-only; this matches it.
    if showCb and (anchor == "bottomleft" or anchor == "bottomright")
        and not (vl and CB_FRAME_NAMES[unit] and ns.UF_LayoutAspectOK and ns.UF_LayoutAspectOK())
        and CastbarBelowFrame(unit, frame) then
        if not cbH or cbH <= 0 then cbH = 14 end
        cbOff = -cbH
    end
    -- Resource Bars stack (power bar / class resource / Forever shapeshift mana), and
    -- the frame's own Forever form power bar,
    -- below the player frame: reserve down to its bottom edge the same way, and keep
    -- whichever reserve reaches LOWER (the cast bar may sit above or below it). Same
    -- bottom-anchor + non-Blizzard-aspect gate as the cast bar; player-only inside
    -- ResourceStackBelowFrame. CfgFP leaves this value out: a stack footprint change
    -- re-runs this anchor through the re-anchor Resource Bars arms (further down).
    if (anchor == "bottomleft" or anchor == "bottomright")
        and not (vl and CB_FRAME_NAMES[unit] and ns.UF_LayoutAspectOK and ns.UF_LayoutAspectOK()) then
        local resReserve = ResourceStackBelowFrame(unit, frame)
        if resReserve > 0 and -resReserve < cbOff then
            cbOff = -resReserve
        end
    end

    local offX = Pick(isBuff, s.buffOffsetX, s.debuffOffsetX) or 0
    local offY = Pick(isBuff, s.buffOffsetY, s.debuffOffsetY) or 0
    if leads then
        offX = Pick(isBuff, s.debuffOffsetX, s.buffOffsetX) or 0
        offY = Pick(isBuff, s.debuffOffsetY, s.buffOffsetY) or 0
    end

    container:ClearAllPoints()
    if rides and other then
        -- Ride the leading container: horizontal side from the layout anchor,
        -- vertical side from the wrap direction, one owner line-gap between
        -- the blocks (this element is the owner: its own Spacing Y). The two
        -- elements never share a row.
        local PP = EllesmereUI.PP
        local horiz = ""
        if ia:find("LEFT") then horiz = "LEFT" elseif ia:find("RIGHT") then horiz = "RIGHT" end
        local vert, relVert, gapSign
        if gY == "UP" then
            vert, relVert, gapSign = "BOTTOM", "TOP", 1
        else
            vert, relVert, gapSign = "TOP", "BOTTOM", -1
        end
        local gap = PP.FromPixels(Pick(isBuff, s.buffSpacingY, s.debuffSpacingY) or 1)
        -- MergeSlack: the leading rows already carry the gap; cancel the empty floor.
        if MergeSlack(unit, s) > 0 then gap = -1 end
        container:SetPoint(vert .. horiz, other, relVert .. horiz, 0, gap * gapSign)
        AK.SetContainerAnchor(container, vert .. horiz)
        PointBlizzAuraBlock(frame, unit, s, isBuff, container, ia, ox + offX, lead, gY)
    else
        -- Side anchors ("left"/"right") pin the container's vertical CENTER to
        -- the frame's LEFT/RIGHT point -- a center-class axis. An odd-physical-
        -- pixel frame height parks that center on a half pixel, so every icon
        -- edge lands on X.5: the icon texture (default pixel snapping) rounds
        -- to whole pixel rows while the snap-disabled 1px border strips
        -- straddle two rows at the true fractional edges -- the icon visibly
        -- bleeds past the border. Standing parity rule (see the pixel-perfect
        -- half-pixel conventions): the perpendicular axis of an edge anchor
        -- snaps via SnapCenterForDim against the ELEMENT dimension. Correct
        -- offY so the row's center sits on the parity grid for the icon size.
        -- Reading our own frame's live geometry is legal under aura
        -- restriction; nil (pre-layout window) keeps the raw offset and a
        -- later anchor pass corrects it.
        if anchor == "left" or anchor == "right" then
            local PP = EllesmereUI.PP
            if PP and PP.SnapCenterForDim and PP.SnapForES then
                local es = container:GetEffectiveScale()
                local _, fcY = frame:GetCenter()
                if fcY then
                    local _, iconH = ElementSize(unit, base, s)
                    local rawY = fcY + oy + cbOff + offY
                    offY = offY + (PP.SnapCenterForDim(rawY, iconH, es) - rawY)
                end
                -- Growth (horizontal) axis is EDGE-class: the container's edge
                -- pins to the frame's edge, so the absolute X snaps to a whole
                -- physical pixel (SnapForES). A fractional frame edge otherwise
                -- lands every icon's vertical edges on partial pixels -- same
                -- bleed as the parity case, on the left/right borders. Integer
                -- icon widths keep the far edge whole once this edge is.
                local fx = (anchor == "left") and frame:GetLeft() or frame:GetRight()
                if fx then
                    local rawX = fx + ox + offX
                    offX = offX + (PP.SnapForES(rawX, es) - rawX)
                end
            end
        end
        container:SetPoint(ia, frame, fp, ox + offX, oy + cbOff + offY)
        AK.SetContainerAnchor(container, ia)
        PointBlizzAuraBlock(frame, unit, s, isBuff, container, ia, ox + offX, lead, gY)
    end
    -- Weapon enchants are not auras: the engine's own item-enchantment
    -- source renders them as a layout group flowed AHEAD of the aura
    -- groups on this container (see AK.AddItemEnchantmentsToContainer),
    -- so nothing is anchored and no cells are reserved. They ride the
    -- broad-content modes (All Buffs or Has Duration), like every other
    -- generic buff: declared the first time the buff row shows in a broad
    -- mode (this pass re-runs on a chain change and when the row turns
    -- on), and -- the engine has no addon-facing unregister -- kept until
    -- the next /reload should the row or the mode turn off again. Under
    -- Anchor Debuffs with Buffs the buff container rides the debuffs and
    -- the cells come with it.
    if not reanchorOnly and WeaponCells.On(unit, base, s) then
        local PP = EllesmereUI.PP
        local w, h = ElementSize(unit, base, s)
        local gap = PP.FromPixels(s.buffSpacingX or 1)
        local lineGap = PP.FromPixels(s.buffSpacingY or 1)
        -- Only leading buff rows carry the merge slack.
        local slack = 0
        if leads then slack = MergeSlack(unit, s) end
        local placement = CustomAuraContainerItemEnchantmentPlacement
        local sortMethods = AuraContainerItemEnchantmentSortMethod
        local sortDirs = AuraContainerSortDirection
        AK.AddItemEnchantmentsToContainer(container, {
            style = StyleKey("player", "HELPFUL"),
            -- Marks the cell as a weapon enchant for the style pass
            -- (Blizzard Style draws the stock temp-enchant ring on those only).
            extraInit = AK.EnchantCellInit,
            hidePermanent = true,
            -- REVERSE keeps main hand adjacent to the aura run: the
            -- engine puts the group's first element at the leading edge,
            -- and Slot order is main hand, off hand, ranged.
            sortMethod = sortMethods and sortMethods.Slot,
            sortDirection = sortDirs and sortDirs.Reverse,
            layout = {
                elementWidth = w,
                elementHeight = h + slack,
                elementSpacing = gap,
                lineSpacing = lineGap - slack,
                -- No groupSpacing, see the aura groups' layout below.
                groupLineSpacing = lineGap - slack,
                placement = placement and placement.BeforeAuraGroups,
            },
        })
        -- Only where AK could declare them (it no-ops without the API).
        if container.AddItemEnchantment and AuraContainerItemEnchantmentSlot then
            WeaponCells.declared = container
        end
    end
    AK.SetContainerGrowth(container, FlowDir(gX), FlowDir(gY))

    return anchor
end

------------------------------------------------------------------------------
-- Tracked Auras on a FRIENDLY target / focus
--
-- The include links ("inc" / "incmine") filter by spell ID alone, and the engine
-- skips spell-ID candidates for debuffs on a unit the player can assist (unless
-- the spell is never-secret) -- so on a friendly target or focus those groups
-- would accept every other debuff (and the other groups' tracked-spell excludes
-- are skipped too, doubling every debuff the mode shows). While the unit can be
-- assisted the include groups park at 0; everything else on the frame is
-- unchanged. Only Tracked Auras is the exception: the include links are its
-- whole display, so parking would blank the frame. There the links NARROW
-- instead (ApplyGroupConfig): player-cast only, which keeps the never-secret
-- lockouts people track and drops the NPC/boss debuffs; if both links exist
-- the any-caster one also drops your casts and "incmine" lists every tracked
-- spell, so no debuff renders twice. What narrowing cannot drop: other
-- players' debuffs that are not never-secret pass the spell check unfiltered
-- (in PvP, enemy players' debuffs on that friendly unit), and NPC-cast tracked
-- spells are lost there. The check matches the engine's (immune and
-- uninteractable units count as assistable). An unreadable answer (pcall
-- failure or a secret value) leaves the groups live, as before. A missing
-- unit (no target, focus out of range) keeps the last real answer, and the
-- frame's own show (unit watch, the unit existing again -- a focus back in
-- range fires no change event) re-checks it. Also re-checked on target/focus
-- changes (unitWatcher, below), on the unit's UNIT_FACTION (registered only
-- while that unit has an active include group), and on the player's own
-- faction flips (the player recovery watcher). Boss frames are left as they are.
--   state[unit] = { keys = { [groupKey] = true }, num = liveCount, parked = bool }
------------------------------------------------------------------------------
local IncGate = { state = {}, hooked = setmetatable({}, { __mode = "k" }) }

function IncGate.Assistable(unit)
    local ok, can = pcall(UnitCanAssist, "player", unit, true, true)
    if ok and not (issecretvalue and issecretvalue(can)) and can == true then return true end
    return false
end

-- The gate's answer for config passes: live while the unit exists, else the
-- last real answer (false before there was one).
function IncGate.Answer(unit)
    if UnitExists(unit) then return IncGate.Assistable(unit) end
    local g = IncGate.state[unit]
    return g ~= nil and g.parked == true
end

-- UNIT_FACTION follows the live state: registered per unit only while it holds
-- keys or wears the Purgeable Buff Glow (PurgeGlow.watch, the same friendly
-- flip). The unit change events ride the always-on unitWatcher instead, so a
-- target swap runs the gate before its one aura re-parse.
function IncGate.Sync()
    local st, pw, bw = IncGate.state, PurgeGlow.watch, BuffTrack.watch
    local wantT, wantF = st.target or pw.target or bw.target, st.focus or pw.focus or bw.focus
    local sig = (wantT and 1 or 0) + (wantF and 2 or 0)
    if IncGate.sig == sig then return end
    IncGate.sig = sig
    local f = IncGate.frame
    if sig == 0 then
        if f then f:UnregisterAllEvents() end
        return
    end
    if not f then
        f = CreateFrame("Frame")
        IncGate.frame = f
        f:SetScript("OnEvent", IncGate.OnEvent)
    end
    f:UnregisterEvent("UNIT_FACTION")
    if wantT and wantF then
        f:RegisterUnitEvent("UNIT_FACTION", "target", "focus")
    elseif wantT then
        f:RegisterUnitEvent("UNIT_FACTION", "target")
    else
        f:RegisterUnitEvent("UNIT_FACTION", "focus")
    end
end

-- Only Tracked Auras on an assistable unit (the chain is nothing but include
-- links): the links narrow instead of parking, through per-pass overrides of
-- their tokens and candidates in ApplyGroupConfig's active / tokensOf, which
-- the next pass after the unit turns hostile restores from the chain. Returns
-- false when the chain holds any other link (the include links park), else
-- true, the any-caster link that stands for every any-caster spell, and the
-- set of One Icon per Spell links that park: the spell check does not run on
-- this unit, so one link per spell would show the same debuffs once per spell.
-- The standing link keeps Max Count.
function IncGate.Narrow(chain, active, tokensOf)
    local anyC, mineC, anyIds, spare
    for i = 1, #chain do
        local c = chain[i]
        if not c.inc then return false end
        if c.mine then
            mineC = c
        else
            if anyC then
                spare = spare or {}
                spare[c.key] = true
            else
                anyC = c
            end
            anyIds = anyIds or {}
            for id in pairs(c.cand.includeSpellIDs) do anyIds[id] = true end
        end
    end
    if anyC then
        active[anyC.key] = { isFromPlayerOrPlayerPet = true, includeSpellIDs = anyIds, excludeSpellIDs = {} }
        if mineC then tokensOf[anyC.key] = { "HARMFUL", "!PLAYER" } end
    end
    if anyC and mineC then
        local ids = {}
        for id in pairs(anyIds) do ids[id] = true end
        for id in pairs(mineC.cand.includeSpellIDs) do ids[id] = true end
        active[mineC.key] = { includeSpellIDs = ids, excludeSpellIDs = {} }
    end
    return true, anyC and anyC.key, spare
end

-- ApplyGroupConfig (debuff element): record the unit's active include keys and
-- their live count; returns whether they park right now.
function IncGate.Store(unit, keys, num)
    if unit ~= "target" and unit ~= "focus" then return false end
    local st = IncGate.state
    local g
    if keys then
        g = st[unit]
        local parked = IncGate.Answer(unit)
        if not g then g = {}; st[unit] = g end
        g.keys, g.num = keys, num
        g.parked = parked
    else
        st[unit] = nil
    end
    IncGate.Sync()
    return g ~= nil and g.parked
end

-- Re-check one unit; work runs only when the answer flips. The other groups'
-- tracked-spell excludes follow the park state too (ApplyGroupConfig), so a flip
-- forces the element's config pass (which re-stores the counts) and then
-- re-parses: membership was decided under the old answer, and re-setting
-- candidates is what makes the engine re-decide it. noParse: the caller
-- re-parses right after (unitWatcher's RefreshUnit), so only one parse runs.
function IncGate.Apply(unit, noParse)
    local g = IncGate.state[unit]
    local entry = registry[unit]
    if not (g and entry and entry.debuffs) or entry.building then return end
    -- No unit: keep the last answer (nothing is shown; the next unit re-checks).
    if not UnitExists(unit) then return end
    local park = IncGate.Assistable(unit)
    if park == g.parked then return end
    g.parked = park
    entry.cfgDirty = true
    if entry.frame and ns.UF_ReloadAuraContainers then ns.UF_ReloadAuraContainers(entry.frame, unit) end
    if not noParse then entry.debuffs:UpdateAllAuras() end
end

-- UNIT_FACTION can fire in bursts: one coalesced check a frame later.
function IncGate.Flush()
    local t, f = IncGate.pendT, IncGate.pendF
    IncGate.pendT, IncGate.pendF = nil, nil
    if t then IncGate.Apply("target"); PurgeGlow.Check("target"); BuffTrack.Check("target") end
    if f then IncGate.Apply("focus"); PurgeGlow.Check("focus"); BuffTrack.Check("focus") end
end

function IncGate.OnEvent(_, _, unit)
    if unit == "target" or unit == "focus" then
        if not (IncGate.pendT or IncGate.pendF) then C_Timer.After(0, IncGate.Flush) end
        if unit == "target" then IncGate.pendT = true else IncGate.pendF = true end
    end
end

------------------------------------------------------------------------------
-- Purgeable Buff Glow on a FRIENDLY target / focus: a friend's buffs are not
-- the player's to purge, and the Dispellable token also matches a friend's
-- helpful Magic, so an assistable unit keeps the plain show-all row
-- (BuildChain reads PurgeGlow.Active). Same check as the Tracked Auras gate
-- above: live while the unit exists, else the last answer (a focus out of
-- range keeps its state). A flip re-runs the unit's reload; only the buff
-- element's chain signature moves, so only its config pass is forced (and
-- after the first flip each way every group is already declared).
-- Re-checked on target/focus changes (unitWatcher), the frame's own show,
-- the player's faction flips (the player recovery watcher) and the unit's
-- UNIT_FACTION (IncGate.Sync holds it while PurgeGlow.watch[unit] is set, i.e.
-- only while the glow is on for that unit).
------------------------------------------------------------------------------
function PurgeGlow.Friendly(unit)
    if UnitExists(unit) then PurgeGlow.friendly[unit] = IncGate.Assistable(unit) end
    return PurgeGlow.friendly[unit] == true
end

function PurgeGlow.Active(unit, s)
    return PurgeGlow.On(unit, s) and not PurgeGlow.Friendly(unit)
end

-- noParse: the caller re-parses right after (unitWatcher's RefreshUnit).
function PurgeGlow.Check(unit, noParse)
    if not PurgeGlow.watch[unit] then return end
    local entry = registry[unit]
    if not (entry and entry.buffs) or entry.building then return end
    if not UnitExists(unit) then return end
    if IncGate.Assistable(unit) == (PurgeGlow.friendly[unit] == true) then return end
    if entry.frame and ns.UF_ReloadAuraContainers then ns.UF_ReloadAuraContainers(entry.frame, unit) end
    if not noParse then entry.buffs:UpdateAllAuras() end
end

-- Held by the unit's reload: set while the glow is on for target / focus.
function PurgeGlow.SetWatch(unit, on)
    if unit ~= "target" and unit ~= "focus" then return end
    if on then on = true else on = nil end
    if PurgeGlow.watch[unit] == on then return end
    PurgeGlow.watch[unit] = on
    IncGate.Sync()
end

------------------------------------------------------------------------------
-- Buff Tracked Auras friendly gate (BuffTrack is declared beside PurgeGlow).
-- Same check and re-check edges as the Purgeable Buff Glow gate above; the
-- unit's UNIT_FACTION is held (IncGate.Sync) only while it has lists. A flip
-- reloads the unit, so its chain and shared excludes follow. Known gap, shared
-- with the engine's own gate: on a friend the engine still distrusts (dead,
-- phased, out of range) the include groups can briefly show every buff until
-- the next re-check.
------------------------------------------------------------------------------
function BuffTrack.Friendly(unit)
    if UnitExists(unit) then BuffTrack.friendly[unit] = IncGate.Assistable(unit) end
    return BuffTrack.friendly[unit] == true
end

function BuffTrack.Active(unit, s)
    return BuffTrack.On(unit, s) and BuffTrack.Friendly(unit)
end

-- noParse: the caller re-parses right after (unitWatcher's RefreshUnit).
function BuffTrack.Check(unit, noParse)
    if not BuffTrack.watch[unit] then return end
    local entry = registry[unit]
    if not (entry and entry.buffs) or entry.building then return end
    if not UnitExists(unit) then return end
    if IncGate.Assistable(unit) == (BuffTrack.friendly[unit] == true) then return end
    -- The chain signature can stay put across a flip (Only Tracked Auras with an
    -- empty list on a friend vs a plain show-all chain on an enemy), so force
    -- the config pass rather than rely on the signature moving.
    entry.cfgDirty = true
    if entry.frame and ns.UF_ReloadAuraContainers then ns.UF_ReloadAuraContainers(entry.frame, unit) end
    if not noParse then entry.buffs:UpdateAllAuras() end
end

-- Held by the unit's reload: set while the unit has Buff Tracked Auras lists.
function BuffTrack.SetWatch(unit, on)
    if unit ~= "target" and unit ~= "focus" then return end
    if on then on = true else on = nil end
    if BuffTrack.watch[unit] == on then return end
    BuffTrack.watch[unit] = on
    IncGate.Sync()
end

-- Buff containers that have carried Buff Tracked Auras excludes keep an
-- explicit (possibly empty) set from then on, so stale excludes get cleared.
local btCandUsed = setmetatable({}, { __mode = "k" })

local function ApplyGroupConfig(container, unit, base, s, chain, declared)
    local PP = EllesmereUI.PP
    local isBuff = (base == "HELPFUL")
    local anyClass = #chain > 0

    local simpleOn = BossSimple(unit, base, s)

    -- A merged stack (MergeLead): the merge owns the leader's visibility (its
    -- Display reads None while the stack renders it), and the leading groups
    -- wrap like the owner's stack they join.
    local lead = MergeLead(unit, s)
    local leads = (lead == "buffs") == isBuff and lead ~= nil

    local shown = SideOn(unit, base, s)

    local num = 0
    if shown then
        num = Pick(isBuff, s.maxBuffs or 4, s.maxDebuffs or 28)
    end

    local size, h = ElementSize(unit, base, s)
    local spX, spY
    if unit:match("^boss") then
        -- Boss uses a single spacing value (its simple-display key when the
        -- simple mode is active).
        local sp
        if isBuff then sp = ns.GetBossBuffSpacing(s, simpleOn) else sp = ns.GetBossDebuffSpacing(s, simpleOn) end
        spX = PP.FromPixels(sp or 1)
        spY = spX
    else
        spX = PP.FromPixels(Pick(isBuff, s.buffSpacingX, s.debuffSpacingX) or 1)
        spY = PP.FromPixels(Pick(isBuff, s.buffSpacingY, s.debuffSpacingY) or 1)
    end

    local growth = Pick(isBuff, s.buffGrowth, s.debuffGrowth)
    if simpleOn then growth = "auto" end
    if leads then growth = Pick(isBuff, s.debuffGrowth, s.buffGrowth) end
    local maxPerRow = Pick(isBuff, s.buffMaxPerRow, s.debuffMaxPerRow)
    -- Max Important lets the important links grow past Max Count, so a Max
    -- Per Row between the two caps sizes the row from Max Important (an
    -- unset Per Row, one equal to Max Count or one at or above Max
    -- Important keeps the Max Count rule).
    local capMax = num
    local mi = (not isBuff) and s.maxImportantDebuffs or nil
    if num > 0 and mi and maxPerRow and maxPerRow > num and mi > maxPerRow then
        for i = 1, #chain do
            if chain[i].important then capMax = mi break end
        end
    end
    local cols, oneRow = ResolveColumns(growth, capMax > 0 and capMax or 1, maxPerRow, num > 0 and num or 1)
    -- Weapon enchant cells share the first row. The engine applies one line
    -- size to every row, so only a single-row cap over at most one shown
    -- group (which never overflows it) widens by the cells showing; a grid
    -- or several groups keep the cells in their rows.
    local cellsOn = WeaponCells.Shown(unit, base, s)
    local cellN = cellsOn and WeaponCells.Count() or 0
    if unit == "player" and isBuff then WeaponCells.Sync(cellsOn, cellN) end
    if cellN > 0 and oneRow then
        local groups = 0
        for i = 1, #chain do
            if not chain[i].hidden then groups = groups + 1 end
        end
        if groups <= 1 then cols = cols + cellN end
    end
    local rowW = cols * size + (cols - 1) * spX + 0.4
    -- Larger Own Debuffs: the row always fits one own icon.
    local ownOn = (not isBuff) and OwnBig.On(unit, s)
    local ownSize, ownH
    if ownOn then
        ownSize, ownH = ElementSize(unit, base, s, true)
        if ownSize + 0.4 > rowW then rowW = ownSize + 0.4 end
    end
    AK.SetContainerRowWidth(container, rowW)

    -- Candidate filters: (debuffs) the always-hide and Hide Exhaustion
    -- excludes. Caster scope rides the chain links' own PLAYER tokens, never
    -- this table.
    local cand = nil
    if not isBuff then
        local ex = {}
        for id in pairs(ALWAYS_HIDE_DEBUFFS) do ex[id] = true end
        if s.debuffHideExhaustion ~= false then
            for id in pairs(SATED_DEBUFFS) do ex[id] = true end
        end
        -- Tracked Auras (target/focus/boss): user excludes hide everywhere; active
        -- INCLUDES are excluded from every OTHER group while an include link renders
        -- them (its own cand overrides both spell-ID sets). Show All carries no
        -- include link, so its catch-all keeps them. Player units carry neither key.
        local uex = s.debuffExclude
        if uex then
            for id, v in pairs(uex) do if v then ex[id] = true end end
        end
        local uinc = s.debuffInclude
        if uinc then
            local incLink = false
            for i = 1, #chain do
                if chain[i].inc then incLink = true break end
            end
            -- Not while IncGate parks the include links (a friendly target or
            -- focus): a never-secret tracked spell still honours the excludes
            -- there and would show nowhere.
            if incLink and not ((unit == "target" or unit == "focus") and IncGate.Answer(unit)) then
                for id, v in pairs(uinc) do if v then ex[id] = true end end
            end
        end
        cand = cand or {}
        cand.excludeSpellIDs = ex
    elseif unit == "target" or unit == "focus" then
        -- Buff Tracked Auras (friendly units only): excluded buffs hide
        -- everywhere, and while an include link renders the included buffs
        -- they leave every other group, so none renders twice. Units without
        -- lists keep a nil candidate table.
        local ex
        if BuffTrack.Active(unit, s) then
            local uex = s.buffExclude
            if uex then
                for id, v in pairs(uex) do
                    if v then ex = ex or {}; ex[id] = true end
                end
            end
            local uinc = s.buffInclude
            if uinc then
                local incLink = false
                for i = 1, #chain do
                    if chain[i].inc then incLink = true break end
                end
                if incLink then
                    for id, v in pairs(uinc) do
                        if v then ex = ex or {}; ex[id] = true end
                    end
                end
            end
        end
        if ex or btCandUsed[container] then
            btCandUsed[container] = true
            cand = { excludeSpellIDs = ex or {} }
        end
    end

    -- No groupSpacing: the engine trails every element with elementSpacing,
    -- the last one of a group included, so a group boundary -- the seam
    -- between the weapon-enchant cells and the first aura -- already sits one
    -- spX away, and groupSpacing would double it.
    local layout = { elementWidth = size, elementHeight = h, elementSpacing = spX, lineSpacing = spY }
    -- Leading rows of a merged stack: each row carries the owner's gap (see
    -- MergeSlack), Larger Own Debuffs' rows too.
    local leadSlack = 0
    if leads then
        leadSlack = MergeSlack(unit, s)
        layout.elementHeight, layout.lineSpacing = h + leadSlack, spY - leadSlack
    end

    -- Active set = "all" (a non-player BUFF element with no classes enabled)
    -- or each chain link. Every other declared group -- disabled classes and
    -- retired variants -- parks at count 0 (declared sets only ever grow;
    -- setters run per declared key only).
    local active, hiddenKeys, tokensOf, incKeys, impKeys, oneKeys = {}, nil, {}, nil, nil, nil
    -- Purgeable Buff Glow groups lay out FIRST whatever their declaration
    -- order (layoutIndex beats every other group's registration index).
    local glowKeys, glowLayout
    -- Larger Own Debuffs groups: their own element size, laid out first.
    local ownKeys, ownLayout
    if num > 0 then
        if anyClass then
            for i = 1, #chain do
                local c = chain[i]
                active[c.key] = c.cand or false
                tokensOf[c.key] = c.tokens
                if c.glow then
                    glowKeys = glowKeys or {}
                    glowKeys[c.key] = true
                end
                if c.own and ownOn then
                    ownKeys = ownKeys or {}
                    ownKeys[c.key] = true
                end
                -- Subtracted classes (the player PAB model) stay declared
                -- so their negations keep them out of the catch-all, but
                -- render nothing themselves.
                if c.hidden then
                    hiddenKeys = hiddenKeys or {}
                    hiddenKeys[c.key] = true
                end
                if c.inc then
                    incKeys = incKeys or {}
                    incKeys[c.key] = true
                end
                if c.important then
                    impKeys = impKeys or {}
                    impKeys[c.key] = true
                end
                if c.one then
                    oneKeys = oneKeys or {}
                    oneKeys[c.key] = true
                end
            end
        elseif isBuff and unit ~= "player" and not chain.none then
            -- Non-player buffs keep the legacy show-all fallback (no classes =
            -- everything). Player elements run the PAB content model (an empty
            -- chain = add mode with nothing selected = show nothing), and
            -- non-player debuff chains carry their catch-all explicitly (Show
            -- All) or mean nothing at all (Only Tracked Auras, empty list).
            -- chain.none: Only Tracked Auras with an empty buff list (ChainFor).
            active.all = false
        end
    end
    -- Tracked Auras include groups park while a target/focus can be assisted
    -- (IncGate above); the debuff element owns the unit's gate state.
    local incPark = false
    if not isBuff then incPark = IncGate.Store(unit, incKeys, num) end
    -- Only Tracked Auras (the chain is nothing but include links) narrows
    -- instead of parking (IncGate.Narrow). One Icon per Spell links cap at one
    -- icon, except the link that stands for them all while narrowed.
    local narrowKey, narrowSpare
    if incPark then
        local onlyInc
        onlyInc, narrowKey, narrowSpare = IncGate.Narrow(chain, active, tokensOf)
        if onlyInc then incPark = false end
    end
    for eff, info in pairs(declared) do
        if active[eff] ~= nil then
            local n = num
            if impKeys and impKeys[eff] then n = s.maxImportantDebuffs or num end
            if oneKeys and oneKeys[eff] and eff ~= narrowKey then n = 1 end
            if (hiddenKeys and hiddenKeys[eff]) or (incPark and incKeys[eff])
                or (narrowSpare and narrowSpare[eff]) then n = 0 end
            EllesmereUI.AuraKit.SetGroupCap(container, eff, n)
            -- Filter strings follow the CURRENT chain too: a plain key's tokens
            -- depend on which earlier token classes are enabled, so a group first
            -- declared under another set would keep a stale string (a debuff shown
            -- twice, or not at all) until /reload. The setter no-ops on an
            -- unchanged string, so untouched groups cost nothing.
            local toks = tokensOf[eff]
            if toks and container.SetAuraGroupFilterString then
                container:SetAuraGroupFilterString(eff, AK.Filter(unpack(toks)))
            end
            local groupCand = cand
            -- Candidate-class groups carry their defining booleans on top of the shared
            -- candidates (fresh table: setter securecopies). Read from the CURRENT
            -- chain (active), not the declared registry: the Non-Player handoff changes
            -- a class's boolean set when the enabled set changes, and groups persist
            -- across those toggles (declared sets only ever grow).
            local ac = active[eff]
            if ac then
                groupCand = {}
                if cand then
                    for k, v in pairs(cand) do groupCand[k] = v end
                end
                for k, v in pairs(ac) do groupCand[k] = v end
            end
            container:SetAuraGroupCandidateFilters(eff, groupCand)
            if glowKeys and glowKeys[eff] then
                if not glowLayout then
                    glowLayout = { layoutIndex = 0 }
                    for k, v in pairs(layout) do glowLayout[k] = v end
                end
                container:SetAuraGroupLayout(eff, glowLayout)
            elseif ownKeys and ownKeys[eff] then
                if not ownLayout then
                    ownLayout = { layoutIndex = 0 }
                    for k, v in pairs(layout) do ownLayout[k] = v end
                    ownLayout.elementWidth, ownLayout.elementHeight = ownSize, ownH + leadSlack
                end
                container:SetAuraGroupLayout(eff, ownLayout)
            else
                container:SetAuraGroupLayout(eff, layout)
            end
        else
            EllesmereUI.AuraKit.SetGroupCap(container, eff, 0)
        end
    end

    container:SetShown(shown)
    return shown
end

-- Sorted value-sensitive fingerprint of a tri-state spell list
-- ({ [id] = true|false }): disabled entries prefix "-", so an enable
-- flip moves the print (CandFP's count:sum ignores values).
local function TriListFP(list)
    if not list or next(list) == nil then return "-" end
    local o = {}
    for id, v in pairs(list) do
        o[#o + 1] = (v and "" or "-") .. id
    end
    table.sort(o)
    return table.concat(o, ",")
end

-- Fingerprint over every input AnchorContainer + ApplyGroupConfig read
-- (computed values like ElementSize and the pixel-scaled spacings capture
-- scale changes implicitly). The chain composition is covered separately by
-- entry.sig; a sig change swaps the container and forces this pass anyway.
local function CfgFP(unit, base, s, frame)
    local PP = EllesmereUI.PP
    local isBuff = (base == "HELPFUL")
    local size, h = ElementSize(unit, base, s)
    local simpleOn, simpleMode = BossSimple(unit, base, s)
    local spX, spY
    if unit:match("^boss") then
        local sp
        if isBuff then sp = ns.GetBossBuffSpacing(s, simpleOn) else sp = ns.GetBossDebuffSpacing(s, simpleOn) end
        spX = PP.FromPixels(sp or 1)
        spY = spX
    else
        spX = PP.FromPixels(Pick(isBuff, s.buffSpacingX, s.debuffSpacingX) or 1)
        spY = PP.FromPixels(Pick(isBuff, s.buffSpacingY, s.debuffSpacingY) or 1)
    end
    local sOffX, sOffY = 0, 0
    if simpleOn then
        if isBuff then sOffX, sOffY = ns.GetBossSimpleBuffOffset(s) else sOffX, sOffY = ns.GetBossSimpleDebuffOffset(s) end
    end
    local showCb, cbH
    if unit == "player" then
        showCb, cbH = s.showPlayerCastbar, s.playerCastbarHeight
    else
        showCb, cbH = s.showCastbar, s.castbarHeight
    end
    -- Anchor Buffs with Debuffs inputs ride BOTH elements' fingerprints,
    -- but ONLY while the toggle is on: the buff element reads the debuff
    -- anchor set while merged, and the debuff element re-anchors when the
    -- merge flag or buff visibility flips. Off (the default), the extra
    -- slots are constant nils so no existing fingerprint ever moves.
    local mAB = s.debuffAnchorBuffs == true
    local fp = FP(size, h, spX, spY, simpleOn, simpleMode, sOffX, sOffY,
        Pick(isBuff, s.buffAnchor, s.debuffAnchor), Pick(isBuff, s.buffGrowth, s.debuffGrowth),
        Pick(isBuff, s.buffOffsetX, s.debuffOffsetX), Pick(isBuff, s.buffOffsetY, s.debuffOffsetY),
        showCb, cbH, Pick(isBuff, s.maxBuffs, s.maxDebuffs),
        Pick(isBuff, s.buffMaxPerRow, s.debuffMaxPerRow), s.showBuffs,
        mAB, mAB and s.debuffAnchor or nil, mAB and s.debuffGrowth or nil,
        mAB and s.debuffOffsetX or nil, mAB and s.debuffOffsetY or nil,
        mAB and s.debuffSpacingY or nil,
        -- The rows' merge slack is pixel-scaled (MergeSlack): its own slot.
        mAB and MergeSlack(unit, s) or nil,
        CastbarBelowFrame(unit, frame),
        -- (The Resource Bars stack reserve is deliberately NOT in this fingerprint:
        -- AnchorContainer reads it live whenever it runs, and a footprint change is
        -- re-anchored by the Resource-Bars-armed throttle below -- not by forcing a full
        -- restyle here on every geometry shift.)
        -- Tracked Auras lists: ApplyGroupConfig reads both (the shared
        -- excludes), and TRI-STATE flips don't move the chain sig -- an
        -- entry's enable checkbox must re-drive this pass. The caster-scope
        -- maps (boss any-caster opt-out, target/focus MINE opt-in) move an
        -- include between the two scope links.
        TriListFP(s.debuffExclude), TriListFP(s.debuffInclude),
        TriListFP(s.debuffIncludeAnyCaster), TriListFP(s.debuffIncludeMine))
    -- Anchor Debuffs with Buffs, marked on BOTH elements only while its flag
    -- is on, so every other fingerprint stays as it was: the debuff element
    -- reads the buff anchor set while merged, and either element re-anchors
    -- when the merge turns on or off (MergeLead) or its slack moves.
    if s.buffAnchorDebuffs == true then
        fp = fp .. "|adb" .. FP(MergeLead(unit, s), s.buffAnchor, s.buffGrowth,
            s.buffOffsetX, s.buffOffsetY, s.buffSpacingY, (MergeSlack(unit, s)))
    end
    -- Blizzard Style: a bottom debuff stack holds the cast bar's aura block
    -- (PointBlizzAuraBlock), so the buff element re-anchors when that stack
    -- comes or goes and can take the block over.
    if isBuff and CB_FRAME_NAMES[unit] and ns.UF_BlizzVis and ns.UF_BlizzVis(frame)
        and (s.debuffAnchor == "bottomleft" or s.debuffAnchor == "bottomright") then
        fp = fp .. "|db"
    end
    -- Hide Exhaustion (debuffs; nil = on) feeds ApplyGroupConfig's excludes.
    -- Marked only while off, so a default fingerprint stays as it was.
    if not isBuff and s.debuffHideExhaustion == false then fp = fp .. "|lx0" end
    -- Max Important (Important or Own) caps the important-from-others links in
    -- ApplyGroupConfig. Marked only while set, so a default fingerprint stays.
    if not isBuff and s.maxImportantDebuffs then fp = fp .. "|mi" .. s.maxImportantDebuffs end
    -- One Icon per Spell (Tracked Auras; unset = on) splits the any-caster
    -- include link. Marked only while off, so a default fingerprint stays.
    if not isBuff and s.debuffIncludeOneIcon == false then fp = fp .. "|o1" end
    -- Larger Own Debuffs size, marked only while on.
    if not isBuff and OwnBig.On(unit, s) then
        local oS, oH = ElementSize(unit, base, s, true)
        fp = fp .. "|ob" .. FP(oS, oH)
    end
    -- Buff Tracked Auras: ApplyGroupConfig reads the lists, the mode and the
    -- friendly answer, and toggling an entry moves no chain key. Marked only
    -- while the unit has lists, so a default fingerprint stays.
    if isBuff and BuffTrack.On(unit, s) then
        fp = fp .. "|bt" .. (BuffTrack.Friendly(unit) and "f" or "h")
            .. (s.buffTrackedOnly == true and "o" or "")
            .. TriListFP(s.buffExclude) .. "/" .. TriListFP(s.buffInclude)
            .. "/" .. TriListFP(s.buffIncludeMine)
            .. (s.buffIncludeOneIcon == false and "/o1" or "")
    end
    -- Weapon enchant cells widen the player buff row (ApplyGroupConfig).
    -- Marked only while some show, so a default fingerprint stays.
    if WeaponCells.Shown(unit, base, s) then
        local n = WeaponCells.Count()
        if n > 0 then fp = fp .. "|we" .. n end
    end
    return fp
end

------------------------------------------------------------------------------
-- Player dispel overlay -> dispel slots
--
-- One bare slot per dispel type, filtered engine-side; each renders our overlay texture
-- pre-colored from the user palette, so the display works while auras are secret
-- without the addon ever reading dispel data. The engine shows/hides the slot button;
-- the overlay is its child. Priority when multiple debuff types are present: fixed
-- layer order (Magic on top), replacing the old first-by-scan-index behavior.
--
-- Two slot sets, one per container. The health bar and its absorb bars sit
-- inside the frame's bar clip (_barClip, SetClipsChildren), which draws its
-- whole subtree as one group at its own level: anything outside it covers every
-- bar inside it, whatever the levels. The overlay set therefore lives under the
-- health bar, where it sorts below the absorbs. The decoration set (Color
-- Custom Borders copies, Type Icon) reaches past the health bar and would be
-- clipped there, so it stays on the unit frame. Each set is built the first
-- time its feature is on: with the overlay, Color Custom Borders and the Type
-- Icon all off (the defaults), neither is.
------------------------------------------------------------------------------

local DISPEL_SLOTS = {
    { key = "magic",   colorKey = "dispelColorMagic",   fallback = { 0.349, 0.475, 1.0 },  level = 5, atlas = "RaidFrame-Icon-DebuffMagic" },
    { key = "curse",   colorKey = "dispelColorCurse",   fallback = { 0.636, 0.0, 0.64 },   level = 4, atlas = "RaidFrame-Icon-DebuffCurse" },
    { key = "disease", colorKey = "dispelColorDisease", fallback = { 0.671, 0.384, 0.098 }, level = 3, atlas = "RaidFrame-Icon-DebuffDisease" },
    { key = "poison",  colorKey = "dispelColorPoison",  fallback = { 0.0, 0.706, 0.286 },  level = 2, atlas = "RaidFrame-Icon-DebuffPoison" },
    { key = "bleed",   colorKey = "dispelColorBleed",   fallback = { 0.75, 0.15, 0.15 },   level = 1, atlas = "RaidFrame-Icon-DebuffBleed" },
}
local DISPEL_TYPE_TOKENS = { magic = "Magic", curse = "Curse", disease = "Disease", poison = "Poison", bleed = "Bleed" }

-- Type Icon Position: the stacked icons (ApplyDispelSlotStyle) and the Growth
-- Direction row (TypeIcons.CreateRow) both draw at health+LIFT+level, over the
-- border and the texts.
local TypeIcons = { LIFT = 18, GROW = { up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT" } }

-- Use Dispel Colors: the player's Dispel Colors (profile root, the palette the
-- dispel overlay uses) as a customDispelColorMap (dispel type -> Color) for the
-- player's debuff rings, plus its fingerprint, which BuildStyle hands on as
-- style.dispelColorFP (AuraKit re-registers the ring options when it moves).
-- Memoised on the five resolved colors, its only inputs: an unchanged palette
-- hands back the same map.
do
    local memoFP, memoMap
    PlayerDispelPalette = function()
        local p = ns.UF_GetProfile and ns.UF_GetProfile()
        if not p then return nil, nil end
        local fp = ""
        for i = 1, #DISPEL_SLOTS do
            local slot = DISPEL_SLOTS[i]
            local c = p[slot.colorKey]
            fp = fp .. string.format("%.3f,%.3f,%.3f;", (c and c.r) or slot.fallback[1],
                (c and c.g) or slot.fallback[2], (c and c.b) or slot.fallback[3])
        end
        if memoFP ~= fp then
            local map = {}
            for i = 1, #DISPEL_SLOTS do
                local slot = DISPEL_SLOTS[i]
                local c = p[slot.colorKey]
                map[DISPEL_TYPE_TOKENS[slot.key]] = CreateColor((c and c.r) or slot.fallback[1],
                    (c and c.g) or slot.fallback[2], (c and c.b) or slot.fallback[3], 1)
            end
            memoFP, memoMap = fp, map
        end
        return memoMap, memoFP
    end
end

-- A dispel type RAID_PLAYER_DISPELLABLE can never match (bleeds via the dwarf
-- racial, poison on a shaman via Poison Cleansing Totem -- the token knows class
-- and spec dispels only) is handled here by keeping the PLAIN slot lit for such
-- a type rather than giving the by-me twin a filter that would match it: two
-- slots declaring one filter string share a single engine parse batch (see
-- AK.Filter) and both are not guaranteed to receive the aura. The rule itself
-- lives with the legacy overlay in EUI_UnitFrames_Lifecycle.lua, which needs the
-- same answer.
local function TokenBlindDispelSlot(slotKey)
    return ns.UF_TokenBlindDispel ~= nil and ns.UF_TokenBlindDispel(slotKey)
end
local GRADIENT_TEXTURE = "Interface\\AddOns\\EllesmereUI\\media\\textures\\gradient-tb.tga"
local GRADIENT_SHARP_TEXTURE = "Interface\\AddOns\\EllesmereUI\\media\\textures\\gradient-sharp.tga"

-- Copy the separator's actual texture rect, so width, pixel snapping and future
-- layout changes stay owned by the separator. Copies belong to the aura slot
-- (engine visibility); the options preview tints its separators in place.
-- Keep state outside the slot button, as with the border and outer ring copies.
local function ApplyDispelSeparatorCopy(parent, state, key, seam, color)
    local copy = state[key]
    local source = seam and seam._tex
    if not (source and seam:IsShown() and source:IsShown()) then
        if copy then copy.host:Hide() end
        return
    end
    if not copy then
        local host = CreateFrame("Frame", nil, parent)
        local tex = host:CreateTexture(nil, "OVERLAY", nil, 7)
        tex:SetAllPoints(host)
        host:SetAllPoints(source)
        copy = { host = host, tex = tex, source = source }
        state[key] = copy
    end
    if copy.source ~= source then
        copy.host:ClearAllPoints()
        copy.host:SetAllPoints(source)
        copy.source = source
    end
    copy.host:SetFrameStrata(seam:GetFrameStrata())
    copy.host:SetFrameLevel(seam:GetFrameLevel() + 1)
    copy.tex:SetTexture(source:GetTexture())
    copy.tex:SetTexCoord(source:GetTexCoord())
    copy.tex:SetVertexColor(color.r, color.g, color.b, 1)
    copy.host:Show()
end

-- applyExtra for dispel slots: builds/updates the overlay texture from the
-- style (mode, color, opacity, health refs). Runs at init and every Restyle.
local function ApplyDispelSlotStyle(button, d, style)
    local health = style.healthFrame
    if not health then return end

    -- Overlay set only: the decoration set never draws one. Still created on
    -- the first run (the creation window) even under Overlay None.
    if not d.overlay and style.fillSet then
        -- Sublevel 2+level (3..7): higher-priority types get the higher
        -- sublevel, since every slot shares one frame level (see below).
        d.overlay = button:CreateTexture(nil, "ARTWORK", nil, 2 + (style.level or 1))
        -- The frame's Corner Radius: the slot is built after the frame's
        -- rounding pass, so the overlay joins its body here (else it stayed
        -- square on a rounded frame; tester report 2026-11-29).
        if style.roundOwner then EllesmereUI.RoundedAttach(style.roundOwner, d.overlay) end
    end
    local tex = d.overlay
    local c = style.color
    local alpha = (style.opacity or 100) / 100

    -- Change-guarded, stamped AFTER the call: SetFrameLevel on the slot
    -- button is denied while auras are secret (12.1 access restriction).
    -- At creation this runs inside the initializeFrame window (always
    -- legal); on later restyles the level rarely changes, and a denied
    -- attempt throws so the worker defers this key to the lift re-queue.
    -- The health bar's own level, where the legacy overlay texture lived:
    -- over the fill and below the shield and heal-absorb bars at
    -- hpBar+1, so fill/full overlays never cover them. That order only holds
    -- for the overlay set, which shares the bar clip with them (see the section
    -- header). All slots share this level; the Magic > Curse > ... priority is
    -- encoded in the overlay's ARTWORK sublevel above.
    local lvl = health:GetFrameLevel()
    if d.lvl ~= lvl then
        button:SetFrameLevel(lvl)
        d.lvl = lvl
    end

    if not tex then
        -- Decoration set: no overlay texture.
    elseif style.mode == "none" then
        -- Overlay None; the overlay set's container is hidden then anyway.
        tex:ClearAllPoints()
        tex:Hide()
    elseif style.mode == "gradient" or style.mode == "gradient_sharp" or style.mode == "gradient_reverse" then
        tex:ClearAllPoints()
        tex:Show()
        tex:SetAllPoints(health)
        tex:SetTexture(style.mode == "gradient" and GRADIENT_TEXTURE or GRADIENT_SHARP_TEXTURE)
        -- Gradient Sharp Reverse: the sharp texture flipped vertically (bottom-up).
        if style.mode == "gradient_reverse" then
            tex:SetTexCoord(0, 1, 1, 0)
        else
            tex:SetTexCoord(0, 1, 0, 1)
        end
        tex:SetVertexColor(c.r, c.g, c.b, alpha)
    elseif style.mode == "fill" then
        tex:ClearAllPoints()
        tex:Show()
        local fillTex = health.GetStatusBarTexture and health:GetStatusBarTexture()
        -- Both corners come off the fill texture so the overlay follows vertical and
        -- reverse fills; anchoring TOPLEFT to the bar only tracks left-to-right.
        if fillTex then
            tex:SetAllPoints(fillTex)
        else
            tex:SetAllPoints(health)
        end
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetColorTexture(c.r, c.g, c.b, alpha)
        tex:SetVertexColor(1, 1, 1, 1)
    else -- "full"
        tex:ClearAllPoints()
        tex:Show()
        tex:SetAllPoints(health)
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetColorTexture(c.r, c.g, c.b, alpha)
        tex:SetVertexColor(1, 1, 1, 1)
    end

    -- Color Custom Borders: a copy of the player frame's own border (same style,
    -- size, exact pixels, offsets and shifts) in this type's Dispel Color at full
    -- opacity. It rides the slot's engine visibility, so it covers the normal
    -- border only while the type is present; only the active "by me" twin carries
    -- style.customBorder. One level over the unified border's current level
    -- (frame+10, frame+20 over an inside 3D portrait, frame-1 under Show Behind).
    -- Every type's copy shares that level, so two types present at once stack in
    -- no fixed order, as on Raid Frames. The secret-safe renderer needs no size
    -- reads and no scripts (scripts never run under a slot button). State lives
    -- in d, never on the button.
    local cb = style.customBorder
    local uf = style.unitFrame
    local ub = cb and uf and uf.unifiedBorder
    if ub then
        if not d.ufCbHost then
            -- Published only once anchored: a denied write leaves no half-built
            -- host, and the next restyle simply tries again.
            local host = CreateFrame("Frame", nil, button)
            host:SetAllPoints(ub)
            d.ufCbState = {}
            d.ufCbHost = host
        end
        -- Armed before the first write on the host: a draw that throws partway
        -- still leaves the off branch able to clear whatever it drew.
        d.ufCbOn = true
        d.ufCbHost:SetFrameLevel(ub:GetFrameLevel() + 1)
        EllesmereUI.ApplySecretSafeBorderStyle(d.ufCbHost, d.ufCbState, cb.size, c.r, c.g, c.b, 1,
            cb.tex, cb.offX, cb.offY, cb.shX, cb.shY, "unitframes", cb.size, nil, cb.px)
        d.ufCbHost:Show()
    elseif d.ufCbOn then
        -- Size 0 hides every piece and drops the UI-scale re-apply registration.
        EllesmereUI.ApplySecretSafeBorderStyle(d.ufCbHost, d.ufCbState, 0, 0, 0, 0, 0, "solid")
        d.ufCbHost:Hide()
        -- Disarmed only once the hide landed: a denied call re-runs this at the lift.
        d.ufCbOn = nil
    end

    -- The portrait's Outer Ring (its texture on the backdrop, backdrop._outerRing)
    -- gets the same copy while it shows: the ring's own art laid on the ring's own
    -- rect (anchor-derived, so size and position follow it), on a holder over the
    -- portrait backdrop (a detached backdrop sits at frame+15, over the unified
    -- border and its copy): one level up, or four with Show Icon on Portrait,
    -- whose cast icon lifts the ring to the backdrop's +3 while it shows
    -- (EUI_UnitFrames_Castbar.lua). Set here once per restyle, never per cast:
    -- a slot child's level cannot be written while auras are secret.
    local bd = ub and uf.Portrait and uf.Portrait.backdrop
    local ring = bd and bd._outerRing
    if ring and ring:IsShown() and bd:IsShown() then
        if not d.ufRingHost then
            local host = CreateFrame("Frame", nil, button)
            local rt = host:CreateTexture(nil, "OVERLAY", nil, 7)
            rt:SetAllPoints(host)
            d.ufRingTex = rt
            d.ufRingHost = host
        end
        local host = d.ufRingHost
        if d.ufRingAnchor ~= ring then
            host:ClearAllPoints()
            host:SetAllPoints(ring)
            d.ufRingAnchor = ring
        end
        d.ufRingOn = true
        host:SetFrameLevel(bd:GetFrameLevel() + (style.ringLift or 1))
        local art = ring:GetTexture()
        if d.ufRingArt ~= art then
            d.ufRingTex:SetTexture(art)
            d.ufRingArt = art
        end
        d.ufRingTex:SetVertexColor(c.r, c.g, c.b, 1)
        host:Show()
    elseif d.ufRingOn then
        d.ufRingHost:Hide()
        d.ufRingOn = nil
    end

    -- Only enabled, displayed separators get copies. The inactive by-me twin
    -- and disabled custom-border mode clear any copies they previously drew.
    if ub or d.ufPowerSeam or d.ufPortraitSeam then
        ApplyDispelSeparatorCopy(button, d, "ufPowerSeam", ub and uf.Power and uf.Power._pbSeam, c)
        ApplyDispelSeparatorCopy(button, d, "ufPortraitSeam", ub and uf._portraitSeparator, c)
    end

    -- Type Icon Position: the type's icon on a corner of the health bar (Raid
    -- Frames parity). Only the live twin carries style.icon. health+LIFT+level
    -- (frame+21..+25) draws it over the border and the texts (frame+20), in
    -- the Magic > ... > Bleed order, at most level with the raid marker.
    local ic = style.icon
    if ic then
        if not d.ufIconHost then
            local host = CreateFrame("Frame", nil, button)
            local tex = host:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints(host)
            d.ufIconTex = tex
            d.ufIconHost = host
        end
        local host = d.ufIconHost
        host:SetFrameLevel(health:GetFrameLevel() + TypeIcons.LIFT + (style.level or 1))
        d.ufIconTex:SetAtlas(ic.atlas)
        host:SetSize(ic.size, ic.size)
        host:ClearAllPoints()
        host:SetPoint(ic.corner, health, ic.corner, ic.offX, ic.offY)
        host:Show()
    elseif d.ufIconHost then
        d.ufIconHost:Hide()
    end
end

-- Type Icon Position Growth Direction ("none" keeps the stacked slot icons):
-- the icons move to a row of their own, one engine group per type in DISPEL_SLOTS
-- order (Magic first), each capped at one icon, so every type present shows once
-- and the engine packs the shown ones from the Type Icon Position point. A cell
-- draws its type's atlas, as the stacked icons do; no aura data is read. "Only
-- Dispellable by You" picks each type's plain or by-me group, as the slot twins.
function TypeIcons.StyleKey(slotKey)
    return "uf:player:dispelicon:" .. slotKey
end

-- applyExtra: the cell's icon host, made on the first run (the creation window,
-- the only one that may anchor to the cell), with its type's art at the stacked
-- icons' level.
function TypeIcons.ApplyCell(button, d, style)
    local host = d.ufRowIconHost
    if not host then
        host = CreateFrame("Frame", nil, button)
        host:SetAllPoints(button)
        host:EnableMouse(false)
        d.ufRowIconTex = host:CreateTexture(nil, "ARTWORK")
        d.ufRowIconTex:SetAllPoints(host)
        d.ufRowIconHost = host
    end
    d.ufRowIconTex:SetAtlas(style.atlas)
    local health = style.healthFrame
    if health then host:SetFrameLevel(health:GetFrameLevel() + TypeIcons.LIFT + (style.level or 1)) end
end

-- Declared at cap 0, so no cell exists until a debuff of its type shows.
function TypeIcons.CreateRow(frame, entry)
    if entry.dispelIconsBuilt then return end
    local container = entry.dispelIcons
    if not container then
        container = AK.CreateContainerShell(frame, { point = { "CENTER", frame, "CENTER" } })
        entry.dispelIcons = container
    end
    for i = 1, #DISPEL_SLOTS do
        local slot = DISPEL_SLOTS[i]
        local cand = { includeDispelTypes = { [DISPEL_TYPE_TOKENS[slot.key]] = true } }
        for t = 1, 2 do
            local key = (t == 1) and slot.key or (slot.key .. "_byme")
            if not container:HasAuraGroup(key) then
                AK.AddGroupToContainer(container, {
                    key = key, maxFrameCount = 0, candidateFilters = cand,
                    filter = (t == 1) and { "HARMFUL" } or { "HARMFUL", "RAID_PLAYER_DISPELLABLE" },
                    style = TypeIcons.StyleKey(slot.key),
                })
            end
        end
    end
    AK.FinishContainer(container, "player")
    entry.dispelIconsBuilt = true
end

-- Anchors the row on the Type Icon Position point, grows it, and lights each
-- type's live group at one icon.
function TypeIcons.LayoutRow(frame, entry, p)
    local container, health = entry.dispelIcons, frame.Health
    if not (container and health) then return end
    local point = (p.dispelIconPosition or "right"):upper()
    local grow = TypeIcons.GROW[p.dispelIconGrowth or "none"] or "LEFT"
    local size = p.dispelIconSize or 16
    local gap = EllesmereUI.PP.FromPixels(1)
    container:ClearAllPoints()
    container:SetPoint(point, health, point, p.dispelIconOffsetX or 0, p.dispelIconOffsetY or 0)
    AK.SetContainerAnchor(container, point)
    local vertical = grow == "UP" or grow == "DOWN"
    local gX = vertical and (point:find("LEFT") and "RIGHT" or "LEFT") or grow
    local gY = vertical and grow or (point:find("BOTTOM") and "UP" or "DOWN")
    AK.SetContainerRowWidth(container, vertical and (size + 0.4) or nil)
    AK.SetContainerGrowth(container, FlowDir(gX), FlowDir(gY))
    local layout = { elementWidth = size, elementHeight = size, elementSpacing = gap, lineSpacing = gap }
    local byMe = p.dispelOverlayByMe == true
    for i = 1, #DISPEL_SLOTS do
        local key = DISPEL_SLOTS[i].key
        local byMeLive = byMe and not TokenBlindDispelSlot(key)
        container:SetAuraGroupLayout(key, layout)
        container:SetAuraGroupLayout(key .. "_byme", layout)
        AK.SetGroupCap(container, key, byMeLive and 0 or 1)
        AK.SetGroupCap(container, key .. "_byme", byMeLive and 1 or 0)
    end
end

-- `fill` picks the overlay set's key, otherwise the decoration set's.
local function DispelStyleKey(slotKey, fill)
    return (fill and "uf:player:dispelfill:" or "uf:player:dispel:") .. slotKey
end

-- Color Custom Borders is live: the toggle, over a custom border (runtime twin
-- of the options gate; a saved true stands down under a stock style, a Solid
-- Border Style or Border Size 0).
local function DispelCustomBorderOn(p)
    return p.dispelCustomBorder == true and ns.UF_CustomBorderOn(p.player)
end

-- Returns decoration shown, overlay shown. The decoration set shows while
-- Color Custom Borders or the type icon needs it, the overlay set while an
-- overlay mode is picked; off (the default), a container stays hidden and
-- parses nothing.
local function DispelSlotsShown(p)
    local icons = p.showDispelIcons == true
    local grow = icons and (p.dispelIconGrowth or "none") ~= "none"
    return DispelCustomBorderOn(p) or (icons and not grow),
        (p.dispelOverlay or "none") ~= "none", grow
end

local function BuildDispelStyles(frame)
    local p = ns.UF_GetProfile and ns.UF_GetProfile()
    if not p then return false end
    local mode = p.dispelOverlay or "none"
    -- "Only Dispellable by You": slot filters are fixed at declaration and
    -- containers are never swapped (engine buttons leak), so BOTH filter
    -- variants exist as slots from creation and the INACTIVE variant is
    -- styled to opacity 0. Toggling the option only restyles.
    local byMe = p.dispelOverlayByMe == true
    local op = p.dispelOverlayOpacity or 100
    -- Color Custom Borders: the player frame border's own ApplyBorderStyle
    -- inputs, so each type's copy matches it (read-only, shared by the slots).
    local customBorder
    if DispelCustomBorderOn(p) then
        local s = p.player
        local bs = s.borderSize or 1
        local btex = s.borderTexture
        customBorder = {
            size = bs, tex = btex,
            offX = s.borderTextureOffset, offY = s.borderTextureOffsetY,
            shX = s.borderTextureShiftX, shY = s.borderTextureShiftY,
            px = EllesmereUI.BorderPx(s.borderSizePx, bs, btex),
        }
    end
    -- The Outer Ring copy's lift over the portrait backdrop (ApplyDispelSlotStyle).
    local ringLift = (customBorder and ns.UF_CastIconOnPortrait("player", p.player)) and 4 or 1
    -- Type Icon Position: one geometry for every type's icon (its art per slot).
    -- A Growth Direction moves the icons to their own row (TypeIcons.CreateRow).
    local iconCorner = p.showDispelIcons == true and (p.dispelIconGrowth or "none") == "none"
        and (p.dispelIconPosition or "right"):upper() or nil
    local rowSize = p.dispelIconSize or 16
    for i = 1, #DISPEL_SLOTS do
        local slot = DISPEL_SLOTS[i]
        -- A type the engine token can never match keeps using the PLAIN slot in
        -- "by me" mode: its by-me twin stays dark and would swallow the setting
        -- entirely.
        local tokenBlind = TokenBlindDispelSlot(slot.key)
        local byMeLive = byMe and not tokenBlind
        local col = p[slot.colorKey]
        local color = { r = col and col.r or slot.fallback[1], g = col and col.g or slot.fallback[2], b = col and col.b or slot.fallback[3] }
        local icon = iconCorner and {
            atlas = slot.atlas, corner = iconCorner, size = p.dispelIconSize or 16,
            offX = p.dispelIconOffsetX or 0, offY = p.dispelIconOffsetY or 0,
        } or nil
        -- Plain twin, then the by-me twin. The overlay, the border copy and the
        -- type icon ride the live twin only; the inactive one draws nothing.
        for t = 1, 2 do
            local key = (t == 1) and slot.key or (slot.key .. "_byme")
            local live = (t == 2) == byMeLive
            AK.styles[DispelStyleKey(key)] = {
                width = 1, height = 1,
                noRegions = true,
                mode = "none",
                color = color,
                level = slot.level,
                healthFrame = frame.Health,
                unitFrame = frame,
                customBorder = live and customBorder or nil,
                ringLift = ringLift,
                icon = live and icon or nil,
                applyExtra = ApplyDispelSlotStyle,
            }
            AK.styles[DispelStyleKey(key, true)] = {
                width = 1, height = 1,
                noRegions = true,
                fillSet = true,
                mode = mode,
                color = color,
                opacity = live and op or 0,
                level = slot.level,
                healthFrame = frame.Health,
                roundOwner = frame,
                applyExtra = ApplyDispelSlotStyle,
            }
        end
        -- The Growth Direction row's cells for this type (both twins).
        AK.styles[TypeIcons.StyleKey(slot.key)] = {
            width = rowSize, height = rowSize,
            noRegions = true,
            noTooltips = true,
            atlas = slot.atlas,
            level = slot.level,
            healthFrame = frame.Health,
            applyExtra = TypeIcons.ApplyCell,
        }
    end
    return DispelSlotsShown(p)
end

-- One set: the decoration set (fill false) on the unit frame, or the overlay
-- set (fill true) under the health bar, inside the bar clip with the absorbs
-- (section header). Built once and kept; `<field>Adds` counts the set's
-- completed slot declarations, so a resumed build skips what already landed
-- instead of re-declaring existing slot keys.
local function CreateDispelSet(frame, entry, fill)
    local field = fill and "dispelFill" or "dispel"
    if entry[field .. "Built"] then return end
    local addsField = field .. "Adds"
    local container = entry[field]
    if not container then
        container = AK.CreateContainerShell(fill and frame.Health or frame, {
            point = { "CENTER", frame, "CENTER" },
        })
        -- Stashed BEFORE the slot adds so a watchdog-killed build resumes on
        -- the same container instead of birthing a second one.
        entry[field] = container
    end

    local n = 0
    for i = 1, #DISPEL_SLOTS do
        local slot = DISPEL_SLOTS[i]
        local function ParkSlot(slotButton)
            -- Park the slot button on the health bar center (the overlay textures
            -- anchor to the health bar independently). Anchored HERE, inside the
            -- creation window: SetPoint on the returned button is denied while
            -- auras are secret (12.1 button access restriction), and this build
            -- path runs on in-instance reloads.
            slotButton:SetPoint("CENTER", frame.Health or frame, "CENTER")
        end
        n = n + 1
        if n > (entry[addsField] or 0) then
            AK.AddSlotToContainer(container, {
                key = slot.key,
                filter = { "HARMFUL" },
                candidateFilters = { includeDispelTypes = { [DISPEL_TYPE_TOKENS[slot.key]] = true } },
                style = DispelStyleKey(slot.key, fill),
                extraInit = ParkSlot,
            })
            entry[addsField] = n
        end
        -- "Only Dispellable by You" variant: identical slot with the engine
        -- by-me filter token added. Declared upfront -- slot filters cannot
        -- change after declaration -- and mutually exclusive with the plain
        -- slot via its style (BuildDispelStyles blanks the inactive one).
        n = n + 1
        if n > (entry[addsField] or 0) then
            AK.AddSlotToContainer(container, {
                key = slot.key .. "_byme",
                filter = { "HARMFUL", "RAID_PLAYER_DISPELLABLE" },
                candidateFilters = { includeDispelTypes = { [DISPEL_TYPE_TOKENS[slot.key]] = true } },
                style = DispelStyleKey(slot.key .. "_byme", fill),
                extraInit = ParkSlot,
            })
            entry[addsField] = n
        end
    end
    AK.FinishContainer(container, "player")
    entry[field .. "Built"] = true
end

-- Builds a set the first time its feature is on (decorated from the current
-- styles: callers run BuildDispelStyles first), then shows each built set
-- only while its feature is on; a hidden container parses nothing.
local function SyncDispelSets(frame, entry, decorShown, fillShown, iconsShown)
    if decorShown then CreateDispelSet(frame, entry, false) end
    if fillShown then CreateDispelSet(frame, entry, true) end
    if iconsShown and not entry.dispelIconsBuilt then
        TypeIcons.CreateRow(frame, entry)
        local p = ns.UF_GetProfile and ns.UF_GetProfile()
        if p then TypeIcons.LayoutRow(frame, entry, p) end
    end
    if entry.dispel then entry.dispel:SetShown(decorShown and true or false) end
    if entry.dispelFill then entry.dispelFill:SetShown(fillShown and true or false) end
    if entry.dispelIcons then entry.dispelIcons:SetShown(iconsShown and true or false) end
end

local function DispelFP(p, frame)
    -- The poison capability is a talent (Poison Cleansing Totem), so it rides
    -- the fingerprint; race can't change mid-session.
    -- Color Custom Borders copies the frame border, so while it is on every input
    -- the copy reads counts too: the border keys; the strata (a strata change
    -- re-stacks child levels); the portrait mode and side (an inside 3D portrait
    -- lifts the unified border to frame+20); the portrait and Outer Ring keys
    -- that decide whether the ring copy shows and which art it takes; and Show
    -- Icon on Portrait, which lifts the ring copy over the cast icon's overlay.
    -- Separator
    -- visibility and orientation changes must restyle their copies too; their
    -- dimensions follow the source texture anchors without a restyle.
    local s = p.player
    local cb = p.dispelCustomBorder == true and s ~= nil
    local fp = FP(p.dispelOverlay, p.dispelOverlayOpacity, p.dispelOverlayByMe == true,
        TokenBlindDispelSlot("poison") and 1 or 0,
        CK(p.dispelColorMagic), CK(p.dispelColorCurse),
        CK(p.dispelColorDisease), CK(p.dispelColorPoison), CK(p.dispelColorBleed),
        cb, cb and FP(s.borderSize, s.borderTexture, s.borderSizePx,
            s.borderTextureOffset, s.borderTextureOffsetY, s.borderTextureShiftX,
            s.borderTextureShiftY, s.borderBehind, p.frameStrata, s.frameStrata,
            s.portraitMode, s.portraitSide, p.portraitStyle, s.portraitStyle, s.showPortrait,
            s.portraitSize, s.detachedPortraitShape, s.detachedPortraitOuterRing,
            s.detachedPortraitOuterRingScale, s.borderPowerSeam, s.powerPosition,
            s.powerHeight, s.portraitSeparator, ns.UF_CastIconOnPortrait("player", s)) or false)
    -- Type Icon Position: marked only while on, so an off print stays as it was.
    if p.showDispelIcons == true then
        fp = fp .. "|ti|" .. FP(p.dispelIconPosition, p.dispelIconSize,
            p.dispelIconOffsetX, p.dispelIconOffsetY, p.dispelIconGrowth)
    end
    -- The health bar's level: the slot buttons copy it only on a restyle, and
    -- the overlay must stay under the absorbs at hpBar+1.
    local health = frame and frame.Health
    if health then
        fp = fp .. "|hl|" .. health:GetFrameLevel()
    end
    return fp
end

local function ReloadDispelSlots(frame, entry)
    -- The build's dispel stage makes the styles; nothing to reload before it.
    if not entry.dispelDone then return end
    local p = ns.UF_GetProfile and ns.UF_GetProfile()
    if not p then return end
    local v = DispelFP(p, frame)
    if ufFP.dispel ~= v then
        ufFP.dispel = v
        BuildDispelStyles(frame)
        for i = 1, #DISPEL_SLOTS do
            local key = DISPEL_SLOTS[i].key
            AK.RestyleSoon(DispelStyleKey(key))
            AK.RestyleSoon(DispelStyleKey(key .. "_byme"))
            AK.RestyleSoon(DispelStyleKey(key, true))
            AK.RestyleSoon(DispelStyleKey(key .. "_byme", true))
            AK.RestyleSoon(TypeIcons.StyleKey(key))
        end
        if entry.dispelIconsBuilt then TypeIcons.LayoutRow(frame, entry, p) end
    end
    -- A set turned on for the first time is built here, from the styles just
    -- made current.
    SyncDispelSets(frame, entry, DispelSlotsShown(p))
end

-- Options-panel poke (via ns.UpdatePlayerDispelOverlay): re-run the
-- fingerprinted dispel reload for the live player frame so dropdown/cog
-- edits apply without waiting for a full container pass.
function ns.UF_ReloadPlayerDispelSlots()
    local entry = registry.player
    if entry and entry.frame and not entry.building then
        ReloadDispelSlots(entry.frame, entry)
    end
end

-- The poison capability behind UF_TokenBlindDispel is a talent (Poison
-- Cleansing Totem). Talent edits fire no spec event, and IsSpellKnown can lag
-- the trait event itself (the spellbook grant lands with SPELLS_CHANGED), so
-- shamans re-check on both; the reload runs only when the cached capability
-- actually flips. No combat gate: the restyle routes through AK.RestyleSoon,
-- whose worker defers secrecy-denied writes to the restriction-lift re-queue.
do
    local _, class = UnitClass("player")
    if class == "SHAMAN" then
        local ev = CreateFrame("Frame")
        ev:RegisterEvent("TRAIT_CONFIG_UPDATED")
        ev:RegisterEvent("SPELLS_CHANGED")
        ev:SetScript("OnEvent", function()
            if ns.UF_RefreshPoisonTotem and ns.UF_RefreshPoisonTotem() then
                ns.UF_ReloadPlayerDispelSlots()
            end
        end)
    end
end

-- Boss preview (fake auras) suppresses the real containers; ReloadFrames
-- restores them when the preview ends.
function ns.UF_HideAuraContainers(frame)
    for _unitKey, entry in pairs(registry) do
        if entry.frame == frame then
            if entry.buffs then entry.buffs:Hide() end
            if entry.debuffs then entry.debuffs:Hide() end
            -- Hidden outside the fingerprinted flow: the next reload must
            -- re-drive visibility even if no setting changed.
            entry.previewHid = true
            return
        end
    end
end

function ns.UF_ReloadAuraContainers(frame, unit)
    local s = SettingsFor(unit)
    local entry = registry[unit]
    if not s or not entry then return end
    -- Still under construction by the deferred stepper: its final stage
    -- runs this reload once the containers are complete.
    if entry.building then return end

    if unit:match("^boss") and ns._bossPreviewActive then
        if entry.buffs then entry.buffs:Hide() end
        if entry.debuffs then entry.debuffs:Hide() end
        entry.previewHid = true
        return
    end

    local font = (EllesmereUI.GetFontPath("unitFrames")) or ""
    -- Containers hidden outside the fingerprinted flow (boss preview) must
    -- re-drive anchor/config/visibility even with matching fingerprints.
    -- cfgDirty: the degradation-recovery lane below (cinematic/faction/
    -- vehicle) needs the same force -- re-setting candidates is what makes
    -- the engine re-honor spell-ID filters after an assistability flip, and
    -- the fingerprints never change across one.
    local forceCfg = (entry.previewHid or entry.cfgDirty) and true or false
    entry.previewHid = nil
    entry.cfgDirty = nil

    local anyOn = false
    -- A merged stack's leader goes first: it moves to the frame before the other
    -- row rides it. A rider placed while the leader still hangs from it (the
    -- merge just changed direction) would be a circular anchor.
    local lead = MergeLead(unit, s)
    for pass = 1, 2 do
        local base = ((pass == 1) == (lead == "buffs")) and "HELPFUL" or "HARMFUL"
        local field = Pick(base == "HELPFUL", "buffs", "debuffs")
        local key = StyleKey(unit, base)
        local st = ufFP[key]
        if not st then st = {}; ufFP[key] = st end

        -- Restyle only when the built style actually differs; the deferred
        -- time-sliced restyler spreads the button decoration work out.
        local style = BuildStyle(unit, base, s, entry.frame)
        local styleV = StyleTableFP(style, font)
        if st.style ~= styleV then
            st.style = styleV
            AK.styles[key] = style
            AK.RestyleSoon(key)
        end
        if base == "HARMFUL" then OwnBig.Register(unit, s, entry.frame, font) end
        if base == "HELPFUL" and unit ~= "player" then
            PurgeGlow.Register(unit, s, entry.frame, font)
            -- Stamped here as well as in BuildChain: Only Tracked Auras on a
            -- friend skips BuildChain, and PurgeGlow.Check compares with it.
            local pgOn = PurgeGlow.On(unit, s)
            PurgeGlow.SetWatch(unit, pgOn)
            if pgOn then PurgeGlow.Friendly(unit) end
            -- Buff Tracked Auras: hold the unit's friendly watch while it has
            -- lists, and stamp the friendly answer this pass builds with, so
            -- BuffTrack.Check compares against what is actually configured.
            local btOn = BuffTrack.On(unit, s)
            BuffTrack.SetWatch(unit, btOn)
            if btOn then BuffTrack.Friendly(unit) end
        end

        -- Groups are ADDITIVE and the container is NEVER swapped: a changed chain
        -- declares any missing groups on the existing container (combat-legal --
        -- probe T1/T1b), and the config pass zeroes whatever fell out of the active
        -- set. The old swap path permanently leaked a 10-button batch per group per
        -- toggle (engine frames are never freed).
        local chain = ChainFor(unit, base, s)
        local sig = ChainSignature(chain)
        local force = forceCfg
        local container = entry[field]
        local declared = (entry.groups and entry.groups[field]) or {}
        -- An element that is off declares nothing and leaves its signature
        -- unstamped, so the first pass that sees it on declares what its chain
        -- needs (then the config pass below shows it, which registers its
        -- UNIT_AURA). Additive declaration requires the REAL registry:
        -- declaring into a fallback table would lose track and double-declare
        -- next change.
        local on = SideOn(unit, base, s)
        if on then anyOn = true end
        if on and entry.sig[field] ~= sig and container and entry.groups then
            -- The plain catch-all only for an empty chain: there it is the
            -- group that shows (a non-player buff element, see
            -- ApplyGroupConfig), or, showing nothing, it still gives the
            -- container the layout aspect the engine requires before the other
            -- container may ride it (a merged stack, MergeLead). A chain with
            -- links never shows it (Show All's own
            -- "all" link is declared with the chain). Purgeable Buff Glow
            -- splits a hostile unit's buffs into links, so that row declares
            -- its catch-all on the first friendly unit (once per session).
            if not declared.all and #chain == 0 then
                DeclareElementGroup(container, declared, key, "all", { base }, nil)
            end
            for i = 1, #chain do
                local c = chain[i]
                if not declared[c.key] then
                    local sk = key
                    if c.glow then sk = PurgeGlow.StyleKey(unit) end
                    if c.own then sk = OwnBig.StyleKey(unit) end
                    DeclareElementGroup(container, declared, sk, c.key, c.tokens, c.cand)
                end
            end
            -- Stamped once every group the chain needs is declared: a pass an
            -- error cut short declares the rest on the next one.
            entry.sig[field] = sig
            force = true
        end

        if container then
            local cfgV = CfgFP(unit, base, s, frame)
            if force or st.cfg ~= cfgV then
                st.cfg = cfgV
                -- self-skips on anchor "none"; `other` = the other element's container
                AnchorContainer(container, frame, unit, base, s, Pick(base == "HELPFUL", entry.debuffs, entry.buffs))
                ApplyGroupConfig(container, unit, base, s, chain, declared)
            end
        end
    end

    if unit == "player" then
        ReloadDispelSlots(frame, entry)
    elseif unit == "pet" then
        -- Re-parse on pet swaps only while the pet's EllesmereUI frame shows
        -- buffs or debuffs.
        PetSwap.Sync(anyOn and ns.GetUnitFrameSource("pet") == "eui")
    end
end

-- Resource-stack re-anchor (event-free). Bottom-anchored player auras reserve the
-- Resource Bars stack hanging below the frame (power / class resource / shapeshift
-- mana). Its footprint only changes on build / spec / form / expand / shift / options
-- -- all of which converge on Resource Bars' BuildBars(). Rather than have UnitFrames
-- watch a pile of game events, Resource Bars ARMS this one-shot throttle at the end of
-- BuildBars via EllesmereUI.UF_RequestResourceReanchor(). Arming reads no geometry; the
-- throttle's OnUpdate re-anchors once on the next frame, after the build has settled,
-- then disarms. Mirrors the reloadThrottle pattern in EUI_UnitFrames_OptionsSetup.lua. Zero cost when idle:
-- no registered events, and non-bottom-anchored players never arm anything. Per-bar
-- VISIBILITY modes (combat/target/group alpha) are intentionally NOT handled -- the
-- footprint (ERB_PlayerStackBars) is predicate-based, so alpha toggles do not move it.
-- The WoW Forever form power bar (EUI_UnitFrames_ForeverFormBar.lua) arms it too, when
-- it shows, hides or is laid out again.
do
    local function BottomAnchored(a) return a == "bottomleft" or a == "bottomright" end
    local function PlayerWantsStackReserve()
        if not (EllesmereUI.ERB_PlayerStackBars or ns.UF_ForeverFormBarShown) then return false end
        local s = SettingsFor("player")
        return s ~= nil and (BottomAnchored(s.debuffAnchor) or BottomAnchored(s.buffAnchor))
    end
    -- Cheap re-anchor: only the two player containers' SetPoint offsets change when the
    -- footprint moves, so re-run just AnchorContainer (reanchorOnly -- folds in
    -- ResourceStackBelowFrame, skips style/chain/group), never a full reload. Each call
    -- names the other container, which a merged stack's owner rides. Self-skips
    -- non-bottom anchors.
    local function reanchorPlayer()
        local entry = registry.player
        local frame = entry and entry.frame
        if not frame or entry.building then return end
        local s = SettingsFor("player")
        if not s then return end
        -- The debuffs let go first: they may still ride the buffs that are about
        -- to ride them (a merge that changed direction before its reload ran).
        if entry.debuffs then entry.debuffs:ClearAllPoints() end
        if entry.buffs then AnchorContainer(entry.buffs, frame, "player", "HELPFUL", s, entry.debuffs, true) end
        if entry.debuffs then AnchorContainer(entry.debuffs, frame, "player", "HARMFUL", s, entry.buffs, true) end
    end
    local pending = false
    local throttle = CreateFrame("Frame")
    throttle:Hide()
    throttle:SetScript("OnUpdate", function(self)
        self:Hide()            -- disarm FIRST so we fire exactly once per arm (an error
        pending = false        -- below then cannot latch it)
        reanchorPlayer()
    end)
    -- Armed (by Resource Bars' BuildBars, or anyone) when the footprint may have changed.
    -- Coalesces many arms in one frame into a single re-anchor; gated so idle/irrelevant
    -- configs do nothing and register nothing.
    function EllesmereUI.UF_RequestResourceReanchor()
        if pending or not PlayerWantsStackReserve() then return end
        pending = true
        throttle:Show()
    end
end

-- Dynamic unit tokens ("target", "focus", "bossN") re-resolve silently: the
-- engine only re-parses on UNIT_AURA or show/hide, so a target swap while the
-- frame stays shown would display the previous unit's auras. Blizzard's own
-- container exposes UpdateAllAuras for exactly this; poke it on unit changes.
local function RefreshUnit(unitKey)
    local entry = registry[unitKey]
    if not entry or entry.building then return end
    if entry.buffs then entry.buffs:UpdateAllAuras() end
    if entry.debuffs then entry.debuffs:UpdateAllAuras() end
    if entry.dispel then entry.dispel:UpdateAllAuras() end
    if entry.dispelFill then entry.dispelFill:UpdateAllAuras() end
    if entry.dispelIcons then entry.dispelIcons:UpdateAllAuras() end
end
-- Target of Target / Focus Target: the engine file calls it when their occupant changes.
ns.UF_RefreshUnitAuras = RefreshUnit

-- Pet swap (a different pet summoned while one is out): the frame stays shown
-- and the token stays "pet", so the containers see no show/hide and keep the
-- old pet's auras until a full re-parse (Blizzard's own pet frame re-reads its
-- auras on every UNIT_PET). UpdateAllAuras is a dirty mark the container
-- drains once on its next visible frame, so a burst costs one parse.
-- Registered only while the pet's reload holds it on.
function PetSwap.Sync(on)
    on = on and true or false
    if PetSwap.on == on then return end
    PetSwap.on = on
    local f = PetSwap.frame
    if on then
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", function() RefreshUnit("pet") end)
            PetSwap.frame = f
        end
        f:RegisterUnitEvent("UNIT_PET", "player")
    elseif f then
        f:UnregisterEvent("UNIT_PET")
    end
end

-- Degradation recovery for the PLAYER frame's containers: cinematics
-- (UNIT_FACTION fires for every unit at start+end while assistability
-- briefly drops; UNIT_FLAGS does NOT fire -- authors-channel etrace,
-- 2026-08-13), addon-cancelled cinematics (CINEMATIC_STOP's hide/re-show
-- can parse mid-degradation), and vehicles (assistability stays down for
-- the whole ride) all silently disable spell-ID candidate filters
-- engine-side -- the player buff chain's Extra Spells / filter includes
-- degrade to the FULL buff set, and no aura edge is guaranteed to follow
-- the restore. Same trigger set as the PAB lane and the RF assist gate.
-- Recovery = BOTH levers, coalesced one tick after each edge: a forced
-- config pass (cfgDirty -- re-setting candidates is what makes the engine
-- re-honor them) plus a reparse. Cost while idle: a handful of registered
-- events that fire only on cinematics/faction flips/vehicle transitions.
do
    local pending = false
    local w = CreateFrame("Frame")
    w:RegisterUnitEvent("UNIT_FACTION", "player")
    w:RegisterEvent("CINEMATIC_STOP")
    w:RegisterUnitEvent("UNIT_ENTERING_VEHICLE", "player")
    w:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
    w:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
    w:SetScript("OnEvent", function(_, event)
        if pending then return end
        pending = true
        C_Timer.After(0, function()
            pending = false
            -- The player's own faction/PvP flip changes whether the target and
            -- focus can be assisted: re-check the Tracked Auras gate (a no-op
            -- unless that unit holds include groups and the answer flipped).
            IncGate.Apply("target")
            IncGate.Apply("focus")
            PurgeGlow.Check("target")
            PurgeGlow.Check("focus")
            BuffTrack.Check("target")
            BuffTrack.Check("focus")
            local entry = registry.player
            if not entry or entry.building then return end
            entry.cfgDirty = true
            if entry.frame and ns.UF_ReloadAuraContainers then
                ns.UF_ReloadAuraContainers(entry.frame, "player")
            end
            RefreshUnit("player")
        end)
    end)
end

-- The 12.1 ping-receiver strip workaround lived here until build 68914
-- fixed SendUnitPing upstream (PingManager securecopys the receiver info at
-- the secure boundary); contextual pings on our frames are legal again.

local unitWatcher = CreateFrame("Frame")
unitWatcher:RegisterEvent("PLAYER_TARGET_CHANGED")
unitWatcher:RegisterEvent("PLAYER_FOCUS_CHANGED")
unitWatcher:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
unitWatcher:SetScript("OnEvent", function(_, event)
    -- The Tracked Auras gate first (a friendly/hostile flip re-configures the
    -- debuff groups), then the one re-parse.
    if event == "PLAYER_TARGET_CHANGED" then
        IncGate.Apply("target", true)
        PurgeGlow.Check("target", true)
        BuffTrack.Check("target", true)
        RefreshUnit("target")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        IncGate.Apply("focus", true)
        PurgeGlow.Check("focus", true)
        BuffTrack.Check("focus", true)
        RefreshUnit("focus")
    else
        for i = 1, 5 do RefreshUnit("boss" .. i) end
    end
end)

-- Called by the main file at the end of every real (throttled) reload pass.
-- A direct call, not a wrap: ns.ReloadFrames is a throttle-arming stub that
-- gets (re)assigned during login setup, which makes wrap timing unreliable.
function ns.UF_ReloadAllAuraContainers()
    for unitKey, entry in pairs(registry) do
        if entry.frame then
            ns.UF_ReloadAuraContainers(entry.frame, unitKey)
        end
    end
end

-- Colors page edits (swatches, darken, resets, profile switches) all end in
-- ApplyColorsToOUF. Once a Class-mode purge glow was built, a changed class
-- color re-runs the reload; the purge print carries the color, so only
-- that glow style restyles. Calls in one frame (a profile switch can make
-- two) collapse into one check on the next frame: the flush frame stays
-- hidden until a call and hides itself before working.
do
    local flush = CreateFrame("Frame")
    flush:Hide()
    flush:SetScript("OnUpdate", function(self)
        self:Hide()
        local r0 = PurgeGlow.ccR
        if r0 == nil then return end
        local r, g, b = EllesmereUI.Glows.ResolveColor("class")
        if r ~= r0 or g ~= PurgeGlow.ccG or b ~= PurgeGlow.ccB then
            ns.UF_ReloadAllAuraContainers()
        end
    end)
    hooksecurefunc(EllesmereUI, "ApplyColorsToOUF", function()
        if PurgeGlow.ccR ~= nil then flush:Show() end
    end)
end

-- Cast bar settle: the bar's saved position is applied by the unlock system's
-- deferred login pass (EUI_UnlockMode.lua fires it ~1.5s after
-- PLAYER_ENTERING_WORLD, or CDM owns it), which lands AFTER these containers
-- anchored -- so the bottom-anchor reserve was decided against the bar's
-- provisional position. Re-run the pass once the positions are in, and again
-- whenever unlock mode closes (the bar may have been dragged into or out of the
-- strip below the frame). Both are no-ops unless the reserve actually changed:
-- UF_ReloadAuraContainers only re-anchors on a config fingerprint change.
-- A profile swap needs no trigger of its own: it runs through RefreshAllAddons
-- -> ReloadFrames, which ends in UF_ReloadAllAuraContainers already.
-- Cost: two login timers, one unlock listener. No per-frame work, no allocation
-- on any chatty event.
--
-- Deliberately NOT a hook on EllesmereUI._applySavedPositions: that field is
-- passed by reference into C_Timer.After by the action bars module
-- (EUI_ActionBars_Setup.lua), and replacing it there made that call raise.
do
    local pending = false
    local function Settle()
        pending = false
        ns.UF_ReloadAllAuraContainers()
    end
    local function Queue()
        if pending then return end
        pending = true
        C_Timer.After(0, Settle)
    end
    local settleWatcher = CreateFrame("Frame")
    settleWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    settleWatcher:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        -- Two passes: the first clears the unlock system's own deferred pass
        -- (~1.5s after this event), the second covers a CDM-owned run of it,
        -- which waits for async icon population and can land later. Whichever
        -- lands second is a no-op unless the reserve actually changed.
        C_Timer.After(2, Queue)
        C_Timer.After(5, Queue)
    end)
    EllesmereUI:RegisterUnlockModeListener("EUF_AuraContainers", function(unlockActive)
        if not unlockActive then Queue() end
    end)
end

-- One element shell, born directly on our frame (combat-legal since 68914).
local function AdoptShell(frame, unit, field)
    return AK.CreateContainerShell(frame, {
        point = { "CENTER", frame, "CENTER" }, -- provisional; reload anchors properly
    })
end

local ELEMENT_ORDER = { { "HELPFUL", "buffs" }, { "HARMFUL", "debuffs" } }

-- Builds one unit's containers as a RESUMABLE STEPPER: each invocation does one bounded
-- atom of work and returns "again" until done. The expensive atom is a single group
-- declaration (an eager 10-button engine batch through AuraKit's full region
-- initializer); running them one per invocation lets the shared worker's per-frame
-- budget apply between atoms, where the old whole-unit job could balloon past the
-- client watchdog under login contention ("script ran too long" -- and the killed job
-- left the unit half-built). Every stage is existence-guarded, so a watchdog-killed
-- invocation resumes cleanly: an aborted engine declare never stamps its
-- declared/progress mark, so it re-runs, or, when the engine had already
-- registered the group, DeclareElementGroup records it.
local function BuildUnitContainers(frame, unit)
    local s = SettingsFor(unit)
    if not (AK and s) then return end
    local entry = registry[unit]
    if entry and not entry.building then return end

    -- Stage 1: entry + both element shells (cheap; no engine batches;
    -- combat-legal since 68914).
    if not entry then
        -- Styles must exist before group declaration: initializeFrame
        -- consumes them for the pre-created button batches. Prime their
        -- fingerprints too: the final-stage reload would otherwise queue a
        -- restyle of buttons that were decorated from these exact tables.
        local font = (EllesmereUI.GetFontPath("unitFrames")) or ""
        for _, base in ipairs({ "HELPFUL", "HARMFUL" }) do
            local key = StyleKey(unit, base)
            local style = BuildStyle(unit, base, s, frame)
            AK.styles[key] = style
            ufFP[key] = { style = StyleTableFP(style, font) }
            if base == "HELPFUL" and unit ~= "player" then
                PurgeGlow.Register(unit, s, frame, font)
            else
                OwnBig.Register(unit, s, frame, font)
            end
        end

        entry = { frame = frame, building = true, sig = {}, groups = { buffs = {}, debuffs = {} } }
        entry.buffs = AdoptShell(frame, unit, "buffs")
        entry.debuffs = AdoptShell(frame, unit, "debuffs")
        registry[unit] = entry
        -- Tracked Auras gate: a focus coming back into range (or any unit
        -- appearing without a change event) shows the frame through unit
        -- watch, so re-check there; the container parses on its next update,
        -- after this. A no-op unless the unit holds include groups.
        if (unit == "target" or unit == "focus") and not IncGate.hooked[frame] then
            IncGate.hooked[frame] = true
            frame:HookScript("OnShow", function() IncGate.Apply(unit); PurgeGlow.Check(unit); BuffTrack.Check(unit) end)
        end
        return "again"
    end

    -- Stage 2: one missing group declaration per invocation (the expensive
    -- atom), for the elements that are on (SideOn, re-read every atom): an
    -- element that is off declares nothing until a reload sees it on.
    for e = 1, 2 do
        local base, field = ELEMENT_ORDER[e][1], ELEMENT_ORDER[e][2]
        if SideOn(unit, base, s) then
            local chain = ChainFor(unit, base, s)
            local declared = entry.groups[field]
            local styleKey = StyleKey(unit, base)
            -- The plain catch-all only for an empty chain, where it is the
            -- group that shows or, showing nothing, still gives the container
            -- its layout aspect (see the reload's declaration).
            if not declared.all and #chain == 0 then
                DeclareElementGroup(entry[field], declared, styleKey, "all", { base }, nil)
                return "again"
            end
            for i = 1, #chain do
                local c = chain[i]
                if not declared[c.key] then
                    local sk = styleKey
                    if c.glow then
                        sk = PurgeGlow.StyleKey(unit)
                        -- The capability can arrive between stages (spellbook
                        -- ready after stage 1): never declare against a missing style.
                        if not AK.styles[sk] then
                            PurgeGlow.Register(unit, s, frame,
                                (EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames")) or "")
                        end
                    end
                    if c.own then
                        sk = OwnBig.StyleKey(unit)
                        if not AK.styles[sk] then
                            OwnBig.Register(unit, s, frame,
                                (EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("unitFrames")) or "")
                        end
                    end
                    DeclareElementGroup(entry[field], declared, sk, c.key, c.tokens, c.cand)
                    return "again"
                end
            end
        end
    end

    -- Stage 3: finish both containers (SetUnit + full refresh). Stamped
    -- after the calls; re-finishing on a resumed run is harmless.
    if not entry.finished then
        AK.FinishContainer(entry.buffs, unit)
        AK.FinishContainer(entry.debuffs, unit)
        entry.finished = true
        return "again"
    end

    -- Stage 4: player dispel styles, and the slot sets whose feature is on
    -- (batch-1 slot adds; each set resumable via its container and add
    -- count). A set that is off is built by the reload that first sees it on.
    if unit == "player" and not entry.dispelDone then
        local decorShown, fillShown, iconsShown = BuildDispelStyles(frame)
        SyncDispelSets(frame, entry, decorShown, fillShown, iconsShown)
        entry.dispelDone = true
        -- Prime the dispel fingerprint: creation just applied these exact
        -- settings, so the final-stage reload must not queue a redundant
        -- restyle (harmless noise OOC, but denied button writes when built
        -- under restriction -- the in-instance /reload case).
        local p = ns.UF_GetProfile and ns.UF_GetProfile()
        if p then ufFP.dispel = DispelFP(p, frame) end
        return "again"
    end

    -- Final stage: the first real reload stamps the signatures of the elements
    -- that are on (their additive path walks the declared sets as no-ops,
    -- unless one turned on mid-build) and force-applies anchor/config/
    -- visibility; an element that is off stays unstamped until a reload sees
    -- it on.
    entry.building = nil
    ns.UF_ReloadAuraContainers(frame, unit)
end

-- Deferred through the shared AuraKit build scheduler (budgeted per frame, never ticks
-- during loading screens; combat-runnable via the stash shells). One QUEUED job per
-- unit, but the job is a stepper: it returns "again" after each bounded atom (one
-- engine group batch) so the worker's budget check runs between atoms -- the return
-- propagates BuildUnitContainers' verdict.
function ns.UF_CreateAuraContainers(frame, unit)
    AK = AK or EllesmereUI.AuraKit
    if not (AK and AK.QueueBuildJob) then return end
    if registry[unit] or buildQueued[unit] then return end
    buildQueued[unit] = true
    AKWorker:Queue(function()
        buildQueued[unit] = nil
        return BuildUnitContainers(frame, unit)
    end, "uf:unit")
end
