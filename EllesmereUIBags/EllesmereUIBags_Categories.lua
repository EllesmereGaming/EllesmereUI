if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Categories.lua
--  Category system based on Enum.ItemClass numeric IDs (locale-safe).
--  Categories are hardcoded definitions. Users can rename, reorder, group,
--  turn off and change the icon of them via sidebar context menus. Those with
--  a defaultRule take an edited rule in the rule editor.
-------------------------------------------------------------------------------

-- _rev: bumped on every change of the category list, so caches of its indexes can tell they are stale
local CategoryManager = { _rev = 0 }
-- Profile access helper (DB created in EUI_Bags_Options.lua, loaded first per TOC)
local EUI = EllesmereUI
local ns = select(2, ...)
-- Nothing is protected until EllesmereUIBags_Protect.lua (later in the TOC)
-- puts its own in place.
ns.IsItemProtected = ns.IsItemProtected or function() return false end
ns.IsItemIDProtected = ns.IsItemIDProtected or function() return false end
ns.ProtectSweep = ns.ProtectSweep or function(fn) return fn() end
local GetItemInfoInstant = C_Item.GetItemInfoInstant
local IsItemDataCached = C_Item.IsItemDataCachedByID
local function DataCached(id, link)
    if IsItemDataCached then return IsItemDataCached(id) end
    return C_Item.GetItemInfo(link) ~= nil
end
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

-- Enum.ItemClass numeric IDs (locale-independent)
local IC = Enum.ItemClass
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring  -- -1 on both clients; only wow forever has keys in it
local IC_CONSUMABLE    = IC.Consumable       -- 0
local IC_CONTAINER     = IC.Container        -- 1
local IC_WEAPON        = IC.Weapon           -- 2
local IC_GEM           = IC.Gem              -- 3
local IC_ARMOR         = IC.Armor            -- 4
local IC_REAGENT       = IC.Reagent          -- 5
local IC_TRADESKILL    = IC.Tradegoods       -- 7
local IC_ITEM_ENHANCE  = IC.ItemEnhancement  -- 8
local IC_RECIPE        = IC.Recipe           -- 9
local IC_QUEST         = IC.Questitem        -- 12
local IC_MISC          = IC.Miscellaneous    -- 15
local IC_PROFESSION    = 19                  -- Enum.ItemClass.Profession (Midnight)
local IC_HOUSING       = 20                  -- Enum.ItemClass.Housing (Midnight)

-- Hardcoded category definitions. Order here is the default order.
-- types = list of Enum.ItemClass numeric IDs to match
-- Empty types = catch-all (Uncategorized)
-- defaultRule = the same test in the rule language, which the rule editor shows and edits
local DEFAULT_CATEGORIES = {
    { name = "Pinned Items",       types = {}, isPinned = true, noGroup = true, noMove = true, icon = "friendslist-recentallies-Pin-yellow", isAtlas = true },
    { name = "Recent Items",       types = {}, isRecent = true, noGroup = true, noMove = true, icon = "auctionhouse-icon-clock", isAtlas = true },
    { name = "Reagent Bag",        types = {}, isReagentBag = true, noGroup = true, icon = 3622222 },
    { name = "Item Set Gear",      types = { IC_ARMOR, IC_WEAPON }, isSetGear = true, icon = 4871338 },
    { name = "Quest Items",        types = { IC_QUEST }, isQuest = true,     icon = "Crosshair_Quest_64", isAtlas = true },
    { name = "Weapons / Trinkets", types = { IC_WEAPON }, equipSlots = { "INVTYPE_TRINKET" }, icon = 3751725,
      defaultRule = "type:weapon or slot:trinket" },
    { name = "Armor",              types = { IC_ARMOR }, excludeEquipSlots = { "INVTYPE_TRINKET" }, icon = 4382688,
      defaultRule = "type:armor and not slot:trinket" },
    { name = "Consumables",        types = { IC_CONSUMABLE },                icon = 7548911, defaultRule = "type:consumable" },
    { name = "Trade Goods",        types = { IC_TRADESKILL, IC_REAGENT },    icon = 132996, defaultRule = "type:tradegoods,reagent" },
    { name = "Gear Enhancements",  types = { IC_GEM, IC_ITEM_ENHANCE },     icon = 7549094, defaultRule = "type:gem,enhancement" },
    { name = "Professions",        types = { IC_PROFESSION, IC_RECIPE },     icon = 7548925, defaultRule = "type:profession,recipe" },
    { name = "Housing",            types = { IC_HOUSING },                   icon = 7726459, defaultRule = "type:housing" },
    { name = "Miscellaneous",      types = { IC_MISC, IC_CONTAINER }, isCatchAll = true, icon = 5524917 },
}

if EUI_CLIENT_FOREVER then
    local campItemIDs = {
        [279956] = true, -- Mana Well
        [279970] = true, -- Fermenter
        [279990] = true, -- Alchemy Laboratory
        [279944] = true, -- Sharpening Wheel
        [279988] = true, -- Anvil
        [279955] = true, -- Master Forge
        [279976] = true, -- Enchanted Lute
        [279985] = true, -- Arcane Salvager
        [279987] = true, -- Arcane Forge
        [279950] = true, -- Reagent Bot
        [279949] = true, -- Repair Bot
        [279989] = true, -- Anarchist's Workbench
        [279962] = true, -- Incense Candle
        [279964] = true, -- Greenhouse
        [279947] = true, -- Seed Hybridizer
        [279978] = true, -- Camp Tent
        [279941] = true, -- Tanning Rack
        [279945] = true, -- Sewing Machine
        [279960] = true, -- Lodestone
        [279948] = true, -- Rock Garden
        [279952] = true, -- Molten Foundry
        [279979] = true, -- Camp Chair
        [279969] = true, -- Field Guide
        [279938] = true, -- Trapper's Workbench
        [279973] = true, -- Faction Banner
        [279943] = true, -- Spinning Wheel
        [279959] = true, -- Loom
        [279981] = true, -- Basic Campfire Kit
        [279961] = true, -- Journeyman Campfire Kit
        [279957] = true, -- Cookie's Feast
        [279974] = true, -- Expert Campfire Kit
        [279982] = true, -- Iron Oven
        [279968] = true, -- First Aid Kit
        [279940] = true, -- Toxin Study
        [279951] = true, -- Plague Doctor's Laboratory
        [279967] = true, -- Fish Bowl
        [279965] = true, -- Fishing Rack
        [279966] = true, -- Fishing Hut
    }

    for _, def in ipairs(DEFAULT_CATEGORIES) do
        if def.name == "Consumables" or def.name == "Gear Enhancements" then
            def.defaultGroupName = "Adventure Prep"
        end
    end
    for i, def in ipairs(DEFAULT_CATEGORIES) do
        if def.name == "Gear Enhancements" then
            table.insert(DEFAULT_CATEGORIES, i + 1, {
                name = "Camp Items", itemIDs = campItemIDs, icon = 135805,
                defaultGroupName = "Adventure Prep",
            })
            break
        end
    end
    -- What the special bags hold (ns.SpecialBags); appended last, only Junk follows.
    DEFAULT_CATEGORIES[#DEFAULT_CATEGORIES + 1] = {
        name = "Special Bags", types = {}, isSpecialBag = true, noGroup = true,
        appendLast = true, icon = "Interface\\Icons\\INV_Misc_Bag_EnchantedRunecloth",
    }
    -- the keyring's keys, shown only while bagShowKeyring is on (IsCategoryOff)
    if KEYRING then
        DEFAULT_CATEGORIES[#DEFAULT_CATEGORIES + 1] = {
            name = "Keyring", types = {}, isKeyring = true, noGroup = true,
            appendLast = true, icon = "Interface\\Icons\\INV_Misc_Key_03",
        }
    end
    for i = #DEFAULT_CATEGORIES, 1, -1 do
        if DEFAULT_CATEGORIES[i].name == "Housing" then
            table.remove(DEFAULT_CATEGORIES, i)
        end
    end
end

-- Junk: always the last category; grey items and marks are its members.
ns.JUNK_COIN = 133784
DEFAULT_CATEGORIES[#DEFAULT_CATEGORIES + 1] = {
    name = "Junk", types = {}, isJunk = true, appendLast = true, noGroup = true, icon = ns.JUNK_COIN,
}

-- Providers of virtual categories (see RegisterVirtualCategory), sorted by
-- order then id; nil until the first registration.
local _virtual

-- A category icon is a file id, a texture path or an atlas name: a string
-- with no path separator is an atlas.
local function IconIsAtlas(icon)
    return type(icon) == "string" and not icon:find("\\", 1, true) and not icon:find("/", 1, true)
end
ns.IconIsAtlas = IconIsAtlas

-------------------------------------------------------------------------------
--  Init
--  Builds the runtime category list from hardcoded defaults + saved user state
--  (renames, reorder, grouping). Saved state keyed by default name.
-------------------------------------------------------------------------------

-- Windows register after this file loads: until then the bags' profile decides
local function AnyWindowSplits()
    if ns.AnyWindowCfg and ns.Windows and next(ns.Windows) then return ns.AnyWindowCfg("bagSplitSetGearBySet") == true end
    return BP().bagSplitSetGearBySet == true
end

