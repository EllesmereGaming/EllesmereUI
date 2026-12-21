if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end





SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text

local Loot = {}
addon.Loot = Loot



local ROLL_PASS, ROLL_NEED, ROLL_GREED, ROLL_TRANSMOG = 0, 1, 2, 4



local slotCache = {}


local cleared = {}




local viaRoll = {}
local VIA_ROLL_TTL = 120

local function MarkViaRoll(link)
    local now = GetTime()
    for other, at in pairs(viaRoll) do
        if now - at > VIA_ROLL_TTL then viaRoll[other] = nil end
    end
    viaRoll[link] = now
end

local function WasViaRoll(link)
    local at = viaRoll[link]
    return at ~= nil and (GetTime() - at) <= VIA_ROLL_TTL
end










local MIN_QUALITY = Enum.ItemQuality.Rare




local RETAIL_KIND = { slots = { "HEAD", "SHOULDER", "CHEST", "HAND", "LEGS" }, bonuses = { 2, 4 } }
local VANILLA_ARMOUR = { "HEAD", "SHOULDER", "CHEST", "WRIST", "WAIST", "HAND", "LEGS", "FEET" }
local FOREVER_KINDS = {
    T1 = { slots = VANILLA_ARMOUR, bonuses = { 3, 5, 8 } },
    T2 = { slots = VANILLA_ARMOUR, bonuses = { 3, 5, 8 } },
    T25 = { slots = { "HEAD", "SHOULDER", "CHEST", "LEGS", "FEET" }, bonuses = { 3, 5 } },
    T3 = { slots = { "HEAD", "SHOULDER", "CHEST", "WRIST", "WAIST", "HAND", "LEGS", "FEET",
        "FINGER" }, bonuses = { 2, 4, 6, 8 }, full = 8 },
}





local TIER_TOKENS = {}

local ARMOUR_GROUPS = {
    { MAGE = true, PRIEST = true, WARLOCK = true },
    { DEMONHUNTER = true, DRUID = true, MONK = true, ROGUE = true },
    { EVOKER = true, HUNTER = true, SHAMAN = true },
    { DEATHKNIGHT = true, PALADIN = true, WARRIOR = true },
}

local function TokenGroup(season, slot, ...)
    for i = 1, select("#", ...) do
        TIER_TOKENS[(select(i, ...))] = { season = season, slot = slot, classes = ARMOUR_GROUPS[i] }
    end
end


TokenGroup(1, "CHEST",    249347, 249348, 249349, 249350)
TokenGroup(1, "HAND",     249351, 249352, 249353, 249354)
TokenGroup(1, "HEAD",     249355, 249356, 249357, 249358)
TokenGroup(1, "LEGS",     249359, 249360, 249361, 249362)
TokenGroup(1, "SHOULDER", 249363, 249364, 249365, 249366)


TokenGroup(2, "HAND",     270910, 270911, 270912, 270913)
TokenGroup(2, "HEAD",     270914, 270915, 270916, 270917)
TokenGroup(2, "LEGS",     270918, 270919, 270920, 270921)
TokenGroup(2, "SHOULDER", 270922, 270923, 270924, 270925)
TokenGroup(2, "CHEST",    270926, 270927, 270928, 270929)


local TIER_CURIOS = { [249367] = 1, [270909] = 2 }



local TIER_SETS = {
    [1] = { DEATHKNIGHT = 1978, DEMONHUNTER = 1979, DRUID = 1980, EVOKER = 1981,
        HUNTER = 1982, MAGE = 1983, MONK = 1984, PALADIN = 1985, PRIEST = 1986,
        ROGUE = 1987, SHAMAN = 1988, WARLOCK = 1989, WARRIOR = 1990 },
    [2] = { DEATHKNIGHT = 2055, DEMONHUNTER = 2056, DRUID = 2057, EVOKER = 2058,
        HUNTER = 2059, MAGE = 2060, MONK = 2061, PALADIN = 2062, PRIEST = 2063,
        ROGUE = 2064, SHAMAN = 2065, WARLOCK = 2066, WARRIOR = 2067 },
}



local FOREVER_SETS = {
    T1 = { MAGE = 201, PRIEST = 202, WARLOCK = 203, ROGUE = 204, DRUID = 205,
        HUNTER = 206, SHAMAN = 207, PALADIN = 208, WARRIOR = 209 },
    T2 = { MAGE = 210, PRIEST = 211, WARLOCK = 212, ROGUE = 213, DRUID = 214,
        HUNTER = 215, SHAMAN = 216, PALADIN = 217, WARRIOR = 218 },
    T25 = { DRUID = 493, WARRIOR = 496, ROGUE = 497, WARLOCK = 499, SHAMAN = 501,
        MAGE = 503, PALADIN = 505, PRIEST = 507, HUNTER = 509 },
    T3 = { DRUID = 521, WARRIOR = 523, ROGUE = 524, PRIEST = 525, MAGE = 526,
        SHAMAN = 527, PALADIN = 528, WARLOCK = 529, HUNTER = 530 },
}



local FOREVER_TOKENS = {}
local function ForeverToken(tier, classes, slots, ...)
    local set = {}
    for class in classes:gmatch("%S+") do set[class] = true end
    for i = 1, select("#", ...) do
        FOREVER_TOKENS[(select(i, ...))] = { tier = tier, classes = set, slots = slots }
    end
end
ForeverToken("T25", "WARRIOR HUNTER ROGUE PRIEST", { "SHOULDER", "FEET" }, 20928)
ForeverToken("T25", "PALADIN SHAMAN MAGE WARLOCK DRUID", { "SHOULDER", "FEET" }, 20932)
ForeverToken("T25", "WARRIOR PRIEST MAGE WARLOCK", { "HEAD" }, 20926)
ForeverToken("T25", "PALADIN HUNTER ROGUE SHAMAN DRUID", { "HEAD" }, 20930)
ForeverToken("T25", "WARRIOR ROGUE PRIEST MAGE", { "LEGS" }, 20927)
ForeverToken("T25", "PALADIN HUNTER SHAMAN WARLOCK DRUID", { "LEGS" }, 20931)
ForeverToken("T25", "WARRIOR PALADIN HUNTER ROGUE SHAMAN", { "CHEST" }, 20929)
ForeverToken("T25", "PRIEST MAGE WARLOCK DRUID", { "CHEST" }, 20933)

