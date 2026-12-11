if EUI_CLIENT_BLOCKED then return end

local _, ns = ...
local I = ns._npInternals
if not I or I.broken then return end

local E = {}
ns.NP_ElementPositions = E
local defaults, methods = I.defaults, I.NameplateFrame
local originals, nsOriginals, enabled, profile = {}, {}, false, nil
local PP = EllesmereUI.PP
local kinds = {
    healthText = true, nameText = true, levelBox = true,
    castBar = true, castIcon = true,
    castText = true, castTime = true, castTarget = true,
    raidMarker = true, rareIndicator = true, questIndicator = true,
    questText = true, factionIndicator = true, classPower = true,
}
local slots = {}
for _, slot in ipairs(I.HP_BAR_SLOTS) do
    slots[slot.key] = slot
end

local coreSlotLabels = {
    top = "Top", bottom = "Bottom", left = "Left", right = "Right",
    topleft = "Top Left", topright = "Top Right",
}

E.CoreSlotLabels = coreSlotLabels

local function Value(db, key, fallback)
    local value = db and db[key]
    if value == nil then value = defaults[key] end
    if value == nil then return fallback end
    return value
end

-- Write-only anchor sink: live nameplate regions forbid FrameMeasurement
-- (GetPoint/GetNumPoints) in Forever/Retail, and native layout or recycled frames
-- can replace anchors directly without invalidating a Lua-side cache.
local function PlacePoint(frame, point, relative, relPoint, x, y)
    frame:ClearAllPoints()
    frame:SetPoint(point, relative, relPoint, x, y)
end

local function IsClassic()
    return ns.NP_Classic and ns.NP_Classic() == true or false
end

local function NormalCastIconScale(db)
    local scale = Value(db, "castIconScale", 1)
    return type(scale) == "number" and scale > 0 and scale or 1
end

E.Value = Value
E.IsClassic = IsClassic

local function IsForeverBoxOn(db)
    if not (ns.NP_Forever and ns.NP_Forever() == true) then return false end
    return not (db and db.foreverHideLevelBox)
end

function E.Offset(db, kind)
    local offsets = db and db.elementPositionOffsets
    local point = type(offsets) == "table" and offsets[kind]
    if type(point) ~= "table" then return 0, 0 end
    local x, y = point.x, point.y
    if type(x) ~= "number" or not (x >= -500 and x <= 500) then x = 0 end
    if type(y) ~= "number" or not (y >= -500 and y <= 500) then y = 0 end
    return x, y
end

-- Unified offset reader across elementPositionOffsets (14 kinds) and
-- auraPositionOffsets (5 kinds), shared by runtime and future positioning tools.
function E.ElementOffset(db, kind)
    if kinds[kind] then return E.Offset(db, kind) end
    if ns.NP_AuraPosition then return ns.NP_AuraPosition(db, kind) end
    return 0, 0
end

-- Authoritative Top-slot Name Text width in Independent mode: decoupled from
-- Core Raid Marker, Elite/Rare, Quest, Quest Text, Faction and Top Corner texts,
-- while preserving the intentional inline Name Raid Marker reserve and width %.
function E.IndependentNameWidth(db, barW, nameMarkerShown)
    local pct = Value(db, "enemyNameWidthPct", 100)
    local reserve = nameMarkerShown == true and (Value(db, "nameRaidMarkerSize", 14) + 3) or 0
    return math.max((barW - reserve) * pct / 100, 20)
end

-- Authoritative Top-slot Custom text width when the custom template contains
-- a name token in Independent mode: decoupled from Core Raid Marker,
-- Elite/Rare, Quest, Quest Text, Faction and Top Corner texts, while
-- preserving textSlotTopWidthPct and minimum width 20 across creation,
-- refresh and preview.
function E.IndependentCustomTopNameWidth(db, barW)
    return math.max(barW * Value(db, "textSlotTopWidthPct", 100) / 100, 20)
end

local function EffectiveStaticCastBarOffsetX(db)
    if ns.GetCastBarOffsetX then
        local origWrap = nsOriginals.GetWrapBorderCastbar
        if origWrap and ns.GetWrapBorderCastbar ~= origWrap then
            local wrapped = ns.GetWrapBorderCastbar
            ns.GetWrapBorderCastbar = origWrap
            local okVal, val = pcall(ns.GetCastBarOffsetX)
            ns.GetWrapBorderCastbar = wrapped
            if not okVal then error(val, 0) end
            if type(val) == "number" then return val end
        else
            local val = ns.GetCastBarOffsetX()
            if type(val) == "number" then return val end
        end
    end
    return Value(db, "castBarOffsetX", 0)
end

-- Authoritative static cast-band geometry derived from profile settings alone
-- (configured castBarHeight, effective static castBarOffsetX/Y respecting
-- Wrap Around Castbar, Classic drop and in-width cast icon shrink).
-- Independent of live focus enlargement and Independent offsets.
function E.CastBandGeometry(db)
    local barW = 150 + Value(db, "healthBarWidth", 6)
    local healthH = Value(db, "healthBarHeight", 17)
    local castH = Value(db, "castBarHeight", 17)
    local offsetX = EffectiveStaticCastBarOffsetX(db)
    local offsetY = Value(db, "castBarOffsetY", 0)
    local shiftX, w = 0, barW
    if IsClassic() and ns.NP_ClassicCastLayout then
        local drop
        shiftX, w, drop = ns.NP_ClassicCastLayout(barW, healthH, castH)
        offsetY = offsetY + drop
    elseif Value(db, "showCastIcon", true) and Value(db, "castbarIconInWidth", false)
        and not Value(db, "castIconFullSize", false) then
        local iconW = castH * (Value(db, "castIconScale", 1) or 1)
        w = math.max(1, barW - iconW)
        if not Value(db, "castIconOnRight", false) then shiftX = iconW end
    end
    return w, castH, shiftX, offsetX, offsetY, barW
end

function E.ValidPosition(value)
    if value == nil then return true end
    if type(value) ~= "table" then return false end
    for _, axis in ipairs({ "x", "y" }) do
        local v = value[axis]
        if type(v) ~= "number" or not (v >= -500 and v <= 500) or v ~= math.floor(v) then return false end
    end
    return true
end

function E.Supports(kind) return kinds[kind] == true end

local arrowModes = { auto = true, healthBar = true, independent = true }
E.ArrowModes = arrowModes
local slotGrowths = { left = true, right = true, up = true }
E.SlotGrowths = slotGrowths

local castKeys = { castText = "castName", castTime = "castTimer", castTarget = "castTarget" }
E.CastKeys = castKeys

function E.CastBarDetached(db)
    if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return false end
    local x, y = E.Offset(db, "castBar")
    return x ~= 0 or y ~= 0
end

local function LegacyCastIconOrigin(db)
    return math.floor(EffectiveStaticCastBarOffsetX(db) + 0.5),
        math.floor(Value(db, "castBarOffsetY", 0) + 0.5)
end

local function CastIconDelta(db)
    local x, y = E.Offset(db, "castIcon")
    local offsets = db and db.elementPositionOffsets
    local point = type(offsets) == "table" and offsets.castIcon
    if type(point) ~= "table" then return x, y end
    local bx, by = point.castBarX, point.castBarY
    if type(bx) ~= "number" or type(by) ~= "number" then bx, by = LegacyCastIconOrigin(db) end
    return x - bx, y - by
end

function E.CastIconDetached(db)
    if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return false end
    local bx, by = E.Offset(db, "castBar")
    local ix, iy = CastIconDelta(db)
    local anchors = E.Anchors
    return bx ~= ix or by ~= iy or anchors.Get(db, "castIcon") ~= nil or anchors.Get(db, "castBar") ~= nil
end

function E.ActiveCoreSlot(db, kind)
    local pos
    if kind == "debuffs" then pos = Value(db, "debuffSlot", "top")
    elseif kind == "buffs" then pos = Value(db, "buffSlot", "none")
    elseif kind == "cc" then
        if Value(db, "debuffIncludeCC", false) == true then pos = Value(db, "debuffSlot", "top")
        else pos = Value(db, "ccSlot", "none") end
    elseif kind == "raidMarker" then pos = Value(db, "raidMarkerPos", "none")
    elseif kind == "rareIndicator" then
        if Value(db, "classificationHideRare", false) == true then return nil end
        pos = Value(db, "classificationSlot", "none")
    elseif kind == "questIndicator" then
        if ns.NP_QuestIconOn then
            if not ns.NP_QuestIconOn(db) then return nil end
            pos = Value(db, "classificationSlot", "none")
        else
            if Value(db, "classificationHideQuest", false) == true then return nil end
            pos = Value(db, "classificationSlot", "none")
        end
    elseif kind == "questText" then
        pos = ns.NP_GetQuestTextSlot and ns.NP_GetQuestTextSlot(db) or Value(db, "questTextSlot", "none")
    elseif kind == "factionIndicator" then
        if Value(db, "classificationIncludeFaction", false) == true then
            pos = Value(db, "classificationSlot", "none")
        else
            pos = Value(db, "factionSlot", "none")
        end
    end
    if not pos or pos == "none" or not coreSlotLabels[pos] then return nil end
    return pos, coreSlotLabels[pos]