function CategoryManager:InitCategories()
    self._ruleCatMap = nil
    self._rev = self._rev + 1
    -- The category list is a DERIVATION of db.profile, cached in _categories
    -- and read BACK by SaveState. In a standalone build every file executes
    -- before the SavedVariables load, so an early build necessarily sees
    -- defaults and BP()'s empty-table fallback hides that. Record whether this
    -- build saw a trustworthy profile; GetCategories re-runs until one did.
    -- Missing framework counts as NOT ready, so the answer can only improve.
    local Lite = EllesmereUI and EllesmereUI.Lite
    self._builtReady = (Lite and Lite.IsDBReady and Lite.IsDBReady()) or false
    self._builtFor = BP()
    -- User state: { [defaultName] = { rename, groupName, groupNameCustom } }
    local userState = BP().bagCategoryState or {}
    -- User order: list of default names in display order
    local userOrder = BP().bagCategoryOrder

    -- Build ordered list of default names
    -- Index DEFAULT_CATEGORIES by name for fast lookup
    local defByName = {}
    for _, def in ipairs(DEFAULT_CATEGORIES) do
        defByName[def.name] = def
    end
    -- A built-in's fixed place in same-priority ties, never the saved sidebar order
    local builtinOrder = {}
    for i, def in ipairs(DEFAULT_CATEGORIES) do builtinOrder[def.name] = i end
    -- Index user-created custom categories by key
    local userCatByKey = {}
    local userCats = BP().bagUserCategories
    if userCats then
        for _, uc in ipairs(userCats) do
            userCatByKey[uc.key] = uc
        end
    end

    local orderedDefs = {}
    if userOrder and #userOrder > 0 then
        -- Use saved order, restoring both built-in and custom categories
        -- at their saved positions
        local seen = {}
        for _, defName in ipairs(userOrder) do
            local def = defByName[defName]
            if def then
                orderedDefs[#orderedDefs + 1] = def
                seen[defName] = true
            elseif userCatByKey[defName] then
                -- Custom category placeholder: mark with _isCustom so the
                -- category builder below can create it at this position
                orderedDefs[#orderedDefs + 1] = { name = defName, _isCustom = true }
                seen[defName] = true
            end
        end
        -- Append any new built-in defaults not in the saved order
        for _, def in ipairs(DEFAULT_CATEGORIES) do
            if not seen[def.name] then
                if def.noMove then
                    -- noMove categories always go to the top
                    table.insert(orderedDefs, 1, def)
                elseif def.appendLast then
                    orderedDefs[#orderedDefs + 1] = def
                else
                    -- Insert before catch-all
                    local insertIdx = #orderedDefs
                    for i, od in ipairs(orderedDefs) do
                        if od.isCatchAll then insertIdx = i; break end
                    end
                    table.insert(orderedDefs, insertIdx, def)
                end
            end
        end
    else
        for _, def in ipairs(DEFAULT_CATEGORIES) do
            orderedDefs[#orderedDefs + 1] = def
        end
    end

    -- Force noMove categories to the top (in their DEFAULT_CATEGORIES order)
    local pinnedSet = {}
    for _, def in ipairs(orderedDefs) do
        if def.noMove then pinnedSet[def.name] = true end
    end
    local pinned = {}
    -- Use DEFAULT_CATEGORIES order for noMove items (not saved order)
    for _, def in ipairs(DEFAULT_CATEGORIES) do
        if def.noMove and pinnedSet[def.name] then pinned[#pinned + 1] = def end
    end
    local rest, junkDef = {}, nil
    for _, def in ipairs(orderedDefs) do
        if def.isJunk then
            junkDef = def
        elseif not def.noMove then
            rest[#rest + 1] = def
        end
    end
    orderedDefs = {}
    for _, d in ipairs(pinned) do orderedDefs[#orderedDefs + 1] = d end
    for _, d in ipairs(rest) do orderedDefs[#orderedDefs + 1] = d end
    -- Junk goes last, and exists only while the Junk Marker is on (its marks
    -- stay saved meanwhile).
    if junkDef and self:IsJunkMarkerEnabled() then orderedDefs[#orderedDefs + 1] = junkDef end

    -- Build runtime categories from ordered defaults + user state.
    -- Custom category placeholders (_isCustom) are expanded inline so
    -- they keep their saved position relative to built-in categories.
    local cats = {}
    local customInserted = {}
    for _, def in ipairs(orderedDefs) do
        if def._isCustom then
            -- Expand custom category placeholder at its saved position
            local uc = userCatByKey[def.name]
            if uc then
                cats[#cats + 1] = self:BuildUserCat(uc, userState[uc.key])
                customInserted[uc.key] = true
            end
        else
            local state = userState[def.name]
            -- The default group name stays raw: the seeded groups in
            -- EllesmereUIBags_DB.lua store it raw too, so both land in one group
            -- on every locale.
            local groupName
            if state and state.groupName ~= nil then
                groupName = state.groupName
            elseif def.defaultGroupName then
                groupName = def.defaultGroupName
            end
            -- An icon the user picked (Change Icon), kept while it differs from
            -- the built-in one (SaveState)
            local icon, isAtlas = def.icon, def.isAtlas
            local picked = state and state.icon
            if type(picked) == "number" or type(picked) == "string" then
                icon, isAtlas = picked, IconIsAtlas(picked) or nil
            end
            local rule = def.defaultRule and state and state.rule
            if type(rule) ~= "string" or not rule:find("%S") or rule == def.defaultRule then rule = nil end
            cats[#cats + 1] = {
                _defaultName      = def.name,
                _order            = builtinOrder[def.name],
                name              = (state and state.rename) or EllesmereUI.L(def.name),
                types             = def.types,
                itemIDs           = def.itemIDs,
                icon              = icon,
                isAtlas           = isAtlas,
                builtinIcon       = def.icon,
                builtinIsAtlas    = def.isAtlas,
                equipSlots        = def.equipSlots,
                excludeEquipSlots = def.excludeEquipSlots,
                isCatchAll        = def.isCatchAll,
                isSetGear         = def.isSetGear,
                isQuest           = def.isQuest,
                isReagentBag      = def.isReagentBag,
                isSpecialBag      = def.isSpecialBag,
                isKeyring         = def.isKeyring,
                isJunk            = def.isJunk,
                isPinned          = def.isPinned,
                isRecent          = def.isRecent,
                noGroup           = def.noGroup,
                noMove            = def.noMove,
                groupName         = groupName,
                groupNameCustom   = state and state.groupNameCustom,
                defaultGroupName  = def.defaultGroupName,
                prio              = state and self.SavedPrio(state.prio),
                defaultRule       = def.defaultRule,
                rule              = rule,
                gv                = rule and tonumber(state.gv) or nil,
            }
            -- Split mode: one per set, runtime only (SaveState skips them)
            if def.isSetGear and AnyWindowSplits() then
                local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
                if setIDs then
                    local sets = {}
                    for _, setID in ipairs(setIDs) do
                        local sname, sicon = C_EquipmentSet.GetEquipmentSetInfo(setID)
                        if sname then sets[#sets + 1] = { id = setID, name = sname, icon = sicon } end
                    end
                    table.sort(sets, function(a, b) return a.name < b.name end)
                    for _, s in ipairs(sets) do
                        cats[#cats + 1] = {
                            _defaultName = "EquipSet:" .. s.id,
                            _order       = builtinOrder[def.name],
                            name         = s.name,
                            types        = def.types,
                            icon         = s.icon or def.icon,
                            isSetGear    = true,   -- keeps gear sorting/type-walk exclusion
                            isEquipSet   = true,
                            equipSetID   = s.id,
                            noGroup      = true,
                            prio         = state and self.SavedPrio(state.prio),
                        }
                    end
                end
            end
        end
    end

    -- Insert any new custom categories not in the saved order (freshly
    -- created since the last save) before the catch-all.
    if userCats then
        local catchIdx
        for i, c in ipairs(cats) do
            if c.isCatchAll then catchIdx = i; break end
        end
        if not catchIdx then catchIdx = #cats + 1 end
        for _, uc in ipairs(userCats) do
            if not customInserted[uc.key] then
                table.insert(cats, catchIdx, self:BuildUserCat(uc, userState[uc.key]))
                catchIdx = catchIdx + 1
            end
        end
    end

    -- Virtual categories come last, after Junk.
    if _virtual then
        for _, rec in ipairs(_virtual) do
            cats[#cats + 1] = {
                _defaultName = "Virtual:" .. rec.id,
                name         = rec.name,
                types        = {},
                icon         = rec.icon,
                isAtlas      = rec.isAtlas,
                isVirtual    = true,
                noGroup      = true,
                noMove       = true,
            }
        end
    end

    self._categories = cats

    -- setID -> category index, for split-mode classification
    local setCatIdx = {}
    for i, cat in ipairs(cats) do
        if cat.equipSetID then setCatIdx[cat.equipSetID] = i end
    end
    self._setCatIdxBySetID = setCatIdx

    -- Clean up legacy DB keys
    EllesmereUIDB.bagCategoryDefs = nil
    EllesmereUIDB.categoryItems = nil
    EllesmereUIDB.categoryPositions = nil
    EllesmereUIDB.categoryColumns = nil
end

function CategoryManager.SavedPrio(v)
    v = tonumber(v)
    if v and v >= 1 and v <= 5 and v == math.floor(v) then return v end
    return nil
end

function CategoryManager:BuildUserCat(uc, state)
    local icon = uc.icon or 134400
    return {
        _defaultName    = uc.key,
        _order          = tonumber(tostring(uc.key):match("^Custom_(%d+)$")),
        name            = (state and state.rename) or uc.name,
        types           = {},
        icon            = icon,
        isAtlas         = IconIsAtlas(icon) or nil,
        isUserCreated   = true,
        groupName       = state and state.groupName,
        groupNameCustom = state and state.groupNameCustom,
        rule            = type(uc.rule) == "string" and uc.rule or nil,
        gv              = tonumber(uc.gv),
        prio            = self.SavedPrio(uc.prio),
    }
end

local MANAGED_STATE = { rename = true, groupName = true, groupNameCustom = true, icon = true, prio = true,
    rule = true, gv = true }
local MANAGED_USER = { key = true, name = true, icon = true, rule = true, gv = true, prio = true }

local function KeepUnmanaged(old, new, managed)
    if type(old) == "table" then
        for k, v in pairs(old) do
            if not managed[k] then new[k] = v end
        end
    end
    return new
end

-- Save user state (renames, grouping) and order back to DB
function CategoryManager:SaveState()
    -- Every in-place change of the list saves through here; the walk holds its indexes
    self._walk = nil
    self._ruleCatMap = nil
    self._rev = self._rev + 1
    -- Never write a snapshot built before the SavedVariables merged. This is
    -- the destructive half of the bug: the category list is cached and then
    -- written straight back, so a cache built from the pre-SavedVariables
    -- orphan profile does not merely display defaults, it stamps them over
    -- the user's real categories on the very next save.
    local Lite = EllesmereUI and EllesmereUI.Lite
    if Lite and Lite.IsDBReady and not Lite.IsDBReady() then return end
    local cats = self._categories
    if not cats or self._builtFor ~= BP() then return end

    local userState = {}
    local userOrder = {}
    local sawJunk = false
    local oldState = BP().bagCategoryState
    for _, cat in ipairs(cats) do
        if cat.isJunk then sawJunk = true end
        if cat.isEquipSet or cat.isVirtual then
            -- Runtime-only: children of the "Item Set Gear" anchor and virtual
            -- categories are never persisted; InitCategories re-appends them
            -- each rebuild.
            -- (skip)
        else
            userOrder[#userOrder + 1] = cat._defaultName
            local entry = {}
            -- Compare against the LOCALIZED default name. cat.name is the localized
            -- display string (state.rename or L(_defaultName)) while _defaultName is the
            -- English identity key. On a non-English client a plain inequality would see
            -- every untouched default category as "renamed" and freeze its localized name
            -- into the DB, so only treat it as a rename when it differs from the locale default.
            if cat.name ~= EllesmereUI.L(cat._defaultName) then
                entry.rename = cat.name
            end
            if cat.groupName then
                entry.groupName = cat.groupName
            elseif cat.defaultGroupName then
                entry.groupName = false
            end
            if cat.groupNameCustom then
                entry.groupNameCustom = cat.groupNameCustom
            end
            -- A default category's picked icon, while it is not its own (a
            -- user-created category keeps its icon in bagUserCategories)
            if cat.builtinIcon ~= nil and cat.icon ~= nil and cat.icon ~= cat.builtinIcon then
                entry.icon = cat.icon
            end
            if not cat.isUserCreated then
                local RC = ns.RuleCats
                if cat.prio ~= nil and cat.prio ~= RC.DefaultPrio(cat) then
                    entry.prio = cat.prio
                end
                if cat.defaultRule and cat.rule then
                    entry.rule, entry.gv = cat.rule, cat.gv
                end
            end
            KeepUnmanaged(oldState and oldState[cat._defaultName], entry, MANAGED_STATE)
            if next(entry) then
                userState[cat._defaultName] = entry
            end
        end
    end
    -- Junk is out of the list while the Junk Marker is off: keep its saved rename
    if not sawJunk and oldState and oldState[self.JUNK_KEY] then
        userState[self.JUNK_KEY] = oldState[self.JUNK_KEY]
    end
    BP().bagCategoryState = userState
    BP().bagCategoryOrder = userOrder

    -- Rebuild user-created categories list from runtime state
    local oldByKey = {}
    for _, uc in ipairs(BP().bagUserCategories or {}) do oldByKey[uc.key] = uc end
    local ucList = {}
    for _, cat in ipairs(cats) do
        if cat.isUserCreated then
            ucList[#ucList + 1] = KeepUnmanaged(oldByKey[cat._defaultName], {
                key = cat._defaultName, name = cat.name, icon = cat.icon,
                rule = cat.rule, gv = cat.gv, prio = cat.prio,
            }, MANAGED_USER)
        end
    end
    BP().bagUserCategories = #ucList > 0 and ucList or nil
end

-------------------------------------------------------------------------------
--  Accessors
-------------------------------------------------------------------------------
function CategoryManager:GetCategories()
    -- Rebuild not just when empty, but while the cached list was built before
    -- the profile could be trusted. Pull, not push: a callback registered at
    -- file scope would depend on the framework having loaded first, which is
    -- the same ordering assumption that caused this bug -- and unverifiable in
    -- the standalone TOC. By the time anything READS categories the framework
    -- is certainly present.
    if not self._categories or not self._builtReady or self._builtFor ~= BP() then
        self:InitCategories()
    end
    return self._categories
end

-- Categories that persist: all but the virtual tail (indices 1..n are the only
-- ones saved data may key on).
function CategoryManager:GetSavedCount()
    return #self:GetCategories() - (_virtual and #_virtual or 0)
end

-- Is this index a virtual category's? Costs nothing while none is registered.
function CategoryManager:IsVirtual(index)
    if not _virtual then return false end
    local cat = self:GetCategories()[index]
    return cat and cat.isVirtual or false
end

-------------------------------------------------------------------------------
--  Classification
-------------------------------------------------------------------------------
-- Equipment set lookup: built once per ClassifyAll pass.
-- Maps "bag*1000+slot" -> setID. A slot in several sets keeps the first
-- (enumeration order), matching split-mode classification's first-set-wins.
local _setGearLookup = {}
-- setID -> set name, for the on-item set name label (no API call at stamp time)
local _setNames = {}
-- itemID -> setID of the sets' items (first set wins), and every set holding it; refilled each pass
local _setItems, _setItemsAll = {}, {}
-- "bag*1000+slot" -> every set holding it (setIDs)
local _setAll = {}
-- set list -> its lowercased names
local _setAllNames = {}
-- The running pass's saved slots belong to this character: they match sets by item ID
local _setByItem
-- Frame time of the last build: the rules' set fields reuse it within a frame
local _setGearBuiltAt

local function BuildSetGearLookup()
    _setGearBuiltAt = GetTime()
    wipe(_setGearLookup)
    wipe(_setNames)
    wipe(_setItems)
    wipe(_setItemsAll)
    wipe(_setAll)
    wipe(_setAllNames)
    -- Names only feed the on-item label; skip the API calls when it's off
    local wantNames = ns.AnyWindowCfg("bagShowSetGearName") == true
    local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
    if not setIDs then return end
    -- WoW Forever crashes the client inside GetItemLocations for some sets:
    -- there the sets' item IDs are matched against the container slots instead.
    local forever = EllesmereUI.IS_FOREVER
    for _, setID in ipairs(setIDs) do
        if wantNames then
            _setNames[setID] = C_EquipmentSet.GetEquipmentSetInfo(setID)
        end
        local ids = C_EquipmentSet.GetItemIDs(setID)
        if ids then
            for _, itemID in pairs(ids) do
                if type(itemID) == "number" and itemID > 0 then
                    if not _setItems[itemID] then _setItems[itemID] = setID end
                    local all = _setItemsAll[itemID]
                    if not all then all = {}; _setItemsAll[itemID] = all end
                    if all[#all] ~= setID then all[#all + 1] = setID end
                end
            end
        end
        local locs = not forever and C_EquipmentSet.GetItemLocations(setID)
        if locs then
            for _, loc in pairs(locs) do
                if loc and loc ~= 0 and loc ~= 1 and loc ~= -1 then
                    local data = EquipmentManager_GetLocationData(loc)
                    -- isBags covers the bank's bags too (isBank)
                    if data.isBags then
                        local key = data.bag * 1000 + data.slot
                        if not _setGearLookup[key] then _setGearLookup[key] = setID end
                        local all = _setAll[key]
                        if not all then all = {}; _setAll[key] = all end
                        if all[#all] ~= setID then all[#all + 1] = setID end
                    end
                end
            end
        end
    end
    if forever and next(_setItems) and Enum.BagIndex then
        -- Every container the client knows (bags, bank, keyring); a closed bank reads empty.
        for _, bag in pairs(Enum.BagIndex) do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local itemID = C_Container.GetContainerItemID(bag, slot) or 0
                local setID = _setItems[itemID]
                if setID then
                    _setGearLookup[bag * 1000 + slot] = setID
                    _setAll[bag * 1000 + slot] = _setItemsAll[itemID]
                end
            end
        end
    end
end

-- Sell Junk's equipment set check: the lookup, rebuilt now
function CategoryManager:GetSetGearLookup()
    BuildSetGearLookup()
    return _setGearLookup
end

-- A pass over this character's own saved items: their sets are known by item ID
function CategoryManager:OwnSavedSets() return _setByItem ~= nil end

-- Lowercased names of the sets holding the item (by slot; a saved one by itemID, own items only), or nil
function CategoryManager:GetSetNamesAt(bag, slot, itemID)
    local ids
    if bag and slot then
        if _setGearBuiltAt ~= GetTime() then BuildSetGearLookup() end
        ids = _setAll[bag * 1000 + slot]
    elseif _setByItem and itemID then
        ids = _setItemsAll[itemID]
    end
    if not ids then return nil end
    local names = _setAllNames[ids]
    if not names then
        names = {}
        for _, sid in ipairs(ids) do
            local n = C_EquipmentSet.GetEquipmentSetInfo(sid)
            if n then names[#names + 1] = ns.Rules.Lower(n) end
        end
        _setAllNames[ids] = names
    end
    return names
end

-- Manual overrides: itemID -> classID
local ITEM_TYPE_OVERRIDES = {
    [180653] = IC_MISC,
}

-- WoW Forever's special bags (ns.SpecialBags) for the running ClassifyAll pass
local _classifySpecial
-- Index -> true for the categories hidden in the window of the running ClassifyAll pass
local _hiddenIdx
local function Hidden(i) return _hiddenIdx ~= nil and _hiddenIdx[i] == true end
-- The first category with cat[key] == value; nil when that one is hidden
local function FirstShown(cats, key, value)
    for i, cat in ipairs(cats) do
        if cat[key] == value then
            if not Hidden(i) then return i end
            return nil
        end
    end
end
-- The Item Set Gear anchor; its set children are isSetGear too and can come first after a drag
local function SetGearAnchor(cats)
    for i, cat in ipairs(cats) do
        if cat.isSetGear and not cat.isEquipSet then return i end
    end
end
-- Split mode is on for the running ClassifyAll pass; the rebuild is defined below
local _splitPass = false
local QueueSetCategoryRebuild

-- A virtual provider's answer, set by AskVirtual inside securecallfunction
-- (stays false when the provider errors)
local _virtualClaim = false
local function AskVirtual(classify, ...)
    _virtualClaim = classify(...) and true or false
end
-- True while the providers are asked: a provider cannot register, unregister
-- or ask for a repaint from inside its own classify call
local _asking = false

-- a category's blacklist (profile bagCategoryBlock: key -> { [itemID] = true }):
-- those items skip it. callers test blk first, so no blacklist costs no call
local function Blocked(blk, cat, itemID)
    local s = cat and blk[cat._defaultName]
    return s and s[itemID] or false
end

do
    local _ruleCtx = {}
    -- rule -> { links = {slotKey = link}, res = {slotKey = bool} }, live only inside ClassifyAll
    local _passMemo, _inPass = setmetatable({}, { __mode = "k" }), false

    -- In the walk's fixed order (cats._rank), so the sidebar never decides
    local function FirstWithType(cats, classID, blk, itemID)
        local rank = cats._rank
        for k = 1, #cats do
            local i = rank and rank[k] or k
            local cat = cats[i]
            if cat.types and not Hidden(i) and not (blk and Blocked(blk, cat, itemID)) then
                for _, t in ipairs(cat.types) do
                    if t == classID then return i end
                end
            end
        end
    end

    local function TypeMatch(cat, classID, equipSlot)
        if not (cat.types and #cat.types > 0) or cat.isSetGear then return false end
        local typeMatch = false
        for _, t in ipairs(cat.types) do
            if t == classID then typeMatch = true; break end
        end

        -- equipSlots: match items of OTHER types that have these equip slots
        -- (e.g. trinkets are classID Armor but equipSlot "INVTYPE_TRINKET")
        if not typeMatch and cat.equipSlots and equipSlot then
            for _, es in ipairs(cat.equipSlots) do
                if es == equipSlot then typeMatch = true; break end
            end
        end

        -- excludeEquipSlots: reject items that match the classID but have excluded equip slots
        if typeMatch and cat.excludeEquipSlots and equipSlot then
            for _, es in ipairs(cat.excludeEquipSlots) do
                if es == equipSlot then typeMatch = false; break end
            end
        end
        return typeMatch
    end

    -- Equipment set gear check: if item is Armor/Weapon AND in an equipment set,
    -- route to its own set's category (split mode; first set wins for items in
    -- several) or the merged "Item Set Gear" category, before normal type matching
    local function SetGearTarget(mgr, cats, bag, slot, classID, blk, itemID)
        if classID ~= IC_ARMOR and classID ~= IC_WEAPON then return nil end
        local setID
        if bag and slot then setID = _setGearLookup[bag * 1000 + slot]
        elseif _setByItem and itemID then setID = _setByItem[itemID] end
        if not setID then return nil end
        local byID = mgr._setCatIdxBySetID
        local idx = byID and byID[setID]
        if idx and not Hidden(idx) and not (blk and Blocked(blk, cats[idx], itemID)) then return idx end
        if not idx and _splitPass then QueueSetCategoryRebuild(mgr) end
        local i = SetGearAnchor(cats)
        if i and not Hidden(i) and not (blk and Blocked(blk, cats[i], itemID)) then return i end
        return nil
    end

    local function AskProviders(cats, itemLink, itemID, bag, slot, quality)
        -- A provider error is reported, never stops the pass, and counts as "no".
        local base = #cats - #_virtual
        local claimed
        _asking = true
        for i, rec in ipairs(_virtual) do
            _virtualClaim = false
            securecallfunction(AskVirtual, rec.classify, itemLink, itemID, bag, slot, quality)
            if _virtualClaim then claimed = base + i; break end
        end
        _asking = false
        return claimed
    end

    local function RuleHit(rule, ctx)
        local Match = ns.Rules.Match
        if rule.pure or not (_inPass and ctx.bag and ctx.slot) then return Match(rule, ctx) == true end
        local m = _passMemo[rule]
        if not m then
            m = { links = {}, res = {} }
            _passMemo[rule] = m
        end
        local k = ctx.bag * 1000 + ctx.slot
        if m.links[k] == ctx.link then return m.res[k] end
        local r = Match(rule, ctx)
        if r ~= nil then m.links[k], m.res[k] = ctx.link, r == true end
        return r == true
    end

    local function ItemCtx(it)
        it.ctx = it.ctx or ns.Rules.Context(_ruleCtx, it.link, it.itemID, it.slot and it.bag or nil, it.slot,
            it.quality, it.owner, it.info)
        return it.ctx
    end

    -- What the shown Junk category takes stays there, ahead of any rule or built-in raised above it.
    local function JunkTakes(self, it)
        local j = self._junkCatIdx
        if not j or Hidden(j) then return false end
        if it.junk == nil then it.junk = self:IsJunk(it.itemID, it.quality, it.owner) end
        return it.junk
    end

    -- The category one walk entry claims the item for, or nil; a hidden one claims nothing (quest and set gear pick a shown one)
    local function EntryHit(self, cats, e, it)
        local itemID, quality, blk = it.itemID, it.quality, it.blk
        if e == "virtual" then
            if not _virtual then return nil end
            -- Junk stays in Junk so Sell Junk sells what it shows.
            if it.junk == nil then it.junk = self:IsJunk(itemID, quality, it.owner) end
            if not it.junk then return AskProviders(cats, it.link, itemID, it.bag, it.slot, quality) end
            return nil
        elseif e == "override" then
            local oc = itemID and ITEM_TYPE_OVERRIDES[itemID]
            return oc and not JunkTakes(self, it) and FirstWithType(cats, oc, blk, itemID) or nil
        elseif e < 0 then
            if Hidden(-e) or (blk and Blocked(blk, cats[-e], itemID)) or JunkTakes(self, it) then return nil end
            return TypeMatch(cats[-e], it.classID, it.equipSlot) and -e or nil
        end
        local cat = cats[e]
        if cat.isQuest then
            -- quest status via dedicated API (catches "begins a quest" items too)
            if it.bag and it.slot then
                local questInfo = C_Container.GetContainerItemQuestInfo(it.bag, it.slot)
                if questInfo and (questInfo.isQuestItem or questInfo.questID) then
                    return FirstWithType(cats, IC_QUEST, blk, itemID)
                end
            end
        elseif cat.isSetGear then
            if not cat.isEquipSet and not JunkTakes(self, it) then
                return SetGearTarget(self, cats, it.bag, it.slot, it.classID, blk, itemID)
            end
        elseif Hidden(e) or (blk and Blocked(blk, cat, itemID)) then
            return nil
        elseif cat.isUserCreated then
            local rule = it.hasRules and cat._rule
            if rule and not JunkTakes(self, it) and RuleHit(rule, ItemCtx(it)) then return e end
        elseif cat.itemIDs then
            if itemID and cat.itemIDs[itemID] then return e end
        elseif cat.isJunk then
            local q = quality
            if q == nil then q = select(3, C_Item.GetItemInfo(it.link)) end
            -- A protected grey is never sold, so it is not junk (EllesmereUIBags_Protect.lua).
            if q == 0 and not ns.IsItemProtected(itemID) then return e end
        elseif cat._rule then
            if not JunkTakes(self, it) and RuleHit(cat._rule, ItemCtx(it)) then return e end
        elseif TypeMatch(cat, it.classID, it.equipSlot) and not JunkTakes(self, it) then
            return e
        end
        return nil
    end
    local _classifyIt = {}

    -- Also sets _hasRuleCats.
    function CategoryManager:BuildWalk()
        local cats = self:GetCategories()
        local Rules = ns.Rules
        local hasRules = false
        local cgen = Rules.CompileGen()
        for _, cat in ipairs(cats) do
            if cat.isUserCreated or cat.defaultRule then
                local rule
                local src = cat.rule
                if type(src) == "string" then
                    if cat._ruleSrc == src and cat._ruleGv == cat.gv and cat._ruleCGen == cgen then
                        rule = cat._ruleHit
                    else
                        local ok, r = pcall(Rules.Compile, src, cat.gv)
                        rule = ok and r or nil
                        if rule then cat._ruleSrc, cat._ruleGv, cat._ruleCGen, cat._ruleHit = src, cat.gv, cgen, rule end
                    end
                end
                cat._rule = rule
                if rule then hasRules = true end
            end
        end
        self._walk = ns.RuleCats.WalkOrder(cats, hasRules)
        cats._rank = ns.RuleCats.RankOrder(cats)
        self._walkFor = cats
        local toggled = (self._hasRuleCats == true) ~= hasRules
        self._hasRuleCats = hasRules
        if toggled and ns.OnRuleCatsToggled then ns.OnRuleCatsToggled() end
        if hasRules and not self._rulesHooked then
            self._rulesHooked = true
            Rules.OnChanged(function(reason) self:OnRulesChanged(reason) end)
        end
        return self._walk
    end

    -- The walk's view of one item; ctx: an existing rule context to reuse
    local function FillIt(it, link, itemID, bag, slot, quality, owner, info, ctx, hasRules)
        local _, _, _, equipSlot, _, classID = GetItemInfoInstant(link)
        it.link, it.itemID, it.bag, it.slot, it.quality = link, itemID, bag, slot, quality
        it.owner, it.info, it.classID, it.equipSlot = owner, info, classID, equipSlot
        it.junk, it.ctx, it.hasRules = nil, ctx, hasRules
        local p = BP()
        it.blk = itemID and p.bagCategoryBlock or nil
        return it
    end

    -- Classify a single item. Returns category index (1-based) or nil for empty slots.
    -- bag/slot are needed for C_Container.GetContainerItemQuestInfo; quality is
    -- optional (resolved from the link when nil); owner: the roster key whose
    -- item assignments apply (nil: this character); info: the slot's item info, for the rules
    function CategoryManager:ClassifyItem(itemLink, itemID, bag, slot, quality, owner, info)
        if not itemLink then return nil end

        local cats = self:GetCategories()

        if bag == 5 then
            local i = FirstShown(cats, "isReagentBag", true)
            if i then return i end
        end
        if bag == KEYRING then
            for i, cat in ipairs(cats) do
                if cat.isKeyring then return i end
            end
        end
        -- A WoW Forever special bag's items always go to Special Bags
        if _classifySpecial and _classifySpecial[bag] then
            local i = FirstShown(cats, "isSpecialBag", true)
            if i then return i end
        end

        -- User item assignments: itemID -> category _defaultName.
        -- Checked before type matching so users can override auto-classification.
        if itemID then
            local assignedKey = self:GetAssignment(itemID, owner)
            -- A protected item is never sold: its Junk mark files it as if unmarked.
            if assignedKey == self.JUNK_KEY and ns.IsItemProtected(itemID) then assignedKey = nil end
            if assignedKey then
                local i = FirstShown(cats, "_defaultName", assignedKey)
                if i then return i end
            end
        end

        local order = self._walk
        if not order or self._walkFor ~= cats then order = self:BuildWalk() end
        local hasRules = self._hasRuleCats

        local it = FillIt(_classifyIt, itemLink, itemID, bag, slot, quality, owner, info, nil, hasRules)
        for n = 1, #order do
            local hit = EntryHit(self, cats, order[n], it)
            if hit then return hit end
        end

        -- No match: use catch-all category
        for i, cat in ipairs(cats) do
            if cat.isCatchAll then return i end
        end
        return #cats
    end

    -- item tables by nesting depth; _matching bounds the depth by the category count
    local _matching, _matchIts, _matchDepth = {}, {}, 0
    -- Results within one outermost test, kept only when no cycle was cut while computing them
    local _matchMemo, _matchCuts = {}, 0

    -- Lowercased name -> first index, by field; dropped on every list change (InitCategories, SaveState)
    local function RuleCatMap(self, cats)
        local map = self._ruleCatMap
        if map and map.cats == cats then return map end
        map = { cats = cats, name = {}, _defaultName = {} }
        for i, c in ipairs(cats) do
            if not (c.isPinned or c.isRecent) then
                for _, field in ipairs({ "name", "_defaultName" }) do
                    local v = c[field]
                    if type(v) == "string" then
                        local low = ns.Rules.Lower(v)
                        if map[field][low] == nil then map[field][low] = i end
                    end
                end
            end
        end
        self._ruleCatMap = map
        return map
    end

    -- Category a rule's lowercased word names, by key, else by shown name (byName: name first); never Pinned or Recent
    function CategoryManager:RuleCategory(word, byName)
        if type(word) ~= "string" then return nil end
        local cats = self:GetCategories()
        local map = RuleCatMap(self, cats)
        local i
        if byName then i = map.name[word] or map._defaultName[word] else i = map._defaultName[word] or map.name[word] end
        if i then return i, cats[i] end
    end

    local function OwnTest(self, cats, idx, cat, it)
        local hit
        local oc = it.itemID and ITEM_TYPE_OVERRIDES[it.itemID]
        local typed = not (cat.isUserCreated or cat._rule or cat.itemIDs or cat.isQuest or cat.isJunk or cat.isSetGear
            or cat.isVirtual)
        if oc and typed then
            hit = FirstWithType(cats, oc, it.blk, it.itemID) == idx
        elseif cat.isVirtual then
            hit = EntryHit(self, cats, "virtual", it) == idx
        elseif cat.isSetGear then
            local anchor = SetGearAnchor(cats)
            local h = anchor and EntryHit(self, cats, anchor, it)
            hit = h and (not cat.isEquipSet or h == idx)
        else
            hit = EntryHit(self, cats, idx, it) == idx
                or (not (oc or cat._rule) and cat.types ~= nil and #cat.types > 0 and EntryHit(self, cats, -idx, it) == idx)
        end
        return hit
    end

    -- Whether a category's own test takes the item, ignoring priority and visibility; nil inside itself
    function CategoryManager:ItemMatches(idx, ctx)
        local cats = self:GetCategories()
        local cat = cats[idx]
        if not (cat and ctx.link) then return nil end
        if _matching[cat] then _matchCuts = _matchCuts + 1; return nil end
        if _matchDepth == 0 then wipe(_matchMemo)
        elseif _matchMemo[cat] ~= nil then return _matchMemo[cat] end
        local itemID = ctx.itemID
        if itemID and self:GetAssignment(itemID, ctx.owner) == cat._defaultName then return true end
        if cat.isReagentBag then return ctx.bag == 5 end
        if cat.isSpecialBag then
            local sb = ns.SpecialBags and ns.SpecialBags()
            return sb ~= nil and ctx.bag ~= nil and sb[ctx.bag] ~= nil
        end
        if not self._walk or self._walkFor ~= cats then self:BuildWalk() end
        _matchDepth = _matchDepth + 1
        local it = _matchIts[_matchDepth]
        if not it then it = {}; _matchIts[_matchDepth] = it end
        FillIt(it, ctx.link, itemID, ctx.bag, ctx.slot, ctx.quality, ctx.owner, ctx.info, ctx, self._hasRuleCats)
        local hidden = _hiddenIdx
        _hiddenIdx = nil
        _matching[cat] = true
        local cuts = _matchCuts
        local ok, hit = pcall(OwnTest, self, cats, idx, cat, it)
        _matching[cat] = nil
        _matchDepth = _matchDepth - 1
        _hiddenIdx = hidden
        if not ok then error(hit, 0) end
        if _matchCuts == cuts then _matchMemo[cat] = hit == true end
        return hit == true
    end

    -- ClassifyAll's counts per category; each item gets its .categoryIndex
    local _claCounts = {}
    local _claHidden = {}

    -- The state ClassifyItem reads in a pass for win (nil: the profile's); returns the categories
    local function PassState(self, win, offline)
        BuildSetGearLookup()
        _classifySpecial = not offline and ns.SpecialBags() or nil
        local cats = self:GetCategories()
        -- Rebuild setID -> index every pass: drag-reorder and custom-category
        -- add/remove mutate cats in place without InitCategories, shifting indices.
        -- Refill gated on split mode (no children exist when it's off).
        local setCatIdx = self._setCatIdxBySetID or {}
        wipe(setCatIdx)
        _splitPass = ns.WinCfg(win, "bagSplitSetGearBySet") == true
        if _splitPass then
            for i, cat in ipairs(cats) do
                if cat.equipSetID then setCatIdx[cat.equipSetID] = i end
            end
        end
        self._setCatIdxBySetID = setCatIdx
        -- Junk's index too, for the same reason (nil while the Junk Marker is off).
        local junkIdx
        for i = 1, #cats do
            if cats[i].isJunk then junkIdx = i end
        end
        self._junkCatIdx = junkIdx
        self:BuildWalk()
        return cats
    end

    -- Categories not shown in win match nothing there (ClassifyItem's Hidden)
    local function HiddenFor(self, cats, win, into)
        local winKey = win and win.key or "bags"
        for i, cat in ipairs(cats) do
            if self:IsCategoryOff(cat, winKey) then into[i] = true end
        end
        return into
    end

    -- Runs fn with ClassifyItem filing live items as a ClassifyAll pass in win does
    function CategoryManager:PassIn(win, fn)
        local prevSplit, prevSpecial = _splitPass, _classifySpecial
        local cats = PassState(self, win, false)
        local prev = _hiddenIdx
        _hiddenIdx = HiddenFor(self, cats, win, {})
        local ok, err = pcall(fn)
        _hiddenIdx, _splitPass, _classifySpecial = prev, prevSplit, prevSpecial
        if not ok then error(err, 0) end
    end

    -- src: the window's source; an offline one files by its owner's assignments and reads no live slot.
    function CategoryManager:ClassifyAll(items, src, win)
        local offline = src and not src:Live()
        local owner = offline and src:Owner() or nil
        local cats = PassState(self, win, offline)
        -- Equipment sets are per character: only this character's own saved bags and bank use them
        _setByItem = offline and not owner and src.bankKind ~= "warband" and _setItems or nil
        wipe(_claCounts)
        for i = 1, #cats do _claCounts[i] = 0 end
        local counts = _claCounts
        local total = 0
        for _, m in pairs(_passMemo) do
            wipe(m.links)
            wipe(m.res)
        end
        _inPass = true

        wipe(_claHidden)
        _hiddenIdx = HiddenFor(self, cats, win, _claHidden)

        -- Live items without their data yet: asked for, and listed for the window's data watch
        local missing = src and win and win.dataPending
        if missing then wipe(missing) end
        if offline then missing = nil end
        local answered = missing and win.dataAnswered

        -- On-item label stamping gated on its toggle (recycled tables are wiped on
        -- acquire, so no stale _setName survives while it's off)
        local stampNames = ns.WinCfg(win, "bagShowSetGearName") == true
        for _, data in ipairs(items) do
            if data.info and data.itemLink then
                local bag, slot = data.bag, data.slot
                if offline then bag, slot = bag == 5 and 5 or nil, nil end
                local idx = self:ClassifyItem(data.itemLink, data.info.itemID,
                    bag, slot, data.info.quality, owner, data.info)
                if stampNames then
                    local sid
                    if not offline then sid = _setGearLookup[data.bag * 1000 + data.slot]
                    elseif _setByItem then sid = _setByItem[data.info.itemID] end
                    data._setName = sid and _setNames[sid] or nil
                end
                local id = data.info.itemID
                if missing and id and not (answered and answered[id]) and not DataCached(id, data.itemLink) then
                    missing[id] = true
                    C_Item.RequestLoadItemDataByID(id)
                end
                data.categoryIndex = idx
                if idx then
                    counts[idx] = (counts[idx] or 0) + 1
                end
                total = total + 1
            end
        end

        _inPass = false
        _splitPass = false  -- the pass is over: a ClassifyItem call outside one queues no rebuild
        _setByItem = nil
        _hiddenIdx = nil
        return counts, total
    end
end

-------------------------------------------------------------------------------
--  Rename / Reorder (user-facing operations)
-------------------------------------------------------------------------------
function CategoryManager:RenameCategory(index, newName, keepGroup)
    local cats = self:GetCategories()
    if not cats[index] then return false end
    if not newName or newName == "" then return false end
    local oldGroup = cats[index].groupName
    local shouldRegenerate = not keepGroup and oldGroup and not self:IsGroupNameCustom(oldGroup)
    cats[index].name = newName
    if shouldRegenerate then
        self:RegenerateGroupName(oldGroup)
    end
    self:SaveState()
    return true
end

-- Move category from fromIndex to toIndex.
-- Callers should NOT adjust for remove/insert -- this function handles it internally.
function CategoryManager:ReorderCategory(fromIndex, toIndex)
    local cats = self:GetCategories()
    if not cats[fromIndex] then return end
    -- Equip-set categories move as a block via their anchor; a single one dragged
    -- out would snap back on the next rebuild (SaveState collapses the block).
    if cats[fromIndex].isEquipSet then return end
    -- Virtual categories are the list's tail: they never move, and nothing
    -- lands among or after them
    if cats[fromIndex].isVirtual then return end
    local last = self:GetSavedCount()
    if toIndex > last + 1 and toIndex <= #cats + 1 then toIndex = last + 1 end
    -- Junk stays last: it never moves, and nothing lands after it
    if cats[fromIndex].isJunk then return end
    if cats[last].isJunk and toIndex > last then toIndex = last end
    if fromIndex == toIndex or toIndex < 1 or toIndex > #cats + 1 then return end
    local entry = table.remove(cats, fromIndex)
    local insertAt = toIndex
    if fromIndex < toIndex then insertAt = toIndex - 1 end
    table.insert(cats, insertAt, entry)
    self:SaveState()
end

-------------------------------------------------------------------------------
--  Grouping
-------------------------------------------------------------------------------
-- Group two or more categories together under a shared name.
function CategoryManager:GroupCategories(indices, groupName)
    local cats = self:GetCategories()
    if not indices or #indices < 2 then return end
    if not groupName then
        local names = {}
        for _, idx in ipairs(indices) do
            if cats[idx] then names[#names + 1] = cats[idx].name end
        end
        if #names == 2 then
            groupName = names[1] .. " & " .. names[2]
        elseif #names >= 3 then
            local last = names[#names]
            names[#names] = nil
            groupName = table.concat(names, ", ") .. ", & " .. last
        else
            groupName = "Group"
        end
    end
    for _, idx in ipairs(indices) do
        if cats[idx] then
            cats[idx].groupName = groupName
            cats[idx].groupNameCustom = nil
        end
    end
    self:SaveState()
end

-- Add a category to an existing group.
function CategoryManager:AddToGroup(catIndex, groupName)
    local cats = self:GetCategories()
    if not cats[catIndex] or not groupName then return end
    -- A hand-named or built-in group keeps its name; the new member takes the flag
    local custom = self:IsGroupNameCustom(groupName)
    cats[catIndex].groupName = groupName
    cats[catIndex].groupNameCustom = custom or nil
    if not custom then
        self:RegenerateGroupName(groupName)
    end
    self:SaveState()
end

-- Remove a category from its group.
function CategoryManager:UngroupCategory(catIndex)
    local cats = self:GetCategories()
    if not cats[catIndex] or not cats[catIndex].groupName then return end
    local oldGroup = cats[catIndex].groupName
    local wasCustom = self:IsGroupNameCustom(oldGroup)
    cats[catIndex].groupName = nil
    local remaining = {}
    for i, cat in ipairs(cats) do
        if cat.groupName == oldGroup then remaining[#remaining + 1] = i end
    end
    if #remaining == 0 then
        -- No members left, nothing to do
    elseif #remaining == 1 then
        -- Only 1 member left, auto-disband
        cats[remaining[1]].groupName = nil
        self:MoveGroupGroupBy(oldGroup, nil)
    elseif not wasCustom then
        self:RegenerateGroupName(oldGroup)
    end
    self:SaveState()
end

-- Ungroup all members of a group.
function CategoryManager:DisbandGroup(groupName)
    local cats = self:GetCategories()
    for _, cat in ipairs(cats) do
        if cat.groupName == groupName then cat.groupName = nil end
    end
    self:MoveGroupGroupBy(groupName, nil)
    self:SaveState()
end

-- Rename a group (updates all members).
function CategoryManager:RenameGroup(oldName, newName)
    if not newName or newName == "" then return end
    local cats = self:GetCategories()
    local merging = oldName ~= newName and #self:GetGroupMembers(newName) > 0
    for _, cat in ipairs(cats) do
        if cat.groupName == oldName then cat.groupName = newName end
    end
    self:MoveGroupGroupBy(oldName, not merging and newName or nil)
    self:SaveState()
end

-- Built-in group names stay English in saved data (they are group keys);
-- translate them only where they are shown.
local DEFAULT_GROUP_NAMES = { ["The Armory"] = true, ["Adventure Prep"] = true }
function CategoryManager:GroupDisplayName(groupName)
    if groupName and DEFAULT_GROUP_NAMES[groupName] then
        return EllesmereUI.L(groupName)
    end
    return groupName
end

-- Check if the group name was manually customized by the user, or is a
-- member's built-in group (WoW Forever's Adventure Prep comes from
-- defaultGroupName alone on a profile the default-groups seed never reached).
function CategoryManager:IsGroupNameCustom(groupName)
    local cats = self:GetCategories()
    for _, cat in ipairs(cats) do
        if cat.groupName == groupName
            and (cat.groupNameCustom or cat.defaultGroupName == groupName) then
            return true
        end
    end
    return false
end

-- Mark a group name as manually customized (set on all members).
function CategoryManager:SetGroupNameCustom(groupName, isCustom)
    local cats = self:GetCategories()
    for _, cat in ipairs(cats) do
        if cat.groupName == groupName then
            cat.groupNameCustom = isCustom or nil
        end
    end
    self:SaveState()
end

-- Auto-regenerate group name from member names.
function CategoryManager:RegenerateGroupName(groupName)
    local cats = self:GetCategories()
    local names = {}
    for _, cat in ipairs(cats) do
        if cat.groupName == groupName then names[#names + 1] = cat.name end
    end
    local newName
    if #names == 2 then
        newName = names[1] .. " & " .. names[2]
    elseif #names >= 3 then
        local last = names[#names]
        newName = table.concat(names, ", ", 1, #names - 1) .. ", & " .. last
    else
        return
    end
    if newName ~= groupName then
        self:RenameGroup(groupName, newName)
        self:SetGroupNameCustom(newName, false)
    end
end

-- Get all unique group names.
function CategoryManager:GetGroupNames()
    local cats = self:GetCategories()
    local seen = {}
    local groups = {}
    for _, cat in ipairs(cats) do
        if cat.groupName and not seen[cat.groupName] then
            seen[cat.groupName] = true
            groups[#groups + 1] = cat.groupName
        end
    end
    return groups
end

-- Get all member indices for a group.
function CategoryManager:GetGroupMembers(groupName)
    local cats = self:GetCategories()
    local members = {}
    for i, cat in ipairs(cats) do
        if cat.groupName == groupName then members[#members + 1] = i end
    end
    return members
end

-------------------------------------------------------------------------------
--  Custom Category CRUD
-------------------------------------------------------------------------------
-- Create a new user category. Returns the new category index.
function CategoryManager:AddCustomCategory(name)
    if not name or name == "" then return nil end
    if not BP().bagUserCategories then BP().bagUserCategories = {} end
    local cats = self:GetCategories()
    local order, keyed = ns.RuleCats.KeyedVisualOrder(BP(), cats, AnyWindowSplits())

    local key, n = ns.RuleCats.NextKey(self:KnownUserCatKeys())
    if not EllesmereUIDB then EllesmereUIDB = {} end
    EllesmereUIDB.bagUserCatSeq = n

    local uc = { key = key, name = name, icon = "Petjournalv2-Icon-PlusButton" }
    BP().bagUserCategories[#BP().bagUserCategories + 1] = uc

    local catchIdx = #cats + 1
    for i, c in ipairs(cats) do
        if c.isCatchAll then catchIdx = i; break end
    end
    if order and not keyed then
        for i = #cats, catchIdx, -1 do order[i + 1] = order[i] end
        order[catchIdx] = nil
    end
    table.insert(cats, catchIdx, self:BuildUserCat(uc, nil))
    self:SaveState()
    return catchIdx
end

-- Copy a user-created category with its settings, not its items (an item has one category); returns its index
function CategoryManager:DuplicateCustomCategory(catIndex)
    local cat = self:GetCategories()[catIndex]
    if not (cat and cat.isUserCreated) then return nil end
    local idx = self:AddCustomCategory(EllesmereUI.Lf("%1$s (Copy)", cat.name))
    if not idx then return nil end
    local new = self:GetCategories()[idx]
    new.icon, new.isAtlas = cat.icon, cat.isAtlas
    new.rule, new.gv, new.prio = cat.rule, cat.gv, cat.prio
    local from, to = cat._defaultName, new._defaultName
    local p = BP()
    for _, field in ipairs({ "bagCategoryColor", "bagCategorySort", "bagEmptyRule", "bagCategoryBlock", "bagCategoryProtect" }) do
        local m = p[field]
        local v = type(m) == "table" and m[from]
        if type(m) == "table" and v ~= nil then
            m[to] = type(v) == "table" and CopyTable(v) or v
        end
    end
    for _, win in ipairs({ "bags", "bank" }) do
        local mode = self:OwnGroupBy(win, cat)
        if mode then self:SetGroupBy(win, new, nil, mode) end
    end
    ns.SetCategoryShow(new, ns.CategoryShow(cat))
    self:FilingChanged()
    self:SaveState()
    return idx
end

-- Every Custom_N any profile or item assignment knows of
function CategoryManager:KnownUserCatKeys()
    local keys = {}
    local function addList(list)
        if type(list) ~= "table" then return end
        for _, uc in ipairs(list) do
            if type(uc) == "table" then keys[#keys + 1] = uc.key end
        end
    end
    addList(BP().bagUserCategories)
    local db = EllesmereUIDB
    if type(db) ~= "table" then return keys end
    for _, prof in pairs(type(db.profiles) == "table" and db.profiles or _emptyP) do
        local bags = type(prof) == "table" and type(prof.addons) == "table" and prof.addons.EllesmereUIBags
        if type(bags) == "table" then addList(bags.bagUserCategories) end
    end
    for _, k in pairs(type(db.bagItemAssignments) == "table" and db.bagItemAssignments or _emptyP) do
        keys[#keys + 1] = k
    end
    for _, own in pairs(EUI.CharFieldMap and EUI.CharFieldMap("bagItemAssign") or _emptyP) do
        for _, k in pairs(own) do keys[#keys + 1] = k end
    end
    return keys
end

-- Remove a user-created category. Unassigns all items in it.
-- Everything kept under a user category's key outside the category list
function CategoryManager:ForgetCategoryData(key)
    -- Item assignments and Junk marks' memory of this category
    self:DropAssignments(key)
    local prev = EllesmereUIDB and EllesmereUIDB.bagJunkPrev
    if prev then
        for itemID, pKey in pairs(prev) do
            if pKey == key then prev[itemID] = nil end
        end
    end
    local p = BP()
    if p.bagCategoryBlock then
        p.bagCategoryBlock[key] = nil
        if next(p.bagCategoryBlock) == nil then p.bagCategoryBlock = nil end
    end
    -- its key comes back on the next new category: that one starts plain
    for _, field in ipairs({ "bagCategoryColor", "bagCategorySort", "bagEmptyRule", "bagCategoryProtect" }) do
        local m = p[field]
        if type(m) == "table" then
            m[key] = nil
            if next(m) == nil then p[field] = nil end
        end
    end
    -- Its hidden and collapsed List section entries
    for _, t in ipairs({ BP(), BP().bankOverrides or {} }) do
        if type(t.bagHiddenInAllItems) == "table" then t.bagHiddenInAllItems[key] = nil end
    end
    -- every character's Hide on This Character
    self:ForgetHiddenOnCharacters(key)
    local collapsed = BP().bagListCollapsed
    if collapsed then
        collapsed[key] = nil
        local sub = key .. "/"
        for k in pairs(collapsed) do
            if type(k) == "string" and k:sub(1, #sub) == sub then collapsed[k] = nil end
        end
    end
    self:ForgetCategoryGroupBy(key)
end

function CategoryManager:RemoveCustomCategory(catIndex)
    local cats = self:GetCategories()
    local cat = cats[catIndex]
    if not cat or not cat.isUserCreated then return false end
    local key = cat._defaultName
    self:ForgetCategoryData(key)
    local order, keyed = ns.RuleCats.KeyedVisualOrder(BP(), cats, AnyWindowSplits())
    if order and keyed then
        order["c:" .. key] = nil
    elseif order then
        for i = catIndex, #cats do order[i] = order[i + 1] end
    end
    table.remove(cats, catIndex)
    self:SaveState()
    return true
end

-------------------------------------------------------------------------------
--  Turning off, and icons
-------------------------------------------------------------------------------
-- Whether Visible Categories lists cat in window winKey (nil: any window)
function CategoryManager:CanHideCategory(cat, winKey)
    if not cat then return false end
    if winKey == "bank" and (cat.isReagentBag or cat.isSpecialBag) then return false end
    return not (cat.isCatchAll or cat.isPinned or cat.isRecent or cat.isKeyring or cat.isEquipSet or cat.isVirtual)
end

-- Delete hides a default one and removes a user one; the bag categories only hide
function CategoryManager:CanDeleteCategory(cat)
    return self:CanHideCategory(cat) and not (cat.isReagentBag or cat.isSpecialBag)
end

-- Hidden in window winKey or on this character; its items go to the next match (ClassifyItem)
function CategoryManager:IsCategoryOff(cat, winKey)
    if not cat then return false end
    if cat.isKeyring then return BP().bagShowKeyring ~= true end
    local key = cat._defaultName
    if cat.isEquipSet then
        -- a One Section window has no set categories
        local win = ns.Windows and ns.Windows[winKey or "bags"]
        if win and win:Cfg("bagSplitSetGearBySet") ~= true then return true end
        key = "Item Set Gear"
    elseif winKey == "bank" and (cat.isReagentBag or cat.isSpecialBag) then
        return true
    elseif not self:CanHideCategory(cat) then
        return false
    end
    if not ns.CategoryShownIn(key, winKey or "bags") then return true end
    return self:IsHiddenOnCharacter(key)
end

-- Hide on This Character (the category's cog): off on this character only.
-- Kept in the roster, never in a profile or an export: bagCatHidden =
-- { [profile name] = { [category key] = true } }, by profile because a
-- Custom_N key names another category in another profile. A character that
-- never hid one has no field: the read stops there.
function CategoryManager:CharHiddenList(create)
    local root
    if create then
        root = EllesmereUI.CharData("bagCatHidden", true)
    elseif self._hidRev == self.filingRev then
        -- asked by every IsCategoryOff of a pass: the roster read is kept until
        -- the next filing change (a mark, a forget, the module reset), and only
        -- once the character is known (an unread entry asks again)
        root = self._hidRoot or nil
    else
        local entry = EllesmereUI.CharEntry()
        root = entry and entry.bagCatHidden
        if type(root) ~= "table" then root = nil end
        if entry then self._hidRev, self._hidRoot = self.filingRev, root or false end
    end
    if not root then return nil end
    local prof = EllesmereUI.GetActiveProfileName()
    local t = root[prof]
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}
        root[prof] = t
    end
    return t
end

-- Every character's list for the active profile: key = one category's mark
-- (a removed category: its key comes back on the next new one), nil = all of
-- them (the Categories reset, the module reset)
function CategoryManager:ForgetHiddenOnCharacters(key)
    local prof = EllesmereUI.GetActiveProfileName()
    for _, root in pairs(EllesmereUI.CharFieldMap("bagCatHidden")) do
        local t = type(root) == "table" and root[prof]
        if type(t) == "table" then
            if key ~= nil then t[key] = nil end
            if key == nil or next(t) == nil then root[prof] = nil end
        end
    end
    self:FilingChanged()
end

function CategoryManager:IsHiddenOnCharacter(key)
    local t = self:CharHiddenList()
    return t ~= nil and key ~= nil and t[key] == true
end

function CategoryManager:SetHiddenOnCharacter(key, hidden)
    local t = self:CharHiddenList(hidden)
    if t then t[key] = hidden or nil end
    self:FilingChanged()
end

-- Group-by, per window; all three keys are in the Categories sync section
local GB_CAT, GB_GROUP, GB_DEFAULT = "bagCategoryGroupBy", "bagGroupGroupBy", "bagDefaultGroupBy"

local function GroupByWin(win)
    if type(win) == "table" then return win end
    return ns.Windows[win or "bags"]
end

function CategoryManager:CanSetGroupBy(cat)
    return cat ~= nil and not (cat.isEquipSet or cat.isVirtual or cat.isPinned or cat.isRecent)
end

-- A category's own setting, or with groupName a group's, in win; nil: Default
function CategoryManager:OwnGroupBy(win, cat, groupName)
    win = GroupByWin(win)
    local map, name
    if groupName then
        map, name = win:Cfg(GB_GROUP), groupName
    elseif cat then
        map, name = win:Cfg(GB_CAT), cat._defaultName
    end
    return type(map) == "table" and ns.GroupBy.Valid(map[name]) or nil
end

-- What win splits cat's items by: its own setting, its group's, then win's default; nil for none
function CategoryManager:GroupByFor(win, cat)
    if not cat or cat.isPinned or cat.isRecent or cat.isVirtual then return nil end
    win = GroupByWin(win)
    if cat.isEquipSet then
        local cats = self:GetCategories()
        cat = cats[SetGearAnchor(cats)] or cat
    end
    local m = self:OwnGroupBy(win, cat)
    if not m and cat.groupName then m = self:OwnGroupBy(win, nil, cat.groupName) end
    if not m then m = ns.GroupBy.Valid(win:Cfg(GB_DEFAULT)) end
    if m == "none" then return nil end
    return m
end

-- Sets win's group-by of cat, or with groupName of a group; mode nil: Default
function CategoryManager:SetGroupBy(win, cat, groupName, mode)
    if mode ~= nil and not ns.GroupBy.Valid(mode) then return false end
    local key, name
    if groupName then
        key, name = GB_GROUP, groupName
    elseif self:CanSetGroupBy(cat) then
        key, name = GB_CAT, cat._defaultName
    else
        return false
    end
    win = GroupByWin(win)
    -- a new table every time: the bank's own map never shares the bags'
    local map, copy = win:Cfg(key), {}
    if type(map) == "table" then
        for k, v in pairs(map) do copy[k] = v end
    end
    copy[name] = mode
    win:SetCfg(key, copy)
    return true
end

-- fn(map) for the group-by map at key in the bags' profile and in the bank's own values
local function EachGroupByMap(key, fn)
    local p = BP()
    for _, t in ipairs({ p, type(p.bankOverrides) == "table" and p.bankOverrides or _emptyP }) do
        local map = t[key]
        if type(map) == "table" then fn(map) end
    end
end

-- A group's group-by, Hide in All Items and icon follow its name in the bags' maps and the bank's own; newName nil drops them
function CategoryManager:MoveGroupGroupBy(oldName, newName)
    if oldName == newName then return end
    local function Move(map)
        local v = map[oldName]
        if v == nil then return end
        map[oldName] = nil
        if newName ~= nil and map[newName] == nil then map[newName] = v end
    end
    EachGroupByMap(GB_GROUP, Move)
    EachGroupByMap("bagHiddenInAllItems", Move)
    EachGroupByMap("bagGroupIcon", Move)
end

-- Index and category for a user or default key (never a set child or virtual)
function CategoryManager:IndexOf(key)
    if key == nil then return nil end
    local cats = self:GetCategories()
    for i = 1, #cats do
        local c = cats[i]
        if c._defaultName == key and not (c.isEquipSet or c.isVirtual) then return i, c end
    end
end

function CategoryManager:ForgetCategoryGroupBy(name)
    EachGroupByMap(GB_CAT, function(map) map[name] = nil end)
end

-- The first member of a group shown in winKey; nil hides the whole group there.
function CategoryManager:FirstOnMember(groupName, winKey)
    local cats = self:GetCategories()
    for i = 1, #cats do
        local c = cats[i]
        if c.groupName == groupName and not self:IsCategoryOff(c, winKey) then return i, c end
    end
end

-- A category's icon (Change Icon): a file id, a texture path or an atlas name.
-- A default category given its built-in icon (or nil) goes back to it, and
-- saves none; a user-created category keeps its icon in bagUserCategories.
-- Set children and other addons' categories take none.
function CategoryManager:SetCategoryIcon(index, icon)
    local cat = self:GetCategories()[index]
    if not cat or cat.isEquipSet or cat.isVirtual then return false end
    if type(icon) == "string" and tonumber(icon) then icon = tonumber(icon) end
    if icon ~= nil and type(icon) ~= "number" and type(icon) ~= "string" then return false end
    local builtin = cat.builtinIcon
    if builtin ~= nil and (icon == nil or icon == builtin or icon == EllesmereUI.ClientIcon(builtin)) then
        cat.icon, cat.isAtlas = builtin, cat.builtinIsAtlas
    elseif icon ~= nil then
        cat.icon, cat.isAtlas = icon, IconIsAtlas(icon) or nil
    else
        return false
    end
    self:SaveState()
    return true
end

-------------------------------------------------------------------------------
--  Item Assignment (user overrides auto-classification)
-------------------------------------------------------------------------------
-- Item assignments: EllesmereUIDB.bagItemAssignments[itemID] = category key.
-- A category switched to Keep Gear per Character
-- (EllesmereUIDB.bagCategoriesPerCharacter[key]) keeps its gear (weapons and
-- armor) per character, in the roster table "bagItemAssign"; this character's
-- entry there wins over a shared one. Every other item filed there stays
-- shared (an own entry for it counts only while nothing shared is filed).
-- Junk marks stay shared and win over both.
local function PerCharSet()
    return EllesmereUIDB and EllesmereUIDB.bagCategoriesPerCharacter
end

-- Weapons and armor, by item class from the local item DB (cached per itemID)
local _gear = {}
local function IsGear(itemID)
    local g = _gear[itemID]
    if g == nil then
        local classID = select(6, GetItemInfoInstant(itemID))
        g = classID == IC_WEAPON or classID == IC_ARMOR
        _gear[itemID] = g
    end
    return g
end

-- A Junk mark remembers the category the item was filed in (nil: none), kept
-- only while the item stays marked: EllesmereUIDB.bagJunkPrev[itemID].
local function SetJunkPrev(itemID, key)
    local prev = EllesmereUIDB.bagJunkPrev
    if key then
        if not prev then prev = {}; EllesmereUIDB.bagJunkPrev = prev end
        prev[itemID] = key
    elseif prev then
        prev[itemID] = nil
    end
end

-- This character's per-character assignments, or those of the roster key
-- owner (nil: none yet, or the character's identity is not readable yet).
-- The player's GUID does not change in a session, so it is read once.
local _myGuid
local function OwnAssignments(create, owner)
    if create then return EUI.CharData("bagItemAssign", true) end
    if not _myGuid then _myGuid = EUI.CharGUID() end
    owner = owner or _myGuid
    local chars = owner and EUI.Chars()
    local c = chars and chars[owner]
    local own = type(c) == "table" and c.bagItemAssign
    return type(own) == "table" and own or nil
end

-- Removes one entry from a roster table; a table left empty goes.
local function DropOwn(key, own, itemID)
    own[itemID] = nil
    if next(own) == nil then EUI.ForgetCharField(key, "bagItemAssign") end
end

-- A category with this key exists (a Bags reset or a profile without it
-- leaves a Junk mark's memory pointing nowhere).
local function HasCategory(mgr, key)
    for _, cat in ipairs(mgr:GetCategories()) do
        if cat._defaultName == key then return true end
    end
    return false
end

-- Moves every character's entries for one category to the shared table where
-- the item has nothing shared filed (a shared Junk mark counts as filed and
-- remembers the category), then removes them from the roster. Every entry
-- moved names the same category, so the walk order does not matter.
local function FoldRoster(categoryKey, junkKey)
    local db = EllesmereUIDB
    for charKey, list in pairs(EUI.CharFieldMap("bagItemAssign")) do
        for itemID, key in pairs(list) do
            if key == categoryKey then
                local shared = db.bagItemAssignments
                local cur = shared and shared[itemID]
                if cur == nil then
                    if not shared then shared = {}; db.bagItemAssignments = shared end
                    shared[itemID] = key
                elseif cur == junkKey and not (db.bagJunkPrev and db.bagJunkPrev[itemID]) then
                    SetJunkPrev(itemID, key)
                end
                list[itemID] = nil
            end
        end
        if next(list) == nil then EUI.ForgetCharField(charKey, "bagItemAssign") end
    end
end

function CategoryManager:IsCategoryPerCharacter(categoryKey)
    local set = PerCharSet()
    return set ~= nil and categoryKey ~= nil and set[categoryKey] == true
end

-- The category key an item is assigned to on this character, or on the
-- character with roster key owner (nil: none). An own entry to a switched
-- category wins for gear; for other items only while nothing shared is filed.
function CategoryManager:GetAssignment(itemID, owner)
    local db = EllesmereUIDB
    if not db then return nil end
    local shared = db.bagItemAssignments
    local key = shared and shared[itemID]
    local set = db.bagCategoriesPerCharacter
    if not set or key == self.JUNK_KEY then return key end
    local own = OwnAssignments(nil, owner)
    local mine = own and own[itemID]
    if mine and set[mine] and (key == nil or IsGear(itemID)) then return mine end
    return key
end

-- The itemIDs assigned to one category on this character, as a new list (a
-- switched category: from this character's entries and the shared ones).
function CategoryManager:AssignedItems(categoryKey)
    local out = {}
    local own = self:IsCategoryPerCharacter(categoryKey) and OwnAssignments() or _emptyP
    for itemID, key in pairs(own) do
        if key == categoryKey and self:GetAssignment(itemID) == key then out[#out + 1] = itemID end
    end
    for itemID, key in pairs(EllesmereUIDB and EllesmereUIDB.bagItemAssignments or _emptyP) do
        if key == categoryKey and own[itemID] ~= key and self:GetAssignment(itemID) == key then out[#out + 1] = itemID end
    end
    return out
end

-- Drops every assignment to one category, every character's included, and
-- its per-character switch.
function CategoryManager:DropAssignments(categoryKey)
    local shared = EllesmereUIDB and EllesmereUIDB.bagItemAssignments
    if shared then
        for itemID, key in pairs(shared) do
            if key == categoryKey then shared[itemID] = nil end
        end
    end
    for charKey, own in pairs(EUI.CharFieldMap("bagItemAssign")) do
        for itemID, key in pairs(own) do
            if key == categoryKey then own[itemID] = nil end
        end
        if next(own) == nil then EUI.ForgetCharField(charKey, "bagItemAssign") end
    end
    local set = PerCharSet()
    if set then
        set[categoryKey] = nil
        if next(set) == nil then EllesmereUIDB.bagCategoriesPerCharacter = nil end
    end
end

-- Switches a category between shared and per-character gear. Both ways, the
-- characters' entries for it first fill in the shared table where nothing
-- shared is filed (FoldRoster); switching off moves this character's gear
-- there before, overwriting. On: then its shared gear (Junk marks remembering
-- it included) goes to every character's table, so nothing visible changes.
function CategoryManager:SetCategoryPerCharacter(categoryKey, on)
    if not categoryKey or categoryKey == self.JUNK_KEY then return end
    if not EllesmereUIDB then EllesmereUIDB = {} end
    local db = EllesmereUIDB
    local set = db.bagCategoriesPerCharacter
    if on then
        if set and set[categoryKey] then return end
        FoldRoster(categoryKey, self.JUNK_KEY)
        if not set then set = {}; db.bagCategoriesPerCharacter = set end
        set[categoryKey] = true
        -- an export never carries a switch without the assignments it governs
        local shared = db.bagItemAssignments
        if not shared then shared = {}; db.bagItemAssignments = shared end
        local items = {}
        local prev = db.bagJunkPrev
        for itemID, key in pairs(shared) do
            if key == self.JUNK_KEY and prev and prev[itemID] == categoryKey then
                if IsGear(itemID) then
                    -- the copies hold the category to come back to
                    items[itemID] = true
                    prev[itemID] = nil
                end
            elseif key == categoryKey and IsGear(itemID) then
                items[itemID] = true
            end
        end
        if next(items) then
            EUI.CharData("bagItemAssign", true)
            for _, c in pairs(EUI.Chars() or _emptyP) do
                if type(c) == "table" then
                    local own = c.bagItemAssign
                    if type(own) ~= "table" then own = {}; c.bagItemAssign = own end
                    for itemID in pairs(items) do
                        local mine = own[itemID]
                        if not (mine and set[mine]) then own[itemID] = categoryKey end
                    end
                end
            end
            for itemID in pairs(items) do
                if shared[itemID] == categoryKey then shared[itemID] = nil end
            end
        end
    elseif set and set[categoryKey] then
        set[categoryKey] = nil
        if next(set) == nil then db.bagCategoriesPerCharacter = nil end
        local own = OwnAssignments()
        for itemID, key in pairs(own or _emptyP) do
            if key == categoryKey and IsGear(itemID) then
                local shared = db.bagItemAssignments
                if not shared then shared = {}; db.bagItemAssignments = shared end
                if shared[itemID] == self.JUNK_KEY then
                    SetJunkPrev(itemID, key)
                else
                    shared[itemID] = key
                end
                own[itemID] = nil
            end
        end
        FoldRoster(categoryKey, self.JUNK_KEY)
    end
end

-- Assign an itemID to a category. Pass nil to unassign. Every route that marks
-- an item as junk (the coin, a drop on the Junk row, its "+") comes through
-- here, so each remembers the item's category and reports the mark
-- (OnJunkChanged); filing a marked item anywhere else ends the mark.
function CategoryManager:AssignItem(itemID, categoryKey)
    if not itemID then return end
    if categoryKey == nil then return self:UnassignItem(itemID) end
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.bagItemAssignments then EllesmereUIDB.bagItemAssignments = {} end
    local assignments = EllesmereUIDB.bagItemAssignments
    local current = assignments[itemID]
    if categoryKey ~= self.JUNK_KEY and self:IsCategoryPerCharacter(categoryKey) and IsGear(itemID) then
        local own = OwnAssignments(true)
        if not own then return end
        own[itemID] = categoryKey
        -- ends a Junk mark; the others get back the shared category it remembers
        if current == self.JUNK_KEY then
            local prev = EllesmereUIDB.bagJunkPrev
            local back = prev and prev[itemID]
            if back and (self:IsCategoryPerCharacter(back) or not HasCategory(self, back)) then back = nil end
            assignments[itemID] = back
            SetJunkPrev(itemID, nil)
            self:OnJunkChanged()
        end
        return
    end
    -- A Junk mark remembers the shared category, else the one this character
    -- reads from its own entry (its gear keeps that entry to come back to).
    local was = current
    if was == nil and categoryKey == self.JUNK_KEY then was = self:GetAssignment(itemID) end
    -- A shared category ends this character's own entry; a Junk mark keeps
    -- its gear entry to come back to.
    local own = OwnAssignments()
    if own and own[itemID] and (categoryKey ~= self.JUNK_KEY or not IsGear(itemID)) then
        DropOwn(_myGuid, own, itemID)
    end
    if categoryKey == self.JUNK_KEY then
        if current ~= self.JUNK_KEY then SetJunkPrev(itemID, was) end
    elseif current == self.JUNK_KEY then
        SetJunkPrev(itemID, nil)
    end
    assignments[itemID] = categoryKey
    if (current == self.JUNK_KEY) ~= (categoryKey == self.JUNK_KEY) then self:OnJunkChanged() end
end

-- Unassign an itemID (returns to auto-classification, or to its shared
-- category when this character's per-character gear entry goes). Unmarking a
-- junk item files it back in the category it was marked from, while that
-- category still exists (a Bags reset or a profile without it leaves the item
-- unfiled; a switched category takes gear back on its own entries only).
function CategoryManager:UnassignItem(itemID)
    if not itemID then return end
    local assignments = EllesmereUIDB and EllesmereUIDB.bagItemAssignments
    local current = assignments and assignments[itemID]
    local own = OwnAssignments()
    local mine = own and own[itemID]
    if mine then
        local gear = IsGear(itemID)
        if current ~= self.JUNK_KEY or not gear then DropOwn(_myGuid, own, itemID) end
        if gear and current ~= self.JUNK_KEY and current ~= mine and self:IsCategoryPerCharacter(mine) then return end
    end
    if not assignments then return end
    local wasJunk = current == self.JUNK_KEY
    local back
    if wasJunk then
        local prev = EllesmereUIDB.bagJunkPrev
        back = prev and prev[itemID]
        if back then
            if not HasCategory(self, back) or (self:IsCategoryPerCharacter(back) and IsGear(itemID)) then back = nil end
        end
    end
    SetJunkPrev(itemID, nil)
    assignments[itemID] = back
    if wasJunk then self:OnJunkChanged() end
end

-- Check if a category can accept item assignments (drag targets).
-- Excludes Pinned, Recent, Reagent Bag and Special Bags (physical bags, not logical).
function CategoryManager:CanAssignToCategory(catIndex)
    local cats = self:GetCategories()
    local cat = cats[catIndex]
    if not cat then return false end
    if cat.isPinned or cat.isRecent or cat.isReagentBag or cat.isSpecialBag or cat.isKeyring then return false end
    if cat.isEquipSet then return false end  -- membership comes from the set itself
    if cat.isVirtual then return false end   -- ... or from its provider
    return true
end

-------------------------------------------------------------------------------
--  Junk Marker: a mark is an assignment to the Junk category's _defaultName
--  (rename-proof). The badge, Sell Junk and mark mode all ask IsJunk.
-------------------------------------------------------------------------------
CategoryManager.JUNK_KEY = "Junk"

-- Junk Items in Extras switches the whole Junk Marker
function CategoryManager:IsJunkMarkerEnabled()
    return BP().bagShowJunkIcon ~= false
end

-- Marked, or grey and not filed in another category (a grey quest item files as
-- a quest item, so it is never junk unmarked), nor on Junk's Blacklist. quality and owner are optional
-- (owner as in ClassifyItem).
-- Bumped by every write of a filing input no other CategoryManager method
-- sees (the customization panel's rules and blacklists, Hide on This
-- Character, a duplicated or removed category's copies): the offline views'
-- classify memo keys on it (DisabledKey, EllesmereUIBags_OfflineView.lua)
CategoryManager.filingRev = 0
function CategoryManager:FilingChanged() self.filingRev = self.filingRev + 1 end

-- On Junk's Blacklist (the customization panel): never junk unmarked, and the
-- greys seller (Auto Sell Junk with the Junk Marker off) skips it too
function CategoryManager:IsJunkBlocked(itemID)
    local blk = BP().bagCategoryBlock
    blk = blk and blk[self.JUNK_KEY]
    return blk ~= nil and blk[itemID] == true
end

function CategoryManager:IsJunk(itemID, quality, owner)
    if not self:IsJunkMarkerEnabled() or not itemID then return false end
    if ns.IsItemProtected(itemID) then return false end  -- never sold (EllesmereUIBags_Protect.lua)
    local assigned = self:GetAssignment(itemID, owner)
    if assigned == self.JUNK_KEY then return true end
    if assigned then return false end  -- filed into some other category
    if self:IsJunkBlocked(itemID) then return false end
    if quality == nil then quality = select(3, C_Item.GetItemInfo(itemID)) end
    return quality == 0 and select(6, GetItemInfoInstant(itemID)) ~= IC_QUEST
end

-- Flips an item's mark (a grey item stays junk unmarked). Marking remembers the
-- category the item was filed in, and unmarking files it back there (both in
-- AssignItem / UnassignItem, so every other route does the same).
function CategoryManager:ToggleJunk(itemID)
    if not itemID then return end
    local assignments = EllesmereUIDB and EllesmereUIDB.bagItemAssignments
    if assignments and assignments[itemID] == self.JUNK_KEY then
        self:UnassignItem(itemID)
    else
        self:AssignItem(itemID, self.JUNK_KEY)
    end
end

-- A mark came or went, or the Junk Marker was switched. WoW Forever's Junk
-- Items window (Forever Essentials) lists marked items, so it picks its list
-- again; that costs nothing while the window is inactive, and the window
-- exists on no other client.
function CategoryManager:OnJunkChanged()
    local junkItems = EUI._JunkItems
    if junkItems then junkItems.Refresh() end
end

-- Equipment sets changed (created/renamed/deleted): drop the cached list so the
-- next GetCategories rebuilds split-mode categories from the current sets.
function CategoryManager:OnEquipmentSetsChanged()
    self._categories = nil
    self._setCatsRetried = nil
    ns.Rules.Bump("sets")
end

-- Split mode: do the set categories fold into Item Set Gear's section in win (By Set, Nested)?
function CategoryManager:FoldSetChildren(win)
    return win:Cfg("bagSplitSetGearBySet") == true and win:Cfg("bagSetSectionsSeparate") ~= true
end

-------------------------------------------------------------------------------
--  Virtual categories (public API for other addons)
--  Runtime-only categories filled by a callback. They sit after every saved
--  category and after Junk, and nothing about them is ever written to the
--  saved variables: a provider that goes away leaves no trace. They cannot be
--  renamed, moved, grouped, hidden or assigned to.
--    def.name      shown name
--    def.icon      file ID, path or atlas (default: the question mark)
--    def.isAtlas   true when def.icon is an atlas
--    def.order     virtual categories sort by this, then by id (default 0)
--    def.classify  function(itemLink, itemID, bag, slot, quality) -> true to
--                  claim the item. bag and slot are nil for another character's
--                  items; quality may be nil. The first claim by order wins.
--  Filed and marked items, junk (grey items while the Junk Marker is on), and
--  items in separate reagent or special bag categories skip providers. A
--  change repaints the bags once, on the next frame. A provider cannot register,
--  unregister or ask for a repaint from inside its own classify call.
-------------------------------------------------------------------------------
-- One repaint for every change made in a frame: a request shows a hidden frame
-- whose next update hides it, then repaints the bags and an open bank. bagsOnly:
-- the request is a view's, which the bank never shows; the bank is repainted
-- when any request of the frame asked for it.
local _repaint
local function QueueRepaint(bagsOnly)
    if not _repaint then
        _repaint = ns.CreateFrame("Frame")
        _repaint:SetScript("OnUpdate", ns.WinScript(function(self)
            self:Hide()
            local bank = self._bank
            self._bank = nil
            local bags = _G.EUI_Bags
            if bags and bags.RefreshInventory then bags:RefreshInventory() end
            if bank and ns.RefreshOpenBank then ns.RefreshOpenBank() end
        end))
    end
    if not bagsOnly then _repaint._bank = true end
    _repaint:Show()
end

-- The list changed (a virtual category, or set categories the list missed):
-- rebuild it now (the open view re-resolves by key), repaint next.
local function CategoryListChanged(self)
    local bags = _G.EUI_Bags
    if bags and bags.InvalidateSetCategories then
        bags.InvalidateSetCategories()
    else
        self:OnEquipmentSetsChanged()
    end
    QueueRepaint()
end

-- A set with no category of its own: the list was built before the sets loaded
-- (at login). Rebuild next frame, once until the set list changes again (the
-- flag goes after the rebuild, whose OnEquipmentSetsChanged clears it).
local _setCatsFix
QueueSetCategoryRebuild = function(mgr)
    if mgr._setCatsRetried then return end
    if not _setCatsFix then
        _setCatsFix = ns.CreateFrame("Frame")
        _setCatsFix:SetScript("OnUpdate", ns.WinScript(function(self)
            self:Hide()
            CategoryListChanged(mgr)
            mgr._setCatsRetried = true
        end))
    end
    _setCatsFix:Show()
end

local function VirtualBefore(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.id < b.id
end

-- Registering an id again replaces it. Returns true when registered.
function CategoryManager:RegisterVirtualCategory(id, def)
    if _asking then return false end
    if type(id) ~= "string" or id == "" then return false end
    if type(def) ~= "table" or type(def.classify) ~= "function" then return false end
    _virtual = _virtual or {}
    for i, rec in ipairs(_virtual) do
        if rec.id == id then table.remove(_virtual, i); break end
    end
    _virtual[#_virtual + 1] = {
        id       = id,
        name     = type(def.name) == "string" and def.name ~= "" and def.name or id,
        icon     = def.icon or 134400,
        isAtlas  = def.isAtlas and true or nil,
        order    = tonumber(def.order) or 0,
        classify = def.classify,
    }
    table.sort(_virtual, VirtualBefore)
    CategoryListChanged(self)
    return true
end

-- Returns true when the id was registered.
function CategoryManager:UnregisterVirtualCategory(id)
    if not _virtual or _asking then return false end
    for i, rec in ipairs(_virtual) do
        if rec.id == id then
            table.remove(_virtual, i)
            if #_virtual == 0 then _virtual = nil end
            CategoryListChanged(self)
            return true
        end
    end
    return false
end

-- A provider's answers changed (its data loaded, its rules changed): classify again.
function CategoryManager:RefreshVirtualCategories()
    if not _virtual or _asking then return end
    QueueRepaint()
end

do
    -- Live windows refile loaded items themselves (W.dataPending); an offline view has only this signal
    function ns.RulesRepaintWanted(reason)
        if reason ~= "data" then return true end
        for _, w in pairs(ns.Windows or {}) do
            if w.source and not w.source:Live() then return true end
        end
        return false
    end

    function CategoryManager:OnRulesChanged(reason)
        if not self._hasRuleCats or not ns.RulesRepaintWanted(reason) then return end
        -- a field search repaints both windows itself (EUI_Bags_Slots.lua)
        if ns.SearchRule and ns.SearchRule() then return end
        if InCombatLockdown() then
            ns.CombatQueue.Defer("bagsRulesRepaint", QueueRepaint)
            return
        end
        QueueRepaint()
    end

    -- Empty text clears the rule; so does a built-in's default text. Returns ok, err (the compile error).
    function CategoryManager:SetCategoryRule(key, text)
        local _, cat = self:IndexOf(key)
        if not cat or not (cat.isUserCreated or cat.defaultRule) or (text ~= nil and type(text) ~= "string") then
            return false
        end
        if text == nil or not text:find("%S") or text:match("^%s*(.-)%s*$") == cat.defaultRule then
            cat.rule, cat.gv, cat._rule = nil, nil, nil
        else
            local Rules = ns.Rules
            local ok, rule, err = pcall(Rules.Compile, text, Rules.GRAMMAR)
            if not ok then return false, rule end
            if not rule then return false, err end
            local stored = ns.RuleCats.StoredText(self, text)
            if #stored > Rules.MAX_LEN then
                return false, { pos = #text + 1, len = 0, code = "too_long" }
            end
            if stored ~= text then rule = Rules.Compile(stored, Rules.GRAMMAR) or rule end
            cat.rule, cat.gv, cat._rule = stored, Rules.GRAMMAR, rule
        end
        self._walk = nil
        self:SaveState()
        QueueRepaint()
        return true
    end

    -- Kept for the editor to fix; it compiles to nothing, so it never matches.
    function CategoryManager:SetInertRule(key, text, gv)
        local _, cat = self:IndexOf(key)
        if not cat or not cat.isUserCreated or type(text) ~= "string" then return false end
        cat.rule, cat.gv, cat._rule = text, tonumber(gv) or ns.Rules.GRAMMAR, nil
        self._walk = nil
        self:SaveState()
        return true
    end

    function CategoryManager:GetPriority(idx)
        local cat = self:GetCategories()[idx]
        if not cat then return nil end
        return cat.prio or ns.RuleCats.DefaultPrio(cat)
    end

    -- The set children share the Item Set Gear anchor's priority.
    function CategoryManager:SetCategoryPriority(key, prio)
        prio = self.SavedPrio(prio)
        local _, cat = self:IndexOf(key)
        if not prio or not ns.RuleCats.CanSetPriority(cat) then return false end
        local v = prio
        if not cat.isUserCreated and prio == ns.RuleCats.DefaultPrio(cat) then v = nil end
        cat.prio = v
        if cat.isSetGear then
            for _, c in ipairs(self:GetCategories()) do
                if c.isEquipSet then c.prio = v end
            end
        end
        self._walk = nil
        self:SaveState()
        QueueRepaint()
        return true
    end

    -- The items a category never takes: the panel's blacklist (profile bagCategoryBlock)
    function CategoryManager:BlockedSet(key)
        local blk = BP().bagCategoryBlock
        return blk and blk[key] or nil
    end

    local function BlockOne(self, key, itemID, on)
        local p = BP()
        local blk = p.bagCategoryBlock
        if on then
            if not blk then blk = {}; p.bagCategoryBlock = blk end
            blk[key] = blk[key] or {}
            blk[key][itemID] = true
            if self:GetAssignment(itemID) == key then self:UnassignItem(itemID) end
        elseif blk and blk[key] then
            blk[key][itemID] = nil
            if next(blk[key]) == nil then blk[key] = nil end
            if next(blk) == nil then p.bagCategoryBlock = nil end
        end
    end

    -- Items on or off a category's blacklist with one refile; ids is an item ID or a list of them
    function CategoryManager:SetBlocked(key, ids, on)
        if type(ids) == "number" then ids = { ids } elseif type(ids) ~= "table" then return false end
        local _, cat = self:IndexOf(key)
        if not cat or cat.isCatchAll or #ids == 0 then return false end
        for _, id in ipairs(ids) do
            if type(id) == "number" then BlockOne(self, key, id, on) end
        end
        self:FilingChanged()
        QueueRepaint()
        return true
    end
end

-------------------------------------------------------------------------------
--  Virtual views (public API for other addons)
--
--  A runtime-only entry in the sidebar's top list, next to All Items and
--  All Bags. While it is selected, the bags show the same items grouped
--  the provider's way, each item in one group. Nothing is saved. With no view
--  registered, each hook costs one nil check. A change repaints the bags once,
--  on the next frame. A provider cannot register, unregister or ask for a
--  repaint from inside its own classify call.
--
--    EUI_CategoryManager:RegisterVirtualView(id, def)   true, or false on bad arguments
--    EUI_CategoryManager:UnregisterVirtualView(id)      true when it was registered
--    EUI_CategoryManager:RefreshVirtualViews()          the answers changed: repaint
--                                                       (while a view is selected)
--
--    def.name       the entry's name
--    def.icon       file ID, path or atlas (default: the question mark)
--    def.isAtlas    true when def.icon is an atlas
--    def.order      views sort by this, then by id (default 0)
--    def.otherName  the group for items classify() leaves out (default "Other")
--    def.keepPinned true: EUI's Pinned Items section comes first, while Show
--                   Pinned Items is on. As in All Items, a pinned item shows
--                   there and in its group too, unless Hide Items in Their
--                   Categories is on. Default: off.
--    def.keepRecent true: EUI's Recent Items section comes next, while Show
--                   Recent Items is on. As in All Items, a recent item shows
--                   there and in its group too. Default: off.
--    def.groups     { { id = "sell", name = "Sell", order = 1 }, ... } shown by
--                   order, then id. A group with no items is not drawn.
--    def.classify   function(itemLink, itemID, bag, slot, quality) -> a group
--                   id, or nil / an unknown id for "Other".
--  Junk (grey and marked items while the Junk Marker is on: what Sell Junk
--  sells) is not offered to the provider: it shows in a Junk section of EUI's
--  own, last. An item whose link has not loaded is not offered either, and is
--  not drawn until it has.
--  The view covers the bags window. The bank and another character's bags
--  keep their own categories.
-------------------------------------------------------------------------------
local VIEW_FIRST = -10      -- selection numbers: -10, -11, ... (-4 to -9 stay free)
local _views                -- sorted by order, then id; nil while none
local _viewNumber = {}      -- id -> its selection number, kept for the session
local _nextViewNumber = VIEW_FIRST
local _viewAnswer

local function ViewBefore(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.id < b.id
end

-- The list changed: an open view that left gives way to the view the bags
-- open on; repaint the bags (their sidebar lists the views).
local function ViewsChanged(self)
    if ns.GetSelection and ns.SetSelection then
        local sel = ns.GetSelection()
        if sel and sel <= VIEW_FIRST and not self:GetViewByIndex(sel) then ns.SetSelection(ns.OpenBagViewIndex(), nil) end
    end
    QueueRepaint(true)
end

function CategoryManager:RegisterVirtualView(id, def)
    if _asking then return false end
    if type(id) ~= "string" or id == "" then return false end
    if type(def) ~= "table" or type(def.classify) ~= "function" then return false end
    local groups, pos = {}, {}
    if type(def.groups) == "table" then
        for _, g in ipairs(def.groups) do
            if type(g) == "table" and type(g.id) == "string" and g.id ~= "" and not pos[g.id] then
                pos[g.id] = true
                groups[#groups + 1] = {
                    id    = g.id,
                    name  = type(g.name) == "string" and g.name ~= "" and g.name or g.id,
                    order = tonumber(g.order) or 0,
                    -- the list view's collapse key (kept for the session): by the
                    -- group's id, so a new group order moves no collapsed state
                    key   = "Virtual:view:" .. id .. ":g:" .. g.id,
                }
            end
        end
    end
    table.sort(groups, ViewBefore)
    for i, g in ipairs(groups) do pos[g.id] = i end
    local number = _viewNumber[id]
    if not number then
        number = _nextViewNumber
        _nextViewNumber = number - 1
        _viewNumber[id] = number
    end
    _views = _views or {}
    for i, rec in ipairs(_views) do
        if rec.id == id then table.remove(_views, i); break end
    end
    _views[#_views + 1] = {
        id        = id,
        idx       = number,
        name      = type(def.name) == "string" and def.name ~= "" and def.name or id,
        icon      = def.icon or 134400,
        isAtlas   = def.isAtlas and true or nil,
        order     = tonumber(def.order) or 0,
        otherName = type(def.otherName) == "string" and def.otherName ~= "" and def.otherName
                    or EllesmereUI.L("Other"),
        otherKey  = "Virtual:view:" .. id .. ":other",
        keepPinned = def.keepPinned == true or nil,
        keepRecent = def.keepRecent == true or nil,
        groups    = groups,
        pos       = pos,
        classify  = def.classify,
    }
    table.sort(_views, ViewBefore)
    ViewsChanged(self)
    return true
end

-- Returns true when the id was registered.
function CategoryManager:UnregisterVirtualView(id)
    if not _views or _asking then return false end
    for i, rec in ipairs(_views) do
        if rec.id == id then
            table.remove(_views, i)
            if #_views == 0 then _views = nil end
            ViewsChanged(self)
            return true
        end
    end
    return false
end

-- A provider's answers changed (its data loaded, its rules changed): classify
-- again. Only a selected view shows them, so nothing repaints while none is.
function CategoryManager:RefreshVirtualViews()
    if not _views or _asking then return end
    local sel = ns.GetSelection and ns.GetSelection()
    if sel and sel <= VIEW_FIRST then QueueRepaint(true) end
end

-- The registered views in order (nil while none): the sidebar lists them.
function CategoryManager:GetViews()
    return _views
end

-- The view behind a selection number (nil for All Items, All Bags, a category...).
function CategoryManager:GetViewByIndex(idx)
    if not _views or not idx or idx > VIEW_FIRST then return nil end
    for _, rec in ipairs(_views) do
        if rec.idx == idx then return rec end
    end
    return nil
end

local function AskView(classify, ...)
    _viewAnswer = classify(...)
end

-- The group an item files in: its position in view.groups, or 0 for "Other".
-- A provider that errors is reported and counts as "Other".
function CategoryManager:ClassifyView(view, itemLink, itemID, bag, slot, quality)
    _viewAnswer = nil
    _asking = true
    securecallfunction(AskView, view.classify, itemLink, itemID, bag, slot, quality)
    _asking = false
    local answer = _viewAnswer
    _viewAnswer = nil
    return type(answer) == "string" and view.pos[answer] or 0
end

-------------------------------------------------------------------------------
--  Global accessor
-------------------------------------------------------------------------------
if not _G.EUI_CategoryManager then
    _G.EUI_CategoryManager = CategoryManager
end

CategoryManager:InitCategories()
