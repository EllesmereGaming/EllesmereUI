if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_PlayerAuraBars_ManagerPages.lua
--  Single "Player Aura Bars" tab: sidebar lists the two fixed default bars
--  (Buffs, Debuffs -- always present, not deletable) plus any custom bars,
--  with "Add Buff Bar" / "Add Debuff Bar" actions. Selecting any entry shows
--  its settings in the detail pane, split into ASSIGNED (content selection,
--  model-specific) / CORE / DISPLAY sections (RaidFrames layout pattern) --
--  default and custom bars share the same field-building helpers since both
--  are just cfg tables with the same shape (see
--  EUI_PlayerAuraBars_Config.lua's DefaultBuffsCfg/DefaultDebuffsCfg and
--  the custom-bar CRUD in EUI_PlayerAuraBars_Filters.lua).
--
-- redesign: default Buffs bar unified onto the same BM2/filters
--  model custom buff bars already used (Filters dropdown + Extra Spells
--  dropdown, ns.PAB_Filters registry) -- classFilters no longer applies to
--  ANY buff-side bar. Debuff bars (default + custom) keep the class-token
--  model, now with a "Show All Debuffs" toggle that bypasses classFilters
--  without discarding it (mirrors RaidFrames' DebuffManager). The Filter
--  Editor modal (ns.PABMP_ShowFilterEditor) is implemented below -- see its
--  doc comment for what was deliberately NOT ported from RaidFrames' BM2
--  (curated preset spell database, own-only tracking).
-------------------------------------------------------------------------------

local ns = EllesmereUI._ModuleNS["EllesmereUIUnitFrames"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page

-- Page reuse: the manager root and the Filter Editor are kept for the session
-- (Pool.Kept below) and every frame this file builds under them goes through
-- the options frame pool (EllesmereUI_FramePool.lua), which hands the next
-- render the previous render's frames reset to new; on any other parent it
-- is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame
-- The pool's other calls this file makes, read once here as CreateFrame is:
-- the page path never calls the pool through its public slot, which
-- another addon could replace.
local PoolKept = EllesmereUI._Pool.Kept
local PoolOwned = EllesmereUI._Pool.Owned
-- The root's render, for the refresh callbacks it registers (_BeginRootRender).
local PAB_RENDER_KEY = "EllesmereUIUnitFrames::Player Aura Bars::root"

local floor, max = math.floor, math.max

local function L(s) return EllesmereUI.L(s) or s end

local TILE_H = 58

-- Forward-declared: defined below (verbatim port of RaidFrames' editor scroll helper),
-- used by WrapCompensatedBody -- which is itself defined ABOVE that point in the file
-- -- to give the detail pane's body a real scrollbar (fix: the body previously had no
-- scroll mechanism at all, just silent SetClipsChildren cropping; content taller than
-- the visible area was simply unreachable, a pre-existing gap that only became visible
-- once the new preview box pushed settings fields below the fold).
local AttachEditorScroll

-- Selection state: {kind="buff"|"debuff", id=barId|"default"} or nil.
local pabSel = { kind = "buff", id = "default" }
-- Editing-spec bucket: "allspecs" (the legacy bar arrays), a group bucket
-- key, or a concrete "spec<ID>". Session-sticky like pabSel.
local pabSpecSel = "allspecs"
-- Inherited-bar selection ({kind, group, id}); wins over pabSel while set.
local pabInhSel = nil

-- Exported selection setter for What's New deep links (same pattern as
-- EllesmereUI._setUnitFrameUnit / _setMiniUnit): the sidebar selection is a
-- session-sticky file local defaulting to the Buffs bar, so a nav targeting a
-- debuff-side section must pre-select the right pane or the section scan
-- silently misses.
--
-- `bucket` = the bar's owning editing-spec bucket, passed by unlock mode's
-- "Element Options". The view is session-sticky too and BuildPage validates the
-- selection against the current view's bucket only, so a bar from another bucket
-- would be dropped back to the default tile. Same move as the inherited pane's
-- "Edit in <group>" link.
EllesmereUI._setPABSelection = function(kind, id, bucket)
    pabSel = { kind = kind, id = id or "default" }
    pabInhSel = nil
    if bucket then
        pabSpecSel = bucket
    elseif pabSel.id == "default" and pabSpecSel ~= "allspecs"
        and not (type(pabSpecSel) == "string" and pabSpecSel:match("^spec%d")) then
        -- The two built-in bars are All Specs content: they are listed in the All
        -- Specs view and in concrete spec views, but never in a group bucket, so a
        -- stale group view would drop this selection. Concrete spec views list
        -- them, so those stay untouched.
        pabSpecSel = "allspecs"
    end
end

local SPEC_GROUP_INFO = EllesmereUI.SPEC_GROUP_BUCKET_INFO
-- Filter Editor's own selected-filter state (independent of pabSel, since
-- the editor is a modal that can be opened from any buff-side detail pane).
local pabFilterSel
-- Preserves the spell-list scroll position across Rebuild() calls (add/ remove/rename
-- all rebuild the whole editor) -- same reasoning as BM2's fdScrollPos.
local pabFilterScrollPos = 0

-- Standard WoW anchor points -- verified against AK's own usage:
-- style.durationPoint/stackPoint feed SetPoint(point, button, point, ...)
-- directly (EllesmereUI_AuraKit.lua's ApplyStyleToRegions), NOT the old
-- module's lowercase "top"/"bottom" convention.
local AURA_POINT_VALUES = {
    TOP = "Top", BOTTOM = "Bottom", LEFT = "Left", RIGHT = "Right",
    TOPLEFT = "Top Left", TOPRIGHT = "Top Right",
    BOTTOMLEFT = "Bottom Left", BOTTOMRIGHT = "Bottom Right", CENTER = "Center",
}
local AURA_POINT_ORDER = {
    "TOP", "BOTTOM", "LEFT", "RIGHT",
    "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "CENTER",
}
-- "Default" = the house icon-text rule: forced crisp outline unless the
-- user unchecks Unit Frames in Global Settings' "Outline Icon Text".
local FONT_OUTLINE_VALUES = {
    default = "Default", none = "Drop Shadow",
    outline = "Outline", thick = "Thick Outline",
}
local FONT_OUTLINE_ORDER = { "default", "none", "outline", "thick" }
local GROW_DIR_VALUES = { LEFT = "Left", RIGHT = "Right", CENTER_HORIZONTAL = "Centered Horizontal", CENTER_VERTICAL = "Centered Vertical", UP = "Up", DOWN = "Down" }
local GROW_DIR_ORDER = { "LEFT", "RIGHT", "CENTER_HORIZONTAL", "CENTER_VERTICAL", "UP", "DOWN" }
local ICON_WRAP_VALUES = { LEFT = "Left", RIGHT = "Right", UP = "Up", DOWN = "Down" }
local ICON_WRAP_ORDER = { "LEFT", "RIGHT", "UP", "DOWN" }

-- Cropped uses a rectangular icon without the masked shapes' overhang.
local SHAPE_VALUES = {
    none = "None", cropped = "Cropped", square = "Square", circle = "Circle",
    csquare = "Curved Square", diamond = "Diamond", hexagon = "Hexagon",
    portrait = "Portrait", shield = "Shield",
}
local SHAPE_ORDER = { "none", "cropped", "---", "square", "circle", "csquare", "diamond", "hexagon", "portrait", "shield" }
-- A masked shape, ringed by its own border; None and Cropped keep the square
-- border and its pixel size.
local function IsMaskShape(shape)
    return shape ~= nil and shape ~= "none" and shape ~= "cropped"
end

-- Levels map 1:1 to Action Bars' ns.BORDER_THICKNESS regular values (thin=1, normal=2,
-- heavy=3, strong=4), so cfg.borderSize stays the same plain 0-4 number used elsewhere
-- (regular border thickness, per-filter Icon Effects override).
local BORDER_SIZE_LEVELS = { "none", "thin", "normal", "heavy", "strong" }
local BORDER_SIZE_VALUES = { none = "None", thin = "Thin", normal = "Normal", heavy = "Heavy", strong = "Strong" }
local BORDER_SIZE_NUM = { none = 0, thin = 1, normal = 2, heavy = 3, strong = 4 }
local BORDER_SIZE_KEY = { [0] = "none", [1] = "thin", [2] = "normal", [3] = "heavy", [4] = "strong" }
-- Levels with no distinct shape-border rendering (PabShapeBorderSize collapses them
-- all to "off"); Strong is the only one worth keeping enabled once a shape is active.
local BORDER_SIZE_SHAPE_DISABLED = { thin = true, normal = true, heavy = true }
local BORDER_SIZE_DEFAULT_SHAPE = "strong"

-------------------------------------------------------------------------------
--  Picks: what a Border Style, Icon Shape or Border Color pick writes on one
--  bar's cfg. The DISPLAY rows and the Appearance look controls
--  (EUI_Appearance_Adapters_Frames.lua) both call these, so a pick made on
--  either writes the same keys. Nothing here repaints.
-------------------------------------------------------------------------------
ns.PAB_IsMaskShape = IsMaskShape

-- The style, its offsets and shifts cleared, the style's color at alpha 1,
-- its Show Behind, its default size, and a set exact size cleared (false,
-- never nil, once it was set).
function ns.PAB_PickBorderStyle(cfg, v)
    cfg.borderTexture = v
    cfg.borderTextureOffset = nil
    cfg.borderTextureOffsetY = nil
    cfg.borderTextureShiftX = nil
    cfg.borderTextureShiftY = nil
    local color, behind = EllesmereUI.GetBorderStyleSelectDefaults(v)
    cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA = color.r, color.g, color.b, 1
    cfg.borderBehind = behind
    local defaultSize = EllesmereUI.GetBorderDefaultSize("unitframes", v)
    if defaultSize then cfg.borderSize = defaultSize end
    if cfg.borderSizePx then cfg.borderSizePx = false end
end

-- The shape; entering a mask shape on a Border Size level it cannot draw
-- (Thin, Normal, Heavy) snaps to Strong, as Action Bars' own shape pick
-- resets the border thickness. Returns true when the pick crossed between no
-- shape and a mask shape (the Border Size control changes kind).
function ns.PAB_PickIconShape(cfg, v)
    local wasShaped = IsMaskShape(cfg.iconShape)
    cfg.iconShape = v
    local curKey = BORDER_SIZE_KEY[cfg.borderSize or 1] or "thin"
    if IsMaskShape(v) and BORDER_SIZE_SHAPE_DISABLED[curKey] then
        cfg.borderSize = BORDER_SIZE_NUM[BORDER_SIZE_DEFAULT_SHAPE]
    end
    return wasShaped ~= IsMaskShape(v)
end

-- The Border Color picks of the Appearance look controls, as the Border Size
-- slot's Gradient | Border Color swatches pick them (another swatch's click
-- turns a drawn gradient off). v = { mode = "custom", r, g, b, a } |
-- { mode = "gradient", r, g, b, a (Start), dir, er, eg, eb (End) }.
function ns.PAB_PickBorderColor(cfg, v)
    if v.mode == "gradient" then
        cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA = v.r, v.g, v.b, v.a or 1
        cfg.borderGradientEnabled = true
        cfg.borderGradientDir = (v.dir == "VERTICAL") and "VERTICAL" or "HORIZONTAL"
        cfg.borderGradientColor = { r = v.er, g = v.eg, b = v.eb }
        return
    end
    if cfg.borderGradientEnabled and (cfg.borderTexture or "solid") == "solid"
       and not IsMaskShape(cfg.iconShape) and (cfg.borderSize or 1) > 0 then
        cfg.borderGradientEnabled = false
    end
    cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA = v.r, v.g, v.b, v.a or 1
end

