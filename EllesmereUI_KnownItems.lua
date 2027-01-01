if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_KnownItems.lua
--  Shared lookup for the opt-in "Tint Known Items" feature (off by default).
--  Answers whether an item is already known or collected across bags, bank,
--  vendors, guild bank and auction house on both Retail and WoW Forever.
--
--  Zero cost while disabled: no events are registered and _IsItemKnown
--  returns false on its first line until _SetKnownItemsActive(true) is called.
--  Also which items are not collected yet, for the Bags rules (_IsUncollected,
--  with a watch of its own), and the characters chosen in Hide Unusable Item
--  Tint (end of the file).
--  Every name here is internal (underscore): Quality of Life, Bags and Blizzard
--  Skins+ list the ones they call in their stale-parent guards.
-------------------------------------------------------------------------------
if not EllesmereUI then return end
if EllesmereUI._IsItemKnown then return end
local wipe = wipe
local IsEventValid = C_EventUtils and C_EventUtils.IsEventValid

local getHyperlink = C_TooltipInfo and C_TooltipInfo.GetHyperlink
local getGuildBankTip = C_TooltipInfo and C_TooltipInfo.GetGuildBankItem
local getNumCollected = C_PetJournal and C_PetJournal.GetNumCollectedInfo
local isCosmeticItem = C_Item and C_Item.IsCosmeticItem
local BATTLEPET_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Battlepet
local PET_CAGE_ITEM_ID = 82800

local KNOWN_CLASSES = {}
if Enum and Enum.ItemClass then
    if Enum.ItemClass.Consumable then KNOWN_CLASSES[Enum.ItemClass.Consumable] = true end
    if Enum.ItemClass.ItemEnhancement then KNOWN_CLASSES[Enum.ItemClass.ItemEnhancement] = true end
    if Enum.ItemClass.Miscellaneous then KNOWN_CLASSES[Enum.ItemClass.Miscellaneous] = true end
    if Enum.ItemClass.Recipe then KNOWN_CLASSES[Enum.ItemClass.Recipe] = true end
end