end

local DEFAULT_CORE_SLOTS = {
    debuffs = "top", buffs = "top", cc = "top",
    raidMarker = "top", rareIndicator = "left",
    questIndicator = "left", questText = "left", factionIndicator = "left",
}

-- Deterministic logical slot for a core element even when disabled/hidden (RC2-BUG-02):
-- active slot -> independentLastSlots -> shared native slot -> deterministic default.
function E.LogicalCoreSlot(db, kind)
    local pos = E.ActiveCoreSlot(db, kind)
    if pos then return pos end
    if db and type(db.independentLastSlots) == "table" then
        local saved = db.independentLastSlots[kind]
        if saved and saved ~= "none" and coreSlotLabels[saved] then
            return saved
        end
    end
    if kind == "rareIndicator" or kind == "questIndicator" then
        local cs = Value(db, "classificationSlot", "none")
        if cs and cs ~= "none" and coreSlotLabels[cs] then return cs end
    elseif kind == "factionIndicator" then
        local fs = Value(db, "factionSlot", "none")
        if fs and fs ~= "none" and coreSlotLabels[fs] then return fs end
        local cs = Value(db, "classificationSlot", "none")
        if cs and cs ~= "none" and coreSlotLabels[cs] then return cs end
    elseif kind == "raidMarker" then
        local rs = Value(db, "raidMarkerPos", "none")
        if rs and rs ~= "none" and coreSlotLabels[rs] then return rs end
    end
    return DEFAULT_CORE_SLOTS[kind] or "left"
end

-- Slot Independence (C2): per-element Raise Strata, Aura Growth, and Size
-- decoupling in Independent mode (additive, zero-cost when Slot Based OFF).
do
    local STRATA_KINDS = {
        debuffs = true, buffs = true, cc = true, raidMarker = true,
        rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
    }
    local GROWTH_KINDS = { debuffs = true, buffs = true, cc = true }
    local SIZE_KEY = {
        debuffs = "debuffCoreSize", buffs = "buffCoreSize", ccs = "ccCoreSize",
        raidmarker = "raidMarkerCoreSize", rare = "rareCoreSize",
        quest = "questCoreSize", faction = "factionCoreSize",
    }
    local NONE_KEY = {
        debuffs = "debuffIconSize", buffs = "buffIconSize", ccs = "ccIconSize",
        raidmarker = "raidMarkerSize", rare = "rareEliteIconSize", quest = "rareEliteIconSize",
    }
    local NONE_LAST = { debuffs = 26, buffs = 24, ccs = 24, raidmarker = 24, rare = 20, quest = 20, faction = 20 }

    function E.SupportsStrataOverride(kind) return STRATA_KINDS[kind] == true end
    function E.SupportsGrowthOverride(kind) return GROWTH_KINDS[kind] == true end

    function E.ElementRaiseStrata(db, kind)
        if not (db and STRATA_KINDS[kind]) then return false end
        if db.independentAuraPositions == true and db.auraPositionSchema == 2 then
            local ov = db.elementStrataOverrides
            if type(ov) == "table" and type(ov[kind]) == "boolean" then
                return ov[kind]
            end
        end
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        return Value(db, pos .. "SlotRaiseStrata", false) == true
    end

    function E.HasExplicitGrowth(db, kind)
        if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2 and GROWTH_KINDS[kind]) then
            return false
        end
        local ov = db.elementGrowthOverrides
        return type(ov) == "table" and slotGrowths[ov[kind]] == true
    end

    function E.ElementGrowth(db, kind, slotVal)
        if db and db.independentAuraPositions == true and db.auraPositionSchema == 2 and GROWTH_KINDS[kind] then
            local ov = db.elementGrowthOverrides
            if type(ov) == "table" and slotGrowths[ov[kind]] then
                return ov[kind]
            end
        end
        local pos = slotVal or (db and E.ActiveCoreSlot(db, kind))
        if pos == "topleft" or pos == "topright" then
            return Value(db, pos .. "SlotGrowth", pos == "topleft" and "left" or "right")
        elseif pos == "left" then
            return "left"
        end
        return "right"
    end

    function E.IndependentElementSize(elem, db)
        local d = db or profile
        local key = SIZE_KEY[elem]
        local v = key and d and d[key]
        if type(v) == "number" then return v end
        local nk = NONE_KEY[elem]
        return (nk and defaults[nk]) or NONE_LAST[elem] or 24
    end

    local CORE_SIZE_ELEM = {
        raidMarker = "raidmarker",
        rareIndicator = "rare",
        questIndicator = "quest",
        factionIndicator = "faction",
    }

    function E.CoreIndicatorLogicalSize(kind, db, isPreview)
        local elem = CORE_SIZE_ELEM[kind]
        if not elem then return nil, nil end
        local sz = E.IndependentElementSize(elem, db)
        local s = isPreview and sz or PP.Scale(sz)
        return s, s
    end
end