-- Every PAB bar (default Buffs/Debuffs plus any custom ones) the sync-icon "Apply to: All |
-- Multiple" rows reach: the custom bars are those of All Specs and of the role or spec being
-- edited, never another view's. entry.cfg is the live table, not a copy.
local function PabAllBarEntries()
    local s = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if not s then return {} end
    local list = {}
    list[#list + 1] = { key = "buffs", label = "Buffs", isBuff = true, cfg = ns.PAB_DefaultBuffsCfg(s) }
    list[#list + 1] = { key = "debuffs", label = "Debuffs", isBuff = false, cfg = ns.PAB_DefaultDebuffsCfg(s) }
    local function AddCustom(bucketKey)
        for _, bar in ipairs(ns.PAB_BucketBars(true, bucketKey) or {}) do
            list[#list + 1] = { key = "custombuff_" .. bar.id, label = bar.name or "Buff Bar", isBuff = true, cfg = bar }
        end
        for _, bar in ipairs(ns.PAB_BucketBars(false, bucketKey) or {}) do
            list[#list + 1] = { key = "customdebuff_" .. bar.id, label = bar.name or "Debuff Bar", isBuff = false, cfg = bar }
        end
    end
    AddCustom("allspecs")
    if pabSpecSel ~= "allspecs" then AddCustom(pabSpecSel) end
    return list
end

-- Which PabAllBarEntries() row a given (cfg, isBuff) pair is.
local function PabBarKeyOf(cfg, isBuff)
    local s = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if s then
        if cfg == ns.PAB_DefaultBuffsCfg(s) then return "buffs" end
        if cfg == ns.PAB_DefaultDebuffsCfg(s) then return "debuffs" end
    end
    if cfg.id then return (isBuff and "custombuff_" or "customdebuff_") .. cfg.id end
    return ""
end

-- Restyles one bar live after the caller has written fields onto entry.cfg.
local function PabApplyBarEntry(entry)
    if entry.key == "buffs" or entry.key == "debuffs" then
        if ns.PAB_Restyle then ns.PAB_Restyle() end
        if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(entry.isBuff) end
    elseif entry.isBuff then
        if ns.PAB_ReloadCustomBuffBar then ns.PAB_ReloadCustomBuffBar(entry.cfg.id) end
    else
        if ns.PAB_ReloadCustomDebuffBar then ns.PAB_ReloadCustomDebuffBar(entry.cfg.id) end
    end
end

-- Native AuraContainerSortMethod/AuraContainerSortDirection enum names
-- (in-game dump: AuraContainerSortMethod = {Default=0,
-- BigDefensive=1, UnitFrameDebuff=2, ImportantOnly=3, Expiration=4,
-- ExpirationOnly=5, Name=6, NameOnly=7, AuraInstanceIDOnly=8},
-- AuraContainerSortDirection = {Normal=0, Reverse=1}). Curated down
-- to the 4 values whose names are unambiguous for an aura bar.
-- "Expiration"/"Name" are saved under these keys but resolve to the native
-- ExpirationOnly/NameOnly at apply time (ResolveSortMethod in the PAB module): the
-- plain variants rank player-cast/canApplyAura ahead of the named criterion.
-- BigDefensive/UnitFrameDebuff/AuraInstanceIDOnly are other-UI-specific variants
-- and are left out of this dropdown.
--
-- "Important" (native key ImportantOnly) sorts by `C_Spell.IsSpellImportant` (verified
-- against Blizzard's PTR source, AuraUtil.lua's ImportantOnlyAuraCompare) -- a native
-- per-spell flag, not dispel-type- based and not debuff-specific, so it's equally
-- meaningful for buffs. (Originally hidden from the buff-side dropdown under a wrong
-- assumption that it meant "dispellable debuffs first"; corrected, now shared.)
local SORT_METHOD_VALUES = {
    Default = "Default", ImportantOnly = "Important",
    Expiration = "Expiration", Name = "Name",
}
local SORT_METHOD_ORDER = { "Default", "Expiration", "Name", "ImportantOnly" }
local SORT_DIR_VALUES = { Normal = "Normal", Reverse = "Reverse" }
local SORT_DIR_ORDER = { "Normal", "Reverse" }

local DISPEL_COLOR_ROWS = {
    { key = "dispelColorMagic",   label = "Magic",   fallback = { 0.349, 0.475, 1.0 } },
    { key = "dispelColorCurse",   label = "Curse",   fallback = { 0.636, 0.0, 0.64 } },
    { key = "dispelColorDisease", label = "Disease", fallback = { 0.671, 0.384, 0.098 } },
    { key = "dispelColorPoison",  label = "Poison",  fallback = { 0.0, 0.706, 0.286 } },
    { key = "dispelColorBleed",   label = "Bleed",   fallback = { 0.75, 0.15, 0.15 } },
}

-- ns.PAB_AllPresetSpells() intentionally contains resolved `alts` as their own entries
-- (rank/talent-variant spellIDs of the same buff family, see that function's own doc
-- comment) -- correct for PAB_ResolveSpells (any of them tracks the buff), but every UI
-- list drawing from that universe (Extra Spells' Presets group, Filter Editor's Search
-- Spells) showed them as same-named duplicate rows, which read as a bug rather than a
-- feature. Deduped here, display-only, by resolved spell name -- first (lowest) spellID
-- per name wins, matching table.sort's ascending id order. A spell whose name can't be
-- resolved yet (not cached client-side) falls back to its own id as the dedup key so it
-- never collapses into an unrelated entry.
local function DedupedPresetSpellUniverse()
    local universe = (ns.PAB_AllPresetSpells and ns.PAB_AllPresetSpells()) or {}
    local seenNames, out = {}, {}
    for i = 1, #universe do
        local id = universe[i]
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        local dedupKey = name or ("id:" .. id)
        if not seenNames[dedupKey] then
            seenNames[dedupKey] = true
            out[#out + 1] = id
        end
    end
    return out
end

-- Same display-only dedup pass, applied to the "Filters" assignment dropdown (ASSIGNED
-- BUFFS' Filters -- distinct from the Filter Editor's own sidebar list, which manages
-- the real filter objects individually and must NOT be deduped or renaming/deleting the
-- "hidden" duplicate becomes impossible). ns.PAB_Filters() can end up with same-named
-- entries (e.g. two user-created filters both left at the "New Filter" default, or
-- duplicate presets from an earlier import-migration bug) -- first (lowest id, i.e.
-- oldest) entry per name wins. Ordering is Buff Manager PARITY (newer request,
-- supersedes the old always-alphabetical rule): preset filters first in the curated
-- catalogue order (Defensives leads), then user filters in creation (list) order --
-- applied to both the Filters assignment dropdown (via DedupedFilterItems below) and
-- the Filter Editor's own sidebar (ns.PABMP_ShowFilterEditor). Always returns a FRESH
-- copy -- ns.PAB_Filters() hands back the live persisted list
-- (EUI_PlayerAuraBars_Filters.lua's ns.PAB_Filters, `store.list` directly),
-- so sorting in place would silently reorder SavedVariables every time the editor is
-- opened. Rank is matched by NAME, not the preset flag, so filters copied from the
-- Buff Manager order identically on both sides.
local function SortFiltersCanonical(list)
    local rank = {}
    local BP = EllesmereUI.BUFF_PRESETS
    if BP and BP.filters then
        for i = 1, #BP.filters do rank[BP.filters[i].name] = i end
    end
    local out, pos = {}, {}
    for i = 1, #list do
        out[i] = list[i]
        pos[list[i]] = i
    end
    table.sort(out, function(a, b)
        return (rank[a.name] or (1000 + pos[a])) < (rank[b.name] or (1000 + pos[b]))
    end)
    return out
end

local function DedupedFilterItems()
    local filters = (ns.PAB_Filters and ns.PAB_Filters()) or {}
    local seenNames, out = {}, {}
    for i = 1, #filters do
        local f = filters[i]
        if not seenNames[f.name] then
            seenNames[f.name] = true
            out[#out + 1] = f
        end
    end
    return SortFiltersCanonical(out)
end
-- Every filter in that order, same-named ones too: the Unit Frames player Buff
-- Filter (SharedCastAuras_Options.lua), where each needs its own row.
function ns.PABMP_SortedFilters()
    return SortFiltersCanonical((ns.PAB_Filters and ns.PAB_Filters()) or {})
end

-- Compare Profiles: a buff list's filter lanes paired by filter NAME (each
-- profile numbers its filters itself). head: the list's items (or a function);
-- its filter rows (dual) give way to one row per name. Get(id, neg) and
-- Set(id, v, neg) are the dropdown's own; Get reads the profile Compare shows.
-- A filter only the other profile uses here is an element of its own; its
-- import creates the filter in A, then sets its lane. A filter of A's names also
-- compares its spells ("s:" key); that import replaces A's spells with B's.
-- black: the list's Buff Blacklist: { store(), key, idle(), changed() }.
function ns.PABMP_CompareFilters(rgn, label, head, Get, Set, black)
    local function FilterOf(name)
        local list = (ns.PAB_Filters and ns.PAB_Filters()) or {}
        for i = 1, #list do
            if list[i].name == name then return list[i] end
        end
    end
    local function IdOf(name)
        local f = FilterOf(name)
        return f and f.id
    end
    local function NameOf(k) return type(k) == "string" and k:match("^n:(.*)$") or nil end
    local function SpellsOf(k) return type(k) == "string" and k:match("^s:(.*)$") or nil end
    local function Lane(id)
        if Get(id, true) then return "hide" end
        if Get(id) then return "show" end
    end
    local Copy = EllesmereUI.Lite.DeepCopy
    -- Made when Compare reads the boxes, which it does before the elements.
    local boxed, names = {}, {}
    local function Items()
        if type(head) == "function" then head = head() end
        local items = {}
        for _, it in ipairs(type(head) == "table" and head or {}) do
            if not it.dual then items[#items + 1] = it end
        end
        for _, f in ipairs(DedupedFilterItems()) do
            boxed[f.name] = true
            names[#names + 1] = f.name
            items[#items + 1] = { key = "n:" .. f.name, label = f.name, dual = true }
        end
        return items
    end
    EllesmereUI.CompareCheckItems(rgn, label, Items, function(k, neg)
        local name = NameOf(k)
        if not name then return Get(k, neg) end
        local id = IdOf(name)
        return id ~= nil and Get(id, neg) or false
    end, nil, function(k, v, neg)
        local name = NameOf(k)
        if not name then return Set(k, v, neg) end
        local id = IdOf(name)
        if id ~= nil then Set(id, v, neg) end
    end)
    if not EllesmereUI.CompareItems then return end
    EllesmereUI.CompareItems(rgn, label, function()
        local out, seen = {}, {}
        for _, f in ipairs((ns.PAB_Filters and ns.PAB_Filters()) or {}) do
            local lane = not (boxed[f.name] or seen[f.name]) and Lane(f.id)
            if lane then
                seen[f.name] = true
                -- without its number: A holds the filter under its own
                local data = {}
                for k, v in pairs(f) do if k ~= "id" then data[k] = v end end
                out[#out + 1] = { key = "n:" .. f.name, text = f.name, value = lane,
                    chip = EllesmereUI.L(lane == "hide" and "Hide" or "Show"), copy = { lane = lane, filter = data } }
            end
        end
        for _, name in ipairs(names) do
            local f = FilterOf(name)
            if f then
                -- ticked ones count; the import takes the unticked along
                local ticked, n = {}, 0
                for id, on in pairs(f.spells or {}) do if on then ticked[id], n = true, n + 1 end end
                out[#out + 1] = { key = "s:" .. name, text = EllesmereUI.Lf("Filter '%1$s': spells", name),
                    value = ticked, copy = Copy(f.spells or {}),
                    chip = n == 1 and EllesmereUI.L("1 spell") or EllesmereUI.Lf("%1$d spells", n),
                    idle = Lane(f.id) == nil, pairOnly = true, diffTip = EllesmereUI.CompareSpellDiff }
            end
        end
        if black then
            out[#out + 1] = EllesmereUI.CompareSpellList({ key = "blacklist", text = EllesmereUI.L("Buff Blacklist"),
                idle = black.idle() }, black.store()[black.key])
        end
        return out
    end, function(key, data)
        if key == "blacklist" and black and type(data) == "table" then
            black.store()[black.key] = next(data.ids) and data.ids or nil
            black.changed()
            return
        end
        local sname = SpellsOf(key)
        if sname then
            local f = FilterOf(sname)
            if f and type(data) == "table" then f.spells = Copy(data) end
            return
        end
        local name = NameOf(key)
        if not name then return end
        local id = IdOf(name)
        if type(data) ~= "table" then
            -- an undo without the import's step: the lanes go off
            if id ~= nil then Set(id, false, true); Set(id, false) end
            return
        end
        if id == nil and ns.PAB_AddFilter and type(data.filter) == "table" then
            local f = ns.PAB_AddFilter(name)
            if not f then return end
            for k, v in pairs(data.filter) do
                if k ~= "id" and k ~= "name" then f[k] = Copy(v) end
            end
            id = f.id
        end
        if id == nil then return end
        if data.lane == "hide" then Set(id, false); Set(id, true, true)
        else Set(id, false, true); Set(id, true) end
    end, nil, true)
end

-- Custom buff bar sidebar tile subtitle -- was a flat "N spells" (the
-- RESOLVED spell count, filters expanded), which didn't tell the user
-- WHICH selection mode a bar was actually in. Now reflects the bar's
-- actual ASSIGNED BUFFS config instead of the resolved count:
--   Show All Buffs on:  "Show All Buffs" (+ " + N spells" if Extra Spells
--     also has entries -- Extra Spells stays active/visible regardless of
--     Show All Buffs, see BuildAssignedBuffsFields' exRow, so it's still
--     meaningful to surface here).
--   Show All Buffs off: first 3 selected filters' names, comma-joined, in
--     ns.PAB_Filters() list order (map iteration via bar.filters alone is
--     unordered -- would make the tile flicker between refreshes). If 3+
--     filters are selected the 3rd shown name is truncated to its first 3
--     characters + "..." as an overflow hint. Falls back to the Extra
--     Spells count when no filters are selected at all (e.g. a bar with
--     only Extra Spells and Show All Buffs off) -- the ASSIGNED count, not
--     the resolved one, which expands curated spell families.
local function TruncateFilterName(name)
    return EllesmereUI.Utf8Prefix(name or "", 3) .. "..."
end

-- Defined in EUI_PlayerAuraBars_Config.lua next to the cfg it
-- reads, so this page and the unlock-mode mover label cannot drift apart. The
-- module returns the raw English key; only the options page translates it.
local function DefaultBuffBarName(cfg)
    return L(ns.PAB_DefaultBuffsName and ns.PAB_DefaultBuffsName(cfg) or "Buffs")
end

local function BuildBuffBarSubtitle(bar)
    local extraCount = bar.spells and #bar.spells or 0
    local nHidden = 0
    -- Presets only the other client offers are not listed here, so they do not count.
    if bar.negFilters then
        for fid in pairs(bar.negFilters) do
            if not ns.PAB_HiddenPresetFilter(fid) then nHidden = nHidden + 1 end
        end
    end

    if bar.showAllBuffs ~= false or bar.hasDuration == true then
        local txt = (bar.showAllBuffs ~= false) and L("All Buffs") or L("Has Duration")
        if extraCount > 0 then txt = txt .. " + " .. extraCount .. " " .. L("spells") end
        if nHidden > 0 then txt = txt .. ", " .. nHidden .. " " .. L("hidden") end
        return txt
    end

    local names, totalSelected = {}, 0
    if bar.filters then
        local allFilters = ns.PAB_Filters and ns.PAB_Filters()
        if allFilters then
            for i = 1, #allFilters do
                local f = allFilters[i]
                if bar.filters[f.id] then
                    totalSelected = totalSelected + 1
                    -- L() before the truncate below: preset filters carry raw
                    -- English names (see PAB's BM2_FILTER_SEED), and truncating
                    -- first would leave the tail untranslatable.
                    if #names < 3 then names[#names + 1] = L(f.name) end
                end
            end
        end
    end

    if #names == 0 then
        return tostring(extraCount) .. " " .. L("spells")
    end

    if totalSelected >= 3 then
        names[#names] = TruncateFilterName(names[#names])
    end

    local label = table.concat(names, ", ")
    if extraCount > 0 then
        label = label .. " + " .. extraCount .. " " .. L("spells")
    end
    if nHidden > 0 then
        label = label .. ", " .. nHidden .. " " .. L("hidden")
    end
    return label
end

-- Custom debuff bar sidebar tile subtitle -- same "reflect the actual
-- ASSIGNED DEBUFFS config" fix as BuildBuffBarSubtitle above, just for the
-- debuff shape (bar.showAllDebuffs + bar.classFilters, no filters/extra
-- spells concept on the debuff side -- custom debuff bars are pure
-- class-token selection, see ns.PAB_AddCustomDebuffBar).
local function BuildDebuffBarSubtitle(bar)
    local nc = 0
    if bar.classFilters then for _ in pairs(bar.classFilters) do nc = nc + 1 end end
    local nHidden = 0
    if bar.negClassFilters then for _ in pairs(bar.negClassFilters) do nHidden = nHidden + 1 end end
    if bar.showAllDebuffs ~= false then
        if nHidden > 0 then
            return L("All Debuffs") .. ", " .. nHidden .. " " .. L("hidden")
        end
        return L("All Debuffs")
    end
    local txt = tostring(nc) .. " " .. (nc == 1 and L("class") or L("classes"))
    if nHidden > 0 then
        txt = txt .. ", " .. nHidden .. " " .. L("hidden")
    end
    return txt
end

-------------------------------------------------------------------------------
--  Shared field builders -- used by BOTH the default bars and custom bars.
--  cfg is whatever table the caller wants read/written: DefaultBuffsCfg(s),
--  DefaultDebuffsCfg(s), or a custom bar object itself (custom bar objects
--  carry the same field names directly on themselves, see the CRUD comment
--  in EUI_PlayerAuraBars_Filters.lua). apply() is called after
--  every field edit; callers decide what that means for them (Restyle()+
--  ApplyLiveConfig() for default bars, PAB_ReloadCustomBuffBar/DebuffBar
--  for custom bars).
-------------------------------------------------------------------------------

-- Empty-selection warning for the buff/debuff Filters dropdowns: the shared
-- builder EllesmereUI.AttachEmptyFilterWarn (EllesmereUI_Widgets.lua), also
-- used by the RF Debuff Manager's base Filters dropdown. hasContentFn here
-- is the engine's own content predicate (broad mode / Show lane / Extra
-- Spells / enchants / fx-forced classes), so a bar that still renders
-- anything never warns.

-- "Assigned Buffs": Filters checkbox dropdown (references the shared PAB Filters
-- registry, EUI_PlayerAuraBars_Filters.lua) + Extra Spells checkbox
-- dropdown (direct SpellIDs, cfg.spells). Mirrors ns.BMP_BuildAssignedFilters
-- (EUI_RaidFrames_ManagerPages.lua) 1:1 in widget structure. Deliberately NOT a full
-- port: PAB has no curated preset-spell universe (see PAB_Filters' doc comment), so
-- the Extra Spells dropdown only ever lists the bar's own already-added spells under
-- "Selected" plus the "Custom Spell ID" action -- no "Presets" group, there is
-- nothing to browse. Used by BOTH the default Buffs bar and every custom buff bar
-- (unified onto one model).
-- Compare Profiles: the bar a detail pane shows, looked up again in the profile
-- that shows (EllesmereUI.CompareRebind). resolve is set while a pane builds;
-- each field builder below points its own cfg parameter at the result.
local CmpBar = {}
function CmpBar.Rebind(set)
    local resolve = CmpBar.resolve
    if not resolve then return end
    EllesmereUI.CompareRebind(function() local c = resolve(); if c then set(c) end end)
end

local function BuildAssignedBuffsFields(frame, fontPath, sy, cfg, apply, isDefault)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local _, hh = 0, 0
    local hdr

    hdr, hh = W:SectionHeader(frame, "ASSIGNED BUFFS", sy); sy = sy - hh
    -- The Move in Unlock Mode button on the bar's first section: the key reads
    -- the sidebar selection at the click, so it highlights the selected bar.
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = function()
        if pabSel.id == "default" then return "PAB_Buffs" end
        return "PAB_CustomBuff_" .. pabSel.id
    end })

    -- "Filters": single unified checkbox dropdown -- pinned pseudo-filter
    -- rows above a divider, then the real (user-editable) PAB_Filters
    -- entries:
    --
    --   Edit Filters      (pinned top action)
    --   [ ] All Buffs     (cfg.showAllBuffs, nil == on)
    --   [ ] Has Duration  (cfg.hasDuration -- a broad-content mode of
    --                      its own, MUTUALLY EXCLUSIVE with All Buffs:
    --                      the catch-all narrowed to duration-carrying
    --                      buffs via candidateFilters.maxDuration)
    --   (weapon enchants have no row of their own: the default Buffs
    --    bar's enchant cells ride All Buffs / Has Duration --
    --    ns.PAB_EnchantsOn)
    --   ------------------ (isHeader divider)
    --   [ ] <real filters, alphabetical>
    --
    -- Real-filter rows are TWO-LANE (same model as every filter dropdown in the
    -- suite): the left checkbox SHOWS a filter (cfg.filters, add mode only -- while a
    -- broad mode is on everything already shows, so the lane is dimmed), the right red
    -- box HIDES it (cfg.negFilters -- catch-all excludeSpellIDs under a broad mode,
    -- dropped from the spells-group union in add mode; see BuffBarChain /
    -- PAB_ResolveSpells). Lanes are mutually exclusive per filter and PERSIST across
    -- mode flips. The pinned pseudo-filters are never locked and are not
    -- ns.PAB_Filters() entries, so they never appear in the Filter Editor sidebar.
    -- (An Own Only pseudo-filter was tried and removed: the PLAYER token did not
    -- filter reliably on live engine groups, and the filter registry covers the need
    -- better.)
    --
    -- Extra Spells (direct SpellIDs) shares this same row and stays
    -- additive in both modes -- see the RIGHT-region block below.
    local ffRow
    ffRow, hh = W:DualRow(frame, sy,
        {
            type = "dropdown", text = "Filters",
            values = { __placeholder = "..." }, order = { "__placeholder" },
            getValue = function() return "__placeholder" end, setValue = function() end
        },
        {
            type = "dropdown", text = "Extra Spells",
            values = { __placeholder = "..." }, order = { "__placeholder" },
            getValue = function() return "__placeholder" end, setValue = function() end
        }
    ); sy = sy - hh

    local PAB_ALL_BUFFS_KEY, PAB_HAS_DURATION_KEY = "__allBuffs", "__hasDuration"

    -- Empty selections are LEGAL (user directive 2026-08-15, reversing the
    -- phase-2 no-empty rule on PAB): any content source can be unchecked,
    -- including the last one. AttachEmptyFilterWarn owns the loud feedback
    -- (red dropdown border + persistent bubble + close-pulse) while the bar
    -- displays nothing.
    local function BuffBarHasContent()
        if not ns.PAB_BuffBarHasContent then return true end
        if not ns.PAB_BuffBarHasContent(cfg, isDefault) then return false end
        -- WoW Forever: visibleOnly counts only the Show-lane filters this client
        -- lists, so a bar whose sole content is a hidden retail preset warns.
        local visibleOnly = EllesmereUI.IS_FOREVER and cfg.filters
            and cfg.showAllBuffs == false and cfg.hasDuration ~= true
            and not (cfg.spells and #cfg.spells > 0)
        if not visibleOnly then return true end
        for fid in pairs(cfg.filters) do
            if not ns.PAB_HiddenPresetFilter(fid) then return true end
        end
        return false
    end

    -- LEFT: Filters checkbox dropdown, "Edit Filters" pinned top action.
    do
        local rgn = ffRow._leftRegion
        if rgn._control then rgn._control:Hide() end
        local function AllBuffsOn() return cfg.showAllBuffs ~= false end
        local function BroadOn() return cfg.showAllBuffs ~= false or cfg.hasDuration == true end
        -- Hovering a dimmed Show box names the broad mode to uncheck (the two
        -- are mutually exclusive).
        local function LockedTip()
            if cfg.hasDuration == true then
                return EllesmereUI.L("Uncheck Has Duration to only show specific filters")
            end
            return EllesmereUI.L("Uncheck All Buffs to only show specific filters")
        end
        -- The editor closed. Filters added in it go into this bar's Show lane,
        -- and a broad mode (All Buffs / Has Duration) goes off so they show:
        -- one undo step, like a pick in this dropdown. Adds, deletes and
        -- renames all change this list, so it is read again (cbRefresh(true))
        -- and the summary names what the bar shows now.
        local cbRefresh
        local function FiltersEditorClosed(ids)
            if #ids > 0 then
                EllesmereUI._UndoDo(rgn, nil, nil, function() return cfg end, function() apply() end, function()
                    cfg.filters = cfg.filters or {}
                    for i = 1, #ids do
                        cfg.filters[ids[i]] = true
                        if cfg.negFilters then cfg.negFilters[ids[i]] = nil end
                    end
                    if cfg.negFilters and not next(cfg.negFilters) then cfg.negFilters = nil end
                    cfg.showAllBuffs = false
                    cfg.hasDuration = nil
                end)
                apply()
            end
            if cbRefresh then cbRefresh(true) end
            -- Compare Profiles names the filters as the page is built
            EllesmereUI:RefreshPage(EllesmereUI.ProfileCompareActive() or nil)
        end
        local function FilterItems()
            local filters = DedupedFilterItems()
            local items = {
                { isTopAction = true, label = "Edit Filters", onClick = function()
                    ns.PABMP_ShowFilterEditor(FiltersEditorClosed)
                end },
                -- Blacklist editing only matters while broad content is on
                -- (All Buffs / Has Duration); with neither, the bar shows
                -- only explicit picks and unchecking covers the need.
                { isTopAction = true, label = "Edit Blacklist", undo = false,
                  lockedFn = function()
                      return cfg.showAllBuffs == false and cfg.hasDuration ~= true
                  end,
                  lockedTooltip = function() return EllesmereUI.DisabledTooltip("All Buffs or Has Duration", "enabled") end,
                  onClick = function(ddBtn)
                      EllesmereUI.ShowSpellBlacklistPopup({
                          title = "Buff Blacklist",
                          undoFrame = ddBtn,
                          get = function() return cfg.blacklist end,
                          add = function(id)
                              cfg.blacklist = cfg.blacklist or {}
                              cfg.blacklist[id] = true
                          end,
                          remove = function(id)
                              if cfg.blacklist then
                                  cfg.blacklist[id] = nil
                                  if not next(cfg.blacklist) then cfg.blacklist = nil end
                              end
                          end,
                          onChanged = function() apply() end,
                      })
                  end },
                { key = PAB_ALL_BUFFS_KEY, label = "All Buffs",
                  tooltip = "Remove filters with the Hide lane below." },
                { key = PAB_HAS_DURATION_KEY, label = "Has Duration",
                  tooltip = "Hides permanent buffs. Remove filters with the Hide lane below." },
            }
            items[#items + 1] = { isHeader = true, label = "Show", rightLabel = "Hide" }
            for i = 1, #filters do
                items[#items + 1] = { key = filters[i].id, label = filters[i].name,
                    dual = true, showLockedFn = BroadOn, showLockedTooltip = LockedTip }
            end
            return items
        end
        local function FilterGet(k, neg)
            if k == PAB_ALL_BUFFS_KEY then return AllBuffsOn() end
            if k == PAB_HAS_DURATION_KEY then return cfg.hasDuration == true end
            if neg then
                local nf = cfg.negFilters
                return nf and nf[k] == true
            end
            local f = cfg.filters
            return f and f[k] == true
        end
        local function FilterSet(k, v, neg)
            if k == PAB_ALL_BUFFS_KEY then
                cfg.showAllBuffs = v
                -- Mutually exclusive with Has Duration -- both are broad-content
                -- modes. The show/hide lanes PERSIST across mode flips (the hide
                -- lane subtracts in both modes; the show lane simply goes dormant
                -- while broad content is on). Extra Spells stay untouched.
                cfg.hasDuration = nil
                apply()
                -- Non-force, same as every other row: the open menu
                -- refreshes its own checks/locks in place, so a mode
                -- flip must not tear the page down under it.
                EllesmereUI:RefreshPage()
                return
            end
            if k == PAB_HAS_DURATION_KEY then
                cfg.hasDuration = v or nil
                -- Mutually exclusive with All Buffs (a broad-content mode of its
                -- own); lanes persist, same as All Buffs.
                if v then cfg.showAllBuffs = false end
                apply()
                EllesmereUI:RefreshPage()
                return
            end
            -- Two-lane real-filter write: checking one lane clears the other;
            -- emptied lane tables drop to nil (saved-variable hygiene).
            if neg then
                cfg.negFilters = cfg.negFilters or {}
                cfg.negFilters[k] = v or nil
                if not next(cfg.negFilters) then cfg.negFilters = nil end
                if v and cfg.filters then cfg.filters[k] = nil end
            else
                cfg.filters = cfg.filters or {}
                cfg.filters[k] = v or nil
                if v and cfg.negFilters then
                    cfg.negFilters[k] = nil
                    if not next(cfg.negFilters) then cfg.negFilters = nil end
                end
            end
            if cfg.filters and not next(cfg.filters) then cfg.filters = nil end
            apply()
            -- Non-force: runs only the registered lightweight refresh callbacks
            -- (e.g. the sidebar tile's subtitleFn) in-place, unlike
            -- RefreshPage(true) which would tear down and rebuild the whole page --
            -- and close this open dropdown mid multi-select.
            EllesmereUI:RefreshPage()
        end
        -- Compare Profiles: the filters paired by name (ids are per profile)
        ns.PABMP_CompareFilters(rgn, "Filters", FilterItems, FilterGet, FilterSet, { key = "blacklist",
            store = function() return cfg end, idle = function() return not BroadOn() end, changed = function() apply() end })
        local warnClosed
        local cbDD
        cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            FilterItems, FilterGet, FilterSet,
            nil, 12, nil, nil, function()
                if warnClosed then warnClosed() end
            end, { undoDeep = function() return cfg end, undoAfter = function() apply() end })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD; rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbRefresh)
        warnClosed = EllesmereUI.AttachEmptyFilterWarn(rgn, cbDD,
            L("You are displaying NO buffs at all."), BuffBarHasContent)
    end

    -- RIGHT: Extra Spells checkbox dropdown (direct cfg.spells only, see
    -- doc comment above for why there is no "Presets" group here). Shares
    -- ffRow with Filters (redesign) instead of its own row.
    do
        local rgn = ffRow._rightRegion
        if rgn._control then rgn._control:Hide() end
        local function HasDirect(id)
            local sp = cfg.spells
            if not sp then return false end
            for i = 1, #sp do if sp[i] == id then return true end end
            return false
        end
        local function ShowCustomIdPopup()
            EllesmereUI:ShowInputPopup({
                title = L("Add Spell ID"),
                message = L("Enter the spell ID to track."),
                confirmText = L("Add"), cancelText = L("Cancel"),
                onConfirm = function(text)
                    local id = tonumber(text or "")
                    if id and id > 0 and not HasDirect(id) then
                        cfg.spells = cfg.spells or {}
                        cfg.spells[#cfg.spells + 1] = id
                        apply()
                        EllesmereUI:RefreshPage(true)
                    end
                end,
            })
        end
        local function SpellEntry(id)
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
            return { key = id, label = (name or ("Spell " .. tostring(id))),
                icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) }
        end
        local function ByLabel(a, b) return a.label < b.label end
        local function ExtraItems()
            -- Spells already provided by ASSIGNED FILTERS' enabled spells
            -- are excluded from Presets (adding them as extras would be
            -- redundant) -- same exclusion BM2 applies.
            local covered = {}
            if cfg.filters then
                for fid in pairs(cfg.filters) do
                    local f = ns.PAB_GetFilter and ns.PAB_GetFilter(fid)
                    if f then
                        for id, on in pairs(f.spells) do
                            if on and not ns.PAB_OtherClientSpell(f, id) then covered[id] = true end
                        end
                    end
                end
            end
            local universe = DedupedPresetSpellUniverse()
            local selected, rest = {}, {}
            local seen = {}
            local sp = cfg.spells or {}
            for i = 1, #sp do
                seen[sp[i]] = true
                selected[#selected + 1] = SpellEntry(sp[i])
            end
            for i = 1, #universe do
                local id = universe[i]
                if not seen[id] and not covered[id] then rest[#rest + 1] = SpellEntry(id) end
            end
            table.sort(selected, ByLabel)
            table.sort(rest, ByLabel)
            local items = {
                { isTopAction = true, label = "Custom Spell ID", onClick = ShowCustomIdPopup },
            }
            if #selected > 0 then
                items[#items + 1] = { isHeader = true, label = "Selected" }
                for i = 1, #selected do items[#items + 1] = selected[i] end
            end
            items[#items + 1] = { isHeader = true, label = "Presets" }
            for i = 1, #rest do items[#items + 1] = rest[i] end
            return items
        end
        -- Compare Profiles: a spell of the shown profile's list with no box
        -- here (a custom ID only the other profile has) counts on its own.
        -- The list is long: made when Compare reads the boxes.
        local boxed = {}
        EllesmereUI.CompareCheckItems(rgn, "Extra Spells", function()
            local list = ExtraItems()
            for _, it in ipairs(list) do
                if it.key ~= nil and not it.isHeader and not it.isTopAction then boxed[it.key] = true end
            end
            return list
        end, HasDirect)
        if EllesmereUI.CompareItems then
            EllesmereUI.CompareItems(rgn, "Extra Spells", function()
                local out = {}
                for _, id in ipairs(cfg.spells or {}) do
                    if not boxed[id] then out[#out + 1] = { key = id, text = SpellEntry(id).label, value = true } end
                end
                return out
            end, true)   -- an import ticks the id in the dropdown below
        end
        local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            ExtraItems,
            HasDirect,
            function(k, v)
                cfg.spells = cfg.spells or {}
                if v then
                    if not HasDirect(k) then cfg.spells[#cfg.spells + 1] = k end
                else
                    -- Unchecking drops the whole curated family, not just this id:
                    -- PAB_ResolveSpells expands a family from any member, so a
                    -- differently-named sibling left in the list would keep the buff
                    -- tracked behind an unchecked box. Same family = same table.
                    local fam = ns.PAB_SPELL_FAMILY and ns.PAB_SPELL_FAMILY[k]
                    for i = #cfg.spells, 1, -1 do
                        local id = cfg.spells[i]
                        if id == k or (fam and ns.PAB_SPELL_FAMILY[id] == fam) then
                            table.remove(cfg.spells, i)
                        end
                    end
                end
                apply()
                -- Same reasoning as the Filters dropdown above: lightweight
                -- refresh only, so this checkbox dropdown stays open. The
                -- Filters dropdown's empty warning re-evaluates through the
                -- widget-refresh pass, so emptying a bar from THIS dropdown
                -- lights it up too.
                EllesmereUI:RefreshPage()
            end,
            nil, 10, true, nil, nil, { undo = true })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD; rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbRefresh)
    end

    return sy
end

-- "Assigned Debuffs": unified Filters dropdown (same model as Raid Frames' Debuff
-- Manager base grid): pinned "All Debuffs" row above a Show/Hide caption row, then
-- TWO-LANE class rows -- ONE control, live in both modes. The left checkbox SHOWS a
-- class (cfg.classFilters, add mode; dimmed while All Debuffs is on), the right red
-- box HIDES it (cfg.negClassFilters -- hidden chain links / inverted candidates in
-- both modes, see DebuffSubtractFn/BuildChain). Lanes are mutually exclusive per
-- class and persist across mode flips. Used by BOTH the default Debuffs bar and
-- every custom debuff bar.
local function BuildAssignedDebuffsFields(frame, fontPath, sy, cfg, apply)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local _, hh = 0, 0
    local hdr

    hdr, hh = W:SectionHeader(frame, "ASSIGNED DEBUFFS", sy); sy = sy - hh
    -- The Move in Unlock Mode button on the bar's first section: the key reads
    -- the sidebar selection at the click, so it highlights the selected bar.
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = function()
        if pabSel.id == "default" then return "PAB_Debuffs" end
        return "PAB_CustomDebuff_" .. pabSel.id
    end })

    local safRow
    safRow, hh = W:DualRow(frame, sy,
        {
            type = "dropdown", text = "Filters",
            values = { __placeholder = "..." }, order = { "__placeholder" },
            getValue = function() return "__placeholder" end, setValue = function() end
        },
        EllesmereUI.MaxDurationDropdown(
            function() return cfg.maxDurSec end,
            function(v) cfg.maxDurSec = v end,
            apply)
    ); sy = sy - hh
    do
        local rgn = safRow._leftRegion
        if rgn._control then rgn._control:Hide() end
        local PAB_ALL_DEBUFFS_KEY = "__allDebuffs"
        local PAB_DEBUFF_HAS_DUR_KEY = "__debuffHasDuration"
        local PAB_HIDE_EXH_KEY = "__hideExhaustion"
        local PAB_MATCH_ANY_KEY = "__matchAny"
        local PAB_MATCH_ALL_KEY = "__matchAll"
        local function AllOn() return cfg.showAllDebuffs ~= false end
        local function MatchAll() return cfg.debuffMatch == "all" end
        -- Hovering a dimmed Show box explains the dim (the lane is inert
        -- while All Debuffs already shows everything). Has Duration is an
        -- AND-modifier, not a mode: it never locks the lane.
        local lockedTip = L("All Debuffs is selected, so every debuff already shows. Use the red Hide box to exclude these instead.")
        local function FilterItems()
            local items = {
                { key = PAB_ALL_DEBUFFS_KEY, label = "All Debuffs",
                  tooltip = "Remove filters with the Hide lane below." },
                { key = PAB_DEBUFF_HAS_DUR_KEY, label = "Has Duration",
                  tooltip = "Hides permanent debuffs. Combines with the filters below." },
                -- Hide Exhaustion (cfg.hideExhaustion, off by default): the
                -- Bloodlust lockouts leave the bar (DebuffCandidateExtras). Kept out
                -- of the summary, like the Raid Frames row.
                { key = PAB_HIDE_EXH_KEY, label = "Hide Exhaustion",
                  tooltip = "Hides Bloodlust lockouts such as Sated.",
                  excludeFromSummaryFn = function() return true end },
                -- Modifiers, not filters: how the Show picks combine (engine side:
                -- DebuffChainFor). A radio pair over cfg.debuffMatch (nil = Match
                -- Any, the union), kept out of the summary; locked while All
                -- Debuffs leaves nothing to combine. Never in ns.PAB_ClassItems:
                -- the player frame's dropdown shares that list.
                { isHeader = true, label = EllesmereUI.L("Match Mode") },
                { key = PAB_MATCH_ANY_KEY, label = EllesmereUI.L("Match Any Filter"), isModifier = true,
                  lockedFn = AllOn,
                  lockedTooltip = EllesmereUI.L("Uncheck All Debuffs to choose how the Show filters combine."),
                  tooltip = EllesmereUI.L("Matches any checked Show filter.") },
                { key = PAB_MATCH_ALL_KEY, label = EllesmereUI.L("Match All Filters"), isModifier = true,
                  lockedFn = AllOn,
                  lockedTooltip = EllesmereUI.L("Uncheck All Debuffs to choose how the Show filters combine."),
                  tooltip = EllesmereUI.L("Matches every checked Show filter; opposite filters show nothing.") },
                { isHeader = true, label = "Show", rightLabel = "Hide" },
            }
            local classItems = ns.PAB_ClassItems and ns.PAB_ClassItems(false) or {}
            for i = 1, #classItems do
                local ci = classItems[i]
                if ci.isHeader then
                    items[#items + 1] = { isHeader = true, label = ci.label }
                else
                    items[#items + 1] = { key = ci.key, label = ci.label, tooltip = ci.tooltip,
                        dual = true, showLockedFn = AllOn,
                        showLockedTooltip = lockedTip }
                end
            end
            return items
        end
        -- Non-Player / From Any Player share one engine field: a check in either
        -- lane clears the sibling from both lanes.
        local function ClearExclusive(k)
            local other = ns.PAB_ExclusiveSkey and ns.PAB_ExclusiveSkey[k]
            if not other then return end
            if cfg.classFilters then
                cfg.classFilters[other] = nil
                if not next(cfg.classFilters) then cfg.classFilters = nil end
            end
            if cfg.negClassFilters then
                cfg.negClassFilters[other] = nil
                if not next(cfg.negClassFilters) then cfg.negClassFilters = nil end
            end
        end
        local function FilterGet(k, neg)
            if k == PAB_ALL_DEBUFFS_KEY then return AllOn() end
            if k == PAB_DEBUFF_HAS_DUR_KEY then return cfg.hasDuration == true end
            if k == PAB_HIDE_EXH_KEY then return cfg.hideExhaustion == true end
            if k == PAB_MATCH_ANY_KEY or k == PAB_MATCH_ALL_KEY then
                return (k == PAB_MATCH_ALL_KEY) == MatchAll()
            end
            if neg then
                local nf = cfg.negClassFilters
                return nf and nf[k] == true
            end
            local f = cfg.classFilters
            return f and f[k] == true
        end
        EllesmereUI.CompareCheckItems(rgn, "Filters", FilterItems, FilterGet)
        local warnClosed
        local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            FilterItems, FilterGet,
            function(k, v, neg)
                if k == PAB_ALL_DEBUFFS_KEY then
                    -- Stores the raw boolean directly (nil must mean "on",
                    -- same convention as showAllBuffs). Lanes persist across
                    -- mode flips (the hide lane subtracts in both modes).
                    cfg.showAllDebuffs = v
                    apply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == PAB_DEBUFF_HAS_DUR_KEY then
                    -- AND-modifier (native maxDuration on every debuff group;
                    -- permanents excluded): combines with All Debuffs or any
                    -- class-filter selection; alone it acts as the timed
                    -- catch-all (DebuffCatchAllOn).
                    cfg.hasDuration = v or nil
                    apply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == PAB_HIDE_EXH_KEY then
                    cfg.hideExhaustion = v or nil
                    apply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == PAB_MATCH_ANY_KEY or k == PAB_MATCH_ALL_KEY then
                    -- Radio pair: the clicked row always wins (the toggled value
                    -- is ignored), so clicking the active row keeps it. nil =
                    -- Match Any keeps untouched bars byte-identical.
                    local want = (k == PAB_MATCH_ALL_KEY) and "all" or nil
                    if cfg.debuffMatch == want then return end
                    cfg.debuffMatch = want
                    apply()
                    EllesmereUI:RefreshPage()
                    return
                end
                -- Two-lane class write: checking one lane clears the other;
                -- emptied lane tables drop to nil (saved-variable hygiene).
                if v then ClearExclusive(k) end
                if neg then
                    cfg.negClassFilters = cfg.negClassFilters or {}
                    cfg.negClassFilters[k] = v or nil
                    if not next(cfg.negClassFilters) then cfg.negClassFilters = nil end
                    if v and cfg.classFilters then cfg.classFilters[k] = nil end
                else
                    cfg.classFilters = cfg.classFilters or {}
                    cfg.classFilters[k] = v or nil
                    if v and cfg.negClassFilters then
                        cfg.negClassFilters[k] = nil
                        if not next(cfg.negClassFilters) then cfg.negClassFilters = nil end
                    end
                end
                if cfg.classFilters and not next(cfg.classFilters) then cfg.classFilters = nil end
                apply()
                -- Non-force: runs only the registered lightweight refresh
                -- callbacks (e.g. the sidebar tile's subtitleFn) in place,
                -- without closing this open dropdown.
                EllesmereUI:RefreshPage()
            end,
            nil, 12, nil, nil, function() if warnClosed then warnClosed() end end,
            -- The summary joins picks the way they combine.
            { undoDeep = function() return cfg end, undoAfter = function() apply() end, separatorFn = function() return (MatchAll() and not AllOn()) and " & " or ", " end })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD; rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbRefresh)
        warnClosed = EllesmereUI.AttachEmptyFilterWarn(rgn, cbDD,
            L("You are displaying NO debuffs at all."),
            function()
                if not ns.PAB_DebuffBarHasContent then return true end
                -- Match All picks that can never match together build nothing.
                if ns.PAB_DebuffMatchEmpty and ns.PAB_DebuffMatchEmpty(cfg) then return false end
                return ns.PAB_DebuffBarHasContent(cfg) and true or false
            end)
    end

    return sy
end

-- "Core": Icon Size (+Icon Zoom cog) | Growth Direction;
--         Sort Method | Sort Direction;
--         Duration [+expand][swatch][toggle] | Stacks [+expand][swatch][toggle].
-- Shared by every bar (default + custom, buff + debuff) -- growDirection is generic
-- (BuildContainerSpec doesn't care about slots vs. groups). isBuff is currently unused
-- here (Sort Method's option set is now shared between buffs/debuffs, see
-- SORT_METHOD_VALUES' doc comment) but kept for callers/future per-polarity fields.
local function BuildCoreFields(frame, fontPath, sy, cfg, apply, isBuff)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local _, hh = 0, 0

    _, hh = W:SectionHeader(frame, "CORE", sy); sy = sy - hh

    local sizeRow
    sizeRow, hh = W:DualRow(frame, sy,
        {
            type = "slider", text = "Icon Size", min = 16, max = 400, step = 1, trackWidth = 120,
            getValue = function() return cfg.iconSize or 32 end,
            setValue = function(v) cfg.iconSize = v; apply() end
        },
        {
            type = "dropdown", text = "Growth Direction",
            values = GROW_DIR_VALUES, order = GROW_DIR_ORDER,
            undoDeep = function() return cfg end, undoAfter = apply,
            getValue = function() return cfg.growDirection or "LEFT" end,
            setValue = function(v)
                -- Change the wrap direction to be a valid value from the new growth direction
                if v == "UP" or v == "DOWN" then
                    if cfg.iconWrapDirection ~= "LEFT" and cfg.iconWrapDirection ~= "RIGHT" then
                        cfg.iconWrapDirection = "LEFT"
                    end
                elseif v == "LEFT" or v == "RIGHT" then
                    if cfg.iconWrapDirection ~= "UP" and cfg.iconWrapDirection ~= "DOWN" then
                        cfg.iconWrapDirection = "DOWN"
                    end
                end

                cfg.growDirection = v; apply()
            end
        }
    ); sy = sy - hh

    _, hh = W:DualRow(frame, sy,
        {
            type = "dropdown", text = "Sort Method",
            values = SORT_METHOD_VALUES, order = SORT_METHOD_ORDER,
            getValue = function() return cfg.sortMethod or "Default" end,
            setValue = function(v) cfg.sortMethod = v; apply() end
        },
        {
            type = "dropdown", text = "Sort Direction",
            values = SORT_DIR_VALUES, order = SORT_DIR_ORDER,
            getValue = function() return cfg.sortDirection or "Normal" end,
            setValue = function(v) cfg.sortDirection = v; apply() end
        }
    ); sy = sy - hh
    do
        local rgn = sizeRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Icon Size",
            rows = {
                { type = "slider", label = "Icon Zoom", min = 0, max = 0.20, step = 0.01,
                  get = function() return cfg.iconZoom or 0.055 end,
                  set = function(v) cfg.iconZoom = v; apply() end },
            },
        })
    end
    do
        -- Icon Wrap: only meaningful for vertical growth (Up/Down) and horizontal growth (Left/Right) -- decides which
        -- side additional columns stack toward when Icons Per Row/Column > 1. Cog-only,
        -- no separate dropdown row, and only shown while Growth Direction is Up/Down or Left/Right.
        local rgn = sizeRow._rightRegion
        local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
            title = "Growth",
            rows = {
                { type = "dropdown", label = "Icon Wrap",
                  values = ICON_WRAP_VALUES, order = ICON_WRAP_ORDER,
                  get = function() return cfg.iconWrapDirection or "LEFT" end,
                  set = function(v) cfg.iconWrapDirection = v; apply() end,
                  itemDisabled = function(v)
                      if cfg.growDirection == "LEFT" or cfg.growDirection == "RIGHT" then
                        return v == "LEFT" or v == "RIGHT"
                      elseif cfg.growDirection == "UP" or cfg.growDirection == "DOWN" then
                        return v == "UP" or v == "DOWN"
                      end
                      return false
                  end,
                 },
            },
        })
        local function UpdateWrapCogVisibility()
            local dir = cfg.growDirection or "LEFT"
            if cogBtn then cogBtn:SetShown(dir == "UP" or dir == "DOWN" or dir == "LEFT" or dir == "RIGHT") end
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateWrapCogVisibility)
        UpdateWrapCogVisibility()
    end

    local dsRow
    dsRow, hh = W:DualRow(frame, sy,
        {
            type = "toggle", text = "Duration",
            getValue = function() return cfg.durationShow ~= false end,
            setValue = function(v) cfg.durationShow = v; apply() end
        },
        {
            type = "toggle", text = "Stacks",
            getValue = function() return cfg.stackShow ~= false end,
            setValue = function(v) cfg.stackShow = v; apply() end
        }
    ); sy = sy - hh
    do
        local rgn = dsRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, { title = "Duration Text", rows = {
            { type = "slider", label = "Text Size", min = 6, max = 60, step = 1,
              get = function() return cfg.durationTextSize or 11 end,
              set = function(v) cfg.durationTextSize = v; apply() end },
            { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
              get = function() return cfg.durationOffsetX or 0 end,
              set = function(v) cfg.durationOffsetX = v; apply() end },
            { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
              get = function() return cfg.durationOffsetY or 0 end,
              set = function(v) cfg.durationOffsetY = v; apply() end },
            { type = "dropdown", label = "Position",
              values = AURA_POINT_VALUES, order = AURA_POINT_ORDER,
              get = function() return cfg.durationPosition or "CENTER" end,
              set = function(v) cfg.durationPosition = v; apply() end },
            { type = "toggle", label = "Show S for Seconds",
              get = function() return cfg.durationShowSeconds == true end,
              set = function(v) cfg.durationShowSeconds = v and true or nil; apply() end },
            { type = "slider", label = "Precise Below (minutes, 0 = off)", min = 0, max = 90, step = 1,
              get = function() return cfg.durationPrecisionThreshold and cfg.durationPrecisionThreshold / 60 or 0 end,
              set = function(v) cfg.durationPrecisionThreshold = v > 0 and math.floor(v * 60 + 0.5) or nil; apply() end },
            { type = "slider", label = "Decimals Below (seconds, 0 = off)", min = 0, max = 10, step = 1,
              get = function() return cfg.durationDecimalThreshold or 0 end,
              set = function(v) cfg.durationDecimalThreshold = v > 0 and v or nil; apply() end },
            { type = "slider", label = "Color Below (seconds, 0 = off)", min = 0, max = 30, step = 1,
              get = function() return cfg.durationColorBelowThreshold or 0 end,
              set = function(v) cfg.durationColorBelowThreshold = v > 0 and v or nil; apply() end },
            { type = "colorpicker", label = "Color When Below",
              disabled = function() return not cfg.durationColorBelowThreshold end,
              disabledTooltip = EllesmereUI.DisabledTooltip("Color Below"),
              get = function() return cfg.durationColorBelowR or 1, cfg.durationColorBelowG or 0.25, cfg.durationColorBelowB or 0.25 end,
              set = function(r, g, b)
                  cfg.durationColorBelowR, cfg.durationColorBelowG, cfg.durationColorBelowB = r, g, b
                  apply()
              end },
        } })
        local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
            rgn, dsRow:GetFrameLevel() + 3,
            function() return (cfg.durationColorR or 1), (cfg.durationColorG or 1), (cfg.durationColorB or 1), 1 end,
            function(r, g, b) cfg.durationColorR, cfg.durationColorG, cfg.durationColorB = r, g, b; apply() end,
            false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        EllesmereUI.RegisterWidgetRefresh(updateSwatch)
    end
    do
        local rgn = dsRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, { title = "Stacks Text", rows = {
            { type = "slider", label = "Text Size", min = 6, max = 60, step = 1,
              get = function() return cfg.stackTextSize or 11 end,
              set = function(v) cfg.stackTextSize = v; apply() end },
            { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
              get = function() return cfg.stackOffsetX or 0 end,
              set = function(v) cfg.stackOffsetX = v; apply() end },
            { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
              get = function() return cfg.stackOffsetY or 0 end,
              set = function(v) cfg.stackOffsetY = v; apply() end },
            { type = "dropdown", label = "Position",
              values = AURA_POINT_VALUES, order = AURA_POINT_ORDER,
              get = function() return cfg.stackPosition or "BOTTOMRIGHT" end,
              set = function(v) cfg.stackPosition = v; apply() end },
        } })
        local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
            rgn, dsRow:GetFrameLevel() + 3,
            function() return (cfg.stackColorR or 1), (cfg.stackColorG or 1), (cfg.stackColorB or 1), 1 end,
            function(r, g, b) cfg.stackColorR, cfg.stackColorG, cfg.stackColorB = r, g, b; apply() end,
            false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        EllesmereUI.RegisterWidgetRefresh(updateSwatch)
    end

    return sy
end

local function FontOutlineField(cfg, apply)
    CmpBar.Rebind(function(c) cfg = c end)
    return {
        type = "dropdown", text = "Font Outline",
        values = FONT_OUTLINE_VALUES, order = FONT_OUTLINE_ORDER,
        getValue = function() return cfg.fontOutline or "default" end,
        setValue = function(v) cfg.fontOutline = v; apply() end,
    }
end

-- "Display": Border Style (+shift/behind cog) | Border Size [swatch]; Width
-- Offset | Height Offset (textured style only); Icons Per Row (+grid cog) |
-- Spacing (+row-spacing cog); Icon Shape | Icon Zoom; remaining toggles are
-- packed by polarity without placeholder slots.
local function BuildDisplayFields(frame, fontPath, sy, cfg, apply, isBuff)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local _, hh = 0, 0

    _, hh = W:SectionHeader(frame, "DISPLAY", sy); sy = sy - hh
    sy = EllesmereUI.BlizzStyle.Note(frame, sy, "playerauras")

    local textureValues, textureOrder = EllesmereUI.GetBorderTextureDropdown()
    -- Border Size: the pixel slider over cfg.borderSize and its borderSizePx
    -- companion (EllesmereUI.BorderPxSliderCfg). A custom Icon Shape keeps the
    -- None..Strong dropdown instead: its ring is on/off (PabShapeBorderSize), so a
    -- pixel count means nothing there. The Icon Shape setter rebuilds the page when
    -- the shape crosses none/custom, which swaps the control in this slot.
    local sizeCfg
    if IsMaskShape(cfg.iconShape) then
        sizeCfg = {
            type = "dropdown", text = "Border Size",
            values = BORDER_SIZE_VALUES, order = BORDER_SIZE_LEVELS,
            itemDisabled = function(v)
                return IsMaskShape(cfg.iconShape) and BORDER_SIZE_SHAPE_DISABLED[v] or false
            end,
            itemDisabledTooltip = function()
                return "This option requires a non-custom shape to be selected"
            end,
            getValue = function() return BORDER_SIZE_KEY[cfg.borderSize or 1] or "thin" end,
            setValue = function(v) cfg.borderSize = BORDER_SIZE_NUM[v] or 1; apply() end,
        }
    else
        sizeCfg = EllesmereUI.BorderPxSliderCfg({
            text = "Border Size", trackWidth = 80,
            -- The step BuildStyle renders with (cfg.borderSize or 1), as a number.
            getStep = function() return cfg.borderSize or 1 end,
            setStep = function(step) cfg.borderSize = step end,
            getTex = function() return cfg.borderTexture or "solid" end,
            getPx = function() return cfg.borderSizePx end,
            setPx = function(v) cfg.borderSizePx = v end,
            apply = apply,
        })
    end
    local styleRow
    styleRow, hh = W:DualRow(frame, sy,
        EllesmereUI.BlizzStyle.Gate("playerauras", {
            type = "dropdown", text = "Border Style",
            undoDeep = function() return cfg end, undoAfter = function() apply() end,
            disabled = function()
                return IsMaskShape(cfg.iconShape)
            end,
            disabledTooltip = "This option requires a non-custom shape to be selected",
            rawTooltip = true,
            values = textureValues, order = textureOrder,
            getValue = function() return cfg.borderTexture or "solid" end,
            setValue = function(v)
                ns.PAB_PickBorderStyle(cfg, v)
                apply()
                -- The Width Offset | Height Offset row below exists only for a
                -- textured style: a Solid/textured crossing rebuilds the page.
                EllesmereUI:RefreshPage(true)
            end,
        }),
        EllesmereUI.BlizzStyle.Gate("playerauras", sizeCfg)
    ); sy = sy - hh
    do
        local rgn = styleRow._leftRegion
        local borderCogRows = {
                { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                  get = function()
                      if cfg.borderTextureShiftX ~= nil then return cfg.borderTextureShiftX end
                      local _, _, x = EllesmereUI.GetBorderDefaults("unitframes", cfg.borderTexture or "solid", cfg.borderSize or 1)
                      return x
                  end,
                  set = function(v)
                      if v == 0 then v = nil end
                      cfg.borderTextureShiftX = v; apply()
                  end },
                { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                  get = function()
                      if cfg.borderTextureShiftY ~= nil then return cfg.borderTextureShiftY end
                      local _, _, _, y = EllesmereUI.GetBorderDefaults("unitframes", cfg.borderTexture or "solid", cfg.borderSize or 1)
                      return y
                  end,
                  set = function(v)
                      if v == 0 then v = nil end
                      cfg.borderTextureShiftY = v; apply()
                  end },
                { type = "toggle", label = "Show Behind",
                  get = function() return cfg.borderBehind == true end,
                  set = function(v) cfg.borderBehind = v; apply() end },
        }
        -- Debuff bars only: their engine dispel ring can take this border's art.
        if not isBuff then
            -- Rounded icons (a Corner Radius on a style that rounds) draw the
            -- rounded ring instead, so it greys there.
            borderCogRows[#borderCogRows + 1] = { type = "toggle", label = "Textured Dispel Ring",
                tooltip = "Follows the border style's shape instead of flat lines.",
                disabled = function()
                    return (tonumber(cfg.borderCornerRadius) or 0) > 0 and EllesmereUI.RoundedStyleOK(cfg.borderTexture or "solid")
                end,
                disabledTooltip = "This option requires a Corner Radius of 0. Rounded icons draw a rounded dispel ring.",
                get = function() return cfg.borderDispelTextured == true end,
                set = function(v) cfg.borderDispelTextured = v and true or false; apply() end }
        end
        local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
            title = "Border Options",
            rows = borderCogRows,
        })
        local function UpdateBorderCogVisibility()
            if cogBtn then cogBtn:SetShown((cfg.borderTexture or "solid") ~= "solid" and cfg.borderTexture ~= ""
                and not IsMaskShape(cfg.iconShape)
                and not EllesmereUI.BlizzStyle.Get("playerauras")) end
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateBorderCogVisibility)
        UpdateBorderCogVisibility()

        local keys, labels = {}, {}
        for _, entry in ipairs(PabAllBarEntries()) do
            keys[#keys + 1] = entry.key
            labels[entry.key] = entry.label
        end
        local function CopyBorderStyleTo(entry)
            local target = entry.cfg
            target.borderTexture = cfg.borderTexture
            target.borderTextureOffset = cfg.borderTextureOffset
            target.borderTextureOffsetY = cfg.borderTextureOffsetY
            target.borderTextureShiftX = cfg.borderTextureShiftX
            target.borderTextureShiftY = cfg.borderTextureShiftY
            target.borderBehind = cfg.borderBehind
            -- Textured Dispel Ring is a debuff-bar setting: it travels only from
            -- a debuff bar to debuff bars.
            if not isBuff and not entry.isBuff then
                target.borderDispelTextured = cfg.borderDispelTextured
            end
            target.borderR, target.borderG, target.borderB, target.borderA =
                cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA
            EllesmereUI.CopyGradientKeys(cfg, target, "border")
            -- Border textures and custom shape masks are mutually exclusive in
            -- the editor. A bulk style sync follows the same "last choice wins"
            -- rule as a direct selection so it cannot create a locked combination.
            if (cfg.borderTexture or "solid") ~= "solid" and IsMaskShape(target.iconShape) then
                target.iconShape = "none"
            end
            PabApplyBarEntry(entry)
        end
        EllesmereUI.BuildSyncIcon({
            region = rgn,
            tooltip = "Apply Border Style to all Bars",
            onClick = function()
                for _, entry in ipairs(PabAllBarEntries()) do
                    if entry.cfg ~= cfg then CopyBorderStyleTo(entry) end
                end
                EllesmereUI:RefreshPage()
            end,
            isSynced = function()
                local texture = cfg.borderTexture or "solid"
                for _, entry in ipairs(PabAllBarEntries()) do
                    local c = entry.cfg
                    if (c.borderTexture or "solid") ~= texture
                        or c.borderTextureOffset ~= cfg.borderTextureOffset
                        or c.borderTextureOffsetY ~= cfg.borderTextureOffsetY
                        or c.borderTextureShiftX ~= cfg.borderTextureShiftX
                        or c.borderTextureShiftY ~= cfg.borderTextureShiftY
                        or (c.borderBehind == true) ~= (cfg.borderBehind == true)
                        or (not isBuff and not entry.isBuff
                            and (c.borderDispelTextured == true) ~= (cfg.borderDispelTextured == true)) then
                        return false
                    end
                end
                return true
            end,
            flashTargets = function() return { rgn } end,
            multiApply = {
                elementKeys = keys,
                elementLabels = labels,
                getCurrentKey = function() return PabBarKeyOf(cfg, isBuff) end,
                onApply = function(checkedKeys)
                    local byKey = {}
                    for _, entry in ipairs(PabAllBarEntries()) do byKey[entry.key] = entry end
                    for _, key in ipairs(checkedKeys) do
                        local entry = byKey[key]
                        if entry then CopyBorderStyleTo(entry) end
                    end
                    EllesmereUI:RefreshPage()
                end,
            },
        })
    end

    -- Width Offset | Height Offset: the textured border's outward offsets, their
    -- own row right under the style row and present only for a textured style
    -- (the Border Style setter rebuilds the page on a Solid/textured crossing).
    -- addonKey/getSizeKey mirror what BuildStyle hands AuraKit ("unitframes",
    -- sizeKey = the borderSize step), so the shown default is the drawn one.
    do
        local tex = cfg.borderTexture
        if tex and tex ~= "" and tex ~= "solid" then
            local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                addonKey = "unitframes",
                trackWidth = 120,
                getTex = function() return cfg.borderTexture or "solid" end,
                getStep = function() return cfg.borderSize or 1 end,
                getSizeKey = function() return cfg.borderSize or 1 end,
                getPx = function() return cfg.borderSizePx end,
                getX = function() return cfg.borderTextureOffset end,
                setX = function(v) cfg.borderTextureOffset = v end,
                getY = function() return cfg.borderTextureOffsetY end,
                setY = function(v) cfg.borderTextureOffsetY = v end,
                apply = apply,
            })
            _, hh = W:DualRow(frame, sy,
                EllesmereUI.BlizzStyle.Gate("playerauras", ocfgL),
                EllesmereUI.BlizzStyle.Gate("playerauras", ocfgR)
            ); sy = sy - hh
        end
    end

    local rowRow
    rowRow, hh = W:DualRow(frame, sy,
        {
            type = "slider", text = "Icons Per Row", min = 1, max = 20, step = 1, trackWidth = 120,
            getValue = function() return cfg.iconsPerRow or (isBuff and 11 or 8) end,
            setValue = function(v) cfg.iconsPerRow = v; apply() end
        },
        {
            type = "slider", text = "Spacing", min = -5, max = 20, step = 1, trackWidth = 120,
            getValue = function() return cfg.padding or 5 end,
            setValue = function(v) cfg.padding = v; apply() end
        }
    ); sy = sy - hh
    do
        local rgn = styleRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, EllesmereUI.AuraRadiusCogCfg(cfg.borderTexture,
            function() return cfg.borderCornerRadius or 0 end,
            function(v) cfg.borderCornerRadius = v; apply() end,
            function() return IsMaskShape(cfg.iconShape) or EllesmereUI.BlizzStyle.Get("playerauras") end,
            function()
                if EllesmereUI.BlizzStyle.Get("playerauras") then return EllesmereUI.BlizzStyle.Label("playerauras") end
                return "This option requires a non-custom shape to be selected"
            end))
        -- The border Gradient (the parent's gradient swatch over cfg's
        -- borderGradientEnabled / borderGradientDir / borderGradientColor, drawn
        -- by BuildStyle's pabBorderGradient): from the border color to its own
        -- color, on a Solid square border. Then the border color.
        EllesmereUI.BuildInlineSwatches(rgn, {
            { tooltip = "Gradient",
              disabled = function()
                  return EllesmereUI.BlizzStyle.Get("playerauras")
                      or (cfg.borderTexture or "solid") ~= "solid" or IsMaskShape(cfg.iconShape)
                      or (cfg.borderSize or 1) <= 0
              end,
              disabledTooltip = function()
                  if EllesmereUI.BlizzStyle.Get("playerauras") then
                      return EllesmereUI.DisabledTooltip(EllesmereUI.BlizzStyle.Label("playerauras"), "disabled")
                  end
                  if (cfg.borderTexture or "solid") ~= "solid" then
                      return "This option requires the Border Style to be set to Solid"
                  end
                  if IsMaskShape(cfg.iconShape) then return "This option requires a non-custom shape to be selected" end
                  return "Border Size"
              end,
              getValue = function()
                  local c = cfg.borderGradientColor
                  if c then return c.r or 0.20, c.g or 0.20, c.b or 0.80 end
                  return 0.20, 0.20, 0.80
              end,
              setValue = function(r, g, b)
                  cfg.borderGradientColor = { r = r, g = g, b = b }; apply()
              end,
              gradientPicker = EllesmereUI.GradientPickerKeys(function() return cfg end,
                  "borderGradientEnabled", "borderGradientDir", apply, {
                  start = function()
                      return (cfg.borderR or 0), (cfg.borderG or 0), (cfg.borderB or 0), (cfg.borderA or 1)
                  end,
                  setStart = function(r, g, b, a)
                      cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA = r, g, b, a
                      apply()
                  end,
                  startHasAlpha = true,
                  snapshot = function()
                      return EllesmereUI.KeySnapshot(cfg, apply, "borderGradientEnabled", "borderGradientDir",
                          "borderGradientColor", "borderR", "borderG", "borderB", "borderA")
                  end,
              }) },
            { tooltip = "Border Color", hasAlpha = true,
              getValue = function()
                  return (cfg.borderR or 0), (cfg.borderG or 0), (cfg.borderB or 0), (cfg.borderA or 1)
              end,
              setValue = function(r, g, b, a)
                  cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA = r, g, b, a
                  apply()
              end },
        })
    end
    do
        local rgn = styleRow._rightRegion
        local keys, labels = {}, {}
        for _, entry in ipairs(PabAllBarEntries()) do
            keys[#keys + 1] = entry.key
            labels[entry.key] = entry.label
        end
        local function CopyBorderTo(entry)
            entry.cfg.borderSize = cfg.borderSize
            entry.cfg.borderCornerRadius = cfg.borderCornerRadius or 0
            -- The exact size travels with its step, verbatim (string/false/nil);
            -- a target whose value was set is cleared with false, never nil.
            local px = cfg.borderSizePx
            if px == nil and entry.cfg.borderSizePx ~= nil then px = false end
            entry.cfg.borderSizePx = px
            -- A SHAPED target can't render Thin/Normal/Heavy (its shape border
            -- has only off/Strong states; the dropdown disables those levels).
            -- Snap to Strong so a sync can't strand a shaped bar on a level it
            -- could never pick, silently losing its border and dispel ring.
            local sz = entry.cfg.borderSize or 1
            if IsMaskShape(entry.cfg.iconShape) and sz >= 1 and sz <= 3 then
                entry.cfg.borderSize = BORDER_SIZE_NUM[BORDER_SIZE_DEFAULT_SHAPE]
            end
            entry.cfg.borderR, entry.cfg.borderG, entry.cfg.borderB, entry.cfg.borderA =
                cfg.borderR, cfg.borderG, cfg.borderB, cfg.borderA
            EllesmereUI.CopyGradientKeys(cfg, entry.cfg, "border")
            PabApplyBarEntry(entry)
        end
        EllesmereUI.BuildSyncIcon({
            region  = rgn,
            tooltip = "Apply Border Size, Corner Radius and Color to all Bars",
            onClick = function()
                for _, entry in ipairs(PabAllBarEntries()) do
                    if entry.cfg ~= cfg then CopyBorderTo(entry) end
                end
                EllesmereUI:RefreshPage()
            end,
            isSynced = function()
                local size = cfg.borderSize or 1
                local r, g, b, a = cfg.borderR or 0, cfg.borderG or 0, cfg.borderB or 0, cfg.borderA or 1
                for _, entry in ipairs(PabAllBarEntries()) do
                    local c = entry.cfg
                    if (c.borderSize or 1) ~= size or (c.borderR or 0) ~= r or (c.borderG or 0) ~= g
                        or (c.borderB or 0) ~= b or (c.borderA or 1) ~= a
                        or (c.borderCornerRadius or 0) ~= (cfg.borderCornerRadius or 0)
                        or (c.borderSizePx or false) ~= (cfg.borderSizePx or false)
                        or not EllesmereUI.SameGradientKeys(cfg, c, "border") then
                        return false
                    end
                end
                return true
            end,
            flashTargets = function() return { rgn } end,
            multiApply = {
                elementKeys   = keys,
                elementLabels = labels,
                getCurrentKey = function() return PabBarKeyOf(cfg, isBuff) end,
                onApply       = function(checkedKeys)
                    local byKey = {}
                    for _, entry in ipairs(PabAllBarEntries()) do byKey[entry.key] = entry end
                    for _, key in ipairs(checkedKeys) do
                        local entry = byKey[key]
                        if entry then CopyBorderTo(entry) end
                    end
                    EllesmereUI:RefreshPage()
                end,
            },
        })
    end
    do
        -- Row Spacing lives here, not in Icons Per Row's cog -- it's spacing between
        -- rows, same family as Spacing (icon-to-icon gap), not a grid-size concern like
        -- Icons Per Row/ Max Rows/Max Total.
        local rgn = rowRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Spacing",
            rows = {
                -- nil = 12px default -- deliberately
                -- decoupled from Spacing/padding, no longer mirrors it.
                { type = "slider", label = "Row Spacing", min = -5, max = 20, step = 1,
                  get = function() return cfg.rowSpacing or 12 end,
                  set = function(v) cfg.rowSpacing = v; apply() end },
            },
        })
    end

    do
        -- Verified against EUI_RaidFrames_BuffManager.lua's "legacy layout"
        -- branch: perRowCfg paired with a blank spacer, cog on
        -- gridRow._leftRegion -- i.e. directly on Icons Per Row's own
        -- region. Same trackWidth=120 slider + cog combo used there.
        local rgn = rowRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Icons Per Row",
            rows = {
                { type = "slider", label = "Max Rows", min = 1, max = 10, step = 1,
                  tooltip = not isBuff and "With several Show filters checked, each one can fill this many rows." or nil,
                  get = function() return cfg.maxRows or (isBuff and 3 or 2) end,
                  set = function(v) cfg.maxRows = v; apply() end },
                { type = "slider", label = "Max Total", min = 1, max = 40, step = 1,
                  tooltip = not isBuff and "With several Show filters checked, each one can show this many." or nil,
                  get = function() return cfg.maxTotal or (isBuff and 32 or 16) end,
                  set = function(v) cfg.maxTotal = v; apply() end },
            },
        })
    end

    -- Icon Shape reuses the base Border Size/Color above -- no separate shape fields.
    local shapeRow
    shapeRow, hh = W:DualRow(frame, sy,
        {
            type = "dropdown", text = "Icon Shape",
            -- undoDeep: a masked shape also raises a thin border to Strong.
            undoDeep = function() return cfg end, undoCogShallow = true, undoAfter = function() apply() end,
            values = SHAPE_VALUES, order = SHAPE_ORDER,
            itemDisabled = function(v)
                return IsMaskShape(v) and (cfg.borderTexture or "solid") ~= "solid"
            end,
            itemDisabledTooltip = function(v)
                if IsMaskShape(v) and (cfg.borderTexture or "solid") ~= "solid" then
                    return "This option requires the Border Style to be set to Solid"
                end
            end,
            getValue = function() return cfg.iconShape or "none" end,
            setValue = function(v)
                local crossed = ns.PAB_PickIconShape(cfg, v)
                apply()
                -- The Border Size slots (here and in Icon Effects) hold a pixel
                -- slider without a shape and the None..Strong dropdown with one, so
                -- a none/custom crossing rebuilds the page to swap the control.
                if crossed then
                    EllesmereUI:RefreshPage(true)
                end
            end
        },
        EllesmereUI.BlizzStyle.Gate("playerauras", {
            -- cfg.iconZoom stays a raw 0-1 fraction (SetTexCoord's own units); the
            -- slider itself works in percent, like Action Bars' Icon Zoom.
            -- Blizzard Style draws the whole icon (zoom 0).
            type = "slider", text = "Icon Zoom", min = 0, max = 15, step = 0.5, trackWidth = 120,
            getValue = function() return (cfg.iconZoom or 0.055) * 100 end,
            setValue = function(v) cfg.iconZoom = v / 100; apply() end
        })
    ); sy = sy - hh
    do
        local rgn = shapeRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Icon Shape",
            disabled = function() return cfg.iconShape ~= "cropped" end,
            disabledTooltip = "This option requires Icon Shape to be set to Cropped",
            rows = {
                EllesmereUI.CropRow(function() return cfg.iconCropPercent end,
                    function(v) cfg.iconCropPercent = v; apply() end),
            },
        })
        local keys, labels = {}, {}
        for _, entry in ipairs(PabAllBarEntries()) do
            keys[#keys + 1] = entry.key
            labels[entry.key] = entry.label
        end
        -- Same snap rule as the Icon Shape dropdown's own setValue: a bar
        -- ENTERING shape mode while sitting on Thin/Normal/Heavy would render
        -- no shape border at those levels (and the dropdown disables them), so
        -- the sync snaps it to Strong exactly as a manual shape pick would.
        local function CopyShapeTo(entry)
            local shape = cfg.iconShape
            entry.cfg.iconShape = shape
            if shape == "cropped" then entry.cfg.iconCropPercent = ns.PAB_CropPercent(cfg) end
            if IsMaskShape(shape) then
                entry.cfg.borderTexture = "solid"
                entry.cfg.borderTextureOffset = nil
                entry.cfg.borderTextureOffsetY = nil
                entry.cfg.borderTextureShiftX = nil
                entry.cfg.borderTextureShiftY = nil
                entry.cfg.borderBehind = false
            end
            local sz = entry.cfg.borderSize or 1
            if IsMaskShape(shape) and sz >= 1 and sz <= 3 then
                entry.cfg.borderSize = BORDER_SIZE_NUM[BORDER_SIZE_DEFAULT_SHAPE]
            end
            PabApplyBarEntry(entry)
        end
        EllesmereUI.BuildSyncIcon({
            region  = rgn,
            tooltip = "Apply Icon Shape to all Bars",
            onClick = function()
                for _, entry in ipairs(PabAllBarEntries()) do
                    if entry.cfg ~= cfg then CopyShapeTo(entry) end
                end
                EllesmereUI:RefreshPage()
            end,
            isSynced = function()
                local shape = cfg.iconShape or "none"
                for _, entry in ipairs(PabAllBarEntries()) do
                    if (entry.cfg.iconShape or "none") ~= shape then return false end
                    if shape == "cropped" and ns.PAB_CropPercent(entry.cfg) ~= ns.PAB_CropPercent(cfg) then return false end
                end
                return true
            end,
            flashTargets = function() return { rgn } end,
            multiApply = {
                elementKeys   = keys,
                elementLabels = labels,
                getCurrentKey = function() return PabBarKeyOf(cfg, isBuff) end,
                onApply       = function(checkedKeys)
                    local byKey = {}
                    for _, entry in ipairs(PabAllBarEntries()) do byKey[entry.key] = entry end
                    for _, key in ipairs(checkedKeys) do
                        local entry = byKey[key]
                        if entry then CopyShapeTo(entry) end
                    end
                    EllesmereUI:RefreshPage()
                end,
            },
        })
    end

    local swipeRow
    swipeRow, hh = W:DualRow(frame, sy,
        {
            type = "toggle", text = "Show Duration Swipe",
            getValue = function() return cfg.showSwipe ~= false end,
            setValue = function(v) cfg.showSwipe = v; apply() end
        },
        {
            type = "toggle", text = "Show Tooltips",
            getValue = function() return cfg.showTooltips ~= false end,
            setValue = function(v) cfg.showTooltips = v; apply() end
        }
    ); sy = sy - hh
    do
        local rgn = swipeRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Duration Swipe",
            rows = {
                -- Default on = the swipe UNCOVERS the icon as time runs out
                -- (the module's shipped look); off = Blizzard's standard
                -- direction, darkness growing over the icon instead.
                { type = "toggle", label = "Reverse Swipe",
                  get = function() return cfg.reverseSwipe ~= false end,
                  set = function(v) cfg.reverseSwipe = v; apply() end },
            },
        })
    end

    -- Buff bars only: debuffs are never player-cancelable, so the row would
    -- be a dead switch there.
    if isBuff then
        _, hh = W:DualRow(frame, sy,
            FontOutlineField(cfg, apply),
            {
                type = "toggle", text = "Right-Click to Cancel",
                tooltip = "Off makes the bar's icons click-through.",
                getValue = function() return cfg.rightClickCancel ~= false end,
                setValue = function(v) cfg.rightClickCancel = v; apply() end
            }
        ); sy = sy - hh
    end

    return sy
