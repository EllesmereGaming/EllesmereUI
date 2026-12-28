if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_RaidFrames_DebuffManager.lua
-- 12.1 Debuff Manager runtime: base-grid record union plus user-added tiles.
--
-- BASE GRID: one container group per enabled filter checkbox, negation-chained so an aura renders in exactly one
-- record wherever expressible. Priority order cc > dispel > raid > raidcombat: token records exclude higher-priority
-- ones via !TOKEN in declaration-fixed filter strings; typed-dispel has no token, excluded instead via
-- excludeDispelTypes (live candidates). Boolean records (boss/role, priority, canapply, nonplayer) negate every
-- enabled token record, so token records own their overlaps and boolean records fill in the rest. Candidate
-- booleans compare exactly in both directions (a false value is a real "not"), so boolean x boolean overlap is
-- partitionable: the boolean records rank Important > Boss > Role > Can Apply > Non-Player, each owning its
-- overlaps with every record ranked below it (see the ownership fold in BuildRecords).
--
-- MATCH ALL (dm.match == "all", All Debuffs off, 2+ show picks): the base show lane builds ONE conjunction record
-- (MatchSpec) instead of the per-category union; nil = Match Any = the union.
--
-- TILES: an "icons" tile CLAIMS a category, moving its record into the tile's own container (own anchor/size/cap)
-- while negation/exclude contributions stay global (negations read the EFFECTIVE set = base checkboxes OR claims),
-- so an aura still renders exactly once. Effect tiles (glow/square/healthcolor/bar) are ADDITIVE single-category
-- signals: no claim, may overlap icon displays by design, one re-filterable slot each (live-settable, no variant
-- churn). Tile containers persist per button (frames never freed); disabled/removed tiles park hidden, and a
-- hidden container unregisters its events (zero cost).
--
-- MATCH ALL INDICATORS (t.match == "all", 2+ show picks, All Debuffs off): a grid tile claims no category; it
-- renders ONE conjunction record and TAKES exactly that set from every other record (the hand-off: each record
-- splits into exact disjoint parts outside the set), so the rest of each picked category stays where it was.
-- Precedence: indicators over the base, more picks over fewer (ties by list order); crowd control stays with its
-- owner unless picked. An effect tile fires one conjunction slot instead of one slot per pick.
--
-- Base records render into the EXISTING per-button debuff container via the existing style/anchor/reload
-- machinery (shared integration sites live in the containers file); legacy preset groups park at 0. Settings live
-- at ns.db.profile.dmDebuff (shared raid/party/extra, absent = off = zero cost), all keys NEW/additive as a
-- nondestructive view over the existing debuff display keys (size/spacing/cap/position); legacy debuffFilter is
-- untouched and resumes control if the manager is disabled.

local _, ns = ...
local EllesmereUI = _G.EllesmereUI

