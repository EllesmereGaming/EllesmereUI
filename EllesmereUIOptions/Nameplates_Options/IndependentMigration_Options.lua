if EUI_CLIENT_BLOCKED then return end

local ns = EllesmereUI._ModuleNS["EllesmereUINameplates"]
if not ns then return end
local M = {}
ns.NPO_PositionMigration = M
local fields = { "independentAuraPositions", "auraPositionSchema", "auraPositionOffsets" }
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

local allNativeFields = {}
for key in pairs(originalNativeFields) do allNativeFields[key] = true end
for key in pairs(addedNativeFields) do allNativeFields[key] = true end

local VALID_SLOTS = {
    top = true, bottom = true, left = true, right = true,
    topleft = true, topright = true, none = true,
}
local VALID_GROWTHS = { left = true, right = true, up = true }
local VALID_TEXT_ELEMENTS = {
    none = true, enemyName = true, levelName = true, nameLevel = true,
    level = true, targetOfTarget = true, healthPercent = true,
    healthPercentNoSign = true, healthNumber = true, healthPctNum = true,
    healthNumPct = true, healthPctNumDash = true, healthNumPctDash = true,
    healthNumMax = true, custom = true,
}
local VALID_ORDER_TOKENS = {
    debuffs = true, buffs = true, ccs = true, raidmarker = true,
    rare = true, quest = true, questtext = true, faction = true,
}

local nativeSchema = {
    debuffSlot = "slot", buffSlot = "slot", ccSlot = "slot", raidMarkerPos = "slot",
    classificationSlot = "slot", factionSlot = "slot", questTextSlot = "slot",
    classificationHideRare = "boolean", classificationHideQuest = "boolean",
    classificationIncludeFaction = "boolean", replaceQuestIconWithObjective = "boolean",
    debuffYOffset = "number", sideAuraXOffset = "number", auraSpacing = "number",
    debuffSpacing = "number", buffSpacing = "number", ccSpacing = "number",
    debuffCoreSize = "posnumber", buffCoreSize = "posnumber", ccCoreSize = "posnumber",
    nameYOffset = "number",
    raidMarkerCoreSize = "posnumber", rareCoreSize = "posnumber",
    questCoreSize = "posnumber", factionCoreSize = "posnumber",
    questObjectiveTextSize = "posnumber",
    showQuestObjectiveTypeIcon = "boolean",
    questObjectiveTypeIconScale = "posnumber",
    textSlotTop = "textElement", textSlotTopSize = "posnumber",
    textSlotTopXOffset = "number", textSlotTopYOffset = "number",
    textSlotTopLeft = "textElement", textSlotTopLeftSize = "posnumber", textSlotTopLeftYOffset = "number",
    textSlotTopRight = "textElement", textSlotTopRightSize = "posnumber", textSlotTopRightYOffset = "number",
}
for _, slot in ipairs({ "top", "bottom", "left", "right", "topleft", "topright" }) do
    nativeSchema[slot .. "SlotXOffset"] = "number"
    nativeSchema[slot .. "SlotYOffset"] = "number"
    nativeSchema[slot .. "SlotGrowth"] = "growth"
    nativeSchema[slot .. "SlotElementSpacing"] = "number"
    nativeSchema[slot .. "SlotSize"] = "posnumber"
    nativeSchema[slot .. "SlotOrder"] = "order"
end

local function FiniteNumber(v)
    return type(v) == "number" and v == v and math.abs(v) ~= math.huge
end

local function ValidOrderString(v)
    if type(v) ~= "string" then return false end
    if v == "" then return true end
    local seen = {}
    local start = 1
    while true do
        local comma = string.find(v, ",", start, true)
        local token = comma and string.sub(v, start, comma - 1) or string.sub(v, start)
        if token == "" or not VALID_ORDER_TOKENS[token] or seen[token] then return false end
        seen[token] = true
        if not comma then break end
        start = comma + 1
    end
    return true
end

local function ValidNativeValue(key, value)
    local spec = nativeSchema[key]
    if not spec then return false end
    if spec == "number" then return FiniteNumber(value) end
    if spec == "posnumber" then return FiniteNumber(value) and value > 0 end
    if spec == "boolean" then return type(value) == "boolean" end
    if spec == "slot" then return type(value) == "string" and VALID_SLOTS[value] == true end
    if spec == "growth" then return type(value) == "string" and VALID_GROWTHS[value] == true end
    if spec == "textElement" then return type(value) == "string" and VALID_TEXT_ELEMENTS[value] == true end
    if spec == "order" then return ValidOrderString(value) end
    return false
end

local fieldSet = {}
for _, k in ipairs(fields) do fieldSet[k] = true end
local snapshotAllowedKeys = {
    version = true, values = true, present = true,
    native = true, nativeVersion = true, nativePresent = true,
}
local archiveAllowedKeys = { version = true, records = true, revision = true }
local recordAllowedKeys = { id = true, action = true, before = true }

local function OnlyKeys(t, allowed)
    for k in pairs(t) do
        if not allowed[k] then return false end
    end
    return true
end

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