end

-- Default and custom Buffs/Debuffs bars. The shared Visibility row picks when the
-- bar is shown; outside those conditions it dims to Hidden Opacity (0 = fully hidden).
local function BuildVisibilityFields(frame, fontPath, sy, cfg)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    -- Neither row changes how the bar is drawn: only the visibility pass runs.
    local function apply()
        if ns.PAB_SyncVisibility then ns.PAB_SyncVisibility() end
    end
    local _, hh = W:SectionHeader(frame, "VISIBILITY", sy); sy = sy - hh
    _, hh = EllesmereUI.BuildVisibilityRow(W, frame, sy,
        { getStore = function() return cfg end, legacyKey = "visibility",
          caps = { partyIncludesRaid = false, luaDragonriding = true },
          onChanged = apply, onOptionChanged = apply },
        {
            type = "slider", text = "Hidden Opacity", min = 0, max = 100, step = 5, trackWidth = 120,
            tooltip = "Opacity while Visibility conditions are not met.",
            getValue = function() return cfg.hiddenOpacity or 0 end,
            setValue = function(v) cfg.hiddenOpacity = v; apply() end
        }
    ); sy = sy - hh
    return sy
end

-- Debuff-category bars only (default debuffs + custom debuff bars).
local DISPEL_ICON_POS_VALUES = {
    none        = "None",
    topleft     = "Top Left",
    top         = "Top",
    topright    = "Top Right",
    left        = "Left",
    center      = "Center",
    right       = "Right",
    bottomleft  = "Bottom Left",
    bottom      = "Bottom",
    bottomright = "Bottom Right",
}
local DISPEL_ICON_POS_ORDER = { "none", "topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright" }