local COLLECTION_EVENTS = {
    "NEW_RECIPE_LEARNED",
    "NEW_MOUNT_ADDED",
    "NEW_PET_ADDED",
    "NEW_TOY_ADDED",
    "SKILL_LINES_CHANGED",
    "TRANSMOG_COLLECTION_UPDATED",
    "TRANSMOG_COLLECTION_SOURCE_ADDED",
    "TRANSMOG_COLLECTION_SOURCE_REMOVED",
    "TRANSMOG_COSMETIC_COLLECTION_SOURCE_ADDED",
    "PET_JOURNAL_PET_DELETED", -- also a caged pet (the journal's own pending cage clears on it)
    "PET_JOURNAL_PET_REVOKED",
    "PET_JOURNAL_PET_RESTORED",
    "COMPANION_LEARNED",
    "COMPANION_UNLEARNED",
}

-- Match Blizzard's localized pet count literally except for the numbers.
local PET_COLLECTED
if type(_G.ITEM_PET_KNOWN) == "string" and _G.ITEM_PET_KNOWN ~= "" then
    PET_COLLECTED = _G.ITEM_PET_KNOWN:gsub("%%%d?%$?d", "\001")
    PET_COLLECTED = "^" .. PET_COLLECTED:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\001", "%%d+") .. "$"
end

local DEFAULT_R, DEFAULT_G, DEFAULT_B = 0.05, 0.85, 0.65

local color = {
    r = DEFAULT_R, g = DEFAULT_G, b = DEFAULT_B,
    dimR = DEFAULT_R * 0.5, dimG = DEFAULT_G * 0.5, dimB = DEFAULT_B * 0.5,
}
EllesmereUI._KNOWN_ITEM_COLOR = color

local active = false
local collectionWatch    -- _WatchCollections' function; nil: no rule asks
local eventFrame
local eventsOn = false
local pendingNotify = false
local knownCache = {}    -- itemID -> true/false (wiped on collection/skill change or disable)
local uncollected = {}   -- link or itemID -> true/false, the same way (_IsUncollected)
local nonKnowable = {}   -- itemID -> true (class/cosmetic never changes)
local changeListeners = {}

function EllesmereUI._GetKnownItemsColor()
    local c = EllesmereUIDB and EllesmereUIDB.tintKnownItemsColor
    if c and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
        return c.r, c.g, c.b
    end
    return DEFAULT_R, DEFAULT_G, DEFAULT_B
end

function EllesmereUI._SyncKnownItemsColor()
    local r, g, b = EllesmereUI._GetKnownItemsColor()
    color.r, color.g, color.b = r, g, b
    color.dimR, color.dimG, color.dimB = r * 0.5, g * 0.5, b * 0.5
end

function EllesmereUI._IsKnownItemsTintEnabled()
    return active
end

function EllesmereUI._RegisterKnownItemsChanged(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #changeListeners do
        if changeListeners[i] == fn then return end
    end
    changeListeners[#changeListeners + 1] = fn
end

local function notifyChanged(colorOnly)
    for i = 1, #changeListeners do
        local ok, err = pcall(changeListeners[i], colorOnly)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

function EllesmereUI._NotifyKnownItemsColorChanged()
    EllesmereUI._SyncKnownItemsColor()
    if active then notifyChanged(true) end
end

local function tellChanged()
    pendingNotify = false
    if active then notifyChanged(false) end
    if collectionWatch then collectionWatch() end
end

local function onCollectionEvent(_, event)
    wipe(knownCache)
    wipe(uncollected)
    if event == "SKILL_LINES_CHANGED" then return end
    if C_Timer and C_Timer.After then
        if pendingNotify then return end
        pendingNotify = true
        C_Timer.After(0, tellChanged)
    else
        tellChanged()
    end
end

-- The collection events are listened to while the tint is on or a rule asks
local function syncEvents()
    local on = active or collectionWatch ~= nil
    if on == eventsOn then return end
    eventsOn = on
    if on then
        if not eventFrame then
            eventFrame = CreateFrame("Frame")
            eventFrame:SetScript("OnEvent", onCollectionEvent)
        end
        -- Only the events this client has (WoW Forever lacks some of them).
        for i = 1, #COLLECTION_EVENTS do
            local e = COLLECTION_EVENTS[i]
            if IsEventValid and IsEventValid(e) then eventFrame:RegisterEvent(e) end
        end
    else
        eventFrame:UnregisterAllEvents()
        wipe(uncollected)
    end
end

function EllesmereUI._SetKnownItemsActive(on)
    on = on == true
    EllesmereUI._SyncKnownItemsColor()
    if on == active then return end
    active = on
    syncEvents()
    if not on then wipe(knownCache) end
    notifyChanged(false)
end

local function petCollected(speciesID)
    if not (speciesID and speciesID > 0 and getNumCollected) then return false end
    local numOwned = getNumCollected(speciesID)
    return numOwned and numOwned > 0 or false
end

local function parseLink(link)
    if type(link) ~= "string" then return nil, nil end
    local kind, id = link:match("|H(%a+):(%d+)")
    if not kind then kind, id = link:match("^(%a+):(%d+)") end
    return kind, tonumber(id)
end

-- Bags and Flag/Hide Owned already have a tooltip, even with tint disabled.
local function IsKnownItemLine(text)
    if not text then return false end
    return text == ITEM_SPELL_KNOWN or text == ERR_COSMETIC_KNOWN or (PET_COLLECTED and text:find(PET_COLLECTED) ~= nil) or false
end
EllesmereUI._IsKnownItemLine = IsKnownItemLine

local LINE_TYPES = Enum and Enum.TooltipDataLineType
local NESTED_BLOCK = LINE_TYPES and LINE_TYPES.NestedBlock or -1
local TEACHES_LINE = LINE_TYPES and LINE_TYPES.ItemSpellTriggerLearn or -1

local function TeachesLineAfter(lines, i)
    for j = i + 1, #lines do
        if lines[j] and lines[j].type == TEACHES_LINE then return true end
    end
    return false
end

-- A recipe nests the crafted item's tooltip up to its own Teaches line; a
-- known line in there is the crafted item's, not the recipe's. learnedOnly: just
-- "Already known" counts, no pet or cosmetic line.
function EllesmereUI._IsKnownItemTooltip(lines, learnedOnly)
    local nested = false
    for i = 1, #lines do
        local line = lines[i]
        if line then
            if line.type == NESTED_BLOCK then nested = true end
            if IsKnownItemLine(line.leftText) and (not learnedOnly or line.leftText == ITEM_SPELL_KNOWN)
               and not (nested and TeachesLineAfter(lines, i)) then
                return true
            end
        end
    end
    return false
end

-- itemLink and guildBankSlot are optional. guildBankSlot resolves caged battle
-- pets inside the guild bank via C_TooltipInfo.GetGuildBankItem.
function EllesmereUI._IsItemKnown(itemID, itemLink, guildBankSlot)
    if not active then return false end

    local kind, linkID
    if itemLink then kind, linkID = parseLink(itemLink) end
    if kind == "battlepet" then
        return petCollected(linkID)
    end

    if not itemID and itemLink then
        itemID = (kind == "item" and linkID) or C_Item.GetItemInfoInstant(itemLink)
    end
    if not itemID then return false end

    if itemID ~= PET_CAGE_ITEM_ID then
        local cached = knownCache[itemID]
        if cached ~= nil then return cached end
        if nonKnowable[itemID] then return false end
    end

    if not C_Item.IsItemDataCachedByID(itemID) then return false end

    local link = itemLink or ("item:" .. itemID)
    local name, _, _, _, _, _, _, _, _, _, _, classID = C_Item.GetItemInfo(link)
    if not name then return false end

    if BATTLEPET_CLASS and classID == BATTLEPET_CLASS and guildBankSlot then
        if getGuildBankTip and GetCurrentGuildBankTab then
            local data = getGuildBankTip(GetCurrentGuildBankTab(), guildBankSlot)
            return petCollected(data and data.battlePetSpeciesID)
        end
        return false
    end

    local isCosmetic = isCosmeticItem and isCosmeticItem(link) or false
    if not KNOWN_CLASSES[classID] and not isCosmetic then
        if itemID ~= PET_CAGE_ITEM_ID and classID ~= BATTLEPET_CLASS then
            nonKnowable[itemID] = true
        end
        return false
    end

    if not getHyperlink then return false end
    local tip = getHyperlink(link, nil, nil, true)
    local lines = tip and tip.lines
    if not lines then return false end

    local known = EllesmereUI._IsKnownItemTooltip(lines)
    if itemID ~= PET_CAGE_ITEM_ID then
        knownCache[itemID] = known
    end
    return known
end

-------------------------------------------------------------------------------
--  Not collected yet (the Bags rules): apart from the tint, which can be off
-------------------------------------------------------------------------------
local ITEM_ARMOR = Enum and Enum.ItemClass and Enum.ItemClass.Armor
local ITEM_WEAPON = Enum and Enum.ItemClass and Enum.ItemClass.Weapon

-- A piece of gear's look (retail): true while this item has not given it, false
-- without one or for one this character cannot collect; nil: no data yet
local function lookMissing(link)
    local T = C_TransmogCollection
    if EllesmereUI.IS_FOREVER or not (T and T.GetItemInfo and T.PlayerCanCollectSource) then return false end
    local look, source = T.GetItemInfo(link)
    if not (look and source) then return false end
    if T.PlayerHasTransmogItemModifiedAppearance(source) then return false end
    local ready, can = T.PlayerCanCollectSource(source)
    if not ready then return nil end
    return can == true
end

local function notCollected(itemID, link, classID)
    if C_ToyBox and C_ToyBox.GetToyInfo and C_ToyBox.GetToyInfo(itemID) then
        return not (PlayerHasToy and PlayerHasToy(itemID))
    end
    local mount = C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountFromItem(itemID)
    if mount then return select(11, C_MountJournal.GetMountInfoByID(mount)) ~= true end
    local species = C_PetJournal and C_PetJournal.GetPetInfoByItemID and select(13, C_PetJournal.GetPetInfoByItemID(itemID))
    if species then return not petCollected(species) end
    local cosmetic = isCosmeticItem and isCosmeticItem(link) or false
    if not cosmetic and (classID == ITEM_ARMOR or classID == ITEM_WEAPON) then return lookMissing(link) end
    -- The rest says it in its tooltip: known already, or what it teaches
    if not (cosmetic or KNOWN_CLASSES[classID]) or not getHyperlink then return false end
    local tip = getHyperlink(link, nil, nil, true)
    local lines = tip and tip.lines
    if not lines then return nil end
    if EllesmereUI._IsKnownItemTooltip(lines) then return false end
    return cosmetic or TeachesLineAfter(lines, 0)
end

-- True for an item that can be collected (a toy, mount, pet, recipe or look) and
-- is not yet, false for any other; nil while its data has not loaded. Each link's
-- answer is kept while _WatchCollections or the tint listens for changes.
function EllesmereUI._IsUncollected(itemID, link)
    if not itemID then return false end
    local key = link or itemID
    local v = uncollected[key]
    if v ~= nil then return v end
    local kind, linkID = parseLink(link)
    if kind == "battlepet" then
        v = (linkID or 0) > 0 and getNumCollected ~= nil and not petCollected(linkID)
    else
        local item = link or ("item:" .. itemID)
        local name, _, _, _, _, _, _, _, _, _, _, classID = C_Item.GetItemInfo(item)
        if not name then return nil end
        v = notCollected(itemID, item, classID)
        if v == nil then return nil end
    end
    if eventsOn then uncollected[key] = v end
    return v
end

-- fn: called once a frame after something was collected; nil: no rule asks any more
function EllesmereUI._WatchCollections(fn)
    collectionWatch = fn
    syncEvents()
end

-------------------------------------------------------------------------------
--  Hide Unusable Item Tint (Quality of Life): the characters whose bags and
--  bank show no red tint on items they cannot use. A roster field,
--  hideUnusableTint = true on each chosen character's entry (EllesmereUI.Chars),
--  set from any character. This character's answer is read once and kept;
--  a write to it tells the listeners (Bags repaints).
-------------------------------------------------------------------------------
local TINT_FIELD = "hideUnusableTint"
local hideTint            -- this character's answer; nil until read
local tintListeners = {}

-- Whether this character hides the red tint. Called per painted item, so the
-- answer is kept once logged in (the roster can still move entries before).
function EllesmereUI._HidesUnusableTint()
    if hideTint ~= nil then return hideTint end
    if not EllesmereUI.CharGUID() then return false end
    local c = EllesmereUI.CharEntry()
    local v = (c and c[TINT_FIELD] == true) or false
    if IsLoggedIn() then hideTint = v end
    return v
end

-- Whether a character (roster key) hides the red tint.
function EllesmereUI._IsUnusableTintHidden(guid)
    local chars = guid and EllesmereUI.Chars()
    local c = chars and chars[guid]
    return type(c) == "table" and c[TINT_FIELD] == true
end

function EllesmereUI._RegisterUnusableTintChanged(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #tintListeners do
        if tintListeners[i] == fn then return end
    end
    tintListeners[#tintListeners + 1] = fn
end

local function tintChanged(on)
    on = on == true
    if hideTint == on then return end
    hideTint = on
    for i = 1, #tintListeners do
        local ok, err = pcall(tintListeners[i])
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- Hides the red tint for a character (on = true) or shows it again.
function EllesmereUI._SetUnusableTintHidden(guid, on)
    local chars = guid and EllesmereUI.Chars()
    local c = chars and chars[guid]
    if type(c) ~= "table" then return end
    if on then
        c[TINT_FIELD] = true
    else
        EllesmereUI.ForgetCharField(guid, TINT_FIELD)
    end
    if guid == EllesmereUI.CharGUID() then tintChanged(on) end
end

-- Every character shows the red tint again (the Quality of Life reset).
function EllesmereUI._ClearUnusableTintHidden()
    EllesmereUI.ClearCharField(TINT_FIELD)
    tintChanged(false)
end
