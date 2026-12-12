if EUI_CLIENT_BLOCKED then return end

local ns = EllesmereUI._ModuleNS["EllesmereUINameplates"]
if not ns then return end
local M = {}
ns.NPO_PositionMigration = M
local kinds = { "debuffs", "buffs", "cc", "kick", "arrows" }
local originalNativeFields = {
    debuffSlot = true, buffSlot = true, ccSlot = true, raidMarkerPos = true,
    classificationSlot = true, factionSlot = true, questTextSlot = true,
    classificationHideRare = true, classificationHideQuest = true,
    classificationIncludeFaction = true, replaceQuestIconWithObjective = true,
    debuffYOffset = true, sideAuraXOffset = true, auraSpacing = true,
    debuffSpacing = true, buffSpacing = true, ccSpacing = true,
    debuffCoreSize = true, buffCoreSize = true, ccCoreSize = true,
}
local addedNativeFields = {
    nameYOffset = true,
    raidMarkerCoreSize = true, rareCoreSize = true, questCoreSize = true, factionCoreSize = true,
    questObjectiveTextSize = true, showQuestObjectiveTypeIcon = true, questObjectiveTypeIconScale = true,
}
local orderFields = {}
local defaultOrder = "debuffs,buffs,ccs,raidmarker,rare,quest,questtext,faction"
for _, slot in ipairs({ "top", "bottom", "left", "right", "topleft", "topright" }) do
    for _, suffix in ipairs({ "XOffset", "YOffset", "Growth", "ElementSpacing", "Size" }) do
        originalNativeFields[slot .. "Slot" .. suffix] = true
    end
    local key = slot .. "SlotOrder"
    addedNativeFields[key], orderFields[key] = true, true
end
for _, key in ipairs({ "textSlotTop", "textSlotTopLeft", "textSlotTopRight" }) do
    addedNativeFields[key] = true
    addedNativeFields[key .. "Size"] = true
    addedNativeFields[key .. "YOffset"] = true
end
addedNativeFields.textSlotTopXOffset = true

-- These change the preview reference geometry, but belong to separate settings.
local referenceFields = {
    healthBarWidth = true, healthBarHeight = true,
    nameRaidMarkerEnabled = true, nameRaidMarkerSize = true, enemyNameWidthPct = true, enemyNameWrap = true,
    textSlotTopWidthPct = true, textSlotTopWrap = true, hideEnemyNameWhileCasting = true,
    castBarHeight = true, castBarOffsetX = true, castBarOffsetY = true,
    wrapBorderCastbar = true, showCastTimer = true, castTimerSize = true, castTimerSide = true,
    castNameSide = true, castTargetSide = true, castCombineNameTarget = true,
    castNameOffsetX = true, castNameOffsetY = true, castTargetOffsetX = true, castTargetOffsetY = true,
    castTimerOffsetX = true, castTimerOffsetY = true,
    showCastIcon = true, castbarIconInWidth = true, castIconOnRight = true, castIconFullSize = true,
    castIconScale = true, castIconOffsetX = true, castIconOffsetY = true,
    showClassPower = true, classPowerPos = true, classPowerScale = true, classPowerGap = true,
    classPowerShape = true, classPowerYOffset = true,
    debuffCropIcons = true, buffCropIcons = true, ccCropIcons = true,
    debuffCropPercent = true, buffCropPercent = true, ccCropPercent = true,
    useClassicStyle = true,
}
-- Forever-only geometry settings (ignored on Retail so they never cause spurious migration prompts).
local foreverReferenceFields = {
    foreverHideLevelBox = true, useForeverStyle = true,
    classPowerEnergyBar = true, classPowerEnergyHeight = true,
    classPowerEnergyAnchor = true, classPowerEnergyYOffset = true,
}

function M.HasNativePositions(db)
    local defaults = ns.defaults or (ns._NPO_OptEnv and ns._NPO_OptEnv.defaults) or {}
    for _, group in ipairs({ originalNativeFields, addedNativeFields, referenceFields }) do
        for key in pairs(group) do
            local value = rawget(db, key)
            if value ~= nil and value ~= defaults[key]
                and not (orderFields[key] and (value == defaultOrder or value == "")) then
                return true
            end
        end
    end
    if EllesmereUI and EllesmereUI.IS_FOREVER == true then
        for key in pairs(foreverReferenceFields) do
            local value = rawget(db, key)
            if value ~= nil and value ~= defaults[key] then
                return true
            end
        end
    end
    if ns.NP_GetProfile and ns.NP_GetProfile() == db then
        if EllesmereUI and EllesmereUI.IS_FOREVER == true and ns.NP_ForeverSide and ns.NP_ForeverSide() ~= 0 then
            return true
        end
        if ns.NP_ClassicSide and (ns.NP_ClassicSide("left") ~= 0 or ns.NP_ClassicSide("right") ~= 0) then
            return true
        end
    end
    return false
