if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_SavedLoadouts.lua  --  Loadout Manager saved loadouts
--  A loadout has a name, talents, runes and a gear set. One without talents
--  is gear-only and has no spec. A place picks one by id. Retail only, and
--  on WoW Forever every function here returns nothing.
--
--  The data lives with the character (EllesmereUI.CharData). savedLoadouts
--  holds nextID, migrated and the list by id. places maps an activity to a
--  loadout id, and "<act>@<specID>" is that spec's own pick.
--
--  The old loadouts, talentGear and talentRunes fields stay untouched so a
--  rollback still finds them.
--
--  This file loads before the engine, so it only reaches ns.Loadouts at
--  call time.
-------------------------------------------------------------------------------
local _, ns = ...
local SL = {}
ns.SavedLoadouts = SL
local R = ns.LoadoutRules

local IS_FOREVER = EllesmereUI.IS_FOREVER and true or false
local FIELDS = { "name", "specID", "configID", "talentName", "gear", "runes" }
local FALLBACK_ICON = 134400

local function Store(create) return EllesmereUI.CharData("savedLoadouts", create) end
local function Places(create) return EllesmereUI.CharData("places", create) end

-- Nil until the first write.
local function List()
    local store = Store(false)
    return store and type(store.list) == "table" and store.list or nil
end

local function WritableList()
    local store = Store(true)
    if not store then return nil end
    if type(store.list) ~= "table" then store.list = {} end
    if type(store.nextID) ~= "number" then
        local top = 0
        for id in pairs(store.list) do
            if type(id) == "number" and id > top then top = id end
        end
        store.nextID = top + 1
    end
    return store.list, store
end

-- Ends an automatic swap in flight and updates the events, as an edit in the
-- engine does.
local function Edited()
    local api = ns.Loadouts
    if api and api._Edited then api._Edited() end
end

local function CopyRunes(runes)
    if type(runes) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(runes) do out[k] = v end
    return out
end

-- False clears a field, since a table can't carry nil.
local function Apply(lo, fields)
    for _, key in ipairs(FIELDS) do
        local v = fields[key]
        if v == false then
            lo[key] = nil
        elseif v ~= nil then
            lo[key] = key == "runes" and CopyRunes(v) or v
        end
    end
end

local function MaxSetName()
    local api = ns.Loadouts
    return api and api.MAX_SET_NAME or 16
end

-- -----------------------------------------------------------------------------
-- Equipment Manager sets
-- -----------------------------------------------------------------------------

-- Nil when the game can't list them. This and SetIDByName also work on
-- WoW Forever.
function SL.SetIDs()
    local ok, ids = pcall(C_EquipmentSet.GetEquipmentSetIDs)
    if ok and type(ids) == "table" then return ids end
end

-- The Equipment Manager ignores case.
function SL.SetIDByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local wanted = name:lower()
    for _, setID in ipairs(SL.SetIDs() or {}) do
        local setName = C_EquipmentSet.GetEquipmentSetInfo(setID)
        if setName and setName:lower() == wanted then return setID, setName end
    end
    return nil
end

-- The name of the saved set you have on, or nil. A set can leave slots out, so
-- several can be on at once. The one with the most items wins.
function SL.WornSet()
    local worn, most = nil, 0
    for _, setID in ipairs(SL.SetIDs() or {}) do
        local setName, _, _, isEquipped, numItems = C_EquipmentSet.GetEquipmentSetInfo(setID)
        if setName and isEquipped and numItems > most then worn, most = setName, numItems end
    end
    return worn
end

-- Names in use, matched in any case.
local function TakenNames()
    local lower = {}
    for _, setID in ipairs(SL.SetIDs() or {}) do
        local setName = C_EquipmentSet.GetEquipmentSetInfo(setID)
        if setName then lower[setName:lower()] = true end
    end
    return setmetatable({}, { __index = function(_, k)
        return type(k) == "string" and lower[k:lower()] or nil
    end })
end

local function MarkIgnored(slots)
    C_EquipmentSet.ClearIgnoredSlotsForSave()
    for slot, ignored in pairs(slots) do
        if ignored then C_EquipmentSet.IgnoreSlotForSave(slot) end
    end
end

-- The game leaves the slots marked as ignored out of the set it saves. An
-- open character screen has marks of its own, so we put those back.
local function SaveIgnoring(slots, save, ...)
    local before = {}
    for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        before[slot] = C_EquipmentSet.IsSlotIgnoredForSave(slot)
    end
    MarkIgnored(slots)
    save(...)
    MarkIgnored(before)
end

