if EUI_CLIENT_BLOCKED then return end

local ns = EllesmereUI._ModuleNS["EllesmereUINameplates"]
local E = ns and ns.NP_ElementPositions
if not E then return end

local A, PP, defaults = E.Anchors, EllesmereUI.PP, ns.NP_GetDefaults()
local Value, IsClassic, castKeys, coreSlotLabels = E.Value, E.IsClassic, E.CastKeys, E.CoreSlotLabels
local PlaceText = E.PlaceText
local slotOrder = {}
for _, slot in ipairs(ns._npInternals.HP_BAR_SLOTS) do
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

-------------------------------------------------------------------------------
--  The preview's anchor pass: the editor and the Display page's preview place
--  anchored elements on the sample plate here (options-only; the live plates use
--  the runtime's compiled anchors).
-------------------------------------------------------------------------------
do
    local BuildOrder, ResolveAnchorTarget, SyncHiddenParentSize = A.BuildOrder, A.ResolveAnchorTarget, A.SyncHiddenParentSize
    local POINT_U, POINT_V, SafeNumber, PlacePoint = A.POINT_U, A.POINT_V, A.SafeNumber, E.PlacePoint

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

    local previewOrder, previewMap, previewParents, previewRootParents, PREVIEW_ROWS

    -- An aura row's anchor point is a point of its live container. The slot picks the corner of
    -- the container the icons start at, the growth only their direction, so a row can run out of
    -- it (Positions.Buildanchor). Returns the first sample icon's offset from the container at
    -- that point, then the row's growth, icon size and gap.
    function A.PreviewRowLayout(db, kind, icons, point)
        local first = icons[1]
        local fallbackSz = E.IndependentElementSize(kind == "cc" and "ccs" or kind, db)
        local w = (first.GetWidth and SafeNumber(first:GetWidth())) or fallbackSz
        local h = (first.GetHeight and SafeNumber(first:GetHeight())) or fallbackSz
        local gapKey = kind == "cc" and "ccSpacing" or (kind == "buffs" and "buffSpacing" or "debuffSpacing")
        local gap = Value(db, gapKey, 4)
        local growth, slot = E.ElementGrowth(db, kind), E.ActiveCoreSlot(db, kind)
        local extra, x, y = #icons - 1, 0, 0
        if growth == "up" then
            y = ((slot == "bottom" and 0.5 or -0.5) - POINT_V[point]) * extra * (h + gap)
        else
            x = (((slot == "left" or slot == "topright") and 0.5 or -0.5) - POINT_U[point]) * extra * (w + gap)
        end
        return x, y, growth, w, h, gap
    end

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
                        local rowX, rowY, growth, w, h, gap = A.PreviewRowLayout(db, childKind, icons, entry.point)
                        first:ClearAllPoints()
                        first:SetPoint(entry.point, anchorFrame, anchorRelPt, ex + entry.x + rowX, ey + entry.y + rowY)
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

local function IsBlizz()
    return ns.NP_Blizz and ns.NP_Blizz() == true or false
end

local function IsBlizzOnly()
    return ns.NP_BlizzOnly and ns.NP_BlizzOnly() == true or false
end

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
    slotGrowths = E.SlotGrowths,
    factionPvP = { dim = true, only = true, ignore = true },
    classPowerPos = { top = true, bottom = true },
    classPowerShapes = {
        rectangle = true, square = true, circle = true, diamond = true, hexagon = true,
        shield = true, rune = true, holypower = true, shard = true, combo = true,
        chi = true, arcane = true, essence = true,
    },
    arrowModes = E.ArrowModes,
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

-- Convert native anchors once while staging an explicit Slot Based migration.
function E.InitialCastOffsets(db)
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
        local _, bandShift = E.CastTextBandAnchor(point, width, shiftX, barW)
        local nativeX = bandShift + barOffX + Value(db, prefix .. "OffsetX", 0)
        local nativeY = y + Value(db, prefix .. "OffsetY", 0)
        offsets[kind] = {
            x = math.floor(nativeX + nativeInset - PP.Scale(nativeX + inset) + 0.5),
            y = math.floor(nativeY - PP.Scale(nativeY) + 0.5),
        }
    end
    return offsets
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

-- Same text type: one plate font string (the names; Health % and every combined
-- health text). Custom has one per position, so it never matches; Health # beside
-- a combined health text draws on two and stays allowed.
local function SameTextType(a, b)
    local fa = ns.NP_ElementFSKey(a)
    return fa ~= nil and fa == ns.NP_ElementFSKey(b)
end
-- The other text position showing element's text type (nil when none).
function E.TextSlotTakenBy(db, slotKey, element)
    if not ns.NP_ElementFSKey(element) then return nil end
    for _, key in ipairs(ns.textSlotKeys) do
        if key ~= slotKey and SameTextType(element, Value(db, key, "none")) then return key end
    end
end
E.SameTextType = SameTextType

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
        local owner = E.TextSlotTakenBy(db, slotKey, element)
        if owner then return nil, "conflict", slotLabels[owner] or owner end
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

function E.Write(db, kind, value)
    if InCombatLockdown() or not E.Supports(kind) or not E.ValidPosition(value) then return false end
    if value == nil then
        if type(db.elementPositionOffsets) == "table" then db.elementPositionOffsets[kind] = nil end
    else
        if type(db.elementPositionOffsets) ~= "table" then db.elementPositionOffsets = {} end
        local previous = db.elementPositionOffsets[kind]
        local merged = {}
        if type(previous) == "table" then
            for key, v in pairs(previous) do merged[key] = v end
        elseif kind == "castIcon" then
            merged.castBarX, merged.castBarY = 0, 0
        end
        for key, v in pairs(value) do merged[key] = v end
        db.elementPositionOffsets[kind] = merged
    end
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

-- How far below the preview's top its lowest shown element reaches, in the
-- preview's own units; nil while Slot Based or with nothing to measure. The
-- slot layout sizes the plate before E.Preview moves the elements, so the
-- caller grows the plate to fit what now hangs lower. Only the plate's own
-- elements count: a frame sized to the whole preview would grow it on every
-- repaint.
local DEPTH_FIELDS = { "_health", "_hpText", "_hpNumber", "_nameFS", "_fvLevelBox",
    "_cast", "_castIconFrame", "_castNameFS", "_castTimerFS", "_castTargetFS",
    "_raidFrame", "_classIcon", "_questIcon", "_questTextFrame", "_factionIcon",
    "_cpBar", "_cpEnergy", "_kickFrame" }
local DEPTH_LISTS = { "_debuffs", "_buffs", "_ccs", "_cpPips" }
local depthTop, depthScale, depthMax
local function MeasureDepth(r)
    if not (r and r.IsVisible and r:IsVisible()) then return end
    local bottom = r:GetBottom()
    if not bottom then return end
    local s = r.GetEffectiveScale and r:GetEffectiveScale() or depthScale
    local d = depthTop - bottom * s / depthScale
    if not depthMax or d > depthMax then depthMax = d end
end
function E.PreviewDepth(pv, db)
    if not (pv and db and db.independentAuraPositions == true and db.auraPositionSchema == 2) then return nil end
    local top = pv:GetTop()
    if not top then return nil end
    depthTop, depthScale, depthMax = top, pv:GetEffectiveScale(), nil
    for i = 1, #DEPTH_FIELDS do MeasureDepth(pv[DEPTH_FIELDS[i]]) end
    for i = 1, #DEPTH_LISTS do
        local list = pv[DEPTH_LISTS[i]]
        if type(list) == "table" then
            for j = 1, #list do MeasureDepth(list[j]) end
        end
    end
    if pv._arrows then MeasureDepth(pv._arrows.left); MeasureDepth(pv._arrows.right) end
    if type(pv._customFS) == "table" then
        for _, fs in pairs(pv._customFS) do MeasureDepth(fs) end
    end
    return depthMax
end

function E.WriteStrataOverride(db, kind, value)
    if InCombatLockdown() or not (db and E.SupportsStrataOverride(kind)) then return false end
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

function E.WriteGrowthOverride(db, kind, value)
    if InCombatLockdown() or not (db and E.SupportsGrowthOverride(kind)) then return false end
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

function A.Write(db, kind, entry)
    if InCombatLockdown() or not (db and A.CanBeChild(kind)) then return false, "blocked" end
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