local function Capture(db)
    local t = { version = 1, values = {}, present = {}, nativeVersion = 3, native = {}, nativePresent = {} }
    for _, k in ipairs(fields) do
        local v = rawget(db, k)
        t.present[k] = v ~= nil
        t.values[k] = Copy(v)
    end
    for key in pairs(allNativeFields) do
        local v = rawget(db, key)
        t.nativePresent[key] = v ~= nil
        t.native[key] = v
    end
    return t
end

local function SnapshotOK(t)
    if type(t) ~= "table" or t.version ~= 1 or type(t.values) ~= "table" or type(t.present) ~= "table" then return false end
    if not OnlyKeys(t, snapshotAllowedKeys) or not OnlyKeys(t.values, fieldSet) or not OnlyKeys(t.present, fieldSet) then return false end
    for _, k in ipairs(fields) do
        if type(t.present[k]) ~= "boolean" or t.present[k] ~= (t.values[k] ~= nil) then return false end
    end
    local nv = t.nativeVersion
    if nv == nil then
        -- Explicit fix1 / RC1 legacy snapshot path (no nativePresent metadata).
        if t.nativePresent ~= nil then return false end
        if t.native ~= nil then
            if type(t.native) ~= "table" then return false end
            for key, value in pairs(t.native) do
                if not originalNativeFields[key] or not ValidNativeValue(key, value) then return false end
            end
        end
    elseif nv == 2 then
        -- Explicit fix2 snapshot path (no nativePresent metadata).
        if t.nativePresent ~= nil or type(t.native) ~= "table" then return false end
        for key, value in pairs(t.native) do
            if not allNativeFields[key] or not ValidNativeValue(key, value) then return false end
        end
    elseif nv == 3 then
        -- Current fix3 snapshot path: requires complete presence metadata for every native field.
        if type(t.native) ~= "table" or type(t.nativePresent) ~= "table" then return false end
        if not OnlyKeys(t.native, allNativeFields) or not OnlyKeys(t.nativePresent, allNativeFields) then return false end
        for key in pairs(allNativeFields) do
            local pres = t.nativePresent[key]
            local val = t.native[key]
            if type(pres) ~= "boolean" or pres ~= (val ~= nil) then return false end
            if val ~= nil and not ValidNativeValue(key, val) then return false end
        end
    else
        return false
    end
    if t.values.independentAuraPositions ~= nil and type(t.values.independentAuraPositions) ~= "boolean" then return false end
    if t.values.auraPositionSchema ~= nil and t.values.auraPositionSchema ~= 2 then return false end
    local offsets = t.values.auraPositionOffsets
    if offsets ~= nil then
        if type(offsets) ~= "table" then return false end
        if not pcall(Copy, offsets) then return false end
        for _, k in ipairs(kinds) do
            local p = offsets[k]
            if p ~= nil and (type(p) ~= "table" or not FiniteNumber(p.x) or not FiniteNumber(p.y)) then return false end
        end
    end
    return true
end
M.SnapshotOK = SnapshotOK

local function ArchiveOK(a)
    if a == nil then return true end
    if type(a) ~= "table" or not OnlyKeys(a, archiveAllowedKeys) or a.version ~= 1
        or type(a.records) ~= "table" or not FiniteNumber(a.revision)
        or a.revision < 0 or a.revision ~= math.floor(a.revision) then return false end
    local count = 0
    for k in pairs(a.records) do
        if type(k) ~= "number" or k < 1 or k > a.revision or k ~= math.floor(k) then return false end
        count = count + 1
    end
    if count ~= a.revision then return false end
    for i = 1, a.revision do
        local r = a.records[i]
        if type(r) ~= "table" or not OnlyKeys(r, recordAllowedKeys) or r.id ~= i
            or not SnapshotOK(r.before) or r.action ~= (i % 2 == 1 and "activate" or "restore") then return false end
    end
    return true
end
M.ArchiveOK = ArchiveOK

local function IsContextBlocked()
    if EllesmereUI then
        if EllesmereUI.SpecOverrides_EditSessionActive and EllesmereUI.SpecOverrides_EditSessionActive() then
            return true, "edit_as"
        end
        if EllesmereUI.SpecOverrides_DefaultViewActive and EllesmereUI.SpecOverrides_DefaultViewActive() then
            return true, "default_view"
        end
    end
    return false
end
M.IsContextBlocked = IsContextBlocked

local function ContextToken()
    local gen = (EllesmereUI and EllesmereUI.NP_GetContextGen) and EllesmereUI.NP_GetContextGen() or 1
    local pname = EllesmereUIDB and EllesmereUIDB.activeProfile or nil
    local flavor = (EllesmereUI and EllesmereUI.IS_FOREVER == true) and "forever" or "retail"
    return gen, pname, flavor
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
    if not elements or not elements.InitialCastTextOffsets then return true end
    local calculated = elements.InitialCastTextOffsets(db)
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
        or not ArchiveOK(db.independentPositionArchive)
        or db.auraPositionSchema ~= nil
        or (db.auraPositionOffsets ~= nil and type(db.auraPositionOffsets) ~= "table") then return nil end
    local archive = db.independentPositionArchive
    if (archive and archive.revision % 2 ~= 0) or (not positions and M.HasNativePositions(db)) then return nil end
    local ok, stamp = pcall(Copy, db)
    if not ok or not SnapshotOK(Capture(db)) then return nil end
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
    local ctxGen, ctxProfile, ctxFlavor = ContextToken()
    return {
        source = db, stamp = stamp, profile = profile, castChanged = castChanged,
        contextGen = ctxGen, profileName = ctxProfile, clientFlavor = ctxFlavor,
    }