-- setID nil makes a new set called newName, without shirt and tabard as the
-- character screen does. Returns true, or nil with
-- "combat" or "full".
function SL.WriteWorn(setID, newName, icon)
    if IS_FOREVER then return end
    if InCombatLockdown() then return nil, "combat" end
    if setID then
        SaveIgnoring(C_EquipmentSet.GetIgnoredSlots(setID) or {}, C_EquipmentSet.SaveEquipmentSet, setID)
        return true
    end
    local maxSets = MAX_EQUIPMENT_SETS_PER_PLAYER
    if maxSets and #(SL.SetIDs() or {}) >= maxSets then return nil, "full" end
    SaveIgnoring({ [INVSLOT_BODY] = true, [INVSLOT_TABARD] = true },
        C_EquipmentSet.CreateEquipmentSet, newName, icon or FALLBACK_ICON)
    return true
end

-- Returns the new set's name, or nil with "combat" or "full".
function SL.SaveWorn(name, specID)
    if IS_FOREVER then return end
    if InCombatLockdown() then return nil, "combat" end
    local base = strtrim(tostring(name or ""))
    if base == "" then base = EllesmereUI.L("Loadout") end
    local setName = R.NewSetName(base, TakenNames(), MaxSetName())
    local icon
    if specID and GetSpecializationInfoByID then icon = select(4, GetSpecializationInfoByID(specID)) end
    local ok, why = SL.WriteWorn(nil, setName, icon)
    if not ok then return nil, why end
    return setName
end

-- Returns true, or nil with "combat" or "missing".
function SL.SaveWornInto(setName)
    if IS_FOREVER then return end
    if InCombatLockdown() then return nil, "combat" end
    local setID = SL.SetIDByName(setName)
    if not setID then return nil, "missing" end
    return SL.WriteWorn(setID)
end

-- -----------------------------------------------------------------------------
-- Loadouts
-- -----------------------------------------------------------------------------