-- Universal Anchor Engine (C3): safe, deterministic, same-nameplate element-to-element
-- anchoring with cycle rejection, Midnight 12.1+ DisableUntrustedLayoutScriptsTemplate
-- compatibility matrix, precompiled topological order (zero per-frame graph rebuilds,
-- zero OnUpdate/polling, zero global Unlock Mode registration).
do
    local A = {}
    E.Anchors = A

    local POINTS = {
        TOPLEFT = true, TOP = true, TOPRIGHT = true,
        LEFT = true, CENTER = true, RIGHT = true,
        BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
    }
    local POINT_ORDER = {
        "TOPLEFT", "TOP", "TOPRIGHT",
        "LEFT", "CENTER", "RIGHT",
        "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT",
    }
    local POINT_LABELS = {
        TOPLEFT = "Top Left", TOP = "Top", TOPRIGHT = "Top Right",
        LEFT = "Left", CENTER = "Center", RIGHT = "Right",
        BOTTOMLEFT = "Bottom Left", BOTTOM = "Bottom", BOTTOMRIGHT = "Bottom Right",
    }
    -- Allowed children (healthBar is fixed root; healthText/kick/SETTINGS_ONLY excluded)
    local ALLOWED_CHILDREN = {
        nameText = true, levelBox = true,
        castBar = true, castIcon = true, castText = true, castTime = true, castTarget = true,
        raidMarker = true, rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
        debuffs = true, buffs = true, cc = true, classPower = true, arrows = true,
    }
    -- Allowed non-root parents (aura containers excluded: UntrustedLayoutScriptExecution in WoW 12.1+;
    -- healthText/classPower/arrows/kick/SETTINGS_ONLY excluded: multi-region or external ownership).
    local ALLOWED_PARENTS = {
        nameText = true, levelBox = true,
        castBar = true, castIcon = true, castText = true, castTime = true, castTarget = true,
        raidMarker = true, rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
    }
    local PARENT_ORDER = {
        "healthBar",
        "nameText", "levelBox",
        "castBar", "castIcon", "castText", "castTime", "castTarget",
        "raidMarker", "rareIndicator", "questIndicator", "questText", "factionIndicator",
    }

    A.POINTS = POINTS
    A.POINT_ORDER = POINT_ORDER
    A.POINT_LABELS = POINT_LABELS
    A.ALLOWED_CHILDREN = ALLOWED_CHILDREN
    A.ALLOWED_PARENTS = ALLOWED_PARENTS
    A.PARENT_ORDER = PARENT_ORDER

    local function SafeNumber(v)
        if _G.issecretvalue and _G.issecretvalue(v) then return nil end
        if type(v) ~= "number" or v ~= v or math.abs(v) == math.huge then return nil end
        return v
    end
    A.SafeNumber = SafeNumber

    function A.CanBeChild(kind)
        if kind == "levelBox" and not (EllesmereUI and EllesmereUI.IS_FOREVER == true) then
            return ALLOWED_CHILDREN[kind] == true
        end
        return ALLOWED_CHILDREN[kind] == true
    end

    function A.CanBeParent(kind)
        return kind == "healthBar" or ALLOWED_PARENTS[kind] == true
    end

    function A.ValidateEntry(childKind, entry)
        if not ALLOWED_CHILDREN[childKind] then return false, "invalid_child" end
        if entry == nil then return true end
        if type(entry) ~= "table" then return false, "invalid_entry" end
        for k in pairs(entry) do
            if k ~= "parent" and k ~= "point" and k ~= "relPoint" and k ~= "x" and k ~= "y" then
                return false, "unknown_key"
            end
        end
        local parent = entry.parent
        if not ALLOWED_PARENTS[parent] or parent == childKind then return false, "invalid_parent" end
        if not POINTS[entry.point] or not POINTS[entry.relPoint] then return false, "invalid_point" end
        local x, y = SafeNumber(entry.x), SafeNumber(entry.y)
        if not x or not y or x < -500 or x > 500 or y < -500 or y > 500
            or x ~= math.floor(x) or y ~= math.floor(y) then
            return false, "invalid_offset"
        end
        return true
    end

    function A.WouldCycle(anchorsMap, childKind, newParent)
        if not childKind then return true end
        if newParent == nil or newParent == "healthBar" then return false end
        if newParent == childKind then return true end
        if type(anchorsMap) ~= "table" then return false end
        local cur = newParent
        local depth = 0
        while cur and depth <= 32 do
            if cur == childKind then return true end
            local entry = anchorsMap[cur]
            if type(entry) ~= "table" then return false end
            cur = entry.parent
            depth = depth + 1
        end
        return depth > 32
    end

    function A.Get(db, kind)
        if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return nil end
        local map = db.elementAnchors
        if type(map) ~= "table" then return nil end
        local entry = map[kind]
        if type(entry) ~= "table" then return nil end
        if not A.ValidateEntry(kind, entry) then return nil end
        return entry
    end

    local POINT_U = {
        TOPLEFT = -0.5, TOP = 0, TOPRIGHT = 0.5,
        LEFT = -0.5, CENTER = 0, RIGHT = 0.5,
        BOTTOMLEFT = -0.5, BOTTOM = 0, BOTTOMRIGHT = 0.5,
    }
    local POINT_V = {
        TOPLEFT = 0.5, TOP = 0.5, TOPRIGHT = 0.5,
        LEFT = 0, CENTER = 0, RIGHT = 0,
        BOTTOMLEFT = -0.5, BOTTOM = -0.5, BOTTOMRIGHT = -0.5,
    }
    local CORE_INDICATOR_LIFT = {
        raidMarker = 0, rareIndicator = 2, questIndicator = 2, factionIndicator = 2,
    }

    local compiledOrder = {}
    local compiledMap = {}
    local compiledParents = {}
    local compiledCount = 0

    local function BuildOrder(db, outOrder, outMap, outParents, outRootParents)
        local n = 0
        if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return 0, 0 end
        local map = db.elementAnchors
        if type(map) ~= "table" then return 0, 0 end
        local keys = {}
        for child, entry in pairs(map) do
            if A.ValidateEntry(child, entry) then
                keys[#keys + 1] = child
            end
        end
        if #keys == 0 then return 0, 0 end
        table.sort(keys)
        local state = {}
        local function Emit(node, depth)
            if depth > 32 then return false end
            local st = state[node]
            if st == 1 then return false end
            if st == 2 then return true end
            local entry = map[node]
            if not (entry and A.ValidateEntry(node, entry)) then
                state[node] = 2
                return true
            end
            state[node] = 1
            if entry.parent and map[entry.parent] then
                if not Emit(entry.parent, depth + 1) then
                    state[node] = 2
                    return false
                end
            end
            state[node] = 2
            n = n + 1
            outOrder[n] = node
            outMap[node] = entry
            return true
        end
        for i = 1, #keys do
            Emit(keys[i], 0)
        end
        local rootCount = 0
        if outParents then
            for i = 1, n do
                local pKind = outMap[outOrder[i]].parent
                if pKind and not outParents[pKind] then
                    outParents[pKind] = true
                    if outRootParents and not outMap[pKind] and pKind ~= "healthBar" then
                        rootCount = rootCount + 1
                        outRootParents[rootCount] = pKind
                    end
                end
            end
        end
        return n, rootCount
    end

    function A.Compile(db)
        for i = 1, compiledCount do
            compiledMap[compiledOrder[i]] = nil
            compiledOrder[i] = nil
        end
        for k in pairs(compiledParents) do compiledParents[k] = nil end
        compiledCount = BuildOrder(db, compiledOrder, compiledMap, compiledParents)
        return compiledCount
    end

    function A.ResolvePlateRegion(plate, kind)
        if not plate then return nil end
        if kind == "healthBar" then return plate.health
        elseif kind == "nameText" then return plate.name
        elseif kind == "levelBox" then return plate._fvLevelBox or plate._fvLevelBoxSpare
        elseif kind == "castBar" then return plate.cast
        elseif kind == "castIcon" then return plate.castIconFrame
        elseif kind == "castText" then return plate.castName
        elseif kind == "castTime" then return plate.castTimer
        elseif kind == "castTarget" then return plate.castTarget
        elseif kind == "raidMarker" then return plate.raidFrame
        elseif kind == "rareIndicator" then return plate.classFrame
        elseif kind == "questIndicator" then return plate.questFrame
        elseif kind == "questText" then return plate.questTextFrame
        elseif kind == "factionIndicator" then return plate.factionFrame
        elseif kind == "debuffs" or kind == "buffs" or kind == "cc" then
            return ns.NP_GetPlateAuraContainer and ns.NP_GetPlateAuraContainer(plate, kind) or nil
        end
        return nil
    end

    function A.ResolvePreviewRegion(pv, kind)
        if not pv then return nil end
        if kind == "healthBar" then return pv._health
        elseif kind == "nameText" then return pv._nameFS
        elseif kind == "levelBox" then return pv._fvLevelBox
        elseif kind == "castBar" then return pv._cast
        elseif kind == "castIcon" then return pv._castIconFrame
        elseif kind == "castText" then return pv._castNameFS
        elseif kind == "castTime" then return pv._castTimerFS
        elseif kind == "castTarget" then return pv._castTargetFS
        elseif kind == "raidMarker" then return pv._raidFrame
        elseif kind == "rareIndicator" then return pv._classIcon
        elseif kind == "questIndicator" then return pv._questIcon
        elseif kind == "questText" then return pv._questTextFrame
        elseif kind == "factionIndicator" then return pv._factionIcon
        end
        return nil
    end

    -- Hidden-parent placement is installed after the element placers are defined.
    A._placeRootParent = nil

    local function SyncHiddenParentSize(target, kind, frame, db, isPreview)
        if not frame then return end
        local w, h = E.CoreIndicatorLogicalSize(kind, db, isPreview)
        if w and h and frame.SetSize then
            frame:SetSize(w, h)
            return
        end
        if isPreview and kind == "questText" and target and target._qt and frame.SetSize then
            local curW = frame.GetWidth and SafeNumber(frame:GetWidth()) or 0
            local curH = frame.GetHeight and SafeNumber(frame:GetHeight()) or 0
            if not (curW and curW > 0 and curH and curH > 0) then
                local fs = target._qt.fs
                local textSize = (ns.NP_QuestTextSize and ns.NP_QuestTextSize(db)) or Value(db, "questObjectiveTextSize", 11)
                local fw = (fs and fs.GetStringWidth and SafeNumber(fs:GetStringWidth())) or 0
                local fh = (fs and fs.GetStringHeight and SafeNumber(fs:GetStringHeight())) or 0
                frame:SetSize(math.max(math.ceil(fw), math.max(12, textSize * 2)), math.max(math.ceil(fh), math.max(10, textSize)))
            end
        end
    end

    local function EnsureHiddenRootParents(target, db, rootList, rootCount, isPreview)
        if rootCount == 0 or not target then return end
        local resolve = isPreview and A.ResolvePreviewRegion or A.ResolvePlateRegion
        for i = 1, rootCount do
            local pKind = rootList[i]
            local pFrame = resolve(target, pKind)
            if pFrame and pFrame.IsShown and not pFrame:IsShown() then
                SyncHiddenParentSize(target, pKind, pFrame, db, isPreview)
                if A._placeRootParent then
                    A._placeRootParent(target, pKind, pFrame, db, isPreview)
                end
            end
        end
    end

    -- Exact deterministic virtual geometry when a lazy live parent frame (e.g. plate.questFrame
    -- or plate.factionFrame) has never been created on this plate (RC2-BUG-02).
    -- Never creates extra frames, never reads secret values, never fabricates dynamic text width.
    local function ResolveVirtualAnchorTarget(target, parentKind, relPoint, db, map, isPreview, depth)
        if depth > 16 or not (target and parentKind) then return nil end
        local w, h = E.CoreIndicatorLogicalSize(parentKind, db, isPreview)
        if not (w and h) then return nil end
        local ru, rv = POINT_U[relPoint], POINT_V[relPoint]
        if not (ru and rv) then return nil end
        local parentEntry = map and map[parentKind]
        if parentEntry then
            local bu, bv = POINT_U[parentEntry.point], POINT_V[parentEntry.point]
            if not (bu and bv) then return nil end
            local resolve = isPreview and A.ResolvePreviewRegion or A.ResolvePlateRegion
            local gpFrame = resolve(target, parentEntry.parent)
            local stepX = isPreview and parentEntry.x or PP.Scale(parentEntry.x)
            local stepY = isPreview and parentEntry.y or PP.Scale(parentEntry.y)
            if gpFrame then
                return gpFrame, parentEntry.relPoint, stepX + (ru - bu) * w, stepY + (rv - bv) * h
            end
            local anc, ancRel, gx, gy = ResolveVirtualAnchorTarget(target, parentEntry.parent, parentEntry.relPoint, db, map, isPreview, depth + 1)
            if not anc then return nil end
            return anc, ancRel, gx + stepX + (ru - bu) * w, gy + stepY + (rv - bv) * h
        end
        local health = isPreview and target._health or target.health
        if not health then return nil end
        local pos = E.LogicalCoreSlot(db, parentKind)
        local lift = CORE_INDICATOR_LIFT[parentKind] or 2
        local basePt, healthRelPt, bx, by = E.CoreIndicatorAnchorSpec(pos, parentKind, db, lift)
        if not (basePt and healthRelPt) then return nil end
        local bu, bv = POINT_U[basePt], POINT_V[basePt]
        if not (bu and bv) then return nil end
        return health, healthRelPt, bx + (ru - bu) * w, by + (rv - bv) * h
    end

    local function ResolveAnchorTarget(target, parentKind, relPoint, db, map, isPreview)
        local resolve = isPreview and A.ResolvePreviewRegion or A.ResolvePlateRegion
        local parentFrame = resolve(target, parentKind)
        if parentFrame then
            return parentFrame, relPoint, 0, 0
        end
        return ResolveVirtualAnchorTarget(target, parentKind, relPoint, db, map, isPreview, 0)
    end

    local function ApplyArrowsToParent(target, leftArrow, rightArrow, entry, db, map, isPreview)
        if not (leftArrow and rightArrow) then return false end
        local lFrame, lRel, lx, ly = ResolveAnchorTarget(target, entry.parent, "LEFT", db, map, isPreview)
        local rFrame, rRel, rx, ry = ResolveAnchorTarget(target, entry.parent, "RIGHT", db, map, isPreview)
        if not (lFrame and rFrame) then return false end
        local spacing = E.ArrowSpacing(db)
        local ax = isPreview and entry.x or PP.Scale(entry.x)
        local ay = isPreview and entry.y or PP.Scale(entry.y)
        local sp = PP.Scale(8 + spacing)
        leftArrow:ClearAllPoints()
        leftArrow:SetPoint("RIGHT", lFrame, lRel, lx - sp + ax, ly + ay)
        rightArrow:ClearAllPoints()
        rightArrow:SetPoint("LEFT", rFrame, rRel, rx + sp + ax, ry + ay)
        return true
    end

    local function ApplyPreviewClassPower(pv, anchorFrame, anchorRelPt, ex, ey, entry)
        local bar, pips, energy = pv._cpBar, pv._cpPips, pv._cpEnergy
        local x, y = ex + entry.x, ey + entry.y
        if bar and bar:IsShown() then
            PlacePoint(bar, entry.point, anchorFrame, anchorRelPt, x, y)
            return
        end
        local first = pips and pips[1]
        if not (first and first:IsShown()) then return end
        local left, bottom = first:GetLeft(), first:GetBottom()
        if not (left and bottom) then return end
        local right = first:GetRight()
        for i = 2, #pips do
            if pips[i]:IsShown() then right = pips[i]:GetRight() or right end
        end
        local width, height = right - left, first:GetHeight()
        x = x - (POINT_U[entry.point] + 0.5) * width
        y = y - (POINT_V[entry.point] + 0.5) * height
        -- Capture the other pip and energy offsets before moving the leading pip.
        for i = 2, #pips do
            local pip = pips[i]
            if pip:IsShown() then
                local px, py = pip:GetLeft(), pip:GetBottom()
                if px and py then PlacePoint(pip, "BOTTOMLEFT", anchorFrame, anchorRelPt, x + px - left, y + py - bottom) end
            end
        end
        if energy and energy:IsShown() then
            local px, py = energy:GetLeft(), energy:GetBottom()
            if px and py then PlacePoint(energy, "BOTTOMLEFT", anchorFrame, anchorRelPt, x + px - left, y + py - bottom) end
        end
        PlacePoint(first, "BOTTOMLEFT", anchorFrame, anchorRelPt, x, y)
    end

    local function PlaceLiveAnchor(frame, kind, db, point, parent, relative, x, y)
        if kind == "castIcon" and not IsClassic() and Value(db, "castIconFullSize", false) ~= true then
            -- Stored anchor offsets use plate units; SetPoint uses the icon's own scale.
            local scale = NormalCastIconScale(db)
            x, y = x / scale, y / scale
        end
        PlacePoint(frame, point, parent, relative, x, y)
    end

    local function EnsureHiddenParent(plate, kind, db, depth)
        if depth > 16 or kind == "healthBar" then return end
        local frame = A.ResolvePlateRegion(plate, kind)
        if frame and (not frame.IsShown or frame:IsShown()) then return end
        local entry = compiledMap[kind]
        if entry then EnsureHiddenParent(plate, entry.parent, db, depth + 1) end
        if not frame then return end
        SyncHiddenParentSize(plate, kind, frame, db, false)
        if entry then
            local parent, relative, x, y = ResolveAnchorTarget(plate, entry.parent, entry.relPoint, db, compiledMap, false)
            if parent and parent ~= frame then
                PlaceLiveAnchor(frame, kind, db, entry.point, parent, relative, x + PP.Scale(entry.x), y + PP.Scale(entry.y))
            end
        elseif A._placeRootParent then
            A._placeRootParent(plate, kind, frame, db, false)
        end
    end

    local function LiveTarget(plate, kind, db, relativePoint, skipParent)
        local entry = compiledMap[kind]
        if not entry then return end
        if not skipParent then EnsureHiddenParent(plate, entry.parent, db, 0) end
        local parent, relative, x, y = ResolveAnchorTarget(plate, entry.parent, relativePoint or entry.relPoint, db, compiledMap, false)
        if not parent then return end
        return parent, relative, x + PP.Scale(entry.x), y + PP.Scale(entry.y), entry.point
    end

    function A.PlaceRegion(plate, frame, kind, db)
        if not frame then return false end
        local d = db or profile
        local parent, relative, x, y, point = LiveTarget(plate, kind, d)
        if not parent or parent == frame then return false end
        PlaceLiveAnchor(frame, kind, d, point, parent, relative, x, y)
        return true
    end

    A.ApplyAuraContainer = A.PlaceRegion

    function A.PlaceHiddenParent(plate, kind)
        if compiledParents[kind] then EnsureHiddenParent(plate, kind, profile, 0) end
    end

    function A.ClassPowerAnchor(plate)
        local parent, relative, x, y, point = LiveTarget(plate, "classPower", profile)
        if parent then return parent, relative, x, y, point, POINT_U[point], POINT_V[point] end
    end

    function A.PlaceArrow(plate, arrow, side, aw, ah, db)
        local left = side == "left"
        -- The native pair calls left first, then right.
        local parent, relative, x, y = LiveTarget(plate, "arrows", db, left and "LEFT" or "RIGHT", not left)
        if not parent then return false end
        local gap = PP.Scale(8 + aw / 2 + E.ArrowSpacing(db))
        x = x + (left and -gap or gap)
        local half = PP.Scale(ah / 2)
        arrow:ClearAllPoints()
        arrow:SetPoint("TOP", parent, relative, x, y + half)
        arrow:SetPoint("BOTTOM", parent, relative, x, y - half)
        return true
    end

    -- A lazy parent can replace a virtual target or a missing text frame.
    -- Rebind only paths that used that missing parent; existing frame links follow it.
    function A.RebindChildren(plate, kind)
        if not compiledParents[kind] then return end
        for i = 1, compiledCount do
            local child = compiledOrder[i]
            local parent = compiledMap[child].parent
            while parent ~= kind and compiledMap[parent] and not A.ResolvePlateRegion(plate, parent) do
                parent = compiledMap[parent].parent
            end
            if parent == kind then
                if child == "arrows" then
                    ns.PositionArrowsOutsideAuras(plate)
                elseif child == "classPower" then
                    if plate == ns._cachedTargetPlate then ns.NP_UpdateClassPowerOnPlate(plate) end
                else
                    A.PlaceRegion(plate, A.ResolvePlateRegion(plate, child), child, profile)
                end
            end
        end
    end

    local previewOrder, previewMap, previewParents, previewRootParents, PREVIEW_ROWS

    function A.ApplyForPreview(pv, db)
        if not (pv and db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return end
        if type(db.elementAnchors) ~= "table" then return end
        if not previewOrder then
            previewOrder, previewMap, previewParents, previewRootParents = {}, {}, {}, {}
            PREVIEW_ROWS = { debuffs = "_debuffs", buffs = "_buffs", cc = "_ccs" }
        end
        for k in pairs(previewMap) do previewMap[k] = nil end
        for i = 1, #previewOrder do previewOrder[i] = nil end
        for k in pairs(previewParents) do previewParents[k] = nil end
        for i = 1, #previewRootParents do previewRootParents[i] = nil end
        local count, rootCount = BuildOrder(db, previewOrder, previewMap, previewParents, previewRootParents)
        if count == 0 then return end
        EnsureHiddenRootParents(pv, db, previewRootParents, rootCount, true)
        for i = 1, count do
            local childKind = previewOrder[i]
            local entry = previewMap[childKind]
            if entry then
                if PREVIEW_ROWS[childKind] then
                    local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(pv, entry.parent, entry.relPoint, db, previewMap, true)
                    local icons = pv[PREVIEW_ROWS[childKind]]
                    if anchorFrame and type(icons) == "table" and icons[1] and icons[1]:IsShown() then
                        local first = icons[1]
                        local fallbackSz = E.IndependentElementSize(childKind == "cc" and "ccs" or childKind, db)
                        local w = (first.GetWidth and SafeNumber(first:GetWidth())) or fallbackSz
                        local h = (first.GetHeight and SafeNumber(first:GetHeight())) or fallbackSz
                        local gapKey = childKind == "cc" and "ccSpacing" or (childKind == "buffs" and "buffSpacing" or "debuffSpacing")
                        local gap = Value(db, gapKey, 4)
                        local growth = E.ElementGrowth(db, childKind)
                        first:ClearAllPoints()
                        first:SetPoint(entry.point, anchorFrame, anchorRelPt, ex + entry.x, ey + entry.y)
                        for idx = 2, #icons do
                            local ic = icons[idx]
                            if ic and ic:IsShown() then
                                local step = idx - 1
                                ic:ClearAllPoints()
                                if growth == "up" then
                                    ic:SetPoint("BOTTOMLEFT", first, "BOTTOMLEFT", 0, step * (h + gap))
                                elseif growth == "left" then
                                    ic:SetPoint("BOTTOMRIGHT", first, "BOTTOMRIGHT", -step * (w + gap), 0)
                                else
                                    ic:SetPoint("BOTTOMLEFT", first, "BOTTOMLEFT", step * (w + gap), 0)
                                end
                            end
                        end
                    end
                elseif childKind == "arrows" and pv._arrows then
                    ApplyArrowsToParent(pv, pv._arrows.left, pv._arrows.right, entry, db, previewMap, true)
                elseif childKind == "classPower" then
                    local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(pv, entry.parent, entry.relPoint, db, previewMap, true)
                    if anchorFrame then
                        ApplyPreviewClassPower(pv, anchorFrame, anchorRelPt, ex, ey, entry)
                    end
                else
                    local childFrame = A.ResolvePreviewRegion(pv, childKind)
                    local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(pv, entry.parent, entry.relPoint, db, previewMap, true)
                    if childFrame and anchorFrame and anchorFrame ~= childFrame then
                        local isHiddenParent = childFrame.IsShown and not childFrame:IsShown() and previewParents[childKind] == true
                        if not childFrame.IsShown or childFrame:IsShown() or isHiddenParent then
                            if isHiddenParent then
                                SyncHiddenParentSize(pv, childKind, childFrame, db, true)
                            end
                            PlacePoint(childFrame, entry.point, anchorFrame, anchorRelPt, ex + entry.x, ey + entry.y)
                        end
                    end
                end
            end
        end
    end
end

local ARROW_ATTACH_GAP = 12

function E.ArrowAnchorMode(db)
    local m = db and db.independentArrowMode
    if m and arrowModes[m] then return m end
    return "auto"
end

function E.ArrowSpacing(db)
    local s = db and db.independentArrowSpacing
    if type(s) == "number" and s >= -100 and s <= 250 and s == math.floor(s) then return s end
    return 0
end

function E.LevelBoxArrowReserve(db, side, ay, ah)
    if not IsForeverBoxOn(db) then return 0 end
    local L = ns.NP_FOREVER_LVL
    if not L then return 0 end
    local barW = 150 + Value(db, "healthBarWidth", 6)
    local barH = Value(db, "healthBarHeight", 17)
    local boxW, boxH = L.w or 28, barH + (L.pad or 5)
    local lx, ly = E.Offset(db, "levelBox")
    ay, ah = ay or 0, ah or 16
    local boxBottom = 0.5 + ly - boxH * 0.5
    local boxTop = 0.5 + ly + boxH * 0.5
    local arrowBottom = ay - ah * 0.5
    local arrowTop = ay + ah * 0.5
    if not (boxBottom < arrowTop and boxTop > arrowBottom) then return 0 end
    local halfW = barW * 0.5
    local boxLeft = halfW + (L.gap or 5) + lx
    local boxRight = boxLeft + boxW
    if side == "right" then
        if boxLeft >= halfW - boxW * 0.5 and boxLeft <= halfW + ARROW_ATTACH_GAP then
            return math.max(0, boxRight - halfW)
        end
    elseif side == "left" then
        if boxRight <= -halfW + boxW * 0.5 and boxRight >= -halfW - ARROW_ATTACH_GAP then
            return math.max(0, -halfW - boxLeft)
        end
    end
    return 0
end

function E.CastIconArrowReserve(db, plate, side, ay, ah, isPreview)
    if IsClassic() or Value(db, "showCastIcon", true) ~= true then return 0 end
    if E.CastIconDetached(db) then return 0 end
    local onRight = Value(db, "castIconOnRight", false) == true
    local barH = Value(db, "healthBarHeight", 17)
    local castH = Value(db, "castBarHeight", 17)
    ay, ah = ay or 0, ah or 16
    if Value(db, "castIconFullSize", false) == true then
        if (side == "right") ~= onRight then return 0 end
        if not isPreview and plate and plate.cast and not plate.cast:IsShown() then return 0 end
        local mid = barH * 0.5 + ay
        local castBottom = (not isPreview and plate and plate._castDrop)
            or (Value(db, "castBarOffsetY", 0) - castH)
        local iconY = Value(db, "castIconOffsetY", 0)
        local _, barDY = E.Offset(db, "castBar")
        local top = barH + iconY + Value(db, "castBarOffsetY", 0) + barDY
        if (mid - ah * 0.5) < top and (castBottom + iconY) < (mid + ah * 0.5) then
            return barH + castH
        end
        return 0
    end
    if side == "right" and onRight and Value(db, "castbarIconInWidth", false) ~= true then
        return castH * (Value(db, "castIconScale", 1) or 1)
    end
    return 0
end

function E.ArrowSidePush(db, plate, side, ay, ah, isPreview)
    local mode = E.ArrowAnchorMode(db)
    local spacing = E.ArrowSpacing(db)
    if mode == "independent" then return spacing end
    local base = 0
    if IsClassic() and ns.NP_ClassicBarReserve then
        local cL, cR = ns.NP_ClassicBarReserve()
        base = side == "right" and (cR or 0) or (cL or 0)
    end
    if mode == "healthBar" then return base + spacing end
    return base
        + E.LevelBoxArrowReserve(db, side, ay, ah)
        + E.CastIconArrowReserve(db, plate, side, ay, ah, isPreview)
        + spacing
end

local arrowCache = {}
function E.PrepareArrowPosition(active, db, dx, dy)
    if not active then
        return ns.NP_PrepareArrowPosition and ns.NP_PrepareArrowPosition(false, 0, 0) or nil
    end
    dx, dy = dx or 0, dy or 0
    local mode = E.ArrowAnchorMode(db)
    local spacing = E.ArrowSpacing(db)
    local lx, ly = E.Offset(db, "levelBox")
    local ix, iy = E.Offset(db, "castIcon")
    local key = tostring(dx) .. ":" .. tostring(dy) .. ":" .. mode .. ":" .. tostring(spacing)
        .. ":" .. tostring(lx) .. ":" .. tostring(ly) .. ":" .. tostring(ix) .. ":" .. tostring(iy)
        .. ":" .. tostring(IsForeverBoxOn(db)) .. ":" .. tostring(Value(db, "castIconFullSize", false))
        .. ":" .. tostring(Value(db, "castIconOnRight", false)) .. ":" .. tostring(Value(db, "showCastIcon", true))
    if arrowCache.key ~= key or not arrowCache.fn then
        arrowCache.key = key
        local offsetX, offsetY = dx, dy
        arrowCache.fn = function(plate, arrow, side, _, aw, ah)
            local d = profile or db
            if E.Anchors.PlaceArrow(plate, arrow, side, aw, ah, d) then
                PP.Width(arrow, aw)
                return
            end
            local barH = ns.GetHealthBarHeight and ns.GetHealthBarHeight() or Value(d, "healthBarHeight", 17)
            local x = 8 + aw / 2 + E.ArrowSidePush(d, plate, side, offsetY, ah, false)
            local vdy = (ah - barH) / 2
            local edge = side == "left" and "LEFT" or "RIGHT"
            if side == "left" then x = -x end
            arrow:ClearAllPoints()
            arrow:SetPoint("TOP", plate.health, "TOP" .. edge, PP.Scale(x) + offsetX, PP.Scale(vdy) + offsetY)
            arrow:SetPoint("BOTTOM", plate.health, "BOTTOM" .. edge, PP.Scale(x) + offsetX, PP.Scale(-vdy) + offsetY)
            if PP.Width then PP.Width(arrow, aw) else arrow:SetWidth(aw) end
        end
    end
    return arrowCache.fn
end

local function PlateCastHeight(plate, db)
    local ch = Value(db, "castBarHeight", 17)
    if plate and plate._focusCastSized then
        local pct = ns.GetFocusCastHeight and ns.GetFocusCastHeight() or Value(db, "focusCastHeight", 100)
        ch = math.floor(ch * pct / 100 + 0.5)
    end
    return ch
end

local function CastBarOffsets(plate, db, offsetY, isPreview)
    local offsetX = ns.GetCastBarOffsetX and ns.GetCastBarOffsetX() or Value(db, "castBarOffsetX", 0)
    if not isPreview and (offsetY ~= 0 or offsetX ~= 0) and PP and plate.GetEffectiveScale then
        local plateES = plate:GetEffectiveScale()
        local validES = not (issecretvalue and issecretvalue(plateES)) and type(plateES) == "number" and plateES > 0
        local onePx = validES and (PP.perfect / plateES) or (PP.mult or 1)
        offsetY = math.floor(offsetY / onePx + 0.5) * onePx
        offsetX = math.floor(offsetX / onePx + 0.5) * onePx
    end
    return offsetX, offsetY
end

-- Independent Cast Bar: anchors directly to the immovable health bar while
-- preserving native width, Classic layout, in-width shrink, focus height,
-- pixel-snapping, spark, borders and cast overlay lift.
function E.PlaceCastBar(plate, db, footprintW, castH, isPreview)
    local cast = plate.cast
    if not cast then return end
    local healthH = Value(db, "healthBarHeight", 17)
    local classic = IsClassic()
    local iconW, shiftX, w = 0, 0, footprintW
    local offsetY = Value(db, "castBarOffsetY", 0)
    if classic and ns.NP_ClassicCastLayout then
        local drop
        shiftX, w, drop = ns.NP_ClassicCastLayout(footprintW, healthH, castH)
        offsetY = offsetY + drop
    elseif Value(db, "showCastIcon", true) and Value(db, "castbarIconInWidth", false)
        and not Value(db, "castIconFullSize", false) then
        iconW = castH * (Value(db, "castIconScale", 1) or 1)
        if not Value(db, "castIconOnRight", false) then shiftX = iconW end
    end
    local offsetX
    offsetX, offsetY = CastBarOffsets(plate, db, offsetY, isPreview)
    local dx, dy = E.Offset(db, "castBar")
    cast:ClearAllPoints()
    cast:SetSize(math.max(1, w - iconW), castH)
    cast:SetPoint("TOPLEFT", plate.health, "BOTTOMLEFT", shiftX + offsetX + dx, offsetY + dy)
    if not isPreview then
        plate._castOffsetX, plate._npCastIconBarY = offsetX, offsetY
        plate._castDrop = math.min(0, offsetY + dy - castH)
        if ns._npBottomUsed and plate.AnchorBottomTexts and cast:IsShown() then
            plate:AnchorBottomTexts()
        end
        if classic and ns.NP_ApplyClassicCastArt then ns.NP_ApplyClassicCastArt(plate, castH) end
    end
end

-- Keep the square footprint while following the native Cast Bar X/Y settings.
-- Independent Cast Bar and Cast Icon offsets still belong to separate elements.
function E.PlaceCastIcon(plate, db, castH, isPreview)
    local icon = plate.castIconFrame
    if not icon then return end
    local healthH = Value(db, "healthBarHeight", 17)
    local xOff = Value(db, "castIconOffsetX", 0)
    local yOff = Value(db, "castIconOffsetY", 0)
    local dx, dy = CastIconDelta(db)
    local barY = Value(db, "castBarOffsetY", 0)
    icon:ClearAllPoints()
    if IsClassic() and ns.NP_CLASSIC and ns.NP_ClassicIconOffset and ns.NP_ClassicCastLayout then
        local C = ns.NP_CLASSIC
        local ix, iy = ns.NP_ClassicIconOffset(castH)
        local shiftX, _, drop = ns.NP_ClassicCastLayout(150 + Value(db, "healthBarWidth", 6), healthH, castH)
        icon:SetScale(1)
        icon:SetSize(C.icon * castH, C.icon * castH)
        local bx, by
        if isPreview then bx, by = CastBarOffsets(plate, db, barY + drop, true)
        else bx, by = plate._castOffsetX or 0, plate._npCastIconBarY or barY + drop end
        icon:SetPoint("CENTER", plate.health, "BOTTOMLEFT", shiftX + ix + xOff + dx + bx, by - castH / 2 + iy + yOff + dy)
        return
    end
    local bx, by
    if isPreview then bx, by = CastBarOffsets(plate, db, barY, true)
    else bx, by = plate._castOffsetX or 0, plate._npCastIconBarY or barY end
    dx, dy = dx + bx, dy + by
    local onRight = Value(db, "castIconOnRight", false) == true
    if Value(db, "castIconFullSize", false) == true then
        local side = healthH + castH
        icon:SetScale(1)
        icon:SetSize(side, side)
        if onRight then
            icon:SetPoint("TOPLEFT", plate.health, "TOPRIGHT", xOff + dx, yOff + dy)
            icon:SetPoint("BOTTOMLEFT", plate.health, "BOTTOMRIGHT", xOff + dx, -castH + yOff + dy)
        else
            icon:SetPoint("TOPRIGHT", plate.health, "TOPLEFT", xOff + dx, yOff + dy)
            icon:SetPoint("BOTTOMRIGHT", plate.health, "BOTTOMLEFT", xOff + dx, -castH + yOff + dy)
        end
    else
        local scale = NormalCastIconScale(db)
        local inWidth = Value(db, "castbarIconInWidth", false) == true
        local pt, rp
        if onRight then
            pt = inWidth and "TOPRIGHT" or "TOPLEFT"
            rp = "BOTTOMRIGHT"
        else
            pt = inWidth and "TOPLEFT" or "TOPRIGHT"
            rp = "BOTTOMLEFT"
        end
        if isPreview then
            icon:SetScale(1)
            icon:SetSize(castH * scale, castH * scale)
            icon:SetPoint(pt, plate.health, rp, xOff * scale + dx, yOff * scale + dy)
        else
            icon:SetScale(scale)
            icon:SetSize(castH, castH)
            icon:SetPoint(pt, plate.health, rp, xOff + dx / scale, yOff + dy / scale)
        end
    end
    if not isPreview and ns.NP_PlaceCastGlowArt then ns.NP_PlaceCastGlowArt(plate) end
end

function E.CastTextBandAnchor(point, width, shiftX, barW)
    if point == "LEFT" then return "BOTTOMLEFT", shiftX end
    if point == "RIGHT" then return "BOTTOMRIGHT", shiftX + width - barW end
    return "BOTTOM", shiftX + (width - barW) / 2
end

-- Cast text follows the configured static band and its own saved offset.
function E.PlaceCastText(plate, db, only)
    local width, castH, shiftX, barOffX, barOffY, barW = E.CastBandGeometry(db)
    local baseY = barOffY - castH / 2
    for kind, prefix in pairs(castKeys) do
        local fs = kind == "castText" and plate.castName or kind == "castTime" and plate.castTimer or plate.castTarget
        if fs and (not only or only == kind) then
            local isTimer = kind == "castTime"
            local side = Value(db, prefix .. "Side", kind == "castText" and "left" or "right")
            local pt, inset, justify = ns.GetCastTextAnchor(side, false, 0, isTimer)
            local dx, dy = E.Offset(db, kind)
            local relative, bandShift = E.CastTextBandAnchor(pt, width, shiftX, barW)
            fs:ClearAllPoints()
            fs:SetPoint(pt, plate.health, relative, PP.Scale(bandShift + barOffX + inset + Value(db, prefix .. "OffsetX", 0)) + dx,
                PP.Scale(baseY + Value(db, prefix .. "OffsetY", 0)) + dy)
            fs:SetJustifyH(justify)
            local key = kind == "castText" and Value(db, "castCombineNameTarget", false) and "castCombinedWidthPct" or prefix .. "WidthPct"
            fs:SetWidth(isTimer and 0 or width * Value(db, key, 42) / 100)
            if ns.ReflowFontString then ns.ReflowFontString(fs) end
            if plate._npIndependentPositions and not only then E.Anchors.PlaceRegion(plate, fs, kind, db) end
        end
    end
end

-- Single source of truth for Independent Core Indicator placement relative to health.
function E.CoreIndicatorAnchorSpec(pos, kind, db, lift)
    if not (pos and pos ~= "none") then return nil end
    local xOff = Value(db, pos .. "SlotXOffset", 0)
    local yOff = Value(db, pos .. "SlotYOffset", 0)
    local dx, dy = E.Offset(db, kind)
    if pos == "top" then
        local debuffY = Value(db, "debuffYOffset", 2)
        return "BOTTOM", "TOP", PP.Scale(xOff) + dx, PP.Scale(debuffY + yOff) + dy
    elseif pos == "bottom" then
        return "TOP", "BOTTOM", PP.Scale(xOff) + dx, PP.Scale(-2 + yOff) + dy
    elseif pos == "left" then
        local sideOff = Value(db, "sideAuraXOffset", 2)
        return "RIGHT", "LEFT", PP.Scale(-sideOff + xOff) + dx, PP.Scale(yOff) + dy
    elseif pos == "right" then
        local sideOff = Value(db, "sideAuraXOffset", 2)
        return "LEFT", "RIGHT", PP.Scale(sideOff + xOff) + dx, PP.Scale(yOff) + dy
    elseif pos == "topleft" then
        return "BOTTOMLEFT", "TOPLEFT", PP.Scale(xOff) + dx, PP.Scale((lift or 0) + yOff) + dy
    elseif pos == "topright" then
        return "BOTTOMRIGHT", "TOPRIGHT", PP.Scale(xOff) + dx, PP.Scale((lift or 0) + yOff) + dy
    end
end

-- Independent Core Indicator placement: anchors directly to plate.health using
-- the native slot baseline (no ClassPower push, no cast-bar coupling, no chain).
function E.PlaceCoreIndicator(health, f, pos, kind, db, lift)
    if not (health and f and pos and pos ~= "none") then return end
    local pt, relPt, x, y = E.CoreIndicatorAnchorSpec(pos, kind, db, lift)
    if not pt then return end
    PlacePoint(f, pt, health, relPt, x, y)
end

function E.SlotAnchor(db, key)
    local slot = slots[key]
    local x = Value(db, key .. "XOffset", 0)
    local y = Value(db, key .. "YOffset", 0)
    if key == "textSlotTop" then
        return "BOTTOM", "TOP", x, y + 4 + Value(db, "nameYOffset", 0)
    end
    if not slot then return end
    x = x + slot.xOff
    if slot.bottom then y = y - 2
    elseif slot.top then y = y + 4 + Value(db, "nameYOffset", 0) end
    return slot.anchor, slot.point, x, y
end

function E.PlaceText(plate, fs, key, kind, db)
    if not fs or not key then return end
    local point, relative, x, y = E.SlotAnchor(db, key)
    if not point then return end
    if kind == "nameText" and plate._nameRaidMarkerShown == true then
        local reserve = Value(db, "nameRaidMarkerSize", 14) + 3
        if key == "textSlotLeft" or key == "textSlotBottomLeft" or key == "textSlotTopLeft" then
            x = x + reserve
        elseif key == "textSlotCenter" or key == "textSlotTop" then
            x = x + reserve * 0.5
        end
    end
    local dx, dy = E.Offset(db, kind)
    PlacePoint(fs, point, plate.health, relative, PP.Scale(x) + dx, PP.Scale(y) + dy)
end

local function PlaceName(plate)
    if not E.Anchors.PlaceRegion(plate, plate.name, "nameText", profile) then
        E.PlaceText(plate, plate.name, ns.FindNameSlot(), "nameText", profile)
    end
end

local function PlaceHealth(plate)
    local cache = plate._cachedHealthSlots
    if not cache then return end
    for i = 1, cache._count or 0 do
        local entry = cache[i]
        if entry.fs == plate.hpText or entry.fs == plate.hpNumber then
            E.PlaceText(plate, entry.fs, entry.slotKey, "healthText", profile)
        end
    end
end

local function PlaceBox(plate)
    local box = plate._fvLevelBox or plate._fvLevelBoxSpare
    if not box then return end
    if E.Anchors.PlaceRegion(plate, box, "levelBox", profile) then return end
    local x, y = E.Offset(profile, "levelBox")
    PlacePoint(box, "LEFT", plate.health, "RIGHT", PP.Scale(ns.NP_FOREVER_LVL.gap) + x, PP.Scale(0.5) + y)
end

local function PlaceRaidMarker(plate)
    local f = plate.raidFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "raidMarker")
    if pos and not E.Anchors.PlaceRegion(plate, f, "raidMarker", profile) then
        E.PlaceCoreIndicator(plate.health, f, pos, "raidMarker", profile, 0)
    end
end

local function PlaceRareIndicator(plate)
    local f = plate.classFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "rareIndicator")
    if pos and not E.Anchors.PlaceRegion(plate, f, "rareIndicator", profile) then
        E.PlaceCoreIndicator(plate.health, f, pos, "rareIndicator", profile, 2)
    end
