if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_KnownItems.lua
--  Shared lookup for the opt-in "Tint Known Items" feature (off by default).
--  Answers whether an item is already known or collected across bags, bank,
--  vendors, guild bank and auction house on both Retail and WoW Forever.
--
--  Zero cost while disabled: no events are registered and IsItemKnown
--  returns false on its first line until SetKnownItemsActive(true) is called.
-------------------------------------------------------------------------------
if not EllesmereUI then return end
if EllesmereUI.IsItemKnown then return end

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
}

local DEFAULT_R, DEFAULT_G, DEFAULT_B = 0.05, 0.85, 0.65

local color = {
    r = DEFAULT_R, g = DEFAULT_G, b = DEFAULT_B,
    dimR = DEFAULT_R * 0.5, dimG = DEFAULT_G * 0.5, dimB = DEFAULT_B * 0.5,
}
EllesmereUI.KNOWN_ITEM_COLOR = color

local active = false
local eventFrame
local knownCache = {}    -- itemID -> true (wiped on collection/skill change or disable)
local nonKnowable = {}   -- itemID -> true (class/cosmetic never changes)
local changeListeners = {}

function EllesmereUI.GetKnownItemsColor()
    local c = EllesmereUIDB and EllesmereUIDB.tintKnownItemsColor
    if c and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
        return c.r, c.g, c.b
    end
    return DEFAULT_R, DEFAULT_G, DEFAULT_B
end

function EllesmereUI.SyncKnownItemsColor()
    local r, g, b = EllesmereUI.GetKnownItemsColor()
    color.r, color.g, color.b = r, g, b
    color.dimR, color.dimG, color.dimB = r * 0.5, g * 0.5, b * 0.5
end

function EllesmereUI.IsKnownItemsTintEnabled()
    return active
end

function EllesmereUI.RegisterKnownItemsChanged(fn)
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

function EllesmereUI.NotifyKnownItemsColorChanged()
    EllesmereUI.SyncKnownItemsColor()
    if active then notifyChanged(true) end
end

local function onCollectionEvent(_, event)
    wipe(knownCache)
    if event ~= "SKILL_LINES_CHANGED" then
        notifyChanged(false)
    end
end

function EllesmereUI.SetKnownItemsActive(on)
    on = on == true
    EllesmereUI.SyncKnownItemsColor()
    if on == active then return end
    active = on
    if on then
        if not eventFrame then
            eventFrame = CreateFrame("Frame")
            eventFrame:SetScript("OnEvent", onCollectionEvent)
        end
        for i = 1, #COLLECTION_EVENTS do
            pcall(eventFrame.RegisterEvent, eventFrame, COLLECTION_EVENTS[i])
        end
    else
        if eventFrame then
            for i = 1, #COLLECTION_EVENTS do
                pcall(eventFrame.UnregisterEvent, eventFrame, COLLECTION_EVENTS[i])
            end
        end
        wipe(knownCache)
    end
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

local function linesIndicateKnown(lines)
    local knownText = _G.ITEM_SPELL_KNOWN
    local collectedText = _G.COLLECTED
    for i = 1, #lines do
        local text = lines[i] and lines[i].leftText
        if text then
            if knownText and text == knownText then return true end
            if collectedText and text:find(collectedText, 1, true) then
                return true
            end
        end
    end
    return false
end

-- itemLink and guildBankSlot are optional. guildBankSlot resolves caged battle
-- pets inside the guild bank via C_TooltipInfo.GetGuildBankItem.
function EllesmereUI.IsItemKnown(itemID, itemLink, guildBankSlot)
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
        if knownCache[itemID] then return true end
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

    if linesIndicateKnown(lines) then
        if itemID ~= PET_CAGE_ITEM_ID then knownCache[itemID] = true end
        return true
    end
    return false
end