end

local function Copy(v, seen)
    if type(v) ~= "table" then
        if type(v) == "function" or type(v) == "userdata" or type(v) == "thread" then error("Invalid profile data") end
        if type(v) == "number" and (v ~= v or v == math.huge or v == -math.huge) then error("Invalid number") end
        return v
    end
    seen = seen or {}
    if seen[v] then error("Cyclic profile data") end
    seen[v] = true
    local t = {}
    for k, x in pairs(v) do t[Copy(k, seen)] = Copy(x, seen) end
    seen[v] = nil
    return t
end
M.Copy = Copy

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function IsContextBlocked()
    if EllesmereUI then
        if EllesmereUI.SpecOverrides_EditSessionActive and EllesmereUI.SpecOverrides_EditSessionActive() then
            return true, "edit_as"
        end
    end
    return false
end
M.IsContextBlocked = IsContextBlocked

function M.ContextToken()
    return (EllesmereUI.GetActiveProfileName and EllesmereUI.GetActiveProfileName()
            or (EllesmereUIDB and EllesmereUIDB.activeProfile)),
        EllesmereUI._specID,
        EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid()
end

function M.ValidatePositions(positions)
    if type(positions) ~= "table" then return false, EllesmereUI.L("Invalid position data") end
    for _, k in ipairs(kinds) do
        local v = positions[k]
        if (k == "kick" or k == "arrows") and v == nil then v = { x = 0, y = 0 } end
        if type(v) ~= "table" or type(v.x) ~= "number" or type(v.y) ~= "number"
            or v.x ~= v.x or v.y ~= v.y or v.x == math.huge or v.y == math.huge
            or v.x == -math.huge or v.y == -math.huge then return false, EllesmereUI.L("Invalid position data") end
        if v.x < -500 or v.x > 500 or v.y < -500 or v.y > 500 then return false, EllesmereUI.L("Position exceeds -500 ... 500") end
    end
    return true
end

local function StageCastOffsets(db, profile)
    local elements = ns.NP_ElementPositions
    if not elements or not elements.InitialCastOffsets then return true end
    local calculated = elements.InitialCastOffsets(db)
    local offsets = profile.elementPositionOffsets
    if offsets ~= nil and type(offsets) ~= "table" then return false end
    local changed
    for kind, v in pairs(calculated) do
        if not elements.ValidPosition(v) then return false end
        local previous = offsets and offsets[kind]
        if (previous ~= nil or v.x ~= 0 or v.y ~= 0)
            and (type(previous) ~= "table" or previous.x ~= v.x or previous.y ~= v.y) then
            offsets = offsets or {}
            local nextValue = type(previous) == "table" and previous or {}
            nextValue.x, nextValue.y = v.x, v.y
            offsets[kind] = nextValue
            changed = true
        end
    end
    profile.elementPositionOffsets = offsets
    return true, changed
end

function M.Stage(db, positions)
    if InCombatLockdown() or IsContextBlocked() or type(db) ~= "table" or (positions ~= nil and type(positions) ~= "table")
        or db.auraPositionSchema ~= nil
        or (db.auraPositionOffsets ~= nil and type(db.auraPositionOffsets) ~= "table") then return nil end
    if not positions and M.HasNativePositions(db) then return nil end
    local ok, stamp = pcall(Copy, db)
    if not ok then return nil end
    local profile = Copy(db)
    profile.auraPositionSchema, profile.independentAuraPositions = 2, true
    profile.auraPositionOffsets = Copy(db.auraPositionOffsets or {})
    for _, k in ipairs(kinds) do
        if positions and k ~= "kick" and k ~= "arrows" and positions[k] == nil then return nil end
        local old = profile.auraPositionOffsets[k]
        if old ~= nil and (type(old) ~= "table" or type(old.x) ~= "number" or type(old.y) ~= "number") then return nil end
        local v = positions and positions[k] or ((k == "kick" or k == "arrows") and old) or { x = 0, y = 0 }
        if type(v) ~= "table" or type(v.x) ~= "number" or type(v.y) ~= "number"
            or v.x ~= v.x or v.y ~= v.y or math.abs(v.x) == math.huge or math.abs(v.y) == math.huge then return nil end
        local nextValue = Copy(old or {})
        nextValue.x, nextValue.y = v.x, v.y
        profile.auraPositionOffsets[k] = nextValue
    end
    local calculated, valid, castChanged = pcall(StageCastOffsets, db, profile)
    if not calculated or not valid then return nil end
    local ctxProfile, ctxSpec, ctxCondition = M.ContextToken()
    return {
        source = db, stamp = stamp, profile = profile, castChanged = castChanged,
        profileName = ctxProfile, spec = ctxSpec, condition = ctxCondition,
    }