end

local function PlaceQuestIndicator(plate)
    local f = plate.questFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "questIndicator")
    if pos and not E.Anchors.PlaceRegion(plate, f, "questIndicator", profile) then
        E.PlaceCoreIndicator(plate.health, f, pos, "questIndicator", profile, 2)
    end
end

local function PlaceQuestText(plate)
    local f = plate.questTextFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "questText")
    if pos and not E.Anchors.PlaceRegion(plate, f, "questText", profile) then
        E.PlaceCoreIndicator(plate.health, f, pos, "questText", profile, 2)
    end
end

local function PlaceFactionIndicator(plate)
    local f = plate.factionFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "factionIndicator")
    if pos and not E.Anchors.PlaceRegion(plate, f, "factionIndicator", profile) then
        E.PlaceCoreIndicator(plate.health, f, pos, "factionIndicator", profile, 2)
    end
end

-- Deterministic logical placement for hidden/disabled root anchor parents (RC2-BUG-02).
-- Never calls :Show() and never reads restricted/secret geometry.
E.Anchors._placeRootParent = function(target, kind, frame, db, isPreview)
    local d = db or profile
    local health = isPreview and target._health or target.health
    if not (health and frame) then return end
    if kind == "raidMarker" or kind == "rareIndicator" or kind == "questIndicator"
        or kind == "questText" or kind == "factionIndicator" then
        local pos = E.LogicalCoreSlot(d, kind)
        local lift = (kind == "raidMarker") and 0 or 2
        E.PlaceCoreIndicator(health, frame, pos, kind, d, lift)
    elseif kind == "nameText" then
        local slot = (ns.FindNameSlot and ns.FindNameSlot(d)) or "textSlotTop"
        local holder = isPreview and { health = health, _nameRaidMarkerShown = Value(d, "nameRaidMarkerEnabled", false) == true } or target
        E.PlaceText(holder, frame, slot, "nameText", d)
    elseif kind == "levelBox" then
        local x, y = E.Offset(d, "levelBox")
        frame:ClearAllPoints()
        frame:SetPoint("LEFT", health, "RIGHT", PP.Scale(ns.NP_FOREVER_LVL and ns.NP_FOREVER_LVL.gap or 5) + x, PP.Scale(0.5) + y)
    elseif kind == "castBar" then
        local w = isPreview and (150 + Value(d, "healthBarWidth", 6))
            or (ns.GetHealthBarWidth and ns.GetHealthBarWidth() or (150 + Value(d, "healthBarWidth", 6)))
        local ch = isPreview and Value(d, "castBarHeight", 17) or PlateCastHeight(target, d)
        local holder = isPreview and { health = health, cast = frame } or target
        E.PlaceCastBar(holder, d, w, ch, isPreview)
    elseif kind == "castIcon" then
        local ch = isPreview and Value(d, "castBarHeight", 17) or PlateCastHeight(target, d)
        local holder = isPreview and { health = health, cast = target._cast, castIconFrame = frame } or target
        E.PlaceCastIcon(holder, d, ch, isPreview)
    elseif castKeys[kind] then
        local holder = isPreview
            and { health = health, castName = target._castNameFS, castTimer = target._castTimerFS, castTarget = target._castTargetFS }
            or target
        E.PlaceCastText(holder, d, kind)
    end