-- Sorted by the engine's spec order, then name, then id. Gear-only loadouts
-- come last.
function SL.List()
    if IS_FOREVER then return end
    local out = {}
    local list = List()
    if not list then return out end
    local rank = {}
    local api = ns.Loadouts
    local specs = api and api.GetSpecList and api.GetSpecList() or {}
    for i = 1, #specs do rank[specs[i].id] = i end
    local function specRank(lo)
        if lo.specID == nil then return math.huge end
        return rank[lo.specID] or (#specs + 1)
    end
    for _, lo in pairs(list) do
        if type(lo) == "table" then out[#out + 1] = lo end
    end
    table.sort(out, function(a, b)
        local ra, rb = specRank(a), specRank(b)
        if ra ~= rb then return ra < rb end
        if ra == #specs + 1 and a.specID ~= b.specID then return (tonumber(a.specID) or 0) < (tonumber(b.specID) or 0) end
        local na, nb = tostring(a.name or ""):lower(), tostring(b.name or ""):lower()
        if na ~= nb then return na < nb end
        return (tonumber(a.id) or 0) < (tonumber(b.id) or 0)
    end)
    return out
end

function SL.Get(id)
    if IS_FOREVER then return end
    local list = List()
    return list and id ~= nil and list[id] or nil
end

-- Without a name it takes the talents' name, else the gear set's. Returns
-- its id.
function SL.Add(fields)
    if IS_FOREVER then return end
    fields = fields or {}
    local list, store = WritableList()
    if not list then return nil end
    local id = store.nextID
    store.nextID = id + 1
    local lo = { id = id }
    Apply(lo, fields)
    if not lo.name or lo.name == "" then
        lo.name = lo.talentName or lo.gear or EllesmereUI.L("Loadout")
    end
    list[id] = lo
    Edited()
    return id
end

function SL.Edit(id, fields)
    if IS_FOREVER then return end
    local lo = SL.Get(id)
    if not lo or type(fields) ~= "table" then return end
    Apply(lo, fields)
    Edited()
end

-- For runes the player changed. They match what is on, so unlike an edit this
-- leaves a swap and its prompt alone.
function SL.SaveRunes(id, runes)
    local lo = SL.Get(id)
    if not lo then return end
    Apply(lo, { runes = runes })
    local api = ns.Loadouts
    if api and api._Redraw then api._Redraw() end
end

-- find returns the new ID of a loadout's talents, or nil to keep the one it
-- has. Returns true when any changed.
function SL.Relink(find)
    local changed = false
    for _, lo in pairs(not IS_FOREVER and List() or {}) do
        local id = type(lo) == "table" and lo.configID and find(lo)
        if id then
            lo.configID = id
            changed = true
        end
    end
    return changed
end

-- Every place that picked it picks nothing afterwards.
function SL.Delete(id)
    if IS_FOREVER then return end
    local list = List()
    if not list or id == nil or not list[id] then return end
    list[id] = nil
    local places = Places(false)
    if places then
        for act, placeID in pairs(places) do
            if placeID == id then places[act] = nil end
        end
    end
    Edited()
end

function SL.Rename(id, name)
    if IS_FOREVER then return end
    local lo = SL.Get(id)
    name = name and strtrim(tostring(name)) or ""
    if not lo or name == "" then return end
    lo.name = name
    Edited()
end

-- -----------------------------------------------------------------------------
-- Places
-- -----------------------------------------------------------------------------

function SL.Place(act)
    if IS_FOREVER then return end
    local places = Places(false)
    local id = places and act ~= nil and places[act] or nil
    if id ~= nil and SL.Get(id) then return id end
    return nil
end

-- Your spec's own pick wins over the place's.
function SL.PlaceFor(act)
    if IS_FOREVER or act == nil then return end
    local specID = ns.Loadouts.GetCurrentSpecID()
    return specID and SL.Place(R.SpecKey(act, specID)) or SL.Place(act)
end

-- The picks PlaceFor leaves out, sorted by spec ID.
function SL.OtherPicks(act)
    local out = {}
    local places = not IS_FOREVER and Places(false)
    if not places then return out end
    local current = ns.Loadouts.GetCurrentSpecID()
    for key in pairs(places) do
        local place, specID = R.SpecPlace(key)
        local lo = place == act and specID ~= current and SL.Get(SL.Place(key))
        if lo then out[#out + 1] = { specID = specID, lo = lo } end
    end
    local shared = current and SL.Place(R.SpecKey(act, current)) and SL.Get(SL.Place(act))
    if shared then out[#out + 1] = { specID = shared.specID, lo = shared } end
    table.sort(out, function(a, b) return (a.specID or 0) < (b.specID or 0) end)
    return out
end

-- The pick holds for every spec, so the specs' own picks here go. Nil picks
-- nothing.
function SL.SetPlace(act, id)
    if IS_FOREVER or act == nil then return end
    if id ~= nil and not SL.Get(id) then id = nil end
    local places = Places(id ~= nil)
    if not places then return end
    local changed = places[act] ~= id
    places[act] = id
    for key in pairs(places) do
        if R.SpecPlace(key) == act then
            places[key] = nil
            changed = true
        end
    end
    if not changed then return end
    Edited()
end

-- Default rows count too.
function SL.AnyPlace()
    if IS_FOREVER then return false end
    local places = Places(false)
    if not places then return false end
    for act in pairs(places) do
        if SL.Place(act) then return true end
    end
    return false
end

-- acts is a list or a set of activities.
function SL.PlaceCount(acts)
    if IS_FOREVER then return end
    local n = 0
    if type(acts) ~= "table" then return n end
    for k, v in pairs(acts) do
        local act = (type(k) == "number" and type(v) ~= "boolean") and v or k
        if SL.PlaceFor(act) or #SL.OtherPicks(act) > 0 then n = n + 1 end
    end
    return n
end

-- Event handlers ask this, so it walks the stored list without building
-- anything.
function SL.AnyWithTalents(field)
    local list = not IS_FOREVER and List()
    if not list then return false end
    for _, lo in pairs(list) do
        local v = type(lo) == "table" and lo.configID and lo[field]
        if v and (type(v) ~= "table" or next(v) ~= nil) then return true end
    end
    return false
end

function SL.SetUsers(gear, exceptID)
    local names = {}
    if type(gear) ~= "string" then return names end
    local wanted = gear:lower()
    for _, lo in ipairs(SL.List() or {}) do
        if lo.id ~= exceptID and type(lo.gear) == "string" and lo.gear:lower() == wanted then
            names[#names + 1] = tostring(lo.name)
        end
    end
    return names
end

function SL.OnConfig(configID)
    if IS_FOREVER then return end
    return R.LoadoutsOnConfig(List() or {}, configID)
end

-- -----------------------------------------------------------------------------
-- Migration (once per character, while the Loadout Manager is on)
-- -----------------------------------------------------------------------------

-- Never touches the old fields. currentSpec's pick wins a place that several
-- specs held. talentGear and talentRunes only hold talent loadouts that
-- still exist.
function SL.Migrate(currentSpec, specOrder, nameOf, specOf, talentGear, talentRunes)
    if IS_FOREVER then return end
    local store = Store(false)
    if store and store.migrated then return end
    local result = R.MigrateToSaved({
        buckets = EllesmereUI.CharData("loadouts", false),
        talentGear = talentGear,
        talentRunes = talentRunes,
        current = currentSpec,
        specOrder = specOrder,
        nameOf = nameOf,
        specOf = specOf,
    })
    local list
    list, store = WritableList()
    if not list then return end
    -- Loadouts saved before this ran keep their ids and picks, and the
    -- new ones follow them.
    local base = store.nextID - 1
    local made = 0
    local places = next(result.places) ~= nil and Places(true) or nil
    for oldID, lo in pairs(result.list) do
        local id = base + oldID
        lo.id = id
        list[id] = lo
        made = made + 1
    end
    for act, oldID in pairs(result.places) do
        if places and places[act] == nil then places[act] = base + oldID end
    end
    store.nextID = base + result.nextID
    store.migrated = true
    if made > 0 then
        local api = ns.Loadouts
        local msg = EllesmereUI.Lf("Your loadouts are saved loadouts now: %d made from your place picks, talent gear and runes.", made)
        if api and api.Say then api.Say(msg, "warning") end
    end
end