end

local function Current(tx)
    if InCombatLockdown() or IsContextBlocked() or type(tx) ~= "table" or type(tx.source) ~= "table"
        or type(tx.stamp) ~= "table" or tx.done or ns.NP_GetProfile() ~= tx.source then return false end
    local ctxProfile, ctxSpec, ctxCondition = M.ContextToken()
    if tx.profileName ~= ctxProfile or tx.spec ~= ctxSpec or tx.condition ~= ctxCondition then
        return false
    end
    local ok, current = pcall(Copy, tx.source)
    return ok and Equal(current, tx.stamp)
end
M.Current = Current

function M.Commit(tx)
    if not Current(tx) or type(tx.profile) ~= "table" or tx.profile.auraPositionSchema ~= 2
        or tx.profile.independentAuraPositions ~= true
        or not M.ValidatePositions(tx.profile.auraPositionOffsets) then return false end
    if not M.ValidateProfile(tx.profile) then return false end
    local ok, positions = pcall(Copy, tx.profile.auraPositionOffsets)
    if not ok then return false end
    local castOffsets
    if tx.castChanged then
        local castOK
        castOK, castOffsets = pcall(Copy, tx.profile.elementPositionOffsets)
        if not castOK or type(castOffsets) ~= "table" then return false end
    end
    local db = tx.source
    if castOffsets then db.elementPositionOffsets = castOffsets end
    db.auraPositionOffsets, db.auraPositionSchema, db.independentAuraPositions = positions, 2, true
    tx.done = true
    return true
end

-- Lite merges defaults into both old and new profiles. Only native deviations need migration.
function M.InitializeFresh(db)
    if InCombatLockdown() or IsContextBlocked() or type(db) ~= "table" or ns.NP_GetProfile() ~= db
        or db.auraPositionSchema ~= nil or db.independentAuraPositions == true
        or db.auraPositionOffsets ~= nil
        or M.HasNativePositions(db) then return false end
    local tx = M.Stage(db)
    return tx ~= nil and M.Commit(tx)
end