local DESECRATED_GROUPS = { "WARRIOR ROGUE", "PALADIN HUNTER SHAMAN DRUID", "PRIEST MAGE WARLOCK" }
local DESECRATED_SLOTS = { "LEGS", "HEAD", "SHOULDER", "WRIST", "WAIST", "HAND", "FEET" }
for g, base in ipairs({ 22351, 22358, 22365 }) do
    ForeverToken("T3", DESECRATED_GROUPS[g], { "CHEST" }, 22348 + g)
    for i, slot in ipairs(DESECRATED_SLOTS) do
        ForeverToken("T3", DESECRATED_GROUPS[g], { slot }, base + i)
    end
end


local function SetIndex(forever)
    local index = {}
    if forever then
        for tier, sets in pairs(FOREVER_SETS) do
            for class, setID in pairs(sets) do index[setID] = { kind = FOREVER_KINDS[tier], class = class } end
        end
    else
        for _, sets in pairs(TIER_SETS) do
            for class, setID in pairs(sets) do index[setID] = { kind = RETAIL_KIND, class = class } end
        end
    end
    return index
end
local SET_INDEX = { [false] = SetIndex(false), [true] = SetIndex(true) }

local TIER_EQUIP_SLOTS = { INVTYPE_HEAD = "HEAD", INVTYPE_SHOULDER = "SHOULDER",
    INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST", INVTYPE_HAND = "HAND", INVTYPE_LEGS = "LEGS",
    INVTYPE_WRIST = "WRIST", INVTYPE_WAIST = "WAIST", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER" }
Loot.TIER_EQUIP_SLOTS = TIER_EQUIP_SLOTS



function Loot:IsTierToken(itemID)
    return TIER_TOKENS[itemID] ~= nil
end




function Loot.TierFor(itemID, classFile, setID, equipLoc, forever)
    if not itemID or not classFile then return nil end
    forever = forever and true or false
    if forever then
        local token = FOREVER_TOKENS[itemID]
        if token then
            if not token.classes[classFile] then return nil end
            return { setID = FOREVER_SETS[token.tier][classFile], slots = token.slots,
                kind = FOREVER_KINDS[token.tier] }
        end
    else
        local token = TIER_TOKENS[itemID]
        if token then
            if not token.classes[classFile] then return nil end
            return { setID = TIER_SETS[token.season][classFile], slots = { token.slot },
                kind = RETAIL_KIND }
        end
        local season = TIER_CURIOS[itemID]
        if season then return { setID = TIER_SETS[season][classFile], kind = RETAIL_KIND } end
    end
    local slot = equipLoc and TIER_EQUIP_SLOTS[equipLoc]
    local set = slot and setID and SET_INDEX[forever][setID]
    if set and set.class == classFile then
        return { setID = setID, slots = { slot }, kind = set.kind }
    end
    return nil
end


local FOREVER_ITEMS = {}
for _, id in ipairs({
    17204, 18563, 18564, 17203, 19017, 18703,
    18423, 18422, 18705,
    19003, 19002, 18562,
    19802,
    21220, 20884, 20888, 20885, 20889, 20886, 20890,
    20928, 20932, 20926, 20930, 20927, 20931, 20929, 20933,
    21221, 21232, 21237,
    22726, 22520,
}) do FOREVER_ITEMS[id] = true end
for id = 19716, 19724 do FOREVER_ITEMS[id] = true end
for id = 22349, 22372 do FOREVER_ITEMS[id] = true end

function Loot:IsForeverItem(itemID)
    return addon.IsForever and FOREVER_ITEMS[itemID] == true
end


local EQUIP_LOCS = {
    INVTYPE_HEAD = true,
    INVTYPE_NECK = true,
    INVTYPE_SHOULDER = true,
    INVTYPE_CHEST = true,
    INVTYPE_ROBE = true,
    INVTYPE_WAIST = true,
    INVTYPE_LEGS = true,
    INVTYPE_FEET = true,
    INVTYPE_WRIST = true,
    INVTYPE_HAND = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_CLOAK = true,
    INVTYPE_WEAPON = true,
    INVTYPE_SHIELD = true,
    INVTYPE_2HWEAPON = true,
    INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_HOLDABLE = true,
    INVTYPE_RANGED = true,
    INVTYPE_RANGEDRIGHT = true,
}



local ARMOR_SUBCLASSES = {
    [Enum.ItemArmorSubclass.Generic] = true,
    [Enum.ItemArmorSubclass.Cloth] = true,
    [Enum.ItemArmorSubclass.Leather] = true,
    [Enum.ItemArmorSubclass.Mail] = true,
    [Enum.ItemArmorSubclass.Plate] = true,
    [Enum.ItemArmorSubclass.Shield] = true,
}


local WEAPON_SUBCLASSES = {
    [Enum.ItemWeaponSubclass.Axe1H] = true,
    [Enum.ItemWeaponSubclass.Axe2H] = true,
    [Enum.ItemWeaponSubclass.Bows] = true,
    [Enum.ItemWeaponSubclass.Guns] = true,
    [Enum.ItemWeaponSubclass.Mace1H] = true,
    [Enum.ItemWeaponSubclass.Mace2H] = true,
    [Enum.ItemWeaponSubclass.Polearm] = true,
    [Enum.ItemWeaponSubclass.Sword1H] = true,
    [Enum.ItemWeaponSubclass.Sword2H] = true,
    [Enum.ItemWeaponSubclass.Warglaive] = true,
    [Enum.ItemWeaponSubclass.Staff] = true,
    [Enum.ItemWeaponSubclass.Unarmed] = true,
    [Enum.ItemWeaponSubclass.Dagger] = true,
    [Enum.ItemWeaponSubclass.Crossbow] = true,
    [Enum.ItemWeaponSubclass.Wand] = true,
}


if addon.IsForever then
    EQUIP_LOCS.INVTYPE_RELIC = true
    EQUIP_LOCS.INVTYPE_THROWN = true
    ARMOR_SUBCLASSES[Enum.ItemArmorSubclass.Libram] = true
    ARMOR_SUBCLASSES[Enum.ItemArmorSubclass.Idol] = true
    ARMOR_SUBCLASSES[Enum.ItemArmorSubclass.Totem] = true
    WEAPON_SUBCLASSES[Enum.ItemWeaponSubclass.Thrown] = true
end

local function IsEquippable(equipLoc, classID, subClassID, isCosmetic)


    if isCosmetic ~= false then return false end
    if EQUIP_LOCS[equipLoc] ~= true then return false end

    if classID == Enum.ItemClass.Armor then
        return ARMOR_SUBCLASSES[subClassID] == true
    end
    if classID == Enum.ItemClass.Weapon then
        return WEAPON_SUBCLASSES[subClassID] == true
    end
    return false
end

local function IsAllowedKind(itemID, equipLoc, classID, subClassID, isCosmetic)

    if IsEquippable(equipLoc, classID, subClassID, isCosmetic) then return true end



    if classID == Enum.ItemClass.Reagent
        and subClassID == Enum.ItemReagentSubclass.ContextToken then
        return true
    end



    return Loot:IsTierToken(itemID) or Loot:IsForeverItem(itemID)
end

function Loot:IsCouncilItem(link)
    if not link then return false end

    local _, _, quality = C_Item.GetItemInfo(link)


    if quality == nil or quality < MIN_QUALITY then return false end

    local itemID, _, _, equipLoc, _, classID, subClassID =
        C_Item.GetItemInfoInstant(link)
    if not itemID or classID == nil or subClassID == nil then return false end

    local isCosmetic = C_Item.IsCosmeticItem(link)
    if not IsAllowedKind(itemID, equipLoc, classID, subClassID, isCosmetic) then
        return false
    end


    for _, ignored in ipairs(addon.db.ignoredItems or {}) do
        if addon.Storage.ItemsMatch(link, ignored) then return false end
    end

    return true
end







local function ReportIfTradeable(link)
    addon.Storage:WatchForItem(link, function(bag, slot, secondsLeft)
        if not bag then
            addon.Log:D("Loot", "never found in bags", link)
            return
        end

        if not secondsLeft or secondsLeft <= 0 then
            addon.Log:D("Loot", "not tradeable, ignoring", link)
            return
        end

        addon.Log:I("Loot", "tradeable", link, secondsLeft .. "s")

        local lootMaster = addon.GetMasterLooter()
        if not lootMaster or addon.PlayerIsMasterLooter() then return end


        addon.Comms:Send("tradeable", { link = link }, lootMaster, true)
    end)
end





local function CacheLootSlots()
    wipe(slotCache)
    wipe(cleared)

    local count = GetNumLootItems() or 0
    for slot = 1, count do
        if GetLootSlotType(slot) == Enum.LootSlotType.Item then
            local link = GetLootSlotLink(slot)
            if link then
                slotCache[slot] = link
            end
        end
    end
end

local function OnSlotCleared(slot)
    if cleared[slot] then

        return
    end
    cleared[slot] = true

    local link = slotCache[slot]
    if not link then return end

    if not (Loot.handling and IsInGroup()) then return end
    if WasViaRoll(link) then return end
    if addon.BagShare and addon.BagShare:IsSharing() then return end
    if not Loot:IsCouncilItem(link) then return end


    C_Timer.After(2, function() ReportIfTradeable(link) end)
end













local NEVER_FUNNEL = {
    [209035] = "Hearthstone of the Flame",
    [236687] = "Explosive Hearthstone",
    [246565] = "Cosmic Hearthstone",
    [264672] = "Cosmic Ritual Stone",
    [264313] = "Madcap Redcap",
    [264367] = "Mycomancer's Hearthspore",
    [268280] = "Sporelord's Shroom Cap",
}


local function FunnelException(link)
    local builtIn = NEVER_FUNNEL[addon.Storage.ItemID(link)]
    if builtIn then return builtIn, true end
    for _, ignored in ipairs(addon.db.funnel.ignore or {}) do
        if addon.Storage.ItemsMatch(link, ignored) then return link, false end
    end
    return nil
end


function Loot:Collects(link)
    if not link or FunnelException(link) then return false end
    return Loot:IsCouncilItem(link)
end





local inGuildParty = false



local serverAnswered = false



local guildGroupLatched = false


local guildPresent, guildRequired = nil, nil


local CENSUS_TTL = 5
local census, censusAt = nil, nil



local sim = nil


local issecretvalue = issecretvalue

local function ReadGuildParty()
    if sim then
        local s = sim.server
        if not s then return nil end
        return s[1], s[2], s[3]
    end
    if type(InGuildParty) ~= "function" then return nil end
    local ok, isGuildGroup, present, required = pcall(InGuildParty)
    if not ok then return nil end

    if issecretvalue and (issecretvalue(isGuildGroup) or issecretvalue(present)
        or issecretvalue(required)) then
        return nil
    end
    present, required = tonumber(present), tonumber(required)




    if not required or required <= 0 then return isGuildGroup and true or false end

    return isGuildGroup and true or false, present, required
end


local guildChangePending = false
local function GuildStateChanged()
    if guildChangePending then return end
    guildChangePending = true
    C_Timer.After(0.5, function()
        guildChangePending = false
        if addon.Callbacks then addon.Callbacks:Fire("GuildGroupChanged") end
    end)
end


local function AskGuildParty()
    if type(RequestGuildPartyState) == "function" then RequestGuildPartyState() end
end




local function NoteServerAnswer(isGuildGroup, readable, required)
    serverAnswered = true
    if isGuildGroup then
        guildGroupLatched = true
    elseif readable and not required then
        guildGroupLatched = false
    end
end


local function ForgetGuildGroup()
    inGuildParty, serverAnswered, guildGroupLatched = false, false, false
    guildPresent, guildRequired = nil, nil
    census, censusAt = nil, nil
end


local function RefreshGuildParty()
    local isGuildGroup, present, required = ReadGuildParty()
    if isGuildGroup == nil then return end

    guildPresent, guildRequired = present, required
    NoteServerAnswer(isGuildGroup, true, required)
    if inGuildParty ~= isGuildGroup then
        inGuildParty = isGuildGroup
        addon.Log:I("Loot", "guild group is now", tostring(inGuildParty),
            "(read directly)", tostring(present), "of", tostring(required))
        GuildStateChanged()
    end
end



local function InInstance()
    if sim then return true end
    if type(IsInInstance) ~= "function" then return true end
    return IsInInstance() and true or false
end
Loot.InInstance = InInstance



function Loot:GetGuildPartyCounts()
    RefreshGuildParty()
    return guildPresent, guildRequired
end



local function RosterMembership(name)
    if not addon.RaidTeam or not name then return nil end
    local member, why = addon.RaidTeam:FindMember(name)
    if member then return true end
    if why then return nil end
    local list, readable = addon.RaidTeam:GetRoster()
    if not readable or not list or #list == 0 then return nil end
    return false
end




local function Census()
    if sim then
        census = sim.census
        return census
    end
    if type(GetTime) ~= "function" then return nil end
    local now = GetTime()
    if censusAt and now >= censusAt and now - censusAt < CENSUS_TTL then return census end
    census, censusAt = nil, now
    if type(IsInGuild) ~= "function" or not IsInGuild() or type(UnitExists) ~= "function"
        or type(GetGuildInfo) ~= "function" or type(GetNumGroupMembers) ~= "function"
        or type(IsInRaid) ~= "function" then
        return nil
    end
    local mine, _, _, myRealm = GetGuildInfo("player")
    if not mine or (issecretvalue and (issecretvalue(mine) or issecretvalue(myRealm))) then
        return nil
    end

    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        local others = type(GetNumSubgroupMembers) == "function" and GetNumSubgroupMembers() or 0
        for i = 1, others do units[#units + 1] = "party" .. i end
    end

    local result = { inGuild = 0, unknown = 0, total = 0 }
    for _, unit in ipairs(units) do
        result.total = result.total + 1
        if not UnitExists(unit) then
            result.unknown = result.unknown + 1
        else
            local theirs, _, _, theirRealm = GetGuildInfo(unit)
            if issecretvalue and (issecretvalue(theirs) or issecretvalue(theirRealm)) then
                theirs = nil
            end
            if theirs then
                if theirs == mine and (theirRealm or "") == (myRealm or "") then
                    result.inGuild = result.inGuild + 1
                end
            else
                local name = addon.Player:GetFullName(unit)
                local member = RosterMembership(name)
                if member == true then
                    result.inGuild = result.inGuild + 1
                elseif member == nil then
                    result.unknown = result.unknown + 1
                end
            end
        end
    end
    census = result
    return result
end



local function CensusVerdict()
    local counts = Census()
    local required = guildRequired
    if not counts or counts.total == 0 or not required or required <= 0 then return nil end
    if counts.inGuild >= required then return true end
    if counts.unknown == 0 then return false end
    return nil
end




local function GuildGroupState()
    if not sim then
        if type(IsInGuild) == "function" and not IsInGuild() then return false end
        if type(IsInGroup) == "function" and not IsInGroup() then return false end
    end
    RefreshGuildParty()
    if inGuildParty then guildGroupLatched = true end
    if guildGroupLatched then return true end

    local verdict = CensusVerdict()
    if verdict == true then
        guildGroupLatched = true
        addon.Log:I("Loot", "guild group proved by the roster census",
            tostring(census and census.inGuild), "of", tostring(guildRequired), "required")
        return true
    end
    if not serverAnswered then return nil end
    return verdict
end
Loot.GuildGroupState = GuildGroupState


local function IsGuildGroup()
    return GuildGroupState() == true
end
Loot.IsGuildGroup = IsGuildGroup




local PENDING_RETRY_SECONDS = 10
local pendingScheduled, lastPending = false, false
local function SchedulePendingRecheck()
    if pendingScheduled then return end
    pendingScheduled = true
    C_Timer.After(PENDING_RETRY_SECONDS, function()
        pendingScheduled = false
        census, censusAt = nil, nil
        AskGuildParty()
        if addon.RaidTeam and addon.RaidTeam.Request then addon.RaidTeam:Request() end
        GuildStateChanged()
    end)
end




local SIM_SCENARIOS = {
    ["late-zoners"] = { server = { false, 12, 23 }, census = { inGuild = 28, unknown = 0, total = 28 },
        shares = true},
    ["leader-absent"] = { server = { false, 12, 23 }, census = { inGuild = 27, unknown = 0, total = 27 },
        shares = true},
    ["roster-unloaded"] = { server = { false, 12, 23 }, census = { inGuild = 12, unknown = 16, total = 28 },
        shares = nil},
    ["silent"] = { server = nil, census = nil, shares = nil},
    ["pug"] = { server = { false, 3, 23 }, census = { inGuild = 3, unknown = 0, total = 28 },
        shares = false},
    ["leader-elsewhere"] = { server = { true, 28, 23 }, census = { inGuild = 28, unknown = 0, total = 28 },
        shares = false},
}


function Loot.Simulate(name)
    if name == "clear" or name == "off" then
        sim = nil
        ForgetGuildGroup()
        GuildStateChanged()
        return true
    end
    local scenario = SIM_SCENARIOS[name]
    if not scenario then return false end
    sim = scenario
    ForgetGuildGroup()
    GuildStateChanged()
    return true
end

function Loot.SimulationNames()
    local names = {}
    for name in pairs(SIM_SCENARIOS) do names[#names + 1] = name end
    table.sort(names)
    return names
end

function Loot.IsSimulating() return sim ~= nil end



local lootMasterGuild = {}


function Loot:SharesLootMasterGuild()
    if sim then return sim.shares end
    local lootMaster = addon.GetMasterLooter()
    if not lootMaster then return nil end
    if addon.Player:IsSelf(lootMaster) then return true end
    if not IsInGuild() then return false end
    local mine, _, _, myRealm = GetGuildInfo("player")
    if not mine or (issecretvalue and (issecretvalue(mine) or issecretvalue(myRealm))) then
        return nil
    end
    local unit = addon.Player:UnitFor(lootMaster)
    local theirs, theirRealm
    if unit then theirs, _, _, theirRealm = GetGuildInfo(unit) end
    if issecretvalue and (issecretvalue(theirs) or issecretvalue(theirRealm)) then theirs = nil end
    if not theirs then
        local known = lootMasterGuild[lootMaster]
        if not known then



            local member = RosterMembership(lootMaster)
            if member then lootMasterGuild[lootMaster] = { name = mine, realm = myRealm } end
            return member
        end
        theirs, theirRealm = known.name, known.realm
    else
        lootMasterGuild[lootMaster] = { name = theirs, realm = theirRealm }
    end
    return theirs == mine and (theirRealm or "") == (myRealm or "")
end




function Loot:FunnelNever()
    return addon.db.funnel ~= nil and addon.db.funnel.never == true
end

function Loot:GuardReason()
    if Loot:FunnelNever() then return "never" end
    if not addon.db.funnel or not addon.db.funnel.guildGroupOnly then return nil end
    lastPending = false


    if InInstance() then
        local state = GuildGroupState()
        if state == true then
                    return nil
        end
        if state == false then return "group" end
    end
    if Loot:SharesLootMasterGuild() == true then
            return nil
    end
    lastPending = true
    SchedulePendingRecheck()
    return "pending"
end


local function FunnelRole()
    if not addon.Loot.handling then return nil end
    if not addon.Loot.funnelArmed then return nil end
    if not IsInRaid() then return nil end

    if Loot:UsesMasterLoot() then return nil end
    if addon.PlayerIsMasterLooter() then return "need" end

    if Loot:GetDecision() ~= true then return nil end

    if Loot:GuardReason() then return nil end
    return "pass"
end



local deferredRolls = {}


local heldRolls = {}
local heldHooked = false
local HELD_DEADLINE_MS = 5000


local function RollQueued(rollID)
    local waiting = GroupLootContainer and GroupLootContainer.waitingRolls
    if type(waiting) ~= "table" then return false end
    for _, entry in ipairs(waiting) do
        if type(entry) == "table" and entry.rollID == rollID then return true end
    end
    return false
end


local function SendHeldRoll(rollID)
    local held = heldRolls[rollID]
    if not held then return end
    heldRolls[rollID] = nil
    if not GetLootRollItemLink(rollID) then return end
    addon.Log:I("Loot", "funnel roll", held.role, held.rollType, held.link)
    RollOnLoot(rollID, held.rollType)
end


local function HookShownRolls()
    if heldHooked then return true end
    if type(GroupLootContainer_AddRoll) ~= "function" then return false end
    heldHooked = true
    hooksecurefunc("GroupLootContainer_AddRoll", function(shownID)
        if not heldRolls[shownID] or RollQueued(shownID) then return end
        C_Timer.After(0.05, function() SendHeldRoll(shownID) end)
    end)
    return true
end



local function FunnelRoll(rollID, rollType, link, role)
    if not RollQueued(rollID) or not HookShownRolls() then
        addon.Log:I("Loot", "funnel roll", role, rollType, link)
        RollOnLoot(rollID, rollType)
        return
    end
    heldRolls[rollID] = { rollType = rollType, link = link, role = role }
    addon.Log:D("Loot", "funnel roll waits for its roll frame", link)
    local left = GetLootRollTimeLeft(rollID)
    if type(left) ~= "number" then left = 0 end
    if rollType == ROLL_PASS then
        C_Timer.After(left / 1000 + 1, function() heldRolls[rollID] = nil end)
    else
        C_Timer.After(math.max(0, (left - HELD_DEADLINE_MS) / 1000), function() SendHeldRoll(rollID) end)
    end
end

local function OnStartLootRoll(rollID, resumed)

    local role = FunnelRole()
    if not role then

        local guard = addon.Loot.handling and IsInGroup() and Loot:GetDecision() == true
            and Loot:GuardReason()
        if guard then
            addon.Log:I("Loot", "funnel idle: guild loot funnel guard holds -", guard)
        else
            addon.Log:D("Loot", "funnel idle: no role (not handling, not taking part, or solo)")
        end
        return
    end

    local link = GetLootRollItemLink(rollID)
    if not link then
        addon.Log:W("Loot", "funnel: roll", rollID, "has no item link")
        return
    end


    local exception, builtIn = FunnelException(link)
    if exception then
        if builtIn then
            addon.Log:I("Loot", "funnel skipping built-in exception", exception, link)
        else
            addon.Log:I("Loot", "funnel skipping exception item", link)
        end
        return
    end





    if not C_Item.IsItemDataCachedByID(link) and resumed then
        addon.Log:W("Loot", "funnel: item data still not cached after one wait, giving up", link)
        return
    end
    if not C_Item.IsItemDataCachedByID(link) and not deferredRolls[rollID] then
        deferredRolls[rollID] = link
        addon.Log:D("Loot", "funnel: item data not cached, waiting", link)
        Item:CreateFromItemLink(link):ContinueOnItemLoad(function()
            local pending = deferredRolls[rollID]
            deferredRolls[rollID] = nil
            if pending ~= link then return end
            if GetLootRollItemLink(rollID) ~= link then
                addon.Log:D("Loot", "funnel: roll", rollID, "gone before item data loaded")
                return
            end
            local ok, err = pcall(OnStartLootRoll, rollID, true)
            if not ok then addon.Log:Bug("Loot", tostring(err)) end
        end)
        return
    end
    deferredRolls[rollID] = nil

    if not Loot:IsCouncilItem(link) then

        local _, _, quality = C_Item.GetItemInfo(link)
        local itemID, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(link)
        addon.Log:I("Loot", "funnel skipping non-council item", link,
            "id", tostring(itemID),
            "class", tostring(classID), "subclass", tostring(subClassID),
            "quality", tostring(quality))
        return
    end

    local _, _, _, _, _, canNeed, canGreed, _, _, _, _, _, canTransmog =
        GetLootRollItemInfo(rollID)

    local rollType
    if role == "pass" then
        rollType = ROLL_PASS
    elseif canNeed then
        rollType = ROLL_NEED
    elseif canTransmog then

        rollType = ROLL_TRANSMOG
    elseif canGreed then
        rollType = ROLL_GREED
    else

        addon.Log:W("Loot", "funnel: no roll type available for", link,
            "need", tostring(canNeed), "greed", tostring(canGreed),
            "transmog", tostring(canTransmog))
        return
    end

    MarkViaRoll(link)



    C_Timer.After(0.05, function() FunnelRoll(rollID, rollType, link, role) end)
end






function Loot.MasterLootAvailable()
    local lootMethod = Enum.LootMethod and Enum.LootMethod.Masterlooter
    if not lootMethod or not C_PartyInfo or not C_PartyInfo.IsLootMethodAvailable then
        return false
    end
    return C_PartyInfo.IsLootMethodAvailable(lootMethod) == true
end


function Loot:UsesMasterLoot()
    return addon.GroupOnMasterLoot ~= nil and addon.GroupOnMasterLoot()
end



local function FunnelWanted()
    return IsInRaid() and not Loot:UsesMasterLoot()
end







function Loot:RearmFunnel()
    if not addon.PlayerIsMasterLooter() or not Loot.handling then return end
    local armed = FunnelWanted()
    addon.Comms:Send("handling", { on = true, funnel = armed }, nil, true)

    Loot:ApplyHandling(true, addon.Player:GetFullName("player"), armed, true)
end

function Loot:SetHandling(on, runId)
    if not addon.PlayerIsMasterLooter() then return end



    local wanted = on and true or false

    Loot:RecordDecision(wanted, runId)
    local armed = wanted and FunnelWanted()
    addon.Comms:Send("handling", { on = wanted, funnel = armed and true or false }, nil, true)
    Loot:ApplyHandling(wanted, addon.Player:GetFullName("player"), armed)
end










local function InPvPInstance()
    if type(IsInInstance) ~= "function" then return false end
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end


function Loot:InPvPInstance()
    return InPvPInstance()
end


function Loot:DecisionKey()
    if InPvPInstance() then return nil end
    if IsInRaid() then return "raid" end
    return addon.GroupTestActive() and "party" or nil
end


function Loot:RecordDecision(answer, runId)
    if not addon.db or not addon.db.raidPrompt then return end
    local key = Loot:DecisionKey()
    local lootMaster = addon.GetMasterLooter()
    if not key or not lootMaster then return end

    addon.db.raidPrompt.handover = nil
    addon.db.raidPrompt.decision = {
        key = key, lootMaster = lootMaster, leader = addon.GetGroupLeader(),
        answer = answer and true or false, run = runId,
    }
    addon.Log:I("Loot", "group decision", tostring(answer), "in a", key,
        "under", tostring(lootMaster), runId and ("for run " .. tostring(runId)) or "")
end



function Loot:HandedOverActive()
    local handover = addon.db and addon.db.raidPrompt and addon.db.raidPrompt.handover
    if type(handover) ~= "table" then return false end
    local key = Loot:DecisionKey()
    if not key or handover.key ~= key then return false end
    local lootMaster = addon.GetMasterLooter()
    if not lootMaster or not addon.Player:IsSame(handover.lootMaster, lootMaster) then
        return false
    end
    if handover.leader and not addon.Player:IsSame(handover.leader, addon.GetGroupLeader()) then
        return false
    end
    return true
end


function Loot:DecisionRun()
    if Loot:GetDecision() == nil then return nil end
    return addon.db.raidPrompt.decision.run
end


function Loot:KeepGuard()
    if Loot:GetDecision() ~= true then return end
    addon.db.raidPrompt.decision.guardKept = true
    addon.Log:I("Loot", "guild loot funnel guard kept for this group")
end

function Loot:GuardKept()
    return Loot:GetDecision() == true and addon.db.raidPrompt.decision.guardKept == true
end



function Loot:GetDecision()
    local decision = addon.db and addon.db.raidPrompt and addon.db.raidPrompt.decision
    if type(decision) ~= "table" then return nil end
    local key = Loot:DecisionKey()
    if not key or decision.key ~= key then return nil end
    local lootMaster = addon.GetMasterLooter()
    if not lootMaster or not addon.Player:IsSame(decision.lootMaster, lootMaster) then
        return nil
    end
    if decision.leader and not addon.Player:IsSame(decision.leader, addon.GetGroupLeader()) then
        return nil
    end
    return decision.answer and true or false
end

local function ForgetDecision(why)
    local store = addon.db and addon.db.raidPrompt
    if not store then return end


    store.handover = nil
    if store.decision == nil then return end
    store.decision = nil
    addon.Log:I("Loot", "group decision forgotten -", why)
end

function Loot:ApplyHandling(on, sender, armed, quiet)
    local next = on and true or false
    local nextArmed = next and armed == true



    if not next and not addon.PlayerIsMasterLooter() then
        ForgetDecision("SLC deactivated")
    end



    if Loot.handling == next and Loot.funnelArmed == nextArmed then return end

    Loot.handling = next
    Loot.funnelArmed = nextArmed
    addon.Log:I("Loot", "handling", Loot.handling, "funnel", Loot.funnelArmed,
        "per", tostring(sender))


    if addon.Callbacks then addon.Callbacks:Fire("HandlingChanged", Loot.handling) end



    if not quiet and Loot.handling and FunnelRole() == "pass" then

        addon.Chat.Print(addon.Locale.Format(T["loot council is active - this addon will PASS group loot rolls on your behalf, and %s will collect them for the council to distribute."],
            tostring(addon.GetMasterLooter())))
    elseif not quiet and Loot.handling and FunnelRole() == "need" then
        addon.Chat.Print(T["you are collecting loot for the council - this addon will roll Need on group loot for you."])
    end
end









local HANDLING_COOLDOWN = 10
local MAX_HANDLING_ASKS = 5
local lastHandlingAsk, handlingAsks = 0, 0
local handlingRetryPending = false

local handlingAskHeld = false

local function ResetHandlingAsks()
    lastHandlingAsk, handlingAsks, handlingRetryPending, handlingAskHeld = 0, 0, false, false
end


local function RetryHandlingAsk()
    local remaining = HANDLING_COOLDOWN - (GetTime() - lastHandlingAsk)
    if remaining > 0 then
        C_Timer.After(remaining + 0.5, RetryHandlingAsk)
        return
    end
    handlingRetryPending = false

    Loot:EnsureHandling()
end


function Loot:EnsureHandling(why)
    if not IsInRaid() or InPvPInstance() then return end
    if addon.PlayerIsMasterLooter() then return end
    if Loot.handling ~= nil then return end
    if handlingAskHeld then return end

    if handlingAsks >= MAX_HANDLING_ASKS then return end
    local now = GetTime()
    if lastHandlingAsk > 0 and now - lastHandlingAsk < HANDLING_COOLDOWN then return end
    lastHandlingAsk, handlingAsks = now, handlingAsks + 1

    addon.Log:I("Loot", "handling unknown -", tostring(why or "no answer"),
        "- asking the loot master", handlingAsks .. "/" .. MAX_HANDLING_ASKS)


    addon.Comms:Send("handling_request", {}, nil, true)
    if addon.Restrictions and addon.Restrictions:IsBlocked() then handlingAskHeld = true end

    if not handlingRetryPending then
        handlingRetryPending = true
        C_Timer.After(HANDLING_COOLDOWN + 0.5, RetryHandlingAsk)
    end
end


local MOST_WHISPERED = 2


local HANDLING_WHISPER_GRACE = 8
local whisperedAt = {}

local MAX_REPORTED_LINK = 512



function Loot:PushHandling(why, joiners)
    if InPvPInstance() or not addon.PlayerIsMasterLooter() then return end
    if not Loot.handling then return end
    local args = { on = true, funnel = Loot.funnelArmed == true }
    if joiners and #joiners > 0 and #joiners <= MOST_WHISPERED then
        for _, name in ipairs(joiners) do
            addon.Log:D("Loot", "sending handling to", tostring(name), "-", tostring(why))
            addon.Comms:Send("handling", args, name, true)
            whisperedAt[addon.Player:NameKey(name) or name] = GetTime()
        end
        return
    end
    addon.Log:D("Loot", "re-sending handling -", tostring(why))
    addon.Comms:Send("handling", args, nil, true)
end


local function ForgetHandling(why)
    if Loot.handling == nil then return end
    Loot.handling = nil
    Loot.funnelArmed = nil
    addon.Log:I("Loot", "handling forgotten -", why)
    if addon.Callbacks then addon.Callbacks:Fire("HandlingChanged", nil) end
end



local seenGroupThisLoad = false








local knownLootMaster, knownLeader = nil, nil

function Loot:CheckLootMaster(why)
    if not addon.db then return end
    if not IsInGroup() then
        knownLootMaster, knownLeader = nil, nil
        return
    end

    if InPvPInstance() then return end


    local current = addon.GetMasterLooter(true)
    local leader = addon.GetGroupLeader()


    if not current or not leader then return end

    local previous, previousLeader = knownLootMaster, knownLeader
    local lootMasterMoved = previous and not addon.Player:IsSame(previous, current)
    local leaderMoved = previousLeader and not addon.Player:IsSame(previousLeader, leader)
    if previous and previousLeader and not lootMasterMoved and not leaderMoved then return end
    knownLootMaster, knownLeader = current, leader

    if lootMasterMoved or leaderMoved then
        addon.Log:I("Loot", "loot master / leader changed -", tostring(why), "-",
            tostring(previous), "->", tostring(current), "leader",
            tostring(previousLeader), "->", tostring(leader))
        ResetHandlingAsks()


        local pending = addon.db.raidPrompt and type(addon.db.raidPrompt.handover) == "table"
            and addon.db.raidPrompt.handover.key == Loot:DecisionKey()


        local decision = addon.db.raidPrompt and addon.db.raidPrompt.decision
        if type(decision) == "table"
            and ((lootMasterMoved and addon.Player:IsSame(decision.lootMaster, previous))
                or (leaderMoved and addon.Player:IsSame(decision.leader, previousLeader))) then
            ForgetDecision(leaderMoved and "group leader changed" or "loot master changed")
        end



        if addon.db.raidPrompt then
            addon.db.raidPrompt.handover = (Loot.handling == true or pending) and {
                key = Loot:DecisionKey(), lootMaster = current, leader = leader,
            } or nil
        end


        ForgetHandling(leaderMoved and "group leader changed" or "loot master changed")

        Loot:EnsureHandling(why)
    end
    if addon.Callbacks then addon.Callbacks:Fire("LootMasterChanged", current, previous) end
end



function Loot:OnRosterChanged(why, gained, leaderChanged, joiners)
    if not IsInGroup() then
        ForgetHandling("left the group")
        if seenGroupThisLoad then ForgetDecision("left the group") end
        ResetHandlingAsks()
        knownLootMaster, knownLeader = nil, nil
        return
    end
    seenGroupThisLoad = true




    Loot:CheckLootMaster(why)
    if gained then Loot:PushHandling(why, joiners) end
    Loot:EnsureHandling(why)
end



Loot.ResetHandlingAsks = ResetHandlingAsks






function Loot.OnRestrictionChange(isBlocked)
    if isBlocked or not handlingAskHeld then return end
    handlingAskHeld, lastHandlingAsk = false, GetTime()
    if not handlingRetryPending then
        handlingRetryPending = true
        C_Timer.After(HANDLING_COOLDOWN + 0.5, RetryHandlingAsk)
    end
end

function Loot:Init()
    if addon.Restrictions then addon.Restrictions:OnChange(Loot.OnRestrictionChange) end

    local listening = false


    local function GroupChanged(atLogin)


        if not IsInGroup() then
            ForgetGuildGroup()
            wipe(lootMasterGuild)
            if atLogin then

                C_Timer.After(3, function()
                    if not IsInGroup() then
                        ForgetDecision("not in a group at login")
                    end
                end)
            end
            return
        end
        seenGroupThisLoad = true

        if listening and IsInGuild() then
            AskGuildParty()
            RefreshGuildParty()
        end
    end

    local wasInInstance = nil
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")

    local ACTIVE_EVENTS = { "LOOT_READY", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED",
        "START_LOOT_ROLL", "GUILD_PARTY_STATE_UPDATED", "INSTANCE_GROUP_SIZE_CHANGED",
        "UPDATE_INSTANCE_INFO", "PLAYER_DIFFICULTY_CHANGED", "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }

    local function SyncEvents()
        local want = Loot.handling == true and IsInGroup() and true or false
        if want == listening then return end
        listening = want
        for _, event in ipairs(ACTIVE_EVENTS) do
            if want then f:RegisterEvent(event) else f:UnregisterEvent(event) end
        end
        if want then
            if IsInGuild() then AskGuildParty() end
            RefreshGuildParty()
        else
            wipe(slotCache)
            wipe(cleared)
        end
        addon.Log:D("Loot", want and "listening for loot events" or "stopped listening for loot events")
    end

    f:SetScript("OnEvent", function(_, event, arg1)
        if event == "GUILD_PARTY_STATE_UPDATED" then
            local was = inGuildParty
            inGuildParty = arg1 and true or false
            if was ~= inGuildParty then
                addon.Log:I("Loot", "guild group is now", tostring(inGuildParty))
                GuildStateChanged()
            end


            local read, present, required = ReadGuildParty()
            guildPresent, guildRequired = present, required
            NoteServerAnswer(inGuildParty, read ~= nil, required)

            census, censusAt = nil, nil
            if lastPending then GuildStateChanged() end
            return
        elseif event == "INSTANCE_GROUP_SIZE_CHANGED" or event == "UPDATE_INSTANCE_INFO"
            or event == "PLAYER_DIFFICULTY_CHANGED" then
            if IsInGroup() and IsInGuild() then AskGuildParty() end
            return
        elseif event == "PLAYER_ENTERING_WORLD" then
            GroupChanged(true)

            local inside = InInstance()
            if wasInInstance ~= nil and inside ~= wasInInstance then GuildStateChanged() end
            wasInInstance = inside
            return
        elseif event == "GUILD_ROSTER_UPDATE" then

            if lastPending then
                census, censusAt = nil, nil
                GuildStateChanged()
            end
            return
        elseif event == "PLAYER_GUILD_UPDATE" then
            if IsInGroup() then
                if IsInGuild() then
                    AskGuildParty()
                elseif inGuildParty or guildGroupLatched then
                    ForgetGuildGroup()
                    addon.Log:I("Loot", "guild group is now false (left the guild)")
                    GuildStateChanged()
                end
            end
            if Loot.handling and addon.db.funnel and addon.db.funnel.guildGroupOnly then
                GuildStateChanged()
            end
            return
        end

        if event == "LOOT_READY" or event == "LOOT_OPENED" then
            CacheLootSlots()
        elseif event == "LOOT_SLOT_CLEARED" then
            OnSlotCleared(arg1)
        elseif event == "LOOT_CLOSED" then
            wipe(slotCache)
        elseif event == "START_LOOT_ROLL" then
            local ok, err = pcall(OnStartLootRoll, arg1)
            if not ok then addon.Log:Bug("Loot", tostring(err)) end
        end
    end)


    addon.Callbacks:Register("RosterChanged", function()
        GroupChanged(false)
        SyncEvents()


        census, censusAt = nil, nil
        if guildGroupLatched and not inGuildParty and CensusVerdict() == false then
            guildGroupLatched = false
            addon.Log:I("Loot", "guild group released: the roster census is below the threshold")
            GuildStateChanged()
        elseif lastPending then
            GuildStateChanged()
        end
    end)
    addon.Callbacks:Register("HandlingChanged", SyncEvents)
    SyncEvents()

    addon.Callbacks:Register("LootMethodChanged", function() Loot:RearmFunnel() end)
    if addon.MasterLoot then addon.MasterLoot:Init() end



    addon.Comms:Register("tradeable", "any", function(args, sender)
        if not addon.PlayerIsMasterLooter() then return end

        local link = args and args.link
        if type(link) ~= "string" or #link > MAX_REPORTED_LINK then return end

        local owner = addon.Player:Get(sender).fullName
        addon.Log:I("Loot", "reported by", tostring(owner), link)


    end)

    addon.Comms:Register("handling", "ml", function(args, sender)

        if addon.Player:IsSelf(sender) then return end


        ResetHandlingAsks()
        Loot:ApplyHandling(args and args.on, sender, args and args.funnel)
    end)



    addon.Comms:Register("handling_request", "any", function(_, sender)
        if not addon.PlayerIsMasterLooter() then return end

        if Loot.handling == nil and Loot:GetDecision() == true then
            addon.Log:D("Loot", "handling requested by", tostring(sender),
                "- held until the remembered Yes re-arms")
            return
        end
        local at = whisperedAt[addon.Player:NameKey(sender) or sender]
        if at and GetTime() - at < HANDLING_WHISPER_GRACE then
            addon.Log:D("Loot", "handling requested by", tostring(sender),
                "- whispered a moment ago, not again")
            return
        end
        addon.Log:D("Loot", "handling requested by", tostring(sender))
        addon.Comms:Send("handling", {
            on = Loot.handling and true or false,
            funnel = Loot.funnelArmed == true,
      }, sender, true)

        whisperedAt[addon.Player:NameKey(sender) or sender] = GetTime()
    end)


    local seeded, present, required = ReadGuildParty()
    if seeded == nil then
        addon.Log:W("Loot", "InGuildParty unavailable - guild-group state will",
            "wait for GUILD_PARTY_STATE_UPDATED")
    else
        inGuildParty = seeded
        guildPresent, guildRequired = present, required
        NoteServerAnswer(seeded, true, required)
        addon.Log:I("Loot", "guild group at login", tostring(seeded),
            required and ("%s of %s"):format(tostring(present), tostring(required))
                or "(no counts)")
    end

    addon.Log:I("Loot", "ready", "guild loot funnel guard",
        (addon.db.funnel and addon.db.funnel.guildGroupOnly) and "on" or "off")
end