end

local overrides = {}
function overrides.PlaceSlotText(self, fs, slot, x, y)
    originals.PlaceSlotText(self, fs, slot, x, y)
    if fs == self.hpText or fs == self.hpNumber then
        E.PlaceText(self, fs, slot.key, "healthText", profile)
    elseif fs == self.name then
        PlaceName(self)
    end
end

function overrides.ApplyHealthTextAppearance(self, ...)
    originals.ApplyHealthTextAppearance(self, ...)
    PlaceHealth(self)
end

function overrides.UpdateNameWidth(self)
    local barW = ns.GetHealthBarWidth and ns.GetHealthBarWidth() or (150 + Value(profile, "healthBarWidth", 6))
    local nameSlot = ns.FindNameSlot and ns.FindNameSlot(profile)
    if nameSlot == "textSlotTop" then
        local nameW = E.IndependentNameWidth(profile, barW, self._nameRaidMarkerShown == true)
        PP.Width(self.name, nameW)
        if nameW ~= self._nameCapW then
            self._nameCapW = nameW
            if self.unit and self.WriteNameLevelText and Value(profile, nameSlot, "none") == "nameLevel" then
                self:WriteNameLevelText(nameSlot)
            end
        end
    else
        originals.UpdateNameWidth(self)
    end
    if self._cuTopName and self.customTop then
        self.customTop:SetWidth(E.IndependentCustomTopNameWidth(profile, barW))
        if ns.ReflowFontString then ns.ReflowFontString(self.customTop) end
    end