local function BuildDispelColorFields(frame, fontPath, sy, cfg, apply)
    CmpBar.Rebind(function(c) cfg = c end)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local _, hh = 0, 0

    -- Dispel-type indicator icon on each debuff bar (engine-driven, mirrors
    -- Raid Frames' "Type Icon Position"). "none" (default) = feature off.
    _, hh = W:SectionHeader(frame, "DEBUFF DISPLAY", sy); sy = sy - hh
    do
        local function IconOn() return (cfg.dispelIconPosition or "none") ~= "none" end
        local row
        row, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Type Icon Position",
              values = DISPEL_ICON_POS_VALUES, order = DISPEL_ICON_POS_ORDER,
              getValue = function() return cfg.dispelIconPosition or "none" end,
              setValue = function(v)
                  cfg.dispelIconPosition = v
                  apply()
                  EllesmereUI:RefreshPage()
              end },
            FontOutlineField(cfg, apply)
        ); sy = sy - hh
        local rgn = row._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() return not IconOn() end,
            disabledTooltip = "This option requires a Type Icon Position other than None.",
            title = "Type Icon",
            rows = {
                { type = "slider", label = "Icon Size", min = 8, max = 48, step = 1,
                  get = function() return cfg.dispelIconSize or 16 end,
                  set = function(v) cfg.dispelIconSize = v; apply() end },
                { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
                  get = function() return cfg.dispelIconOffsetX or 0 end,
                  set = function(v) cfg.dispelIconOffsetX = v; apply() end },
                { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
                  get = function() return cfg.dispelIconOffsetY or 0 end,
                  set = function(v) cfg.dispelIconOffsetY = v; apply() end },
            },
        })
    end

    -- Blizzard Style paints the stock per-type border art, so the palette has
    -- nothing to color: the whole section stays out (fully gated rows hide).
    if EllesmereUI.BlizzStyle.Get("playerauras") then return sy end

    _, hh = W:SectionHeader(frame, "DISPEL COLORS", sy); sy = sy - hh

    local function AddDispelSwatch(rgn, entry)
        local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
            rgn, rgn:GetFrameLevel() + 3,
            function()
                local c = cfg[entry.key]
                if c then return c.r or 1, c.g or 1, c.b or 1, 1 end
                return entry.fallback[1], entry.fallback[2], entry.fallback[3], 1
            end,
            function(r, g, b)
                cfg[entry.key] = { r = r, g = g, b = b }
                apply()
            end,
            false, 18)
        PP.Point(swatch, "RIGHT", rgn, "RIGHT", -20, 0)
        EllesmereUI.RegisterWidgetRefresh(updateSwatch)
    end
    for i = 1, #DISPEL_COLOR_ROWS, 2 do
        local left, right = DISPEL_COLOR_ROWS[i], DISPEL_COLOR_ROWS[i + 1]
        local row
        row, hh = W:DualRow(frame, sy,
            { type = "label", text = left.label },
            right and { type = "label", text = right.label } or { type = "label", text = "" }
        ); sy = sy - hh
        AddDispelSwatch(row._leftRegion, left)
        if right then AddDispelSwatch(row._rightRegion, right) end
    end

    return sy
end

-------------------------------------------------------------------------------
--  Icon Effects Per-Filter (debuffs only) -- ported from Raid Frames'
--  BuildFxEffects (EUI_RaidFrames_ManagerPages.lua), NOT shared code. Each
--  cfg.fxList entry: a Filters set (ns.PAB_FxClassItems -- PAB's debuff
--  category vocabulary keyed by the lowercase engine group key, plus a
--  synthetic "all" catch-all) + optional Icon Glow + Border override + Size
--  override. The engine side (EllesmereUIUnitFrames_PlayerAuraBars.lua)
--  matches the FIRST active block whose filters include a button's
--  category -- see PAB_ApplyDmFx/PAB_FxBlockFor there.
-------------------------------------------------------------------------------

local PabStep -- the page's undo step, set below