local AK -- EllesmereUI.AuraKit, resolved at first use
-- Born in this module's main chunk, so the aura containers it builds bill this
-- module (AuraKit's shared build scheduler).
local AKWorker = EllesmereUI.AuraKit.NewBuildWorker()

local TYPED_DEBUFFS = { Magic = true, Curse = true, Disease = true, Poison = true, Bleed = true }

local CORNERS = {
    topleft = "TOPLEFT", top = "TOP", topright = "TOPRIGHT",
    left = "LEFT", center = "CENTER", right = "RIGHT",
    bottomleft = "BOTTOMLEFT", bottom = "BOTTOM", bottomright = "BOTTOMRIGHT",
}

-- Duration-bar frame levels relative to the unit button (BM bar Frame Level modes 1:1).
local BAR_FRAMELVL = {
    behindBorders = 7,   -- below the main border (+8)
    behindText    = 11,  -- below the name/health text carrier (+12)
    medium        = 13,  -- the aura band
    high          = 14,
    highest       = 15,
}

local function FlowDir(token)
    local FD = AnchorUtil.FlowDirection
    if token == "LEFT" then return FD.Left end
    if token == "UP" then return FD.Up end
    if token == "DOWN" then return FD.Down end
    return FD.Right
end

-------------------------------------------------------------------------------
-- Settings access
-------------------------------------------------------------------------------
local dmHeld   -- read in place of the live one, only inside ns.DM_TipModHold
local function DM()
    if dmHeld then return dmHeld end
    -- Exclude set is internal: only the hardcoded sated/always-hide presets are blacklistable (merged in
    -- BuildRecords). Saved dm.excludeSpellIDs / dm.excludeSeedV keys are inert orphans.
    local p = ns.db and ns.db.profile
    return p and p.dmDebuff
end

-- One-shot v2 filter-model upgrade per profile: checked categories now SUBTRACT from Show All instead of being
-- blocked by it. Old profiles carry add-mode category keys that Show All used to ignore; left alone they would
-- suddenly subtract content. Show All profiles reset every category key (nothing subtracted; cc nil = cc lead/glow group stays
-- on, see BuildRecords); add-mode profiles keep their selection with cc's old nil-means-on default materialized (nil now means unchecked everywhere).
local function EnsureFilterV2(dm)
    if dm.filtersV2 then return end
    dm.filtersV2 = true
    if dm.all ~= false then
        dm.boss, dm.role, dm.priority, dm.raid = nil, nil, nil, nil
        dm.raidcombat, dm.nonplayer, dm.dispel, dm.cc = nil, nil, nil, nil
    else
        dm.cc = (dm.cc ~= false) and true or nil
    end
end

-- One-shot lane split (per profile, after EnsureFilterV2): the base Filters
-- dropdown became two-lane (show/hide), so the single mode-dependent selection
-- splits into dm[cat] (SHOW lane) and dm.neg[cat] (HIDE lane). Show All
-- profiles' checked categories were subtracting -- move them to the hide lane
-- so record synthesis is bit-identical (incl. cc: checked-under-All meant "park
-- the cc group"); add-mode selections already mean SHOW and stay put.
local function EnsureFilterLanes(dm)
    if dm.lanesV1 then return end
    dm.lanesV1 = true
    if dm.all ~= false then
        local neg
        local function Move(cat)
            if dm[cat] == true then
                neg = neg or {}
                neg[cat] = true
                dm[cat] = nil
            end
        end
        Move("boss"); Move("role"); Move("priority"); Move("cc")
        Move("raid"); Move("raidcombat"); Move("dispel"); Move("nonplayer")
        if neg then dm.neg = neg end
    end
end

-- One-shot: maps the retired Auras-tab preset onto the manager, runs ONLY
-- while the profile has no dmDebuff yet (a brand-new profile maps nil/"all" preset to the defaults, harmless). No
-- display/style key mapping needed; the base grid reads legacy debuff keys directly (nondestructive view).
local function EnsureMigrated()
    local p = ns.db and ns.db.profile
    if not p then return end
    if p.dmDebuff then
        EnsureFilterV2(p.dmDebuff)
        EnsureFilterLanes(p.dmDebuff)
        return
    end
    local preset = p.debuffFilter
    local dm = { _fromPreset = preset or "default" }
    if preset == "raid" then
        dm.all = false
        dm.raid = true
        dm.raidcombat = true
    elseif preset == "dispellable" then
        dm.all = false
        dm.dispel = true
        dm.dispelMode = "you" -- the by-you token, 1:1 with the preset
    elseif preset == "none" then
        -- No disable concept: "none" = empty base grid (Show All + CC off).
        dm.all = false
        dm.cc = false
    end
    -- The retired dispellable-location split becomes a Dispellable icons tile at the old anchor, riding the
    -- "typed" dispel flavor (it covered exactly the TYPED debuffs, 1:1 parity).
    if preset ~= "none" and (p.dispellableDebuffLocation or "same") ~= "same" then
        local size = p.dispellableDebuffSize
        if not size or size <= 0 then size = p.debuffSize or 18 end
        dm.dispelMode = "typed"
        dm.tiles = { {
            id = 1, enabled = true, type = "icons",
            claim = { dispel = true },
            position = p.dispellableDebuffLocation,
            growDirection = p.dispellableDebuffGrowDirection or "CENTER",
            offsetX = p.dispellableDebuffOffsetX or 0,
            offsetY = p.dispellableDebuffOffsetY or 0,
            size = size,
            spacing = p.debuffSpacing or 1,
            cap = p.debuffCap or 3,
        } }
        dm.nextTileId = 2
    end
    p.dmDebuff = dm
    EnsureFilterV2(dm)
    EnsureFilterLanes(dm)
end

function ns.DM_Active()
    -- ALWAYS ON: the manager IS the 12.1 debuff system, no disable (an empty grid is expressed via filters); kept
    -- as a function for the containers delegation and as the migration hook. Show All + cc default on for legacy parity.
    EnsureMigrated()
    return true
end

-- Mirrors the containers file's tiny per-button helpers (that file is at its local cap; duplicating two 4-line lookups beats exporting them).
local function SettingsFor(d)
    if d._isParty then return ns._scaledPartyProxy end
    if d._isExtra then return ns._scaledExtraProxy end
    return ns._scaledProfile
end

local function ClassToken(d)
    if d._isParty then return "party" end
    if d._isExtra then return "extra" end
    return "raid"
end

-- Debuff Manager tile sizes live inside dmDebuff rather than as top-level
-- profile keys, so the raid-frame proxy cannot scale them through
-- INDICATOR_SCALE_KEYS. Keep their physical size on the same class-specific
-- scale as the base debuff grid. Snapped to whole physical pixels: styles,
-- flow layouts and row widths all take this one value.
local function EffectiveIconSizeForClass(rawSize, classToken)
    local scale
    if classToken == "party" then
        scale = ns._partyIndicatorScale or 1
    else
        scale = ns._indicatorScale or 1
        if classToken == "extra" then
            scale = scale * (ns._xfExtraRatio or 1)
        end
    end
    return ns.RFC_SnapSize((tonumber(rawSize) or 18) * scale)
end

local function EffectiveIconSize(d, rawSize)
    return EffectiveIconSizeForClass(rawSize, ClassToken(d))
end

local function StyleKeyFor(d)
    return "rf:debuff:" .. ClassToken(d)
end

-- The category vocabulary. token = filter-string routing (negatable); cand = candidate-boolean routing (exact in
-- both directions, a false value negates; never identity-gated -- the engine gates only spell-ID candidates).
local CATS = { "boss", "role", "priority", "cc", "raid", "raidcombat", "dispel", "nonplayer",
    -- Less common filters: the PLAYER token, one include map per dispel type, and
    -- the canApplyAura boolean. "From Any Player" is a FLAVOR of nonplayer
    -- (dm.nonplayerMode == "any"), never a category of its own: both sides share
    -- one engine field, so the dropdown keeps them mutually exclusive like the
    -- two dispel flavors.
    "castbyme", "magic", "curse", "poison", "disease", "bleed", "canapply" }
local LESS_CATS = { "castbyme", "magic", "curse", "poison", "disease", "bleed", "canapply" }
-- Per-type dispel categories: engine dispel name + a static single-type include
-- map per category (never mutated; type folds copy on write).
local TYPE_ORDER = { "magic", "curse", "poison", "disease", "bleed" }
local TYPE_CATS = { magic = "Magic", curse = "Curse", poison = "Poison", disease = "Disease", bleed = "Bleed" }
local TYPE_INCLUDE = {}
for cat, T in pairs(TYPE_CATS) do TYPE_INCLUDE[cat] = { [T] = true } end

-------------------------------------------------------------------------------
-- MATCH ALL (base show lane, dm.match == "all"): every show pick ANDs into ONE
-- record instead of one record per category. Live only with All Debuffs off and
-- 2+ show picks; anything else takes the union path unchanged. A spec is
-- { tok = { TOKEN = true|false }, cf = { field = bool }, inc = set, exc = set,
-- empty = bool }: MatchApply ANDs one category (pos) or its complement, and a
-- contradiction marks the spec empty (it can never match, so nothing builds).
-------------------------------------------------------------------------------
local MATCH_TOKEN = { cc = "CROWD_CONTROL", raid = "RAID", raidcombat = "RAID_IN_COMBAT", castbyme = "PLAYER" }
local MATCH_BOOL = { boss = "isBossAura", role = "isRoleAura", priority = "isPriorityAura", canapply = "canApplyAura" }
local MATCH_TOK_ORDER = { "CROWD_CONTROL", "RAID_PLAYER_DISPELLABLE", "RAID", "RAID_IN_COMBAT", "PLAYER" }

local function MatchOn(bv)
    if bv.match ~= "all" or bv.all ~= false then return false end
    local n = 0
    for i = 1, #CATS do
        if bv[CATS[i]] == true then
            n = n + 1
            if n >= 2 then return true end
        end
    end
    return false
end

local function MatchCopy(m)
    local o = { tok = {}, cf = {}, empty = m.empty }
    for k, v in pairs(m.tok) do o.tok[k] = v end
    for k, v in pairs(m.cf) do o.cf[k] = v end
    if m.inc then o.inc = {}; for T in pairs(m.inc) do o.inc[T] = true end end
    if m.exc then o.exc = {}; for T in pairs(m.exc) do o.exc[T] = true end end
    return o
end

local function MatchSet(m, map, k, v)
    local cur = map[k]
    if cur ~= nil and cur ~= v then m.empty = true end
    map[k] = v
end

-- Dispel types: a positive set intersects the include set (a debuff has one
-- type), a negative set joins the exclude set.
local function MatchTypes(m, set, pos)
    if not pos then
        m.exc = m.exc or {}
        for T in pairs(set) do m.exc[T] = true end
    elseif m.inc then
        for T in pairs(m.inc) do
            if not set[T] then m.inc[T] = nil end
        end
    else
        m.inc = {}
        for T in pairs(set) do m.inc[T] = true end
    end
end

-- ANDs category `cat` (pos) or its complement onto the spec; the dispel and
-- Non-Player flavors come from the profile table. False = unknown category.
local function MatchApply(m, cat, pos, dm)
    local tok = MATCH_TOKEN[cat]
    if tok then MatchSet(m, m.tok, tok, pos) return true end
    local field = MATCH_BOOL[cat]
    if field then MatchSet(m, m.cf, field, pos) return true end
    if cat == "nonplayer" then
        -- Flavor value when shown (false = Non-Player Auras, true = From Any Player), its complement when not.
        MatchSet(m, m.cf, "isFromPlayerOrPlayerPet", pos == (dm.nonplayerMode == "any"))
        return true
    end
    if cat == "dispel" then
        if dm.dispelMode == "typed" then
            MatchTypes(m, TYPED_DEBUFFS, pos)
        else
            MatchSet(m, m.tok, "RAID_PLAYER_DISPELLABLE", pos)
        end
        return true
    end
    if TYPE_INCLUDE[cat] then MatchTypes(m, TYPE_INCLUDE[cat], pos) return true end
    return false
end

-- The spec of one show lane (the base's RAW lane, never the effective set, which
-- mixes in claims and effects; or an indicator's own picks): every pick ANDed,
-- dispel-type picks OR'd into one include set (so Magic + Dispels means Magic),
-- the hide lane `neg` as plain vetoes, and every category in `claims` excluded
-- (the claiming indicator keeps rendering it). Returns the spec and the sorted
-- pick list.
local function MatchSpec(show, neg, dm, claims)
    local m = { tok = {}, cf = {} }
    local cats, types = {}, nil
    for i = 1, #CATS do
        local cat = CATS[i]
        if show[cat] == true then
            cats[#cats + 1] = cat
            if TYPE_CATS[cat] then
                types = types or {}
                types[TYPE_CATS[cat]] = true
            end
        end
    end
    if types then MatchTypes(m, types, true) end
    for i = 1, #cats do
        if not TYPE_CATS[cats[i]] then MatchApply(m, cats[i], true, dm) end
    end
    for i = 1, #CATS do
        local cat = CATS[i]
        if neg and neg[cat] == true then MatchApply(m, cat, false, dm) end
        if claims and claims[cat] then MatchApply(m, cat, false, dm) end
    end
    table.sort(cats)
    return m, cats
end

-- Resolves a spec into filter tokens + a fresh candidate table, or nil when it
-- can never match.
local function MatchFinish(m)
    if m.empty then return nil end
    -- PLAYER (your casts, pet and vehicle included) is always a player source.
    if m.tok.PLAYER == true and m.cf.isFromPlayerOrPlayerPet == false then return nil end
    -- The merged Boss/Role field (only a record carried into the hand-off has
    -- it) is Boss OR Role, so it contradicts both halves being false.
    local br = m.cf.isBossOrRoleAura
    if br == true and m.cf.isBossAura == false and m.cf.isRoleAura == false then return nil end
    if br == false and (m.cf.isBossAura == true or m.cf.isRoleAura == true) then return nil end
    local cf = {}
    for k, v in pairs(m.cf) do cf[k] = v end
    if m.inc then
        local inc
        for T in pairs(m.inc) do
            if not (m.exc and m.exc[T]) then
                inc = inc or {}
                inc[T] = true
            end
        end
        if not inc then return nil end
        cf.includeDispelTypes = inc
    elseif m.exc and next(m.exc) then
        local exc = {}
        for T in pairs(m.exc) do exc[T] = true end
        cf.excludeDispelTypes = exc
    end
    local toks = { "HARMFUL" }
    for i = 1, #MATCH_TOK_ORDER do
        local tok = MATCH_TOK_ORDER[i]
        local pos = m.tok[tok]
        if pos == true then
            toks[#toks + 1] = tok
        elseif pos == false then
            toks[#toks + 1] = "!" .. tok
        end
    end
    return toks, cf
end

-- A tile hosts a catch-all record when All Debuffs is checked, or when Has
-- Duration (an AND-modifier) is checked with no claimed categories -- checked
-- alone it acts as the timed catch-all, mirroring the base dropdown. A saved
-- "anyplayer" claim is no category (see CATS) and no Filters row can clear it:
-- an effect indicator ignores it, an icon or square one still counts it here.
local function TileCatchAllOn(t)
    if t.all == true then return true end
    if t.hasDuration ~= true then return false end
    if t.claim then
        for cat, v in pairs(t.claim) do
            if v and (cat ~= "anyplayer" or t.type == "icons" or t.type == "square") then
                return false
            end
        end
    end
    return true
end

-- MATCH ALL INDICATORS (t.match == "all", the indicator's All Debuffs off, 2+
-- Show picks; nil = Match Any): a grid indicator renders ONE conjunction record
-- instead of claiming each pick, and takes exactly that set out of every other
-- record (the hand-off at the end of BuildRecords), so the rest of each picked
-- category stays where it was. An effect indicator fires one conjunction slot
-- instead of one slot per pick. One pick keeps the claim path unchanged.
local function TilePicks(t)
    local c, n = t.claim, 0
    if c then
        for i = 1, #CATS do
            if c[CATS[i]] == true then n = n + 1 end
        end
    end
    return n
end

local function TileMatchOn(t)
    return t.match == "all" and t.all ~= true and TilePicks(t) >= 2
end

-- True when a Match All indicator's own lanes can never match together.
local function TileMatchEmpty(t, dm)
    return MatchFinish((MatchSpec(t.claim, t.neg, dm))) == nil
end

-- Hand-off atoms: the set a Match All indicator takes, as AND terms -- the
-- per-type dispel picks as ONE OR'd set (first, as it decides disjointness
-- soonest), every other pick alone, and NOT crowd control while crowd control
-- stays with its own owner (see BuildRecords).
local function MatchAtoms(show, ccNeg)
    local atoms, types = {}, nil
    for i = 1, #CATS do
        local cat = CATS[i]
        if show[cat] == true then
            local T = TYPE_CATS[cat]
            if T then
                types = types or {}
                types[T] = true
            else
                atoms[#atoms + 1] = { cat = cat }
            end
        end
    end
    if types then table.insert(atoms, 1, { types = types }) end
    if ccNeg then atoms[#atoms + 1] = { cat = "cc", neg = true } end
    return atoms
end

-- ANDs atom `a` (pos) or its complement onto spec m.
local function MatchAtom(m, a, pos, dm)
    if a.types then
        MatchTypes(m, a.types, pos)
    else
        MatchApply(m, a.cat, pos ~= (a.neg == true), dm)
    end
end

-- A claimed record keeps its overlap with a hidden token category ranked below
-- its own (per-type > dispel > raid > raidcombat > castbyme; a per-type record
-- negates only crowd control), so a base hide of `cat` does not reach a Match
-- All set when one of its picks outranks it.
local TOK_HIDE_RANK = { dispel = 1, raid = 2, raidcombat = 3, castbyme = 4 }
local function TokHideOwned(show, cat)
    local rx = TOK_HIDE_RANK[cat]
    if not rx then return false end
    for i = 1, #TYPE_ORDER do
        if show[TYPE_ORDER[i]] == true then return true end
    end
    for pc, r in pairs(TOK_HIDE_RANK) do
        if r < rx and show[pc] == true then return true end
    end
    return false
end

-- A record as a spec, the inverse of MatchFinish (candidate fields other than
-- the dispel-type sets ride along untouched). Nil for a token outside the Match
-- vocabulary, which the hand-off then leaves alone.
local MATCH_TOK_KNOWN = {}
for i = 1, #MATCH_TOK_ORDER do MATCH_TOK_KNOWN[MATCH_TOK_ORDER[i]] = true end
local function RecSpec(r)
    local m = { tok = {}, cf = {} }
    local toks = r.tokens
    for i = 1, #toks do
        local tk = toks[i]
        if tk ~= "HARMFUL" then
            local pos = tk:sub(1, 1) ~= "!"
            if not pos then tk = tk:sub(2) end
            if not MATCH_TOK_KNOWN[tk] then return nil end
            MatchSet(m, m.tok, tk, pos)
        end
    end
    for k, v in pairs(r.cand) do
        if k == "includeDispelTypes" then
            m.inc = {}
            for T in pairs(v) do m.inc[T] = true end
        elseif k == "excludeDispelTypes" then
            m.exc = {}
            for T in pairs(v) do m.exc[T] = true end
        else
            m.cf[k] = v
        end
    end
    return m
end

-- Record r minus the conjunction of `atoms`, as exact disjoint parts:
-- r AND NOT a1, r AND a1 AND NOT a2, ... A part is skipped where r already
-- decides its atom, and the remainder inside the set goes to the indicator.
-- Returns nil when r shares nothing with the set (r stays byte-identical),
-- else the part specs (an empty list when r lies wholly inside the set).
local function Carve(r, atoms, dm)
    local cur = RecSpec(r)
    if not cur then return nil end
    local parts
    for i = 1, #atoms do
        -- What is left of r shares nothing with the rest of the set: it stays whole.
        local rest = MatchCopy(cur)
        for j = i, #atoms do MatchAtom(rest, atoms[j], true, dm) end
        if not MatchFinish(rest) then
            if not parts then return nil end
            parts[#parts + 1] = cur
            return parts
        end
        local out = MatchCopy(cur)
        MatchAtom(out, atoms[i], false, dm)
        if MatchFinish(out) then
            parts = parts or {}
            parts[#parts + 1] = out
        end
        MatchAtom(cur, atoms[i], true, dm)
    end
    return parts or {}
end

-- Fingerprint inputs the record/tile synthesis reads beyond the containers file's DebuffCfgFP (which appends this);
-- a missed key = that option never live-applies. Per-tile style keys VIEW the base debuff style keys (nil = inherit,
-- ZERO migration) via a proxy table shadowing non-nil tile keys, so the style build and its fingerprint both see
-- effective values. Declared ABOVE the config fingerprint, which must flip when overrides change (EnsureTileStyle only runs behind it).
local TILE_STYLE_KEYS = {
    iconZoom = "debuffIconZoom",
    iconCrop = "debuffIconCrop", iconCropPercent = "debuffIconCropPercent",
    borderSize = "debuffBorderSize", borderColor = "debuffBorderColor",
    borderTexture = "debuffBorderTexture", borderSizePx = "debuffBorderSizePx",
    borderCornerRadius = "debuffBorderCornerRadius",
    borderTextureOffset = "debuffBorderTextureOffset", borderTextureOffsetY = "debuffBorderTextureOffsetY",
    borderTextureShiftX = "debuffBorderTextureShiftX", borderTextureShiftY = "debuffBorderTextureShiftY",
    borderDispelTextured = "debuffBorderDispelTextured",
    showSwipe = "debuffShowSwipe", showDurText = "debuffShowDurText",
    durTextColor = "debuffDurTextColor", durTextSize = "debuffDurTextSize",
    durTextOffsetX = "debuffDurTextOffsetX", durTextOffsetY = "debuffDurTextOffsetY",
    showStacks = "debuffShowStacks", stacksTextColor = "debuffStacksTextColor",
    stacksTextSize = "debuffStacksTextSize",
    stacksOffsetX = "debuffStacksOffsetX", stacksOffsetY = "debuffStacksOffsetY",
    hideTooltips = "debuffHideTooltips",
}
local function TileStyleView(s, t)
    local o
    for tk, bk in pairs(TILE_STYLE_KEYS) do
        if t[tk] ~= nil then
            if not o then o = {} end
            o[bk] = t[tk]
        end
    end
    if not o then return s end
    if t.borderSize ~= nil or t.borderTexture ~= nil then
        o.debuffBorderSizePx = t.borderSizePx or false
    end
    return setmetatable(o, { __index = s })
end
-- The options preview renders tile runs through this same view, so what the
-- page shows for a tile's Display values is what the live frames resolve.
ns.DM_TileStyleView = TileStyleView
-- A grid tile's icon height for a size: Cropped Icons through the tile's view of
-- the base keys (ns.RFC_IconH); a square never crops. On ns (local budget).
function ns.DM_TileIconH(s, t, size)
    if t.type == "square" then return size end
    local on = t.iconCrop
    if on == nil then on = s.debuffIconCrop end
    if on ~= true then return size end
    return ns.RFC_IconH(TileStyleView(s, t), size)
end
-- Sorted fingerprint of one tile's style overrides (part of DM_CfgFP).
local function TileStyleFP(t)
    local o = {}
    for tk in pairs(TILE_STYLE_KEYS) do
        local tv = t[tk]
        if tv ~= nil then
            if type(tv) == "table" then
                o[#o + 1] = tk .. "=" .. string.format("%.2f,%.2f,%.2f,%.2f",
                    tv.r or 0, tv.g or 0, tv.b or 0, tv.a or 1)
            else
                o[#o + 1] = tk .. "=" .. tostring(tv)
            end
        end
    end
    if #o == 0 then return "-" end
    table.sort(o)
    return table.concat(o, ";")
end

-- EFFECTS: per-filter blocks (fxList). Each entry: a filters set + optional
-- Icon Glow (glow* prefix keys, EllesmereUI.Glows.PrefixKeys), Border override (borderSize/
-- borderColor), and Size for matched categories (0/nil = base grid size).
-- ACTIVE = filters checked and at least one payload; FIRST matching block
-- wins per button category. Declared ABOVE the config fingerprint (its caller).
local function FxEntryActive(e)
    return e.filters ~= nil and next(e.filters) ~= nil
        and (((e.glowType or 0) > 0) or ((e.borderSize or 0) > 0)
            or ((tonumber(e.size) or 0) > 0))
end
local function FxListView(list)
    if not list then return nil end
    local out
    for i = 1, #list do
        if FxEntryActive(list[i]) then
            out = out or {}
            out[#out + 1] = list[i]
        end
    end
    return out
end
local function FxListFP(list)
    if not list or #list == 0 then return "fx0" end
    local parts = {}
    for i = 1, #list do
        local e = list[i]
        local keys = {}
        if e.filters then
            for k, on in pairs(e.filters) do if on then keys[#keys + 1] = k end end
            table.sort(keys)
        end
        local bc = e.borderColor or {}
        parts[#parts + 1] = table.concat({
            table.concat(keys, "+"),
            tostring(e.glowType or 0), e.glowClassColor and "cc" or "-",
            ns.RF_GlowClassFP(e.glowColorMode, e.glowClassColor),
            string.format("%.2f,%.2f,%.2f", e.glowR or 1, e.glowG or 0.776, e.glowB or 0.376),
            tostring(e.glowColorMode), tostring(e.glowLines), tostring(e.glowThickness),
            tostring(e.glowSpeed), tostring(e.glowBackground),
            string.format("%.2f,%.2f,%.2f", e.glowBackgroundR or 0, e.glowBackgroundG or 0, e.glowBackgroundB or 0),
            tostring(e.borderSize or 0),
            string.format("%.2f,%.2f,%.2f", bc.r or 0, bc.g or 0, bc.b or 0),
            tostring(e.size or 0),
        }, "|")
    end
    return "fx:" .. table.concat(parts, ";")
end
-- One-time heal: fold a legacy single fxGlow config into fxList.
local function FxHeal(owner)
    local fg = owner and owner.fxGlow
    if fg then
        owner.fxList = owner.fxList or {}
        owner.fxList[#owner.fxList + 1] = {
            filters = fg.filters or {},
            glowType = fg.type, glowClassColor = fg.classColor,
            glowR = fg.r, glowG = fg.g, glowB = fg.b,
        }
        owner.fxGlow = nil
    end
end
-- Per-filter Size for a record category: FIRST matching ACTIVE block owns the
-- category outright (same rule as the glow/border applier's DmFxBlockFor, so
-- a later block's Size never reaches an already-matched category). Merged
-- "bossrole" record matches either constituent, like the applier. `cat` may
-- also be a category LIST (a Match All or Icon Effect split record): the
-- first active block matching any of them wins.
local function FxSizeFor(list, cat)
    if not list then return nil end
    local multi = type(cat) == "table"
    for i = 1, #list do
        local e = list[i]
        if FxEntryActive(e) then
            local f = e.filters
            local hit = f and not multi and (f[cat] or (cat == "bossrole" and (f.boss or f.role)))
            if f and multi then
                for j = 1, #cat do
                    if f[cat[j]] then hit = true; break end
                end
            end
            if hit then
                local sz = tonumber(e.size)
                if sz and sz > 0 then return sz end
                return nil
            end
        end
    end
end

-- Base fx accessors for the containers file (base debuff style build + FP).
function ns.DM_FxList()
    local dm = DM()
    if dm then FxHeal(dm) end
    return FxListView(dm and dm.fxList)
end
function ns.DM_FxFP()
    local dm = DM()
    if dm then FxHeal(dm) end
    return FxListFP(dm and dm.fxList)
end

-------------------------------------------------------------------------------
-- Debuff tooltip modifier ("Shown on Modifier" mode + the Use Modifier cog,
-- p.debuffTooltipModifier: none | shift | control | alt). Style-side the
-- mode renders as plain Shown (native engine tooltips, no button writes);
-- the gating is a MOTION EATER per debuff container: a frame WE own, laid
-- over the container above the engine buttons, motion-only (EnableMouse
-- false, clicks pass through untouched) and CONSUMING motion. While the
-- eater is shown, hover never reaches the aura buttons and no tooltip
-- appears (the eater forwards OnEnter/OnLeave to the unit button, so the
-- frame's own hover behaviour is untouched); holding the configured key hides it. Show/Hide on our own frames
-- stays legal while auras are secret, so this behaves identically under
-- /euidev, in instanced combat and in the open world -- unlike
-- button-surface writes (SetMouseMotionEnabled), which the engine refuses
-- under secrecy (field-confirmed 2026-08-24; the tooltip frame itself,
-- AuraButtonTooltip, is forbidden + hideFromGlobalEnv, so no alpha/hook
-- lever exists there either). The eater IS a unit button: a named
-- SecureUnitButton sub-button of the unit button (useparent-unit), so
-- targeting, the unit menu, mouseover and click-cast bindings all work on
-- the band natively; the click-cast header wraps its enter/leave (secure,
-- combat-legal) and runs the peek: the hovered eater hides itself while the
-- modifier is held, so hover falls through to the aura button beneath, and
-- re-shows on release -- one macro-conditional check per key edge and no
-- work at all for an unhovered press (see EUI_RaidFrames_ClickCast.lua,
-- tooltip-modifier eaters). Creation, geometry and parking are out-of-combat
-- writes on a protected frame; an in-combat need latches d.rfcBmPending and
-- the regen reload re-runs the ensure. "none" and the other modes cost
-- nothing: eaters park hidden and the header driver is released.
-------------------------------------------------------------------------------
function ns.DM_TipMod()
    local p = ns.db and ns.db.profile
    local m = p and p.debuffTooltipModifier
    if m == "shift" or m == "control" or m == "alt" then return m end
    return "none"
end

-- All live eaters (eater frame -> true), weak-keyed so eaters of released
-- unit buttons drop out with their hosts. Per-container handles live on the
-- unit button's own data table (d.tipModEaters, keyed "base" / tile id).
local tipModEaters = setmetatable({}, { __mode = "k" })

-- Park one eater: hide it and drop the header's peek/hover references to it.
-- Protected frame, so this is an out-of-combat write; callers latch the regen
-- reload otherwise.
local function ParkEater(e)
    e._euiActive = false
    e:Hide()
    if ns.CC_ReleaseTipEater then ns.CC_ReleaseTipEater(e) end
end

-- Is any debuff display actually in the "Shown on Modifier" mode? Base row
-- plus enabled grid tiles' overrides (nil override inherits the base).
local function TipModeInUse()
    local p = ns.db and ns.db.profile
    if not p then return false end
    if p.debuffHideTooltips == "modifier" then return true end
    -- The tiles the current spec renders (every bucket), as the apply pass sees them.
    local tiles = ns.DM_ActiveTiles()
    if tiles then
        for i = 1, #tiles do
            local t = tiles[i]
            if t.enabled ~= false and t.hideTooltips == "modifier" then return true end
        end
    end
    return false
end

-- Arm state + the header's peek key. The ensure pass calls this on every
-- containers reload, so login, setting edits and profile switches all land
-- here; RF fully disabled never reloads. A stored key is a no-op outside the
-- "modifier" mode: every eater parks and the header driver is released.
-- Header and eater writes are out-of-combat; in combat the calling button
-- latches the regen reload, which re-enters here.
local tipModArmed = false
-- Key last pushed to the click-cast header; starts DISARMED so a profile
-- without the feature never touches the header at all (zero cost while off).
local tipModKeyApplied = false

-- Feature wanted at all: a key is set AND some debuff display is in the
-- "modifier" mode. The apply pass gates every footprint/ensure write on this.
function ns.DM_TipModWanted()
    if ns.DM_TipMod() == "none" then return false end
    local held = EllesmereUI._soDmHeld and ns._dmTipHeld   -- ns.DM_TipModHold
    if held then return held.used end
    return TipModeInUse()
end

function ns.DM_TipModSync(d)
    local key = ns.DM_TipMod()
    local want = ns.DM_TipModWanted()
    local wantKey = want and key or false
    if want == tipModArmed and wantKey == tipModKeyApplied then return end
    if InCombatLockdown() then
        if d then d.rfcBmPending = true end
        return
    end
    tipModArmed = want
    if wantKey ~= tipModKeyApplied then
        tipModKeyApplied = wantKey
        if ns.CC_SetTipModKey then ns.CC_SetTipModKey(wantKey or nil) end
    end
    if not want then
        for eater in pairs(tipModEaters) do
            if eater._euiActive then ParkEater(eater) end
        end
    end
end

-- Icon-tile pin: the point on the health frame the tile's flow starts from.
-- Shared by AnchorTileContainer (the container) and the tooltip eater below,
-- so the two can never drift apart. Party Frames kit: grid tiles seat under
-- the kit's debuff row instead (ns.DM_KitTileY), flowing right.
local function TilePin(t, s, d)
    local ky = ns.DM_KitTileY(t, s, d)
    if ky then
        local _, _, bx = ns.RFC_DebuffPin(s)
        return "TOPLEFT", "TOPLEFT", bx, ky
    end
    local pl = t.position or "top"
    local corner = CORNERS[pl] or "TOP"
    local point = corner
    if (t.growDirection or "CENTER") == "CENTER" then
        -- Center only the growth axis on the position point; the vertical
        -- seat stays flush with the anchored edge (see AnchorTileContainer).
        point = pl:find("top", 1, true) and "TOP"
            or (pl:find("bottom", 1, true) and "BOTTOM" or "CENTER")
    end
    return point, corner, t.offsetX or 0, t.offsetY or 0
end

-- Maximum footprint of a flow display: n cells of `cell` px wide and `cellH` px
-- tall (nil = square; Cropped Icons are shorter) with `spacing` between them,
-- wrapped every `per` cells (per < 2 = one unbounded line), lines stacked
-- across; `vertical` flips the line axis (columns). Width, height.
local function TipFootprint(n, cell, spacing, per, vertical, cellH)
    if not n or n < 1 then return 0, 0 end
    cellH = cellH or cell
    local lineCells, lines = n, 1
    if per and per >= 2 then
        if n > per then lineCells = per end
        lines = math.ceil(n / per)
    end
    local alongCell, acrossCell = cell, cellH
    if vertical then alongCell, acrossCell = cellH, cell end
    local along = lineCells * alongCell + (lineCells - 1) * spacing
    local across = lines * acrossCell + (lines - 1) * spacing
    if vertical then return across, along end
    return along, across
end

-- Party Frames kit (user 2026-09-22: all debuffs below the frame): each grid
-- tile (icons / square) the apply pass renders seats as its own block under
-- the kit's debuff row, below the base row's maximum footprint and every
-- earlier rendered grid tile's -- the seat is worked out by that pass from
-- the same counts it declares (d.dmTipGeo). Bar and effect tiles keep their
-- own placement. Returns the seat's Y offset on the kit host (X is the base
-- row's), or nil off the kit.
function ns.DM_KitTileY(t, s, d)
    if not (d and d.kit and t and (t.type == "icons" or t.type == "square")) then return nil end
    local geo = d.dmTipGeo
    local gt = geo and geo.tiles and geo.tiles[t.id]
    return gt and gt.kitY
end

-- One eater per gated container; after creation only Show/Hide and, on a
-- geometry change, one re-pin ever touch it. Host = the unit button (our
-- frame). The rect is OURS end to end: pinned to the health frame at the
-- container's own pin and sized to the display's maximum footprint from
-- settings (declared caps x largest cell), cut to the unit button's own rect
-- (EaterRect), never anchored to the engine container: the engine lays the
-- icons out around the container's anchor and never resizes the container
-- frame itself (it stays at its 1x1 provisional size; probed live
-- 2026-08-25), so a frame anchored to the container's corners is a 1x1
-- frame nobody can hover (the first field builds: "tooltip always shows").
-- Motion is CONSUMED: SetPropagateMouseMotion(true) is pass-through -- it
-- un-blocks everything beneath, aura buttons included (probed live with a
-- working eater: focus stack = eater + unit button, tooltip still showed).
-- The unit frame's own hover is restored by FORWARDING: the eater's
-- OnEnter/OnLeave call the unit button's handlers with the button as self,
-- so highlight and unit tooltip behave as in every other tooltip mode.
-- Mouseover resolves through the unit button's subtree exactly as it does
-- for the aura buttons themselves.
-- CLICKS pass through: a motion-only frame is still the mouse focus, and a
-- click delivered to a focus frame with clicks disabled is dropped, nothing
-- beneath sees it (field: "clicks dead over the debuff band"). Propagating
-- clicks is the pass-through we want here -- the aura buttons beneath are
-- click-disabled (AuraKit, raid-frame styles), so the click lands on the
-- unit button exactly as it did before the eater existed.
local function ForwardEnter(self)
    local h = self:GetParent()
    local f = h and h:GetScript("OnEnter")
    if f then f(h) end
end
local function ForwardLeave(self)
    local h = self:GetParent()
    local f = h and h:GetScript("OnLeave")
    if f then f(h) end
end

-- Every write below lands on a PROTECTED frame (creation, geometry, level,
-- show/hide), so the whole apply is out-of-combat: when something actually
-- needs to change in combat the button latches d.rfcBmPending and the regen
-- reload re-runs this ensure. An unchanged eater costs a few compares and
-- never touches the frame.
local tipEaterCount = 0
-- Ensure-pass stamp: a tile eater the current pass did not ensure is parked at its end.
local tipPass = 0

-- A frame point's horizontal and vertical share: 0 = left / bottom edge,
-- 1 = right / top edge, 0.5 = the middle.
local function PointShare(p)
    local sx, sy = 0.5, 0.5
    if p:find("LEFT", 1, true) then sx = 0 elseif p:find("RIGHT", 1, true) then sx = 1 end
    if p:find("BOTTOM", 1, true) then sy = 0 elseif p:find("TOP", 1, true) then sy = 1 end
    return sx, sy
end

local function Round2(v) return math.floor(v * 100 + 0.5) / 100 end

-- Where the eater goes: the footprint placed at its pin, kept on the unit
-- button's own rect. The eater is a unit button, so any part of it past that
-- rect would answer hover, clicks and click-cast bindings for this unit over
-- empty space or over a neighbouring frame. Returns the eater's bottom-left
-- offset and size, relative to the pinned corner of the pin host, or (when
-- clipped, hostRel) to the unit button's bottom-left corner, so a clipped edge
-- stays on the button when the pin host resizes; nil when no part of the
-- footprint lies on the unit. Both frames are ours and share one scale. Before
-- either has a readable position the footprint is placed unclipped; every
-- pass measures again.
local function EaterRect(host, pinHost, point, corner, offX, offY, w, h)
    local px, py = PointShare(point)
    local x0, y0 = Round2(offX - px * w), Round2(offY - py * h)
    local pl, pb = pinHost:GetLeft(), pinHost:GetBottom()
    local hl, hb, hr, ht = host:GetLeft(), host:GetBottom(), host:GetRight(), host:GetTop()
    if not (pl and pb and hl and hb and hr and ht)
        or EllesmereUI.IsSecret(pl) or EllesmereUI.IsSecret(hl) then
        return x0, y0, w, h
    end
    local pw, ph = pinHost:GetSize()
    local cx, cy = PointShare(corner)
    local ox, oy = pl + cx * pw, pb + cy * ph
    hl, hr, hb, ht = Round2(hl - ox), Round2(hr - ox), Round2(hb - oy), Round2(ht - oy)
    local x1, y1 = x0 + w, y0 + h
    if x0 >= hl and x1 <= hr and y0 >= hb and y1 <= ht then return x0, y0, w, h end
    if x0 < hl then x0 = hl end
    if x1 > hr then x1 = hr end
    if y0 < hb then y0 = hb end
    if y1 > ht then y1 = ht end
    if x1 - x0 < 1 or y1 - y0 < 1 then return nil end
    return x0 - hl, y0 - hb, x1 - x0, y1 - y0, true
end

local function EnsureEater(d, slot, host, container, active, pinHost, point, corner, offX, offY, w, h)
    local map = d.tipModEaters
    local e = map and map[slot]
    if not active or not pinHost then
        if e and e._euiActive then
            if InCombatLockdown() then d.rfcBmPending = true; return end
            ParkEater(e)
        end
        return
    end
    -- Clamp the footprint to the unit it serves: the settings maximum (cap
    -- per declared group, stacked in rows) can be taller than the frame, and
    -- with a centered or inward pin the excess would sit on the neighbouring
    -- units at a higher level, stealing their hover and clicks for this unit.
    -- Bounds = the smaller of the button and the pin host (both our frames,
    -- settings-sized). Offsets that place icons outside the frame do not
    -- take the eater with them: EaterRect keeps it on the button, and those
    -- icons answer hover as in plain Shown.
    local maxW, maxH = host:GetSize()
    local pw, ph = pinHost:GetSize()
    if pw and pw > 0 and pw < maxW then maxW = pw end
    if ph and ph > 0 and ph < maxH then maxH = ph end
    if w > maxW then w = maxW end
    if h > maxH then h = maxH end
    local ex, ey, ew, eh, hostRel = EaterRect(host, pinHost, point, corner, offX, offY, w, h)
    if not ex then
        -- No part of the footprint lies on the unit: nothing to gate here.
        if e and e._euiActive then
            if InCombatLockdown() then d.rfcBmPending = true; return end
            ParkEater(e)
        end
        return
    end
    -- No container: one not built yet (ns.DM_TipModHold), at the level it will get.
    local lvl = (container and container:GetFrameLevel() or host:GetFrameLevel() + (ns.LVL_AURA or 13)) + 30
    local geoChanged = not e or e._euiRel ~= hostRel or e._euiCorner ~= corner
        or e._euiOX ~= ex or e._euiOY ~= ey or e._euiHost ~= pinHost
        or e._euiW ~= ew or e._euiH ~= eh
    local lvlChanged = not e or e._euiLvl ~= lvl
    local armChanged = not e or not e._euiActive
    if not (geoChanged or lvlChanged or armChanged) then
        e._euiContainer = container
        return
    end
    if InCombatLockdown() then d.rfcBmPending = true; return end
    if not e then
        -- Named: click-cast's frame keybinds route by frame name. Unit from
        -- the parent (useparent-unit) for the action path; the header's enter
        -- wrap also stamps a real "unit" for the engine's mouseover.
        tipEaterCount = tipEaterCount + 1
        e = CreateFrame("Button", "EUIRFTipEater" .. tipEaterCount, host, "SecureUnitButtonTemplate")
        e:RegisterForClicks("AnyUp")
        e:SetAttribute("useparent-unit", true)
        e:SetAttribute("eui_tipeater", true)
        -- Native clicks mirror the unit button: left = target, right = the
        -- secure unit menu. Click-cast re-writes these when it is enabled.
        EllesmereUI.SetLeftClickTarget(e)
        EllesmereUI.AttachSecureUnitMenu(e)
        -- HookScript, not SetScript: the click-cast header wraps these same
        -- script slots securely, and a hook never displaces a wrap. The Lua
        -- side forwards the unit button's own hover (highlight, unit tooltip).
        e:HookScript("OnEnter", ForwardEnter)
        e:HookScript("OnLeave", ForwardLeave)
        e._euiD = d
        if not map then map = {}; d.tipModEaters = map end
        map[slot] = e
        tipModEaters[e] = true
        if ns.CC_RegisterTipEater then ns.CC_RegisterTipEater(e) end
    end
    e._euiContainer = container
    if lvlChanged then
        e._euiLvl = lvl
        e:SetFrameLevel(lvl)
    end
    if geoChanged then
        e._euiRel, e._euiCorner, e._euiOX, e._euiOY = hostRel, corner, ex, ey
        e._euiHost, e._euiW, e._euiH = pinHost, ew, eh
        e:ClearAllPoints()
        if hostRel then
            e:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", ex, ey)
        else
            e:SetPoint("BOTTOMLEFT", pinHost, corner, ex, ey)
        end
        e:SetSize(ew, eh)
    end
    if armChanged then
        e._euiActive = true
        e:Show()
    end
end

-- Per-unit ensure, called from the containers reload loop and from the tail
-- of every DM_ApplyDebuffConfig (fresh footprint inputs; tile containers
-- built on the deferred lanes re-enter through that apply): base container
-- plus every rendered grid tile whose effective tooltip mode (own override, else the
-- base mode) is "modifier". Cheap when the feature is off -- a few reads and
-- existing eaters just park hidden.
function ns.DM_TipModEnsure(button, d, s)
    -- Compare Profiles shows the standard Debuff Manager while an own one is set
    -- aside: its eaters stay, a pull could not bring them back (SpecOverrides_BaseManagers).
    -- One that came meanwhile gets its eaters from what ns.DM_TipModHold worked out.
    dmHeld = nil   -- left by a pass the game cut off
    local held = EllesmereUI._soDmHeld and ns._dmTipHeld
    if EllesmereUI._soDmHeld and not held then return end
    ns.DM_TipModSync(d)
    -- Off (no key, or no display in the mode): the sync above parked any
    -- eaters on the flip, so there is nothing per button to do -- zero cost.
    if not tipModArmed then return end
    local baseMode = s and s.debuffHideTooltips
    local health = d.rfcHealth
    local pinHost = health and ((ns.RF_AnchorHost and ns.RF_AnchorHost(health, s)) or health)
    local geo = d.dmTipGeo
    if held then geo = held[ClassToken(d)] end
    if d.rfcDebuffs then
        local active = baseMode == "modifier"
        local point, corner, offX, offY, w, h
        if active and pinHost and ns.RFC_DebuffPin then
            local size, spacing, per, vertical, sizeH
            point, corner, offX, offY, size, spacing, per, vertical, sizeH = ns.RFC_DebuffPin(s)
            local g = geo and geo.base
            w, h = TipFootprint((g and g.n) or (s.debuffCap or 3), (g and g.cell) or size,
                spacing, per, vertical, (g and g.cellH) or sizeH)
        end
        EnsureEater(d, "base", button, d.rfcDebuffs, active and point ~= nil,
            pinHost, point, corner, offX, offY, w, h)
    end
    tipPass = tipPass + 1
    local hosts = d.dmTiles
    if hosts or held then
        local list
        if held then list = held.tiles else list = ns.DM_ActiveTiles() end
        if list then
            for i = 1, #list do
                local t = list[i]
                local c = hosts and hosts[t.id]
                if c and c._dmType ~= t.type then c = nil end
                if (c or held) and (t.type == "icons" or t.type == "square") then
                    local eff = t.hideTooltips
                    if eff == nil then eff = baseMode end
                    -- IsShown: the apply hides a grid tile with no records, so nothing renders under the eater.
                    local g = geo and geo.tiles and geo.tiles[t.id]
                    local shown
                    if held then shown = g ~= nil else shown = c:IsShown() end
                    local active = t.enabled ~= false and eff == "modifier" and shown
                    local point, corner, offX, offY, w, h
                    if active and pinHost then
                        local seat = d
                        if held then seat = d.kit and geo or nil end
                        point, corner, offX, offY = TilePin(t, s, seat)
                        local grow = ns.DM_KitTileY(t, s, seat) and "RIGHT" or (t.growDirection or "CENTER")
                        local cell = (g and g.cell) or EffectiveIconSize(d, t.size or 18)
                        w, h = TipFootprint((g and g.n) or (t.cap or s.debuffCap or 3),
                            cell, t.spacing or 1,
                            tonumber(t.iconsPerRow) or 0, (grow == "UP" or grow == "DOWN"),
                            (g and g.cellH) or ns.DM_TileIconH(s, t, cell))
                    end
                    EnsureEater(d, t.id, button, c, active and point ~= nil,
                        pinHost, point, corner, offX, offY, w, h)
                    local e = d.tipModEaters and d.tipModEaters[t.id]
                    if e then e._euiPass = tipPass end
                end
            end
        end
    end
    -- Tile eaters this pass did not reach (tile deleted, disabled for this spec, or its id now another type) park.
    local map = d.tipModEaters
    if map then
        for slot, e in pairs(map) do
            if slot ~= "base" and e._euiActive and e._euiPass ~= tipPass then
                if InCombatLockdown() then d.rfcBmPending = true else ParkEater(e) end
            end
        end
    end
end

-- Base Icons view for the CURRENT spec. The base grid lives in All Specs
-- like any indicator there, so a concrete spec can switch it off for itself
-- (ns.DM_SetBaseDisabled): every base-owned input (mode, lanes, duration
-- modifier, base effects) then reads this empty view and no base record is
-- built -- tiles, claims and the shared dispel flavor (always read off the
-- profile table) are untouched. Read-only by construction.
local BASE_OFF_VIEW = { all = false }
local function BaseView(dm)
    if ns.DM_CurrentSpecBaseOff and ns.DM_CurrentSpecBaseOff() then return BASE_OFF_VIEW end
    return dm
end

function ns.DM_CfgFP()
    EnsureMigrated() -- profile switches re-fingerprint before rendering
    local dm = DM() or {}
    FxHeal(dm)
    local bv = BaseView(dm)
    local prof = ns.db and ns.db.profile
    local neg = bv.neg
    local parts = {
        "on",
        bv.all ~= false and 1 or 0, bv.hasDuration == true and 1 or 0,
        bv.boss and 1 or 0, bv.role and 1 or 0,
        bv.priority and 1 or 0, bv.cc == true and 1 or 0, bv.raid and 1 or 0,
        bv.raidcombat and 1 or 0, bv.dispel and 1 or 0,
        bv.nonplayer and 1 or 0,
        -- Hide lane (dm.neg): subtracts in both modes, so every entry is a
        -- record-shape input.
        neg and table.concat({
            neg.boss and 1 or 0, neg.role and 1 or 0, neg.priority and 1 or 0,
            neg.cc and 1 or 0, neg.raid and 1 or 0, neg.raidcombat and 1 or 0,
            neg.dispel and 1 or 0, neg.nonplayer and 1 or 0 }, "") or "-",
        (dm.dispelMode == "typed") and "typed" or "you",
        FxListFP(bv.fxList), -- base effects force records
        -- Exclude set varies only with the lust-debuff opt-out (hardcoded lists are load-constant).
        (not prof or prof.hideLustDebuff ~= false) and "lx1" or "lx0",
    }
    -- Max Duration joins the fingerprint only when set, so Unlimited profiles
    -- keep a byte-identical print (no re-apply on the update).
    if bv.maxDurSec then parts[#parts + 1] = "md" .. tostring(bv.maxDurSec) end
    -- Match All: same only-when-set rule (nil = Match Any).
    if bv.match == "all" then parts[#parts + 1] = "mA" end
    -- Less common categories (both lanes) and the Non-Player flavor: appended
    -- only when set, same byte-identical rule.
    do
        local lc
        for i = 1, #LESS_CATS do
            local c = LESS_CATS[i]
            if bv[c] == true then lc = lc or {}; lc[#lc + 1] = c end
            if neg and neg[c] == true then lc = lc or {}; lc[#lc + 1] = "-" .. c end
        end
        if dm.nonplayerMode == "any" then lc = lc or {}; lc[#lc + 1] = "npany" end
        if lc then parts[#parts + 1] = table.concat(lc, "+") end
    end
    -- Fingerprint the ACTIVE union: spec swaps, bucket edits and per-spec
    -- disables all land here, so the containers re-apply exactly when the
    -- rendered tile set changes (edits to buckets other specs own don't).
    local tiles = ns.DM_ActiveTiles()
    if tiles then
        for i = 1, #tiles do
            local t = tiles[i]
            parts[#parts + 1] = table.concat({
                "t", tostring(t.id), t.enabled and 1 or 0, tostring(t.type),
                tostring(t.cat), tostring(t.position), tostring(t.growDirection),
                tostring(t.offsetX), tostring(t.offsetY), tostring(t.size),
                tostring(t.spacing), tostring(t.cap), tostring(t.iconsPerRow),
                tostring(t.width), tostring(t.height),
                t.color and string.format("%.2f,%.2f,%.2f,%.2f",
                    t.color.r or 1, t.color.g or 1, t.color.b or 1, t.color.a or 1) or "-",
                tostring(t.glowType), tostring(t.glowLines), tostring(t.glowThickness),
                tostring(t.glowSpeed), tostring(t.glowColorMode), tostring(t.opacity),
                ns.RF_GlowClassFP(t.glowColorMode),
                tostring(t.glowBackground), t.glowBackgroundColor and string.format("%.2f,%.2f,%.2f",
                    t.glowBackgroundColor.r or 0, t.glowBackgroundColor.g or 0, t.glowBackgroundColor.b or 0) or "-",
                tostring(t.orientation), tostring(t.reverseFill),
                tostring(t.barFullWidth), tostring(t.barFullHeight),
                tostring(t.barColorOpacity), tostring(t.barBgOpacity),
                tostring(t.frameLevel),
                t.barBgColor and string.format("%.2f,%.2f,%.2f",
                    t.barBgColor.r or 0, t.barBgColor.g or 0, t.barBgColor.b or 0) or "-",
                t.claim and table.concat({
                    t.claim.boss and 1 or 0, t.claim.role and 1 or 0,
                    t.claim.priority and 1 or 0, t.claim.cc and 1 or 0,
                    t.claim.raid and 1 or 0, t.claim.raidcombat and 1 or 0,
                    t.claim.dispel and 1 or 0,
                    t.claim.nonplayer and 1 or 0 }, "") or "-",
                -- Tile hide lane + catch-all + duration modifier: all record-shape inputs.
                t.neg and table.concat({
                    t.neg.boss and 1 or 0, t.neg.role and 1 or 0,
                    t.neg.priority and 1 or 0, t.neg.cc and 1 or 0,
                    t.neg.raid and 1 or 0, t.neg.raidcombat and 1 or 0,
                    t.neg.dispel and 1 or 0, t.neg.nonplayer and 1 or 0 }, "") or "-",
                t.all == true and 1 or 0, t.hasDuration == true and 1 or 0,
                TileStyleFP(t),
                FxListFP(t.fxList),
            }, ",")
            if t.maxDurSec then
                parts[#parts] = parts[#parts] .. ",md" .. tostring(t.maxDurSec)
            end
            -- Match All: only-when-set, like the base's mA.
            if t.match == "all" then parts[#parts] = parts[#parts] .. ",mA" end
            for li = 1, #LESS_CATS do
                local c = LESS_CATS[li]
                if t.claim and t.claim[c] then parts[#parts] = parts[#parts] .. "," .. c end
                if t.neg and t.neg[c] == true then parts[#parts] = parts[#parts] .. ",-" .. c end
            end
        end
    end
    return table.concat(parts, ":")
end

-------------------------------------------------------------------------------
-- Record synthesis
-------------------------------------------------------------------------------

-- Claims over a tile union, in its order: claims[cat] = the first enabled
-- Match Any grid indicator that picks cat, claimsAll = the first enabled grid
-- indicator in catch-all state (TileCatchAllOn: All Debuffs checked, or Has
-- Duration alone), matchTiles = the Match All grid indicators (they claim
-- nothing; nil when there are none). Record routing (EffectiveState) and the
-- options page's owner hints (ns.DM_ClaimOwners) both read it.
local function ClaimMap(tiles)
    local claims, claimsAll, matchTiles = {}, nil, nil
    if tiles then
        for i = 1, #tiles do
            local t = tiles[i]
            if t.enabled and (t.type == "icons" or t.type == "square") then
                if not claimsAll and TileCatchAllOn(t) then claimsAll = t end
                if TileMatchOn(t) then
                    matchTiles = matchTiles or {}
                    matchTiles[#matchTiles + 1] = t
                elseif t.claim then
                    for c = 1, #CATS do
                        local cat = CATS[c]
                        if t.claim[cat] and not claims[cat] then claims[cat] = t end
                    end
                end
            end
        end
    end
    return claims, claimsAll, matchTiles
end

-- Effective enabled flags: a category is "on" if its base checkbox is set OR
-- an enabled icons tile claims it; negations key off THESE (a claimed
-- category must still be excluded from every other record). Also resolves
-- claims[cat] = tile table (first enabled claimer wins). Match All grid tiles
-- claim nothing: they come back as a list instead (nil when there are none).
local function EffectiveState(dm, matchOn)
    -- Every category key is an explicit checkbox (true/nil); cc's base-grid default-on lives in the apply pass's Show All branch, not here.
    -- Show-lane checkboxes are DORMANT while Show All is on (the dropdown dims the
    -- lane and lanes persist across mode flips): a dormant pick must not leak into
    -- the eff-driven negation gates (dispelToken/!RAID/!RAID_IN_COMBAT would strip
    -- content from other records with no record of its own re-adding it). Claims
    -- and fx routing below still force categories on in both modes. Has Duration
    -- is an AND-modifier, never a mode: it does not touch the show lane.
    -- Match All reads the show lane as empty the same way: its picks build the
    -- one conjunction record, never per-category records or negations elsewhere.
    local eff
    if dm.all ~= false or matchOn then
        eff = { cc = false }
    else
        eff = { boss = dm.boss, role = dm.role, priority = dm.priority,
            cc = dm.cc == true, raid = dm.raid, raidcombat = dm.raidcombat, dispel = dm.dispel,
            nonplayer = dm.nonplayer,
            castbyme = dm.castbyme, magic = dm.magic, curse = dm.curse, poison = dm.poison,
            disease = dm.disease, bleed = dm.bleed, canapply = dm.canapply }
    end
    -- The ACTIVE union (all-specs + group buckets + own spec, per-spec
    -- disables applied): claims follow whatever the current spec renders.
    -- claimsAll hosts a tile catch-all record, with the tile's hide lane and
    -- duration modifier folded in by BuildRecords.
    local claims, claimsAll, matchTiles = ClaimMap(ns.DM_ActiveTiles())
    for cat in pairs(claims) do eff[cat] = true end
    return eff, claims, claimsAll, matchTiles
end

-- Boolean ownership rank, read by the ownership fold in BuildRecords:
-- Important > Boss > Role > Can Apply > Non-Player, the catch-alls last. The
-- merged Boss/Role record ranks as Boss and hands both constituents down.
-- field: the category's candidate boolean (a split below a record takes it).
-- cats: the categories a record's own buttons stamp. npKey/npCats: the
-- Non-Player effect split of a record ranked above Non-Player (its record key
-- and the category list its buttons stamp).
local BOOL_OWN = {
    priority = { rank = 1, cats = { "priority" }, npKey = "prinp", npCats = { "nonplayer", "priority" } },
    boss = { rank = 2, field = "isBossAura", cats = { "boss" }, npKey = "bossnp", npCats = { "nonplayer", "boss" } },
    bossrole = { rank = 2, cats = { "boss", "role" }, npKey = "bossrolenp", npCats = { "nonplayer", "boss", "role" } },
    role = { rank = 3, field = "isRoleAura", cats = { "role" }, npKey = "rolenp", npCats = { "nonplayer", "role" } },
    canapply = { rank = 4, field = "canApplyAura", cats = { "canapply" }, npKey = "canapplynp", npCats = { "nonplayer", "canapply" } },
    nonplayer = { rank = 5, field = "isFromPlayerOrPlayerPet" },
    all = { rank = 6 },
}

-- Builds ALL active records. Each: key, tokens (declaration-fixed filter
-- parts), cand (fresh candidate table), tile (hosting tile table or nil =
-- base), cats (Match All and Icon Effect split records only: the
-- category list stamped on their buttons), match (Match All records),
-- ccLead (the base CC row in record form, see the Match All indicators).
-- Also returns the cc candidate table: while cc is UNCLAIMED the base drives
-- the legacy "cc" group (fixed filter, CC glow style); a claimed cc renders in
-- its tile with the tile style, and the CC glow stays a base-group property.
local function BuildRecords(s, dm)
    -- Base-owned inputs read the current spec's base view (empty when the
    -- spec switched the All Specs base grid off); dm keeps the shared flavor.
    local bv = BaseView(dm)
    local matchOn = MatchOn(bv)
    local eff, claims, claimsAll, matchTiles = EffectiveState(bv, matchOn)
    -- EFFECTS routing: per-filter icon effects need their categories as
    -- SEPARATE base records even under Show All (like claims, but rendering in
    -- the base container) so the effect can target exactly those buttons
    -- (stamped d.dmCat). Token categories negate out of the all-record, and
    -- boolean categories leave it through the ownership fold below.
    -- Under Match All effects only PAINT: nothing is forced here, the
    -- conjunction record splits instead (see the Match All block).
    local fxCats = {}
    if not matchOn then
        local fl = bv.fxList
        if fl then
            for i = 1, #fl do
                local e = fl[i]
                if FxEntryActive(e) then
                    for cat, on in pairs(e.filters) do
                        if on then
                            fxCats[cat] = true
                            eff[cat] = true
                        end
                    end
                end
            end
        end
    end
    local allOn = bv.all ~= false -- Show All defaults ON (legacy "all" preset parity)
    -- Has Duration is an AND-MODIFIER (user directive 2026-08-16): it rides
    -- every base-owned record via the duration fold at the bottom. The base
    -- catch-all record joins when Show All is on, or when Has Duration is
    -- checked with no show-lane picks (checked alone = every timed debuff).
    local durOn = bv.hasDuration == true
    local anyShow = bv.boss == true or bv.role == true or bv.priority == true
        or bv.cc == true or bv.raid == true or bv.raidcombat == true
        or bv.dispel == true or bv.nonplayer == true
        or bv.castbyme == true or bv.magic == true or bv.curse == true or bv.poison == true
        or bv.disease == true or bv.bleed == true or bv.canapply == true
    local durAlone = durOn and not allOn and not anyShow
    -- HIDE lane (dm.neg): subtracts in BOTH modes. Token categories negate off
    -- every lower-ranked record (ownership rank cc > dispel > raid > raidcombat
    -- holds for subtraction too -- a higher-ranked shown category keeps its
    -- overlap, same doctrine as cc owning dispellable CC), typed dispels ride
    -- excludeDispelTypes, boolean categories use false-valued candidate booleans
    -- (nonplayer via the complementary TRUE).
    local neg = bv.neg
    local function NegHas(cat) return neg ~= nil and neg[cat] == true end
    local sub = allOn and {
        boss = NegHas("boss"), role = NegHas("role"),
        priority = NegHas("priority"), raid = NegHas("raid"),
        raidcombat = NegHas("raidcombat"), dispel = NegHas("dispel"),
        nonplayer = NegHas("nonplayer"), canapply = NegHas("canapply"),
    } or nil
    -- Non-cc records always exclude CROWD_CONTROL under Show All (cc group
    -- renders CC while on, and a subtracted cc -- parked by the apply pass --
    -- must stay hidden everywhere), when cc is effectively on, and when the
    -- hide lane subtracts cc in add mode.
    local ccOn = allOn or (eff.cc and true or false) or NegHas("cc")
    -- Non-Player flavor: the nonplayer category renders isFromPlayerOrPlayerPet
    -- = false ("Non-Player Auras") or = true ("From Any Player"); every fold the
    -- category applies to OTHER records carries the complement.
    local npAny = dm.nonplayerMode == "any"
    local npHideVal = not npAny
    -- Cast By You (PLAYER token) ranks lowest among token categories: it negates
    -- every other token owner, and every non-token record negates !PLAYER while
    -- it is shown or hidden anywhere (same shape as raid/raidcombat).
    local castActive = (eff.castbyme and true or false) or NegHas("castbyme")
    -- Per-type dispel ownership: a type shown as its own record, or hidden, is
    -- excluded from every other record (the typed dispel record loses it from
    -- its include map, everything else gains an exclude entry). Per-type records
    -- negate only crowd control, so they own their type outright.
    local typeEx
    for i = 1, #TYPE_ORDER do
        local cat = TYPE_ORDER[i]
        if (eff[cat] and (claims[cat] or fxCats[cat] or not allOn)) or NegHas(cat) then
            typeEx = typeEx or {}
            typeEx[TYPE_CATS[cat]] = true
        end
    end
    -- Copy-on-write type exclusion. Include maps derived from TYPED_DEBUFFS (the
    -- typed dispel record) shrink; a per-type record's own single-type include is
    -- never touched; every other record grows an exclude map. Static vocabulary
    -- tables are never mutated.
    local typedCopies = {}
    local function ExcludeType(cf, T)
        local inc = cf.includeDispelTypes
        if inc then
            if (inc == TYPED_DEBUFFS or typedCopies[inc]) and inc[T] then
                local m = {}
                for k, v in pairs(inc) do m[k] = v end
                m[T] = nil
                typedCopies[m] = true
                cf.includeDispelTypes = m
            end
            return
        end
        local exm = cf.excludeDispelTypes
        if exm == TYPED_DEBUFFS or (exm and exm[T]) then return end
        local m = {}
        if exm then for k, v in pairs(exm) do m[k] = v end end
        m[T] = true
        cf.excludeDispelTypes = m
    end

    -- Two dispel flavors: "you" = RAID_PLAYER_DISPELLABLE token; "typed" = any dispel
    -- type (candidate include map, not tokenizable, dedup rides excludeDispelTypes instead of a !token).
    -- dispelActive covers the hide lane too: a hidden dispel category emits no
    -- record but its !token / typed exclude must still reach the others.
    local dispelOn = eff.dispel and true or false
    local dispelActive = dispelOn or NegHas("dispel")
    local dispelMode = (dm.dispelMode == "typed") and "typed" or "you"
    local dispelToken = (dispelActive and dispelMode == "you") and "RAID_PLAYER_DISPELLABLE" or nil
    -- Typed exclude applies only while the typed dispel record is really BUILT (claimed, or base without Show All)
    -- or the category is hidden, else Show All excludes debuffs nothing re-adds.
    local typedMap = dispelActive and dispelMode == "typed"
        and ((claims.dispel or fxCats.dispel or not allOn or NegHas("dispel")) and true or false)

    -- Internal exclude set: hardcoded sated list (honoring Show Lust Debuff
    -- opt-out) plus the always-hide pair. 68824's never-secret identity-gate
    -- exemption makes these real on friendly units for never-secret spells; a
    -- secret-flagged entry is accepted but inert (engine drops it silently).
    local ex = {}
    if ns.RFC_AlwaysHideDebuffs then
        for id in pairs(ns.RFC_AlwaysHideDebuffs) do ex[id] = true end
    end
    local prof = ns.db and ns.db.profile
    if (not prof or prof.hideLustDebuff ~= false) and ns.RFC_SatedDebuffs then
        for id in pairs(ns.RFC_SatedDebuffs) do ex[id] = true end
    end

    local function Cand(important, extra)
        local cf = extra or {}
        cf.excludeSpellIDs = ex
        if typedMap and not cf.includeDispelTypes then
            cf.excludeDispelTypes = TYPED_DEBUFFS
        end
        -- Per-type ownership folds (see typeEx); a per-type record's own include
        -- map is left alone inside ExcludeType.
        if typeEx then
            for T in pairs(typeEx) do ExcludeType(cf, T) end
        end
        -- Add-mode hide lane, boolean categories: false-valued candidate booleans
        -- ride every positive record (never overriding a record's own positive
        -- boolean; the merged bossrole record skips both constituents). Under
        -- Show All the all-record's explicit sub block owns this instead, so
        -- legacy record shapes stay byte-identical.
        if neg and not allOn then
            if neg.boss and cf.isBossAura == nil and cf.isBossOrRoleAura == nil then cf.isBossAura = false end
            if neg.role and cf.isRoleAura == nil and cf.isBossOrRoleAura == nil then cf.isRoleAura = false end
            if neg.priority and cf.isPriorityAura == nil then cf.isPriorityAura = false end
            if neg.nonplayer and cf.isFromPlayerOrPlayerPet == nil then cf.isFromPlayerOrPlayerPet = npHideVal end
            if neg.canapply and cf.canApplyAura == nil then cf.canApplyAura = false end
        end
        return cf
    end

    -- The cc group/record owns dispellable crowd control: its candidates must
    -- NOT carry the typed exclude (a magic stun would vanish from both).
    local ccCand = { excludeSpellIDs = ex }

    local recs = {}

    local function Neg(toks, negCC, negDispel, negRaid)
        if negCC and ccOn then toks[#toks + 1] = "!CROWD_CONTROL" end
        if negDispel and dispelToken then toks[#toks + 1] = "!" .. dispelToken end
        if negRaid and (eff.raid or NegHas("raid")) then toks[#toks + 1] = "!RAID" end
        return toks
    end

    -- Show All (or Has Duration alone) short-circuits the BASE union (other base records would be pure duplicates
    -- in one row) but tiles still render their claims; the catch-all record negates claimed TOKEN categories to
    -- stay single-rendered (boolean claims leave it through the ownership fold below). The NegHas terms are
    -- byte-identical under Show All (sub mirrors NegHas) and carry the hide lane when durAlone builds this with
    -- sub nil.
    if allOn or durAlone then
        local toks = { "HARMFUL" }
        Neg(toks, true,
            ((sub and sub.dispel) or claims.dispel or fxCats.dispel or NegHas("dispel")) and true or false,
            ((sub and sub.raid) or claims.raid or fxCats.raid or NegHas("raid")) and true or false)
        if (sub and sub.raidcombat) or claims.raidcombat or fxCats.raidcombat or NegHas("raidcombat") then toks[#toks + 1] = "!RAID_IN_COMBAT" end
        if castActive then toks[#toks + 1] = "!PLAYER" end
        local cf = Cand(false)
        -- Subtracted boolean categories (see `sub`); fx-routed keeps its forced base record (effect wins over
        -- subtraction). Under durAlone (add mode) Cand's own hide-lane branch already applied these.
        if sub then
            if sub.boss then cf.isBossAura = false end
            if sub.role then cf.isRoleAura = false end
            if sub.priority then cf.isPriorityAura = false end
            if sub.nonplayer then cf.isFromPlayerOrPlayerPet = npHideVal end
            if sub.canapply then cf.canApplyAura = false end
        end
        recs[#recs + 1] = { key = "all", tokens = toks, cand = cf }
    end

    -- Claimed crowd control: base normally rides the legacy cc group, but a claiming tile hosts cc as a normal
    -- record (fresh candidate table, NEVER the typed exclude -- see ccCand; tile style, CC glow stays base-only).
    if eff.cc and claims.cc then
        recs[#recs + 1] = { key = "cc", tokens = { "HARMFUL", "CROWD_CONTROL" },
            cand = { excludeSpellIDs = ex }, tile = claims.cc }
    end

    -- Sized base crowd control: Icon Effects Size cannot resize the legacy "cc" group (group->style binding fixed
    -- at declare), so cc becomes a base record variant carrying the CC-glow style; apply pass parks the legacy group while this record exists.
    if eff.cc and not claims.cc and FxSizeFor(bv.fxList, "cc") then
        recs[#recs + 1] = { key = "cc", tokens = { "HARMFUL", "CROWD_CONTROL" },
            cand = { excludeSpellIDs = ex } }
    end

    -- Match All indicators in hand-off precedence: more AND terms first (the
    -- more specific set; the dispel-type picks OR into ONE term, so an extra
    -- type widens a set and never ranks it higher), ties by list order. Each
    -- keeps the atoms of the set it takes -- NOT crowd control unless it picks
    -- Crowd Control, which otherwise stays with its owner like it does for
    -- every indicator; a set that can never match takes nothing.
    local matchSets
    if matchTiles then
        local order, picks = {}, {}
        for i = 1, #matchTiles do
            local t = matchTiles[i]
            order[t], picks[t] = i, #MatchAtoms(t.claim, false)
        end
        table.sort(matchTiles, function(a, b)
            if picks[a] ~= picks[b] then return picks[a] > picks[b] end
            return order[a] < order[b]
        end)
        for i = 1, #matchTiles do
            local t = matchTiles[i]
            local atoms = MatchAtoms(t.claim, ccOn and t.claim.cc ~= true)
            local m = { tok = {}, cf = {} }
            for j = 1, #atoms do MatchAtom(m, atoms[j], true, dm) end
            if MatchFinish(m) then
                matchSets = matchSets or {}
                matchSets[#matchSets + 1] = { tile = t, atoms = atoms }
            end
        end
    end

    -- A Match All indicator that picks Crowd Control takes its matching crowd
    -- control out of the base CC row, which needs the row in record form (the
    -- legacy "cc" group's filter is declaration-fixed): the record the sized path
    -- builds, bound to the row's own CC-glow style and leading the row (ccLead).
    if matchSets and not claims.cc and not (eff.cc and FxSizeFor(bv.fxList, "cc")) then
        local ccRow = (allOn and not NegHas("cc")) or (not allOn and bv.cc == true and not matchOn)
            or fxCats.cc == true
        if ccRow then
            for i = 1, #matchSets do
                if matchSets[i].tile.claim.cc == true then
                    recs[#recs + 1] = { key = "cc", tokens = { "HARMFUL", "CROWD_CONTROL" },
                        cand = { excludeSpellIDs = ex }, ccLead = true }
                    break
                end
            end
        end
    end

    -- Category records: skipped in base when Show All covers them, always built for a claiming tile.
    if dispelOn and (claims.dispel or fxCats.dispel or not allOn) then
        local toks = { "HARMFUL" }
        if dispelToken then toks[#toks + 1] = dispelToken end
        Neg(toks, true, false, false)
        local cf
        if typedMap then
            cf = Cand(false, { includeDispelTypes = TYPED_DEBUFFS })
        else
            cf = Cand(false)
        end
        recs[#recs + 1] = { key = "dispel", tokens = toks, cand = cf, tile = claims.dispel }
    end
    if eff.raid and (claims.raid or fxCats.raid or not allOn) then
        recs[#recs + 1] = { key = "raid",
            tokens = Neg({ "HARMFUL", "RAID" }, true, true, false),
            cand = Cand(false), tile = claims.raid }
    end
    if eff.raidcombat and (claims.raidcombat or fxCats.raidcombat or not allOn) then
        local toks = Neg({ "HARMFUL", "RAID_IN_COMBAT" }, true, true, true)
        recs[#recs + 1] = { key = "raidcombat", tokens = toks,
            cand = Cand(false), tile = claims.raidcombat }
    end

    local function BoolTokens()
        local toks = Neg({ "HARMFUL" }, true, true, true)
        if eff.raidcombat or NegHas("raidcombat") then toks[#toks + 1] = "!RAID_IN_COMBAT" end
        if castActive then toks[#toks + 1] = "!PLAYER" end
        return toks
    end
    -- Cast By You: token record, lowest token rank (negates every other token
    -- owner; per-type dispel ownership reaches it through Cand's type folds).
    if eff.castbyme and (claims.castbyme or fxCats.castbyme or not allOn) then
        local toks = Neg({ "HARMFUL", "PLAYER" }, true, true, true)
        if eff.raidcombat or NegHas("raidcombat") then toks[#toks + 1] = "!RAID_IN_COMBAT" end
        recs[#recs + 1] = { key = "castbyme", tokens = toks, cand = Cand(false), tile = claims.castbyme }
    end
    -- Per-type dispels: one include-map record per shown type. Only crowd
    -- control is negated (cc owns every overlap); every other record excludes
    -- the type through typeEx, so each record owns its type outright.
    for i = 1, #TYPE_ORDER do
        local cat = TYPE_ORDER[i]
        if eff[cat] and (claims[cat] or fxCats[cat] or not allOn) then
            recs[#recs + 1] = { key = cat, tokens = Neg({ "HARMFUL" }, true, false, false),
                cand = Cand(false, { includeDispelTypes = TYPE_INCLUDE[cat] }), tile = claims[cat] }
        end
    end
    -- Boss/role merge into one record only when they route to the SAME place; split claims build separate records.
    local bossTile, roleTile = claims.boss, claims.role
    local bossOn = eff.boss and (bossTile or fxCats.boss or not allOn)
    local roleOn = eff.role and (roleTile or fxCats.role or not allOn)
    if bossOn and roleOn and bossTile == roleTile then
        recs[#recs + 1] = { key = "bossrole", tokens = BoolTokens(),
            cand = Cand(true, { isBossOrRoleAura = true }), tile = bossTile }
    else
        if bossOn then
            recs[#recs + 1] = { key = "boss", tokens = BoolTokens(),
                cand = Cand(true, { isBossAura = true }), tile = bossTile }
        end
        if roleOn then
            recs[#recs + 1] = { key = "role", tokens = BoolTokens(),
                cand = Cand(true, { isRoleAura = true }), tile = roleTile }
        end
    end
    if eff.priority and (claims.priority or fxCats.priority or not allOn) then
        recs[#recs + 1] = { key = "priority", tokens = BoolTokens(),
            cand = Cand(true, { isPriorityAura = true }), tile = claims.priority }
    end
    -- Can Apply Aura: boolean record (debuffs the player's own class can apply),
    -- same shape and overlap doctrine as the other boolean categories.
    if eff.canapply and (claims.canapply or fxCats.canapply or not allOn) then
        recs[#recs + 1] = { key = "canapply", tokens = BoolTokens(),
            cand = Cand(true, { canApplyAura = true }), tile = claims.canapply }
    end

    -- Non-Player Auras: boolean record (isFromPlayerOrPlayerPet = false -- debuffs not caused by ANY player or
    -- player pet, engine-evaluated; a !PLAYER token would exclude only YOUR casts, never other players' Sated/Forbearance noise). Full
    -- token negation set keeps token categories owning their overlaps; Important, Boss, Role and Can Apply own
    -- theirs through the ownership fold below. Pure subset of the all-record
    -- under Show All, so the base skips it there; a claiming tile or a per-filter effect still forces it (same
    -- routing as the other boolean categories).
    if eff.nonplayer and (claims.nonplayer or fxCats.nonplayer or not allOn) then
        recs[#recs + 1] = { key = "nonplayer", tokens = BoolTokens(),
            cand = Cand(false, { isFromPlayerOrPlayerPet = npAny }), tile = claims.nonplayer }
    end

    -- MATCH ALL: ONE conjunction record per Match All set, hosted by `tile` (nil =
    -- the base, from its raw show lane, MatchSpec). Icon Effects (the owner's
    -- own list) only PAINT here: a block on a category inside the set paints
    -- the whole group (its stamped category list matches the block); a block on
    -- a category X outside the set splits the rest into (set AND X, painted) and
    -- (set AND NOT X), in block order, until a block reaches inside the set.
    -- A part that can never match is skipped, so a hidden or claimed X paints
    -- nothing (Hide beats an effect). Exact complements (every category, the
    -- boolean ones included, has an exact opposite): no debuff lands in two
    -- parts. A set that can never match builds nothing (ns.DM_MatchEmpty and
    -- ns.DM_TileMatchEmpty are the options warnings' tests).
    local function EmitMatch(rest, cats, fl, tile)
        local restT, restC = MatchFinish(rest)
        if restT and fl then
            local inSet, split = {}, {}
            for i = 1, #cats do inSet[cats[i]] = true end
            for i = 1, #fl do
                local e = fl[i]
                if FxEntryActive(e) then
                    local xs, inside = {}, false
                    for cat, on in pairs(e.filters) do
                        if on then
                            if inSet[cat] then inside = true end
                            xs[#xs + 1] = cat
                        end
                    end
                    if inside then break end
                    table.sort(xs)
                    for k = 1, #xs do
                        local X = xs[k]
                        if restT and not split[X] then
                            split[X] = true
                            local pos = MatchCopy(rest)
                            if MatchApply(pos, X, true, dm) then
                                local pT, pC = MatchFinish(pos)
                                if pT then
                                    local pcats = { X }
                                    for c = 1, #cats do pcats[#pcats + 1] = cats[c] end
                                    table.sort(pcats)
                                    pC.excludeSpellIDs = ex
                                    recs[#recs + 1] = { key = "match:" .. table.concat(pcats, "+"),
                                        tokens = pT, cand = pC, cats = pcats, tile = tile, match = true }
                                    local negm = MatchCopy(rest)
                                    MatchApply(negm, X, false, dm)
                                    rest = negm
                                    restT, restC = MatchFinish(negm)
                                end
                            end
                        end
                    end
                    if not restT then break end
                end
            end
        end
        if restT then
            restC.excludeSpellIDs = ex
            recs[#recs + 1] = { key = "match:" .. table.concat(cats, "+"),
                tokens = restT, cand = restC, cats = cats, tile = tile, match = true }
        end
    end
    if matchOn then
        local rest, cats = MatchSpec(bv, bv.neg, dm, claims)
        EmitMatch(rest, cats, bv.fxList, nil)
    end

    -- Match All indicators: each renders its set in its own container with its
    -- own hide lane and Icon Effects, plus the base hide lane wherever that
    -- reaches a claiming indicator's records today: dispel-type categories
    -- always, token categories no pick outranks (TokHideOwned), boolean ones off
    -- All Debuffs, and nothing at all on a set that picks Crowd Control (cc
    -- records take no folds) -- never on a category the indicator picks, and
    -- never where it would empty the picks (a pick beats a hide, as a claim's
    -- own filter does). Crowd control stays out unless picked (see matchSets).
    -- Whatever the indicator's own hide lane and Has Duration drop from its set
    -- shows nowhere, the claims policy.
    if matchTiles then
        for i = 1, #matchTiles do
            local t = matchTiles[i]
            local m, cats = MatchSpec(t.claim, t.neg, dm)
            if ccOn and t.claim.cc ~= true then MatchApply(m, "cc", false, dm) end
            if neg and t.claim.cc ~= true then
                for c = 1, #CATS do
                    local cat = CATS[c]
                    if neg[cat] == true and cat ~= "cc" and t.claim[cat] ~= true
                        and not (allOn and (MATCH_BOOL[cat] or cat == "nonplayer"))
                        and not TokHideOwned(t.claim, cat) then
                        local try = MatchCopy(m)
                        MatchApply(try, cat, false, dm)
                        if MatchFinish(try) then m = try end
                    end
                end
            end
            EmitMatch(m, cats, t.fxList, t)
        end
    end

    -- Tile-hosted catch-all: the first enabled grid tile in catch-all state
    -- (All Debuffs checked, or Has Duration alone -- the duration fold below
    -- narrows it) renders its own broad record. Independent of the base record
    -- on purpose: negating "everything" out of the base would empty it, so
    -- overlap with a broad base is accepted (a deliberate user config). BoolTokens
    -- negates token categories rendered or hidden elsewhere, and the ownership
    -- fold below drops every boolean record's content, so categorized
    -- content stays single-rendered. Under Match All the base conjunction is
    -- NOT negated here (NOT(A AND B) is no single filter), so its content also
    -- shows in this indicator (accepted, like a broad base).
    if claimsAll then
        local cf = Cand(false)
        if sub then
            if sub.boss then cf.isBossAura = false end
            if sub.role then cf.isRoleAura = false end
            if sub.priority then cf.isPriorityAura = false end
            if sub.nonplayer then cf.isFromPlayerOrPlayerPet = npHideVal end
            if sub.canapply then cf.canApplyAura = false end
        end
        recs[#recs + 1] = { key = "all", tokens = BoolTokens(),
            cand = cf, tile = claimsAll }
    end

    -- Dead-corpse catch-all: ONE indicator showing Non-Player Auras drops ALL its
    -- filters while its unit is dead and shows every debuff instead (persist-through-
    -- death NPC debuffs matter for res decisions). Compiled as an extra token-only
    -- record (HARMFUL + hygiene excludes; token-only on purpose -- candidate flags
    -- don't stream on dead units) parked at 0; the apply pass wires the death-edge
    -- swap (park the indicator's normal records, unpark this). Qualifier = first
    -- enabled ICONS tile whose show lane includes nonplayer, else the base grid's
    -- nonplayer checkbox; suppressed entirely when a literal All Debuffs indicator
    -- exists (base Show All or a grid tile's All bit) -- everything already shows.
    do
        local deadTile, deadBlocked
        if allOn then deadBlocked = true end
        local dtiles = ns.DM_ActiveTiles()
        if dtiles then
            for i = 1, #dtiles do
                local t = dtiles[i]
                if t.enabled and (t.type == "icons" or t.type == "square") and t.all == true then
                    deadBlocked = true
                end
                if not deadTile and t.enabled and t.type == "icons" and t.claim and t.claim.nonplayer then
                    deadTile = t
                end
            end
        end
        -- The From Any Player flavor is not "Non-Player Auras": no corpse swap.
        if not deadBlocked and not npAny and (deadTile or bv.nonplayer == true) then
            recs[#recs + 1] = { key = "npdead", tokens = { "HARMFUL" },
                cand = { excludeSpellIDs = ex }, deadOnly = true, tile = deadTile }
        end
    end

    -- Ownership fold: one linear owner order over the boolean records (BOOL_OWN:
    -- Important > Boss > Role > Can Apply > Non-Player, catch-alls last).
    -- Candidate booleans compare exactly, so false values partition in and out
    -- of restriction. While a boolean record exists anywhere (base show lane, a
    -- claiming indicator or an Icon Effect), every record ranked below it drops
    -- its content (a false value; Non-Player's complement for the catch-alls),
    -- so a debuff lands in the highest-ranked record it matches and both
    -- catch-alls (the base and the indicator All Debuffs records) keep only
    -- what no boolean record shows. A record takes only HIGHER ranks, and only
    -- from a higher record that does not already hide its category, so the
    -- order never cycles. Only empty fields are set, so a record's own filter
    -- and the hide lanes' folds (same values) always win; cc, npdead and Match
    -- All records take no fold. A setup without two of these records side by
    -- side builds byte-identical payloads, and a changed payload declares its
    -- new variant once through the usual missing-group path.
    do
        local hasPri, hasBoss, hasRole, hasCan, hasNp = false, false, false, false, false
        local byCat = {}
        for i = 1, #recs do
            local r = recs[i]
            local k = r.key
            if k == "priority" then hasPri = true; byCat.priority = r
            elseif k == "boss" then hasBoss = true; byCat.boss = r
            elseif k == "role" then hasRole = true; byCat.role = r
            elseif k == "bossrole" then hasBoss = true; hasRole = true; byCat.boss = r; byCat.role = r
            elseif k == "canapply" then hasCan = true; byCat.canapply = r
            elseif k == "nonplayer" then hasNp = true end
        end
        -- True when record h already keeps category c out: the base add-mode
        -- hide lane Cand folded in, or its indicator's hide lane (applied below).
        local function Hides(h, c)
            local tn = h.tile and h.tile.neg
            if tn and tn[c] == true then return true end
            if c == "nonplayer" then return h.cand.isFromPlayerOrPlayerPet == npHideVal end
            return h.cand[MATCH_BOOL[c]] == false
        end
        -- A lower record keyed lk takes h's NOT only while h can show part of
        -- lk's content: an h that already hides lk's category shares none of it,
        -- and folding it too would drop that overlap from both. A merged
        -- Boss/Role record with either half hidden keeps its overlap.
        local function Owns(h, lk)
            if not h then return false end
            if lk == "all" then return true end
            if lk == "bossrole" then return not (Hides(h, "boss") or Hides(h, "role")) end
            return not Hides(h, lk)
        end
        if hasPri or hasBoss or hasRole or hasCan or hasNp then
            for i = 1, #recs do
                local r = recs[i]
                local own = BOOL_OWN[r.key]
                if own then
                    local cf, rank, k = r.cand, own.rank, r.key
                    if rank > 1 and cf.isPriorityAura == nil and Owns(byCat.priority, k) then cf.isPriorityAura = false end
                    if rank > 2 and cf.isBossAura == nil and Owns(byCat.boss, k) then cf.isBossAura = false end
                    if rank > 3 and cf.isRoleAura == nil and Owns(byCat.role, k) then cf.isRoleAura = false end
                    if rank > 4 and cf.canApplyAura == nil and Owns(byCat.canapply, k) then cf.canApplyAura = false end
                    if rank > 5 and hasNp and cf.isFromPlayerOrPlayerPet == nil then
                        cf.isFromPlayerOrPlayerPet = npHideVal
                    end
                end
            end
        end
        -- An Icon Effect on a lower-ranked boolean keeps painting what the fold
        -- above moved out of that category's group: each record ranked above it
        -- walks its OWN owner list in block order, stops at a block that already
        -- paints its own category (first matching block wins), and splits its
        -- remainder into an exact complement pair per lower category a block
        -- names. The matching half stamps both categories (the Non-Player half
        -- keeps BOOL_OWN npKey/npCats); the rest keeps its key. A merged
        -- Boss/Role group paints both constituents, so a split below it takes
        -- both. Setups without such a block build byte-identical records.
        local has = { boss = hasBoss, role = hasRole, canapply = hasCan, nonplayer = hasNp }
        local merged = byCat.boss ~= nil and byCat.boss == byCat.role
        local n0 = #recs
        for i = 1, n0 do
            local r = recs[i]
            local own = BOOL_OWN[r.key]
            local fl
            if own and own.cats then
                if r.tile then fl = r.tile.fxList else fl = bv.fxList end
            end
            if fl then
                local cf, tn, done = r.cand, r.tile and r.tile.neg, {}
                for j = 1, #fl do
                    local e = fl[j]
                    if FxEntryActive(e) then
                        local f, inside = e.filters, false
                        for c = 1, #own.cats do
                            if f[own.cats[c]] then inside = true end
                        end
                        if inside then break end
                        local xs = {}
                        for cat, on in pairs(f) do
                            if on then xs[#xs + 1] = cat end
                        end
                        if merged and (f.boss or f.role) then
                            if not f.boss then xs[#xs + 1] = "boss" end
                            if not f.role then xs[#xs + 1] = "role" end
                        end
                        table.sort(xs)
                        for x = 1, #xs do
                            local X = xs[x]
                            local xo = BOOL_OWN[X]
                            if xo and xo.field and xo.rank > own.rank and has[X] and not done[X]
                                and cf[xo.field] == nil and not (tn and tn[X] == true) then
                                done[X] = true
                                local c2, t2 = {}, {}
                                for kk, v in pairs(cf) do c2[kk] = v end
                                for kk = 1, #r.tokens do t2[kk] = r.tokens[kk] end
                                local key, pcats = own.npKey, own.npCats
                                if X == "nonplayer" then
                                    c2[xo.field], cf[xo.field] = npAny, npHideVal
                                else
                                    c2[xo.field], cf[xo.field] = true, false
                                    key = r.key .. "+" .. X
                                    pcats = { X }
                                    if merged and (X == "boss" or X == "role") then
                                        pcats[2] = (X == "boss") and "role" or "boss"
                                    end
                                    for c = 1, #own.cats do pcats[#pcats + 1] = own.cats[c] end
                                end
                                recs[#recs + 1] = { key = key, tokens = t2, cand = c2,
                                    tile = r.tile, cats = pcats }
                            end
                        end
                    end
                end
            end
        end
    end

    -- Tile HIDE lanes: a hosting tile's hide lane folds into every record it
    -- hosts, additive to the base lane (which already rode Cand/sub above).
    -- Token categories negate via tokens, typed dispels via the exclude map,
    -- boolean categories via false-valued candidate booleans -- always
    -- deferring to a record's own positive filter (own-category hides are
    -- UI-locked; the key checks here are the engine-side guard). The cc
    -- record takes NO folds at all (base parity: ccCand bypasses Cand, so the
    -- base hide lane never touches cc content either -- cc owns its overlaps,
    -- and a magic stun must never vanish from both cc and dispel).
    local function HasTok(toks, tok)
        for i = 1, #toks do if toks[i] == tok then return true end end
        return false
    end
    for i = 1, #recs do
        local r = recs[i]
        local tn = r.tile and r.tile.neg
        -- npdead ignores ALL filters by definition: no hide-lane folds, no duration cap.
        -- Match All records already carry their indicator's hide lane (MatchSpec).
        if tn and r.key ~= "cc" and r.key ~= "npdead" and not r.match then
            local toks, cf, key = r.tokens, r.cand, r.key
            if tn.cc == true and not HasTok(toks, "!CROWD_CONTROL") then
                toks[#toks + 1] = "!CROWD_CONTROL"
            end
            if tn.dispel == true and key ~= "dispel" then
                if dispelMode == "typed" then
                    if not cf.includeDispelTypes then cf.excludeDispelTypes = TYPED_DEBUFFS end
                elseif not HasTok(toks, "!RAID_PLAYER_DISPELLABLE") then
                    toks[#toks + 1] = "!RAID_PLAYER_DISPELLABLE"
                end
            end
            if tn.raid == true and key ~= "raid" and not HasTok(toks, "!RAID") then
                toks[#toks + 1] = "!RAID"
            end
            if tn.raidcombat == true and key ~= "raidcombat" and not HasTok(toks, "!RAID_IN_COMBAT") then
                toks[#toks + 1] = "!RAID_IN_COMBAT"
            end
            if tn.boss == true and cf.isBossAura == nil and cf.isBossOrRoleAura == nil then cf.isBossAura = false end
            if tn.role == true and cf.isRoleAura == nil and cf.isBossOrRoleAura == nil then cf.isRoleAura = false end
            if tn.priority == true and cf.isPriorityAura == nil then cf.isPriorityAura = false end
            if tn.nonplayer == true and key ~= "nonplayer" and cf.isFromPlayerOrPlayerPet == nil then
                cf.isFromPlayerOrPlayerPet = npHideVal
            end
            -- Less common categories: token, boolean, and per-type folds.
            if tn.castbyme == true and key ~= "castbyme" and not HasTok(toks, "!PLAYER") then
                toks[#toks + 1] = "!PLAYER"
            end
            if tn.canapply == true and cf.canApplyAura == nil then cf.canApplyAura = false end
            for ti = 1, #TYPE_ORDER do
                local tcat = TYPE_ORDER[ti]
                if tn[tcat] == true and key ~= tcat then ExcludeType(cf, TYPE_CATS[tcat]) end
            end
        end
    end

    -- Has Duration fold: the owner surface's modifier ANDs the native duration
    -- gate onto every record it owns (base records read dm, tile-hosted read
    -- their tile). maxDuration rejects duration == 0 (permanents) and anything
    -- above the cap, so math.huge keeps every timed debuff and drops only
    -- permanents. cc records are exempt like every other fold: the legacy cc
    -- group's candidates are declaration-fixed (no live retake), so the base
    -- cc surfaces could never honor a flip -- crowd control always shows.
    -- Also stamp each record with its owner list's resolved Size (base reads
    -- base blocks, tile-hosted reads its tile's).
    for i = 1, #recs do
        local r = recs[i]
        local owner = r.tile or bv
        -- Max Duration (seconds) is the same native gate with a real cap; it
        -- implies Has Duration (a capped aura is a timed aura). nil = Unlimited
        -- = no field on the candidate table at all.
        local cap = owner.maxDurSec or (owner.hasDuration == true and math.huge) or nil
        if cap and r.key ~= "cc" and r.key ~= "npdead" then
            r.cand.maxDuration = cap
        end
        r.fxSize = FxSizeFor(r.tile and r.tile.fxList or bv.fxList, r.cats or r.key)
    end

    -- HAND-OFF: each Match All set (matchSets, in precedence order) is taken out
    -- of every record not yet settled -- the base, Match Any indicators, the
    -- catch-alls and lower-precedence Match All indicators -- by splitting the
    -- record into exact disjoint parts outside the set (Carve). Parts keep the
    -- record's key, host, category stamp, size and flags, so Icon Effects, sizes
    -- and the CC row behave as before; a record that shares nothing with the
    -- set stays byte-identical. The dead-corpse record shows everything by
    -- design and is never split.
    if matchSets then
        local settled = {}
        for k = 1, #matchSets do
            local set = matchSets[k]
            settled[set.tile] = true
            local out = {}
            for i = 1, #recs do
                local r = recs[i]
                local parts
                if not r.deadOnly and not (r.tile and settled[r.tile]) then
                    parts = Carve(r, set.atoms, dm)
                end
                if parts then
                    for p = 1, #parts do
                        local toks, cf = MatchFinish(parts[p])
                        if toks then
                            out[#out + 1] = { key = r.key, tokens = toks, cand = cf, tile = r.tile,
                                cats = r.cats, fxSize = r.fxSize, match = r.match, ccLead = r.ccLead }
                        end
                    end
                else
                    out[#out + 1] = r
                end
            end
            recs = out
        end
    end

    return recs, ccCand, claims, Cand, fxCats, matchOn
end

-- Shared "Match All can never match" test: the builder above builds nothing
-- for such a set, and the options page's empty-selection warning asks the
-- same question through this. False whenever Match All is not live.
function ns.DM_MatchEmpty(view)
    local dm = DM()
    if not (view and dm and MatchOn(view)) then return false end
    local _, claims = EffectiveState(view, true)
    return MatchFinish((MatchSpec(view, view.neg, dm, claims))) == nil
end

-- Indicator Match All (options: the Filters summary join, the sidebar
-- subtitle and the "can never match" warning).
function ns.DM_TileMatchOn(t)
    return t ~= nil and TileMatchOn(t)
end

function ns.DM_TileMatchEmpty(t)
    local dm = DM()
    if not (t and dm and TileMatchOn(t)) then return false end
    return TileMatchEmpty(t, dm)
end

-- Order-independent fingerprint of a candidate-filter table. Candidate payloads are DECLARATION-FIXED
-- (SetAuraGroupCandidateFilters on a live group does not retake), so a payload change must land in the group key
-- and declare a fresh variant. Number-keyed sets (spell ids) fingerprint as count:sum; string-keyed sets (dispel names) join outright.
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

-- Group keys embed the normalized filter string AND the candidate fingerprint (both declaration-fixed), so any
-- change to a record's negation set or candidate payload (subtracted boolean categories, typed-dispel exclude, lust
-- exclude set) declares a NEW variant group and parks the old at 0 (add-only engine, leak-free). Boolean records
-- share token sets, so the record-key prefix keeps them distinct.
local function GroupKey(AKL, r)
    -- "|sz" marks a SIZED record (group->style binding fixed at declare, so gaining/losing a Size swaps the
    -- variant); size VALUE excluded on purpose since the sized style key is stable per category and its content
    -- rebuilds on edits, so a slider drag restyles buttons instead of minting an engine batch per step.
    -- "|lead" marks the CC row's record form (its own style and flow slot, see BuildRecords).
    return "dm_" .. r.key .. "|" .. AKL.Filter(unpack(r.tokens))
        .. (r.fxSize and "|sz" or "") .. (r.ccLead and "|lead" or "") .. "|" .. CandFP(r.cand)
end

-- Effect-tile category resolution: one live-settable slot per tile.
local function EffectFilterFor(dm, cat)
    if cat == "cc" then return { "HARMFUL", "CROWD_CONTROL" }, nil end
    if cat == "raid" then return { "HARMFUL", "RAID" }, nil end
    if cat == "raidcombat" then return { "HARMFUL", "RAID_IN_COMBAT" }, nil end
    if cat == "dispel" then
        -- Follows the base dispel flavor: by-you token or typed include map.
        if dm.dispelMode == "typed" then
            return { "HARMFUL" }, { includeDispelTypes = TYPED_DEBUFFS }
        end
        return { "HARMFUL", "RAID_PLAYER_DISPELLABLE" }, nil
    end
    if cat == "boss" then return { "HARMFUL" }, { isBossAura = true } end
    if cat == "role" then return { "HARMFUL" }, { isRoleAura = true } end
    -- Follows the base Non-Player flavor (false = Non-Player Auras, true = From Any Player).
    if cat == "nonplayer" then return { "HARMFUL" }, { isFromPlayerOrPlayerPet = dm.nonplayerMode == "any" } end
    if cat == "castbyme" then return { "HARMFUL", "PLAYER" }, nil end
    if TYPE_CATS[cat] then return { "HARMFUL" }, { includeDispelTypes = TYPE_INCLUDE[cat] } end
    if cat == "canapply" then return { "HARMFUL" }, { canApplyAura = true } end
    -- Catch-all pseudo-category (TileCatchAllOn tiles; the duration modifier folds in via EffectFilterForTile).
    if cat == "all" then return { "HARMFUL" }, nil end
    -- "priority" (default)
    return { "HARMFUL" }, { isPriorityAura = true }
end

-- Effect-slot resolution with the tile's HIDE lane and Has Duration modifier
-- folded in (same doctrine as record synthesis: tokens for token categories,
-- the typed exclude map for typed dispels, false-valued candidate booleans for
-- the rest, maxDuration for the modifier; a slot's own category defers, and
-- the cc slot takes no folds at all -- cc owns its overlaps, base parity with
-- ccCand bypassing Cand).
local function EffectFilterForTile(dm, t, cat)
    local cap = t and (t.maxDurSec or (t.hasDuration == true and math.huge)) or nil
    -- Match All: ONE conjunction slot from the tile's lanes (its hide lane is in
    -- the spec). A set that can never match keeps a plain filter; FxApply's gate
    -- (fx.matchLive) silences the slot instead.
    if cat == "match" then
        local toks, cf = MatchFinish((MatchSpec(t.claim, t.neg, dm)))
        if not toks then return { "HARMFUL" }, {} end
        if cap then cf.maxDuration = cap end
        return toks, cf
    end
    local toks, cf = EffectFilterFor(dm, cat)
    if cap and cat ~= "cc" then
        cf = cf or {}
        if cf.maxDuration == nil then cf.maxDuration = cap end
    end
    local tn = t and t.neg
    if tn and cat ~= "cc" then
        if tn.cc == true then toks[#toks + 1] = "!CROWD_CONTROL" end
        if tn.dispel == true and cat ~= "dispel" then
            if dm.dispelMode == "typed" then
                cf = cf or {}
                if not cf.includeDispelTypes then cf.excludeDispelTypes = TYPED_DEBUFFS end
            else
                toks[#toks + 1] = "!RAID_PLAYER_DISPELLABLE"
            end
        end
        if tn.raid == true and cat ~= "raid" then toks[#toks + 1] = "!RAID" end
        if tn.raidcombat == true and cat ~= "raidcombat" then toks[#toks + 1] = "!RAID_IN_COMBAT" end
        if tn.boss == true and cat ~= "boss" then
            cf = cf or {}
            if cf.isBossAura == nil then cf.isBossAura = false end
        end
        if tn.role == true and cat ~= "role" then
            cf = cf or {}
            if cf.isRoleAura == nil then cf.isRoleAura = false end
        end
        if tn.priority == true and cat ~= "priority" then
            cf = cf or {}
            if cf.isPriorityAura == nil then cf.isPriorityAura = false end
        end
        if tn.nonplayer == true and cat ~= "nonplayer" then
            cf = cf or {}
            if cf.isFromPlayerOrPlayerPet == nil then cf.isFromPlayerOrPlayerPet = (dm.nonplayerMode ~= "any") end
        end
        if tn.castbyme == true and cat ~= "castbyme" then toks[#toks + 1] = "!PLAYER" end
        if tn.canapply == true and cat ~= "canapply" then
            cf = cf or {}
            if cf.canApplyAura == nil then cf.canApplyAura = false end
        end
        -- Per-type hides: the typed dispel slot's include map shrinks (copy),
        -- any other slot gains an exclude entry; a slot's own type is skipped.
        for ti = 1, #TYPE_ORDER do
            local tcat = TYPE_ORDER[ti]
            if tn[tcat] == true and cat ~= tcat then
                local T = TYPE_CATS[tcat]
                cf = cf or {}
                local inc = cf.includeDispelTypes
                if inc then
                    if inc[T] then
                        local m = {}
                        for k, v in pairs(inc) do m[k] = v end
                        m[T] = nil
                        cf.includeDispelTypes = m
                    end
                elseif cf.excludeDispelTypes ~= TYPED_DEBUFFS then
                    local m = {}
                    if cf.excludeDispelTypes then
                        for k, v in pairs(cf.excludeDispelTypes) do m[k] = v end
                    end
                    m[T] = true
                    cf.excludeDispelTypes = m
                end
            end
        end
    end
    return toks, cf
end

-- Effect-tile category set: claimed categories plus the "all" pseudo-category
-- while the tile is in catch-all state (nil when the tile targets nothing);
-- under Match All the one "match" pseudo-category instead (the per-pick slots
-- stay declared, silenced by FxApply's gate). "anyplayer" is skipped as in
-- TileCatchAllOn: EffectFilterFor would turn it into the Important filter.
local MATCH_FX_SET = { match = true }
local function EffectCatSet(t)
    if TileMatchOn(t) then return MATCH_FX_SET end
    local set
    if t.claim then
        for cat, on in pairs(t.claim) do
            if on and cat ~= "anyplayer" then
                set = set or {}
                set[cat] = true
            end
        end
    end
    if TileCatchAllOn(t) then
        set = set or {}
        set.all = true
    end
    return set
end

-------------------------------------------------------------------------------
-- Tile containers (per button, persistent, parked when unused)
-------------------------------------------------------------------------------

-- Per-slot-button refs for the effect appliers (weak keys: engine buttons are pooled frames, never write properties onto them).
local fxRefs = setmetatable({}, { __mode = "k" })

-- Effect visuals: ALL created in the slot's extraInit, the ONLY window where insecure calls on the engine button
-- are legal (elsewhere the engine permanently denies reads/writes and the restyler's pcall swallows the denial
-- silently, so creating in the applier builds nothing, ever). FxApply only parameterizes frames we own. Children
-- hang off the slot button (visibility rides the aura match) and anchor OUTWARD to our clean frames (unit button /
-- health), the dispel-overlay/BmEffectInit precedent. FxHideAll hides every effect visual on one slot button
-- (shared by filter-gated slots and teardown paths).
local function FxHideAll(dd)
    if dd.dmFxGlow then
        if dd.dmFxGlow._euiGlowActive then EllesmereUI.Glows.StopGlow(dd.dmFxGlow) end
        dd.dmFxGlow:Hide()
    end
    if dd.dmFxHcFrame then dd.dmFxHcFrame:Hide() end
    if dd.dmFxGeoF then dd.dmFxGeoF:Hide() end
end

-- Frame Glow tiles draw Pixel only: their prewarm builds the animated ants alone.
local TILE_GLOW_NEED = { ants = true }

-- Creation-window builder: one kind-specific visual set per effect slot, parked hidden until the applier arms it.
-- Runs in extraInit inside a CreateFrameBatch: an error here kills the whole slot declaration, hence the pcall-degraded engine binding.
-- owner: the tile container, which keys its Health Bar Color overlays in the bar's tint registry (the stale sweep drops only its own).
local function FxCreateVisuals(button, dd, kind, hostBtn, health, owner)
    if not dd then return end
    if kind == "glow" then
        local g = CreateFrame("Frame", nil, button)
        -- The Party Frames kit glows round the visible party frame; the
        -- level band stays the unit button's.
        g:SetAllPoints((health and health._euiKitRef) or hostBtn)
        g:SetFrameLevel((hostBtn:GetFrameLevel() or 1) + 15)
        g:EnableMouse(false)
        g:Hide()
        dd.dmFxGlow = g
        -- Every region a later color/parameter/background change can need, created here in the window.
        EllesmereUI.Glows.PrewarmEngineHost(g, 24, 24, TILE_GLOW_NEED)
        -- The slot button runs the glow's animations itself (only while it shows an aura), where the client
        -- can. The slot registers no icon: it gets a hidden one here, which restarts the glow on a later change.
        if EllesmereUI.Glows.BindEngineHost(g, button, dd) then
            EllesmereUI.AuraKit.EnsureKickIcon(button, dd)
        end
    elseif kind == "healthcolor" then
        -- BM healthcolor parity via an owned wrapper: level-tied WITH (not above) the health frame so the tint
        -- sorts against health's ARTWORK sublevels (above fill=0, below heal absorb/prediction=+1, shields=+3);
        -- anchored to the current-health area (the fill texture, or the rest of the bar under Inverted Fill) so it
        -- covers only current health. Wrapper is ours, so the level tie stays legal.
        local f = CreateFrame("Frame", nil, button)
        ns.RF_AnchorCurHealth(f, health, health.GetStatusBarTexture and health:GetStatusBarTexture())
        f:SetFrameLevel(health:GetFrameLevel())
        local tex = f:CreateTexture(nil, "ARTWORK", nil, 2)
        tex:SetAllPoints(f)
        f:Hide()
        dd.dmFxHcFrame = f
        dd.dmFxHc = tex
        ns.RF_RegisterBarTint(health, tex, f, owner)
        -- The frame's Corner Radius cuts the tint as it cuts the bar: it joins
        -- the unit button's rounded body.
        EllesmereUI.RoundedAttach(hostBtn, tex)
    elseif kind == "square" then
        local f = CreateFrame("Frame", nil, button)
        f:SetPoint("CENTER", health, "CENTER")
        f:SetSize(10, 10)
        local tex = f:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetAllPoints(f)
        f:Hide()
        dd.dmFxGeoF = f
        dd.dmFxSq = tex
    elseif kind == "bar" then
        local sb = CreateFrame("StatusBar", nil, button)
        sb:SetPoint("CENTER", health, "CENTER")
        sb:SetSize(10, 10)
        sb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        sb:SetMinMaxValues(0, 1)
        sb:SetValue(1)
        local bg = sb:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(sb)
        sb:Hide()
        dd.dmFxGeoF = sb
        dd.dmFxBar = sb
        dd.dmFxBarBg = bg
        -- Engine drives the fill from the aura's duration object; button call legal only HERE.
        local ok = pcall(button.SetDurationBar, button, sb, {})
        if not ok then pcall(button.SetDurationBar, button, sb) end
    end
end

local FX_GLOW_SPEC = {}
local function FxApplyInner(button, dd, refs, fx)
    if fx.kind == "glow" then
        local Glows = EllesmereUI.Glows
        local host = dd.dmFxGlow
        if not host then return end -- created in extraInit
        -- A bound host's button refuses our calls while auras are restricted (outside its creation window):
        -- re-run this style at the lift instead of letting the pcall below drop the change.
        if Glows.IsEngineHostBound(host) and not EllesmereUI.AuraKit.CanTouchButton(button) then
            EllesmereUI.AuraKit.DeferRestyle(dd.styleKey)
            return
        end
        host:Show()
        -- Tile color mode: nil has always meant default here (proc gold).
        local spec = FX_GLOW_SPEC
        spec.style = fx.glowType or 1
        spec.excludes = Glows.RECT_EXCLUDES
        spec.r, spec.g, spec.b = Glows.ResolveColor(fx.glowMode or "default", fx.r, fx.g, fx.b, 1, 0.78, 0.38)
        spec.lines, spec.thickness, spec.speed = fx.glowLines, fx.glowThickness, fx.glowSpeed
        spec.bg, spec.bgR, spec.bgG, spec.bgB = fx.glowBg, fx.glowBgR, fx.glowBgG, fx.glowBgB
        -- Size from the unit frame's REAL rect (refs.host is ours, outside the forbidden subtree, so the read is legal here).
        local rect = (refs.health and refs.health._euiKitRef) or refs.host
        local gw = rect:GetWidth() or 0
        local gh = rect:GetHeight() or 0
        if gw < 1 then gw = 24 end
        if gh < 1 then gh = gw end
        -- Engine host: C-side styles only (driver-ticked glows freeze on the forbidden slot subtree).
        Glows.StartSpecGlow(host, spec, gw, gh, "engine")

    elseif fx.kind == "healthcolor" then
        local f = dd.dmFxHcFrame
        local tex = dd.dmFxHc
        if not (f and tex) then return end -- created in extraInit
        -- Level tie set at creation; NO re-check here -- subtree reads (ours included) are denied outside the creation window and would kill this branch.
        -- The bar itself is OURS and outside that subtree, so the tint can read its
        -- fill texture here and keep the health bar's shading instead of flattening it.
        ns.RF_TintOverBarFill(tex, refs.health, fx.r or 1, fx.g or 0.2, fx.b or 0.2, fx.a or 0.5)
        -- Re-anchored to the bar's current fill direction on every restyle as well: a
        -- container back from the stale sweep missed the registry's re-anchor.
        ns.RF_AnchorCurHealth(f, refs.health,
            refs.health.GetStatusBarTexture and refs.health:GetStatusBarTexture())
        f:Show()

    elseif fx.kind == "square" then
        local gf = dd.dmFxGeoF
        if not gf then return end -- created in extraInit
        local w = fx.w or 10
        local h = fx.h or 10
        local sig = table.concat({ tostring(w), tostring(h), tostring(fx.corner),
            tostring(fx.offX), tostring(fx.offY) }, ",")
        if dd.dmFxGeo ~= sig then
            -- Geometry rides OUR frame (always-legal calls); the sig cache keeps repeat applies cheap.
            gf:SetSize(w, h)
            gf:ClearAllPoints()
            gf:SetPoint(fx.corner or "CENTER", refs.health, fx.corner or "CENTER",
                fx.offX or 0, fx.offY or 0)
            dd.dmFxGeo = sig
        end
        local tex = dd.dmFxSq
        if tex then tex:SetColorTexture(fx.r or 1, fx.g or 1, fx.b or 1, fx.a or 1) end
        gf:Show()

    elseif fx.kind == "bar" then
        local gf = dd.dmFxGeoF
        if not gf then return end -- created in extraInit
        -- BM_PlaceBar 1:1: width/height are FILL-axis sliders and Full toggles follow the fill axis, swapping
        -- screen edges when vertical. Geometry rides OUR StatusBar; sig cache keeps repeat applies cheap.
        local w = fx.w or 30
        local h = fx.h or 4
        local isVert = fx.orient == "VERTICAL"
        local sig = table.concat({ tostring(w), tostring(h), tostring(fx.corner),
            tostring(fx.offX), tostring(fx.offY), tostring(fx.orient),
            tostring(fx.fullW), tostring(fx.fullH), tostring(fx.lvl) }, ",")
        if dd.dmFxGeo ~= sig then
            local health = refs.health
            gf:SetOrientation(isVert and "VERTICAL" or "HORIZONTAL")
            gf:ClearAllPoints()
            local fullW, fullH
            if isVert then
                fullW, fullH = fx.fullH, fx.fullW
            else
                fullW, fullH = fx.fullW, fx.fullH
            end
            local pos = fx.corner or "BOTTOM"
            if fullW and fullH then
                gf:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
                gf:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
            elseif fullW then
                local vEdge = (pos:find("BOTTOM", 1, true) and "BOTTOM")
                    or (pos:find("TOP", 1, true) and "TOP") or ""
                local oy = fx.offY or 0
                gf:SetPoint(vEdge .. "LEFT", health, vEdge .. "LEFT", 0, oy)
                gf:SetPoint(vEdge .. "RIGHT", health, vEdge .. "RIGHT", 0, oy)
                gf:SetHeight(isVert and w or h)
            elseif fullH then
                local hEdge = (pos:find("RIGHT", 1, true) and "RIGHT")
                    or (pos:find("LEFT", 1, true) and "LEFT") or ""
                local ox = fx.offX or 0
                gf:SetPoint("TOP" .. hEdge, health, "TOP" .. hEdge, ox, 0)
                gf:SetPoint("BOTTOM" .. hEdge, health, "BOTTOM" .. hEdge, ox, 0)
                gf:SetWidth(isVert and h or w)
            else
                if isVert then gf:SetSize(h, w) else gf:SetSize(w, h) end
                gf:SetPoint(pos, health, pos, fx.offX or 0, fx.offY or 0)
            end
            -- Frame Level band relative to the unit button (our frame; the read is legal in the creation window).
            gf:SetFrameLevel((refs.host:GetFrameLevel() or 1) + (fx.lvl or 7))
            dd.dmFxGeo = sig
        end
        gf:SetReverseFill(fx.reverseFill or false)
        gf:SetStatusBarColor(fx.r or 0.25, fx.g or 0.8, fx.b or 0.45,
            (fx.colorOp or 100) / 100)
        if dd.dmFxBarBg then
            dd.dmFxBarBg:SetColorTexture(fx.bgR or 0, fx.bgG or 0, fx.bgB or 0,
                (fx.bgOp or 50) / 100)
        end
        gf:Show()
    end
end

local function FxApply(button, dd, style)
    local refs = fxRefs[button]
    local fx = style.fx
    if not (refs and fx) then return end

    -- Per-filter gating: an effect tile declares one slot per EVER-checked category
    -- (add-only engine -- a slot cannot be un-declared), so a slot whose category is
    -- currently UNCHECKED must render nothing. dd.dmCat is stamped at slot creation
    -- and fx.filters is the live checked set, so the two together are the gate. The
    -- catch-all pseudo-slot ("all") gates on the live tile's current catch-all
    -- state instead (never a claim key). Under Match All only the "match"
    -- pseudo-slot renders (fx.matchOn / fx.matchLive, resolved at style build).
    -- Both paths stay pcall-wrapped: this runs inside the engine's CreateFrameBatch,
    -- where an uncaught error aborts the whole batch and the slot never appears.
    if dd and fx.filters and ((dd.dmCat == "match" and fx.matchLive)
        or (not fx.matchOn and fx.filters[dd.dmCat])
        or (dd.dmCat == "all" and fx.tile and TileCatchAllOn(fx.tile))) then
        pcall(FxApplyInner, button, dd, refs, fx)
    else
        pcall(FxHideAll, dd)
    end
end

-- Icon-tile flow anchoring: corner-pinned chain, CENTER growth centers the
-- row on the anchor point's X (based on the defensives-row math, with tile
-- settings and the vertical seat kept flush with the anchored edge).
local function AnchorTileContainer(container, health, s, t, d)
    health = ns.RF_AnchorHost and ns.RF_AnchorHost(health, s) or health
    -- Pin shared with the tooltip-modifier eater (TilePin): point = corner for
    -- directional growth, the flush edge midpoint for CENTER growth.
    local point, corner, offX, offY = TilePin(t, s, d)
    -- Party Frames kit seat (TilePin): a TOPLEFT block flowing right,
    -- wrapping down.
    local kitSeat = point == "TOPLEFT" and ns.DM_KitTileY(t, s, d) ~= nil
    local grow = kitSeat and "RIGHT" or (t.growDirection or "CENTER")

    AK = AK or EllesmereUI.AuraKit
    -- Grid wrap: Icons Per Row >= 2 wraps lines away from the anchored edge (simple-grid convention, lowercase
    -- position tokens here); vertical growth flips the flow axis so lines become columns. Below 2 =
    -- single run, corner pick untouched.
    local per = tonumber(t.iconsPerRow) or 0
    local pl = kitSeat and "topleft" or (t.position or "top")
    local wrapUp = pl:find("bottom", 1, true) ~= nil
    local wrapLeft = pl:find("right", 1, true) ~= nil
    container:ClearAllPoints()
    if grow == "CENTER" then
        -- Center ONLY the growth (horizontal) axis on the position point; the
        -- vertical component sits flush with the anchored edge exactly like
        -- the directional branch below. (A full CENTER pin -- the raw
        -- defensives-row math -- straddled top/bottom edges by half an icon.)
        container:SetPoint(point, health, corner, offX, offY)
        local gV = (per >= 2 and wrapUp) and "UP" or "DOWN"
        AK.SetContainerAnchor(container, (gV == "UP") and "BOTTOMLEFT" or "TOPLEFT")
        AK.SetContainerGrowth(container, FlowDir("RIGHT"), FlowDir(gV))
    else
        container:SetPoint(corner, health, corner, offX, offY)
        local gV = (grow == "UP" or grow == "DOWN") and grow or "DOWN"
        local gH = (grow == "LEFT" or grow == "RIGHT") and grow or "RIGHT"
        if per >= 2 then
            if grow == "UP" or grow == "DOWN" then
                gH = wrapLeft and "LEFT" or "RIGHT"
            else
                gV = wrapUp and "UP" or "DOWN"
            end
            AK.SetContainerAnchor(container,
                ((gV == "UP") and "BOTTOM" or "TOP") .. ((gH == "LEFT") and "RIGHT" or "LEFT"))
        else
            AK.SetContainerAnchor(container, corner)
        end
        AK.SetContainerGrowth(container, FlowDir(gH), FlowDir(gV))
    end

    local size = EffectiveIconSize(d, t.size or 18)
    local spacing = t.spacing or 1
    local vertical = (grow == "UP" or grow == "DOWN")
    if per >= 2 then
        AK.SetContainerAxis(container, vertical)
        -- A column runs along the cells' height (Cropped Icons).
        local along = vertical and ns.DM_TileIconH(s, t, size) or size
        AK.SetContainerRowWidth(container, per * along + (per - 1) * spacing + 0.4)
    else
        AK.SetContainerAxis(container, false)
        AK.SetContainerRowWidth(container, vertical and (size + 0.4) or nil)
    end
end

-- Per-class tile fingerprints (style/geometry), keyed class .. ":" .. id.
local dmTileFP = {}

-- Ensures one tile's per-class style exists and is current: icon tiles reuse the debuff style at tile size; effect
-- tiles get a bare noRegions style whose applyExtra renders style.fx. szOv/szCat: an Icon Effects Size hosts the
-- sized record on its own STABLE per-category variant (content rebuilds on size edits, group variant swaps only at sized/unsized).
-- Grid-tile style core, shared by EnsureTileStyle and DM_RefreshSizedStyles: tile styles VIEW the base debuff
-- style keys, so a pure base-style edit must re-derive them here too or they render stale (same as sized siblings).
local function RefreshTileGridStyle(key, st, s, t, renderSize, font)
    local sv = TileStyleView(s, t)
    local v = ((ns.RFC_DebuffStyleFP and ns.RFC_DebuffStyleFP(sv, font)) or "")
        .. "|" .. tostring(renderSize)
        .. "|" .. FxListFP(t.fxList)
    if t.type == "square" then
        local c = t.color or {}
        v = v .. "|sq" .. string.format("%.2f,%.2f,%.2f,%.2f",
            c.r or 1, c.g or 0.35, c.b or 0.35, c.a or 1)
    end
    if st.style ~= v and ns.RFC_BuildDebuffStyle then
        st.style = v
        -- A square tile never crops (Cropped Icons is the icons' own).
        local sty = ns.RFC_BuildDebuffStyle(sv, renderSize, t.type == "square")
        if t.type == "square" then
            -- Square grid: flat color block over the icon (shared applier).
            sty.squareColor = t.color or { r = 1, g = 0.35, b = 0.35, a = 1 }
        end
        -- Per-tile Effects override the base-injected fx explicitly, including nil: a tile without blocks must not inherit the base.
        sty.fxList = FxListView(t.fxList)
        AK.styles[key] = sty
        AK.RestyleSoon(key)
    end
end

local function EnsureTileStyle(d, s, t, szOv, szCat)
    local cls = ClassToken(d)
    local key
    local isGrid = (t.type == "icons" or t.type == "square")
    if isGrid then
        key = "rf:dmt:" .. cls .. ":" .. tostring(t.id)
        if szOv then key = key .. ":sz:" .. tostring(szCat) end
    else
        key = "rf:dmfx:" .. cls .. ":" .. tostring(t.id)
    end
    local st = dmTileFP[key]
    if not st then st = {}; dmTileFP[key] = st end

    local font = (EllesmereUI.GetFontPath("raidFrames")) or ""
    local v
    if isGrid then
        -- Rebuild handles for DM_RefreshSizedStyles (base-style edits re-derive this key without an apply pass).
        st.cls, st.tid, st.szOv, st.grid = cls, t.id, szOv, true
        RefreshTileGridStyle(key, st, s, t,
            EffectiveIconSizeForClass(szOv or t.size or 18, cls), font)
    else
        local c = t.color or {}
        local bgc = t.barBgColor or {}
        local cl = {}
        if t.claim then
            for k2, on in pairs(t.claim) do if on then cl[#cl + 1] = k2 end end
            table.sort(cl)
        end
        -- Match All gate inputs (FxApply): on, and whether the set can match at all
        -- (reads the tile's lanes and the shared dispel / Non-Player flavors).
        local mOn = TileMatchOn(t)
        local mLive = mOn and not TileMatchEmpty(t, DM() or {})
        v = table.concat({ tostring(t.type), tostring(t.glowType), tostring(t.glowLines),
            tostring(t.glowThickness), tostring(t.glowSpeed), tostring(t.glowColorMode),
            ns.RF_GlowClassFP(t.glowColorMode),
            tostring(t.glowBackground), t.glowBackgroundColor and string.format("%.2f,%.2f,%.2f",
                t.glowBackgroundColor.r or 0, t.glowBackgroundColor.g or 0, t.glowBackgroundColor.b or 0) or "-",
            tostring(t.opacity), tostring(t.size),
            tostring(t.width), tostring(t.height), tostring(t.position),
            tostring(t.offsetX), tostring(t.offsetY),
            tostring(t.orientation), tostring(t.reverseFill),
            tostring(t.barFullWidth), tostring(t.barFullHeight),
            tostring(t.barColorOpacity), tostring(t.barBgOpacity),
            tostring(t.frameLevel),
            string.format("%.2f,%.2f,%.2f,%.2f", c.r or 1, c.g or 1, c.b or 1, c.a or 1),
            string.format("%.2f,%.2f,%.2f", bgc.r or 0, bgc.g or 0, bgc.b or 0),
            table.concat(cl, "+"), tostring(t.all), tostring(t.hasDuration),
            mOn and (mLive and "mA" or "mE") or "-",
        }, "|")
        if st.style ~= v then
            st.style = v
            AK.styles[key] = {
                noRegions = true,
                applyExtra = FxApply,
                fx = {
                    kind = t.type,
                    matchOn = mOn, matchLive = mLive,
                    -- Checked-filter set: the applier's per-slot gate (live table reference; the FP above rebuilds on changes).
                    filters = t.claim or {},
                    -- Live tile reference: the catch-all pseudo-slot's gate (see FxApply).
                    tile = t,
                    glowType = t.glowType or 1, glowLines = t.glowLines,
                    glowThickness = t.glowThickness, glowSpeed = t.glowSpeed,
                    glowMode = t.glowColorMode,
                    glowBg = t.glowBackground == true or nil,
                    glowBgR = t.glowBackgroundColor and t.glowBackgroundColor.r,
                    glowBgG = t.glowBackgroundColor and t.glowBackgroundColor.g,
                    glowBgB = t.glowBackgroundColor and t.glowBackgroundColor.b,
                    size = t.size,
                    w = t.width or 10, h = t.height or 10,
                    corner = CORNERS[t.position or "center"] or "CENTER",
                    offX = t.offsetX, offY = t.offsetY,
                    orient = t.orientation, reverseFill = t.reverseFill,
                    fullW = t.barFullWidth, fullH = t.barFullHeight,
                    colorOp = t.barColorOpacity, bgOp = t.barBgOpacity,
                    bgR = bgc.r, bgG = bgc.g, bgB = bgc.b,
                    lvl = BAR_FRAMELVL[t.frameLevel or "behindBorders"],
                    r = c.r, g = c.g, b = c.b,
                    -- Health color rides a dedicated Opacity setting (the swatch has no alpha strip there, matching BM).
                    a = (t.type == "healthcolor")
                        and ((t.opacity or 45) / 100) or c.a,
                },
            }
            AK.RestyleSoon(key)
        end
    end
    return key
end

-- Sized BASE-record styles: an Icon Effects block with a Size renders its categories at that size. Buttons take
-- physical size from the style at creation, so each sized category gets its own STABLE style key: content rebuilds
-- on size/base-style changes, group variant swaps only at the sized/unsized edge (GroupKey "|sz"). "cc" builds the
-- CC-glow flavor so sized crowd control keeps its glow; registry entries let the containers file refresh these on its own rebuilds (DM_RefreshSizedStyles).
local dmSizeFP = {}
local function EnsureBaseSizeStyle(d, s, cat, size)
    local cls = ClassToken(d)
    local key = "rf:dmsz:" .. cls .. ":" .. tostring(cat)
    local st = dmSizeFP[key]
    if not st then st = { cls = cls, cat = cat }; dmSizeFP[key] = st end
    st.rawSize = size
    size = EffectiveIconSizeForClass(size, cls)
    local font = (EllesmereUI.GetFontPath("raidFrames")) or ""
    local v = ((ns.RFC_DebuffStyleFP and ns.RFC_DebuffStyleFP(s, font)) or "")
        .. "|" .. tostring(size)
    if st.style ~= v and ns.RFC_BuildDebuffStyle then
        st.style = v
        local sty
        if cat == "cc" and ns.RFC_BuildDebuffCCStyle then
            sty = ns.RFC_BuildDebuffCCStyle(s, size)
        else
            sty = ns.RFC_BuildDebuffStyle(s, size)
        end
        AK.styles[key] = sty
        AK.RestyleSoon(key)
    end
    return key
end

-- Called by the containers file when it rebuilds a class's base debuff styles on a style-fingerprint change: a pure
-- style edit (border color, font) does not flip the config fingerprint (so the apply pass/EnsureBaseSizeStyle may not run) -- sized siblings must refresh here or render stale.
function ns.DM_RefreshSizedStyles(baseStyleKey, s)
    AK = AK or EllesmereUI.AuraKit
    if not AK then return end
    local cls = baseStyleKey:match("^rf:debuff:(.+)$")
    if not cls then return end
    local font = (EllesmereUI.GetFontPath("raidFrames")) or ""
    for key, st in pairs(dmSizeFP) do
        if st.cls == cls and st.style and st.rawSize then
            local size = EffectiveIconSizeForClass(st.rawSize, cls)
            local v = ((ns.RFC_DebuffStyleFP and ns.RFC_DebuffStyleFP(s, font)) or "")
                .. "|" .. tostring(size)
            if st.style ~= v and ns.RFC_BuildDebuffStyle then
                st.style = v
                local sty
                if st.cat == "cc" and ns.RFC_BuildDebuffCCStyle then
                    sty = ns.RFC_BuildDebuffCCStyle(s, size)
                else
                    sty = ns.RFC_BuildDebuffStyle(s, size)
                end
                AK.styles[key] = sty
                AK.RestyleSoon(key)
            end
        end
    end
    -- Grid tiles view the same base style keys; refresh them on this edge too.
    local act = ns.DM_ActiveTiles and ns.DM_ActiveTiles()
    if act then
        local byId = {}
        for i = 1, #act do byId[act[i].id] = act[i] end
        for key, st in pairs(dmTileFP) do
            if st.grid and st.cls == cls then
                local t = byId[st.tid]
                if t then
                    local size = EffectiveIconSizeForClass(st.szOv or t.size or 18, cls)
                    RefreshTileGridStyle(key, st, s, t, size, font)
                end
            end
        end
    end
end

-- Parks a tile container (the Buff Manager pool's park): hidden, and its buttons released at once -- record groups
-- to a cap of 0, effect slots switched off (where the client can; both clear their buttons right away, while a
-- hidden container's own re-parse waits until it shows) -- so each button stops the glow animations it runs
-- itself. Then switched off and bound to no unit, so nothing re-parses meanwhile; unit re-assignments skip it
-- (_dmParked) and the apply that shows it again unparks it and re-points it (_dmUnit). Repeat parks only hide.
local function ParkTileContainer(c)
    c:Hide()
    if c._dmParked then return end
    c._dmParked = true
    local AKit = EllesmereUI.AuraKit
    local grid = c._dmType == "icons" or c._dmType == "square"
    if c._dmDecl then
        for k in pairs(c._dmDecl) do
            if grid then
                AKit.SetGroupCap(c, k, 0)
            elseif c.SetAuraSlotEnabled then
                c:SetAuraSlotEnabled(k, false)
            end
        end
    end
    c:SetEnabled(false)
    c:SetUnit("none")
    c._dmUnit = "none"
end

-- Undoes ParkTileContainer before the apply configures and shows the container: its group caps come from the
-- apply itself, its effect slots switch back on here, and the apply's _dmUnit check re-points it.
local function UnparkTileContainer(c)
    if not c._dmParked then return end
    c._dmParked = nil
    c:SetEnabled(true)
    if c._dmDecl and c.SetAuraSlotEnabled and c._dmType ~= "icons" and c._dmType ~= "square" then
        for k in pairs(c._dmDecl) do c:SetAuraSlotEnabled(k, true) end
    end
end

-- Ensures one tile's container exists for this button (queued: container shells are combat-illegal). Effect tiles
-- declare their single slot at build; icon tiles get record groups from the apply pass (combat-legal adds on existing containers).
-- A container is built for one tile TYPE (effect slots vs record groups) and carries its own declared keys (_dmDecl).
-- Override layers fork the whole tile list, so a tile id can come back as another type: the built container parks
-- hidden (dmTilesParked[id][type]) and a parked container of the right type is restored before anything is built.
local function EnsureTileContainer(d, t)
    local tiles = d.dmTiles
    if not tiles then tiles = {}; d.dmTiles = tiles end
    local c = tiles[t.id]
    if c then
        if c._dmType == t.type then return c end
        ParkTileContainer(c)
        local parked = d.dmTilesParked
        if not parked then parked = {}; d.dmTilesParked = parked end
        local byType = parked[t.id]
        if not byType then byType = {}; parked[t.id] = byType end
        byType[c._dmType] = c
        tiles[t.id] = nil
        -- Its bar tints stay registered: parked containers are bounded (one per id and type) and come back as they were.
    end
    local byType = d.dmTilesParked and d.dmTilesParked[t.id]
    local back = byType and byType[t.type]
    if back then
        byType[t.type] = nil
        tiles[t.id] = back
        -- A stale-tile sweep may have dropped its healthcolor tints meanwhile; the apply restyles it once.
        if back._dmType == "healthcolor" then back._dmRestyle = true end
        return back
    end
    local pend = d.dmTilePend
    if not pend then pend = {}; d.dmTilePend = pend end
    if pend[t.id] then return nil end
    pend[t.id] = true
    local tileId = t.id
    AKWorker:Queue(function()
        d.dmTilePend[tileId] = nil
        if d.dmTiles[tileId] then return end
        if not ns.DM_Active() then return end
        local button = d.dmHost
        local health = d.rfcHealth
        local unit = d.rfcUnit
        if not (button and health) then return end
        -- Re-resolve from the ACTIVE union: a tile that left it between
        -- queue and run (delete, spec swap, per-spec disable) builds nothing.
        local act = ns.DM_ActiveTiles()
        local t2
        if act then
            for i = 1, #act do
                if act[i].id == tileId then t2 = act[i] break end
            end
        end
        if not t2 then return end
        local s2 = SettingsFor(d)
        if not s2 then return end
        -- A container parked for this type (the tile flipped back while this job waited) is restored, not rebuilt.
        local parkedT = d.dmTilesParked and d.dmTilesParked[tileId]
        local back = parkedT and parkedT[t2.type]
        if back then
            parkedT[t2.type] = nil
            d.dmTiles[tileId] = back
            if back._dmType == "healthcolor" then back._dmRestyle = true end
            if d.rfcDebuffs then ns.DM_ApplyDebuffConfig(d.rfcDebuffs, d, s2, StyleKeyFor(d)) end
            return
        end
        -- EffectFilterFor below reads dm (dispelMode); the active-union
        -- re-resolve above no longer carries it.
        local dm2 = DM() or {}
        local styleKey = EnsureTileStyle(d, s2, t2)
        local container = AK.CreateContainerShell(button, {
            point = { "CENTER", health, "CENTER" },
        })
        -- Level bands: grid and bar tiles render in the aura band (button + LVL_AURA = 13, above borders/text like
        -- legacy aura icons). Healthcolor slots re-tie to the health frame in the applier and glow hosts level
        -- themselves (+15), so this is only a pre-apply default (container defaults are far lower, which would put tile icons under borders/text).
        if t2.type == "healthcolor" then
            container:SetFrameLevel(button:GetFrameLevel() + 6)
        else
            container:SetFrameLevel(button:GetFrameLevel() + (ns.LVL_AURA or 13))
        end
        local tDecl = {}
        container._dmType = t2.type
        container._dmDecl = tDecl
        if t2.type ~= "icons" and t2.type ~= "square" then
            -- One slot PER checked filter category; later checks add slots on the live lane, gate silences unchecked ones.
            local host = button
            local hp = health
            local tileKind = t2.type
            local cs = EffectCatSet(t2)
            if cs then
                for cat in pairs(cs) do
                    local catKey = cat
                    local filter, cand = EffectFilterForTile(dm2, t2, catKey)
                    AK.AddSlotToContainer(container, {
                        key = "fx_" .. catKey,
                        filter = filter,
                        candidateFilters = cand,
                        style = styleKey,
                        extraInit = function(slotButton, d2, style)
                            -- Stamp category (applier filter gate) + refs (weak map, NEVER frame properties) +
                            -- create/arm visuals: the only window subtree calls are legal (earlier applyExtra call with refs nil bailed).
                            if d2 then d2.dmCat = catKey end
                            fxRefs[slotButton] = { host = host, health = hp }
                            slotButton:SetPoint("CENTER", hp, "CENTER")
                            slotButton:SetMouseMotionEnabled(false)
                            FxCreateVisuals(slotButton, d2, tileKind, host, hp, container)
                            if style then FxApply(slotButton, d2, style) end
                        end,
                    })
                    tDecl["fx_" .. catKey] = AK.Filter(unpack(filter))
                end
            end
        end
        AK.FinishContainer(container, unit or "none")
        container._dmUnit = unit
        d.dmTiles[tileId] = container
        if t2.type == "glow" then
            -- The glow is drawn at the frame's size in numbers (FxApplyInner), so a resize re-runs its style; a
            -- parked container restyles when it comes back.
            local rect = health._euiKitRef or button
            rect:HookScript("OnSizeChanged", function()
                if container._dmParked then
                    container._dmRestyle = true
                else
                    AK.RestyleSoon(styleKey)
                end
            end)
        end
        -- Re-drive this button's config so the fresh container gets its groups/counts/anchor (per-button, cheap).
        local c2 = d.rfcDebuffs
        if c2 then
            ns.DM_ApplyDebuffConfig(c2, d, s2, StyleKeyFor(d))
        end
    end, "rf:dm-tile")
    return nil
end

-- Does the base row's cc group show (see the apply pass)?
local function BaseShowsCC(dm, claims, fxCats, matchOn)
    local bv = BaseView(dm)
    local allOn = bv.all ~= false
    local ccHidden = bv.neg ~= nil and bv.neg.cc == true
    local ccPicked = (allOn and not ccHidden) or (not allOn and bv.cc == true and not matchOn)
    return (ccPicked or (fxCats and fxCats.cc)) and not claims.cc
end

-- Compare Profiles: the current spec's or condition's own Debuff Manager changed
-- while the standard one is shown (SpecOverrides_DmMoved). dm: its layer, or nil.
-- Its tooltip eaters are needed at a pull, when none can be made and it was never
-- painted: the footprints the apply pass would leave in d.dmTipGeo, per frame class,
-- for DM_TipModEnsure.
function ns.DM_TipModHold(dm)
    ns._dmTipHeld = nil
    if type(dm) ~= "table" then return end
    dmHeld = CopyTable(dm)
    EnsureFilterV2(dmHeld)
    EnsureFilterLanes(dmHeld)
    local held = { used = TipModeInUse(), tiles = ns.DM_ActiveTiles() }
    for class, s in pairs(held.used and { raid = ns._scaledProfile or false, party = ns._scaledPartyProxy or false,
        extra = ns._scaledExtraProxy or false } or {}) do
        if s then
            local recs, _, claims, _, fxCats, matchOn = BuildRecords(s, dmHeld)
            local cap, size, sizedCC = s.debuffCap or 3, ns.RFC_DebuffSize(s), false
            local base, tiles, byId = { n = 0, cell = size }, {}, {}
            for i = 1, #(held.tiles or {}) do byId[held.tiles[i].id] = held.tiles[i] end
            for i = 1, #recs do
                local r = recs[i]
                local t = r.tile and byId[r.tile.id]
                local g = base
                if r.tile then
                    g = tiles[r.tile.id]
                    if not g then
                        g = { n = 0, cell = EffectiveIconSizeForClass(r.tile.size or 18, class) }
                        tiles[r.tile.id] = g
                    end
                elseif r.key == "cc" then
                    sizedCC = true
                end
                g.n = g.n + (t and t.cap or cap)
                local cell = r.fxSize and EffectiveIconSizeForClass(r.fxSize, class)
                if cell and cell > g.cell then g.cell = cell end
            end
            if BaseShowsCC(dmHeld, claims, fxCats, matchOn) and not sizedCC then base.n = base.n + cap end
            base.cellH = ns.RFC_IconH(s, base.cell)
            -- The Party Frames kit's seats, one block per tile below the base row.
            local _, _, _, seat, _, gap, per, vertical = ns.RFC_DebuffPin(s)
            local _, down = TipFootprint(base.n, base.cell, gap, per, vertical, base.cellH)
            if down > 0 then seat = seat - down - gap end
            for i = 1, #(held.tiles or {}) do
                local t = held.tiles[i]
                local g = tiles[t.id]
                if g then
                    g.cellH = ns.DM_TileIconH(s, t, g.cell)
                    if t.enabled and (t.type == "icons" or t.type == "square") then
                        g.kitY = seat
                        local _, th = TipFootprint(g.n, g.cell, t.spacing or 1, tonumber(t.iconsPerRow) or 0, false, g.cellH)
                        if th > 0 then seat = seat - th - (t.spacing or 1) end
                    end
                end
            end
            local geo = { base = base, tiles = tiles, kit = true }
            geo.dmTipGeo = geo   -- read like a button's data by DM_KitTileY
            held[class] = geo
        end
    end
    dmHeld = nil
    ns._dmTipHeld = held
end
_G._ERF_DMTipHold = ns.DM_TipModHold

-------------------------------------------------------------------------------
-- The apply pass (owns the whole debuff-container config while active)
-------------------------------------------------------------------------------
function ns.DM_ApplyDebuffConfig(container, d, s, styleKey)
    AK = AK or EllesmereUI.AuraKit
    -- Default-ON: no dmDebuff table yet = the defaults (Show All + cc on).
    local dm = DM() or {}
    local declared = d.rfcDebuffGroups
    if not (AK and declared) then return end

    local cap = s.debuffCap or 3
    local size = ns.RFC_DebuffSize(s)
    -- Cropped Icons: the icons' height (size while off; ns.RFC_IconH).
    local sizeH = ns.RFC_IconH(s, size)
    local layout = {
        elementWidth = size, elementHeight = sizeH,
        elementSpacing = s.debuffSpacing or 1, lineSpacing = s.debuffSpacing or 1,
    }
    -- Tooltip-modifier eaters: every footprint sum, stash and ensure below
    -- is gated on the feature being wanted, so the plain apply pays nothing.
    local tipOn = ns.DM_TipModWanted and ns.DM_TipModWanted() or false
    -- The same footprint counts seat the Party Frames kit's grid tiles.
    local geoOn = tipOn or (d.kit and true) or false

    local recs, ccCand, claims, _, fxCats, matchOn = BuildRecords(s, dm)

    -- Dead-corpse swap state rebuilds fresh every apply; a config that lost its
    -- npdead record sheds the swap here (the stale variant parks below).
    d.dmDeadSwap = nil
    local deadRec, ccParkCount

    -- Partition records: base container vs per-tile containers.
    local wantedBase, missingBase = {}, false
    local baseSizedCC = false -- sized cc record replaces the legacy cc group
    local tileRecs = {} -- [tileId] = array of records
    for i = 1, #recs do
        local r = recs[i]
        r.gkey = GroupKey(AK, r)
        -- Its place in the row, set on every layout pass below: a group declared
        -- later in the session (a Size, one more filter) stands where a login
        -- declares it, not behind the others. The base's cc group comes first (1).
        r.order = i + 1
        if r.deadOnly then deadRec = r end
        if r.tile then
            local id = r.tile.id
            local list = tileRecs[id]
            if not list then list = {}; tileRecs[id] = list end
            list[#list + 1] = r
        else
            if r.key == "cc" then baseSizedCC = true end
            wantedBase[r.gkey] = r
            if not declared[r.gkey] then missingBase = true end
        end
    end

    -- Park everything the base does not want (legacy preset groups, stale record variants); setters are dirty marks, runs only on an FP change.
    for k in pairs(declared) do
        if k ~= "cc" and not wantedBase[k] then
            EllesmereUI.AuraKit.SetGroupCap(container, k, 0)
        end
    end

    -- Crowd Control rides the existing cc group (CC glow intact) while enabled and UNCLAIMED; a claiming tile
    -- hosts it as a normal record instead (tile style, glow stays base-only).
    if declared.cc then
        -- A sized base cc record supplants the legacy group: park it or CC debuffs render twice. Under Show All
        -- the cc lead/glow group is on unless Crowd Control rides the hide lane (dm.neg.cc = subtracted); in add
        -- mode it is on exactly when the show lane checks it; fx routing forces it either way. Has Duration never
        -- flips this: cc surfaces are exempt from the duration fold (declaration-fixed candidates). Under Match
        -- All a picked cc lives inside the conjunction record (AND the rest), so the lead group stays parked.
        local ccBase = BaseShowsCC(dm, claims, fxCats, matchOn) and not baseSizedCC
        ccParkCount = ccBase and cap or 0
        EllesmereUI.AuraKit.SetGroupCap(container, "cc", ccParkCount)
        container:SetAuraGroupCandidateFilters("cc", ccCand)
        container:SetAuraGroupLayout("cc", layout)
    end

    -- NO ASSIST GATE: records render on every unit, assistable or not. Candidate
    -- booleans (boss/role/Important/Can Apply) are never identity-gated by the
    -- engine -- only spell-ID candidates are, and those (the internal exclude
    -- set) ride every record alike -- so parking the boolean records on a
    -- non-assistable unit (Friendly Boss slots) would only hide correct
    -- content, and with the ownership fold the Non-Player record would drop
    -- Important debuffs there with nothing left to show them.

    -- Tooltip-eater footprint inputs (Shown on Modifier): the base row's
    -- maximum icon count = cap per DECLARED group, regardless of death
    -- parking (it flips live without a re-apply), plus the cc group's
    -- live count (0 while claimed, hidden or supplanted), and the largest
    -- cell (sized records).
    local tipN, tipCell = ccParkCount or 0, size

    -- Base records.
    local leadLayout
    for gkey, r in pairs(wantedBase) do
        if declared[gkey] then
            local recordSize = r.fxSize and EffectiveIconSize(d, r.fxSize)
            if geoOn then
                tipN = tipN + cap
                if recordSize and recordSize > tipCell then tipCell = recordSize end
            end
            local n = cap
            if r.deadOnly then n = 0 end -- parked until the death edge unparks it
            EllesmereUI.AuraKit.SetGroupCap(container, gkey, n)
            container:SetAuraGroupCandidateFilters(gkey, r.cand)
            if r.fxSize then
                -- Sized record: keep the stable per-category style fresh (size edits restyle existing buttons) + same size in the flow math.
                EnsureBaseSizeStyle(d, s, r.key, r.fxSize)
                container:SetAuraGroupLayout(gkey, {
                    elementWidth = recordSize, elementHeight = ns.RFC_IconH(s, recordSize),
                    elementSpacing = s.debuffSpacing or 1,
                    lineSpacing = s.debuffSpacing or 1,
                    layoutIndex = r.order,
                })
            elseif r.ccLead then
                -- The CC row's record form keeps the row's lead (flow order 0 sorts
                -- before every registered group).
                leadLayout = leadLayout or {
                    elementWidth = size, elementHeight = sizeH,
                    elementSpacing = s.debuffSpacing or 1, lineSpacing = s.debuffSpacing or 1,
                    layoutIndex = 0,
                }
                container:SetAuraGroupLayout(gkey, leadLayout)
            else
                layout.layoutIndex = r.order
                container:SetAuraGroupLayout(gkey, layout)
            end
        end
    end
    if geoOn then
        local geo = d.dmTipGeo
        if not geo then geo = { tiles = {} }; d.dmTipGeo = geo end
        local gb = geo.base
        if not gb then gb = {}; geo.base = gb end
        gb.n, gb.cell, gb.cellH = tipN, tipCell, ns.RFC_IconH(s, tipCell)
        -- Tiles re-stash below as they render (a tile that stopped
        -- rendering must not keep reserving room).
        wipe(geo.tiles)
        -- Party Frames kit: the first grid tile seats under the base row.
        if d.kit and ns.RFC_DebuffPin then
            local _, _, _, by, _, bSpc, bPer, bVert = ns.RFC_DebuffPin(s)
            local _, bh = TipFootprint(tipN, tipCell, bSpc, bPer, bVert, gb.cellH)
            geo.kitY = by - ((bh > 0) and (bh + bSpc) or 0)
        else
            geo.kitY = nil
        end
    end

    -- Base-hosted dead swap: park set = every normal base record (legacy cc group
    -- included) with its restore count; the death edge zeroes them and unparks npdead.
    if deadRec and not deadRec.tile and declared[deadRec.gkey] then
        local park = {}
        for gkey, r in pairs(wantedBase) do
            if declared[gkey] and not r.deadOnly then
                park[gkey] = cap
            end
        end
        if declared.cc then park.cc = ccParkCount end
        d.dmDeadSwap = { show = deadRec.gkey, cap = cap, park = park }
    end

    -- Missing base record variants: declare on the combat-legal live lane, then re-apply (mirrors the containers file's preset-ensure pattern).
    if missingBase and not d.dmEnsure then
        d.dmEnsure = true
        AKWorker:Queue(function()
            d.dmEnsure = nil
            local c2 = d.rfcDebuffs
            local declared2 = d.rfcDebuffGroups
            if not (c2 and declared2 and ns.DM_Active()) then return end
            local s2 = SettingsFor(d)
            local dm2 = DM() or {}
            if not s2 then return end
            local recs2 = BuildRecords(s2, dm2)
            for i = 1, #recs2 do
                local r = recs2[i]
                if not r.tile then
                    local gkey = GroupKey(AK, r)
                    if not declared2[gkey] then
                        -- Stamp category (per-filter EFFECTS match on it) and arm ICON EFFECTS in the creation
                        -- window (style applier ran before this stamp and found none). A Match All or Non-Player
                        -- split record stamps its category LIST (its key names the same list, so a group's list
                        -- never changes).
                        local catKey = r.cats or r.key
                        -- Sized records bind their per-category sized style (buttons take physical size at creation);
                        -- the CC row's record form binds the row's own CC-glow style (the containers
                        -- file builds it beside the base debuff style) and leads the row.
                        local sk = r.fxSize
                            and EnsureBaseSizeStyle(d, s2, r.key, r.fxSize)
                            or (r.ccLead and ("rf:debuffcc:" .. ClassToken(d)))
                            or StyleKeyFor(d)
                        local groupSize = r.fxSize
                            and EffectiveIconSize(d, r.fxSize) or ns.RFC_DebuffSize(s2)
                        local groupSpacing = s2.debuffSpacing or 1
                        AK.AddGroupToContainer(c2, {
                            key = gkey,
                            filter = r.tokens,
                            candidateFilters = r.cand,
                            maxFrameCount = 0,
                            style = sk,
                            layout = {
                                elementWidth = groupSize, elementHeight = ns.RFC_IconH(s2, groupSize),
                                elementSpacing = groupSpacing, lineSpacing = groupSpacing,
                                layoutIndex = (r.ccLead and not r.fxSize) and 0 or nil,
                            },
                            extraInit = function(btn2, d2, style)
                                if d2 then d2.dmCat = catKey end
                                if style and ns.RFC_ApplyDmFx then
                                    ns.RFC_ApplyDmFx(btn2, d2, style)
                                end
                            end,
                        })
                        declared2[gkey] = true
                    end
                end
            end
            ns.DM_ApplyDebuffConfig(c2, d, s2, StyleKeyFor(d))
        end, "rf:dm-ensure")
    end

    -- Tiles. Stash the host ref the deferred tile builds need (the base debuff container is parented to the unit button on every build path).
    d.dmHost = d.dmHost or (container.GetParent and container:GetParent())
    -- The ACTIVE union: tiles from buckets the current spec doesn't render
    -- (spec swaps, per-spec disables) fall out of `present` below and park
    -- their containers exactly like a deleted tile.
    local dmTiles = ns.DM_ActiveTiles()
    local live = d.dmTiles
    if dmTiles then
        for i = 1, #dmTiles do
            local t = dmTiles[i]
            local recsFor = tileRecs[t.id]
            local isEffect = t.type ~= "icons" and t.type ~= "square"
            local active = t.enabled and (isEffect or (recsFor and #recsFor > 0))
            if active then
                local tc = EnsureTileContainer(d, t)
                if tc then
                    -- Back from a park: switched on again before it is configured (re-pointed below).
                    UnparkTileContainer(tc)
                    local tStyleKey = EnsureTileStyle(d, s, t)
                    -- Back from the stale sweep: its overlays left the bar's registry and
                    -- missed any fill swap or fill direction change meanwhile.
                    if tc._dmSwept then
                        tc._dmSwept = nil
                        tc._dmRestyle = true
                    end
                    if tc._dmRestyle then
                        -- Restored healthcolor container: repaint re-registers its overlays on the bar
                        -- and re-anchors them to the current fill direction (FxApplyInner).
                        tc._dmRestyle = nil
                        AK.RestyleSoon(tStyleKey)
                    end
                    local tDecl = tc._dmDecl

                    if isEffect then
                        -- One live-settable slot PER CHECKED category: filter setter takes the NORMALIZED string,
                        -- candidates an explicit empty table (NEVER nil -- NP field lesson); newly-checked categories without a slot add on the combat-legal live lane below.
                        local missingCats = false
                        local cs = EffectCatSet(t)
                        if cs then
                            for cat in pairs(cs) do
                                local skey = "fx_" .. cat
                                local filter, cand = EffectFilterForTile(dm, t, cat)
                                if tDecl[skey] then
                                    local fsig = AK.Filter(unpack(filter))
                                    if tDecl[skey] ~= fsig then
                                        tc:SetAuraSlotFilterString(skey, fsig)
                                        tDecl[skey] = fsig
                                    end
                                    tc:SetAuraSlotCandidateFilters(skey, cand or {})
                                else
                                    missingCats = true
                                end
                            end
                        end
                        if missingCats then
                            local pendKey = "fx" .. tostring(t.id)
                            local pend = d.dmTilePend
                            if not pend then pend = {}; d.dmTilePend = pend end
                            if not pend[pendKey] then
                                pend[pendKey] = true
                                local tileId = t.id
                                AKWorker:Queue(function()
                                    d.dmTilePend[pendKey] = nil
                                    local tc2 = d.dmTiles and d.dmTiles[tileId]
                                    local decl2 = tc2 and tc2._dmDecl
                                    if not (decl2 and ns.DM_Active()) then return end
                                    local s2 = SettingsFor(d)
                                    local dm2 = DM() or {}
                                    if not s2 then return end
                                    -- Active-union re-resolve (delete/spec
                                    -- swap/per-spec disable between queue and
                                    -- run = skip).
                                    local act = ns.DM_ActiveTiles()
                                    local t2
                                    if act then
                                        for ti2 = 1, #act do
                                            if act[ti2].id == tileId then t2 = act[ti2] break end
                                        end
                                    end
                                    local host = d.dmHost
                                    local hp = d.rfcHealth
                                    -- Effect slots only ever go on an effect container of the tile's current type; a flip
                                    -- to a grid tile (its icons container restored meanwhile) was configured by that apply.
                                    if not (t2 and host and hp and tc2._dmType == t2.type) then return end
                                    if t2.type == "icons" or t2.type == "square" then return end
                                    local styleKey2 = EnsureTileStyle(d, s2, t2)
                                    local tileKind = t2.type
                                    local cs2 = EffectCatSet(t2)
                                    for cat in pairs(cs2 or {}) do
                                        local skey = "fx_" .. cat
                                        if not decl2[skey] then
                                            local catKey = cat
                                            local filter, cand = EffectFilterForTile(dm2, t2, catKey)
                                            AK.AddSlotToContainer(tc2, {
                                                key = skey,
                                                filter = filter,
                                                candidateFilters = cand,
                                                style = styleKey2,
                                                extraInit = function(slotButton, d2, style)
                                                    if d2 then d2.dmCat = catKey end
                                                    fxRefs[slotButton] = { host = host, health = hp }
                                                    slotButton:SetPoint("CENTER", hp, "CENTER")
                                                    slotButton:SetMouseMotionEnabled(false)
                                                    FxCreateVisuals(slotButton, d2, tileKind, host, hp, tc2)
                                                    if style then FxApply(slotButton, d2, style) end
                                                end,
                                            })
                                            decl2[skey] = AK.Filter(unpack(filter))
                                        end
                                    end
                                    local c2 = d.rfcDebuffs
                                    if c2 then ns.DM_ApplyDebuffConfig(c2, d, s2, StyleKeyFor(d)) end
                                end, "rf:dm-fx-slots")
                            end
                        end
                    else
                        -- Record groups on the tile container (variant keys, additive declares, park stale variants).
                        local tWanted = {}
                        local tMissing = false
                        for ri = 1, #recsFor do
                            local r = recsFor[ri]
                            tWanted[r.gkey] = r
                            if not tDecl[r.gkey] then tMissing = true end
                        end
                        for k in pairs(tDecl) do
                            if tWanted[k] == nil then
                                EllesmereUI.AuraKit.SetGroupCap(tc, k, 0)
                            end
                        end
                        local tCap = t.cap or cap
                        local tSize = EffectiveIconSize(d, t.size or 18)
                        local tLayout = {
                            elementWidth = tSize, elementHeight = ns.DM_TileIconH(s, t, tSize),
                            elementSpacing = t.spacing or 1, lineSpacing = t.spacing or 1,
                        }
                        -- Tooltip-eater footprint inputs for this tile (see the base site).
                        local tN, tCell = 0, tSize
                        for gkey, r in pairs(tWanted) do
                            if tDecl[gkey] then
                                local recordSize = r.fxSize and EffectiveIconSize(d, r.fxSize)
                                if geoOn then
                                    tN = tN + tCap
                                    if recordSize and recordSize > tCell then tCell = recordSize end
                                end
                                local n = tCap
                                if r.deadOnly then n = 0 end -- parked until the death edge unparks it
                                EllesmereUI.AuraKit.SetGroupCap(tc, gkey, n)
                                tc:SetAuraGroupCandidateFilters(gkey, r.cand)
                                if r.fxSize then
                                    -- Sized record: per-category tile style variant fresh + matching flow math.
                                    EnsureTileStyle(d, s, t, r.fxSize, r.key)
                                    tc:SetAuraGroupLayout(gkey, {
                                        elementWidth = recordSize, elementHeight = ns.DM_TileIconH(s, t, recordSize),
                                        elementSpacing = t.spacing or 1,
                                        lineSpacing = t.spacing or 1,
                                        layoutIndex = r.order,
                                    })
                                else
                                    tLayout.layoutIndex = r.order
                                    tc:SetAuraGroupLayout(gkey, tLayout)
                                end
                            end
                        end
                        if geoOn then
                            local geo = d.dmTipGeo
                            if not geo then geo = { tiles = {} }; d.dmTipGeo = geo end
                            local gt = geo.tiles[t.id]
                            if not gt then gt = {}; geo.tiles[t.id] = gt end
                            gt.n, gt.cell, gt.cellH = tN, tCell, ns.DM_TileIconH(s, t, tCell)
                            -- Party Frames kit: this tile's seat, then the next
                            -- one's below it (one block per tile, flowing right).
                            gt.kitY = geo.kitY
                            if geo.kitY then
                                local _, th = TipFootprint(tN, tCell, t.spacing or 1,
                                    tonumber(t.iconsPerRow) or 0, false, gt.cellH)
                                if th > 0 then geo.kitY = geo.kitY - th - (t.spacing or 1) end
                            end
                        end
                        if tMissing then
                            -- Combat-legal group adds on the existing tile container; keyed ensure per tile.
                            local pendKey = "g" .. tostring(t.id)
                            local pend = d.dmTilePend
                            if not pend then pend = {}; d.dmTilePend = pend end
                            if not pend[pendKey] then
                                pend[pendKey] = true
                                local tileId = t.id
                                AKWorker:Queue(function()
                                    d.dmTilePend[pendKey] = nil
                                    local tc2 = d.dmTiles and d.dmTiles[tileId]
                                    local decl2 = tc2 and tc2._dmDecl
                                    if not (decl2 and ns.DM_Active()) then return end
                                    local s2 = SettingsFor(d)
                                    local dm2 = DM() or {}
                                    if not s2 then return end
                                    local recs2 = BuildRecords(s2, dm2)
                                    for ri = 1, #recs2 do
                                        local r = recs2[ri]
                                        if r.tile and r.tile.id == tileId and r.tile.type == tc2._dmType then
                                            local gkey = GroupKey(AK, r)
                                            if not decl2[gkey] then
                                                local catKey = r.cats or r.key
                                                local groupSize = EffectiveIconSize(d,
                                                    r.fxSize or r.tile.size or 18)
                                                local groupSpacing = r.tile.spacing or 1
                                                AK.AddGroupToContainer(tc2, {
                                                    key = gkey,
                                                    filter = r.tokens,
                                                    candidateFilters = r.cand,
                                                    maxFrameCount = 0,
                                                    -- Sized records bind the per-category sized tile-style variant.
                                                    style = r.fxSize
                                                        and EnsureTileStyle(d, s2, r.tile, r.fxSize, r.key)
                                                        or EnsureTileStyle(d, s2, r.tile),
                                                    layout = {
                                                        elementWidth = groupSize,
                                                        elementHeight = ns.DM_TileIconH(s2, r.tile, groupSize),
                                                        elementSpacing = groupSpacing, lineSpacing = groupSpacing,
                                                    },
                                                    extraInit = function(btn2, d2, style)
                                                        if d2 then d2.dmCat = catKey end
                                                        -- Arm ICON EFFECTS in the creation window (see the base-record site).
                                                        if style and ns.RFC_ApplyDmFx then
                                                            ns.RFC_ApplyDmFx(btn2, d2, style)
                                                        end
                                                    end,
                                                })
                                                decl2[gkey] = true
                                            end
                                        end
                                    end
                                    local c2 = d.rfcDebuffs
                                    if c2 then ns.DM_ApplyDebuffConfig(c2, d, s2, StyleKeyFor(d)) end
                                end, "rf:dm-tile-groups")
                            end
                        end
                        -- Tile-hosted dead swap: park set = the tile's normal records with restore counts.
                        if deadRec and deadRec.tile == t and tDecl[deadRec.gkey] then
                            local park = {}
                            for gkey, r in pairs(tWanted) do
                                if tDecl[gkey] and not r.deadOnly then
                                    park[gkey] = tCap
                                end
                            end
                            d.dmDeadSwap = { show = deadRec.gkey, cap = tCap, park = park, tileId = t.id }
                        end
                        AnchorTileContainer(tc, d.rfcHealth, s, t, d)
                    end

                    -- Shown on every unit (no assist gate, see the base records).
                    tc:Show()
                    -- Same-unit re-sets are a full engine re-registration (the RF roster-reprocess storm lesson), so stamp on our own container frame and re-point on change.
                    if d.rfcUnit and tc._dmUnit ~= d.rfcUnit then
                        tc:SetUnit(d.rfcUnit)
                        tc:UpdateAllAuras()
                        tc._dmUnit = d.rfcUnit
                    end
                end
            elseif live and live[t.id] then
                ParkTileContainer(live[t.id])
            end
        end
    end
    -- Stale containers from deleted tiles (or another profile) park hidden.
    if live then
        local present = {}
        if dmTiles then
            for i = 1, #dmTiles do present[dmTiles[i].id] = true end
        end
        for id, c in pairs(live) do
            if not present[id] then
                ParkTileContainer(c)
                -- A parked container keeps its slot buttons, so a healthcolor tile's
                -- overlays would stay registered on the health bar and every later
                -- layout pass would walk them for the session. Only this container's
                -- own are dropped (they are keyed to it): live tiles stay registered,
                -- so a fill swap or fill direction change still re-anchors them. It
                -- restyles once if it comes back (_dmSwept, the tile loop above).
                if c._dmType == "healthcolor" then
                    if d.rfcHealth then ns.RF_ClearBarTints(d.rfcHealth, c) end
                    c._dmSwept = true
                end
            end
        end
    end

    -- Party Frames kit: the lowest seat the debuffs reach below the frame
    -- (the base row's footprint, then every grid tile), which the Friendly
    -- Boss group clears below horizontal frames. Every party button reads
    -- one settings view, so any button's value is the floor.
    if d.kit and d._isParty then
        local floor = d.dmTipGeo and d.dmTipGeo.kitY
        if floor ~= ns._kitDmFloor then
            ns._kitDmFloor = floor
            if ns.FB_ReAnchor then ns.FB_ReAnchor() end
        end
    end

    -- Sync the dead swap to the unit's actual state: the count loops above wrote
    -- alive-shape counts, so a corpse existing at apply time (config change while
    -- someone is dead) must swap now -- no later event is guaranteed on a corpse.
    d.dmDead = nil
    if d.dmDeadSwap and d.rfcUnit then ns.DM_DeadEdge(d, d.rfcUnit) end

    -- Tooltip-modifier eaters: footprint inputs above are fresh, and tile
    -- containers built on the deferred lanes re-enter through this apply.
    -- Off: nothing runs here (the containers reload's ensure parks on a flip).
    if tipOn and ns.DM_TipModEnsure and d.dmHost then ns.DM_TipModEnsure(d.dmHost, d, s) end
end

-- Death-edge hook (from the UNIT_HEALTH repaint path, unit assignment, and the
-- apply tail). Change-gated on d.dmDead; d.dmDeadSwap is nil for every button
-- unless a config qualifies, so the hot-path cost is one field read. Count flips
-- re-render engine-side; where a cap of 0 also switches the group off (12.1.5+,
-- AuraKit.SetGroupCap) a group switched back on re-parses once.
function ns.DM_DeadEdge(d, unit)
    local swap = d.dmDeadSwap
    if not swap or not unit then return end
    local dead = UnitIsDeadOrGhost(unit) and true or false
    if d.dmDead == dead then return end
    d.dmDead = dead
    -- A tile swap never falls back to the base container: its keys are tile group keys.
    local c
    if swap.tileId then c = d.dmTiles and d.dmTiles[swap.tileId] else c = d.rfcDebuffs end
    if not c then return end
    if dead then
        for k in pairs(swap.park) do EllesmereUI.AuraKit.SetGroupCap(c, k, 0) end
        EllesmereUI.AuraKit.SetGroupCap(c, swap.show, swap.cap)
    else
        for k, n in pairs(swap.park) do EllesmereUI.AuraKit.SetGroupCap(c, k, n) end
        EllesmereUI.AuraKit.SetGroupCap(c, swap.show, 0)
    end
end

-- Legacy-config tail hook: while INACTIVE the legacy ApplyDebuffConfig drives only its own preset groups, so a
-- just-disabled manager's record variants and tile containers would otherwise keep rendering.
function ns.DM_ParkGroups(container, declared, d)
    for k in pairs(declared) do
        if k:sub(1, 3) == "dm_" then
            EllesmereUI.AuraKit.SetGroupCap(container, k, 0)
        end
    end
    if d and d.dmTiles then
        for _, c in pairs(d.dmTiles) do ParkTileContainer(c) end
    end
end

-- Unit re-assignment hook (from RFC_OnUnitAssigned's unit-change branch): tile containers must re-point like every
-- per-button container; the engine does not re-parse on unit change alone.
function ns.DM_OnUnitAssigned(d, unit)
    -- New unit, unknown dead state: force the dead swap to re-evaluate.
    if d.dmDeadSwap then
        d.dmDead = nil
        ns.DM_DeadEdge(d, unit)
    end
    local tiles = d.dmTiles
    if not tiles then return end
    for _, c in pairs(tiles) do
        -- The container's own binding, not the stamp beside it: the stamp is a
        -- shadow, and a re-point that reaches the container by any other route
        -- would leave it lying about what the tile is actually parsing. A parked
        -- one stays on no unit until the apply that shows it re-points it.
        if not c._dmParked and c:GetUnit() ~= unit then
            c:SetUnit(unit)
            c:UpdateAllAuras()
            c._dmUnit = unit
        end
    end
end

-------------------------------------------------------------------------------
-- Tile list editing API (consumed by the options page)
-------------------------------------------------------------------------------
-- Read-heals shared by every bucket: expand the old single-cat + width/
-- height square shape, effect single-cat, fx single-config and healthcolor
-- alpha once. Legacy shapes only ever existed in the all-specs array, but
-- healing everywhere is idempotent and keeps one path.
local function HealTiles(arr)
    for i = 1, #arr do
        local t = arr[i]
        if t.type == "square" and not t.claim then
            t.claim = {}
            if t.cat then t.claim[t.cat] = true; t.cat = nil end
            local sz = t.width or t.height
            if sz and sz > 0 then t.size = sz end
            t.width, t.height = nil, nil
            t.growDirection = t.growDirection or "CENTER"
            t.spacing = t.spacing or 1
            t.cap = t.cap or 3
        end
        -- Effect tiles moved from a single t.cat to the filter set; expand once.
        if (t.type == "glow" or t.type == "healthcolor" or t.type == "bar")
            and not t.claim then
            t.claim = {}
            if t.cat then t.claim[t.cat] = true; t.cat = nil end
        end
        -- Effects single-config -> block list (one-time).
        FxHeal(t)
        -- Health color: stored swatch alpha -> the Opacity setting (one-time).
        if t.type == "healthcolor" and t.opacity == nil and t.color and t.color.a then
            t.opacity = math.floor((t.color.a * 100) + 0.5)
        end
    end
end

-- The ALL-SPECS bucket: the legacy dm.tiles array, IN PLACE (zero
-- migration; profiles opened by older builds keep rendering it).
function ns.DM_Tiles()
    local dm = DM()
    if not dm then return nil end
    if not dm.tiles then dm.tiles = {} end
    HealTiles(dm.tiles)
    return dm.tiles
end

-------------------------------------------------------------------------------
-- Editing-spec buckets. dm.tiles IS "allspecs"; every other bucket lives
-- under dm.specTiles[key] = { tiles, inhDis, baseOff }, key = "nonhealer"/"tanks"/
-- "dps"/"healers" (group buckets) or "spec<ID>" (a concrete spec -- healer
-- specs included; the Debuff Manager has no healer-key legacy). Tile ids
-- stay globally unique across buckets (one shared dm.nextTileId), so
-- per-spec disables key on the bare tile id. Absent specTiles = feature
-- unused = the active union degenerates to the legacy array.
-------------------------------------------------------------------------------
local function SpecBucket(dm, key, create)
    local st = dm.specTiles
    if not st then
        if not create then return nil end
        st = {}; dm.specTiles = st
    end
    local b = st[key]
    if not b then
        if not create then return nil end
        b = { tiles = {}, inhDis = {} }
        st[key] = b
    end
    if not b.tiles then b.tiles = {} end
    if not b.inhDis then b.inhDis = {} end
    return b
end

-- WoW Forever: a class acts as the first of its retail specs (class order)
-- whose "spec<ID>" bucket holds data (tiles, per-spec disables or Base
-- Icons off), else its first spec. Class rows edit that same bucket.
function ns.DM_BucketHasData(id, st)
    local b = st and st["spec" .. id]
    if b == nil then return false end
    if (b.tiles and #b.tiles > 0) or b.baseOff == true then return true end
    local dis = b.inhDis
    if not (dis and next(dis) ~= nil) then return false end
    if not EllesmereUI.IS_FOREVER then return true end
    -- WoW Forever renders All Specs and the class's own bucket only, so only
    -- a disable of an All Specs tile counts. Scans dm.tiles in place and
    -- never creates it.
    local dm = DM()
    local base = dm and dm.tiles
    for i = 1, (base and #base or 0) do
        if dis[base[i].id] then return true end
    end
    return false
end
-- While a spec override's Debuff Manager fork is live (outside a
-- conditional's editing session), the player's class acts as the spec that
-- fork serves instead (published by Spec Overrides, seeded from the saved
-- pointer at the first read).
function ns.DM_ForeverSpecID(token)
    if not EllesmereUI._SO_DmForkSeeded then EllesmereUI._SO_SeedForkSpec(true) end
    local fk = EllesmereUI.SpecOverrides_DmForkSpecID
    if fk and not EllesmereUI._dmSessionGid
       and (token == nil or token == EllesmereUI.SpecClassOf(fk)) then
        return fk
    end
    local dm = DM()
    return EllesmereUI.ForeverClassSpec(token, ns.DM_BucketHasData, dm and dm.specTiles)
end
function ns.DM_ForeverKey(token)
    local sid = ns.DM_ForeverSpecID(token)
    return sid and ("spec" .. sid) or nil
end

-- Bucket tile array for an EDITED view ("allspecs"/nil = the legacy array).
function ns.DM_BucketTiles(key, create)
    if not key or key == "allspecs" then return ns.DM_Tiles() end
    local dm = DM()
    if not dm then return nil end
    local b = SpecBucket(dm, key, create)
    if not b then return nil end
    HealTiles(b.tiles)
    return b.tiles
end

-- Per-spec disable of a GROUP bucket's tile, stored on the viewing spec's
-- concrete "spec<ID>" bucket (ids are global, so the bare id suffices).
function ns.DM_InhDisabled(concreteKey, id)
    local dm = DM()
    local b = dm and SpecBucket(dm, concreteKey, false)
    return (b and b.inhDis[id]) and true or false
end

function ns.DM_SetInhDisabled(concreteKey, id, disabled)
    local dm = DM()
    if not (dm and concreteKey and id) then return end
    local b = SpecBucket(dm, concreteKey, true)
    b.inhDis[id] = disabled and true or nil
end

-- Per-spec disable of the Base Icons grid (the All Specs base, inherited by
-- every concrete spec like an All Specs tile): b.baseOff on the viewing
-- spec's bucket, beside the tile disables.
function ns.DM_BaseDisabled(concreteKey)
    local dm = DM()
    local b = dm and SpecBucket(dm, concreteKey, false)
    return (b and b.baseOff) and true or false
end

function ns.DM_SetBaseDisabled(concreteKey, disabled)
    local dm = DM()
    if not (dm and concreteKey) then return end
    local b = SpecBucket(dm, concreteKey, true)
    b.baseOff = disabled and true or nil
end

-- Runtime read for the player's CURRENT spec (record synthesis + FP). No
-- specTiles = buckets never used = zero cost.
function ns.DM_CurrentSpecBaseOff()
    local dm = DM()
    local st = dm and dm.specTiles
    if not st then return false end
    local idx = not EllesmereUI.IS_FOREVER and C_SpecializationInfo.GetSpecialization()
    local sid = idx and C_SpecializationInfo.GetSpecializationInfo(idx) or nil
    if EllesmereUI.IS_FOREVER then sid = ns.DM_ForeverSpecID() end
    local b = sid and st["spec" .. sid] or nil
    return (b and b.baseOff) and true or false
end

-- The union a spec renders (sid = its spec ID, nil = no spec yet), in bucket
-- order (allspecs, nonhealer, role group, own spec); group tiles the spec has
-- per-spec disabled drop out here. Returns a FRESH array per call -- the
-- apply pass iterates one while nested BuildRecords/EffectiveState calls
-- build another, so a reused scratch would be wiped under the iterator.
-- Config-pass frequency only (never per-frame), so the allocation is fine.
-- The tile TABLES inside are the stable store tables. Role/tracked
-- resolution rides the Buff Manager helpers (same ns, resolved at call
-- time).
local function UnionFor(dm, sid)
    -- Read dm.tiles WITHOUT materializing it (DM_Tiles creates the array;
    -- this runs on the runtime config path and must not write an empty
    -- table into every tile-less profile's SavedVariables).
    local base = dm.tiles
    if base then HealTiles(base) end
    local out = {}
    local st = dm.specTiles
    local con = st and sid and st["spec" .. sid] or nil
    local dis = con and con.inhDis or nil
    if base then
        for i = 1, #base do
            local t = base[i]
            if not (dis and dis[t.id]) then out[#out + 1] = t end
        end
    end
    if st and sid then
        local function AddBucket(key, filtered)
            local b = st[key]
            local tl = b and b.tiles
            if not tl then return end
            HealTiles(tl)
            for i = 1, #tl do
                local t = tl[i]
                if not (filtered and dis and dis[t.id]) then out[#out + 1] = t end
            end
        end
        -- WoW Forever: a class renders All Specs and its own bucket only
        -- (group buckets are not offered there).
        if not EllesmereUI.IS_FOREVER and not (ns.BM_SpecKeyForSpecID and ns.BM_SpecKeyForSpecID(sid)) then
            AddBucket("nonhealer", true)
        end
        local roleKey = ns.BM_RoleBucketForSpecID and ns.BM_RoleBucketForSpecID(sid)
        if roleKey then AddBucket(roleKey, true) end
        AddBucket("spec" .. sid, false)
    end
    return out
end

-- The ACTIVE union: every tile the CURRENT spec renders (UnionFor).
function ns.DM_ActiveTiles()
    local dm = DM()
    if not dm then return nil end
    local idx = not EllesmereUI.IS_FOREVER and C_SpecializationInfo.GetSpecialization()
    local sid = idx and C_SpecializationInfo.GetSpecializationInfo(idx) or nil
    if EllesmereUI.IS_FOREVER then sid = ns.DM_ForeverSpecID() end
    return UnionFor(dm, sid)
end

-- The union an options-page VIEW renders, in the same order: a concrete
-- "spec<ID>" view is that spec's, All Specs is the current spec's, and a
-- group view is All Specs, then All Non Healers/Aug under a tank or damage
-- group, then its own tiles. Never materializes a bucket.
function ns.DM_ViewTiles(view)
    local dm = DM()
    if not dm then return nil end
    if not view or view == "allspecs" then return ns.DM_ActiveTiles() end
    local m = type(view) == "string" and view:match("^spec(%d+)$")
    if m then return UnionFor(dm, tonumber(m)) end
    local out = {}
    local function Add(list)
        if not list then return end
        HealTiles(list)
        for i = 1, #list do out[#out + 1] = list[i] end
    end
    Add(dm.tiles)
    local st = dm.specTiles
    if st then
        if view == "tanks" or view == "dps" then Add(st.nonhealer and st.nonhealer.tiles) end
        Add(st[view] and st[view].tiles)
    end
    return out
end

-- Owner hints for the options page over a view's union (ns.DM_ViewTiles):
-- claims[cat] = the indicator that shows cat, claimsAll = the indicator
-- hosting the indicator catch-all, pos[tile] = its place in that order.
function ns.DM_ClaimOwners(view)
    local tiles = ns.DM_ViewTiles(view)
    local claims, claimsAll = ClaimMap(tiles)
    local pos = {}
    if tiles then
        for i = 1, #tiles do pos[tiles[i]] = i end
    end
    return claims, claimsAll, pos
end

function ns.DM_AddTile(tileType, bucketKey)
    local p = ns.db and ns.db.profile
    if not p then return nil end
    local dm = p.dmDebuff
    if not dm then dm = {}; p.dmDebuff = dm end
    if not dm.tiles then dm.tiles = {} end
    local id = (dm.nextTileId or 1)
    -- Counter heal: ids must stay GLOBALLY unique across every bucket
    -- (per-spec disables key on the bare id), so a reset/hand-edited
    -- counter re-bases above every existing tile before allocating.
    do
        local maxId = 0
        for i = 1, #dm.tiles do
            local tid = tonumber(dm.tiles[i].id) or 0
            if tid > maxId then maxId = tid end
        end
        if dm.specTiles then
            for _, b in pairs(dm.specTiles) do
                local tl = b.tiles
                if tl then
                    for i = 1, #tl do
                        local tid = tonumber(tl[i].id) or 0
                        if tid > maxId then maxId = tid end
                    end
                end
            end
        end
        if id <= maxId then id = maxId + 1 end
    end
    dm.nextTileId = id + 1
    local t = { id = id, enabled = true, type = tileType or "icons" }
    if t.type == "icons" or t.type == "square" then
        -- Grid tiles (Icon / Square): identical shape; squares add a color.
        t.claim = {}
        t.position = "top"
        t.growDirection = "CENTER"
        t.size = 18
        t.spacing = 1
        t.cap = 3
        if t.type == "square" then
            t.color = { r = 1, g = 0.35, b = 0.35, a = 1 }
        end
    else
        -- Effect tiles: filters come from the checkbox dropdown or the Add New popup's picks; none checked = nothing.
        t.claim = {}
        if t.type == "bar" then
            t.position = "bottom"; t.width = 60; t.height = 5
            t.orientation = "HORIZONTAL"
            t.color = { r = 0.25, g = 0.8, b = 0.45 }
            t.barColorOpacity = 100
            t.barBgColor = { r = 0, g = 0, b = 0 }
            t.barBgOpacity = 50
            t.frameLevel = "behindBorders"
        elseif t.type == "healthcolor" then
            t.color = { r = 1, g = 0.25, b = 0.25 }
            t.opacity = 45
        else -- glow
            t.glowType = 1
            t.color = { r = 1, g = 0.78, b = 0.38, a = 1 }
        end
    end
    -- The edited bucket owns the new tile; ids come from the ONE shared
    -- counter above regardless of bucket.
    local target = dm.tiles
    if bucketKey and bucketKey ~= "allspecs" then
        target = SpecBucket(dm, bucketKey, true).tiles
    end
    target[#target + 1] = t
    return t
end

-- Deep-copies a tile into another bucket (the right-click "Add To" menu):
-- full settings clone under a fresh GLOBAL id; the source is untouched.
-- DM_AddTile owns bucket creation + the healed id allocation; its default
-- fields are then replaced wholesale by the clone (id kept).
function ns.DM_CopyTile(src, bucketKey)
    if not src then return nil end
    local t = ns.DM_AddTile(src.type, bucketKey)
    if not t then return nil end
    local keep = t.id
    for k in pairs(t) do t[k] = nil end
    for k, v in pairs(CopyTable(src)) do t[k] = v end
    t.id = keep
    return t
end

function ns.DM_DeleteTile(id)
    local dm = DM()
    if not dm then return end
    if dm.tiles then
        for i = #dm.tiles, 1, -1 do
            if dm.tiles[i].id == id then table.remove(dm.tiles, i) end
        end
    end
    local st = dm.specTiles
    if st then
        for _, b in pairs(st) do
            local tl = b.tiles
            if tl then
                for i = #tl, 1, -1 do
                    if tl[i].id == id then table.remove(tl, i) end
                end
            end
            -- Sweep the per-spec disable keys everywhere: ids are global and
            -- never reused, so a deleted tile's key can only leak.
            if b.inhDis then b.inhDis[id] = nil end
        end
    end
end




-------------------------------------------------------------------------------
-- Override-layer bridge (SpecOverrides DM layers): a fork is a wholesale deep copy of the profile's dmDebuff table.
-- Both hooks run EnsureMigrated first, so the one-shot preset mapping always precedes any fork traffic.
-------------------------------------------------------------------------------

-- Snapshot of the live Debuff Manager config for layer harvests.
function _G._ERF_DMHarvestFork()
    local p = ns.db and ns.db.profile
    if not p then return nil end
    EnsureMigrated()
    local dm = p.dmDebuff
    if type(dm) ~= "table" then return nil end
    return CopyTable(dm)
end

-- Applies a SpecOverrides DM layer into the live profile (wipe + refill in place: open manager pages capture
-- subtable refs) and re-drives the container runtime (DM_CfgFP flips on content change).
function _G._ERF_DMApplyLayer(dm, noPageRefresh)
    if type(dm) ~= "table" then return false end
    local p = ns.db and ns.db.profile
    if not p then return false end
    EnsureMigrated()
    local live = p.dmDebuff
    if type(live) ~= "table" then live = {}; p.dmDebuff = live end
    wipe(live)
    for k, v in pairs(CopyTable(dm)) do live[k] = v end
    if ns.RFC_ReloadAll then ns.RFC_ReloadAll() end
    if not noPageRefresh and ns._dmRoot and EllesmereUI and EllesmereUI.RefreshPage then
        EllesmereUI:RefreshPage(true)
    end
    return true
end