end

function overrides.RefreshNamePosition(self, ...)
    originals.RefreshNamePosition(self, ...)
    PlaceName(self)
    if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(self) end
end

function overrides.UpdateClassification(self, ...)
    local hadQuest = self.questFrame
    originals.UpdateClassification(self, ...)
    E.Anchors.PlaceHiddenParent(self, "rareIndicator")
    E.Anchors.PlaceHiddenParent(self, "questIndicator")
    if not hadQuest and self.questFrame then E.Anchors.RebindChildren(self, "questIndicator") end
end

function overrides.UpdateQuestText(self, ...)
    local hadText = self.questTextFrame
    originals.UpdateQuestText(self, ...)
    E.Anchors.PlaceHiddenParent(self, "questText")
    if not hadText and self.questTextFrame then E.Anchors.RebindChildren(self, "questText") end
end

function overrides.UpdateFaction(self, ...)
    local hadFaction = self.factionFrame
    originals.UpdateFaction(self, ...)
    E.Anchors.PlaceHiddenParent(self, "factionIndicator")
    if not hadFaction and self.factionFrame then E.Anchors.RebindChildren(self, "factionIndicator") end
end

function overrides.ApplyAppearance(self, ...)
    originals.ApplyAppearance(self, ...)
    E.PlaceCastText(self, profile)