local function BuildFxEffects(frame, sy, cfg, apply)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    if not (W and PP) then return sy end
    local hh
    local MEDIA_MP = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"

    local list = cfg.fxList or {}

    -- Real AuraButtons forbid driver-ticked glows (Blizzard_AuraButton.xml:
    -- ForbiddenAspects baked into the template), so the icon glow is an engine
    -- host: the shared controls offer only what renders there.
    local GO = EllesmereUI.GlowOptions

    -- Compare Profiles: entries bind by index in the bar that shows; one the
    -- shown profile lacks reads as unset, and Hold to Peek keeps A's extra
    -- ones (struck). The add link counts entries only the other one has.
    local resolve = CmpBar.resolve
    CmpBar.Rebind(function(c) cfg = c end)
    local function FxAt(i)
        local c = resolve and resolve()
        return c and c.fxList and c.fxList[i]
    end
    local CIA = EllesmereUI.CompareInA
    local aList = resolve and CIA and CIA(function() local c = resolve(); return c and c.fxList end)
    local n = math.max(#list, type(aList) == "table" and #aList or 0)
    local inPeek = CIA and CIA(function() return true end)

    -- One "ICON EFFECTS" section block per list entry.
    for bi = 1, n do
        local e = list[bi]
        local kept = not e
        if kept then e = aList[bi] end
        if not e.filters then e.filters = {} end
        local rowFrom = resolve and EllesmereUI.CompareRowMark and EllesmereUI.CompareRowMark(frame)
        CmpBar.Rebind(function() local x = FxAt(bi); if x then e = x end end)

        local hdrRgn
        hdrRgn, hh = W:SectionHeader(frame, "ICON EFFECTS", sy); sy = sy - hh
        -- Remove X right after the section title text (none on a hidden
        -- build's absorber row)
        if hdrRgn and not EllesmereUI._prebuilding and not inPeek then
            local del = CreateFrame("Button", nil, hdrRgn)
            del:SetSize(14, 14)
            if hdrRgn._label then
                del:SetPoint("LEFT", hdrRgn._label, "RIGHT", 8, 0)
            else
                del:SetPoint("BOTTOMRIGHT", hdrRgn, "BOTTOMRIGHT", 0, 6)
            end
            del:SetFrameLevel(hdrRgn:GetFrameLevel() + 2)
            del:SetAlpha(0.5)
            local dx = del:CreateTexture(nil, "OVERLAY")
            dx:SetAllPoints()
            if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
            dx:SetTexture(MEDIA_MP .. "eui-close.png")
            del:SetScript("OnEnter", function(self)
                self:SetAlpha(0.9)
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Delete"))
            end)
            del:SetScript("OnLeave", function(self)
                self:SetAlpha(0.5)
                EllesmereUI.HideWidgetTooltip()
            end)
            local blockIdx = bi
            del:SetScript("OnClick", PabStep("Delete", EllesmereUI.Lf("Icon Effects %1$d", bi), function()
                table.remove(list, blockIdx)
                apply()
                EllesmereUI:RefreshPage(true)
            end))
        end

        -- Row 1: Filters | Icon Glow (shared glow controls)
        local glowDesc = GO.PrefixSite(function() return e end, "glow", "engine", apply)
        -- The half next to Filters is too narrow for the color swatches.
        glowDesc.colorInCog = true
        local row
        row, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Filters",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end },
            GO.DropdownSpec(glowDesc, "Icon Glow")); sy = sy - hh
        do
            local rgn = row._leftRegion
            if rgn._control then rgn._control:Hide() end
            local items = ns.PAB_FxClassItems and ns.PAB_FxClassItems() or {}
            if EllesmereUI.CompareCheckItems then
                EllesmereUI.CompareCheckItems(rgn, "Filters", items, function(k)
                    return e.filters ~= nil and e.filters[k] == true
                end)
            end
            local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 190, rgn:GetFrameLevel() + 2, items,
                function(k) return e.filters[k] == true end,
                function(k, v)
                    e.filters[k] = v or nil
                    apply()
                    EllesmereUI:RefreshPage()
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD; rgn._lastInline = nil
            if cbRefresh then EllesmereUI.RegisterWidgetRefresh(cbRefresh) end
        end
        GO.AttachInline(row._rightRegion, glowDesc)

        -- Row 2: Border (+ swatch) | Size (icon size for the matched
        -- filters; 0 = the bar's own icon size).
        -- Border: solid px only (no Border Style here), so a plain 0-4 slider view
        -- over e.borderSize, the same number the dropdown wrote. A custom Icon
        -- Shape keeps the None..Strong dropdown (the shape ring is on/off); the
        -- Icon Shape setter rebuilds the page on a none/custom crossing.
        local fxBorderCfg
        if IsMaskShape(cfg.iconShape) then
            fxBorderCfg = { type = "dropdown", text = "Border",
              values = BORDER_SIZE_VALUES, order = BORDER_SIZE_LEVELS,
              itemDisabled = function(v)
                  return IsMaskShape(cfg.iconShape) and BORDER_SIZE_SHAPE_DISABLED[v] or false
              end,
              itemDisabledTooltip = function()
                  return "This option requires a non-custom shape to be selected"
              end,
              getValue = function() return BORDER_SIZE_KEY[e.borderSize or 0] or "none" end,
              setValue = function(v) e.borderSize = BORDER_SIZE_NUM[v] or 0; apply() end }
        else
            fxBorderCfg = { type = "slider", text = "Border", min = 0, max = 4, step = 1, trackWidth = 120,
              getValue = function() return e.borderSize or 0 end,
              setValue = function(v) e.borderSize = v; apply() end }
        end
        local bRow
        bRow, hh = W:DualRow(frame, sy,
            fxBorderCfg,
            { type = "slider", text = "Size", min = 0, max = 400, step = 1, trackWidth = 120,
              getValue = function() return e.size or 0 end,
              setValue = function(v)
                  e.size = (v and v > 0) and v or nil
                  apply()
              end }); sy = sy - hh
        do
            local rgn = bRow._leftRegion
            local swatch = EllesmereUI.BuildColorSwatch(rgn, bRow:GetFrameLevel() + 3,
                function()
                    local c = e.borderColor or { r = 0, g = 0, b = 0 }
                    return c.r or 0, c.g or 0, c.b or 0, 1
                end,
                function(r, g, b)
                    e.borderColor = { r = r, g = g, b = b }
                    apply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
        end
        if rowFrom and EllesmereUI.CompareGateRows then
            EllesmereUI.CompareGateRows(frame, rowFrom, function() return FxAt(bi) ~= nil end)
        end
    end

    -- "Add Icon Effects Per-Filter" accent text link (centered)
    do
        -- A hidden build only counts the slot's entries: no link, a bare table.
        local addBtn
        if not EllesmereUI._prebuilding then
            local ar, ag, ab = 1, 0.82, 0.30
            if EllesmereUI.GetAccentColor then ar, ag, ab = EllesmereUI.GetAccentColor() end
            addBtn = CreateFrame("Button", nil, frame)
            addBtn:SetHeight(22)
            addBtn:SetPoint("TOP", frame, "TOP", 0, sy - 17)
            addBtn:SetFrameLevel(frame:GetFrameLevel() + 2)
            local lbl = addBtn:CreateFontString(nil, "OVERLAY")
            local fp = (EllesmereUI.GetFontPath("unitFrames")) or "Fonts\\FRIZQT__.TTF"
            lbl:SetFont(fp, 16, "")
            lbl:SetPoint("CENTER", addBtn, "CENTER", 0, 0)
            lbl:SetText(EllesmereUI.L("Add Icon Effects Per-Filter"))
            lbl:SetTextColor(ar, ag, ab)
            lbl:SetAlpha(0.9)
            addBtn:SetWidth(lbl:GetStringWidth() + 8)
            addBtn:SetScript("OnEnter", function() lbl:SetAlpha(1) end)
            addBtn:SetScript("OnLeave", function() lbl:SetAlpha(0.9) end)
            addBtn:SetScript("OnClick", PabStep("Add Icon Effects Per-Filter", false, function()
                cfg.fxList = cfg.fxList or {}
                cfg.fxList[#cfg.fxList + 1] = { filters = {} }
                EllesmereUI:RefreshPage(true)
            end))
        end
        if resolve and EllesmereUI.CompareItems then
            local slot = {}
            if addBtn then
                slot = CreateFrame("Frame", nil, frame)
                slot:SetPoint("TOPLEFT", addBtn, "TOPLEFT", -36, 9)
                slot:SetPoint("BOTTOMRIGHT", addBtn, "BOTTOMRIGHT", 36, -9)
            end
            EllesmereUI.CompareItems(slot, "Add Icon Effects Per-Filter", function()
                local c, out = resolve(), {}
                local l = c and c.fxList or {}
                for i = n + 1, #l do
                    out[#out + 1] = { key = i, text = EllesmereUI.Lf("Icon Effects %1$d", i), value = l[i] }
                end
                return out
            end, function(i, e)
                -- an import appends the other profile's entry; undo removes it
                local c = resolve()
                if not c then return end
                c.fxList = c.fxList or {}
                if e then
                    if i == #c.fxList + 1 then c.fxList[i] = e end
                elseif c.fxList[i] then table.remove(c.fxList, i) end
            end, function(i)
                -- entries keep their number: the ones before it come first
                local c = resolve()
                if i > #(c and c.fxList or {}) + 1 then return "Import the entries before it first" end
            end)
        end
        sy = sy - 17 - 22 - 8
    end
    return sy
end

-------------------------------------------------------------------------------
--  Default bar detail (Buffs / Debuffs -- fixed identity, not deletable)
-------------------------------------------------------------------------------

-- W:DualRow/W:SectionHeader compute their internal label/control proportions assuming
-- a frame padded like a standard single-column options page (EllesmereUI.CONTENT_PAD
-- margins on both sides, typically 45px). PAB's two-pane layout only reserves 20px for
-- its detail pane (PABMP_BuildPage), so DualRow's internal math runs against a
-- narrower frame than it expects and rows overlap -- confirmed by screenshots where
-- the overlap persists regardless of which region (left/right) carries the extra
-- widgets. Verified fix, ported from RaidFrames' ns.DMP_BuildPage (the exact page the
-- reference screenshot came from): oversize the frame actually handed to DualRow by
-- `padDiff` on both sides, shift it left by `padDiff` so its effective left edge still
-- lines up with the visible 20px inset, and clip the overflow on an outer frame
-- (RaidFrames: "DualRow width compensated so rows align with the 20px PAD"). fix:
-- `clip` is now a real ScrollFrame (was a plain Frame with SetClipsChildren --
-- silently cropped any overflow with no way to reach it, a pre-existing gap that only
-- became visible once the new preview box pushed settings fields below the fold).
-- Callers MUST call FinalizeCompensatedBody(body, finalSy) once after building all
-- their fields, so the scroll child's real height (and therefore the scrollbar's
-- thumb/track visibility) reflects actual content instead of a guess. fix:
-- restructured to put the padDiff shift on `scroll` itself (matching RaidFrames'
-- ns.DMP_BuildPage settingsScroll line-for-line) instead of on `body` inside an
-- unshifted scroll. Both are mathematically equivalent for where DualRow/SectionHeader
-- content ends up (verified via /fstack + a full frame-tree dump: both put rows at
-- parentFrame_left + PAD) -- but there is a REAL ~30px visual difference in-game (PAB
-- ~50px, RaidFrames Debuff Manager ~20px) that this math could not explain and
-- multiple manual measurements confirmed. Rather than keep guessing why the two
-- structurally- different-but-equivalent approaches render differently, this mirrors
-- DM's approach exactly since that one is confirmed correct.
local function WrapCompensatedBody(parentFrame, topOffset)
    local contentPad = EllesmereUI.CONTENT_PAD or 45
    local PAD = 20 -- matches PABMP_BuildPage's own detail-pane inset
    local padDiff = contentPad - PAD
    local visibleW = parentFrame:GetWidth()

    local scroll = CreateFrame("ScrollFrame", nil, parentFrame)
    scroll:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", -padDiff, topOffset or 0)
    scroll:SetPoint("BOTTOMRIGHT", parentFrame, "BOTTOMRIGHT", padDiff, 0)
    scroll:SetFrameLevel(parentFrame:GetFrameLevel() + 1)
    scroll:SetClipsChildren(true)
    if EllesmereUI.ComparePreviewBand then EllesmereUI.ComparePreviewBand(scroll) end

    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(visibleW + padDiff * 2, 10) -- finalized by FinalizeCompensatedBody
    body._showRowDivider = true
    scroll:SetScrollChild(body)
    body._pabUpdateThumb = AttachEditorScroll(scroll, body, nil, padDiff + 2, true)

    -- Every WrapCompensatedBody call in this file immediately follows a
    -- PAB_BuildPreviewBox call on the same `parentFrame` (see the four BuildXDetail
    -- functions below) -- registering here, instead of at each call site, keeps the
    -- preview's live-resize wiring in one place. Reanchors this scroll frame's top edge
    -- whenever PAB_MaybeRefreshPreview resizes the preview box above it (Icons Per
    -- Row/Max Rows/Max Total/Icon Size/ Row Spacing change), so the settings area below
    -- never overlaps a grown box or leaves a stale gap under a shrunk one -- and
    -- refreshes the scrollbar thumb/track right after, since MaxScroll()/UpdateThumb
    -- read scroll:GetHeight() live and would otherwise stay stale (wrong thumb size, or
    -- a track that should now show/hide) until the next scroll interaction. Registered
    -- last (after body._pabUpdateThumb exists) so the closure can call it.
    if ns.PAB_SetPreviewResizeHandler then
        ns.PAB_SetPreviewResizeHandler(function(newTopOffset)
            scroll:ClearAllPoints()
            scroll:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", -padDiff, newTopOffset)
            scroll:SetPoint("BOTTOMRIGHT", parentFrame, "BOTTOMRIGHT", padDiff, 0)
            if body._pabUpdateThumb then body._pabUpdateThumb() end
            if EllesmereUI.ComparePreviewBand then EllesmereUI.ComparePreviewBand(scroll) end
        end)
    end

    return body
end

-- Sizes the scroll child to its real content height and refreshes the scrollbar's
-- thumb/track visibility. Call once, after all of a detail pane's fields have been
-- built into `body` and the final sy/by accumulator value is known.
local function FinalizeCompensatedBody(body, sy)
    body:SetHeight(max(10, math.abs(sy) + 20))
    if body._pabUpdateThumb then body._pabUpdateThumb() end
end

-- Settings-section header (Raid Frames Buff Manager parity): accent-colored title with
-- the gray parenthesized subtitle inline to its right, rendered INSIDE the compensated
-- settings body directly above the first section (ASSIGNED BUFFS/DEBUFFS, or CORE where
-- no assigned section exists). Bar renames go through EllesmereUI:RefreshPage(true),
-- which rebuilds this pane, so a plain SetText at build time is already live. Takes and
-- returns the body's running y like every section builder.
local function BuildBarTitle(frame, fontPath, name, subtitle, y)
    local pad = EllesmereUI.CONTENT_PAD or 45
    local title = frame:CreateFontString(nil, "OVERLAY")
    title:SetFont(fontPath, 18, "")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, y - 11)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    local ac = EllesmereUI.ELLESMERE_GREEN
    if ac then title:SetTextColor(ac.r, ac.g, ac.b)
    else title:SetTextColor(0.05, 0.82, 0.62) end
    title:SetText(name)
    local sub = frame:CreateFontString(nil, "OVERLAY")
    sub:SetFont(fontPath, 13, "")
    sub:SetPoint("LEFT", title, "RIGHT", 4, 0)
    sub:SetPoint("RIGHT", frame, "RIGHT", -pad, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    sub:SetTextColor(0.75, 0.75, 0.75, 0.65)
    sub:SetText("(" .. (subtitle or "") .. ")")
    return y - 11 - 18 - 5
end

local function BuildDefaultBarDetail(frame, fontPath, isBuff)
    local W = EllesmereUI.Widgets
    if not W then return end

    local s = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if not s then return end
    -- Defensive: the lane split + enable migration normally run in CreateBars,
    -- but make the page unable to write pre-migration data even if it is ever
    -- reachable without them.
    if ns.PAB_EnsureBarEnable then ns.PAB_EnsureBarEnable(s) end
    local cfg = isBuff and ns.PAB_DefaultBuffsCfg(s) or ns.PAB_DefaultDebuffsCfg(s)
    CmpBar.resolve = function()
        local s2 = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
        return s2 and (isBuff and ns.PAB_DefaultBuffsCfg(s2) or ns.PAB_DefaultDebuffsCfg(s2))
    end
    CmpBar.Rebind(function(c) cfg = c; s = ns.db.profile.playerAuraBars end)

    local function ApplyBar()
        if ns.PAB_Restyle then ns.PAB_Restyle() end
        if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(isBuff) end
    end

    local scrollTop = 0
    if ns.PAB_BuildPreviewBox then
        scrollTop = ns.PAB_BuildPreviewBox(frame, fontPath, 0, isBuff and "buff" or "debuff", "default", cfg)
    end
    local body = WrapCompensatedBody(frame, scrollTop)
    local sy = 0
    sy = BuildBarTitle(body, fontPath,
        isBuff and DefaultBuffBarName(cfg) or L("Debuffs"),
        L("Built-in bar. Cannot be deleted"), sy)

    if isBuff then
        sy = BuildAssignedBuffsFields(body, fontPath, sy, cfg, ApplyBar, true)
    else
        sy = BuildAssignedDebuffsFields(body, fontPath, sy, cfg, ApplyBar)
    end
    sy = BuildCoreFields(body, fontPath, sy, cfg, ApplyBar, isBuff)
    sy = BuildDisplayFields(body, fontPath, sy, cfg, ApplyBar, isBuff)
    sy = BuildVisibilityFields(body, fontPath, sy, cfg)
    if not isBuff then
        sy = BuildDispelColorFields(body, fontPath, sy, cfg, ApplyBar)
        sy = BuildFxEffects(body, sy, cfg, ApplyBar)
    end
    CmpBar.resolve = nil
    FinalizeCompensatedBody(body, sy)
end
-- Sidebar tile: the shared manager tile at this page's 58px height, with a
-- 14px pencil and a narrower text inset when there is no pill.
-- cmpKey: the bar's Compare Profiles key ("buff:default", "debuff:7").
local function BuildTile(parentFrame, y, opts)
    opts.height, opts.textRight = TILE_H, opts.showToggle and -52 or -16
    opts.editSize, opts.editSnap = 14, true
    local h, tile = EllesmereUI.BuildManagerTile(parentFrame, y, opts)
    if opts.cmpKey and EllesmereUI.CompareTile then
        EllesmereUI.CompareTile(tile, "EllesmereUIUnitFrames", "Player Aura Bars", opts.cmpKey)
    end
    return h, tile
end

-- Sidebar "Add New" button (Raid Frames Buff Manager parity: solid green
-- accent button, 60% of the sidebar width, centered; background brightens
-- from 0.8 to full alpha on hover).
local function AddNewButton(parentFrame, y, width, label, onClick)
    local btnW = floor(width * 0.6)
    local addBtn = CreateFrame("Button", nil, parentFrame)
    addBtn:SetSize(btnW, 30)
    addBtn:SetPoint("TOP", parentFrame, "TOPLEFT", floor(width / 2), y - 10)
    addBtn:SetFrameLevel(parentFrame:GetFrameLevel() + 1)
    local accentColor = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
    local addBg = addBtn:CreateTexture(nil, "BACKGROUND")
    addBg:SetAllPoints()
    addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    EllesmereUI.RoundBody(addBtn, addBg)
    local lbl = addBtn:CreateFontString(nil, "OVERLAY")
    -- Drop shadow via the shadow FontObject, primed BEFORE SetFont
    -- (SetShadowOffset alone does not render). Module font, same as the
    -- sibling managers' Add New labels.
    EllesmereUI.PrimeFontShadow(lbl, true)
    lbl:SetFont((EllesmereUI.GetFontPath("unitFrames")) or "Fonts\\FRIZQT__.TTF", 12, "")
    lbl:SetTextColor(1, 1, 1)
    lbl:SetPoint("CENTER")
    lbl:SetText(label)
    EllesmereUI.DimInPreview(addBtn)
    addBtn:SetScript("OnEnter", function()
        addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1)
    end)
    addBtn:SetScript("OnLeave", function()
        addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
    end)
    addBtn:SetScript("OnClick", onClick)
    return 50
end

-------------------------------------------------------------------------------
--  Custom Buff Bar detail pane
--  Shares BuildAssignedBuffsFields/BuildCoreFields/BuildDisplayFields with
--  the default Buffs bar -- same cfg shape (filters/spells), same fields.
-------------------------------------------------------------------------------

local function Apply(isBuff, barId)
    if isBuff then
        if ns.PAB_ReloadCustomBuffBar then ns.PAB_ReloadCustomBuffBar(barId) end
    else
        if ns.PAB_ReloadCustomDebuffBar then ns.PAB_ReloadCustomDebuffBar(barId) end
    end
end

-- Undo: a sidebar action (add, delete, copy, toggle, rename) is one step over
-- the bar store and the Unlock Mode links a delete prunes; undo and redo
-- reload every bar. The id counter stays out (ids are never reused).
-- PabStep(label, tag, fn) returns fn wrapped in that step.
PabStep = EllesmereUI._UndoAction(function() return ns._pabRoot end,
    EllesmereUI._UndoUnlockRoot(function()
        local p = ns.db and ns.db.profile
        return p and p.playerAuraBars
    end),
    function()
        if ns.PAB_ReloadAllCustomBars then ns.PAB_ReloadAllCustomBars() end
        if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(true); ns.PAB_ApplyLiveConfig(false) end
        if ns.PAB_RegisterUnlock then ns.PAB_RegisterUnlock() end
    end,
    { nextBarId = true })

-- Title bar: bar.name (falls back to the placeholder used at creation) +
-- a static subtitle, same TOPLEFT title/BOTTOMLEFT desc metrics as
-- BuildDefaultBarDetail's "Buffs"/"Built-in bar. Cannot be deleted."
-- header, so both default and custom bar detail panes look consistent.
-- Naming itself is handled exclusively through the sidebar now -- the
local function BuildBuffBarDetail(frame, fontPath, bar)
    local W = EllesmereUI.Widgets
    if not W then return end
    -- Defensive lane split + enable migration, same as BuildDefaultBarDetail.
    local sPAB = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if sPAB and ns.PAB_EnsureBarEnable then ns.PAB_EnsureBarEnable(sPAB) end
    local function ApplyBar() Apply(true, bar.id) end
    local barId = bar.id
    CmpBar.resolve = function() return ns.PAB_GetCustomBuffBar and ns.PAB_GetCustomBuffBar(barId) end
    CmpBar.Rebind(function(c) bar = c end)

    local scrollTop = 0
    if ns.PAB_BuildPreviewBox then
        scrollTop = ns.PAB_BuildPreviewBox(frame, fontPath, 0, "buff", bar.id, bar)
    end
    local body = WrapCompensatedBody(frame, scrollTop)
    local by = 0
    by = BuildBarTitle(body, fontPath, L(bar.name or "Buff Bar"), L("Custom buff bar"), by)
    by = BuildAssignedBuffsFields(body, fontPath, by, bar, ApplyBar)
    by = BuildCoreFields(body, fontPath, by, bar, ApplyBar, true)
    by = BuildDisplayFields(body, fontPath, by, bar, ApplyBar, true)
    by = BuildVisibilityFields(body, fontPath, by, bar)
    CmpBar.resolve = nil
    FinalizeCompensatedBody(body, by)
end

-------------------------------------------------------------------------------
--  Custom Debuff Bar detail pane -- category/class-token based, no SpellID
-- popup (by design: debuffs stay category-based, same as
--  RaidFrames).
-------------------------------------------------------------------------------

local function BuildDebuffBarDetail(frame, fontPath, bar)
    local W = EllesmereUI.Widgets
    if not W then return end
    -- Defensive lane split + enable migration, same as BuildDefaultBarDetail.
    local sPAB = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if sPAB and ns.PAB_EnsureBarEnable then ns.PAB_EnsureBarEnable(sPAB) end
    local function ApplyBar() Apply(false, bar.id) end
    local barId = bar.id
    CmpBar.resolve = function() return ns.PAB_GetCustomDebuffBar and ns.PAB_GetCustomDebuffBar(barId) end
    CmpBar.Rebind(function(c) bar = c end)

    local scrollTop = 0
    if ns.PAB_BuildPreviewBox then
        scrollTop = ns.PAB_BuildPreviewBox(frame, fontPath, 0, "debuff", bar.id, bar)
    end
    local body = WrapCompensatedBody(frame, scrollTop)
    local by = 0
    by = BuildBarTitle(body, fontPath, L(bar.name or "Debuff Bar"), L("Custom debuff bar"), by)
    by = BuildAssignedDebuffsFields(body, fontPath, by, bar, ApplyBar)
    by = BuildCoreFields(body, fontPath, by, bar, ApplyBar, false)
    by = BuildDisplayFields(body, fontPath, by, bar, ApplyBar, false)
    by = BuildVisibilityFields(body, fontPath, by, bar)
    by = BuildDispelColorFields(body, fontPath, by, bar, ApplyBar)
    by = BuildFxEffects(body, by, bar, ApplyBar)
    CmpBar.resolve = nil
    FinalizeCompensatedBody(body, by)
end

-------------------------------------------------------------------------------
--  Filter Editor modal -- 1:1 structural port of ns.BMP_ShowFilterEditor
--  (EUI_RaidFrames_ManagerPages.lua): same dimmer+popup+sidebar+detail
--  shape, same smooth-scroll+thumb, same icon-based sidebar rename/delete,
--  same Search Spells dropdown + Add Spell ID button layout, same class-
--  grouped checkbox-style spell list, same Selected/Presets Extra Spells
--  grouping. Two things differ from a byte-identical port:
--    * ns.PAB_AllPresetSpells() (the universe both Search Spells and Extra
--      Spells' Presets group draw from) is built from BM2_FILTER_SEED, not
--      from a live BM2_DEFAULT_FILTER_SPELLS reference -- same content,
--      just PAB's own copy (see that seed table's doc comment for why).
--    * No preset/custom distinction at the SPELL level -- filters
--      themselves ARE protected once imported (f.preset, see PAB_Filters'
--      doc comment), but every spell row within a filter stays equally
--      editable, unlike BM2 which only shows the delete-X on "custom"
--      (non-curated) spells.
--    * Own-only tracking (ind.ownFilters/ownExtras) -- explicitly out of
--      scope for this pass, matches PAB_ResolveSpells' doc comment.
--  Class grouping/coloring uses ns.PAB_SPELL_CLASS_HINTS (display-only,
--  extracted from the same BM2 source data as the seed filters) --
--  spells with no hint land in "Custom", exactly like BM2's own spells
--  with no curated class land in its Custom group.
-------------------------------------------------------------------------------

local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "MONK", "DRUID",
    "DEMONHUNTER", "EVOKER" }

-- Editor scroll (manager-page style bar). Returns UpdateThumb and SetScrollTo(v).
-- rightInset (default 2): only WrapCompensatedBody passes more, since its scroll
-- extends padDiff (~25px) past the pane's visible right edge. panelWheel: a pane
-- inside the options panel (Shift + wheel scales the panel), not a popup editor.
AttachEditorScroll = function(scroll, child, onScroll, rightInset, panelWheel)
    return EllesmereUI.AttachSmoothScrollbar(scroll, {
        step = 60, thumbMin = 20, rightInset = rightInset, topInset = 2, level = 5,
        trackAlpha = 0.05, thumbAlpha = 0.22, child = child, onScroll = onScroll,
        panelWheel = panelWheel })
end

-- One open of the editor: the filters Add Filter made during it, and the
-- opener's onClose(ids), handed the ones that still exist when the editor is
-- closed (X, Escape, a click outside). Rebuilds keep it; a new open replaces it.
local pabEditorSession
-- Set by a filter edit in the open editor until its close reloads the player
-- unit frame for it.
local pabFiltersChanged
local BuildFilterEditor
local CloseFilterEditor -- the shown editor's CloseEditor

-- onClose: optional; the Filters dropdowns pass one that applies the new
-- filters to their bar.
function ns.PABMP_ShowFilterEditor(onClose)
    pabEditorSession = { onClose = onClose, created = {} }
    BuildFilterEditor()
end

BuildFilterEditor = function()
    -- A name or confirm popup of the editor outlives the options window; its
    -- answer still applies, but never brings the editor back without it.
    if not EllesmereUI:IsShown() then return end
    -- A shown editor is not hidden here: PoolKept below dresses the same
    -- window again, and its reset hides it first (its OnHide hooks run with
    -- the old scripts) and notes the control under a still cursor for the
    -- pool's hover replay. A window the pool cannot reset is hidden as the
    -- pool replaces it.
    ns._pabFilterEditor = nil
    local filters = SortFiltersCanonical((ns.PAB_Filters and ns.PAB_Filters()) or {})
    local fontPath = (EllesmereUI.GetFontPath("unitFrames")) or "Fonts\\FRIZQT__.TTF"
    local ar, ag, ab = 1, 0.82, 0.30
    if EllesmereUI.GetAccentColor then ar, ag, ab = EllesmereUI.GetAccentColor() end
    local eg = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
    local MEDIA_FE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"

    local POPUP_W, POPUP_H, SIDE_W = 620, 520, 180

    -- One editor for the session: every open and every Rebuild() dresses the
    -- same dimmer again, and the frames below it come back from the pool.
    local dimmer = PoolKept(ns, "pabFilterEditor", "Frame", UIParent)
    -- The one way the editor closes. Its OnHide also runs on every Rebuild
    -- (the pool hides the window before dressing it again), so the session
    -- ends here, not there.
    local function CloseEditor()
        dimmer:Hide()
        ns._pabFilterEditor = nil
        local s = pabEditorSession
        pabEditorSession = nil
        -- The player frame's Buff Filter reads the same filters through the
        -- Unit Frames reload: one pass per close, not one per click.
        if pabFiltersChanged then
            pabFiltersChanged = nil
            if _G._EUF_ReloadFrames then _G._EUF_ReloadFrames() end
        end
        if not (s and s.onClose) then return end
        -- Called on every close, with no ids too: a delete or a rename also
        -- changes the opener's list.
        local ids = {}
        for i = 1, #s.created do
            local id = s.created[i]
            if ns.PAB_GetFilter and ns.PAB_GetFilter(id) then ids[#ids + 1] = id end
        end
        s.onClose(ids)
    end
    CloseFilterEditor = CloseEditor
    dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    dimmer:SetScript("OnMouseDown", CloseEditor)
    local dimTex = EllesmereUI.SolidTex(dimmer, "BACKGROUND", 0, 0, 0, 0.25); dimTex:SetAllPoints()
    ns._pabFilterEditor = dimmer
    EllesmereUI._ModalPopup(dimmer)

    local popup = CreateFrame("Frame", nil, dimmer)
    popup:SetSize(POPUP_W, POPUP_H)
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    popup:EnableMouse(true)
    local popBg = EllesmereUI.SolidTex(popup, "BACKGROUND", 0.077, 0.068, 0.058, 1); popBg:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, popBg)
    if EllesmereUI.GetPopupScale then popup:SetScale(EllesmereUI.GetPopupScale()) end

    local title = EllesmereUI.MakeFont(popup, 16, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -18)
    title:SetText(L("Edit Filters"))

    do
        local close = CreateFrame("Button", nil, popup)
        close:SetSize(19, 19)
        close:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -13, -8)
        close:SetFrameLevel(popup:GetFrameLevel() + 5)
        local closeIcon = close:CreateTexture(nil, "ARTWORK")
        closeIcon:SetAllPoints()
        closeIcon:SetTexture(MEDIA_FE .. "eui-close.png")
        closeIcon:SetAlpha(0.40)
        closeIcon:SetSnapToPixelGrid(false)
        closeIcon:SetTexelSnappingBias(0)
        close:SetScript("OnEnter", function() closeIcon:SetAlpha(0.50) end)
        close:SetScript("OnLeave", function() closeIcon:SetAlpha(0.40) end)
        close:SetScript("OnClick", CloseEditor)
    end

    -- Escape closes the editor alone: the key is swallowed here, so it never
    -- reaches the Escape proxy that would close the options window too.
    -- SetPropagateKeyboardInput is protected in combat, so the editor takes
    -- the keyboard only when built out of combat and stands aside in it. The
    -- capture is a frame of its own, owned by the popup outside its child
    -- list: a dress in combat cannot clear keyboard flags, so it leaves only
    -- that frame for the next dress out of combat, never the popup.
    if not InCombatLockdown() then
        local keys = PoolOwned(popup, "keys", "Frame", popup)
        keys:SetAllPoints(popup)
        keys:EnableKeyboard(true)
        keys:SetPropagateKeyboardInput(true)
        keys:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown() then return end
            self:SetPropagateKeyboardInput(key ~= "ESCAPE")
            if key == "ESCAPE" then CloseEditor() end
        end)
    end

    if pabFilterSel then
        local ok = false
        for i = 1, #filters do if filters[i].id == pabFilterSel then ok = true end end
        if not ok then pabFilterSel = nil end
    end
    if not pabFilterSel and filters[1] then pabFilterSel = filters[1].id end

    -- Compare Profiles counts a filter's name and spells
    local function Rebuild()
        BuildFilterEditor()
        if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
    end
    local function ApplyAll()
        -- A popup of the editor may answer after the close: no close follows
        -- that one, so it reloads the player unit frame itself.
        if ns._pabFilterEditor then
            pabFiltersChanged = true
        elseif _G._EUF_ReloadFrames then
            _G._EUF_ReloadFrames()
        end
        if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(true) end
        -- Every custom bar, editing-spec buckets included: a filter edit
        -- changes any bar assigned to it, whichever bucket owns the bar.
        if ns.PAB_ReloadAllCustomBars then ns.PAB_ReloadAllCustomBars() end
        if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
    end
    local function EditorInput(opts)
        EllesmereUI:ShowInputPopup(opts)
        local d = _G.EUIInputDimmer
        if d and ns._pabFilterEditor then
            d:SetFrameLevel(popup:GetFrameLevel() + 40)
            local p = _G.EUIInputPopup
            if p then p:SetFrameLevel(d:GetFrameLevel() + 10) end
        end
    end

    -- RIGHT: filter list.
    local side = CreateFrame("Frame", nil, popup)
    side:SetWidth(SIDE_W)
    side:SetPoint("TOPRIGHT", popup, "TOPRIGHT", 0, -44)
    side:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", 0, 0)
    side:SetFrameLevel(popup:GetFrameLevel() + 1)
    local sideBg = EllesmereUI.SolidTex(side, "BACKGROUND", 0, 0, 0, 0.35); sideBg:SetAllPoints()
    -- Flush with the popup's bottom-right corner: same shape, rows clipped to it.
    EllesmereUI.MakeRoundedBorder(side, 1, 1, 1, 0.10, sideBg, nil, true)

    local sideScroll = CreateFrame("ScrollFrame", nil, side)
    sideScroll:SetPoint("TOPLEFT", side, "TOPLEFT", 1, -1)
    sideScroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -1, 1)
    sideScroll:SetFrameLevel(side:GetFrameLevel() + 1)
    local sideChild = CreateFrame("Frame", nil, sideScroll)
    sideChild:SetWidth(SIDE_W - 2)
    sideScroll:SetScrollChild(sideChild)

    local fy = -4
    for i = 1, #filters do
        local f = filters[i]
        local isSel = (pabFilterSel == f.id)
        local frow = CreateFrame("Button", nil, sideChild)
        frow:SetHeight(26)
        frow:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 0, fy)
        frow:SetPoint("TOPRIGHT", sideChild, "TOPRIGHT", 0, fy)
        frow:SetFrameLevel(sideChild:GetFrameLevel() + 1)
        local rbg = frow:CreateTexture(nil, "BACKGROUND")
        rbg:SetAllPoints(); rbg:SetColorTexture(1, 1, 1, isSel and 0.07 or 0)
        local rl = EllesmereUI.MakeFont(frow, 12, nil, 1, 1, 1)
        rl:SetAlpha(isSel and 0.95 or 0.6)
        rl:SetPoint("LEFT", frow, "LEFT", 10, 0)
        rl:SetPoint("RIGHT", frow, "RIGHT", f.preset and -8 or -42, 0)
        rl:SetJustifyH("LEFT"); rl:SetWordWrap(false)
        rl:SetText(L(f.name))
        if isSel then
            local accent = frow:CreateTexture(nil, "ARTWORK", nil, 2)
            accent:SetSize(2, 26)
            accent:SetPoint("TOPLEFT", frow, "TOPLEFT", 0, 0)
            accent:SetColorTexture(eg.r, eg.g, eg.b, 0.9)
        end
        frow:SetScript("OnEnter", function() if not isSel then rbg:SetColorTexture(1, 1, 1, 0.04) end end)
        frow:SetScript("OnLeave", function() rbg:SetColorTexture(1, 1, 1, isSel and 0.07 or 0) end)
        frow:SetScript("OnClick", function()
            pabFilterSel = f.id
            pabFilterScrollPos = 0
            Rebuild()
        end)

        -- Imported Buff Manager presets (f.preset = true) are protected --
        -- not renameable/deletable, matching BM2's own `if not f.preset`
        -- guard exactly. User-created filters keep both icons.
        if not f.preset then
            local del = CreateFrame("Button", nil, frow)
            del:SetSize(14, 14)
            del:SetPoint("RIGHT", frow, "RIGHT", -6, 0)
            del:SetFrameLevel(frow:GetFrameLevel() + 1)
            del:SetAlpha(0.5)
            local dx = del:CreateTexture(nil, "OVERLAY")
            dx:SetAllPoints()
            if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
            dx:SetTexture(MEDIA_FE .. "eui-close.png")
            del:SetScript("OnEnter", function(self) self:SetAlpha(0.9); EllesmereUI.ShowWidgetTooltip(self, L("Delete")) end)
            del:SetScript("OnLeave", function(self) self:SetAlpha(0.5); EllesmereUI.HideWidgetTooltip() end)
            del:SetScript("OnClick", function()
                EllesmereUI:ShowConfirmPopup({
                    title = L("Delete Filter"),
                    message = L("Delete this filter? It is removed from every bar using it."),
                    confirmText = L("Delete"), cancelText = L("Cancel"),
                    onConfirm = function()
                        ns.PAB_DeleteFilter(f.id)
                        ApplyAll()
                        Rebuild()
                        -- Writes into every bar, outside any step: undo stops here.
                        -- The page's root is parked once the window closed under the popup.
                        EllesmereUI._UndoBarrier(ns._pabRoot or _G.EllesmereUIFrame)
                    end,
                })
            end)

            local edit = CreateFrame("Button", nil, frow)
            edit:SetSize(14, 14)
            edit:SetPoint("RIGHT", del, "LEFT", -4, 0)
            edit:SetFrameLevel(frow:GetFrameLevel() + 1)
            edit:SetAlpha(0.5)
            local ex = edit:CreateTexture(nil, "OVERLAY")
            ex:SetAllPoints()
            if ex.SetSnapToPixelGrid then ex:SetSnapToPixelGrid(false); ex:SetTexelSnappingBias(0) end
            ex:SetTexture(MEDIA_FE .. "eui-edit.png")
            edit:SetScript("OnEnter", function(self) self:SetAlpha(0.9); EllesmereUI.ShowWidgetTooltip(self, L("Edit")) end)
            edit:SetScript("OnLeave", function(self) self:SetAlpha(0.5); EllesmereUI.HideWidgetTooltip() end)
            edit:SetScript("OnClick", function()
                EditorInput({
                    title = L("Rename Filter"), placeholder = L(f.name),
                    confirmText = L("Rename"), cancelText = L("Cancel"),
                    onConfirm = function(text) ns.PAB_RenameFilter(f.id, text); Rebuild() end,
                })
            end)
        end
        fy = fy - 27
    end
    local addFilterBtn = EllesmereUI.BuildPopupButton(sideChild, SIDE_W - 16, 26, "Add Filter", function()
        EditorInput({
            title = L("Add Filter"), message = L("Name the new filter."),
            confirmText = L("Add"), cancelText = L("Cancel"),
            onConfirm = function(text)
                local f = ns.PAB_AddFilter((text and text ~= "" and text) or L("New Filter"))
                if f then
                    pabFilterSel = f.id
                    local s = pabEditorSession
                    if s then s.created[#s.created + 1] = f.id end
                end
                Rebuild()
            end,
        })
    end)
    addFilterBtn:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 8, fy - 8)
    local sideBottom = fy - 8 - 26
    -- One-time copy of the Raid Frames Buff Manager filter library into this
    -- registry (same-named filters replaced, missing ones created; see
    -- PAB_CopyBM2FiltersIn). Hidden while that module is disabled.
    if EllesmereUI._BM2FilterBridge then
        local copyBtn = EllesmereUI.BuildPopupButton(sideChild, SIDE_W - 16, 26, L("Copy Raid & Party Filters"), function()
            EllesmereUI:ShowConfirmPopup({
                title = L("Copy Raid & Party Filters"),
                message = L("One-time copy of the Raid & Party Frames Buff Manager filters into these filters. Same-named filters are OVERWRITTEN; the two lists stay separate afterwards."),
                confirmText = L("Copy"),
                cancelText = L("Cancel"),
                typeToConfirm = "Confirm",
                onConfirm = function()
                    if ns.PAB_CopyBM2FiltersIn and ns.PAB_CopyBM2FiltersIn() then
                        ApplyAll()
                        Rebuild()
                    end
                end,
            })
        end)
        copyBtn:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 8, sideBottom - 6)
        sideBottom = sideBottom - 6 - 26
    end
    sideChild:SetHeight(math.abs(sideBottom) + 8)
    local updSideThumb = AttachEditorScroll(sideScroll, sideChild)
    updSideThumb()

    -- LEFT: selected filter detail.
    local sel
    for i = 1, #filters do if filters[i].id == pabFilterSel then sel = filters[i] end end
    if not sel then return end

    local left = CreateFrame("Frame", nil, popup)
    left:SetPoint("TOPLEFT", popup, "TOPLEFT", 16, -44)
    left:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -(SIDE_W + 12), 12)
    left:SetFrameLevel(popup:GetFrameLevel() + 1)

    local nm = EllesmereUI.MakeFont(left, 13, nil, 1, 1, 1)
    nm:SetAlpha(0.9)
    nm:SetPoint("TOPLEFT", left, "TOPLEFT", 2, -2)
    nm:SetText(L(sel.name))
    if not sel.preset then
        local ren = CreateFrame("Button", nil, left)
        ren:SetSize(54, 16)
        ren:SetPoint("LEFT", nm, "RIGHT", 10, 0)
        ren:SetFrameLevel(left:GetFrameLevel() + 2)
        local rl = EllesmereUI.MakeFont(ren, 11, nil, ar, ag, ab)
        rl:SetAlpha(0.9)
        rl:SetPoint("LEFT")
        rl:SetText(L("Rename"))
        ren:SetScript("OnEnter", function() rl:SetAlpha(1) end)
        ren:SetScript("OnLeave", function() rl:SetAlpha(0.9) end)
        ren:SetScript("OnClick", function()
            EditorInput({
                title = L("Rename Filter"), placeholder = L(sel.name),
                confirmText = L("Rename"), cancelText = L("Cancel"),
                onConfirm = function(text) ns.PAB_RenameFilter(sel.id, text); Rebuild() end,
            })
        end)
    end

    -- Search Spells: same curated (deduped) universe as the Extra Spells
    -- dropdown, matching BM2's own search exactly (BM2's comment:
    -- "identical list to the Extra Spells dropdown").
    local searchDD = EllesmereUI.BuildVisOptsCBDropdown(
        left, 170, left:GetFrameLevel() + 5,
        function()
            local universe = DedupedPresetSpellUniverse()
            local out = {}
            for i = 1, #universe do
                local id = universe[i]
                -- An id kept only for the other client is not on the filter here.
                if sel.spells[id] == nil or ns.PAB_OtherClientSpell(sel, id) then
                    local nm2 = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
                    out[#out + 1] = {
                        key = id, label = nm2 or tostring(id), noCheck = true,
                        icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id),
                    }
                end
            end
            table.sort(out, function(a, b) return tostring(a.label or a.key) < tostring(b.label or b.key) end)
            return out
        end,
        function() return false end,
        function(k, v)
            if v and ns.PAB_AddSpellToFilter and ns.PAB_AddSpellToFilter(sel.id, k) then
                ApplyAll()
                Rebuild()
            end
        end,
        nil, 10, true, nil, nil, { undoDeep = function() return ns.PAB_GetFilter and ns.PAB_GetFilter(sel.id) end, undoAfter = function() ApplyAll() Rebuild() end })
    searchDD:ClearAllPoints()
    searchDD:SetPoint("TOPLEFT", left, "TOPLEFT", 2, -23)
    for _, r in ipairs({ searchDD:GetRegions() }) do
        if r.SetText and r.GetText then
            r:SetText(L("Search Spells"))
            break
        end
    end

    local addSpellBtn = EllesmereUI.BuildPopupButton(left, 110, 24, "Add Spell ID", function()
        EditorInput({
            title = L("Add Spell ID"), message = L("Enter the spell ID to add to this filter."),
            confirmText = L("Add"), cancelText = L("Cancel"),
            onConfirm = function(text)
                local id = tonumber(text or "")
                if id and ns.PAB_AddSpellToFilter(sel.id, id) then
                    ApplyAll()
                    Rebuild()
                end
            end,
        })
    end)
    addSpellBtn:SetPoint("LEFT", searchDD, "RIGHT", 8, 0)

    -- Spell checkbox list: mirrors the checkbox-dropdown widget's visuals exactly (16px
    -- box, accent fill inset 2, hover wash), grouped by class (via
    -- PAB_SPELL_CLASS_HINTS) with a Custom group for anything without a hint.
    local scroll = CreateFrame("ScrollFrame", nil, left)
    scroll:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -58)
    scroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(POPUP_W - SIDE_W - 40)
    scroll:SetScrollChild(child)
    local _updSpellThumb, setSpellScroll = AttachEditorScroll(scroll, child,
        function(v) pabFilterScrollPos = v end)

    local function NameOf(id)
        return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or tostring(id)
    end

    -- Display-only dedup by name, same reasoning/pattern as DedupedPresetSpellUniverse:
    -- sel.spells legitimately contains both a primary spellID and its rank/talent
    -- `alts` as separate keys (BM2_ FILTER_SEED already flattens alts in -- see that
    -- table's own doc comment), which BM2's own checkbox list never shows as separate
    -- rows (it only iterates primary keys). Without this, curated filters like "Raid
    -- CDs" show the same buff (e.g. Rallying Cry) twice. First (lowest) spellID per
    -- name wins and keeps its row -- ids are visited in sorted order (pairs() has no
    -- defined order) so the winner is deterministic across rebuilds. ResolveSpells
    -- still unions every enabled id in sel.spells regardless of which one has a visible
    -- checkbox, so this changes nothing about which auras get tracked -- only which row
    -- the user toggles them from.
    local hints = ns.PAB_SPELL_CLASS_HINTS or {}
    local allIds = {}
    for id in pairs(sel.spells) do
        -- Ids kept only for the other client (ns.PAB_OtherClientSpell) get no row.
        if not ns.PAB_OtherClientSpell(sel, id) then allIds[#allIds + 1] = id end
    end
    table.sort(allIds)
    local byClass, customList = {}, {}
    local seenNames = {}
    for i = 1, #allIds do
        local id = allIds[i]
        local dedupKey = NameOf(id)
        if not seenNames[dedupKey] then
            seenNames[dedupKey] = true
            local cls = hints[id]
            if cls then
                byClass[cls] = byClass[cls] or {}
                table.insert(byClass[cls], id)
            else
                table.insert(customList, id)
            end
        end
    end
    local function ByName(a, b)
        local na, nb = NameOf(a), NameOf(b)
        if na == nb then return a < b end
        return na < nb
    end
    for _, list in pairs(byClass) do table.sort(list, ByName) end
    table.sort(customList, ByName)

    local cy = 0
    local function SpellRow(id, classColor)
        local srow = CreateFrame("Button", nil, child)
        srow:SetHeight(24)
        srow:SetPoint("TOPLEFT", child, "TOPLEFT", 2, cy)
        srow:SetPoint("TOPRIGHT", child, "TOPRIGHT", -2, cy)
        srow:SetFrameLevel(child:GetFrameLevel() + 1)
        local hl = srow:CreateTexture(nil, "ARTWORK")
        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0)
        local box = CreateFrame("Frame", nil, srow)
        box:SetSize(16, 16)
        box:SetPoint("LEFT", srow, "LEFT", 6, 0)
        local boxBg = box:CreateTexture(nil, "BACKGROUND")
        boxBg:SetAllPoints(); boxBg:SetColorTexture(0.114, 0.106, 0.099, 1)
        local boxBrd = EllesmereUI.MakeRoundedBorder(box, 0.4, 0.4, 0.4, 0.6, boxBg)
        local chk = box:CreateTexture(nil, "ARTWORK")
        chk:SetPoint("TOPLEFT", box, "TOPLEFT", 2, -2)
        chk:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -2, 2)
        chk:SetColorTexture(eg.r, eg.g, eg.b, 1)
        EllesmereUI.RoundBody(box, chk, 2)
        local on = sel.spells[id] and true or false
        local ico = srow:CreateTexture(nil, "ARTWORK")
        EllesmereUI.SkipListClip(ico)
        ico:SetSize(22, 22)
        ico:SetPoint("LEFT", box, "RIGHT", 6, 0)
        local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
        if tex then ico:SetTexture(tex) end
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        local lr, lg2, lb2 = 1, 1, 1
        if classColor then lr, lg2, lb2 = classColor.r, classColor.g, classColor.b end
        local lbl = EllesmereUI.MakeFont(srow, 13, nil, lr, lg2, lb2)
        lbl:SetPoint("LEFT", ico, "RIGHT", 6, 0)
        lbl:SetPoint("RIGHT", srow, "RIGHT", -24, 0) -- every PAB row is deletable, always reserve the X's space
        lbl:SetJustifyH("LEFT"); lbl:SetWordWrap(false)
        lbl:SetText(name or ("Spell " .. tostring(id)))
        local function UpdateRow()
            on = sel.spells[id] and true or false
            if on then
                chk:Show()
                if boxBrd and boxBrd.SetColor then boxBrd:SetColor(eg.r, eg.g, eg.b, 0.8) end
            else
                chk:Hide()
                if boxBrd and boxBrd.SetColor then boxBrd:SetColor(0.4, 0.4, 0.4, 0.6) end
            end
            lbl:SetAlpha(on and 0.9 or 0.45)
            ico:SetAlpha(on and 1 or 0.45)
            ico:SetDesaturated(not on)
        end
        UpdateRow()
        srow:SetScript("OnEnter", function() hl:SetColorTexture(1, 1, 1, 0.04) end)
        srow:SetScript("OnLeave", function() hl:SetColorTexture(1, 1, 1, 0) end)
        srow:SetScript("OnClick", function()
            ns.PAB_SetSpellState(sel.id, id, not on)
            ApplyAll()
            UpdateRow()
        end)
        local del = CreateFrame("Button", nil, srow)
        del:SetSize(14, 14)
        del:SetPoint("RIGHT", srow, "RIGHT", -6, 0)
        del:SetFrameLevel(srow:GetFrameLevel() + 1)
        del:SetAlpha(0.5)
        local dx = del:CreateTexture(nil, "OVERLAY")
        dx:SetAllPoints()
        if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
        dx:SetTexture(MEDIA_FE .. "eui-close.png")
        del:SetScript("OnEnter", function(self) self:SetAlpha(0.9) end)
        del:SetScript("OnLeave", function(self) self:SetAlpha(0.5) end)
        del:SetScript("OnClick", function()
            ns.PAB_SetSpellState(sel.id, id, nil)
            ApplyAll()
            Rebuild()
        end)
        cy = cy - 29
    end
    local function GroupHeader(text)
        local hdr = EllesmereUI.MakeFont(child, 14, nil, 0.5, 0.5, 0.5)
        hdr:SetPoint("TOPLEFT", child, "TOPLEFT", 2, cy - 10)
        hdr:SetText(text)
        local line = child:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        line:SetPoint("LEFT", hdr, "RIGHT", 6, 0)
        line:SetPoint("RIGHT", child, "RIGHT", -10, 0)
        line:SetColorTexture(0.3, 0.3, 0.3, 0.5)
        cy = cy - 30
    end
    if #customList > 0 then
        GroupHeader(L("Custom"))
        for i = 1, #customList do SpellRow(customList[i]) end
    end
    for c = 1, #CLASS_ORDER do
        local cls = CLASS_ORDER[c]
        local list = byClass[cls]
        if list and #list > 0 then
            local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
            local cname = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls
            GroupHeader(cc and ("|c" .. cc.colorStr .. cname .. "|r") or cname)
            for i = 1, #list do SpellRow(list[i], cc) end
        end
    end
    if cy == 0 then
        local empty = EllesmereUI.MakeFont(child, 12, nil, 1, 1, 1)
        empty:SetAlpha(0.4)
        empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -6)
        empty:SetText(L("No spells yet. Add spell IDs above."))
        cy = -30
    end
    child:SetHeight(math.abs(cy) + 10)

    setSpellScroll(pabFilterScrollPos or 0)