do
    local function FiniteNum(v)
        return type(v) == "number" and v == v and math.abs(v) ~= math.huge
    end
    local function CheckPlainTree(v, seen)
        local tv = type(v)
        if tv ~= "table" then
            if tv == "function" or tv == "userdata" or tv == "thread" then return false end
            if tv == "number" and not FiniteNum(v) then return false end
            return true
        end
        seen = seen or {}
        if seen[v] then return false end
        seen[v] = true
        for k, val in pairs(v) do
            if not CheckPlainTree(k, seen) or not CheckPlainTree(val, seen) then
                seen[v] = nil
                return false
            end
        end
        seen[v] = nil
        return true
    end
    local AURA_KINDS = { "debuffs", "buffs", "cc", "kick", "arrows" }
    local CORE_INDEP_KINDS = {
        debuffs = true, buffs = true, cc = true, raidMarker = true,
        rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
    }
    local AURA_GROWTH_KINDS = { debuffs = true, buffs = true, cc = true }
    local VALID_LAST_SLOTS = { top = true, bottom = true, left = true, right = true, topleft = true, topright = true }
    local VALID_GROWTHS = { left = true, right = true, up = true }
    local ANCHOR_POINTS = {
        TOPLEFT = true, TOP = true, TOPRIGHT = true,
        LEFT = true, CENTER = true, RIGHT = true,
        BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
    }
    local ANCHOR_CHILDREN = {
        nameText = true, levelBox = true,
        castBar = true, castIcon = true, castText = true, castTime = true, castTarget = true,
        raidMarker = true, rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
        debuffs = true, buffs = true, cc = true, classPower = true, arrows = true,
    }
    local ANCHOR_PARENTS = {
        nameText = true, levelBox = true,
        castBar = true, castIcon = true, castText = true, castTime = true, castTarget = true,
        raidMarker = true, rareIndicator = true, questIndicator = true, questText = true, factionIndicator = true,
    }
    local function ValidateAnchorsTable(anchors)
        if type(anchors) ~= "table" or not CheckPlainTree(anchors) then return false, "invalid_anchors" end
        for child, entry in pairs(anchors) do
            if not ANCHOR_CHILDREN[child] or type(entry) ~= "table" then return false, "invalid_anchor_entry" end
            for k in pairs(entry) do
                if k ~= "parent" and k ~= "point" and k ~= "relPoint" and k ~= "x" and k ~= "y" then
                    return false, "invalid_anchor_entry"
                end
            end
            local parent = entry.parent
            if not ANCHOR_PARENTS[parent] or parent == child then return false, "invalid_anchor_parent" end
            if not ANCHOR_POINTS[entry.point] or not ANCHOR_POINTS[entry.relPoint] then return false, "invalid_anchor_point" end
            local x, y = entry.x, entry.y
            if (_G.issecretvalue and (_G.issecretvalue(x) or _G.issecretvalue(y)))
                or not FiniteNum(x) or not FiniteNum(y)
                or x < -500 or x > 500 or y < -500 or y > 500
                or x ~= math.floor(x) or y ~= math.floor(y) then
                return false, "invalid_anchor_offset"
            end
        end
        -- Bounded 3-color DFS cycle detection (0=unvisited, 1=visiting, 2=visited)
        local state = {}
        local function HasCycle(node, depth)
            if depth > 32 then return true end
            local st = state[node]
            if st == 1 then return true end
            if st == 2 then return false end
            state[node] = 1
            local entry = anchors[node]
            if entry and entry.parent and anchors[entry.parent] then
                if HasCycle(entry.parent, depth + 1) then return true end
            end
            state[node] = 2
            return false
        end
        for child in pairs(anchors) do
            if HasCycle(child, 0) then return false, "invalid_anchor_cycle" end
        end
        return true
    end

    function M.ValidateProfile(tbl)
        if type(tbl) ~= "table" then return false, "invalid_table" end
        local ind = rawget(tbl, "independentAuraPositions")
        local schema = rawget(tbl, "auraPositionSchema")
        local auraOff = rawget(tbl, "auraPositionOffsets")
        local elOff = rawget(tbl, "elementPositionOffsets")
        local lastSlots = rawget(tbl, "independentLastSlots")
        local strataOv = rawget(tbl, "elementStrataOverrides")
        local growthOv = rawget(tbl, "elementGrowthOverrides")
        local anchors = rawget(tbl, "elementAnchors")
        if ind == nil and schema == nil and auraOff == nil and elOff == nil
            and lastSlots == nil and strataOv == nil and growthOv == nil and anchors == nil then
            return true, "slot_based"
        end
        if ind ~= nil and type(ind) ~= "boolean" then return false, "invalid_independent_flag" end
        if schema ~= nil and schema ~= 2 then return false, "invalid_schema" end
        if ind == true and schema ~= 2 then return false, "missing_schema_for_independent" end
        if ind == false and schema == nil and auraOff == nil and elOff == nil
            and lastSlots == nil and strataOv == nil and growthOv == nil and anchors == nil then
            return true, "slot_based"
        end
        if auraOff ~= nil then
            if type(auraOff) ~= "table" or not CheckPlainTree(auraOff) then return false, "invalid_aura_offsets" end
            for i = 1, #AURA_KINDS do
                local pt = auraOff[AURA_KINDS[i]]
                if pt ~= nil then
                    if type(pt) ~= "table" or not FiniteNum(pt.x) or not FiniteNum(pt.y)
                        or pt.x < -500 or pt.x > 500 or pt.y < -500 or pt.y > 500 then
                        return false, "invalid_aura_offset_entry"
                    end
                end
            end
        end
        if elOff ~= nil then
            if type(elOff) ~= "table" or not CheckPlainTree(elOff) then return false, "invalid_element_offsets" end
            for _, pt in pairs(elOff) do
                if type(pt) ~= "table" or not FiniteNum(pt.x) or not FiniteNum(pt.y)
                    or pt.x < -500 or pt.x > 500 or pt.y < -500 or pt.y > 500
                    or pt.x ~= math.floor(pt.x) or pt.y ~= math.floor(pt.y) then
                    return false, "invalid_element_offset_entry"
                end
            end
        end
        if lastSlots ~= nil then
            if type(lastSlots) ~= "table" or not CheckPlainTree(lastSlots) then return false, "invalid_last_slots" end
            for k, v in pairs(lastSlots) do
                if not CORE_INDEP_KINDS[k] or not VALID_LAST_SLOTS[v] then
                    return false, "invalid_last_slot_entry"
                end
            end
        end
        if strataOv ~= nil then
            if type(strataOv) ~= "table" or not CheckPlainTree(strataOv) then return false, "invalid_strata_overrides" end
            for k, v in pairs(strataOv) do
                if not CORE_INDEP_KINDS[k] or type(v) ~= "boolean" then
                    return false, "invalid_strata_override_entry"
                end
            end
        end
        if growthOv ~= nil then
            if type(growthOv) ~= "table" or not CheckPlainTree(growthOv) then return false, "invalid_growth_overrides" end
            for k, v in pairs(growthOv) do
                if not AURA_GROWTH_KINDS[k] or not VALID_GROWTHS[v] then
                    return false, "invalid_growth_override_entry"
                end
            end
        end
        if anchors ~= nil then
            local okAnch, anchReason = ValidateAnchorsTable(anchors)
            if not okAnch then return false, anchReason end
        end
        return true, (ind == true and schema == 2) and "independent" or "dormant"
    end
end