end

local nsOverrides = {}
function nsOverrides.NP_ApplyForeverLevelBox(plate, h)
    if not (plate and plate._npIndependentPositions) then
        return nsOriginals.NP_ApplyForeverLevelBox(plate, h)
    end
    local hadBox = plate._fvLevelBox or plate._fvLevelBoxSpare
    nsOriginals.NP_ApplyForeverLevelBox(plate, h or ns.GetHealthBarHeight())
    PlaceBox(plate)
    if not hadBox and plate._fvLevelBox then E.Anchors.RebindChildren(plate, "levelBox") end
end

function nsOverrides.LayoutCastBar(plate, footprintW, castH, batch)
    E.PlaceCastBar(plate, profile, footprintW, castH, false)
    E.Anchors.PlaceRegion(plate, plate.cast, "castBar", profile)
    if not batch then E.PlaceCastText(plate, profile) end
end

function nsOverrides.LayoutCastIcon(plate, castH)
    E.PlaceCastIcon(plate, profile, castH, false)
    E.Anchors.PlaceRegion(plate, plate.castIconFrame, "castIcon", profile)
end

function nsOverrides.GetCastIconReserve()
    return 0, nil
end

function nsOverrides.NP_FullIconPush()
    return 0
end

function nsOverrides.GetWrapBorderCastbar()
    if E.CastBarDetached(profile) then return false end
    return nsOriginals.GetWrapBorderCastbar()