end

local function Current(tx)
    if InCombatLockdown() or IsContextBlocked() or type(tx) ~= "table" or type(tx.source) ~= "table"
        or type(tx.stamp) ~= "table" or tx.done or ns.NP_GetProfile() ~= tx.source then return false end
    local ctxGen, ctxProfile, ctxFlavor = ContextToken()
    if tx.contextGen ~= ctxGen or tx.profileName ~= ctxProfile or tx.clientFlavor ~= ctxFlavor then
        return false
    end
    local ok, current = pcall(Copy, tx.source)
    return ok and Equal(current, tx.stamp)
end
M.Current = Current

local function Record(db, action)
    local a = Copy(db.independentPositionArchive or { version = 1, records = {}, revision = 0 })
    a.revision = a.revision + 1
    a.records[a.revision] = { id = a.revision, action = action, before = Capture(db) }
    return a
end

function M.Commit(tx)
    if not Current(tx) or type(tx.profile) ~= "table" or tx.profile.auraPositionSchema ~= 2
        or tx.profile.independentAuraPositions ~= true or not ArchiveOK(tx.source.independentPositionArchive)
        or not M.ValidatePositions(tx.profile.auraPositionOffsets) then return false end
    local ok, positions = pcall(Copy, tx.profile.auraPositionOffsets)
    if not ok then return false end
    local castOffsets
    if tx.castChanged then
        local castOK
        castOK, castOffsets = pcall(Copy, tx.profile.elementPositionOffsets)
        if not castOK or type(castOffsets) ~= "table" then return false end
    end
    local db = tx.source
    local archive = Record(db, "activate")
    db.independentPositionArchive = archive
    if castOffsets then db.elementPositionOffsets = castOffsets end
    db.auraPositionOffsets, db.auraPositionSchema, db.independentAuraPositions = positions, 2, true
    tx.done = true
    return true
end

function M.PrepareRestore(db)
    if InCombatLockdown() or IsContextBlocked() or type(db) ~= "table" or db.auraPositionSchema ~= 2
        or not ArchiveOK(db.independentPositionArchive) then return nil end
    local a = db.independentPositionArchive
    if not a or a.revision == 0 or a.records[a.revision].action ~= "activate" then return nil end
    local ok, stamp = pcall(Copy, db)
    if not ok or not SnapshotOK(Capture(db)) then return nil end
    local ctxGen, ctxProfile, ctxFlavor = ContextToken()
    return {
        source = db, stamp = stamp, before = Copy(a.records[a.revision].before),
        contextGen = ctxGen, profileName = ctxProfile, clientFlavor = ctxFlavor,
    }
end

function M.Restore(tx)
    if not Current(tx) or not ArchiveOK(tx.source.independentPositionArchive) or not SnapshotOK(tx.before) then return false end
    local db = tx.source
    local a = db.independentPositionArchive
    if not a or a.revision < 1 or a.records[a.revision].action ~= "activate" or not Equal(tx.before, a.records[a.revision].before) then return false end
    local okArchive, archive = pcall(Record, db, "restore")
    local okBefore, before = pcall(Copy, tx.before)
    if not okArchive or not okBefore or not ArchiveOK(archive) or not SnapshotOK(before) then return false end
    for _, k in ipairs(fields) do db[k] = before.values[k] end
    if before.nativeVersion == nil then
        if before.native then
            for key in pairs(originalNativeFields) do db[key] = before.native[key] end
        end
    elseif before.nativeVersion == 2 or before.nativeVersion == 3 then
        for key in pairs(allNativeFields) do db[key] = before.native[key] end
    end
    db.independentPositionArchive = archive
    tx.done = true
    return true
end

-- Lite merges defaults into both old and new profiles. Only native deviations need migration.
function M.InitializeFresh(db)
    if InCombatLockdown() or IsContextBlocked() or type(db) ~= "table" or ns.NP_GetProfile() ~= db
        or db.auraPositionSchema ~= nil or db.independentAuraPositions == true
        or db.auraPositionOffsets ~= nil or db.independentPositionArchive ~= nil
        or M.HasNativePositions(db) then return false end
    local tx = M.Stage(db)
    if not tx or not Current(tx) or not M.ValidatePositions(tx.profile.auraPositionOffsets) then return false end
    if tx.castChanged then db.elementPositionOffsets = tx.profile.elementPositionOffsets end
    db.auraPositionOffsets = tx.profile.auraPositionOffsets
    db.auraPositionSchema, db.independentAuraPositions = 2, true
    tx.done = true
    return true
end
