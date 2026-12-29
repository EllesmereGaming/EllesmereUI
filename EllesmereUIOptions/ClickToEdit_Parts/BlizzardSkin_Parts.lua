if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/BlizzardSkin_Parts.lua
--  Click to Edit Anything: the elements and parts of Blizzard Skins+ (the
--  engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  Every Blizzard window a Window Skins card styles is an element of its own
--  while it shows, named after its card, and a click opens that card on the
--  Window Skins page (the card's header is a section of its own, named by
--  its title, its description and its own settings' labels, as the page
--  builds it: CARDS below holds each card's key, title and description as
--  the options' WINDOWS table does, and the window names). The Skyriding HUD
--  (EDR_Cluster) and the fixed tooltip anchor (EUI_TooltipAnchor) are Unlock
--  Mode elements; the HUD's rows, icon and texts are parts of their own, as
--  the UI Builder has them. On retail
--  the character sheet's slot texts (item level, upgrade track, enchant) are
--  parts of the Character Sheet window. READ ONLY: these are Blizzard's
--  frames, so nothing here writes to them.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIBlizzardSkin"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local NS = EllesmereUI._ModuleNS[FOLDER]
local type, rawget, select = type, rawget, select

local PAGE_WINDOWS = "Blizzard Window Skins"
local PAGE_SKYRIDING = "Dragon Riding"

-- Window Skins cards with a window of their own (the Micro Menu and Bag Bar
-- cards dress Action Bars' bars, the Flag Carriers card the Shifter's
-- frames, the toasts and the keyring frames Blizzard pools: those stay
-- their own elements' or none).
local CARDS = {
    { key = "charsheet", title = "Character Sheet",
      desc = "Equipment panel with stat categories, item level, enchants, gems, and the inspect sheet.",
      search = EUI.IS_FOREVER and { "Use Side Tabs" } or nil, names = { "CharacterFrame", "InspectFrame" } },
    { key = "lfg", title = EUI.IS_FOREVER and "Looking For Group (LFG)" or "LFG Menu",
      desc = EUI.IS_FOREVER and "Looking For Group window: group listing, group browser and who list, plus the group tooltip." or "Group Finder and Premade Groups window, plus browsing quality-of-life extras.",
      names = { "PVEFrame", "LFGParentFrame" } },
    { key = "legacysystem", title = "Progress Legacy",
      desc = "Restyles the Progress Legacy window (reward track, challenges and the legacy tree) in the EllesmereUI style.",
      names = { "LegacySystemFrame" } },
    { key = "greatvault", title = "Great Vault",
      desc = "Weekly rewards window with custom tile backgrounds, progress colors, and completion states.",
      names = { "WeeklyRewardsFrame" } },
    { key = "adventureguide", title = "Adventure Guide",
      desc = "Encounter Journal: instance select, boss details, loot lists, and the bottom nav tabs.",
      names = { "EncounterJournal" } },
    { key = "collections", title = "Collections",
      desc = "Mounts, pets, toys, heirlooms, appearances, and campsites.",
      names = { "CollectionsJournal" } },
    { key = "playerspells", title = "Talents & Spellbook",
      desc = "The Player Spells window: talents, spec selection, and the spellbook.",
      names = { "PlayerSpellsFrame" } },
    { key = "professionsbook", title = "Professions",
      desc = "The professions overview book with squared icons and flat progress bars.",
      names = { "ProfessionsBookFrame" } },
    { key = "professions", title = "Profession Crafting",
      desc = "The profession crafting window: recipe list, schematic, specializations, and crafting orders.",
      search = EUI.IS_FOREVER and { "Profession Tabs", "Unlearned Sort", "Recipe Rows" } or { "Profession Tabs", "Recipe Rows" },
      names = { "ProfessionsFrame" } },
    { key = "worldmap", title = "Map & Quest Log",
      desc = "The world map window chrome and the quest log side panel.",
      search = EUI.IS_FOREVER and { "Blizzard Quest Log Styling" } or nil, names = { "WorldMapFrame" } },
    { key = "guild", title = "Guild & Communities",
      desc = "The Guild & Communities window: roster, chat, and the community list.",
      names = { "CommunitiesFrame" } },
    { key = "calendar", title = "Calendar",
      desc = "The monthly calendar grid, event dialogs, and navigation arrows.",
      names = { "CalendarFrame" } },
    { key = "achievements", title = "Achievements",
      desc = "The achievement window: categories, rows, progress bars, and search.",
      names = { "AchievementFrame" } },
    { key = "mail", title = "Mail",
      desc = "The mailbox: inbox rows, send mail, open mail, and attachment slots.",
      search = { "Show Alt List", "Shown Characters" }, names = { "MailFrame" } },
    { key = "catalyst", title = "Catalyst",
      desc = "The item conversion window (catalyst and similar kiosks).",
      names = { "ItemInteractionFrame" } },
    { key = "socket", title = "Gem Socketing",
      desc = "The gem socketing window with squared gem slots.",
      names = { "ItemSocketingFrame" } },
    { key = "itemupgrade", title = "Item Upgrades",
      desc = "The item upgrade window: upgrade slot, track selector, cost, and the currency strip.",
      names = { "ItemUpgradeFrame" } },
    { key = "loot", title = "Loot Window",
      desc = "The loot window: item rows with squared icons, kept item quality colors.",
      names = { "LootFrame" } },
    { key = "lootroll", title = "Loot Roll Popups",
      desc = "The need / greed / pass roll popups, with a squared icon and a flat roll timer.",
      names = { "GroupLootFrame1", "GroupLootFrame2", "GroupLootFrame3", "GroupLootFrame4" } },
    { key = "loothistory", title = "Loot Rolls Window",
      desc = "The pending-rolls window: encounter picker, roll timer, and the result rows.",
      names = { "GroupLootHistoryFrame" } },
    { key = "groupinvite", title = "Group Invite Popup",
      desc = "The \"you have been invited to a group\" dialogs, with your role and Accept / Decline.",
      names = { "LFGInvitePopup", "LFGListInviteDialog" } },
    { key = "readycheck", title = "Ready Check",
      desc = "The ready check prompt with its Yes / No buttons.",
      names = { "ReadyCheckFrame" } },
    { key = "housing", title = "Housing Dashboard",
      desc = "The housing dashboard window background, border, and title bar.",
      names = { "HousingDashboardFrame" } },
    { key = "dressup", title = "Dressing Room",
      desc = "The item preview / transmog dressing room window.",
      names = { "DressUpFrame" } },
    { key = "transmog", title = "Transmogrifier",
      desc = "The transmogrification window at the transmogrifier.",
      names = { "TransmogFrame" } },
    { key = "merchant", title = "Merchant",
      desc = "The vendor window: item list, buyback, and bottom money bar.",
      names = { "MerchantFrame" } },
    { key = "auctionhouse", title = "Auction House",
      desc = "The auction house: browse, sell, and my auctions views.",
      names = { "AuctionHouseFrame" } },
    { key = "macros", title = "Macros",
      desc = "The macro editor: tabs, icon grid, text well, and buttons.",
      names = { "MacroFrame" } },
    { key = "gamemenu", title = "Pause Menu",
      desc = "The Escape menu: its frame, title and buttons, the EllesmereUI and Unlock Mode buttons included.",
      names = { "GameMenuFrame" } },
    { key = "settings", title = "Options Panel",
      desc = "Blizzard's options window chrome: frame, tabs, search, and category rail.",
      names = { "SettingsPanel" } },
    { key = "addonlist", title = "AddOn List",
      desc = "The addon manager: list rows, checkboxes, and buttons.",
      names = { "AddonList" } },
    { key = "craftorders", title = "Crafting Orders",
      desc = "The customer crafting orders window: browse, order form, and my orders.",
      names = { "ProfessionsCustomerOrdersFrame" } },
    { key = "trainer", title = "Trainer",
      desc = "The class and profession trainer window: skill list, train button, and cost display.",
      names = { "ClassTrainerFrame" } },
    { key = "stable", title = "Pet Stable",
      desc = "The hunter pet stable: pet model, XP bar, pet slots and the slot purchase row.",
      names = { "PetStableFrame" } },
    { key = "gossip", title = "Gossip",
      desc = "The NPC dialog window: greeting text, gossip and quest options, and goodbye button.",
      search = { "Gossip & Quest Text Size" }, names = { "GossipFrame" } },
    { key = "itemtext", title = "Item Text",
      desc = "The reader for books, letters, and other readable items.",
      names = { "ItemTextFrame" } },
    { key = "flightmap", title = "Flight Map",
      desc = "The flight master's map: its frame, title and close button. The map and its flight paths stay untouched.",
      names = { "TaxiFrame", "FlightMapFrame" } },
    { key = "pvpscoreboard", title = "PvP Scoreboard",
      desc = "The in-match and end-of-match battleground and arena scoreboards: frame, tabs, scrollbar, and buttons.",
      names = { "PVPMatchScoreboard", "PVPMatchResults" } },
    { key = "quest", title = "Quest",
      desc = "The NPC quest window: quest detail, progress, and reward panels plus the multi-quest greeting list.",
      search = { "Gossip & Quest Text Size", "Blizzard Quest Styling" }, names = { "QuestFrame" } },
    { key = "inspectrecipe", title = "Inspect Recipe",
      desc = "The recipe preview window shown from a linked recipe or an inspected crafter.",
      names = { "InspectRecipeFrame" } },
    { key = "delves", title = "Delves Companion",
      desc = "Brann's configuration window: role and trinket slots, abilities, and the ability list.",
      names = { "DelvesCompanionConfigurationFrame" } },
    { key = "socialui", title = "Friends List",
      desc = EUI.IS_FOREVER and "The Social window frame, border, title bar, Battle.net bar, search boxes, filter dropdowns and buttons, and the friend tiles with class icons, class-colored names and region icons. The side tab icons stay untouched."
          or "The friends window: its backdrop, border, tabs, search boxes and buttons, and friend entries with class icons, class-colored names and region icons. Blizz Default keeps Blizzard's window and adds those to its friend entries.",
      search = EUI.IS_FOREVER and { "Custom Friends List Tiles", "Tile Height", "Tile Features", "Class Icon Theme", "Auto-Accept Friend Invites" } or { "Tile Features", "Class Icon Theme", "Accent Colors", "Auto-Accept Friend Invites" },
      names = { "FriendsFrame", "SocialUIFrame" } },
    { key = "queuestatus", title = "Queue Status",
      desc = "The panel the minimap Group Finder eye shows on hover: queue titles, role icons and counts, and time in queue.",
      names = { "QueueStatusFrame" } },
    { key = "delvepicker", title = "Delve Tier Picker",
      desc = "The delve difficulty window: tier dropdown, reward list and Enter button. The Map Properties row is left stock -- it is a Blizzard widget display and is not safe to restyle.",
      names = { "DelvesDifficultyPickerFrame" } },
    { key = "playerchoice", title = "Choice Windows",
      desc = "Weekly and event choice windows such as Abundance harvests and \"how will you aid...\" pickers: option plates, headers, reward icons and buttons. Option artwork stays.",
      names = { "PlayerChoiceFrame" } },
    { key = "trade", title = "Trade",
      desc = "The player-to-player trade window: frame, both item columns, the enchant slots, money rows and buttons. Item icons are squared and carry a rarity border. Both portraits are removed, as on every other window.",
      names = { "TradeFrame" } },
}

-- A card's header section on the Window Skins page: its title, its
-- description and its own settings' labels, joined as the page joins them.
local function CardSection(c)
    local s = c.title .. " " .. (c.desc or "")
    local extra = c.search
    if type(extra) == "table" then
        for i = 1, #extra do s = s .. " " .. extra[i] end
    end
    return s
end

-- frames(): the card's windows shown now (one reused table per card; the
-- names are constants, so a hover test allocates nothing).
local function ShownWindows(names)
    local list = {}
    return function()
        local n = 0
        for i = 1, #names do
            local f = _G[names[i]]
            if type(f) == "table" and f.IsShown and f:IsShown() then
                n = n + 1
                list[n] = f
            end
        end
        for i = #list, n + 1, -1 do list[i] = nil end
        return list
    end
end

-- A standalone build's map card has no settings (EUI_BlizzardSkin_Options.lua),
-- and the standalone Friends List has its one card alone.
if EUI._IS_STANDALONE then
    for i = #CARDS, 1, -1 do
        local c = CARDS[i]
        if c.key == "worldmap" then c.search = nil end
        if EUI._FRIENDS_ONLY and c.key ~= "socialui" then table.remove(CARDS, i) end
    end
end

local elements, parts = {}, {}
for i = 1, #CARDS do
    local c = CARDS[i]
    elements[#elements + 1] = { id = "bs." .. c.key, label = c.title, frames = ShownWindows(c.names),
        nav = { module = FOLDER, page = PAGE_WINDOWS, section = CardSection(c) } }
end

-------------------------------------------------------------------------------
--  The Skyriding HUD (EDR_Cluster; retail only: the HUD's file returns on
--  WoW Forever, so no HUD is ever there)
-------------------------------------------------------------------------------
-- The HUD's rows and icon are the anchor's own children, each known by the
-- fields its builder gives it (one level read, only as the HUD is hovered).
local function IsSpeed(k) return rawget(k, "tick") ~= nil and rawget(k, "textFrame") ~= nil end
local function IsIcon(k) return rawget(k, "cd") ~= nil and rawget(k, "tex") ~= nil end
local function IsGems(k) return rawget(k, "cells") ~= nil and rawget(k, "decorL") ~= nil end
local function Pips(count)
    return function(k)
        local pips = rawget(k, "pips")
        return type(pips) == "table" and #pips == count
    end
end
local IS = { speed = IsSpeed, icon = IsIcon, classic = IsGems, stack = Pips(6), sw = Pips(3) }
local function HudChild(root, test)
    if type(root) ~= "table" then return nil end
    for i = 1, select("#", root:GetChildren()) do
        local k = select(i, root:GetChildren())
        if type(k) == "table" and test(k) then return k end
    end
    return nil
end
local function LiveField(k)
    local test = IS[k]
    return function(root) return HudChild(root, test) end
end
local function LiveText(k)
    local test = IS[k]
    return function(root)
        local f = HudChild(root, test)
        return f and rawget(f, "text")
    end
end
local function DRNav(section, highlight)
    return { module = FOLDER, page = PAGE_SKYRIDING, section = section, highlight = highlight }
end
local HUD = "EDR_Cluster"
parts[#parts + 1] = { id = "bs.dr.speed", label = "Speed Bar", element = HUD, find = LiveField("speed"),
    nav = DRNav("SPEED BAR", "Height") }
parts[#parts + 1] = { id = "bs.dr.charges", label = "Charges", element = HUD, find = LiveField("stack"),
    nav = DRNav("LAYOUT", "Charge Height") }
parts[#parts + 1] = { id = "bs.dr.secondwind", label = "Second Wind", element = HUD, find = LiveField("sw"),
    nav = DRNav("LAYOUT", "Second Wind Height") }
parts[#parts + 1] = { id = "bs.dr.surge", label = "Whirling Surge", element = HUD, find = LiveField("icon"),
    nav = DRNav("GENERAL", "Show Whirling Surge") }
parts[#parts + 1] = { id = "bs.dr.surgeText", label = "Icon Cooldown Text", element = HUD, find = LiveText("icon"),
    nav = DRNav("GENERAL", "Show Icon Cooldown Text") }
parts[#parts + 1] = { id = "bs.dr.gems", label = "Vigor Style", element = HUD, find = LiveField("classic"),
    nav = DRNav("GENERAL", "Vigor Style") }
parts[#parts + 1] = { id = "bs.dr.speedText", label = "Speed Text", element = HUD, find = LiveText("speed"),
    nav = DRNav("SPEED BAR", "Show Speed Text") }

-------------------------------------------------------------------------------
--  The character sheet's slot texts (retail; the Character Sheet card's
--  CORE OPTIONS): the sheet's own labels, read from its frame data
-------------------------------------------------------------------------------
local SLOTS = {
    "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
    "CharacterChestSlot", "CharacterShirtSlot", "CharacterTabardSlot", "CharacterWristSlot",
    "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot",
    "CharacterFinger0Slot", "CharacterFinger1Slot", "CharacterTrinket0Slot", "CharacterTrinket1Slot",
    "CharacterMainHandSlot", "CharacterSecondaryHandSlot",
}
-- { the slot data field, the builder's label, the row that edits it }
local SLOT_TEXTS = {
    { "itemLevelLabel", "Item Level", "Item Details" },
    { "upgradeTrackLabel", "Upgrade Track", "Item Details" },
    { "enchantLabel", "Enchant", "Enchants" },
}
local function SlotText(slotName, field)
    return function(frame)
        if EUI.IS_FOREVER or frame ~= _G.CharacterFrame then return nil end
        local data = NS.CS_FrameData
        local slot = _G[slotName]
        local d = type(data) == "table" and slot and data[slot]
        return type(d) == "table" and d[field] or nil
    end
end
for i = 1, #SLOT_TEXTS do
    local field, label, row = SLOT_TEXTS[i][1], SLOT_TEXTS[i][2], SLOT_TEXTS[i][3]
    local nav = { module = FOLDER, page = PAGE_WINDOWS, section = "CORE OPTIONS", highlight = row }
    for j = 1, #SLOTS do
        parts[#parts + 1] = { id = "bs.cs." .. field .. "." .. SLOTS[j], label = label, element = "bs.charsheet",
            find = SlotText(SLOTS[j], field), nav = nav }
    end
end

CTE.Register(FOLDER, {
    elements = elements,
    parts = parts,
})