end

-------------------------------------------------------------------------------
--  "Add New" popup -- small Name-only popup shown below the Add Buff Bar /
--  Add Debuff Bar button, mirrors RaidFrames' DebuffManager "Add New"
--  popup chrome (dark fill + border, POPUP_PAD/ROW_H metrics, accent
--  Create button, auto-close on outside click, EUI_RaidFrames_ManagerPages
--  .lua ~line 2244) -- simplified to a single Name field since PAB custom
--  bars don't need a type/filter picker at creation time (everything else
--  is editable afterward in the detail pane, unlike DM's tiles). One
--  shared popup instance toggled/repurposed for both buff and debuff
--  creation via `kind`, same as DM's single ns._dmAddPopup.
-------------------------------------------------------------------------------

local pabAddPopup

local function ShowAddBarPopup(anchorBtn, kind, fontPath)
    if pabAddPopup and pabAddPopup:IsShown() and pabAddPopup._kind == kind then
        pabAddPopup:Hide()
        return
    end

    if not pabAddPopup then
        local POPUP_W, POPUP_PAD, ROW_H, LABEL_H, LBL_GAP, GAP = 220, 10, 30, 14, 4, 10
        local popup = CreateFrame("Frame", nil, UIParent)
        popup:Hide()  -- start hidden so Show() triggers OnShow
        popup:SetFrameStrata("DIALOG")
        popup:SetFrameLevel(200)
        popup:SetSize(POPUP_W, POPUP_PAD + LABEL_H + LBL_GAP + ROW_H + GAP + ROW_H + POPUP_PAD)
        popup:EnableMouse(true)
        popup:SetClampedToScreen(true)

        local bg = popup:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
        EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, bg)

        -- Auto-close on outside click, same pattern as DM's Add New popup.
        popup:SetScript("OnShow", function(p2)
            p2:SetScript("OnUpdate", function(m)
                if not (m._anchorBtn and m._anchorBtn:IsMouseOver()) and not m:IsMouseOver() then
                    if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then
                        m:Hide()
                    end
                end
            end)
        end)
        popup:SetScript("OnHide", function(p2)
            p2:SetScript("OnUpdate", nil)
            if p2._nameBox then p2._nameBox:SetText("") end
        end)

        local py = -POPUP_PAD
        local nmLbl = popup:CreateFontString(nil, "OVERLAY")
        nmLbl:SetFont(fontPath, 11, "")
        nmLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
        nmLbl:SetText(L("Name"))
        nmLbl:SetTextColor(1, 1, 1, 0.6)
        py = py - LABEL_H - LBL_GAP

        local ddW = POPUP_W - POPUP_PAD * 2
        local nameBox = CreateFrame("EditBox", nil, popup)
        nameBox:SetSize(ddW, ROW_H)
        nameBox:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
        nameBox:SetAutoFocus(true)
        nameBox:SetFont(fontPath, 12, "")
        nameBox:SetJustifyH("LEFT")
        nameBox:SetTextColor(1, 1, 1, 0.9)
        nameBox:SetTextInsets(10, 10, 0, 0)
        local nbBg = nameBox:CreateTexture(nil, "BACKGROUND")
        nbBg:SetAllPoints()
        nbBg:SetColorTexture(0, 0, 0, 0.5)
        EllesmereUI.MakeRoundedBorder(nameBox, 1, 1, 1, 0.2, nbBg)
        popup._nameBox = nameBox
        py = py - ROW_H - GAP

        local accentColor = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
        local cBtn = CreateFrame("Button", nil, popup)
        cBtn:SetSize(ddW, ROW_H)
        cBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
        cBtn:SetFrameLevel(popup:GetFrameLevel() + 1)
        local cBg = cBtn:CreateTexture(nil, "BACKGROUND")
        cBg:SetAllPoints()
        cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
        EllesmereUI.RoundBody(cBtn, cBg)
        local cTx = cBtn:CreateFontString(nil, "OVERLAY")
        cTx:SetPoint("CENTER")
        cTx:SetFont(fontPath, 12, "")
        cTx:SetText(L("Create"))
        cTx:SetTextColor(1, 1, 1)
        cBtn:SetScript("OnEnter", function() cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
        cBtn:SetScript("OnLeave", function() cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)
        popup._createBtn = cBtn

        nameBox:SetScript("OnEnterPressed", function() cBtn:Click() end)
        nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); popup:Hide() end)

        pabAddPopup = popup
    end

    local popup = pabAddPopup
    popup._kind = kind
    popup._anchorBtn = anchorBtn
    popup._nameBox:SetText("")
    popup._createBtn:SetScript("OnClick", PabStep(kind == "buff" and "Add Buff Bar" or "Add Debuff Bar", false, function()
        local text = popup._nameBox:GetText()
        local name = (text and text ~= "") and text or nil
        local bar
        -- New bars land in the EDITED editing-spec bucket ("allspecs" =
        -- the legacy arrays, today's behavior).
        if kind == "buff" then
            bar = ns.PAB_AddCustomBuffBar and ns.PAB_AddCustomBuffBar(name, pabSpecSel)
        else
            bar = ns.PAB_AddCustomDebuffBar and ns.PAB_AddCustomDebuffBar(name, pabSpecSel)
        end
        popup:Hide()
        if bar then
            pabSel = { kind = kind, id = bar.id }
            pabInhSel = nil
            Apply(kind == "buff", bar.id)
            EllesmereUI:RefreshPage(true)
        end
    end))

    popup:ClearAllPoints()
    local sc = anchorBtn:GetEffectiveScale() / UIParent:GetEffectiveScale()
    popup:SetScale(sc)
    popup:SetPoint("TOP", anchorBtn, "BOTTOM", 0, -12)
    popup:Show()
    popup._nameBox:SetFocus()
end

-- Both popups hang on UIParent, so the options window's close closes them here.
-- Never from ParkRoot: that also runs inside a render, which keeps the editor.
function ns.PABMP_ClosePopups()
    if pabAddPopup then pabAddPopup:Hide() end
    if ns._pabFilterEditor then CloseFilterEditor() end
end

-------------------------------------------------------------------------------
--  Compare Profiles: one variant per bar ("buff:default", "debuff:7"), in
--  every editing-spec bucket. The setter selects the bar in its own bucket;
--  restore puts the sidebar selection back as it was when read.
-------------------------------------------------------------------------------
function CmpBar.Parse(key)
    local kind, id = tostring(key):match("^(%a+):(.+)$")
    if id ~= "default" then id = tonumber(id) or id end
    return kind, id
end

function ns.PABMP_CompareVariants()
    local s = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if not s then return nil end
    local keys, names, buckets = {}, {}, {}
    local function Add(kind, id, name, bucket)
        local k = kind .. ":" .. tostring(id)
        if names[k] then return end
        keys[#keys + 1], names[k], buckets[k] = k, name, bucket
    end
    local function AddList(kind, list, fallback, bucket)
        for i = 1, #(list or {}) do Add(kind, list[i].id, L(list[i].name or fallback), bucket) end
    end
    -- The built-in bars stand down under Use Blizzard Buffs (their tiles hide).
    if s.useBlizzardBuffs ~= true then
        -- Read only: PAB_DefaultBuffsCfg would create the table.
        Add("buff", "default", DefaultBuffBarName(s.defaultBuffs or {}), "allspecs")
        Add("debuff", "default", L("Debuffs"), "allspecs")
    end
    AddList("buff", s.customBuffBars, "Buff Bar", "allspecs")
    AddList("debuff", s.customDebuffBars, "Debuff Bar", "allspecs")
    local st, order = s.pabSpecBars, {}
    for bk in pairs(st or {}) do order[#order + 1] = bk end
    table.sort(order)
    for _, bk in ipairs(order) do
        AddList("buff", st[bk].buffBars, "Buff Bar", bk)
        AddList("debuff", st[bk].debuffBars, "Debuff Bar", bk)
    end
    -- An inherited tile shows its owner bar: that bar's key.
    local cur = pabInhSel or pabSel
    cur = cur and (cur.kind .. ":" .. tostring(cur.id))
    if cur and not names[cur] then cur = nil end
    local spec = pabSpecSel
    local sel = pabSel and { kind = pabSel.kind, id = pabSel.id }
    local inh = pabInhSel and { kind = pabInhSel.kind, group = pabInhSel.group, id = pabInhSel.id }
    return {
        keys = keys, currentKey = cur,
        label = function(k) return names[k] end,
        -- the Editing Spec entry a bar sits in
        group = function(k) return buckets[k] end,
        -- entries are paired by number: B's copy has A's (_compareAlign)
        byContent = function() return true end,
        -- No page refresh: Compare calls it inside its profile swap.
        setter = function(k)
            local kind, id = CmpBar.Parse(k)
            pabSel, pabInhSel = { kind = kind, id = id }, nil
            pabSpecSel = buckets[k] or "allspecs"
        end,
        restore = function()
            pabSpecSel = spec
            pabSel = sel and { kind = sel.kind, id = sel.id }
            pabInhSel = inh and { kind = inh.kind, group = inh.group, id = inh.id }
        end,
    }
end

-- Compare Profiles: B's copy takes A's bar numbers (one counter for buff and
-- debuff bars of every bucket); the per-spec disables follow. Writes the copy
-- only; returns old number -> new and the bars' Unlock Mode key prefixes.
do
    local function Bars(p, bk, buff)
        local s = p and p.playerAuraBars
        if type(s) ~= "table" then return nil end
        if bk == "allspecs" then return buff and s.customBuffBars or not buff and s.customDebuffBars or nil end
        local b = type(s.pabSpecBars) == "table" and s.pabSpecBars[bk]
        return type(b) == "table" and (buff and b.buffBars or not buff and b.debuffBars) or nil
    end
    EllesmereUI._compareAlign = EllesmereUI._compareAlign or {}
    EllesmereUI._compareAlign.EllesmereUIUnitFrames = function(copy, live)
        -- B's one-time filter conversions (Show / Hide lanes), which the game
        -- runs only on the active profile; each leaves its own stamp
        if type(copy.player) == "table" and ns.UF_EnsurePlayerAuraLanes then ns.UF_EnsurePlayerAuraLanes(copy.player) end
        local s, a = copy.playerAuraBars, live and live.playerAuraBars or {}
        if type(s) ~= "table" then return end
        if ns.PAB_EnsureDebuffFilterV2 then ns.PAB_EnsureDebuffFilterV2(s) end
        if ns.PAB_EnsureBarEnable then ns.PAB_EnsureBarEnable(s) end
        -- spells the addon added to its own filters since B was last loaded:
        -- a switch to B would add them, so they are no difference
        if ns.db and ns.PAB_ImportBM2Filters then
            EllesmereUI.CompareOnProfile(ns.db, copy, ns.PAB_ImportBM2Filters)
        end
        local function Same(x, y) return x.name == y.name end
        local groups, dead, order, buckets = {}, {}, {}, { allspecs = true }
        for bk in pairs(s.pabSpecBars or {}) do buckets[bk] = true end
        for bk, b in pairs(a.pabSpecBars or {}) do
            buckets[bk] = true
            for id in pairs(type(b) == "table" and b.inhDis or {}) do dead[id] = true end
        end
        for bk in pairs(buckets) do order[#order + 1] = bk end
        table.sort(order)
        for _, bk in ipairs(order) do
            for _, buff in ipairs({ true, false }) do
                groups[#groups + 1] = { a = Bars(live, bk, buff), b = Bars(copy, bk, buff), same = Same }
            end
        end
        local map = EllesmereUI.CompareRenumber(groups, a.nextBarId, dead)
        for _, b in pairs(s.pabSpecBars or {}) do
            if type(b) == "table" and type(b.inhDis) == "table" then
                local t = {}
                for id, v in pairs(b.inhDis) do if map[id] then t[map[id]] = v end end
                b.inhDis = t
            end
        end
        return map, { "PAB_CustomBuff_", "PAB_CustomDebuff_" }
    end

    -- The bars only B has (EllesmereUI.CompareGhostTiles).
    local function Find(e)
        for _, b in ipairs(Bars(ns.db.profile, e.bucket, e.kind == "buff") or {}) do
            if b.id == e.src.id then return b end
        end
    end
    local function Plan(e)
        local bp = EllesmereUI.CompareOtherProfile and EllesmereUI.CompareOtherProfile("EllesmereUIUnitFrames")
        local function List(p)
            local s = p and p.playerAuraBars
            return s and s.pabFilters and s.pabFilters.list
        end
        return EllesmereUI.CompareFilters(e.src, { "filters", "negFilters" }, List(bp), List(ns.db.profile))
    end
    EllesmereUI._compareTiles = EllesmereUI._compareTiles or {}
    EllesmereUI._compareTiles.EllesmereUIUnitFrames = EllesmereUI._compareTiles.EllesmereUIUnitFrames or {}
    EllesmereUI._compareTiles.EllesmereUIUnitFrames["Player Aura Bars"] = {
        title = "New bars", new = "New bar", keep = { nextBarId = true, nextId = true },
        entries = function(p)
            local out = {}
            local function Add(bk, group)
                for _, buff in ipairs({ true, false }) do
                    local kind = buff and "buff" or "debuff"
                    for _, b in ipairs(Bars(p, bk, buff) or {}) do
                        if b.id ~= nil then
                            out[#out + 1] = { key = kind .. ":" .. tostring(b.id), bucket = bk, src = b, kind = kind, group = group,
                                name = L(b.name or (buff and "Buff Bar" or "Debuff Bar")) }
                        end
                    end
                end
            end
            Add(pabSpecSel)
            for _, g in ipairs(ns.PAB_InheritedGroupsFor and ns.PAB_InheritedGroupsFor(pabSpecSel) or {}) do
                Add(g, SPEC_GROUP_INFO[g] and L(SPEC_GROUP_INFO[g].name) or g)
            end
            return out
        end,
        face = function(b, e)
            local buff = e.kind == "buff"
            return nil, { (buff and BuildBuffBarSubtitle or BuildDebuffBarSubtitle)(b) }
        end,
        rows = function(e)
            local out, plan = {}, Plan(e)
            local _, aName
            if EllesmereUI.CompareOtherProfile then _, aName = EllesmereUI.CompareOtherProfile("EllesmereUIUnitFrames") end
            for _, f in ipairs(plan.new) do
                out[#out + 1] = { text = EllesmereUI.Lf("Also adds the filter '%1$s' to '%2$s'", tostring(f.name), aName or "?") }
            end
            for _, n in ipairs(plan.other) do
                out[#out + 1] = { warn = true, text = EllesmereUI.Lf("Uses your filter '%1$s', which has other spells", tostring(n)) }
            end
            return out
        end,
        has = function(e) return Find(e) ~= nil end,
        add = function(e)
            local buff, id = e.kind == "buff", e.src.id
            local bar = not Find(e) and ns.PAB_CopyCustomBar(buff, e.src, e.bucket)
            if not bar then return end
            bar.id = id
            Plan(e).Put(bar, function(f) return ns.PAB_AddFilter(f.name) end)
            local s = ns.db.profile.playerAuraBars
            s.nextBarId = math.max(s.nextBarId or 1, id + 1)
            Apply(buff, id)
        end,
        after = function()
            if ns.PAB_ReloadAllCustomBars then ns.PAB_ReloadAllCustomBars() end
            if ns.PAB_RegisterUnlock then ns.PAB_RegisterUnlock() end
        end,
    }
end

-- A Compare hidden build: the selected bar's fields on `parent`, with none of
-- the page's live parts (root, preview box, title, filter import, undo view).
function CmpBar.Build(parent, yOffset)
    local s = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    if not (s and pabSel) then return 0 end
    local fontPath = (EllesmereUI.GetFontPath("unitFrames")) or "Fonts\\FRIZQT__.TTF"
    local isBuff, id = pabSel.kind == "buff", pabSel.id
    local isDefault = id == "default"
    local apply
    if isDefault then
        CmpBar.resolve = function()
            local s2 = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
            return s2 and (isBuff and ns.PAB_DefaultBuffsCfg(s2) or ns.PAB_DefaultDebuffsCfg(s2))
        end
        apply = function()
            if ns.PAB_Restyle then ns.PAB_Restyle() end
            if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(isBuff) end
        end
    else
        local get = isBuff and ns.PAB_GetCustomBuffBar or ns.PAB_GetCustomDebuffBar
        CmpBar.resolve = function() return get and get(id) end
        apply = function() Apply(isBuff, id) end
    end
    local cfg = CmpBar.resolve()
    if not cfg then CmpBar.resolve = nil; return 0 end
    local y = yOffset or 0
    if isBuff then
        y = BuildAssignedBuffsFields(parent, fontPath, y, cfg, apply, isDefault or nil)
    else
        y = BuildAssignedDebuffsFields(parent, fontPath, y, cfg, apply)
    end
    y = BuildCoreFields(parent, fontPath, y, cfg, apply, isBuff)
    y = BuildDisplayFields(parent, fontPath, y, cfg, apply, isBuff)
    y = BuildVisibilityFields(parent, fontPath, y, cfg)
    if not isBuff then
        y = BuildDispelColorFields(parent, fontPath, y, cfg, apply)
        y = BuildFxEffects(parent, y, cfg, apply)
    end
    CmpBar.resolve = nil
    return math.abs(y)
end

-------------------------------------------------------------------------------
--  Page entry point
-------------------------------------------------------------------------------

-- Between renders the kept root waits hidden under a holder of its own (made
-- once), off the shared scroll frame whose children the other manager pages'
-- roots join; its next render (Pool.Kept) puts it back on the scroll frame.
-- ns._pabRoot = nil means "needs a render". Called where the page is left.
local pabRootPark
function ns.PABMP_ParkRoot()
    local root = ns._pabRoot
    if not root then return end
    ns._pabRoot = nil
    root:Hide()
    if not pabRootPark then
        pabRootPark = CreateFrame("Frame", nil, UIParent)
        pabRootPark:Hide()
    end
    root:SetParent(pabRootPark)
end

function ns.PABMP_BuildPage(pageName, parent, yOffset)
    CmpBar.resolve = nil
    if EllesmereUI._comparePrebuild then return CmpBar.Build(parent, yOffset) end
    local scrollFrame = EllesmereUI._scrollFrame
    if not scrollFrame then return 0 end
    -- The refresh callbacks of the previous render of this root leave the live
    -- list before this render records its own (also for the render the panel's
    -- on-show runs outside a page pass).
    EllesmereUI._BeginRootRender(PAB_RENDER_KEY)
    local fontPath = (EllesmereUI.GetFontPath("unitFrames")) or "Fonts\\FRIZQT__.TTF"

    -- Runs every time this page opens, not just when empty: creates any
    -- missing curated presets AND retroactively re-flags already-existing
    -- ones as protected (f.preset = true) -- needed once to fix filters
    -- imported before that flag existed, and keeps future seed-data
    -- changes in sync. Fully idempotent and cheap (name lookup over 10
    -- entries). Presets are no longer deletable via the UI, so there's no
    -- "silently reappears after deletion" concern any more either.
    if ns.PAB_ImportBM2Filters then
        ns.PAB_ImportBM2Filters()
    end

    local parentW = scrollFrame:GetWidth()
    -- Compare Profiles' preview banner covers the page's top
    local cmpTop = EllesmereUI.ComparePreviewTop and EllesmereUI.ComparePreviewTop() or 0
    local fullH = scrollFrame:GetHeight() - cmpTop
    local sidebarW = floor(parentW * 0.28) - 20
    local leftW = parentW - sidebarW

    -- One root for the session: every render dresses it again (the reset hides
    -- and parks the previous render's frames) on the scroll frame; a root it
    -- replaced is parked.
    local outerRoot = PoolKept(ns, "pabRoot", "Frame", scrollFrame)
    outerRoot:SetAllPoints(scrollFrame)
    if cmpTop > 0 then outerRoot:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 0, -cmpTop) end
    outerRoot:SetFrameLevel(scrollFrame:GetFrameLevel() + 5)
    if ns._pabRoot ~= outerRoot then ns.PABMP_ParkRoot() end
    if EllesmereUI._pickMenu then EllesmereUI._pickMenu:Hide() end
    -- The Add Bar popup hangs on an Add button of the previous render, which
    -- this render dresses again (maybe as another control): it closes, as the
    -- pick menu does.
    if pabAddPopup then pabAddPopup:Hide() end
    ns._pabRoot = outerRoot

    -- Editing-spec bucket sanity: stale/unknown keys reset to All Specs.
    if pabSpecSel ~= "allspecs" and not SPEC_GROUP_INFO[pabSpecSel]
        and not (type(pabSpecSel) == "string" and pabSpecSel:match("^spec%d")) then
        pabSpecSel = "allspecs"
    end
    -- WoW Forever lists All Specs and one row per class, keyed to the bucket
    -- that class renders now: a group view resets to All Specs and a spec
    -- view follows its class's current bucket (it moves with the profile and
    -- when that bucket loses its last bar or per-spec disable).
    if EllesmereUI.IS_FOREVER and pabSpecSel ~= "allspecs" then
        local m = type(pabSpecSel) == "string" and pabSpecSel:match("^spec(%d+)$")
        local cls = m and EllesmereUI.SpecClassOf(tonumber(m))
        pabSpecSel = (cls and ns.PAB_ForeverKey(cls)) or "allspecs"
    end
    local buffBars = ns.PAB_BucketBars and ns.PAB_BucketBars(true, pabSpecSel) or {}
    local debuffBars = ns.PAB_BucketBars and ns.PAB_BucketBars(false, pabSpecSel) or {}

    -- Group buckets this view inherits from (concrete "spec<ID>" views
    -- only): their bars lead each section as read-only tiles.
    local inhGroups = ns.PAB_InheritedGroupsFor and ns.PAB_InheritedGroupsFor(pabSpecSel) or nil

    -- Inherited selection: resolve against the owning group's bucket; drop
    -- it when the view no longer inherits that group or the bar is gone.
    local pabInhBar = nil
    if pabInhSel and inhGroups then
        for gi = 1, #inhGroups do
            if inhGroups[gi] == pabInhSel.group then
                local gl = ns.PAB_BucketBars
                    and ns.PAB_BucketBars(pabInhSel.kind == "buff", pabInhSel.group)
                for i = 1, #(gl or {}) do
                    if gl[i].id == pabInhSel.id then pabInhBar = gl[i] break end
                end
                break
            end
        end
    end
    if not pabInhBar then pabInhSel = nil end

    -- Validate selection against current data (bar may have been deleted
    -- elsewhere, e.g. profile switch). "default" is always valid (the two
    -- fixed built-in bars, not custom-bar list entries).
    if pabSel and pabSel.id ~= "default" then
        local ok = false
        local list = (pabSel.kind == "buff") and buffBars or debuffBars
        for i = 1, #list do if list[i].id == pabSel.id then ok = true end end
        if not ok then pabSel = { kind = "buff", id = "default" } end
    end

    -- Use Blizzard Buffs: the built-in bars stand down (Blizzard's native
    -- display owns buffs/debuffs) and their sidebar tiles hide everywhere.
    local sPABTop = ns.db and ns.db.profile and ns.db.profile.playerAuraBars
    -- Defensive migrations (lane split + empty-bar -> All + disabled): the
    -- default tiles below read cfg.enabled, so the enable migration must
    -- have run.
    if sPABTop and ns.PAB_EnsureBarEnable then ns.PAB_EnsureBarEnable(sPABTop) end
    local useBlizz = (sPABTop and sPABTop.useBlizzardBuffs == true) or false
    -- The default Buffs/Debuffs bars are ALL SPECS content: they list in the
    -- All Specs view (editable) and on concrete spec views (specs show
    -- everything the all-buckets apply to them), but NEVER in the other
    -- group views -- groups don't inherit from each other (BM parity;
    -- All-Specs content is already covered by the All Specs bucket).
    local showDefaults = not useBlizz
        and (pabSpecSel == "allspecs"
            or (type(pabSpecSel) == "string" and pabSpecSel:match("^spec%d") ~= nil))
    -- A "default" selection re-targets the first custom bar (or nothing)
    -- whenever the default tiles are not listed in this view.
    if not showDefaults and pabSel and pabSel.id == "default" then
        local first = buffBars[1] or debuffBars[1]
        if first then
            pabSel = { kind = buffBars[1] and "buff" or "debuff", id = first.id }
        else
            pabSel = nil
        end
    end
    -- Back on a defaults-listing view with nothing selected: re-seed the
    -- default selection so the detail pane never stays blank.
    if showDefaults and not pabSel then
        pabSel = { kind = "buff", id = "default" }
    end
    -- Undo: the detail rows edit the selected bar; a step keeps this
    -- selection and undo selects it again (EllesmereUI._UndoView).
    do
        local spec = pabSpecSel
        local sel = pabSel and { kind = pabSel.kind, id = pabSel.id }
        local inh = pabInhSel and { kind = pabInhSel.kind, group = pabInhSel.group, id = pabInhSel.id }
        local tok, name
        if inh then
            tok = "i:" .. inh.kind .. ":" .. tostring(inh.group) .. ":" .. tostring(inh.id)
            name = pabInhBar and pabInhBar.name and L(pabInhBar.name)
        elseif sel then
            tok = sel.kind .. ":" .. tostring(sel.id)
            local bar
            if sel.id ~= "default" then
                local get = sel.kind == "buff" and ns.PAB_GetCustomBuffBar or ns.PAB_GetCustomDebuffBar
                bar = get and get(sel.id)
            end
            if bar then
                name = L(bar.name or (sel.kind == "buff" and "Buff Bar" or "Debuff Bar"))
            else
                name = sel.kind == "buff" and L("Buffs") or L("Debuffs")
            end
        end
        EllesmereUI._UndoView(tostring(spec) .. "|" .. (tok or "-"), function()
            pabSpecSel = spec
            pabSel = sel and { kind = sel.kind, id = sel.id }
            pabInhSel = inh and { kind = inh.kind, group = inh.group, id = inh.id }
        end, name)
    end

    -- Page-level "Player Aura Bars" header card removed (by request:
    -- it competed visually with the new per-bar preview box now sitting at the top of
    -- each detail pane). HEADER_H kept at 0 rather than removed outright so `root`'s
    -- offset math below still reads clearly as "below the (now empty) header band".
    local HEADER_H = 0

    local root = CreateFrame("Frame", nil, outerRoot)
    root:SetPoint("TOPLEFT", outerRoot, "TOPLEFT", 0, -HEADER_H)
    root:SetPoint("BOTTOMRIGHT", outerRoot, "BOTTOMRIGHT", 0, 0)
    root:SetFrameLevel(outerRoot:GetFrameLevel() + 1)
    local visibleH = fullH - HEADER_H

    local sidebarOuter = CreateFrame("Frame", nil, root)
    sidebarOuter:SetSize(sidebarW, visibleH)
    sidebarOuter:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, -1)
    sidebarOuter:SetFrameLevel(root:GetFrameLevel() + 1)
    local sbBg = sidebarOuter:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints()
    sbBg:SetColorTexture(0, 0, 0, 0.25)
    -------------------------------------------------------------------
    --  SECTIONED SIDEBAR (fixed, no outer scroll): top options (Disable
    --  All / Use Blizzard Buffs), Editing Spec, then two independently
    --  scrollable halves (Buff Bars / Debuff Bars).
    -------------------------------------------------------------------
    local fixedY = -6

    -- The rows' pill and knob, drawn texel to pixel as the settings toggle's
    -- are (EllesmereUI.MakePixelLayer): a stadium and a circle sized for the
    -- layer's scale, the knob one pad in from the side its state sits on.
    local function OptionPillFit(L, k)
        local w, h = L.parent:GetSize()
        local hp, wp = math.floor(h * k + 0.5), math.floor(w * k + 0.5)
        if hp == L.hp and wp == L.wp then return end
        L.hp, L.wp = hp, wp
        local pad = math.max(1, math.floor(2 * k + 0.5))
        local d = math.max(2, hp - 2 * pad)
        EllesmereUI.SetPillArt(L.track, hp)
        EllesmereUI.SetCircleArt(L.knob, d)
        L.knob:SetSize(d, d)
        L.knob:ClearAllPoints()
        L.knob:SetPoint("TOPLEFT", L._frame, "TOPLEFT", L.on and (wp - pad - d) or pad, -pad)
    end

    -- Toggle row helper (label left, tile-style pill right). navKey: the row's
    -- English label, so a deep link can highlight a row outside every section.
    local function OptionRow(y, label, state, tooltip, onToggle, navKey)
        local row = CreateFrame("Frame", nil, sidebarOuter)
        if navKey then EllesmereUI._NavTarget("EllesmereUIUnitFrames::Player Aura Bars", navKey, row) end
        row:SetSize(sidebarW, 26)
        row:SetPoint("TOPLEFT", sidebarOuter, "TOPLEFT", 0, y)
        row:SetFrameLevel(sidebarOuter:GetFrameLevel() + 1)
        row:EnableMouse(true)
        local lbl = row:CreateFontString(nil, "OVERLAY")
        lbl:SetFont(fontPath, 12, "")
        lbl:SetPoint("LEFT", row, "LEFT", 12, 0)
        lbl:SetPoint("RIGHT", row, "RIGHT", -52, 0)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(false)
        lbl:SetText(label)
        lbl:SetTextColor(1, 1, 1)
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(32, 16)
        btn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        btn:SetFrameLevel(row:GetFrameLevel() + 2)
        local L = EllesmereUI.MakePixelLayer(btn, OptionPillFit)
        local pillBg = L._frame:CreateTexture(nil, "BACKGROUND")
        pillBg:SetAllPoints(L._frame)
        local knob = L._frame:CreateTexture(nil, "ARTWORK")
        L.track, L.knob, L.on = pillBg, knob, state and true or false
        L:Fit()
        if state then
            local acr, acg, acb = 0.05, 0.82, 0.62
            if EllesmereUI.ResolveActiveAccent then
                acr, acg, acb = EllesmereUI.ResolveActiveAccent()
            end
            pillBg:SetVertexColor(acr, acg, acb, 1)
            knob:SetVertexColor(1, 1, 1, 1)
        else
            pillBg:SetVertexColor(0.25, 0.25, 0.25, 1)
            knob:SetVertexColor(0.5, 0.5, 0.5, 1)
        end
        btn:SetScript("OnClick", function() onToggle(not state) end)
        EllesmereUI.DimInPreview(btn)
        if tooltip then
            row:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(row, tooltip) end)
            row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            btn:HookScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(row, tooltip) end)
            btn:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        end
        return y - 26
    end

    -- Disable All: full shutdown, applied live (bars torn down, movers
    -- dropped, Blizzard's native display handed back); a reload is only
    -- recommended cleanup. The page re-covers with the activation overlay,
    -- whose enable action is the way back.
    fixedY = OptionRow(fixedY, L("Disable All"),
        not (ns.PAB_Enabled and ns.PAB_Enabled()),
        nil,
        function(v)
            if not v then return end
            if ns.PAB_SetEnabled then ns.PAB_SetEnabled(false) end
            EllesmereUI:RefreshPage(true)
            EllesmereUI:ShowConfirmPopup({
                title       = "Reload Recommended",
                message     = L("Player Aura Bars are disabled and Blizzard's default display is back. A UI reload is recommended to finish cleanup."),
                confirmText = "Reload Now",
                cancelText  = "Later",
                reload      = true,
            })
        end)

    -- Use Blizzard Buffs: the built-in Buffs/Debuffs bars stand down and
    -- Blizzard's native display returns, all live; custom bars keep working.
    fixedY = OptionRow(fixedY, L("Use Blizzard Buffs"), useBlizz,
        L("Turns off the built-in Buffs and Debuffs bars. Custom bars keep working."),
        function(v)
            if not sPABTop then return end
            EllesmereUI._UndoDo(ns._pabRoot, "Use Blizzard Buffs", false,
                function() return ns.db.profile.playerAuraBars end, ns.PAB_ApplyUseBlizzard,
                function()
                    sPABTop.useBlizzardBuffs = v and true or nil
                    if ns.PAB_ApplyUseBlizzard then ns.PAB_ApplyUseBlizzard() end
                    EllesmereUI:RefreshPage(true)
                end)
        end, "Use Blizzard Buffs")
    -- No divider under the toggles (user call): just breathing room before
    -- the Editing Spec block.
    fixedY = fixedY - 9

    local function SectionDivider(y)
        local div = sidebarOuter:CreateTexture(nil, "ARTWORK")
        div:SetHeight(1)
        div:SetPoint("TOPLEFT", sidebarOuter, "TOPLEFT", 8, y - 4)
        div:SetPoint("TOPRIGHT", sidebarOuter, "TOPRIGHT", -8, y - 4)
        div:SetColorTexture(1, 1, 1, 0.08)
        return y - 9
    end

    -------------------------------------------------------------------
    --  EDITING SPEC (fixed block): group buckets lead, then every spec
    --  in the game as its own "spec<ID>" bucket. Bars in the selected
    --  bucket render only on matching specs; concrete views list the
    --  group bars as inherited read-only tiles below.
    -------------------------------------------------------------------
    do
        local specLabel = sidebarOuter:CreateFontString(nil, "OVERLAY")
        specLabel:SetFont(fontPath, 11, "")
        specLabel:SetPoint("TOP", sidebarOuter, "TOPLEFT", floor(sidebarW / 2), fixedY - 8)
        specLabel:SetText(L("EDITING SPEC"))
        specLabel:SetTextColor(0.6, 0.6, 0.6)
        fixedY = fixedY - 27

        -- Roster shared with the right-click "Add To" menu (the menu
        -- rebuilds it lazily per open). WoW Forever: All Specs, then one
        -- row per class keyed to the bucket that class renders.
        local specDDValues, specDDOrder, specDDIcons = EllesmereUI.BuildSpecBucketRoster(nil, ns.PAB_ForeverKey)
        specDDValues._menuOpts = {
            maxHeight = 300,
            icon = function(key) return specDDIcons[key] end,
        }

        local specDD = EllesmereUI.BuildDropdownControl(
            sidebarOuter, sidebarW - 24, sidebarOuter:GetFrameLevel() + 2,
            specDDValues, specDDOrder,
            function() return pabSpecSel or "allspecs" end,
            function(v)
                pabSpecSel = v
                pabSel = { kind = "buff", id = "default" }
                pabInhSel = nil
                if EllesmereUI.ComparePreviewSpec and EllesmereUI.ComparePreviewSpec() then return end
                EllesmereUI:RefreshPage(true)
            end)
        -- Switches the view only: no undo step (a step keeps its own view).
        specDD._undoView = true
        specDD:SetPoint("TOP", sidebarOuter, "TOPLEFT", floor(sidebarW / 2), fixedY)
        -- Compare Profiles: each spec counts its differing bars
        if EllesmereUI.CompareGroupMenu then
            EllesmereUI.CompareGroupMenu(specDD, "EllesmereUIUnitFrames", "Player Aura Bars", specDDValues._menuOpts)
        end
        fixedY = fixedY - 36
    end
    fixedY = SectionDivider(fixedY)

    -------------------------------------------------------------------
    --  Split halves (Buff Bars / Debuff Bars), each its own scroll; the
    --  sidebar itself no longer scrolls.
    -------------------------------------------------------------------
    local fixedH = math.abs(fixedY)
    -- Floor keeps the halves from collapsing/overlapping at pathological
    -- window heights (the sidebar also clips its children).
    local half = math.max(60, floor((visibleH - fixedH) / 2))
    sidebarOuter:SetClipsChildren(true)

    local function MakeSection(y, height, headerText)
        local hdr = sidebarOuter:CreateFontString(nil, "OVERLAY")
        hdr:SetFont(fontPath, 11, "")
        hdr:SetPoint("TOP", sidebarOuter, "TOPLEFT", floor(sidebarW / 2), y - 13)
        hdr:SetText(headerText)
        hdr:SetTextColor(0.6, 0.6, 0.6)
        local scroll = CreateFrame("ScrollFrame", nil, sidebarOuter)
        scroll:SetPoint("TOPLEFT", sidebarOuter, "TOPLEFT", 0, y - 32)
        scroll:SetSize(sidebarW, math.max(10, height - 32))
        scroll:SetClipsChildren(true)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetWidth(sidebarW)
        scroll:SetScrollChild(child)
        -- The standard smooth scroll + auto-hiding 4px scrollbar.
        local updateThumb = AttachEditorScroll(scroll, child)
        return { child = child, scroll = scroll, top = y, height = height,
            viewH = math.max(10, height - 32), updateThumb = updateThumb }
    end

    -- Finalizes one section: the Add button FLOWS under the tiles while
    -- everything fits, and PINS to the section bottom (always visible) once
    -- the list overflows -- the viewport then ends above the button band and
    -- the scrollbar appears.
    local ADD_AREA = 50 -- AddNewButton's consumed height (pad + button + pad)
    local function FinishSection(sec, tilesY, label, onClick)
        local contentH = math.abs(tilesY)
        if contentH + ADD_AREA <= sec.viewH then
            AddNewButton(sec.child, tilesY, sidebarW, label, onClick)
            sec.child:SetHeight(math.max(10, contentH + ADD_AREA))
        else
            sec.scroll:SetHeight(math.max(10, sec.viewH - ADD_AREA))
            sec.child:SetHeight(contentH + 6)
            AddNewButton(sidebarOuter, sec.top - sec.height + ADD_AREA, sidebarW, label, onClick)
        end
        -- Prime the scrollbar's visibility (it otherwise first paints on the
        -- first wheel/drag).
        if sec.updateThumb then sec.updateThumb() end
    end

    local buffSec = MakeSection(fixedY, half, L("BUFF BARS"))
    local buffChild = buffSec.child
    -- 2% white wash over the whole Buff Bars half (header + list): visual
    -- separation from the debuff half below (user call). BACKGROUND
    -- sublevel 1 sits above the sidebar's own dark bg; tiles render above
    -- both (their frames level higher). Top edge starts at fixedY + 4 --
    -- flush against the divider LINE above (SectionDivider draws it 4px
    -- above the y it returns); bottom edge lands exactly on the
    -- between-halves divider.
    do
        local wash = sidebarOuter:CreateTexture(nil, "BACKGROUND", nil, 1)
        wash:SetPoint("TOPLEFT", sidebarOuter, "TOPLEFT", 0, fixedY + 4)
        wash:SetPoint("TOPRIGHT", sidebarOuter, "TOPRIGHT", 0, fixedY + 4)
        wash:SetHeight(half + 4)
        wash:SetColorTexture(1, 1, 1, 0.02)
    end
    local debuffTop = fixedY - half
    do
        local div = sidebarOuter:CreateTexture(nil, "ARTWORK")
        div:SetHeight(1)
        div:SetPoint("TOPLEFT", sidebarOuter, "TOPLEFT", 8, debuffTop)
        div:SetPoint("TOPRIGHT", sidebarOuter, "TOPRIGHT", -8, debuffTop)
        div:SetColorTexture(1, 1, 1, 0.08)
    end
    local debuffSec = MakeSection(debuffTop - 1, visibleH - fixedH - half - 1, L("DEBUFF BARS"))
    local debuffChild = debuffSec.child

    -- Inherited bar tiles for one section (concrete spec views only):
    -- read-only rows -- edit them in their group; the pill toggles ONLY
    -- this spec's enable (ns.PAB_SetInhDisabled). Builds into the given
    -- section child at y; returns the new y cursor.
    local function BuildInheritedBarTiles(sectionChild, tileY, isBuff)
        if not inhGroups then return tileY end
        for gi = 1, #inhGroups do
            local gkey = inhGroups[gi]
            local ginfo = SPEC_GROUP_INFO[gkey]
            local gname = ginfo and L(ginfo.name) or gkey
            local gl = (ns.PAB_BucketBars and ns.PAB_BucketBars(isBuff, gkey)) or {}
            for i = 1, #gl do
                local bar = gl[i]
                local disHere = ns.PAB_InhDisabled and ns.PAB_InhDisabled(pabSpecSel, bar.id)
                local kind = isBuff and "buff" or "debuff"
                tileY = tileY - BuildTile(sectionChild, tileY, {
                    width = sidebarW, fontPath = fontPath,
                    title = L(bar.name or (isBuff and "Buff Bar" or "Debuff Bar")),
                    subtitle = gname,
                    cmpKey = kind .. ":" .. tostring(bar.id),
                    inheritedTooltip = EllesmereUI.Lf("Inherited from %1$s. Editable only there.", gname),
                    selected = (pabInhSel and pabInhSel.kind == kind
                        and pabInhSel.group == gkey and pabInhSel.id == bar.id) and true or false,
                    -- Pill = the PER-SPEC enable only; a group-level disable
                    -- dims the tile instead (the pill must never look dead).
                    dimmed = bar.enabled == false or nil,
                    enabled = (not disHere) and true or false,
                    showToggle = true,
                    onSelect = function()
                        pabInhSel = { kind = kind, group = gkey, id = bar.id }
                        EllesmereUI:RefreshPage(true)
                    end,
                    onToggle = PabStep("Enabled", L(bar.name or (isBuff and "Buff Bar" or "Debuff Bar")), function()
                        if not (ns.PAB_SetInhDisabled and ns.PAB_InhDisabled) then return end
                        ns.PAB_SetInhDisabled(pabSpecSel, bar.id,
                            not ns.PAB_InhDisabled(pabSpecSel, bar.id))
                        Apply(isBuff, bar.id)
                        EllesmereUI:RefreshPage(true)
                    end),
                })
            end
        end
        return tileY
    end

    -- Compare Profiles: the bars only the other profile has, at each half's end
    local function GhostBars(child, y, kind)
        if not EllesmereUI.CompareGhostTiles then return y end
        return EllesmereUI.CompareGhostTiles(child, y, { width = sidebarW, fontPath = fontPath, kind = kind, height = TILE_H })
    end

    -- Buff bars section (top half): fixed "Buffs" default bar first (hidden
    -- while Use Blizzard Buffs owns the display), then custom bars.
    do
        local sidebarChild = buffChild -- section-scoped: this half's scroll child
        local tileY = 0

        -- Name follows the bar's content (see DefaultBuffBarName). Static, not
        -- a refresh client: every toggle that can change it forces a full page
        -- rebuild, which re-runs this.
        local sPAB = sPABTop
        local defBuffCfg = sPAB and ns.PAB_DefaultBuffsCfg and ns.PAB_DefaultBuffsCfg(sPAB) or nil
        if showDefaults then
        tileY = tileY - BuildTile(sidebarChild, tileY, {
            width = sidebarW, fontPath = fontPath,
            title = DefaultBuffBarName(defBuffCfg),
            subtitle = L("Default"),
            cmpKey = "buff:default",
            selected = (pabSel and pabSel.kind == "buff" and pabSel.id == "default"
                and not pabInhSel) and true or false,
            -- Enable toggle (cfg.enabled, nil = enabled): disables the bar without
            -- deleting it, custom-bar parity.
            enabled = not (defBuffCfg and defBuffCfg.enabled == false),
            showToggle = defBuffCfg ~= nil,
            onToggle = PabStep("Enabled", L("Buffs"), function(v)
                if not defBuffCfg then return end
                if v then defBuffCfg.enabled = nil else defBuffCfg.enabled = false end
                if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(true) end
                -- Re-register so an open unlock session drops/restores the mover.
                if ns.PAB_RegisterUnlock then ns.PAB_RegisterUnlock() end
                EllesmereUI:RefreshPage(true)
            end),
            onSelect = function() pabSel = { kind = "buff", id = "default" }; pabInhSel = nil; EllesmereUI:RefreshPage(true) end,
        })
        end
        tileY = BuildInheritedBarTiles(sidebarChild, tileY, true)
        for i = 1, #buffBars do
            local bar = buffBars[i]
            tileY = tileY - BuildTile(sidebarChild, tileY, {
                width = sidebarW, fontPath = fontPath,
                title = L(bar.name or "Buff Bar"),
                subtitleFn = function() return BuildBuffBarSubtitle(bar) end,
                cmpKey = "buff:" .. tostring(bar.id),
                selected = (pabSel and pabSel.kind == "buff" and pabSel.id == bar.id
                    and not pabInhSel) and true or false,
                enabled = bar.enabled and true or false,
                showToggle = true,
                onSelect = function() pabSel = { kind = "buff", id = bar.id }; pabInhSel = nil; EllesmereUI:RefreshPage(true) end,
                -- Right-click: copy this bar into another editing-spec
                -- bucket (full clone, fresh id; the source stays).
                onContext = function(tileFrame)
                    if not EllesmereUI.ShowPickMenu then return end
                    EllesmereUI.ShowPickMenu(tileFrame, {
                        title = L("Add To"),
                        fontPath = fontPath,
                        items = EllesmereUI.SpecBucketMenuItems(pabSpecSel, nil, ns.PAB_ForeverKey),
                        onPick = PabStep("Add To", L(bar.name or "Buff Bar"), function(key)
                            local nb = ns.PAB_CopyCustomBar
                                and ns.PAB_CopyCustomBar(true, bar, key)
                            if nb then
                                Apply(true, nb.id)
                                EllesmereUI:RefreshPage(true)
                            end
                        end),
                    })
                end,
                onToggle = PabStep("Enabled", L(bar.name or "Buff Bar"), function(v)
                    bar.enabled = v and true or false
                    Apply(true, bar.id)
                    EllesmereUI:RefreshPage(true)
                end),
                onEdit = function()
                    EllesmereUI:ShowInputPopup({
                        title = L("Rename Bar"), placeholder = L(bar.name or "Buff Bar"),
                        confirmText = L("Rename"), cancelText = L("Cancel"),
                        onConfirm = PabStep("Rename Bar", bar.name and L(bar.name), function(text)
                            if text and text ~= "" then
                                bar.name = text
                                -- Re-registers this bar's Unlock Mode label from
                                -- the new bar.name (RegisterPABCustomUnlock reads
                                -- it live, but only ever re-runs from here) --
                                -- without this, Unlock Mode kept showing the old
                                -- name until the next /reload.
                                Apply(true, bar.id)
                            end
                            EllesmereUI:RefreshPage(true)
                        end),
                    })
                end,
                onDelete = function()
                    EllesmereUI:ShowConfirmPopup({
                        title = L("Delete Bar"),
                        message = L("Delete this buff bar?"),
                        confirmText = L("Delete"), cancelText = L("Cancel"),
                        onConfirm = PabStep("Delete Bar", L(bar.name or "Buff Bar"), function()
                            ns.PAB_DeleteCustomBuffBar(bar.id)
                            if pabSel and pabSel.kind == "buff" and pabSel.id == bar.id then
                                pabSel = { kind = "buff", id = "default" }
                            end
                            Apply(true, bar.id)
                            EllesmereUI:RefreshPage(true)
                        end),
                    })
                end,
            })
        end
        tileY = GhostBars(sidebarChild, tileY, "buff")
        FinishSection(buffSec, tileY, L("Add Buff Bar"), function(self)
            ShowAddBarPopup(self, "buff", fontPath)
        end)
    end

    -- Debuff bars section (bottom half): fixed "Debuffs" default bar first
    -- (hidden while Use Blizzard Buffs owns the display), then custom.
    do
        local sidebarChild = debuffChild -- section-scoped: this half's scroll child
        local tileY = 0

        local sPAB2 = sPABTop
        local defDebuffCfg = sPAB2 and ns.PAB_DefaultDebuffsCfg and ns.PAB_DefaultDebuffsCfg(sPAB2) or nil
        if showDefaults then
        tileY = tileY - BuildTile(sidebarChild, tileY, {
            width = sidebarW, fontPath = fontPath,
            title = L("Debuffs"),
            subtitle = L("Default"),
            cmpKey = "debuff:default",
            selected = (pabSel and pabSel.kind == "debuff" and pabSel.id == "default"
                and not pabInhSel) and true or false,
            -- Enable toggle (cfg.enabled, nil = enabled): custom-bar parity.
            enabled = not (defDebuffCfg and defDebuffCfg.enabled == false),
            showToggle = defDebuffCfg ~= nil,
            onToggle = PabStep("Enabled", L("Debuffs"), function(v)
                if not defDebuffCfg then return end
                if v then defDebuffCfg.enabled = nil else defDebuffCfg.enabled = false end
                if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(false) end
                -- Re-register so an open unlock session drops/restores the mover.
                if ns.PAB_RegisterUnlock then ns.PAB_RegisterUnlock() end
                EllesmereUI:RefreshPage(true)
            end),
            onSelect = function() pabSel = { kind = "debuff", id = "default" }; pabInhSel = nil; EllesmereUI:RefreshPage(true) end,
        })
        end

        tileY = BuildInheritedBarTiles(sidebarChild, tileY, false)
        for i = 1, #debuffBars do
            local bar = debuffBars[i]
            tileY = tileY - BuildTile(sidebarChild, tileY, {
                width = sidebarW, fontPath = fontPath,
                title = L(bar.name or "Debuff Bar"),
                subtitleFn = function() return BuildDebuffBarSubtitle(bar) end,
                cmpKey = "debuff:" .. tostring(bar.id),
                selected = (pabSel and pabSel.kind == "debuff" and pabSel.id == bar.id
                    and not pabInhSel) and true or false,
                enabled = bar.enabled and true or false,
                showToggle = true,
                onSelect = function() pabSel = { kind = "debuff", id = bar.id }; pabInhSel = nil; EllesmereUI:RefreshPage(true) end,
                -- Right-click: copy this bar into another editing-spec
                -- bucket (full clone, fresh id; the source stays).
                onContext = function(tileFrame)
                    if not EllesmereUI.ShowPickMenu then return end
                    EllesmereUI.ShowPickMenu(tileFrame, {
                        title = L("Add To"),
                        fontPath = fontPath,
                        items = EllesmereUI.SpecBucketMenuItems(pabSpecSel, nil, ns.PAB_ForeverKey),
                        onPick = PabStep("Add To", L(bar.name or "Debuff Bar"), function(key)
                            local nb = ns.PAB_CopyCustomBar
                                and ns.PAB_CopyCustomBar(false, bar, key)
                            if nb then
                                Apply(false, nb.id)
                                EllesmereUI:RefreshPage(true)
                            end
                        end),
                    })
                end,
                onToggle = PabStep("Enabled", L(bar.name or "Debuff Bar"), function(v)
                    bar.enabled = v and true or false
                    Apply(false, bar.id)
                    EllesmereUI:RefreshPage(true)
                end),
                onEdit = function()
                    EllesmereUI:ShowInputPopup({
                        title = L("Rename Bar"), placeholder = L(bar.name or "Debuff Bar"),
                        confirmText = L("Rename"), cancelText = L("Cancel"),
                        onConfirm = PabStep("Rename Bar", bar.name and L(bar.name), function(text)
                            if text and text ~= "" then
                                bar.name = text
                                -- Re-registers this bar's Unlock Mode label from
                                -- the new bar.name (RegisterPABCustomUnlock reads
                                -- it live, but only ever re-runs from here) --
                                -- without this, Unlock Mode kept showing the old
                                -- name until the next /reload.
                                Apply(false, bar.id)
                            end
                            EllesmereUI:RefreshPage(true)
                        end),
                    })
                end,
                onDelete = function()
                    EllesmereUI:ShowConfirmPopup({
                        title = L("Delete Bar"),
                        message = L("Delete this debuff bar?"),
                        confirmText = L("Delete"), cancelText = L("Cancel"),
                        onConfirm = PabStep("Delete Bar", L(bar.name or "Debuff Bar"), function()
                            ns.PAB_DeleteCustomDebuffBar(bar.id)
                            if pabSel and pabSel.kind == "debuff" and pabSel.id == bar.id then
                                pabSel = { kind = "debuff", id = "default" }
                            end
                            Apply(false, bar.id)
                            EllesmereUI:RefreshPage(true)
                        end),
                    })
                end,
            })
        end
        tileY = GhostBars(sidebarChild, tileY, "debuff")
        FinishSection(debuffSec, tileY, L("Add Debuff Bar"), function(self)
            ShowAddBarPopup(self, "debuff", fontPath)
        end)
    end

    local detail = CreateFrame("Frame", nil, root)
    detail:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    detail:SetSize(leftW, visibleH)
    detail:SetFrameLevel(root:GetFrameLevel() + 1)

    -- Compare Profiles: a preview of a bar only the other profile has builds
    -- this pane from that profile
    local function Pane()
    if EllesmereUI.ComparePeekNote and EllesmereUI.ComparePeekNote(detail, -120) then return end
    if pabInhSel and pabInhBar then
        -- Read-only pane for an INHERITED group bar: where it lives, a jump
        -- link to the owning group, and a pointer at the tile toggle for the
        -- per-spec enable. No settings render -- edits belong to the group.
        local ginfo = SPEC_GROUP_INFO[pabInhSel.group]
        local gname = ginfo and L(ginfo.name) or pabInhSel.group
        local title = detail:CreateFontString(nil, "OVERLAY")
        title:SetFont(fontPath, 18, "")
        title:SetPoint("TOPLEFT", detail, "TOPLEFT", 25, -25)
        title:SetTextColor(0.55, 0.72, 1)
        title:SetText(pabInhBar.name
            or (pabInhSel.kind == "buff" and L("Buff Bar") or L("Debuff Bar")))
        local sub = detail:CreateFontString(nil, "OVERLAY")
        sub:SetFont(fontPath, 13, "")
        sub:SetPoint("LEFT", title, "RIGHT", 6, 0)
        sub:SetTextColor(0.75, 0.75, 0.75, 0.65)
        sub:SetText("(" .. EllesmereUI.Lf("Inherited from %1$s", gname) .. ")")
        local info = detail:CreateFontString(nil, "OVERLAY")
        info:SetFont(fontPath, 12, "")
        info:SetPoint("TOPLEFT", detail, "TOPLEFT", 25, -58)
        info:SetPoint("RIGHT", detail, "RIGHT", -35, 0)
        info:SetJustifyH("LEFT")
        info:SetWordWrap(true)
        info:SetText(EllesmereUI.Lf("Inherited from %1$s. Edit it there, or use the tile toggle to enable or disable it for this spec.", gname))
        info:SetTextColor(0.65, 0.65, 0.65)
        local link = CreateFrame("Button", nil, detail)
        link:SetPoint("TOPLEFT", detail, "TOPLEFT", 25, -108)
        link:SetFrameLevel(detail:GetFrameLevel() + 2)
        local linkFS = link:CreateFontString(nil, "OVERLAY")
        linkFS:SetFont(fontPath, 12, "")
        linkFS:SetPoint("TOPLEFT")
        linkFS:SetText(EllesmereUI.Lf("Edit in %1$s", gname))
        local lac = EllesmereUI.ELLESMERE_GREEN
        if lac then linkFS:SetTextColor(lac.r, lac.g, lac.b, 0.85)
        else linkFS:SetTextColor(0.05, 0.82, 0.62, 0.85) end
        link:SetSize(linkFS:GetStringWidth() + 4, 18)
        link:SetScript("OnEnter", function() linkFS:SetAlpha(1) end)
        link:SetScript("OnLeave", function() linkFS:SetAlpha(0.85) end)
        local jumpKind, jumpGroup, jumpId = pabInhSel.kind, pabInhSel.group, pabInhSel.id
        link:SetScript("OnClick", function()
            pabSpecSel = jumpGroup
            pabSel = { kind = jumpKind, id = jumpId }
            pabInhSel = nil
            EllesmereUI:RefreshPage(true)
        end)
    elseif pabSel then
        if pabSel.id == "default" then
            BuildDefaultBarDetail(detail, fontPath, pabSel.kind == "buff")
        elseif pabSel.kind == "buff" then
            local bar = ns.PAB_GetCustomBuffBar and ns.PAB_GetCustomBuffBar(pabSel.id)
            if bar then BuildBuffBarDetail(detail, fontPath, bar) end
        else
            local bar = ns.PAB_GetCustomDebuffBar and ns.PAB_GetCustomDebuffBar(pabSel.id)
            if bar then BuildDebuffBarDetail(detail, fontPath, bar) end
        end
    end
    end
    if EllesmereUI.ComparePreviewPart then EllesmereUI.ComparePreviewPart(Pane) else Pane() end

    -- Activation overlay (same chrome as the Debuff Manager page's override/activation
    -- overlay): PAB ships disabled, so the whole page sits under a dark cover with a
    -- single enable action until the user opts in. Built LAST so it covers sidebar +
    -- detail; child of outerRoot so every teardown path destroys it.
    if not (ns.PAB_Enabled and ns.PAB_Enabled()) then
        local _, btn = EllesmereUI.BuildActivationOverlay(outerRoot, {
            fontPath = fontPath, width = parentW, title = L("Player Aura Bars"),
            text = L("Replaces Blizzard's default buff and debuff display with fully customizable bars."),
            buttonLabel = L("Enable Player Aura Bars"),
        })
        EllesmereUI._NavTarget("EllesmereUIUnitFrames::Player Aura Bars", "Enable Player Aura Bars", btn)
        btn:SetScript("OnClick", function()
            if ns.PAB_SetEnabled then ns.PAB_SetEnabled(true) end
            EllesmereUI:RefreshPage(true)
        end)
    end

    EllesmereUI._EndRootRender(PAB_RENDER_KEY)
    return 0
end
