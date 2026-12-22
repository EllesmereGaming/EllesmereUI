if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Categories.lua
--  Category system based on Enum.ItemClass numeric IDs (locale-safe).
--  Categories are hardcoded definitions. Users can rename, reorder, group,
--  turn off and change the icon of them via sidebar context menus. Type rules
--  are not customizable.
-------------------------------------------------------------------------------

local CategoryManager = {}
-- Profile access helper (DB created in EUI_Bags_Options.lua, loaded first per TOC)
local EUI = EllesmereUI
local ns = select(2, ...)
-- Nothing is protected until EllesmereUIBags_Protect.lua (later in the TOC)
-- puts its own in place.
ns.IsItemProtected = ns.IsItemProtected or function() return false end
local GetItemInfoInstant = C_Item.GetItemInfoInstant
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
local DEFAULT_CATEGORIES = {
    { name = "Pinned Items",       types = {}, isPinned = true, noGroup = true, noMove = true, icon = "friendslist-recentallies-Pin-yellow", isAtlas = true },
    { name = "Recent Items",       types = {}, isRecent = true, noGroup = true, noMove = true, icon = "auctionhouse-icon-clock", isAtlas = true },
    { name = "Reagent Bag",        types = {}, isReagentBag = true, noGroup = true, icon = 3622222 },
    { name = "Item Set Gear",      types = { IC_ARMOR, IC_WEAPON }, isSetGear = true, icon = 4871338 },
    { name = "Quest Items",        types = { IC_QUEST },                     icon = "Crosshair_Quest_64", isAtlas = true },
    { name = "Weapons / Trinkets", types = { IC_WEAPON }, equipSlots = { "INVTYPE_TRINKET" }, icon = 3751725 },
    { name = "Armor",              types = { IC_ARMOR }, excludeEquipSlots = { "INVTYPE_TRINKET" }, icon = 4382688 },
    { name = "Consumables",        types = { IC_CONSUMABLE },                icon = 7548911 },
    { name = "Trade Goods",        types = { IC_TRADESKILL, IC_REAGENT },    icon = 132996 },
    { name = "Gear Enhancements",  types = { IC_GEM, IC_ITEM_ENHANCE },     icon = 7549094 },
    { name = "Professions",        types = { IC_PROFESSION, IC_RECIPE },     icon = 7548925 },
    { name = "Housing",            types = { IC_HOUSING },                   icon = 7726459 },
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
    -- What the special bags hold (quivers, ammo pouches, soul, herb and
    -- enchanting bags; ns.SpecialBags). Appended last (only Junk follows), also
    -- in a profile with a saved category order: no saved category's index moves
    -- (bagVisualOrder).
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

-- Junk: always the last category (InitCategories puts it there, and drags and
-- moves never pass it), so turning the Junk Marker on or off never shifts
-- another category's index (bagVisualOrder is index-keyed). No types: grey items
-- and marks are its members. Its icon is the game's coin, as is the item badge
-- (only the header button draws our own coin art).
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

-------------------------------------------------------------------------------
--  Init
--  Builds the runtime category list from hardcoded defaults + saved user state
--  (renames, reorder, grouping). Saved state keyed by default name.
-------------------------------------------------------------------------------
function CategoryManager:InitCategories()
    -- The category list is a DERIVATION of db.profile, cached in _categories
    -- and read BACK by SaveState. In a standalone build every file executes
    -- before the SavedVariables load, so an early build necessarily sees
    -- defaults and BP()'s empty-table fallback hides that. Record whether this
    -- build saw a trustworthy profile; GetCategories re-runs until one did.
    -- Missing framework counts as NOT ready, so the answer can only improve.
    local Lite = EllesmereUI and EllesmereUI.Lite
    self._builtReady = (Lite and Lite.IsDBReady and Lite.IsDBReady()) or false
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
                    -- Last: no saved category's index moves (bagVisualOrder is
                    -- keyed by index)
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
                local ucState = userState[uc.key]
                local ucIcon = uc.icon or 134400
                local ucIsAtlas = IconIsAtlas(ucIcon)
                cats[#cats + 1] = {
                    _defaultName  = uc.key,
                    name          = (ucState and ucState.rename) or uc.name,
                    types         = {},
                    icon          = ucIcon,
                    isAtlas       = ucIsAtlas or nil,
                    isUserCreated = true,
                    groupName     = ucState and ucState.groupName,
                    groupNameCustom = ucState and ucState.groupNameCustom,
                }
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
            cats[#cats + 1] = {
                _defaultName      = def.name,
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
            }
            -- Split mode: append one child category per equipment set right after
            -- the "Item Set Gear" anchor. Runtime-only -- SaveState skips them, so
            -- per-character set names never reach the shared profile; the sidebar
            -- renders them nested one level under the anchor, wherever it sits.
            if def.isSetGear and BP().bagSplitSetGearBySet then
                local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
                if setIDs then
                    local anchor = cats[#cats]
                    local sets = {}
                    for _, setID in ipairs(setIDs) do
                        local sname, sicon = C_EquipmentSet.GetEquipmentSetInfo(setID)
                        if sname then sets[#sets + 1] = { id = setID, name = sname, icon = sicon } end
                    end
                    table.sort(sets, function(a, b) return a.name < b.name end)
                    for _, s in ipairs(sets) do
                        cats[#cats + 1] = {
                            _defaultName = "EquipSet:" .. s.id,
                            name         = s.name,
                            types        = def.types,
                            icon         = s.icon or def.icon,
                            isSetGear    = true,   -- keeps gear sorting/type-walk exclusion
                            isEquipSet   = true,
                            equipSetID   = s.id,
                            setAnchor    = anchor,  -- a set has no menu: its Group by settings are the anchor's
                            noGroup      = true,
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
                local ucState = userState[uc.key]
                local ucIcon = uc.icon or 134400
                local ucIsAtlas = IconIsAtlas(ucIcon)
                table.insert(cats, catchIdx, {
                    _defaultName  = uc.key,
                    name          = (ucState and ucState.rename) or uc.name,
                    types         = {},
                    icon          = ucIcon,
                    isAtlas       = ucIsAtlas or nil,
                    isUserCreated = true,
                    groupName     = ucState and ucState.groupName,
                    groupNameCustom = ucState and ucState.groupNameCustom,
                })
                catchIdx = catchIdx + 1
            end
        end
    end

    -- Virtual categories come last, after Junk: no saved index moves.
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

    -- setID -> category index, for split-mode classification. The same pass
    -- notes whether any category carries a fixed item list, so ClassifyItem
    -- skips that scan entirely when none does (every retail category).
    local setCatIdx = {}
    local hasItemIDs = false
    for i, cat in ipairs(cats) do
        if cat.equipSetID then setCatIdx[cat.equipSetID] = i end
        if cat.itemIDs then hasItemIDs = true end
    end
    self._setCatIdxBySetID = setCatIdx
    self._hasItemIDCats = hasItemIDs

    -- Clean up legacy DB keys
    EllesmereUIDB.bagCategoryDefs = nil
    EllesmereUIDB.categoryItems = nil
    EllesmereUIDB.categoryPositions = nil
    EllesmereUIDB.categoryColumns = nil
end

-- Save user state (renames, grouping) and order back to DB
function CategoryManager:SaveState()
    -- Never write a snapshot built before the SavedVariables merged. This is
    -- the destructive half of the bug: the category list is cached and then
    -- written straight back, so a cache built from the pre-SavedVariables
    -- orphan profile does not merely display defaults, it stamps them over
    -- the user's real categories on the very next save.
    local Lite = EllesmereUI and EllesmereUI.Lite
    if Lite and Lite.IsDBReady and not Lite.IsDBReady() then return end
    local cats = self._categories
    if not cats then return end

    local userState = {}
    local userOrder = {}
    local sawJunk = false
    for _, cat in ipairs(cats) do
        if cat.isJunk then sawJunk = true end
        if cat.isEquipSet or cat.isVirtual then
            -- Runtime-only: children of the "Item Set Gear" anchor and virtual
            -- categories are never persisted; InitCategories re-appends them
            -- each rebuild.
            -- (skip)
        else
            userOrder[#userOrder + 1] = cat._defaultName
            local hasState = false
            local entry = {}
            -- Compare against the LOCALIZED default name. cat.name is the localized
            -- display string (state.rename or L(_defaultName)) while _defaultName is the
            -- English identity key. On a non-English client a plain inequality would see
            -- every untouched default category as "renamed" and freeze its localized name
            -- into the DB, so only treat it as a rename when it differs from the locale default.
            if cat.name ~= EllesmereUI.L(cat._defaultName) then
                entry.rename = cat.name
                hasState = true
            end
            if cat.groupName then
                entry.groupName = cat.groupName
                hasState = true
            elseif cat.defaultGroupName then
                entry.groupName = false
                hasState = true
            end
            if cat.groupNameCustom then
                entry.groupNameCustom = cat.groupNameCustom
                hasState = true
            end
            -- A default category's picked icon, while it is not its own (a
            -- user-created category keeps its icon in bagUserCategories)
            if cat.builtinIcon ~= nil and cat.icon ~= nil and cat.icon ~= cat.builtinIcon then
                entry.icon = cat.icon
                hasState = true
            end
            if hasState then
                userState[cat._defaultName] = entry
            end
        end
    end
    -- Junk is out of the list while the Junk Marker is off: keep its saved rename
    if not sawJunk then
        local old = BP().bagCategoryState
        if old and old[self.JUNK_KEY] then userState[self.JUNK_KEY] = old[self.JUNK_KEY] end
    end
    BP().bagCategoryState = userState
    BP().bagCategoryOrder = userOrder

    -- Rebuild user-created categories list from runtime state
    local ucList = {}
    for _, cat in ipairs(cats) do
        if cat.isUserCreated then
            ucList[#ucList + 1] = { key = cat._defaultName, name = cat._defaultName, icon = cat.icon }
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
    if not self._categories or not self._builtReady then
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
-- WoW Forever: itemID -> setID of the sets' items, refilled each pass
local _foreverSetItems = {}

-- When the lookup was last built (frame time) and whether it took the names:
-- the bank's label pass reuses a build its own refresh made this frame.
local _setGearBuiltAt, _setGearBuiltNames = nil, false

local function BuildSetGearLookup()
    wipe(_setGearLookup)
    wipe(_setNames)
    -- Names only feed the on-item label; skip the API calls when it's off
    local wantNames = BP().bagShowSetGearName == true
    _setGearBuiltAt, _setGearBuiltNames = GetTime(), wantNames
    local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
    if not setIDs then return end
    -- WoW Forever crashes the client inside GetItemLocations for some sets:
    -- there the sets' item IDs are matched against the container slots instead.
    local foreverItems = EllesmereUI.IS_FOREVER and _foreverSetItems
    if foreverItems then wipe(foreverItems) end
    for _, setID in ipairs(setIDs) do
        if wantNames then
            _setNames[setID] = C_EquipmentSet.GetEquipmentSetInfo(setID)
        end
        local locs = not foreverItems and C_EquipmentSet.GetItemLocations(setID)
        local ids = foreverItems and C_EquipmentSet.GetItemIDs(setID)
        if ids then
            for _, itemID in pairs(ids) do
                if type(itemID) == "number" and itemID > 0 and not foreverItems[itemID] then
                    foreverItems[itemID] = setID
                end
            end
        end
        if locs then
            for _, loc in pairs(locs) do
                if loc and loc ~= 0 and loc ~= 1 and loc ~= -1 then
                    local data = EquipmentManager_GetLocationData(loc)
                    if data.isBags then
                        local key = data.bag * 1000 + data.slot
                        if not _setGearLookup[key] then _setGearLookup[key] = setID end
                    end
                end
            end
        end
    end
    if foreverItems and next(foreverItems) and Enum.BagIndex then
        -- Every container the client knows (bags, bank, keyring); a closed bank reads empty.
        for _, bag in pairs(Enum.BagIndex) do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local setID = foreverItems[C_Container.GetContainerItemID(bag, slot) or 0]
                if setID then _setGearLookup[bag * 1000 + slot] = setID end
            end
        end
    end
end

-- Sell Junk's equipment set check: the lookup, rebuilt now
function CategoryManager:GetSetGearLookup()
    BuildSetGearLookup()
    return _setGearLookup
end

-- Bank buttons' set name label: none while off; else the lookup, reusing one
-- built this frame with the names (the bank's own classifying pass builds it
-- right before, once per category run), else built once for this refresh.
function CategoryManager:PrepareSetNames()
    if BP().bagShowSetGearName ~= true then return false end
    if not (_setGearBuiltNames and _setGearBuiltAt == GetTime()) then BuildSetGearLookup() end
    return true
end

function CategoryManager:GetSetNameAt(bag, slot)
    local sid = _setGearLookup[bag * 1000 + slot]
    return sid and _setNames[sid] or nil
end

-- Manual overrides: itemID -> classID
local ITEM_TYPE_OVERRIDES = {
    [180653] = IC_MISC,
}

-- WoW Forever's special bags (ns.SpecialBags) for the running ClassifyAll pass
local _classifySpecial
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

-- a rule's names ({ text, how }, any case): how "starts", "ends", "exact"
-- (the whole name) or nil (contains)
local function NameHit(lname, n)
    local t = n.text:lower()
    if n.how == "starts" then return lname:sub(1, #t) == t end
    if n.how == "ends" then return t == "" or lname:sub(-#t) == t end
    if n.how == "exact" then return lname == t end
    return lname:find(t, 1, true) ~= nil
end
local function NamesMatch(names, every, lname)
    for _, n in ipairs(names) do
        if NameHit(lname, n) ~= (every == true) then return not every end
    end
    return every == true
end

-- an expansion condition's "current": the expansion the server runs now, so
-- it moves to the next one on its launch
local function CurrentExpansion()
    if GetServerExpansionLevel then return GetServerExpansionLevel() end
    return LE_EXPANSION_LEVEL_CURRENT
end
-- the same "current" for Group by Expansion (EUI_Bags_Data.lua, the bank's)
ns.CurrentExpansion = CurrentExpansion

-- an item's expansion as a rule compares it: some clients and items mark
-- Classic 254 or 255 (as Nest by Expansion reads them), WoW Forever's current one
function ns.ItemExpansion(id)
    if id == 254 or id == 255 then return 0 end
    return id
end

-- whether an item is bound, and whether it is warbound (until equipped too).
-- loc: its location, when it has one
function ns.ItemBinding(bindType, loc, link)
    local bound = loc and C_Item.IsBound and C_Item.IsBound(loc)
    -- Some warbound items report bind type 1 and carry an account-bind flag instead.
    local warbound = bindType == 7 or bindType == 8 or bindType == 9
        or (bindType == 1 and C_Item.IsItemBindToAccount(link))
        or (loc and not bound and C_Item.IsBoundToAccountUntilEquip and C_Item.IsBoundToAccountUntilEquip(loc))
    return bound, warbound
end

-- one rule (a condition group): every one set must hold: ilvlMin / ilvlMax
-- (gear only), quality (set of qualities), bind ("boe": not bound yet,
-- "warbound"), expansion (or "current"), classID with subClassID, names (any of them, or
-- every one with namesAll), name (the older single contains)
local ruleLoc = ItemLocation and ItemLocation:CreateEmpty()
local function RuleMatch(r, itemLink, bag, slot, quality)
    if r.quality then
        if quality == nil then quality = select(3, C_Item.GetItemInfo(itemLink)) end
        if not (quality and r.quality[quality]) then return false end
    end
    if r.classID then
        local _, _, _, _, _, classID, subClassID = GetItemInfoInstant(itemLink)
        if classID ~= r.classID or (r.subClassID and subClassID ~= r.subClassID) then return false end
    end
    local at = ruleLoc and bag and slot
    if at then ruleLoc:SetBagAndSlot(bag, slot) end
    if r.ilvlMin or r.ilvlMax then
        if not C_Item.IsEquippableItem(itemLink) then return false end
        local lvl = at and C_Item.DoesItemExist(ruleLoc) and C_Item.GetCurrentItemLevel(ruleLoc)
        lvl = lvl or C_Item.GetDetailedItemLevelInfo(itemLink)
        if not lvl or (r.ilvlMin and lvl < r.ilvlMin) or (r.ilvlMax and lvl > r.ilvlMax) then return false end
    end
    if r.name or r.names or r.bind or r.expansion then
        local name, _, _, _, _, _, _, _, _, _, _, _, _, bindType, expansion = C_Item.GetItemInfo(itemLink)
        if not name then return false end
        if r.name and not name:lower():find(r.name:lower(), 1, true) then return false end
        if r.names and r.names[1] and not NamesMatch(r.names, r.namesAll, name:lower()) then return false end
        local want = r.expansion
        if want == "current" then want = CurrentExpansion() end
        if want and ns.ItemExpansion(expansion) ~= want then return false end
        if r.bind then
            local bound, warbound = ns.ItemBinding(bindType, at and C_Item.DoesItemExist(ruleLoc) and ruleLoc, itemLink)
            if r.bind == "warbound" and not warbound then return false end
            if r.bind == "boe" and (bindType ~= 2 or bound or warbound) then return false end
        end
    end
    return true
end

-- whether a rule holds a condition (a subclass without its class, or an empty
-- quality or name list, is none: such a rule would match every item)
local function HasConditions(r)
    return r.ilvlMin ~= nil or r.ilvlMax ~= nil or (r.quality ~= nil and next(r.quality) ~= nil)
        or r.bind ~= nil or r.expansion ~= nil or r.classID ~= nil
        or r.name ~= nil or (r.names ~= nil and r.names[1] ~= nil)
end

-- a custom category's rule set (profile bagCategoryRuleSets: key -> set): all
-- (one rule), any and none (lists of rules). An item files here when it
-- matches all, one of any, and none of none; all or any must hold something.
-- A key with only the older bagCategoryRules (one rule) has it as its all
local legacySets = setmetatable({}, { __mode = "k" })
local function RuleSet(p, key)
    local sets = p.bagCategoryRuleSets
    local set = sets and sets[key]
    if set then return set end
    local r = p.bagCategoryRules
    r = r and r[key]
    if not (r and HasConditions(r)) then return nil end
    set = legacySets[r]
    if not set then
        set = { all = r }
        legacySets[r] = set
    end
    return set
end

-- true when the item matches, and the Match Any Of rule it matched (nil: none)
local function SetMatch(set, itemLink, bag, slot, quality)
    local held, anyHit = false, nil
    local all = set.all
    if all and HasConditions(all) then
        if not RuleMatch(all, itemLink, bag, slot, quality) then return false end
        held = true
    end
    if set.any then
        local some, hit = false, false
        for i, r in ipairs(set.any) do
            if HasConditions(r) then
                some = true
                if RuleMatch(r, itemLink, bag, slot, quality) then hit = i; break end
            end
        end
        if some and not hit then return false end
        held = held or some
        anyHit = hit or nil
    end
    if not held then return false end
    if set.none then
        for _, r in ipairs(set.none) do
            if HasConditions(r) and RuleMatch(r, itemLink, bag, slot, quality) then return false end
        end
    end
    return true, anyHit
end

-- whether an item matches a category's rule set, and the index of the Match
-- Any Of rule it matched (nil when it held by Must Match All alone)
function CategoryManager:RuleSetMatch(key, itemLink, bag, slot)
    local set = RuleSet(BP(), key)
    if not set then return false end
    return SetMatch(set, itemLink, bag, slot)
end

function CategoryManager:CurrentExpansion()
    return CurrentExpansion()
end

-- a category's rule set (nil: none), the older single rule as its all
function CategoryManager:RuleSet(key)
    return RuleSet(BP(), key)
end

-- Priority (profile bagCategoryPriority: key -> true; the panel's Advanced):
-- these get the first pick of an item, before any other category's rules. An
-- equipment set's category follows Item Set Gear; one turned off has none
local function First(self, pri, cat)
    return pri[(cat.setAnchor or cat)._defaultName] == true
        and not self:IsCategoryOff(cat, BP().bagDisabledCategories)
end

-- The built-in category an item belongs to, or nil for the catch-all.
-- pri: only the categories with Priority are asked
local function BuiltIn(self, cats, blk, itemLink, itemID, bag, slot, quality, pri)
    -- Fixed item lists (Forever camp items) win over item-class matching; the
    -- scan runs only while some category carries one (see InitCategories).
    if itemID and self._hasItemIDCats then
        for i, cat in ipairs(cats) do
            if cat.itemIDs and cat.itemIDs[itemID] and (not pri or First(self, pri, cat)) and not (blk and Blocked(blk, cat, itemID)) then return i end
        end
    end

    -- Check manual overrides first
    if itemID and ITEM_TYPE_OVERRIDES[itemID] then
        local overrideClassID = ITEM_TYPE_OVERRIDES[itemID]
        for i, cat in ipairs(cats) do
            if cat.types and (not pri or First(self, pri, cat)) and not (blk and Blocked(blk, cat, itemID)) then
                for _, t in ipairs(cat.types) do
                    if t == overrideClassID then return i end
                end
            end
        end
    end

    -- Check quest status via dedicated API (catches "begins a quest" items too)
    if bag and slot then
        local questInfo = C_Container.GetContainerItemQuestInfo(bag, slot)
        if questInfo and (questInfo.isQuestItem or questInfo.questID) then
            for i, cat in ipairs(cats) do
                if cat.types and (not pri or First(self, pri, cat)) and not (blk and Blocked(blk, cat, itemID)) then
                    for _, t in ipairs(cat.types) do
                        if t == IC_QUEST then return i end
                    end
                end
            end
        end
    end

    -- Grey items go to Junk (no index while the Junk Marker is off); explicit
    -- assignments and quest items are resolved above. Another category's Priority
    -- does not take them: Sell Junk sells them.
    if self._junkCatIdx and not (blk and Blocked(blk, cats[self._junkCatIdx], itemID)) then
        if quality == nil then quality = select(3, C_Item.GetItemInfo(itemLink)) end
        -- A protected grey is never sold, so it is not junk (EllesmereUIBags_Protect.lua).
        if quality == 0 and not ns.IsItemProtected(itemID) then
            return (not pri or First(self, pri, cats[self._junkCatIdx])) and self._junkCatIdx or nil
        end
    end

    -- Get classID + equip slot via GetItemInfoInstant (locale-safe numeric IDs)
    local _, _, _, equipSlot, _, classID = GetItemInfoInstant(itemLink)
    if not classID then
        -- Item data not available; the catch-all for now
        return nil
    end

    -- Equipment set gear check: if item is Armor/Weapon AND in an equipment set,
    -- route to its own set's category (split mode; first set wins for items in
    -- several) or the merged "Item Set Gear" category, before normal type matching
    if bag and slot and (classID == IC_ARMOR or classID == IC_WEAPON) then
        local setID = _setGearLookup[bag * 1000 + slot]
        if setID then
            local byID = self._setCatIdxBySetID
            local idx = byID and byID[setID]
            if idx and (not pri or First(self, pri, cats[idx])) and not (blk and Blocked(blk, cats[idx], itemID)) then return idx end
            if _splitPass then QueueSetCategoryRebuild(self) end
            for i, cat in ipairs(cats) do
                -- Anchor explicitly: children are isSetGear too, and cats order
                -- can put them first after the anchor is drag-reordered
                if cat.isSetGear and not cat.isEquipSet and (not pri or First(self, pri, cat)) and not (blk and Blocked(blk, cat, itemID)) then return i end
            end
        end
    end

    -- Walk categories and check if item classID + equip slot matches
    for i, cat in ipairs(cats) do
        if cat.types and #cat.types > 0 and not cat.isSetGear and (not pri or First(self, pri, cat)) and not (blk and Blocked(blk, cat, itemID)) then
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

            if typeMatch then return i end
        end
    end
    return nil
end

-- where a category stands in the list (an equipment set's: at Item Set Gear)
local function Place(cats, idx)
    local anchor = cats[idx].setAnchor
    if anchor then
        for i, cat in ipairs(cats) do if cat == anchor then return i end end
    end
    return idx
end

-- whether a built-in category has Priority: without one, no item needs the
-- built-in rules asked twice
local function BuiltInHasPriority(self, cats, pri)
    for _, cat in ipairs(cats) do
        if not cat.isUserCreated and First(self, pri, cat) then return true end
    end
    return false
end

-- The category with Priority that takes an item: the first in the list whose
-- rules match, or the built-in one if that stands above it
local function PriorityPick(self, cats, p, blk, itemLink, itemID, bag, slot, quality, pri)
    local own
    for i, cat in ipairs(cats) do
        local set = cat.isUserCreated and First(self, pri, cat) and RuleSet(p, cat._defaultName)
        if set and not (blk and Blocked(blk, cat, itemID)) and SetMatch(set, itemLink, bag, slot, quality) then
            own = i
            break
        end
    end
    if not BuiltInHasPriority(self, cats, pri) then return own end
    local built = BuiltIn(self, cats, blk, itemLink, itemID, bag, slot, quality, pri)
    if own and built then return Place(cats, built) < own and built or own end
    return own or built
end

-- Classify a single item. Returns category index (1-based) or nil for empty slots.
-- bag/slot are needed for C_Container.GetContainerItemQuestInfo; quality is
-- optional (resolved from the link when nil); owner: the roster key whose
-- item assignments apply (nil: this character)
function CategoryManager:ClassifyItem(itemLink, itemID, bag, slot, quality, separateReagentBag, owner)
    if not itemLink then return nil end

    local cats = self:GetCategories()
    local p = BP()
    local blk = itemID and p.bagCategoryBlock

    if bag == 5 and (separateReagentBag or p.bagCategorizeReagents ~= true) then
        for i, cat in ipairs(cats) do
            if cat.isReagentBag then return i end
        end
    end
    if bag == KEYRING then
        for i, cat in ipairs(cats) do
            if cat.isKeyring then return i end
        end
    end
    -- A WoW Forever special bag's items always go to Special Bags
    if _classifySpecial and _classifySpecial[bag] then
        for i, cat in ipairs(cats) do
            if cat.isSpecialBag then return i end
        end
    end

    -- User item assignments: itemID -> category _defaultName.
    -- Checked before type matching so users can override auto-classification.
    if itemID then
        local assignedKey = self:GetAssignment(itemID, owner)
        -- A protected item is never sold: its Junk mark files it as if unmarked.
        if assignedKey == self.JUNK_KEY and ns.IsItemProtected(itemID) then assignedKey = nil end
        if assignedKey then
            for i, cat in ipairs(cats) do
                if cat._defaultName == assignedKey then return i end
            end
        end
    end

    -- the categories with Priority, before every other one's rules
    local pri = p.bagCategoryPriority
    if pri and next(pri) then
        local idx = PriorityPick(self, cats, p, blk, itemLink, itemID, bag, slot, quality, pri)
        if idx then return idx end
    end

    -- custom categories' rules, in list order (nothing to check without any)
    local sets, rules = p.bagCategoryRuleSets, p.bagCategoryRules
    if (sets and next(sets)) or (rules and next(rules)) then
        for i, cat in ipairs(cats) do
            local set = RuleSet(p, cat._defaultName)
            if set and not (blk and Blocked(blk, cat, itemID)) and SetMatch(set, itemLink, bag, slot, quality) then
                return i
            end
        end
    end

    -- Virtual categories: the providers answer before the built-in rules (their
    -- cats are the tail of the list). A provider error is reported, never stops
    -- the pass, and counts as "no". Junk is not offered: what Sell Junk sells
    -- stays in the Junk category.
    if _virtual and not self:IsJunk(itemID, quality, owner) then
        local base = #cats - #_virtual
        local claimed
        _asking = true
        for i, rec in ipairs(_virtual) do
            _virtualClaim = false
            securecallfunction(AskVirtual, rec.classify, itemLink, itemID, bag, slot, quality)
            if _virtualClaim then claimed = base + i; break end
        end
        _asking = false
        if claimed then return claimed end
    end

    local idx = BuiltIn(self, cats, blk, itemLink, itemID, bag, slot, quality)
    if idx then return idx end

    -- No match: use catch-all category
    for i, cat in ipairs(cats) do
        if cat.isCatchAll then return i end
    end
    return #cats
end

function CategoryManager:HasPriority(key)
    local pri = BP().bagCategoryPriority
    return pri ~= nil and pri[key] == true
end

function CategoryManager:SetPriority(key, on)
    local p = BP()
    local pri = p.bagCategoryPriority or {}
    pri[key] = on and true or nil
    p.bagCategoryPriority = next(pri) and pri or nil
    self:FilingChanged()
end

-- For an item a custom category's rules took (idx): the built-in category that
-- would take it with Priority on, or nil
function CategoryManager:PriorityWouldTake(idx, itemLink, itemID, bag, slot, quality)
    local cats = self:GetCategories()
    local p = BP()
    local built = BuiltIn(self, cats, itemID and p.bagCategoryBlock, itemLink, itemID, bag, slot, quality)
    if not built then return nil end
    local at = Place(cats, built)
    local cat = cats[at]
    if not self:CanDisableCategory(cat) or self:IsCategoryOff(cat, p.bagDisabledCategories)
        or self:HasPriority(cat._defaultName) then return nil end
    if at > idx and self:HasPriority(cats[idx]._defaultName) then return nil end
    return cat
end

-- Classify all items and return counts per category + total.
-- Each item in the array gets a .categoryIndex field set.
-- Physical sorting can keep the reagent bag in its own category.
-- Reusable tables for ClassifyAll (wiped each call, avoids per-refresh allocation)
local _claCounts = {}
local _claDisabledIdxSet = {}

function CategoryManager:ClassifyAll(items, separateReagentBag)
    BuildSetGearLookup()
    _classifySpecial = ns.SpecialBags()
    local cats = self:GetCategories()
    -- Rebuild setID -> index every pass: drag-reorder and custom-category
    -- add/remove mutate cats in place without InitCategories, shifting indices.
    -- Refill gated on split mode (no children exist when it's off).
    local setCatIdx = self._setCatIdxBySetID or {}
    wipe(setCatIdx)
    _splitPass = BP().bagSplitSetGearBySet and true or false
    if _splitPass then
        for i, cat in ipairs(cats) do
            if cat.equipSetID then setCatIdx[cat.equipSetID] = i end
        end
    end
    self._setCatIdxBySetID = setCatIdx
    -- Junk's index too, for the same reason (nil while the Junk Marker is off).
    local junkIdx
    wipe(_claCounts)
    for i = 1, #cats do
        _claCounts[i] = 0
        if cats[i].isJunk then junkIdx = i end
    end
    self._junkCatIdx = junkIdx
    local counts = _claCounts
    local total = 0

    -- Disabled categories: items route to catch-all instead (keyed by _defaultName)
    local disabledCats = BP().bagDisabledCategories
    -- Hide on This Character: this character's own off list
    local charHidden = self:CharHiddenList()
    local catchAllIdx
    wipe(_claDisabledIdxSet)
    local disabledIdxSet
    if disabledCats or charHidden then
        disabledIdxSet = _claDisabledIdxSet
        for i, cat in ipairs(cats) do
            if cat.isCatchAll then catchAllIdx = i end
            local key = cat._defaultName
            if key and ((disabledCats and disabledCats[key])
                or (charHidden and charHidden[key] and self:CanDisableCategory(cat))) then
                disabledIdxSet[i] = true
            end
            -- Disabling or hiding the "Item Set Gear" anchor does the same to its set
            -- children, or split mode would silently bypass the user's choice.
            if cat.isEquipSet and ((disabledCats and disabledCats["Item Set Gear"])
                or (charHidden and charHidden["Item Set Gear"])) then
                disabledIdxSet[i] = true
            end
        end
    end

    -- On-item label stamping gated on its toggle (recycled tables are wiped on
    -- acquire, so no stale _setName survives while it's off)
    local stampNames = BP().bagShowSetGearName == true
    for _, data in ipairs(items) do
        if data.info and data.itemLink then
            local idx = self:ClassifyItem(data.itemLink, data.info.itemID,
                data.bag, data.slot, data.info.quality, separateReagentBag)
            if stampNames then
                local sid = _setGearLookup[data.bag * 1000 + data.slot]
                data._setName = sid and _setNames[sid] or nil
            end
            -- Reroute disabled categories to catch-all
            if disabledIdxSet and idx and disabledIdxSet[idx] and catchAllIdx then
                idx = catchAllIdx
            end
            data.categoryIndex = idx
            if idx then
                counts[idx] = (counts[idx] or 0) + 1
            end
            total = total + 1
        end
    end

    _splitPass = false  -- the pass is over: a ClassifyItem call outside one queues no rebuild
    return counts, total
end

-------------------------------------------------------------------------------
--  Rename / Reorder (user-facing operations)
-------------------------------------------------------------------------------
function CategoryManager:RenameCategory(index, newName)
    local cats = self:GetCategories()
    if not cats[index] then return false end
    if not newName or newName == "" then return false end
    local oldGroup = cats[index].groupName
    local shouldRegenerate = oldGroup and not self:IsGroupNameCustom(oldGroup)
    cats[index].name = newName
    if shouldRegenerate then
        self:RegenerateGroupName(oldGroup)
    end
    self:SaveState()
    -- One that was deleted once and is back keeps its number under the new name
    local key = cats[index]._defaultName
    if (EllesmereUIDB.bagDeletedCategories or {})[key] then EllesmereUI.BagCategoriesGone(BP(), key) end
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
    -- A new group starts plain: a group that ended can have left its Hide in All
    -- Items mark, color and item order under the same name
    if not self:GetGroupMembers(groupName)[1] then
        local p = BP()
        local hidden, colors, order = p.bagHiddenInAllItems, p.bagCategoryColor, p.bagVisualOrder
        if hidden then hidden[groupName] = nil end
        if colors then colors["group:" .. groupName] = nil end
        if order then order[groupName] = nil end
    end
    for _, idx in ipairs(indices) do
        if cats[idx] then
            cats[idx].groupName = groupName
            cats[idx].groupNameCustom = nil
        end
    end
    self:SaveState()
end

-- Put one category in a group of its own with a name the player chose; a name
-- a group has already joins that group.
function CategoryManager:CreateGroup(catIndex, name)
    name = name and strtrim(name) or ""
    local cat = self:GetCategories()[catIndex]
    if name == "" or not cat or cat.noGroup then return false end
    for _, gn in ipairs(self:GetGroupNames()) do
        if gn == name or self:GroupDisplayName(gn) == name then
            self:AddToGroup(catIndex, gn)
            return true
        end
    end
    cat.groupName, cat.groupNameCustom = name, true
    self:SaveState()
    return true
end

-- a group's icon, color, Group by Expansion and Group by Gear Slot choices ("group:" ..
-- its name) follow a rename, and go with the group (newName nil)
local function MoveGroupNest(oldName, newName)
    local p = BP()
    for _, field in ipairs({ "bagNestByExpansionOverride", "bagGearSlotOverride", "bagGroupIcon", "bagCategoryColor" }) do
        local o = p[field]
        local v = o and o["group:" .. oldName]
        if v ~= nil then
            o["group:" .. oldName] = nil
            if newName then o["group:" .. newName] = v end
            if next(o) == nil then p[field] = nil end
        end
    end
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

-- a group's collapsed sidebar row (bagCollapsedGroups, by name) follows a
-- rename, and goes with the group (newName nil)
local function MoveGroupCollapse(oldName, newName)
    local p = BP()
    -- and its folded All Items section (bagListCollapsed, "group:<name>")
    local f = p.bagListCollapsed
    if f and f["group:" .. oldName] then
        f["group:" .. oldName] = nil
        if newName then f["group:" .. newName] = true end
    end
    local m = p.bagCollapsedGroups
    if not (m and m[oldName]) then return end
    m[oldName] = nil
    if newName then m[newName] = true end
    if next(m) == nil then p.bagCollapsedGroups = nil end
end

-- a group's Group by Category (bagSplitGroupOverride) follows its name
local function MoveGroupSplit(oldName, newName)
    local p = BP()
    local o = p.bagSplitGroupOverride
    local v = o and o[oldName]
    if v == nil then return end
    o[oldName] = nil
    if newName then o[newName] = v end
    if next(o) == nil then p.bagSplitGroupOverride = nil end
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
    if #remaining == 0 or (#remaining == 1 and not wasCustom) then
        -- No member left, or only 1 in a group named after its members: it
        -- disbands (as DisbandGroup)
        if remaining[1] then cats[remaining[1]].groupName = nil end
        local hidden = BP().bagHiddenInAllItems
        if hidden then hidden[oldGroup] = nil end
        MoveGroupNest(oldGroup)
        MoveGroupCollapse(oldGroup)
        MoveGroupSplit(oldGroup)
    elseif not wasCustom then
        self:RegenerateGroupName(oldGroup)
    end
    self:SaveState()
end

-- Ungroup all members of a group. Its Hide in All Items mark goes with it: a
-- later group can get the same name.
function CategoryManager:DisbandGroup(groupName)
    local cats = self:GetCategories()
    for _, cat in ipairs(cats) do
        if cat.groupName == groupName then cat.groupName = nil end
    end
    local hidden = BP().bagHiddenInAllItems
    if hidden then hidden[groupName] = nil end
    MoveGroupNest(groupName)
    MoveGroupCollapse(groupName)
    MoveGroupSplit(groupName)
    self:SaveState()
end

-- Rename a group (updates all members, its Hide in All Items setting, color and
-- item order).
function CategoryManager:RenameGroup(oldName, newName)
    if not newName or newName == "" then return end
    local cats = self:GetCategories()
    local joins = self:GetGroupMembers(newName)[1]
    for _, cat in ipairs(cats) do
        if cat.groupName == oldName then cat.groupName = newName end
    end
    -- A shown group also clears a mark left under the new name; joining a group
    -- of that name keeps that group's setting
    local hidden = BP().bagHiddenInAllItems
    if hidden then
        if not joins then hidden[newName] = hidden[oldName] end
        hidden[oldName] = nil
    end
    -- The same for the color and the item order; joining a group of that name
    -- without one keeps that group's
    local colors, order = BP().bagCategoryColor, BP().bagVisualOrder
    local oldKey, newKey = "group:" .. oldName, "group:" .. newName
    if colors and (colors[oldKey] or not joins) then
        colors[newKey], colors[oldKey] = colors[oldKey], nil
    end
    if order and (order[oldName] or not joins) then
        order[newName], order[oldName] = order[oldName], nil
    end
    MoveGroupNest(oldName, newName)
    MoveGroupCollapse(oldName, newName)
    MoveGroupSplit(oldName, newName)
    self:SaveState()
end

-- A group's icon and whether it is an atlas: its own (profile bagGroupIcon,
-- by "group:" .. its name), else cat's, the category it is shown by
function CategoryManager:GroupIcon(groupName, cat)
    local m = BP().bagGroupIcon
    local icon = m and m["group:" .. groupName]
    if icon then return icon, IconIsAtlas(icon) end
    if cat then return cat.icon, cat.isAtlas end
end

-- icon: nil goes back to the category's
function CategoryManager:SetGroupIcon(groupName, icon)
    local p = BP()
    local m = p.bagGroupIcon or {}
    m["group:" .. groupName] = icon
    p.bagGroupIcon = next(m) and m or nil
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

    -- The next number, unless it means another category in another profile
    local maxN, taken = 0, {}
    for _, uc in ipairs(BP().bagUserCategories) do
        taken[uc.key] = true
        local n = tonumber(uc.key:match("Custom_(%d+)"))
        if n and n > maxN then maxN = n end
    end
    local key = EllesmereUI.BagCategoryKey(name, "Custom_" .. (maxN + 1), taken)

    BP().bagUserCategories[#BP().bagUserCategories + 1] = { key = key, name = name }

    -- Last in the runtime list, above only what always ends it (Junk, then
    -- other addons' categories). The saved item orders are keyed by category
    -- index: every later category's order moves up with it.
    local cats = self:GetCategories()
    local at = #cats + 1
    while at > 1 and (cats[at - 1].isJunk or cats[at - 1].isVirtual) do at = at - 1 end
    local order = BP().bagVisualOrder
    if order then
        for i = #cats, at, -1 do order[i + 1] = order[i] end
        order[at] = nil
    end
    table.insert(cats, at, {
        _defaultName  = key,
        name          = name,
        types         = {},
        icon          = "Petjournalv2-Icon-PlusButton",
        isAtlas       = true,
        isUserCreated = true,
    })
    self:SaveState()
    return at
end

-- Copy a user-created category: its icon, color, sort, Group by choices,
-- empty rule, rules and blacklist (not its items: an item is assigned to one
-- category). Returns the new category index.
function CategoryManager:DuplicateCustomCategory(catIndex)
    local cat = self:GetCategories()[catIndex]
    if not (cat and cat.isUserCreated) then return nil end
    -- Read before the copy exists. A field's table is there only while some
    -- category has an entry in it.
    local p, own = BP(), {}
    for _, field in ipairs({ "bagCategoryColor", "bagCategorySort", "bagNestByExpansionOverride", "bagGearSlotOverride", "bagEmptyRule", "bagCategoryRules", "bagCategoryRuleSets", "bagCategoryBlock", "bagCategoryPriority" }) do
        local m = p[field]
        local v
        if type(m) == "table" then v = m[cat._defaultName] end
        if v ~= nil then own[field] = type(v) == "table" and CopyTable(v) or v end
    end
    local idx = self:AddCustomCategory(EllesmereUI.Lf("%1$s (Copy)", cat.name))
    if not idx then return nil end
    local new = self:GetCategories()[idx]
    new.icon, new.isAtlas = cat.icon, cat.isAtlas
    for field, v in pairs(own) do p[field][new._defaultName] = v end
    self:FilingChanged()
    self:SaveState()
    return idx
end

-- Remove a user-created category. Unassigns all items in it.
function CategoryManager:RemoveCustomCategory(catIndex)
    local cats = self:GetCategories()
    local cat = cats[catIndex]
    if not cat or not cat.isUserCreated then return false end
    local key = cat._defaultName
    EllesmereUI.BagCategoriesGone(BP(), key)

    -- Remove item assignments pointing to this category, and Junk marks'
    -- memory of it (its key comes back with a new category of its name)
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
    for _, field in ipairs({ "bagCategoryRules", "bagCategoryRuleSets" }) do
        local m = p[field]
        if m then
            m[key] = nil
            if next(m) == nil then p[field] = nil end
        end
    end
    -- its key comes back with a new category of its name: that one starts plain
    for _, field in ipairs({ "bagCategoryColor", "bagCategorySort", "bagNestByExpansionOverride", "bagGearSlotOverride", "bagEmptyRule", "bagCategoryPriority" }) do
        local m = p[field]
        if type(m) == "table" then
            m[key] = nil
            if next(m) == nil then p[field] = nil end
        end
    end

    -- Remove from runtime list. The saved item orders are keyed by category
    -- index: every later category's order moves down with it.
    local count = #cats
    table.remove(cats, catIndex)
    local order = BP().bagVisualOrder
    if order then
        for i = catIndex, count do order[i] = order[i + 1] end
    end

    -- Remove from the disabled and the hidden list, and its List display
    -- sections from the collapsed ones (its key comes back with a new category
    -- of its name)
    if BP().bagDisabledCategories then
        BP().bagDisabledCategories[key] = nil
    end
    if BP().bagHiddenInAllItems then
        BP().bagHiddenInAllItems[key] = nil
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

    self:SaveState()
    return true
end

-------------------------------------------------------------------------------
--  Turning off, and icons
-------------------------------------------------------------------------------
-- The categories the Enabled Categories list offers and Delete may turn off
-- or remove: every one but the catch-all, Pinned Items, Recent Items, the
-- Reagent Bag, Special Bags, the set children (the split toggle governs those)
-- and other addons' categories (their addon owns them). Delete removes a
-- user-created category and turns a default one off (bagDisabledCategories).
function CategoryManager:CanDisableCategory(cat)
    if not cat then return false end
    return not (cat.isCatchAll or cat.isPinned or cat.isRecent or cat.isReagentBag
        or cat.isSpecialBag or cat.isKeyring or cat.isEquipSet or cat.isVirtual)
end

-- A category that is turned off (dc: bagDisabledCategories, nil = none) shows
-- nowhere; its items go to the catch-all (ClassifyAll). The set children are
-- off with the Item Set Gear anchor.
function CategoryManager:IsCategoryOff(cat, dc)
    if cat and cat.isKeyring then return BP().bagShowKeyring ~= true end
    if not cat then return false end
    if cat.isEquipSet then
        return dc and dc["Item Set Gear"] and true or self:IsHiddenOnCharacter("Item Set Gear")
    end
    if not self:CanDisableCategory(cat) then return false end
    if dc and dc[cat._defaultName] then return true end
    return self:IsHiddenOnCharacter(cat._defaultName)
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

-- The first member of a group that is on (its index and category); nil when
-- every member is off, and a group like that shows nowhere either
function CategoryManager:FirstOnMember(groupName, dc)
    local cats = self:GetCategories()
    for i = 1, #cats do
        local c = cats[i]
        if c.groupName == groupName and not self:IsCategoryOff(c, dc) then return i, c end
    end
end

-- The catch-all category (Miscellaneous), where a turned-off category's items go
function CategoryManager:GetCatchAll()
    local cats = self:GetCategories()
    for i = 1, #cats do
        if cats[i].isCatchAll then return cats[i], i end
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

-- The Junk entry of Top Bar Icons switches the whole Junk Marker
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

-- A mark or a pin came or went, or the Junk Marker was switched. WoW Forever's
-- Junk Items window (Forever Essentials) lists marked items and leaves pinned
-- ones out, so it picks its list again; that costs nothing while the window is
-- inactive, and the window exists on no other client.
function CategoryManager:OnJunkChanged()
    local junkItems = EUI._JunkItems
    if junkItems then junkItems.Refresh() end
end

-- Equipment sets changed (created/renamed/deleted): drop the cached list so the
-- next GetCategories rebuilds split-mode categories from the current sets.
function CategoryManager:OnEquipmentSetsChanged()
    self._categories = nil
    self._setCatsRetried = nil
end

-- Split mode: do the set categories fold into Item Set Gear's section? The bags
-- fold them unless separated (off by default), the bank keeps them apart unless
-- that is turned off (on by default, today's bank).
function CategoryManager:FoldSetChildren(bank)
    local p = BP()
    if not p.bagSplitSetGearBySet then return false end
    if bank then return p.bankSetSectionsSeparate == false end
    return p.bagSetSectionsSeparate ~= true
end

-------------------------------------------------------------------------------
--  Virtual categories (public API for other addons)
--  Runtime-only categories filled by a callback. They sit after every saved
--  category and after Junk, so no saved index moves, and nothing about them is
--  ever written to the saved variables: a provider that goes away leaves no
--  trace. They cannot be renamed, moved, grouped, hidden or assigned to.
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
        _repaint = CreateFrame("Frame")
        _repaint:SetScript("OnUpdate", function(self)
            self:Hide()
            local bank = self._bank
            self._bank = nil
            local bags = _G.EUI_Bags
            if bags and bags.RefreshInventory then bags:RefreshInventory() end
            if bank and ns.RefreshOpenBank then ns.RefreshOpenBank() end
        end)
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
        _setCatsFix = CreateFrame("Frame")
        _setCatsFix:SetScript("OnUpdate", function(self)
            self:Hide()
            CategoryListChanged(mgr)
            mgr._setCatsRetried = true
        end)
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
    self:OnVirtualAnswersChanged()
    QueueRepaint()
end

-- What RefreshVirtualCategories reports through: the offline views watch this
-- one, so a provider's kept reference to the function above still reaches them.
function CategoryManager:OnVirtualAnswersChanged() end

-------------------------------------------------------------------------------
--  Virtual views (public API for other addons)
--
--  A runtime-only entry in the sidebar's top list, next to All Items, OneBag
--  and MultiBag. While it is selected, the bags show the same items grouped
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

-- The view behind a selection number (nil for All Items, OneBag, a category...).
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