end

function nsOverrides.NP_ApplyCastIconSeparator(cast, icon, db, customOn, strata)
    if E.CastIconDetached(db or profile) then customOn = false end
    return nsOriginals.NP_ApplyCastIconSeparator(cast, icon, db, customOn, strata)
end

function nsOverrides.NP_TopNameWidth(self, barW)
    return barW
end

function nsOverrides.GetClassPowerXOffset()
    local dx = E.Offset(profile, "classPower")
    return (nsOriginals.GetClassPowerXOffset() or 0) + dx
end

function nsOverrides.GetClassPowerYOffset()
    local _, dy = E.Offset(profile, "classPower")
    local pos = (ns.GetClassPowerPos and ns.GetClassPowerPos()) or Value(profile, "classPowerPos", "top")
    return (nsOriginals.GetClassPowerYOffset() or 0) + (pos == "top" and dy or -dy)
end

function nsOverrides.NP_ElementSize(elem, db, pos)
    local d = db or profile
    if d and d.independentAuraPositions == true and d.auraPositionSchema == 2 then
        return E.IndependentElementSize(elem, d)
    end
    return nsOriginals.NP_ElementSize(elem, db, pos)
end

function nsOverrides.ApplySlotStrata(plate)
    if not plate then return end
    if plate.raidFrame then
        plate.raidFrame:SetFrameStrata(E.ElementRaiseStrata(profile, "raidMarker") and "HIGH" or "MEDIUM")
    end
    if plate.classFrame then
        plate.classFrame:SetFrameStrata(E.ElementRaiseStrata(profile, "rareIndicator") and "HIGH" or "MEDIUM")
    end
    if plate.questFrame then
        plate.questFrame:SetFrameStrata(E.ElementRaiseStrata(profile, "questIndicator") and "HIGH" or "MEDIUM")
    end
    if plate.factionFrame then
        plate.factionFrame:SetFrameStrata(E.ElementRaiseStrata(profile, "factionIndicator") and "HIGH" or "MEDIUM")
    end
    if plate.questTextFrame then
        plate.questTextFrame:SetFrameStrata(E.ElementRaiseStrata(profile, "questText") and "HIGH" or "MEDIUM")
    end
end

local function Assign(plate, active)
    if not plate._mixedIn or (plate._npIndependentPositions == true) == active then return end
    plate._npIndependentPositions = active or nil
    for key, base in pairs(originals) do plate[key] = active and overrides[key] or base end
    plate._appearanceGen = nil
    if not active then
        local box = plate._fvLevelBox or plate._fvLevelBoxSpare
        if box then
            box:ClearAllPoints()
            box:SetPoint("LEFT", plate.health, "RIGHT", ns.NP_FOREVER_LVL.gap, 0.5)
        end
    end
end

local function ApplyAllActivePlates()
    if ns.NP_PublishArrowPosition then
        local ax, ay = 0, 0
        if ns.NP_AuraPosition then ax, ay = ns.NP_AuraPosition(profile, "arrows") end
        ns.NP_PublishArrowPosition(E.PrepareArrowPosition(true, profile, ax, ay))
    end
    local w = ns.GetHealthBarWidth and ns.GetHealthBarWidth() or (150 + Value(profile, "healthBarWidth", 6))
    for _, plate in pairs(ns.plates) do
        local ch = PlateCastHeight(plate, profile)
        if plate.UpdateNameWidth then plate:UpdateNameWidth() end
        PlaceName(plate)
        if plate.name and ns.ReflowFontString then ns.ReflowFontString(plate.name) end
        PlaceHealth(plate)
        PlaceBox(plate)
        PlaceRaidMarker(plate)
        PlaceRareIndicator(plate)
        PlaceQuestIndicator(plate)
        PlaceQuestText(plate)
        PlaceFactionIndicator(plate)
        if ns.ApplySlotStrata then ns.ApplySlotStrata(plate) end
        if ns.LayoutCastBar then ns.LayoutCastBar(plate, w, ch, true) end
        if ns.LayoutCastIcon then ns.LayoutCastIcon(plate, ch, true) end
        E.PlaceCastText(plate, profile)
        if ns.ApplyCastIconBorder then ns.ApplyCastIconBorder(plate) end
        if plate.UpdateBorderWrap and (plate._wrapActive or plate._cbWrapActive
            or (nsOriginals.GetWrapBorderCastbar and nsOriginals.GetWrapBorderCastbar())) then
            plate:UpdateBorderWrap()
        end
        if ns.PositionArrowsOutsideAuras then ns.PositionArrowsOutsideAuras(plate) end
        if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(plate) end
    end
    if ns.RefreshClassPower then ns.RefreshClassPower() end
end

-- A released secure-pool frame retains its original mixin until reacquired.
local function AssignAcquired(plate)
    Assign(plate, enabled)
end

function E.Configure(db)
    if InCombatLockdown() then
        (ns.CombatQueue or EllesmereUI.CombatQueue).Defer("NPElementPositions", function() E.Configure(ns.NP_GetProfile()) end)
        return false
    end
    local active = db and db.independentAuraPositions == true and db.auraPositionSchema == 2 or false
    profile = db
    if active then
        local offsets = db.elementPositionOffsets
        local icon = type(offsets) == "table" and offsets.castIcon
        -- Keep the legacy health-relative coordinates and record their old origin once.
        if type(icon) == "table" and icon.castBarX == nil
            and not (EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid())
            and not (EllesmereUI.SpecOverrides_EditSessionActive and EllesmereUI.SpecOverrides_EditSessionActive()) then
            icon.castBarX, icon.castBarY = LegacyCastIconOrigin(db)
        end
    end
    E.Anchors.Compile(active and db or nil)
    if active ~= enabled then
        ns.NP_ReassignElementPositions = AssignAcquired
        if ns.NP_SetIndependentSlotIcons then ns.NP_SetIndependentSlotIcons(active) end
        for key, fn in pairs(overrides) do
            if methods[key] then
                if not originals[key] then originals[key] = methods[key] end
                methods[key] = active and fn or originals[key]
            end
        end
        for key, fn in pairs(nsOverrides) do
            if ns[key] then
                if not nsOriginals[key] then nsOriginals[key] = ns[key] end
                ns[key] = active and fn or nsOriginals[key]
            end
        end
        for _, plate in pairs(ns.plates) do Assign(plate, active) end
        enabled = active
        if active then
            ApplyAllActivePlates()
        else
            for _, plate in pairs(ns.plates) do
                if plate.RefreshNamePosition then plate:RefreshNamePosition() end
                if plate.ApplyHealthTextAppearance then plate:ApplyHealthTextAppearance() end
                if plate.UpdateRaidIcon then plate:UpdateRaidIcon() end
                if plate.UpdateClassification then plate:UpdateClassification() end
                if plate.UpdateQuestText then plate:UpdateQuestText() end
                if plate.UpdateFaction then plate:UpdateFaction() end
                if ns.ApplySlotStrata then ns.ApplySlotStrata(plate) end
                if plate.ApplyAppearance then plate:ApplyAppearance() end
                if ns.PositionArrowsOutsideAuras then ns.PositionArrowsOutsideAuras(plate) end
                if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(plate) end
            end
            if ns.RefreshClassPower then ns.RefreshClassPower() end
        end
    end
    return true
end

function E.Refresh()
    if InCombatLockdown() then
        (ns.CombatQueue or EllesmereUI.CombatQueue).Defer("NPElementPositionRefresh", E.Refresh)
        return false
    end
    if not E.Configure(ns.NP_GetProfile()) or not enabled then return false end
    ApplyAllActivePlates()
    return true
end
