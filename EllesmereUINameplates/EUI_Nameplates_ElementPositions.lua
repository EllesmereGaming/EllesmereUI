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
local slots, slotOrder = {}, {}
for _, slot in ipairs(I.HP_BAR_SLOTS) do
    slots[slot.key] = slot
    slotOrder[#slotOrder + 1] = slot.key
end
slotOrder[#slotOrder + 1] = "textSlotTop"

local cornerSlots = {
    textSlotBottomLeft = true, textSlotBottomRight = true,
    textSlotTopLeft = true, textSlotTopRight = true,
}
local slotLabels = {
    textSlotTop = "Top", textSlotRight = "Right", textSlotLeft = "Left", textSlotCenter = "Center",
    textSlotBottomLeft = "Bottom Left", textSlotBottomRight = "Bottom Right",
    textSlotTopLeft = "Top Left", textSlotTopRight = "Top Right",
}
local coreSlotLabels = {
    top = "Top", bottom = "Bottom", left = "Left", right = "Right",
    topleft = "Top Left", topright = "Top Right",
}

local function Value(db, key, fallback)
    local value = db and db[key]
    if value == nil then value = defaults[key] end
    if value == nil then return fallback end
    return value
end

local function CopyColor(c)
    if type(c) ~= "table" then return nil end
    if c.a ~= nil then return { r = c.r, g = c.g, b = c.b, a = c.a } end
    return { r = c.r, g = c.g, b = c.b }
end

local function IsValidColor(v)
    return type(v) == "table"
        and type(v.r) == "number" and v.r >= 0 and v.r <= 1
        and type(v.g) == "number" and v.g >= 0 and v.g <= 1
        and type(v.b) == "number" and v.b >= 0 and v.b <= 1
end

local function IsHealthElement(el)
    return el == "healthNumber" or el == "healthPercent" or el == "healthPercentNoSign"
        or (el ~= nil and ns.IsComboHealthText and ns.IsComboHealthText(el))
end

local function IsPercentHealthElement(el)
    return el == "healthPercent" or el == "healthPercentNoSign"
        or (el ~= nil and el ~= "healthNumber" and el ~= "healthNumMax"
            and ns.IsComboHealthText and ns.IsComboHealthText(el))
end

local function IsNameElement(el)
    if ns.IsNameElement then return ns.IsNameElement(el) == true end
    return el == "enemyName" or el == "levelName" or el == "nameLevel"
end

local function IsClassic()
    return ns.NP_Classic and ns.NP_Classic() == true or false
end

local function IsBlizz()
    return ns.NP_Blizz and ns.NP_Blizz() == true or false
end

local function IsBlizzOnly()
    return ns.NP_BlizzOnly and ns.NP_BlizzOnly() == true or false
end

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

function E.Targets(pv, kind)
    if kind == "healthBar" then return { pv._health }
    elseif kind == "healthText" then return { pv._hpText, pv._hpNumber }
    elseif kind == "nameText" then return { pv._nameFS }
    elseif kind == "levelBox" then return { pv._fvLevelBox }
    elseif kind == "castBar" then return { pv._cast }
    elseif kind == "castIcon" then return { pv._castIconFrame }
    elseif kind == "castText" then return { pv._castNameFS }
    elseif kind == "castTime" then return { pv._castTimerFS }
    elseif kind == "castTarget" then return { pv._castTargetFS }
    elseif kind == "raidMarker" then return { pv._raidFrame }
    elseif kind == "rareIndicator" then return { pv._classIcon }
    elseif kind == "questIndicator" then return { pv._questIcon }
    elseif kind == "questText" then return { pv._questTextFrame }
    elseif kind == "factionIndicator" then return { pv._factionIcon }
    elseif kind == "classPower" then
        local out = {}
        if pv._cpBar and pv._cpBar:IsShown() then
            out[#out + 1] = pv._cpBar
        elseif type(pv._cpPips) == "table" then
            for i = 1, #pv._cpPips do
                local pip = pv._cpPips[i]
                if pip and pip:IsShown() then out[#out + 1] = pip end
            end
        end
        if pv._cpEnergy and pv._cpEnergy:IsShown() then
            out[#out + 1] = pv._cpEnergy
        end
        return out
    elseif kind == "arrows" then
        if pv._arrows then return { pv._arrows.left, pv._arrows.right } end
        return {}
    elseif kind == "kick" then
        if pv._kickFrame then return { pv._kickFrame } end
        return {}
    end
    return {}
end

local nativeRanges = {
    healthBarWidth = { -50, 100 },
    healthBarHeight = { 6, 50 },
    bgAlpha = { 0, 100 },
    absorbAlpha = { 5, 100 },
    castBarHeight = { 10, 40 },
    castBorderSize = { 0, 4 },
    castIconScale = { 0.5, 2, 0.1 },
    enemyNameWidthPct = { 10, 150 },
    nameRaidMarkerSize = { 6, 32 },
    castNameWidthPct = { 10, 150 },
    castCombinedWidthPct = { 10, 150 },
    castTargetWidthPct = { 10, 150 },
    auraStackTextSize = { 6, 20 },
    auraStackTextX = { -50, 50 },
    auraStackTextY = { -50, 50 },
    raidMarkerCoreSize = { 10, 50 },
    rareCoreSize = { 10, 50 },
    questCoreSize = { 10, 50 },
    questObjectiveTextSize = { 6, 24 },
    questObjectiveTypeIconScale = { 50, 200, 5 },
    factionCoreSize = { 10, 50 },
    classPowerScale = { 0.5, 4, 0.1 },
    classPowerGap = { -5, 10 },
    classPowerBorderSize = { 1, 4 },
    targetArrowScale = { 0.5, 3, 0.1 },
    independentArrowSpacing = { -100, 250 },
}
local nativeBooleans = {
    healthTextureBg = true,
    castTextureBg = true,
    castBarSparkEnabled = true,
    castIconOnRight = true,
    castIconFullSize = true,
    castbarIconInWidth = true,
    hideCastIconBorder = true,
    castIconTargetBorder = true,
    enemyNameWrap = true,
    nameRaidMarkerEnabled = true,
    castNameWrap = true,
    castTargetWrap = true,
    castTargetClassColor = true,
    showQuestObjectiveTypeIcon = true,
    classPowerClassColors = true,
    classPowerBorder = true,
    targetArrowClassColor = true,
    topSlotRaiseStrata = true,
    bottomSlotRaiseStrata = true,
    leftSlotRaiseStrata = true,
    rightSlotRaiseStrata = true,
    topleftSlotRaiseStrata = true,
    toprightSlotRaiseStrata = true,
}
local nativeColors = {
    bgColor = true,
    absorbColor = true,
    castBar = true,
    castBarUninterruptible = true,
    castBarImportant = true,
    castBorderColor = true,
    castNameColor = true,
    castTimerColor = true,
    castTargetColor = true,
    auraStackTextColor = true,
    classPowerCustomColor = true,
    classPowerBgColor = true,
    classPowerBorderColor = true,
    targetArrowColor = true,
}
local nativeTextures = {
    healthBarTexture = true,
    castBarTexture = true,
}
local ENUMS = {
    colorModes = { custom = true, class = true, level = true },
    nameFormats = { full = true, first = true, last = true, abbr = true },
    absorbStyles = {
        blizzard = true, striped = true, ["striped-v2"] = true, ["striped-wide-v2"] = true,
        ["stripes-medium"] = true, ["stripes-small-close"] = true, ["stripes-small-spread"] = true,
        ["striped-tiny"] = true, clean = true, pixelsShield = true, pixelsShieldEdge = true,
        pixelsShieldFill = true,
    },
    absorbEdgeModes = { overlay = true, overlayReverse = true, right = true, left = true },
    timerPositions = {
        none = true, topleft = true, topright = true,
        bottomleft = true, bottomright = true, center = true,
    },
    slotGrowths = { left = true, right = true, up = true },
    factionPvP = { dim = true, only = true, ignore = true },
    classPowerPos = { top = true, bottom = true },
    classPowerShapes = {
        rectangle = true, square = true, circle = true, diamond = true, hexagon = true,
        shield = true, rune = true, holypower = true, shard = true, combo = true,
        chi = true, arcane = true, essence = true,
    },
    arrowModes = { auto = true, healthBar = true, independent = true },
    textElements = {
        none = true, enemyName = true, levelName = true, nameLevel = true,
        level = true, targetOfTarget = true, healthPercent = true,
        healthPercentNoSign = true, healthNumber = true, healthPctNum = true,
        healthNumPct = true, healthPctNumDash = true, healthNumPctDash = true,
        healthNumMax = true, custom = true,
    },
}
local slotFields = {}

for _, key in ipairs(ns.textSlotKeys) do
    nativeRanges[key .. "Size"] = { 6, 30 }
    nativeRanges[key .. "WidthPct"] = { 10, 150 }
    nativeBooleans[key .. "Wrap"] = true
    nativeBooleans[key .. "PctDecimal"] = true
    nativeColors[key .. "Color"] = true
    for _, suffix in ipairs({ "Size", "WidthPct", "Wrap", "PctDecimal", "ColorMode", "Color", "NameFormat" }) do
        slotFields[key .. suffix] = { slot = key, suffix = suffix }
    end
end

local castKeys = { castText = "castName", castTime = "castTimer", castTarget = "castTarget" }
for _, prefix in pairs(castKeys) do nativeRanges[prefix .. "Size"] = { 6, 20 } end

function E.CastAvailable(db, kind)
    local prefix = castKeys[kind]
    if not prefix then return end
    if kind == "castTarget" and Value(db, "castCombineNameTarget", false) then return false end
    if kind == "castTime" then return Value(db, "showCastTimer", true) == true end
    return Value(db, prefix .. "Side", kind == "castText" and "left" or "right") ~= "none"
end

function E.CastIconAvailable(db)
    return Value(db, "showCastIcon", true) == true
end

function E.CastBarDetached(db)
    if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return false end
    local x, y = E.Offset(db, "castBar")
    return x ~= 0 or y ~= 0
end

function E.CastIconDetached(db)
    if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return false end
    local bx, by = E.Offset(db, "castBar")
    local ix, iy = E.Offset(db, "castIcon")
    return bx ~= ix or by ~= iy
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

    function E.WriteStrataOverride(db, kind, value)
        if InCombatLockdown() or not (db and STRATA_KINDS[kind]) then return false end
        if value ~= nil and type(value) ~= "boolean" then return false end
        if value == nil then
            if type(db.elementStrataOverrides) == "table" then
                db.elementStrataOverrides[kind] = nil
                if next(db.elementStrataOverrides) == nil then db.elementStrataOverrides = nil end
            end
        else
            if type(db.elementStrataOverrides) ~= "table" then db.elementStrataOverrides = {} end
            db.elementStrataOverrides[kind] = value
        end
        return true
    end

    function E.HasExplicitGrowth(db, kind)
        if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2 and GROWTH_KINDS[kind]) then
            return false
        end
        local ov = db.elementGrowthOverrides
        return type(ov) == "table" and ENUMS.slotGrowths[ov[kind]] == true
    end

    function E.ElementGrowth(db, kind, slotVal)
        if db and db.independentAuraPositions == true and db.auraPositionSchema == 2 and GROWTH_KINDS[kind] then
            local ov = db.elementGrowthOverrides
            if type(ov) == "table" and ENUMS.slotGrowths[ov[kind]] then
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

    function E.WriteGrowthOverride(db, kind, value)
        if InCombatLockdown() or not (db and GROWTH_KINDS[kind]) then return false end
        if value ~= nil and not ENUMS.slotGrowths[value] then return false end
        if value == nil then
            if type(db.elementGrowthOverrides) == "table" then
                db.elementGrowthOverrides[kind] = nil
                if next(db.elementGrowthOverrides) == nil then db.elementGrowthOverrides = nil end
            end
        else
            if type(db.elementGrowthOverrides) ~= "table" then db.elementGrowthOverrides = {} end
            db.elementGrowthOverrides[kind] = value
        end
        return true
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

    function A.ValidateGraph(anchorsMap)
        if anchorsMap == nil then return true end
        if type(anchorsMap) ~= "table" then return false, "invalid_anchors" end
        for child, entry in pairs(anchorsMap) do
            local ok, reason = A.ValidateEntry(child, entry)
            if not ok then return false, reason end
        end
        local state = {}
        local function Visit(node, depth)
            if depth > 32 then return false end
            local st = state[node]
            if st == 1 then return false end
            if st == 2 then return true end
            state[node] = 1
            local entry = anchorsMap[node]
            if entry and entry.parent and anchorsMap[entry.parent] then
                if not Visit(entry.parent, depth + 1) then return false end
            end
            state[node] = 2
            return true
        end
        for child in pairs(anchorsMap) do
            if not Visit(child, 0) then return false, "cycle" end
        end
        return true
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

    function A.Write(db, kind, entry)
        if InCombatLockdown() or not (db and ALLOWED_CHILDREN[kind]) then return false, "blocked" end
        if entry == nil or (type(entry) == "table" and entry.parent == "healthBar") then
            if type(db.elementAnchors) == "table" then
                db.elementAnchors[kind] = nil
                if next(db.elementAnchors) == nil then db.elementAnchors = nil end
            end
            return true
        end
        local ok, reason = A.ValidateEntry(kind, entry)
        if not ok then return false, reason end
        if A.WouldCycle(db.elementAnchors, kind, entry.parent) then return false, "cycle" end
        if type(db.elementAnchors) ~= "table" then db.elementAnchors = {} end
        db.elementAnchors[kind] = {
            parent = entry.parent,
            point = entry.point,
            relPoint = entry.relPoint,
            x = entry.x,
            y = entry.y,
        }
        return true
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
    local compiledRootParents = {}
    local compiledRootParentCount = 0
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
        for i = 1, compiledRootParentCount do compiledRootParents[i] = nil end
        compiledCount, compiledRootParentCount = BuildOrder(db, compiledOrder, compiledMap, compiledParents, compiledRootParents)
        return compiledCount
    end

    function A.HasCompiled() return compiledCount > 0 end
    function A.GetCompiledOrder() return compiledOrder, compiledCount end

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

    -- Fallback / hidden-parent geometry hooks populated after Place* functions are defined.
    A._placeFallback = nil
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

    -- Reports whether safe logical geometry exists for parentKind on target (shown, hidden, or virtual).
    function A.IsParentActive(db, parentKind, parentFrame, isPreview)
        if parentFrame ~= nil then return true end
        return CORE_INDICATOR_LIFT[parentKind] ~= nil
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

    local function ApplyClassPowerToParent(bar, pips, energy, anchorFrame, anchorRelPt, ex, ey, entry, isPreview)
        local sx = ex + (isPreview and entry.x or PP.Scale(entry.x))
        local sy = ey + (isPreview and entry.y or PP.Scale(entry.y))
        if bar and bar.IsShown and bar:IsShown() then
            bar:ClearAllPoints()
            bar:SetPoint(entry.point, anchorFrame, anchorRelPt, sx, sy)
        elseif type(pips) == "table" and pips[1] then
            local first = pips[1]
            if first.IsShown and first:IsShown() then
                first:ClearAllPoints()
                first:SetPoint(entry.point, anchorFrame, anchorRelPt, sx, sy)
            end
        end
        if energy and energy.IsShown and energy:IsShown() then
            energy:ClearAllPoints()
            if bar and bar.IsShown and bar:IsShown() then
                energy:SetPoint("TOP", bar, "BOTTOM", 0, -2)
            else
                energy:SetPoint("TOP", anchorFrame, anchorRelPt, sx, sy - 2)
            end
        end
    end

    local function EnsureAncestorForContainer(plate, parentKind, db, depth)
        if depth > 16 or not parentKind then return end
        local pEntry = compiledMap[parentKind]
        if not pEntry then return end
        EnsureAncestorForContainer(plate, pEntry.parent, db, depth + 1)
        local pFrame = A.ResolvePlateRegion(plate, parentKind)
        if pFrame and pFrame.IsShown and not pFrame:IsShown() then
            local anc, ancRel, ex, ey = ResolveAnchorTarget(plate, pEntry.parent, pEntry.relPoint, db, compiledMap, false)
            if anc and anc ~= pFrame then
                SyncHiddenParentSize(plate, parentKind, pFrame, db, false)
                pFrame:ClearAllPoints()
                pFrame:SetPoint(pEntry.point, anc, ancRel, ex + PP.Scale(pEntry.x), ey + PP.Scale(pEntry.y))
            end
        end
    end

    function A.ApplyAuraContainer(plate, container, kind, db)
        if compiledCount == 0 or not (plate and container) then return false end
        local entry = compiledMap[kind]
        if not entry then return false end
        local d = db or profile
        EnsureHiddenRootParents(plate, d, compiledRootParents, compiledRootParentCount, false)
        if compiledMap[entry.parent] then
            EnsureAncestorForContainer(plate, entry.parent, d, 0)
        end
        local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(plate, entry.parent, entry.relPoint, d, compiledMap, false)
        if not (anchorFrame and anchorFrame ~= container) then
            return false
        end
        container:ClearAllPoints()
        container:SetPoint(entry.point, anchorFrame, anchorRelPt, ex + PP.Scale(entry.x), ey + PP.Scale(entry.y))
        return true
    end

    function A.ApplyForPlate(plate, db)
        if compiledCount == 0 or not plate then return end
        local d = db or profile
        EnsureHiddenRootParents(plate, d, compiledRootParents, compiledRootParentCount, false)
        for i = 1, compiledCount do
            local childKind = compiledOrder[i]
            local entry = compiledMap[childKind]
            if entry then
                if childKind == "arrows" then
                    if not (plate.leftArrow and plate.rightArrow
                        and ApplyArrowsToParent(plate, plate.leftArrow, plate.rightArrow, entry, d, compiledMap, false)) then
                        if ns.PositionArrowsOutsideAuras then ns.PositionArrowsOutsideAuras(plate) end
                    end
                elseif childKind == "classPower" then
                    local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(plate, entry.parent, entry.relPoint, d, compiledMap, false)
                    if anchorFrame then
                        ApplyClassPowerToParent(plate._cpBar, plate._cpPips, plate._cpEnergy, anchorFrame, anchorRelPt, ex, ey, entry, false)
                    elseif A._placeFallback then
                        A._placeFallback(plate, "classPower", d)
                    end
                else
                    local childFrame = A.ResolvePlateRegion(plate, childKind)
                    if childFrame then
                        local anchorFrame, anchorRelPt, ex, ey = ResolveAnchorTarget(plate, entry.parent, entry.relPoint, d, compiledMap, false)
                        if anchorFrame and anchorFrame ~= childFrame then
                            local isHiddenParent = childFrame.IsShown and not childFrame:IsShown() and compiledParents[childKind] == true
                            if not childFrame.IsShown or childFrame:IsShown() or isHiddenParent then
                                if isHiddenParent then
                                    SyncHiddenParentSize(plate, childKind, childFrame, d, false)
                                end
                                childFrame:ClearAllPoints()
                                childFrame:SetPoint(entry.point, anchorFrame, anchorRelPt, ex + PP.Scale(entry.x), ey + PP.Scale(entry.y))
                            end
                        elseif A._placeFallback then
                            A._placeFallback(plate, childKind, d)
                        end
                    end
                end
            end
        end
    end

    local previewOrder = {}
    local previewMap = {}
    local previewParents = {}
    local previewRootParents = {}
    local PREVIEW_ROWS = { debuffs = "_debuffs", buffs = "_buffs", cc = "_ccs" }

    function A.ApplyForPreview(pv, db)
        if not (pv and db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return end
        if type(db.elementAnchors) ~= "table" then return end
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
                        local w = first.GetWidth and first:GetWidth() or 24
                        local h = first.GetHeight and first:GetHeight() or 24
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
                        ApplyClassPowerToParent(pv._cpBar, pv._cpPips, pv._cpEnergy, anchorFrame, anchorRelPt, ex, ey, entry, true)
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
                            childFrame:ClearAllPoints()
                            childFrame:SetPoint(entry.point, anchorFrame, anchorRelPt, ex + entry.x, ey + entry.y)
                        end
                    end
                end
            end
        end
    end
end

function E.ActiveHealthSlot(db, which)
    for _, key in ipairs(slotOrder) do
        local el = Value(db, key)
        if which == "hpNumber" and el == "healthNumber" then
            return key, slotLabels[key] or key, cornerSlots[key] == true, el
        elseif which == "hpText" and el ~= "healthNumber" and IsHealthElement(el) then
            return key, slotLabels[key] or key, cornerSlots[key] == true, el
        end
    end
    return nil
end

function E.ActiveNameSlot(db)
    local key = ns.FindNameSlot and ns.FindNameSlot(db)
    if not key then return nil end
    return key, slotLabels[key] or key, cornerSlots[key] == true
end

-- Config-only Level Box attachment detection for Target Arrows Automatic mode.
-- Uses explicit profile offsets and known non-secret geometry only; zero live
-- region measurement or secret reads. ATTACH_GAP = 12 covers the native 5px
-- gap plus small tweaks and detaches cleanly once moved away.
local ARROW_ATTACH_GAP = 12

function E.ArrowAnchorMode(db)
    local m = db and db.independentArrowMode
    if m and ENUMS.arrowModes[m] then return m end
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
    local ix, iy = E.Offset(db, "castIcon")
    if ix ~= 0 or iy ~= 0 then return 0 end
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
        if (mid - ah * 0.5) < (barH + iconY) and (castBottom + iconY) < (mid + ah * 0.5) then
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
    local offsetX = ns.GetCastBarOffsetX and ns.GetCastBarOffsetX() or Value(db, "castBarOffsetX", 0)
    if not isPreview and (offsetY ~= 0 or offsetX ~= 0) and PP and plate.GetEffectiveScale then
        local plateES = plate:GetEffectiveScale()
        local onePx = (plateES and plateES > 0) and (PP.perfect / plateES) or (PP.mult or 1)
        offsetY = math.floor(offsetY / onePx + 0.5) * onePx
        offsetX = math.floor(offsetX / onePx + 0.5) * onePx
    end
    local dx, dy = E.Offset(db, "castBar")
    cast:ClearAllPoints()
    cast:SetSize(math.max(1, w - iconW), castH)
    cast:SetPoint("TOPLEFT", plate.health, "BOTTOMLEFT", shiftX + offsetX + dx, offsetY + dy)
    if not isPreview then
        plate._castOffsetX = offsetX
        plate._castDrop = math.min(0, offsetY + dy - castH)
        if ns._npBottomUsed and plate.AnchorBottomTexts and cast:IsShown() then
            plate:AnchorBottomTexts()
        end
        if classic and ns.NP_ApplyClassicCastArt then ns.NP_ApplyClassicCastArt(plate, castH) end
    end
end

-- Independent Cast Icon: anchors all variants directly to plate.health so Cast
-- Bar movement never stretches, shears, or moves the icon. Full-size translates
-- both health-relative anchors by (dx, dy) while keeping exact (healthH + castH)
-- square geometry and focus cast height scaling.
function E.PlaceCastIcon(plate, db, castH, isPreview)
    local icon = plate.castIconFrame
    if not icon then return end
    local healthH = Value(db, "healthBarHeight", 17)
    local xOff = Value(db, "castIconOffsetX", 0)
    local yOff = Value(db, "castIconOffsetY", 0)
    local dx, dy = E.Offset(db, "castIcon")
    icon:ClearAllPoints()
    if IsClassic() and ns.NP_CLASSIC and ns.NP_ClassicIconOffset and ns.NP_ClassicCastLayout then
        local C = ns.NP_CLASSIC
        local ix, iy = ns.NP_ClassicIconOffset(castH)
        local shiftX, _, drop = ns.NP_ClassicCastLayout(150 + Value(db, "healthBarWidth", 6), healthH, castH)
        icon:SetScale(1)
        icon:SetSize(C.icon * castH, C.icon * castH)
        icon:SetPoint("CENTER", plate.health, "BOTTOMLEFT", shiftX + ix + xOff + dx, drop - castH / 2 + iy + yOff + dy)
        return
    end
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
        local scale = Value(db, "castIconScale", 1) or 1
        if scale <= 0 then scale = 1 end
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
            icon:SetPoint(pt, plate.health, rp, xOff + dx, yOff + dy)
        else
            icon:SetScale(scale)
            icon:SetSize(castH, castH)
            icon:SetPoint(pt, plate.health, rp, xOff + dx / scale, yOff + dy / scale)
        end
    end
    if not isPreview and ns.NP_PlaceCastGlowArt then ns.NP_PlaceCastGlowArt(plate) end
end

local function CastTextBandAnchor(point, width, shiftX, barW)
    if point == "LEFT" then return "BOTTOMLEFT", shiftX end
    if point == "RIGHT" then return "BOTTOMRIGHT", shiftX + width - barW end
    return "BOTTOM", shiftX + (width - barW) / 2
end

-- Convert native anchors once while staging an explicit Slot Based migration.
function E.InitialCastTextOffsets(db)
    local width, castH, shiftX, barOffX, barOffY, barW = E.CastBandGeometry(db)
    local showTimer = Value(db, "showCastTimer", true)
    local timerSide = Value(db, "castTimerSide", "right")
    local timerWidth = Value(db, "castTimerSize", 10) * 2.2
    local offsets = {}
    local y = barOffY - castH / 2
    for kind, prefix in pairs(castKeys) do
        local isTimer = kind == "castTime"
        local side = Value(db, prefix .. "Side", kind == "castText" and "left" or "right")
        local pushed = not isTimer and showTimer and timerSide == side
        local point, nativeInset = ns.GetCastTextAnchor(side, pushed, timerWidth, isTimer)
        local _, inset = ns.GetCastTextAnchor(side, false, 0, isTimer)
        local _, bandShift = CastTextBandAnchor(point, width, shiftX, barW)
        local nativeX = bandShift + barOffX + Value(db, prefix .. "OffsetX", 0)
        local nativeY = y + Value(db, prefix .. "OffsetY", 0)
        offsets[kind] = {
            x = math.floor(nativeX + nativeInset - PP.Scale(nativeX + inset) + 0.5),
            y = math.floor(nativeY - PP.Scale(nativeY) + 0.5),
        }
    end
    return offsets
end

-- Cast text follows the configured static band and its own saved offset.
function E.PlaceCastText(plate, db)
    local width, castH, shiftX, barOffX, barOffY, barW = E.CastBandGeometry(db)
    local baseY = barOffY - castH / 2
    for kind, prefix in pairs(castKeys) do
        local fs = kind == "castText" and plate.castName or kind == "castTime" and plate.castTimer or plate.castTarget
        if fs then
            local isTimer = kind == "castTime"
            local side = Value(db, prefix .. "Side", kind == "castText" and "left" or "right")
            local pt, inset, justify = ns.GetCastTextAnchor(side, false, 0, isTimer)
            local dx, dy = E.Offset(db, kind)
            local relative, bandShift = CastTextBandAnchor(pt, width, shiftX, barW)
            fs:ClearAllPoints()
            fs:SetPoint(pt, plate.health, relative, PP.Scale(bandShift + barOffX + inset + Value(db, prefix .. "OffsetX", 0)) + dx,
                PP.Scale(baseY + Value(db, prefix .. "OffsetY", 0)) + dy)
            fs:SetJustifyH(justify)
            local key = kind == "castText" and Value(db, "castCombineNameTarget", false) and "castCombinedWidthPct" or prefix .. "WidthPct"
            fs:SetWidth(isTimer and 0 or width * Value(db, key, 42) / 100)
            if ns.ReflowFontString then ns.ReflowFontString(fs) end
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
    f:ClearAllPoints()
    f:SetPoint(pt, health, relPt, x, y)
end

function E.NativeRange(key) return nativeRanges[key] end

function E.AbsorbDefaultAlpha(style)
    local map = ns.NP_ABSORB_STYLE_ALPHA
    return math.floor((((map and map[style]) or 0.8) * 100) + 0.5)
end

function E.NativeValue(db, key)
    local sf = slotFields[key]
    if sf and sf.suffix == "ColorMode" then
        if ns.NP_SlotColorMode then return ns.NP_SlotColorMode(sf.slot, db) end
        return Value(db, key, "custom")
    elseif sf and sf.suffix == "NameFormat" then
        return (db and db[key]) or "full"
    end
    if key == "bgAlpha" then
        return math.floor((Value(db, "bgAlpha", 0.6) * 100) + 0.5)
    elseif key == "absorbStyle" then
        return Value(db, "absorbStyle", "blizzard")
    elseif key == "absorbAlpha" then
        local v = db and db.absorbAlpha
        if v == nil then v = defaults.absorbAlpha end
        if type(v) == "number" then return v end
        local st = Value(db, "absorbStyle", "blizzard")
        if st == "clean" then return Value(db, "absorbCleanAlpha", 30) end
        return E.AbsorbDefaultAlpha(st)
    elseif key == "absorbEdgeMode" then
        return Value(db, "absorbEdgeMode", "overlay")
    elseif key == "auraStackTextPosition" then
        return Value(db, "auraStackTextPosition", Value(db, "auraTextPosition", "bottomright"))
    elseif key == "auraStackTextSize" then
        return Value(db, "auraStackTextSize", 10)
    elseif key == "auraStackTextX" or key == "auraStackTextY" then
        return Value(db, key, 0)
    elseif key == "topleftSlotGrowth" then
        return Value(db, key, "left")
    elseif key == "toprightSlotGrowth" then
        return Value(db, key, "right")
    elseif key == "raidMarkerCoreSize" then
        return ns.NP_ElementSize and ns.NP_ElementSize("raidmarker", db) or Value(db, key, 24)
    elseif key == "rareCoreSize" then
        return ns.NP_ElementSize and ns.NP_ElementSize("rare", db) or Value(db, key, 20)
    elseif key == "questCoreSize" then
        return ns.NP_ElementSize and ns.NP_ElementSize("quest", db) or Value(db, key, 20)
    elseif key == "factionCoreSize" then
        return ns.NP_ElementSize and ns.NP_ElementSize("faction", db) or Value(db, key, 20)
    elseif key == "questObjectiveTextSize" then
        return ns.NP_QuestTextSize and ns.NP_QuestTextSize(db) or Value(db, key, 14)
    elseif key == "questObjectiveTypeIconScale" then
        return Value(db, key, 100)
    elseif key == "factionStyle" then
        return Value(db, key, "forever")
    elseif key == "factionPvP" then
        return Value(db, key, "dim")
    elseif key == "classPowerPos" then
        return Value(db, key, "top")
    elseif key == "classPowerScale" then
        return Value(db, key, 1.0)
    elseif key == "classPowerGap" then
        return Value(db, key, 2)
    elseif key == "classPowerShape" then
        return Value(db, key, "rectangle")
    elseif key == "classPowerBorderSize" then
        return Value(db, key, 1)
    elseif key == "targetArrowStyle" then
        return (db and db.targetArrowStyle) or (Value(db, "targetArrowDouble", false) and "double") or Value(db, "targetArrowStyle", "simple")
    elseif key == "targetArrowScale" then
        return Value(db, key, 1.0)
    elseif key == "independentArrowMode" then
        return E.ArrowAnchorMode(db)
    elseif key == "independentArrowSpacing" then
        return E.ArrowSpacing(db)
    end
    if nativeTextures[key] then return Value(db, key, "none") end
    if nativeColors[key] then
        local c = Value(db, key, { r = 1, g = 1, b = 1 })
        return CopyColor(c) or { r = 1, g = 1, b = 1 }
    end
    if nativeBooleans[key] then
        local fallback = key == "castBarSparkEnabled" or key == "castTargetClassColor"
            or key == "classPowerClassColors"
        return Value(db, key, fallback) == true
    end
    if key == "nameRaidMarkerSize" then return Value(db, key, 14) end
    if key == "castIconScale" then return Value(db, key, 1) end
    if key == "castBorderSize" then return Value(db, key, 0) end
    if key == "castBarHeight" or key == "healthBarHeight" then return Value(db, key, 17) end
    if key == "healthBarWidth" then return Value(db, key, 6) end
    if key == "enemyNameWidthPct" or (sf and sf.suffix == "WidthPct") then return Value(db, key, 100) end
    return Value(db, key, 10)
end

local function CoreSlotKeyKind(key)
    local pos, suffix = key:match("^(%a+)Slot(Growth)$")
    if not pos then pos, suffix = key:match("^(%a+)Slot(RaiseStrata)$") end
    if pos and coreSlotLabels[pos] then return pos, suffix end
end

function E.NativeEnabled(db, kind, key)
    if kind == "healthBar" then
        if key == "healthBarWidth" or key == "healthBarHeight" or key == "healthBarTexture" then return true end
        if key == "healthTextureBg" or key == "bgColor" or key == "bgAlpha" then return not IsBlizzOnly() end
        if key == "absorbStyle" or key == "absorbAlpha" or key == "absorbEdgeMode" then return true end
        if key == "absorbColor" then return Value(db, "absorbStyle", "blizzard") ~= "blizzard" end
        return false
    elseif kind == "castBar" then
        if key == "castBarHeight" or key == "castBarSparkEnabled" then return true end
        if key == "castBarTexture" or key == "castTextureBg"
            or key == "castBar" or key == "castBarUninterruptible" then
            return not IsBlizzOnly()
        end
        if key == "castBarImportant" then
            return Value(db, "importantCastColorEnabled", false) == true
        end
        if key == "castBorderSize" or key == "castBorderColor" then
            return not IsBlizz()
        end
        return false
    elseif kind == "castIcon" then
        if not E.CastIconAvailable(db) then return false end
        if key == "castIconTargetBorder" then return true end
        if key == "hideCastIconBorder" then return not IsBlizz() end
        if IsClassic() then return false end
        if key == "castIconOnRight" or key == "castIconFullSize" then return true end
        if key == "castIconScale" or key == "castbarIconInWidth" then
            return Value(db, "castIconFullSize", false) ~= true
        end
        return false
    elseif kind == "auraStacks" then
        return key == "auraStackTextPosition" or key == "auraStackTextSize"
            or key == "auraStackTextX" or key == "auraStackTextY" or key == "auraStackTextColor"
    elseif kind == "nameRaidMarker" then
        local nameSlot = ns.FindNameSlot and ns.FindNameSlot(db)
        if not nameSlot then return false end
        if key == "nameRaidMarkerEnabled" then return true end
        if key == "nameRaidMarkerSize" then return Value(db, "nameRaidMarkerEnabled", false) == true end
        return false
    elseif kind == "raidMarker" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == "raidMarkerCoreSize" then return true end
        return key == pos .. "SlotRaiseStrata"
    elseif kind == "rareIndicator" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == "rareCoreSize" then return true end
        return key == pos .. "SlotRaiseStrata"
    elseif kind == "questIndicator" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == "questCoreSize" then return true end
        return key == pos .. "SlotRaiseStrata"
    elseif kind == "questText" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == "questObjectiveTextSize" or key == "showQuestObjectiveTypeIcon" then return true end
        if key == "questObjectiveTypeIconScale" then return Value(db, "showQuestObjectiveTypeIcon", false) == true end
        return key == pos .. "SlotRaiseStrata"
    elseif kind == "factionIndicator" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == "factionCoreSize" or key == "factionStyle" or key == "factionPvP" then return true end
        return key == pos .. "SlotRaiseStrata"
    elseif kind == "classPower" then
        if Value(db, "showClassPower", false) ~= true then return false end
        if key == "classPowerPos" or key == "classPowerScale" or key == "classPowerGap"
            or key == "classPowerClassColors" or key == "classPowerBgColor"
            or key == "classPowerShape" or key == "classPowerBorder" then
            return true
        end
        if key == "classPowerCustomColor" then return Value(db, "classPowerClassColors", true) ~= true end
        if key == "classPowerBorderSize" or key == "classPowerBorderColor" then
            return Value(db, "classPowerBorder", false) == true
        end
        return false
    elseif kind == "arrows" then
        if Value(db, "showTargetArrows", false) ~= true then return false end
        if key == "independentArrowMode" or key == "independentArrowSpacing"
            or key == "targetArrowStyle" or key == "targetArrowScale"
            or key == "targetArrowClassColor" then
            return true
        end
        if key == "targetArrowColor" then return Value(db, "targetArrowClassColor", false) ~= true end
        return false
    elseif kind == "debuffs" or kind == "buffs" or kind == "cc" then
        local pos = E.ActiveCoreSlot(db, kind)
        if not pos then return false end
        if key == pos .. "SlotRaiseStrata" then return true end
        if (pos == "topleft" or pos == "topright") and key == pos .. "SlotGrowth" then return true end
        return false
    end
    local prefix = castKeys[kind]
    if prefix then
        if not E.CastAvailable(db, kind) then return false end
        if key == prefix .. "Size" or key == prefix .. "Color" then
            if kind == "castTarget" and key == "castTargetColor" then
                return Value(db, "castTargetClassColor", true) ~= true
            end
            return true
        end
        if nativeBooleans[key] and (key == prefix .. "Wrap" or (kind == "castTarget" and key == "castTargetClassColor")) then
            return true
        end
        if kind == "castText" then
            return key == (Value(db, "castCombineNameTarget", false) and "castCombinedWidthPct" or "castNameWidthPct")
        end
        return kind == "castTarget" and key == "castTargetWidthPct"
    end
    local sf = slotFields[key]
    if kind == "nameText" then
        local nameSlot = ns.FindNameSlot and ns.FindNameSlot(db)
        if not nameSlot then return false end
        if key == "nameRaidMarkerEnabled" then return true end
        if key == "nameRaidMarkerSize" then return Value(db, "nameRaidMarkerEnabled", false) == true end
        if key == "enemyNameWidthPct" or key == "enemyNameWrap" then
            return not cornerSlots[nameSlot]
        end
        if not sf or sf.slot ~= nameSlot then return false end
        local slot, suffix = sf.slot, sf.suffix
        if suffix == "Size" or suffix == "ColorMode" or suffix == "NameFormat" then return true end
        if suffix == "Color" then
            local mode = ns.NP_SlotColorMode and ns.NP_SlotColorMode(slot, db) or Value(db, slot .. "ColorMode", "custom")
            return mode == "custom"
        end
        return false
    end
    if kind == "healthText" then
        if not sf then return false end
        local slot, suffix = sf.slot, sf.suffix
        local el = Value(db, slot)
        if not IsHealthElement(el) then return false end
        if suffix == "Size" or suffix == "ColorMode" then return true end
        if suffix == "WidthPct" or suffix == "Wrap" then return not cornerSlots[slot] end
        if suffix == "PctDecimal" then return IsPercentHealthElement(el) end
        if suffix == "Color" then
            local mode = ns.NP_SlotColorMode and ns.NP_SlotColorMode(slot, db) or Value(db, slot .. "ColorMode", "custom")
            return mode == "custom"
        end
        return false
    end
    return false
end

local function ValidNumber(range, value)
    if type(value) ~= "number" or not (value >= range[1] and value <= range[2]) then return false end
    local step = range[3]
    if step then
        local scaled = value / step
        return math.abs(scaled - math.floor(scaled + 0.5)) < 1e-4
    end
    return value == math.floor(value)
end

local function IsValidAbsorbStyle(v)
    if v == nil then return true end
    if ENUMS.absorbStyles[v] then return true end
    return type(v) == "string" and v:find("^sm:") ~= nil and ns.healthBarTextures and ns.healthBarTextures[v] ~= nil
end

local function IsValidFactionStyle(v)
    if v == nil then return true end
    local labels = EllesmereUI and EllesmereUI.FACTION_ART_LABELS
    if type(labels) == "table" then return labels[v] ~= nil end
    return type(v) == "string" and v ~= ""
end

local function IsValidArrowStyle(v)
    if v == nil then return true end
    if ns.TARGET_ARROW_STYLES then return ns.TARGET_ARROW_STYLES[v] ~= nil end
    return v == "simple" or v == "double"
end

function E.WriteNative(db, kind, key, value)
    if InCombatLockdown() or not E.NativeEnabled(db, kind, key) then return false end
    local sf = slotFields[key]
    if sf and sf.suffix == "ColorMode" then
        if value ~= nil and not ENUMS.colorModes[value] then return false end
        db[key] = value
        return true
    elseif sf and sf.suffix == "NameFormat" then
        if value == "full" then value = nil end
        if value ~= nil and not ENUMS.nameFormats[value]
            and not (type(value) == "number" and value >= 1 and value <= 99 and value == math.floor(value)) then
            return false
        end
        db[key] = value
        return true
    end
    if key == "bgAlpha" then
        if value == nil then db.bgAlpha = nil; return true end
        if not ValidNumber(nativeRanges.bgAlpha, value) then return false end
        db.bgAlpha = value / 100
        return true
    elseif key == "absorbStyle" then
        if not IsValidAbsorbStyle(value) then return false end
        db.absorbStyle = value
        if value ~= nil then db.absorbAlpha = E.AbsorbDefaultAlpha(value) end
        return true
    elseif key == "absorbEdgeMode" then
        if value ~= nil and not ENUMS.absorbEdgeModes[value] then return false end
        db[key] = value
        return true
    elseif key == "auraStackTextPosition" then
        if value ~= nil and not ENUMS.timerPositions[value] then return false end
        db[key] = value
        return true
    elseif key == "topleftSlotGrowth" or key == "toprightSlotGrowth" then
        if value ~= nil and not ENUMS.slotGrowths[value] then return false end
        db[key] = value
        return true
    elseif key == "factionStyle" then
        if not IsValidFactionStyle(value) then return false end
        db[key] = value
        return true
    elseif key == "factionPvP" then
        if value ~= nil and not ENUMS.factionPvP[value] then return false end
        db[key] = value
        return true
    elseif key == "classPowerPos" then
        if value ~= nil and not ENUMS.classPowerPos[value] then return false end
        db[key] = value
        return true
    elseif key == "classPowerShape" then
        if value ~= nil and not ENUMS.classPowerShapes[value] then return false end
        db[key] = value
        return true
    elseif key == "targetArrowStyle" then
        if not IsValidArrowStyle(value) then return false end
        db[key] = value
        return true
    elseif key == "independentArrowMode" then
        if value ~= nil and not ENUMS.arrowModes[value] then return false end
        db[key] = value
        return true
    end
    if nativeTextures[key] then
        if value ~= nil and value ~= "none" and not (ns.healthBarTextures and ns.healthBarTextures[value] ~= nil) then
            return false
        end
        db[key] = value
        return true
    end
    if key == "classPowerGap" then
        if value == nil then
            if db[key] ~= nil then db[key] = nil end
            return true
        end
        local pp = EllesmereUI.PP
        local lo, hi = -5, 10
        if pp and pp.ToPixels and pp.FromPixels then
            lo, hi = pp.FromPixels(pp.ToPixels(lo)), pp.FromPixels(pp.ToPixels(hi))
        end
        if type(value) ~= "number" or not (value >= lo and value <= hi) then return false end
        if db[key] ~= value then db[key] = value end
        return true
    end
    if nativeColors[key] then
        if value ~= nil and not IsValidColor(value) then return false end
        if value and key == "classPowerBgColor" then
            local prev = Value(db, "classPowerBgColor", { r = 0.082, g = 0.082, b = 0.082, a = 1 })
            db[key] = { r = value.r, g = value.g, b = value.b, a = value.a ~= nil and value.a or (prev and prev.a) or 1 }
        elseif value and key == "classPowerBorderColor" then
            db[key] = { r = value.r, g = value.g, b = value.b, a = 1 }
        else
            db[key] = value and CopyColor(value) or nil
        end
        return true
    end
    if nativeBooleans[key] then
        if value ~= nil and type(value) ~= "boolean" then return false end
        db[key] = value
        return true
    end
    local range = nativeRanges[key]
    if not range then return false end
    if value ~= nil and not ValidNumber(range, value) then return false end
    if value ~= nil and range[3] then
        value = math.floor(value / range[3] + 0.5) * range[3]
    end
    db[key] = value
    return true
end

-- Text Slot Content atomic planning & writing: enforces native restrictions
-- (combo vs centered name) and prevents silent content loss by rejecting any
-- duplicate assignment already held by another text slot.
local UNSET = "__unset"

function E.SnapshotTextSlot(db, slotKey)
    local cmKey = slotKey .. "ColorMode"
    return {
        [slotKey] = db[slotKey] == nil and UNSET or db[slotKey],
        [cmKey] = db[cmKey] == nil and UNSET or db[cmKey],
    }
end

function E.PlanTextSlot(db, slotKey, element)
    if not (db and slotLabels[slotKey] and ENUMS.textElements[element]) then return nil, "invalid" end
    if element ~= "none" and element ~= "custom" then
        if (slotKey == "textSlotLeft" or slotKey == "textSlotRight")
            and ns.IsComboHealthText and ns.IsComboHealthText(element)
            and IsNameElement(Value(db, "textSlotCenter", "none")) then
            return nil, "combo_center"
        end
        if slotKey == "textSlotCenter" and IsNameElement(element) then
            for _, sideKey in ipairs({ "textSlotLeft", "textSlotRight" }) do
                local sideEl = Value(db, sideKey, "none")
                if ns.IsComboHealthText and ns.IsComboHealthText(sideEl) then
                    return nil, "combo_center"
                end
            end
        end
        for _, key in ipairs(ns.textSlotKeys) do
            if key ~= slotKey then
                local cur = Value(db, key, "none")
                if cur == element or (IsNameElement(element) and IsNameElement(cur)) then
                    return nil, "conflict", slotLabels[key] or key
                end
            end
        end
    end
    local snap = E.SnapshotTextSlot(db, slotKey)
    local prevEl = Value(db, slotKey, "none")
    snap[slotKey] = element
    if element == "targetOfTarget" and prevEl ~= "targetOfTarget" then
        local cmKey = slotKey .. "ColorMode"
        local probe = {}
        for k, v in pairs(db) do probe[k] = v end
        probe[slotKey] = element
        probe[cmKey] = nil
        local derived = ns.NP_SlotColorMode and ns.NP_SlotColorMode(slotKey, probe) or "custom"
        snap[cmKey] = derived ~= "class" and "class" or UNSET
    end
    return snap
end

function E.WriteTextSlot(db, slotKey, snap)
    if InCombatLockdown() or not (db and slotLabels[slotKey] and type(snap) == "table") then return false end
    local cmKey = slotKey .. "ColorMode"
    for k in pairs(snap) do
        if k ~= slotKey and k ~= cmKey then return false end
    end
    local el = snap[slotKey]
    if el == nil then return false end
    if el ~= UNSET and not ENUMS.textElements[el] then return false end
    local cm = snap[cmKey]
    if cm == nil then return false end
    if cm ~= UNSET and not ENUMS.colorModes[cm] then return false end
    if el == UNSET then db[slotKey] = nil else db[slotKey] = el end
    if cm == UNSET then db[cmKey] = nil else db[cmKey] = cm end
    return true
end

local function RefreshTextColors(plate)
    if plate._scMemo then
        for _, entry in pairs(plate._scMemo) do entry[1] = nil end
    end
    if ns.NP_RefreshSlotClassFlags then ns.NP_RefreshSlotClassFlags() end
end

local function ApplyFriendlyTextures(kind)
    for _, plate in pairs(ns.friendlyPlates or {}) do
        if kind == "healthBar" and ns.ApplyHealthBarTexture then ns.ApplyHealthBarTexture(plate)
        elseif kind == "castBar" and ns.ApplyCastBarTexture then ns.ApplyCastBarTexture(plate) end
        if ns.ApplyBarBackgrounds then ns.ApplyBarBackgrounds(plate) end
    end
end

function E.RefreshNative(kind, key)
    if InCombatLockdown() then
        (ns.CombatQueue or EllesmereUI.CombatQueue).Defer("NPElementNativeRefresh", function() E.RefreshNative(kind, key) end)
        return false
    end
    ns._npAppearanceGen = (ns._npAppearanceGen or 0) + 1
    if kind == "auraStacks" then
        if ns.NPC_ReloadAll then ns.NPC_ReloadAll() end
        return true
    elseif kind == "textSlots" then
        if ns.RefreshAllSettings then ns.RefreshAllSettings() end
        return true
    elseif kind == "classPower" then
        if ns.RefreshClassPower then ns.RefreshClassPower() end
        return true
    elseif kind == "arrows" then
        if key == "independentArrowMode" or key == "independentArrowSpacing" then
            if ns.NP_RefreshAuraPositions then ns.NP_RefreshAuraPositions() end
        end
        for _, plate in pairs(ns.plates) do
            if plate.ApplyTarget then plate:ApplyTarget() end
            if ns.PositionArrowsOutsideAuras then ns.PositionArrowsOutsideAuras(plate) end
        end
        return true
    elseif kind == "debuffs" or kind == "buffs" or kind == "cc" then
        if ns.RefreshAllSettings then ns.RefreshAllSettings() end
        return true
    elseif kind == "raidMarker" or kind == "rareIndicator" or kind == "questIndicator"
        or kind == "questText" or kind == "factionIndicator" then
        if kind == "questText" and (key == "questObjectiveTextSize" or key == "showQuestObjectiveTypeIcon") then
            if ns.RefreshQuestObjective then ns.RefreshQuestObjective() end
        end
        local _, strataSuffix = key and CoreSlotKeyKind(key)
        if strataSuffix == "RaiseStrata" then
            if ns.RefreshAllSettings then ns.RefreshAllSettings() end
            return true
        end
        for _, plate in pairs(ns.plates) do
            if kind == "raidMarker" and plate.UpdateRaidIcon then plate:UpdateRaidIcon()
            elseif (kind == "rareIndicator" or kind == "questIndicator") and plate.UpdateClassification then plate:UpdateClassification()
            elseif kind == "questText" and plate.UpdateQuestText then plate:UpdateQuestText()
            elseif kind == "factionIndicator" and plate.UpdateFaction then plate:UpdateFaction() end
        end
        return true
    end
    if kind == "healthText" or kind == "nameText" or kind == "nameRaidMarker" then
        if ns.NP_RefreshSlotClassFlags then ns.NP_RefreshSlotClassFlags() end
    end
    local w = ns.GetHealthBarWidth and ns.GetHealthBarWidth() or (150 + Value(profile, "healthBarWidth", 6))
    local h = ns.GetHealthBarHeight and ns.GetHealthBarHeight() or Value(profile, "healthBarHeight", 17)
    if kind == "healthBar" and (key == "absorbStyle" or key == "absorbAlpha" or key == "absorbEdgeMode" or key == "absorbColor") then
        if ns.ApplyAbsorbStyleAll then ns.ApplyAbsorbStyleAll() end
        return true
    end
    for _, plate in pairs(ns.plates) do
        if castKeys[kind] then
            local prefix = castKeys[kind]
            local fs = kind == "castText" and plate.castName or kind == "castTime" and plate.castTimer or plate.castTarget
            if fs then
                ns.SetFSFont(fs, Value(profile, prefix .. "Size", 10), ns.GetNPOutline())
                if kind ~= "castTime" then
                    local wrap = Value(profile, prefix .. "Wrap", false)
                    fs:SetWordWrap(wrap)
                    fs:SetMaxLines(wrap and 2 or 1)
                end
                if kind == "castText" or kind == "castTime" then
                    local c = Value(profile, prefix .. "Color", { r = 1, g = 1, b = 1 })
                    if fs.SetTextColor and c then fs:SetTextColor(c.r, c.g, c.b, 1) end
                elseif kind == "castTarget" and Value(profile, "castTargetClassColor", true) ~= true then
                    local c = Value(profile, "castTargetColor", { r = 1, g = 1, b = 1 })
                    if fs.SetTextColor and c then fs:SetTextColor(c.r, c.g, c.b, 1) end
                end
            end
            E.PlaceCastText(plate, profile)
        elseif kind == "healthText" then
            RefreshTextColors(plate)
            plate:ApplyHealthTextAppearance()
            if plate.UpdateHealthValues then plate:UpdateHealthValues() end
        elseif kind == "nameText" or kind == "nameRaidMarker" then
            RefreshTextColors(plate)
            local nameSlot = ns.FindNameSlot and ns.FindNameSlot(profile)
            if nameSlot and plate.name and plate.name.SetTextColor then
                local c = Value(profile, nameSlot .. "Color", { r = 1, g = 1, b = 1 })
                if c then plate.name:SetTextColor(c.r, c.g, c.b, 1) end
            end
            plate:RefreshNamePosition()
            if plate.UpdateName then plate:UpdateName() end
            if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(plate) end
        elseif kind == "healthBar" then
            if key == "bgColor" or key == "bgAlpha" then
                if ns.ApplyBarBackgrounds then
                    ns.ApplyBarBackgrounds(plate)
                elseif plate.healthBG and plate.healthBG.SetColorTexture then
                    local c = Value(profile, "bgColor", { r = 0.08, g = 0.08, b = 0.08 })
                    local a = Value(profile, "bgAlpha", 0.6)
                    plate.healthBG:SetColorTexture(c.r, c.g, c.b, a)
                end
            elseif key == "healthBarTexture" or key == "healthTextureBg" then
                if ns.ApplyHealthBarTexture then ns.ApplyHealthBarTexture(plate) end
                if ns.ApplyBarBackgrounds then ns.ApplyBarBackgrounds(plate) end
            else
                local ch = PlateCastHeight(plate, profile)
                plate.health:SetSize(w, h)
                ns.NP_SizeAbsorbBars(plate, w, h)
                ns.LayoutCastBar(plate, w, ch)
                ns.LayoutCastIcon(plate, ch)
                ns.NP_SetSparkHeight(plate, ch)
                plate.kickMarker:SetSize(w, ch)
                plate:ApplyBorder()
                if ns.NP_Forever and ns.NP_Forever() and ns.NP_ApplyForeverLevelBox then
                    ns.NP_ApplyForeverLevelBox(plate, h)
                end
                plate:UpdateNameWidth()
                E.PlaceCastText(plate, profile)
            end
        elseif kind == "castBar" then
            if key == "castBarTexture" or key == "castTextureBg" then
                if ns.ApplyCastBarTexture then ns.ApplyCastBarTexture(plate) end
                if ns.ApplyBarBackgrounds then ns.ApplyBarBackgrounds(plate) end
            elseif key == "castBarSparkEnabled" then
                if plate.castSpark then plate.castSpark:SetShown(Value(profile, "castBarSparkEnabled", true) ~= false) end
            elseif key == "castBorderSize" or key == "castBorderColor" then
                if plate.ApplyCastBorder then plate:ApplyCastBorder() end
                if plate.ApplyCastBorderColor then plate:ApplyCastBorderColor() end
            elseif key == "castBar" or key == "castBarUninterruptible" or key == "castBarImportant" then
                if plate.castBarOverlay and not plate._blizzShieldFill then
                    local uc = Value(profile, "castBarUninterruptible", { r = 0.7, g = 0.7, b = 0.7 })
                    if uc and plate.castBarOverlay.SetVertexColor then
                        plate.castBarOverlay:SetVertexColor(uc.r, uc.g, uc.b)
                    end
                end
                if plate.ApplyCastColor then plate:ApplyCastColor(plate._kickProtected) end
            else
                local ch = PlateCastHeight(plate, profile)
                ns.LayoutCastBar(plate, w, ch)
                ns.LayoutCastIcon(plate, ch)
                if ns.NP_SetSparkHeight then ns.NP_SetSparkHeight(plate, ch) end
                if plate.kickMarker then plate.kickMarker:SetSize(w, ch) end
            end
        elseif kind == "castIcon" then
            local ch = PlateCastHeight(plate, profile)
            ns.LayoutCastBar(plate, w, ch)
            ns.LayoutCastIcon(plate, ch)
            if ns.ApplyCastIconBorder then ns.ApplyCastIconBorder(plate) end
            if plate.UpdateBorderWrap and (plate._wrapActive or plate._cbWrapActive) then
                plate:UpdateBorderWrap()
            end
        end
    end
    if key == "healthBarTexture" or key == "healthTextureBg" or key == "castBarTexture" or key == "castTextureBg" then
        ApplyFriendlyTextures(kind)
    elseif (kind == "healthBar" or kind == "castBar") and ns.ApplyNamePlateClickArea then
        ns.ApplyNamePlateClickArea()
    end
    return true
end

-- Offsets extend the accepted aura schema without modifying its data or backup.
function E.Write(db, kind, value)
    if InCombatLockdown() or not kinds[kind] or not E.ValidPosition(value) then return false end
    if value == nil then
        if type(db.elementPositionOffsets) == "table" then db.elementPositionOffsets[kind] = nil end
    else
        if type(db.elementPositionOffsets) ~= "table" then db.elementPositionOffsets = {} end
        local previous = db.elementPositionOffsets[kind]
        local merged = {}
        if type(previous) == "table" then for key, v in pairs(previous) do merged[key] = v end end
        for key, v in pairs(value) do merged[key] = v end
        db.elementPositionOffsets[kind] = merged
    end
    return true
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

local function PlaceText(plate, fs, key, kind, db)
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
    fs:ClearAllPoints()
    fs:SetPoint(point, plate.health, relative, PP.Scale(x) + dx, PP.Scale(y) + dy)
end

local function PlaceName(plate)
    PlaceText(plate, plate.name, ns.FindNameSlot(), "nameText", profile)
end

local function PlaceHealth(plate)
    local cache = plate._cachedHealthSlots
    if not cache then return end
    for i = 1, cache._count or 0 do
        local entry = cache[i]
        if entry.fs == plate.hpText or entry.fs == plate.hpNumber then
            PlaceText(plate, entry.fs, entry.slotKey, "healthText", profile)
        end
    end
end

local function PlaceBox(plate)
    local box = plate._fvLevelBox or plate._fvLevelBoxSpare
    if not box then return end
    local x, y = E.Offset(profile, "levelBox")
    box:ClearAllPoints()
    box:SetPoint("LEFT", plate.health, "RIGHT", PP.Scale(ns.NP_FOREVER_LVL.gap) + x, PP.Scale(0.5) + y)
end

local function PlaceRaidMarker(plate)
    local f = plate.raidFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "raidMarker")
    if pos then E.PlaceCoreIndicator(plate.health, f, pos, "raidMarker", profile, 0) end
end

local function PlaceRareIndicator(plate)
    local f = plate.classFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "rareIndicator")
    if pos then E.PlaceCoreIndicator(plate.health, f, pos, "rareIndicator", profile, 2) end
end

local function PlaceQuestIndicator(plate)
    local f = plate.questFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "questIndicator")
    if pos then E.PlaceCoreIndicator(plate.health, f, pos, "questIndicator", profile, 2) end
end

local function PlaceQuestText(plate)
    local f = plate.questTextFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "questText")
    if pos then E.PlaceCoreIndicator(plate.health, f, pos, "questText", profile, 2) end
end

local function PlaceFactionIndicator(plate)
    local f = plate.factionFrame
    if not (f and f:IsShown()) then return end
    local pos = E.ActiveCoreSlot(profile, "factionIndicator")
    if pos then E.PlaceCoreIndicator(plate.health, f, pos, "factionIndicator", profile, 2) end
end

E.Anchors._placeFallback = function(plate, kind, db)
    if kind == "nameText" then PlaceName(plate)
    elseif kind == "levelBox" then PlaceBox(plate)
    elseif kind == "raidMarker" then PlaceRaidMarker(plate)
    elseif kind == "rareIndicator" then PlaceRareIndicator(plate)
    elseif kind == "questIndicator" then PlaceQuestIndicator(plate)
    elseif kind == "questText" then PlaceQuestText(plate)
    elseif kind == "factionIndicator" then PlaceFactionIndicator(plate)
    elseif castKeys[kind] then E.PlaceCastText(plate, db or profile)
    elseif kind == "castBar" then
        local w = ns.GetHealthBarWidth and ns.GetHealthBarWidth() or (150 + Value(db or profile, "healthBarWidth", 6))
        E.PlaceCastBar(plate, db or profile, w, PlateCastHeight(plate, db or profile), false)
    elseif kind == "castIcon" then
        E.PlaceCastIcon(plate, db or profile, PlateCastHeight(plate, db or profile), false)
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
        PlaceText(holder, frame, slot, "nameText", d)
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
        E.PlaceCastText(holder, d)
    end
end

local function WithBarOnlyGlow(fn, ...)
    if not E.CastIconDetached(profile) or not ns.GetShowCastIcon then
        return fn(...)
    end
    local saved = ns.GetShowCastIcon
    ns.GetShowCastIcon = function() return false end
    local ok, err = pcall(fn, ...)
    ns.GetShowCastIcon = saved
    if not ok then error(err, 0) end
end

local overrides = {}
function overrides.UpdateCastText(self, ...)
    originals.UpdateCastText(self, ...)
    E.PlaceCastText(self, profile)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.PlaceSlotText(self, fs, slot, x, y)
    originals.PlaceSlotText(self, fs, slot, x, y)
    if fs == self.hpText or fs == self.hpNumber then
        PlaceText(self, fs, slot.key, "healthText", profile)
    elseif fs == self.name then
        PlaceName(self)
        E.Anchors.ApplyForPlate(self, profile)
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
    E.Anchors.ApplyForPlate(self, profile)
    if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(self) end
end

function overrides.UpdateRaidIcon(self, ...)
    originals.UpdateRaidIcon(self, ...)
    PlaceRaidMarker(self)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.UpdateClassification(self, ...)
    originals.UpdateClassification(self, ...)
    PlaceRareIndicator(self)
    PlaceQuestIndicator(self)
    PlaceFactionIndicator(self)
    PlaceQuestText(self)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.UpdateQuestText(self, ...)
    originals.UpdateQuestText(self, ...)
    PlaceQuestText(self)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.UpdateFaction(self, ...)
    originals.UpdateFaction(self, ...)
    PlaceFactionIndicator(self)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.ApplyAppearance(self, ...)
    originals.ApplyAppearance(self, ...)
    PlaceName(self)
    PlaceHealth(self)
    PlaceBox(self)
    PlaceRaidMarker(self)
    PlaceRareIndicator(self)
    PlaceQuestIndicator(self)
    PlaceQuestText(self)
    PlaceFactionIndicator(self)
    E.PlaceCastText(self, profile)
    E.Anchors.ApplyForPlate(self, profile)
end

function overrides.UpdateImportantCastGlow(self, ...)
    WithBarOnlyGlow(originals.UpdateImportantCastGlow, self, ...)
end

function overrides.UpdateCastTargetGlow(self, ...)
    WithBarOnlyGlow(originals.UpdateCastTargetGlow, self, ...)
end

local nsOverrides = {}
function nsOverrides.NP_ApplyForeverLevelBox(plate, ...)
    nsOriginals.NP_ApplyForeverLevelBox(plate, ...)
    if plate._mixedIn then PlaceBox(plate) end
end

function nsOverrides.LayoutCastBar(plate, footprintW, castH)
    E.PlaceCastBar(plate, profile, footprintW, castH, false)
    E.Anchors.ApplyForPlate(plate, profile)
end

function nsOverrides.LayoutCastIcon(plate, castH)
    E.PlaceCastIcon(plate, profile, castH, false)
    E.Anchors.ApplyForPlate(plate, profile)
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

function nsOverrides.NP_PlaceCastGlowArt(plate)
    WithBarOnlyGlow(nsOriginals.NP_PlaceCastGlowArt, plate)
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
    if not plate._mixedIn then return end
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
        if ns.LayoutCastBar then ns.LayoutCastBar(plate, w, ch) end
        if ns.LayoutCastIcon then ns.LayoutCastIcon(plate, ch) end
        E.PlaceCastText(plate, profile)
        if ns.ApplyCastIconBorder then ns.ApplyCastIconBorder(plate) end
        if plate.UpdateBorderWrap and (plate._wrapActive or plate._cbWrapActive
            or (nsOriginals.GetWrapBorderCastbar and nsOriginals.GetWrapBorderCastbar())) then
            plate:UpdateBorderWrap()
        end
        if ns.PositionArrowsOutsideAuras then ns.PositionArrowsOutsideAuras(plate) end
        E.Anchors.ApplyForPlate(plate, profile)
        if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(plate) end
    end
    if ns.RefreshClassPower then ns.RefreshClassPower() end
end

-- The native pool copies methods once. Rebind both active and recycled plates
-- at configuration boundaries, retaining the original functions while off.
function E.Configure(db)
    if InCombatLockdown() then
        (ns.CombatQueue or EllesmereUI.CombatQueue).Defer("NPElementPositions", function() E.Configure(ns.NP_GetProfile()) end)
        return false
    end
    local active = db and db.independentAuraPositions == true and db.auraPositionSchema == 2 or false
    profile = db
    E.Anchors.Compile(active and db or nil)
    if active ~= enabled then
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
        local pool = I.frameCache
        if pool then
            if pool.EnumerateActive then
                for plate in pool:EnumerateActive() do Assign(plate, active) end
            end
            if pool.EnumerateInactive then
                for plate in pool:EnumerateInactive() do Assign(plate, active) end
            elseif type(pool.inactiveObjects) == "table" then
                for _, plate in pairs(pool.inactiveObjects) do Assign(plate, active) end
            end
        end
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

local function ShiftPreviewRegion(f, dx, dy)
    if not (f and f:IsShown() and f.GetNumPoints and f:GetNumPoints() == 1) then return end
    local pt, rel, rp, x, y = f:GetPoint(1)
    if pt and rel then
        f:ClearAllPoints()
        f:SetPoint(pt, rel, rp, (x or 0) + dx, (y or 0) + dy)
    end
end

-- Renderer-owned preview regions only. No live references enter the editor.
function E.Preview(pv, db)
    if not (db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return end
    local plate = { health = pv._health, cast = pv._cast, castIconFrame = pv._castIconFrame,
        _nameRaidMarkerShown = Value(db, "nameRaidMarkerEnabled", false) == true }
    local barW = 150 + Value(db, "healthBarWidth", 6)
    local nameSlot = ns.FindNameSlot and ns.FindNameSlot(db)
    PlaceText(plate, pv._nameFS, nameSlot, "nameText", db)
    if nameSlot == "textSlotTop" and pv._nameFS then
        pv._nameFS:SetWidth(E.IndependentNameWidth(db, barW, plate._nameRaidMarkerShown))
        if ns.ReflowFontString then ns.ReflowFontString(pv._nameFS) end
    end
    local customTop = pv._customFS and pv._customFS.textSlotTop
    if customTop and Value(db, "textSlotTop") == "custom" then
        local c = ns.NP_CustomCompiled and ns.NP_CustomCompiled("textSlotTop", db)
        if c and c.has and c.has.name then
            customTop:SetWidth(E.IndependentCustomTopNameWidth(db, barW))
            if ns.ReflowFontString then ns.ReflowFontString(customTop) end
        end
    end
    for _, key in ipairs(slotOrder) do
        local element = Value(db, key)
        if element == "healthNumber" then PlaceText(plate, pv._hpNumber, key, "healthText", db)
        elseif element == "healthPercent" or element == "healthPercentNoSign"
            or (ns.IsComboHealthText and ns.IsComboHealthText(element)) then
            PlaceText(plate, pv._hpText, key, "healthText", db)
        end
    end
    local castH = Value(db, "castBarHeight", 17)
    E.PlaceCastBar(plate, db, barW, castH, true)
    if pv._castIconFrame then
        E.PlaceCastIcon(plate, db, castH, true)
        pv._castIconFrame:SetShown(E.CastIconAvailable(db))
    end
    E.PlaceCastText({ health = pv._health, castName = pv._castNameFS, castTimer = pv._castTimerFS, castTarget = pv._castTargetFS }, db)
    for kind in pairs(castKeys) do
        local targets = E.Targets(pv, kind)
        if targets[1] then targets[1]:SetShown(E.CastAvailable(db, kind)) end
    end
    if pv._fvLevelBox then
        local x, y = E.Offset(db, "levelBox")
        pv._fvLevelBox:ClearAllPoints()
        pv._fvLevelBox:SetPoint("LEFT", pv._health, "RIGHT", PP.Scale(ns.NP_FOREVER_LVL.gap) + x, PP.Scale(0.5) + y)
    end
    local hl = pv._health and pv._health.GetFrameLevel and pv._health:GetFrameLevel() or 0
    local function SyncPreviewStrata(frame, kindName)
        if frame and frame.SetFrameLevel then
            local raised = E.ElementRaiseStrata(db, kindName)
            frame:SetFrameLevel(hl + (raised and 13 or 9))
        end
    end
    if pv._raidFrame and pv._raidFrame:IsShown() then
        local pos = E.ActiveCoreSlot(db, "raidMarker")
        if pos then E.PlaceCoreIndicator(pv._health, pv._raidFrame, pos, "raidMarker", db, 0) end
        SyncPreviewStrata(pv._raidFrame, "raidMarker")
    end
    if pv._classIcon and pv._classIcon:IsShown() then
        local pos = E.ActiveCoreSlot(db, "rareIndicator")
        if pos then E.PlaceCoreIndicator(pv._health, pv._classIcon, pos, "rareIndicator", db, 2) end
        SyncPreviewStrata(pv._classIcon, "rareIndicator")
    end
    if pv._questIcon and pv._questIcon:IsShown() then
        local pos = E.ActiveCoreSlot(db, "questIndicator")
        if pos then E.PlaceCoreIndicator(pv._health, pv._questIcon, pos, "questIndicator", db, 2) end
        SyncPreviewStrata(pv._questIcon, "questIndicator")
    end
    if pv._questTextFrame and pv._questTextFrame:IsShown() then
        local pos = E.ActiveCoreSlot(db, "questText")
        if pos then E.PlaceCoreIndicator(pv._health, pv._questTextFrame, pos, "questText", db, 2) end
        SyncPreviewStrata(pv._questTextFrame, "questText")
    end
    if pv._factionIcon and pv._factionIcon:IsShown() then
        local pos = E.ActiveCoreSlot(db, "factionIndicator")
        if pos then E.PlaceCoreIndicator(pv._health, pv._factionIcon, pos, "factionIndicator", db, 2) end
        SyncPreviewStrata(pv._factionIcon, "factionIndicator")
    end
    local cpx, cpy = E.Offset(db, "classPower")
    if cpx ~= 0 or cpy ~= 0 then
        if pv._cpBar and pv._cpBar:IsShown() then
            ShiftPreviewRegion(pv._cpBar, cpx, cpy)
        elseif type(pv._cpPips) == "table" then
            for i = 1, #pv._cpPips do ShiftPreviewRegion(pv._cpPips[i], cpx, cpy) end
        end
        if pv._cpEnergy and pv._cpEnergy:IsShown() then
            ShiftPreviewRegion(pv._cpEnergy, cpx, cpy)
        end
    end
    E.Anchors.ApplyForPreview(pv, db)
end
