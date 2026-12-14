if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local Rules = ns.Rules

local GetItemInfo = C_Item.GetItemInfo
local ItemFacts, Define = Rules.ItemFacts, Rules.Define

-- A getter of the item's facts; nil while they are unknown
local function FromFacts(fn)
    return function(ctx)
        local f = ItemFacts(ctx)
        if not f then return nil end
        return fn(f, ctx)
    end
end
local IC = Enum.ItemClass
local IC_WEAPON, IC_ARMOR = IC.Weapon or 2, IC.Armor or 4
local IC_BATTLEPET = IC.Battlepet or 17

local function Retail() return EllesmereUI.IS_FOREVER ~= true end

local Instant = Rules.Instant

local ItemID = Rules.ItemID

local slotLoc
local function SlotLoc(ctx)
    if not slotLoc then slotLoc = ItemLocation:CreateEmpty() end
    slotLoc:SetBagAndSlot(ctx.bag, ctx.slot)
    return slotLoc
end

-- The level the slot shows; offline items only have their link
local function ItemLevel(ctx)
    if ctx.offline then return ctx.link and C_Item.GetDetailedItemLevelInfo(ctx.link) or nil end
    local I = ns._bagsInternals
    if I and I.GetItemLevelAtLocation then return I.GetItemLevelAtLocation(SlotLoc(ctx), ctx.link) end
    return ctx.link and C_Item.GetDetailedItemLevelInfo(ctx.link) or nil
end

local BIND = Enum.ItemBind
local WUE_BIND = BIND.ToBnetAccountUntilEquipped

local function BindMatch(ctx, k)
    local f = ItemFacts(ctx)
    if not f then return nil end
    local bt = f.bindType
    if k == "bop" then return bt == BIND.OnAcquire end
    if k == "boa" then return bt == BIND.ToWoWAccount end
    local bound = ctx.info and ctx.info.isBound
    local typeWue = WUE_BIND ~= nil and bt == WUE_BIND
    local acct = bt == BIND.ToWoWAccount or bt == BIND.ToBnetAccount or typeWue
    if k == "soulbound" then return bound and not acct or false end
    if k == "warbound" then return bound and acct or false end
    if bound then return false end
    -- WuE reads as OnEquip from GetItemInfo; the account check tells it from BoE
    local wue = typeWue
    if not wue and C_Item.IsBoundToAccountUntilEquip then
        local loc = SlotLoc(ctx)
        wue = C_Item.DoesItemExist(loc) and C_Item.IsBoundToAccountUntilEquip(loc) or false
    end
    if k == "wue" then return wue end
    return not wue and bt == BIND.OnEquip
end

Define({ id = "binding", kind = "enum", needs = "live", label = EllesmereUI.L("Binding"),
    cases = { { id = "bop", needs = "slot" }, { id = "boe" }, { id = "wue" }, { id = "boa", needs = "slot" },
              { id = "soulbound" }, { id = "warbound" } },
    test = BindMatch,
    group = EllesmereUI.L("Binding"), example = "binding:boe ilvl>=600",
    help = EllesmereUI.L("How the item binds: bop, boe, wue (warbound until equipped), boa, soulbound or warbound.") })

-- Enum maps are built from {name, raw} pairs; one name may carry several raw values
local function EnumDef(list)
    local names, map = {}, {}
    for _, p in ipairs(list) do
        if not map[p[1]] then names[#names + 1] = p[1]; map[p[1]] = {} end
        local m = map[p[1]]
        m[#m + 1] = p[2]
    end
    return names, map
end

do
    local names, map = EnumDef({ { "cloth", 1 }, { "leather", 2 }, { "mail", 3 }, { "plate", 4 } })
    Define({ id = "armor", kind = "enum", label = EllesmereUI.L("Armor Type"), values = names, map = map,
        classes = { [IC_ARMOR] = true },
        get = function(ctx)
            local c, s = Instant(ctx)
            return c == IC_ARMOR and s or false
        end,
        group = EllesmereUI.L("Type"), example = "armor:plate ilvl>=600",
        help = EllesmereUI.L("Armor type: cloth, leather, mail or plate.") })

    local typeNames, typeMap = EnumDef({
        { "consumable", 0 }, { "container", 1 }, { "weapon", 2 }, { "gem", 3 }, { "armor", 4 },
        { "reagent", 5 }, { "projectile", 6 }, { "tradegoods", 7 }, { "enhancement", 8 },
        { "recipe", 9 }, { "quiver", 11 }, { "quest", 12 }, { "key", 13 }, { "misc", 15 },
        { "glyph", 16 }, { "battlepet", 17 }, { "token", 18 }, { "profession", 19 }, { "housing", 20 },
    })
    Define({ id = "type", kind = "enum", raw = true, label = EllesmereUI.L("Item Type"), values = typeNames, map = typeMap,
        get = function(ctx) return Instant(ctx) or false end,
        group = EllesmereUI.L("Type"), example = "type:recipe,glyph",
        help = EllesmereUI.L("Item class, or the game's class number. Separate several with commas."),
        classes = function(arg)
            local set = {}
            for _, v in ipairs(arg.values) do
                for _, c in ipairs(typeMap[v] or { v }) do set[c] = true end
            end
            return set
        end })

    -- raw value = classID * 256 + subclassID
    local W, A, C, T = IC_WEAPON * 256, IC_ARMOR * 256, (IC.Consumable or 0) * 256, (IC.Tradegoods or 7) * 256
    local subNames, subMap = EnumDef({
        { "axe1h", W + 0 }, { "axe2h", W + 1 }, { "bow", W + 2 }, { "gun", W + 3 }, { "mace1h", W + 4 },
        { "mace2h", W + 5 }, { "polearm", W + 6 }, { "sword1h", W + 7 }, { "sword2h", W + 8 },
        { "warglaive", W + 9 }, { "staff", W + 10 }, { "fist", W + 13 }, { "dagger", W + 15 },
        { "thrown", W + 16 }, { "crossbow", W + 18 }, { "wand", W + 19 }, { "fishingpole", W + 20 },
        { "cloth", A + 1 }, { "leather", A + 2 }, { "mail", A + 3 }, { "plate", A + 4 },
        { "cosmetic", A + 5 }, { "shield", A + 6 }, { "libram", A + 7 }, { "idol", A + 8 },
        { "totem", A + 9 }, { "sigil", A + 10 }, { "relic", A + 11 },
        { "potion", C + 1 }, { "elixir", C + 2 }, { "flask", C + 3 }, { "scroll", C + 4 },
        { "food", C + 5 }, { "bandage", C + 7 }, { "rune", C + 9 },
        { "parts", T + 1 }, { "jewelcrafting", T + 4 }, { "cloth", T + 5 }, { "leather", T + 6 },
        { "metal", T + 7 }, { "cooking", T + 8 }, { "herb", T + 9 }, { "elemental", T + 10 },
        { "enchanting", T + 12 }, { "inscription", T + 16 }, { "optional", T + 18 },
        { "finishing", T + 19 },
    })
    Define({ id = "subtype", kind = "enum", raw = true, label = EllesmereUI.L("Subtype"), values = subNames, map = subMap,
        get = function(ctx)
            local c, s = Instant(ctx)
            return c and c * 256 + (s or 0) or false
        end,
        group = EllesmereUI.L("Type"), example = "subtype:sword1h,dagger",
        help = EllesmereUI.L("Item subclass, such as sword1h, potion or herb, or the game's number: class * 256 + subclass. cloth and leather match both armor and trade goods.") })

    local slotNames, slotMap = EnumDef({
        { "head", "INVTYPE_HEAD" }, { "neck", "INVTYPE_NECK" }, { "shoulder", "INVTYPE_SHOULDER" },
        { "shirt", "INVTYPE_BODY" }, { "chest", "INVTYPE_CHEST" }, { "chest", "INVTYPE_ROBE" },
        { "waist", "INVTYPE_WAIST" }, { "legs", "INVTYPE_LEGS" }, { "feet", "INVTYPE_FEET" },
        { "wrist", "INVTYPE_WRIST" }, { "hands", "INVTYPE_HAND" }, { "finger", "INVTYPE_FINGER" },
        { "trinket", "INVTYPE_TRINKET" }, { "back", "INVTYPE_CLOAK" }, { "onehand", "INVTYPE_WEAPON" },
        { "twohand", "INVTYPE_2HWEAPON" }, { "mainhand", "INVTYPE_WEAPONMAINHAND" },
        { "offhand", "INVTYPE_WEAPONOFFHAND" }, { "offhand", "INVTYPE_HOLDABLE" },
        { "shield", "INVTYPE_SHIELD" }, { "ranged", "INVTYPE_RANGED" }, { "ranged", "INVTYPE_RANGEDRIGHT" },
        { "ranged", "INVTYPE_THROWN" }, { "relic", "INVTYPE_RELIC" }, { "tabard", "INVTYPE_TABARD" },
        { "bag", "INVTYPE_BAG" }, { "quiver", "INVTYPE_QUIVER" }, { "ammo", "INVTYPE_AMMO" },
    })
    Define({ id = "slot", kind = "enum", label = EllesmereUI.L("Slot"), values = slotNames, map = slotMap,
        get = function(ctx)
            local _, _, loc = Instant(ctx)
            return loc or false
        end,
        group = EllesmereUI.L("Type"), example = "slot:finger,trinket",
        help = EllesmereUI.L("Equipment slot. Separate several with commas.") })

    local QUALITY = { "poor", "common", "uncommon", "rare", "epic", "legendary", "artifact", "heirloom" }
    local qList = {}
    for i, n in ipairs(QUALITY) do qList[i] = { n, i - 1 } end
    local qNames, qMap = EnumDef(qList)
    Define({ id = "quality", kind = "enum", needs = "item", label = EllesmereUI.L("Quality"), values = qNames, map = qMap,
        get = function(ctx)
            local q = ctx.quality
            if q ~= nil then return q end
            local f = ItemFacts(ctx)
            return f and f.q
        end,
        group = EllesmereUI.L("Quality"), example = "quality:rare,epic",
        help = EllesmereUI.L("Item quality. Separate several with commas.") })
end

do
    -- items whose own data has the expansion wrong
    local OVERRIDES = { [180653] = 11 }

    -- expansion ID or nil (uncached), true second for the 254/255 classic sentinels; byIlvl false: no ilvl 180+ Midnight guess
    function Rules.ExpansionOf(link, byIlvl)
        if not link then return nil end
        local _, _, _, ilvl, _, _, _, _, _, _, _, _, _, _, expID = GetItemInfo(link)
        if byIlvl ~= false and ilvl and ilvl >= 180 then return 11 end
        local itemID = tonumber(link:match("item:(%d+)")) or tonumber(link:match("keystone:(%d+)"))
        local id = tonumber(itemID and OVERRIDES[itemID] or expID)
        if id == nil then return nil end
        if id == 254 or id == 255 then return 0, true end
        return id
    end

    local names, map = EnumDef({
        { "classic", 0 }, { "tbc", 1 }, { "wotlk", 2 }, { "cata", 3 }, { "mop", 4 }, { "wod", 5 },
        { "legion", 6 }, { "bfa", 7 }, { "sl", 8 }, { "df", 9 }, { "tww", 10 }, { "midnight", 11 },
    })
    Define({ id = "expansion", kind = "enum", raw = true, needs = "item", avail = Retail, label = EllesmereUI.L("Expansion"),
        values = names, map = map,
        get = function(ctx)
            local f = ItemFacts(ctx)
            if not f or f.pet then return nil end
            return Rules.ExpansionOf(ctx.link) or false
        end,
        group = EllesmereUI.L("Item"), example = "expansion:tww,midnight",
        help = EllesmereUI.L("Expansion the item comes from: classic, tbc, wotlk, cata, mop, wod, legion, bfa, sl, df, tww, midnight.") })
end

Define({ id = "id", kind = "id", label = EllesmereUI.L("Item ID"),
    get = function(ctx) return ItemID(ctx) or false end,
    group = EllesmereUI.L("Item"), example = "id:6948,141605",
    help = EllesmereUI.L("Item ID. Separate several with commas.") })

Define({ id = "name", kind = "text", needs = "item", label = EllesmereUI.L("Name"),
    get = FromFacts(function(f) return Rules.Lower(f.name or "") end),
    group = EllesmereUI.L("Item"), example = 'name:"hearth stone"',
    help = EllesmereUI.L("Part of the item name, in the game's language. Quote values with spaces, hyphens or apostrophes.") })

Define({ id = "ilvl", kind = "num", needs = "slot", label = EllesmereUI.L("Item Level"),
    get = function(ctx)
        local lv = ItemLevel(ctx)
        if lv then return lv end
        if not ItemFacts(ctx) then return nil end
        return false
    end,
    group = EllesmereUI.L("Item"), example = "ilvl>=600",
    help = EllesmereUI.L("Item level: ilvl:600, a range such as ilvl:600-650, or compared with > >= < <=.") })

Define({ id = "count", kind = "num", needs = "slot", label = EllesmereUI.L("Stack Size"),
    get = function(ctx)
        local info = ctx.info
        return info and info.stackCount or nil
    end,
    group = EllesmereUI.L("Item"), example = "count>=20",
    help = EllesmereUI.L("Stack size of the slot.") })

Define({ id = "vendor", kind = "money", needs = "item", label = EllesmereUI.L("Vendor Price"),
    get = FromFacts(function(f) return f.sellPrice or false end),
    group = EllesmereUI.L("Item"), example = "vendor>=1g50s",
    help = EllesmereUI.L("Vendor sell price of one item, compared with > >= < <=, in g, s and c (1g50s); a bare number is copper.") })

Define({ id = "reqlevel", kind = "num", needs = "item", optional = true, label = EllesmereUI.L("Required Level"),
    get = FromFacts(function(f)
        local lv = f.minLevel
        return type(lv) == "number" and lv > 1 and lv or false
    end),
    group = EllesmereUI.L("Item"), example = "reqlevel>=70",
    help = EllesmereUI.L("Character level the item requires: reqlevel:70, a range such as reqlevel:60-70, or compared with > >= < <=.") })

Define({ id = "level", kind = "num", needs = "player", deps = { "level" }, label = EllesmereUI.L("Character Level"),
    get = function() return UnitLevel("player") end,
    group = EllesmereUI.L("Item"), example = "reqlevel>=0.8*level",
    help = EllesmereUI.L("Your character's level, mostly compared with reqlevel: reqlevel>=0.8*level keeps items made for your current level. No answer in offline bags.") })

do
    local names, map = EnumDef({
        { "explorer", "Explorer" }, { "adventurer", "Adventurer" }, { "veteran", "Veteran" },
        { "champion", "Champion" }, { "hero", "Hero" }, { "myth", "Myth" },
    })
    Define({ id = "track", kind = "enum", needs = "item", optional = true, label = EllesmereUI.L("Upgrade Track"),
        values = names, map = map,
        avail = function() return Retail() and C_Item.GetItemUpgradeInfo ~= nil end,
        get = function(ctx)
            local key = EllesmereUI.GetUpgradeTrackKey
            local k = key and ctx.link and key(ctx.link)
            if k then return k end
            if not ItemFacts(ctx) then return nil end
            return false
        end,
        group = EllesmereUI.L("Item"), example = "track:hero,myth",
        help = EllesmereUI.L("Upgrade track: explorer, adventurer, veteran, champion, hero, myth.") })
end

Rules.WatchEvents("level", { "PLAYER_LEVEL_UP" })
Rules.WatchEvents("usable", { "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }, true)

Define({ id = "equipset", kind = "text", needs = "slot", deps = { "sets" }, optional = true,
    label = EllesmereUI.L("Equipment Set"),
    avail = function() return C_EquipmentSet ~= nil end,
    get = function(ctx)
        local cm = _G.EUI_CategoryManager
        if not cm then return nil end
        -- another character's sets are unknown here
        if ctx.offline and not cm:OwnSavedSets() then return nil end
        local names = cm:GetSetNamesAt(ctx.bag, ctx.slot, ItemID(ctx))
        return names and #names > 0 and names or false
    end,
    group = EllesmereUI.L("Item"), example = 'equipset:"tank"',
    help = EllesmereUI.L("Part of the name of an equipment set the item is in.") })

local function ToyAPI() return C_ToyBox ~= nil and C_ToyBox.GetToyInfo ~= nil end
local function MountAPI() return C_MountJournal ~= nil and C_MountJournal.GetMountFromItem ~= nil end
local function PetAPI() return C_PetJournal ~= nil and C_PetJournal.GetPetInfoByItemID ~= nil end
local function TransmogAPI()
    return C_TransmogCollection ~= nil and C_TransmogCollection.PlayerHasTransmogByItemInfo ~= nil
end
local function AnyCollectAPI() return ToyAPI() or MountAPI() or PetAPI() or TransmogAPI() end

local function IsToy(id) return ToyAPI() and C_ToyBox.GetToyInfo(id) ~= nil end
local function MountOf(id) return MountAPI() and C_MountJournal.GetMountFromItem(id) or nil end
-- caged pets: the species is in the link, no item data needed
local function LinkSpecies(ctx) return ctx.link and tonumber(ctx.link:match("battlepet:(%d+)")) end
local function SpeciesOf(id) return PetAPI() and id and select(13, C_PetJournal.GetPetInfoByItemID(id)) or nil end
local function PetCollected(species)
    return C_PetJournal ~= nil and (C_PetJournal.GetNumCollectedInfo(species) or 0) > 0
end

local NO_LOOK = { INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_NECK = true,
                  INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true, [""] = true }

-- true / false for a collectible item, "none" for any other; nil while unloaded
local function Collected(ctx)
    local linked = LinkSpecies(ctx)
    if linked then return PetCollected(linked) end
    local id = ItemID(ctx)
    local f = ItemFacts(ctx)
    if not f then return nil end
    if id and IsToy(id) then return PlayerHasToy ~= nil and PlayerHasToy(id) == true end
    local mount = id and MountOf(id)
    if mount then return select(11, C_MountJournal.GetMountInfoByID(mount)) == true end
    local species = SpeciesOf(id)
    if species then return PetCollected(species) end
    if f.isGear and not NO_LOOK[f.equipLoc or ""] and TransmogAPI() then
        return C_TransmogCollection.PlayerHasTransmogByItemInfo(ctx.link) == true
    end
    return "none"
end

Rules.WatchEvents("collect", {
    { ToyAPI, "NEW_TOY_ADDED" }, { ToyAPI, "TOYS_UPDATED" }, { MountAPI, "NEW_MOUNT_ADDED" },
    { PetAPI, "NEW_PET_ADDED" }, { PetAPI, "PET_JOURNAL_PET_DELETED" },
    { TransmogAPI, "TRANSMOG_COLLECTION_SOURCE_ADDED" },
    { TransmogAPI, "TRANSMOG_COLLECTION_SOURCE_REMOVED" },
})

do
    local KIND = {
        toy = function(_, id) return id and IsToy(id) end,
        mount = function(_, id) return id and MountOf(id) end,
        pet = function(ctx, id) return Instant(ctx) == IC_BATTLEPET or SpeciesOf(id) end,
    }
    Define({ id = "collection", kind = "enum", needs = "item", label = EllesmereUI.L("Collection"),
        cases = { { id = "toy", avail = ToyAPI }, { id = "mount", avail = MountAPI },
                  { id = "pet", avail = function() return PetAPI() or Enum.ItemClass.Battlepet ~= nil end } },
        test = function(ctx, k)
            if LinkSpecies(ctx) then return k == "pet" end
            local itemID = ItemID(ctx)
            if not ItemFacts(ctx) then return nil end
            return KIND[k](ctx, itemID) and true or false
        end,
        group = EllesmereUI.L("Collections"), example = "collection:mount,pet",
        help = EllesmereUI.L("Collectible kind: toy, mount or pet.") })
end

do
    local function AuctionatorAPI()
        local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
        return api and api.GetAuctionPriceByItemLink and api or nil
    end
    local function TSM()
        local t = _G.TSM_API
        return t and t.ToItemString and t.GetCustomPriceValue and t or nil
    end
    local function Avail() return AuctionatorAPI() ~= nil or TSM() ~= nil end
    local function Price(link)
        local api = AuctionatorAPI()
        if api then
            local ok, v = pcall(api.GetAuctionPriceByItemLink, "EllesmereUI", link)
            return ok and type(v) == "number" and v > 0 and v or nil
        end
        local t = TSM()
        if not t then return nil end
        local ok, v = pcall(function() return t.GetCustomPriceValue("DBMarket", t.ToItemString(link)) end)
        return ok and type(v) == "number" and v > 0 and v or nil
    end

    -- Auctionator signals its updates (WatchDep below); TSM prices change without a signal
    Define({ id = "auction", kind = "money", needs = "item", volatile = AuctionatorAPI() == nil, deps = { "auction" }, optional = true,
        label = EllesmereUI.L("Auction Price"), avail = Avail,
        get = function(ctx)
            if not ctx.link or not ItemFacts(ctx) then return nil end
            return Price(ctx.link) or false
        end,
        group = EllesmereUI.L("Item"), example = "auction>=2*vendor",
        help = EllesmereUI.L("Auction price of one item from Auctionator or TradeSkillMaster (market value), compared with > >= < <=, in g, s and c (1g50s).") })

    -- Auctionator has no unregister, so the callback is added once, when a rule first needs it
    Rules.WatchDep("auction", function()
        local api = AuctionatorAPI()
        if not (api and api.RegisterForDBUpdate) then return end
        pcall(api.RegisterForDBUpdate, "EllesmereUI", function() Rules.NotifySoon("auction") end)
    end)
end

do
    local SKILLS = {
        { "alchemy", 171 }, { "blacksmithing", 164 }, { "enchanting", 333 }, { "engineering", 202 },
        { "herbalism", 182 }, { "inscription", 773 }, { "jewelcrafting", 755 }, { "leatherworking", 165 },
        { "mining", 186 }, { "skinning", 393 }, { "tailoring", 197 }, { "cooking", 185 },
        { "fishing", 356 }, { "firstaid", 129 }, { "archaeology", 794 },
    }
    local keys = {}
    for i, s in ipairs(SKILLS) do keys[i] = s[1] end
    local TIP = C_TooltipInfo
    local DisplayName = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
    local FMT = ITEM_MIN_SKILL

    local function Avail() return TIP ~= nil and TIP.GetHyperlink ~= nil and DisplayName ~= nil and type(FMT) == "string" end

    local pattern, names
    local function Pattern()
        if pattern then return pattern end
        local p = FMT:gsub("%%%d*%$?s", "\1"):gsub("%%%d*%$?d", "\2")
        p = p:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
        pattern = "^" .. p:gsub("\1", "(.-)"):gsub("\2", "(%%d+)") .. "$"
        return pattern
    end

    -- Localized profession names; nil until the client has any of them
    local function Names()
        if names then return names end
        local out = {}
        for _, s in ipairs(SKILLS) do
            local n = DisplayName(s[2])
            if type(n) == "string" and n ~= "" then out[#out + 1] = { s[1], n } end
        end
        if #out == 0 then return nil end
        names = out
        return names
    end

    local reqs = {}
    -- { key, level } of the item's profession requirement, false for none, nil while unknown
    local function Req(ctx)
        local id = ItemID(ctx)
        if not id or not ctx.link then return nil end
        local r = reqs[id]
        if r ~= nil then return r end
        if not ItemFacts(ctx) then return nil end
        local data = TIP.GetHyperlink(ctx.link)
        local lines, list = data and data.lines, Names()
        if not lines or #lines == 0 or not list then return nil end
        r = false
        local pat = Pattern()
        for _, line in ipairs(lines) do
            local name, lv = (line.leftText or ""):match(pat)
            if name then
                for _, s in ipairs(list) do
                    if name:find(s[2], 1, true) then r = { s[1], tonumber(lv) } break end
                end
                if r then break end
            end
        end
        reqs[id] = r
        return r
    end

    Define({ id = "skill", kind = "enum", needs = "tooltip", optional = true, label = EllesmereUI.L("Profession"),
        values = keys, avail = Avail,
        get = function(ctx)
            local r = Req(ctx)
            if not r then return r end
            return r[1]
        end,
        group = EllesmereUI.L("Item"), example = "skill:tailoring skilllevel>=300",
        help = EllesmereUI.L("Profession the item requires, read from its tooltip.") })

    Define({ id = "skilllevel", kind = "num", needs = "tooltip", label = EllesmereUI.L("Profession Level"), avail = Avail,
        get = function(ctx)
            local r = Req(ctx)
            if not r then return r end
            return r[2] or false
        end,
        group = EllesmereUI.L("Item"), example = "skilllevel>=300",
        help = EllesmereUI.L("Profession skill the item requires, read from its tooltip.") })
end

Define({ id = "maxstack", kind = "num", needs = "item", label = EllesmereUI.L("Max Stack"),
    get = FromFacts(function(f) return type(f.maxStack) == "number" and f.maxStack > 0 and f.maxStack or false end),
    group = EllesmereUI.L("Item"), example = "type:quest maxstack>=100",
    help = EllesmereUI.L("How many of the item fit in one stack: maxstack:1, a range such as maxstack:20-200, or compared with > >= < <=.") })

Define({ id = "itemset", kind = "text", needs = "item", optional = true, label = EllesmereUI.L("Item Set"),
    avail = function() return C_Item.GetItemSetInfo ~= nil end,
    get = FromFacts(function(f)
        local id = type(f.setID) == "number" and f.setID > 0 and f.setID
        if not id then return false end
        local name = C_Item.GetItemSetInfo(id)
        if type(name) ~= "string" then return nil end
        return Rules.Lower(name)
    end),
    group = EllesmereUI.L("Item"), example = 'itemset:"wrath"',
    help = EllesmereUI.L("Part of the name of the item set (tier set) the item belongs to, in the game's language.") })

do
    local function CanUseAPI() return C_PlayerInfo ~= nil and C_PlayerInfo.CanUseItem ~= nil end
    local recent = {}
    Define({ id = "is", kind = "enum", label = EllesmereUI.L("Status"),
        cases = {
            { id = "usable", needs = "player", deps = { "usable" }, avail = CanUseAPI, test = function(ctx)
                if ctx.link and ctx.link:find("battlepet:", 1, true) then return nil end
                local id = ItemID(ctx)
                if not id or not ItemFacts(ctx) then return nil end
                return C_PlayerInfo.CanUseItem(id) and true or false
            end },
            -- the game's Quest Item flag alone: quest starters carry only a questID
            { id = "questitem", needs = "live", test = function(ctx)
                if not (ctx.bag and ctx.slot) then return nil end
                local info = C_Container.GetContainerItemQuestInfo(ctx.bag, ctx.slot)
                return info ~= nil and info.isQuestItem == true
            end },
            { id = "pinned", volatile = true, test = function(ctx)
                local I = ns._bagsInternals
                local set = I and I.PinnedItems and I.PinnedItems(false)
                return ns.IsItemPinned ~= nil and ns.IsItemPinned(set, ctx.link, ItemID(ctx)) and true or false
            end },
            { id = "new", needs = "live", volatile = true, test = function(ctx)
                local bags = _G.EUI_Bags
                if not (bags and bags.IsRecentEntry) then return false end
                recent.info, recent.bag, recent.slot = ctx.info, ctx.bag, ctx.slot
                return bags.IsRecentEntry(recent) and true or false
            end },
            { id = "collected", needs = "item", deps = { "collect" }, avail = AnyCollectAPI, test = function(ctx)
                local c = Collected(ctx)
                if c == nil then return nil end
                return c == true
            end },
            { id = "uncollected", needs = "item", deps = { "collect" }, avail = AnyCollectAPI, test = function(ctx)
                local c = Collected(ctx)
                if c == nil then return nil end
                return c == false
            end },
            { id = "equippable", needs = "item", test = function(ctx)
                if not ctx.link then return nil end
                return C_Item.IsEquippableItem(ctx.link) and true or false
            end },
            { id = "reagent", needs = "item", test = FromFacts(function(f) return f.reagent == true end) },
            { id = "junk", needs = "item", volatile = true, test = function(ctx)
                local cm = _G.EUI_CategoryManager
                if not cm then return false end
                local q = ctx.quality
                if q == nil then
                    local f = ItemFacts(ctx)
                    if not f then return nil end
                    q = f.q
                end
                return cm:IsJunk(ItemID(ctx), q, ctx.owner) and true or false
            end },
        },
        group = EllesmereUI.L("Item"), example = "is:uncollected binding:boe",
        help = EllesmereUI.L("usable (by this character), questitem (items the game marks Quest Item), equippable, reagent (crafting reagents of any item type), pinned, new (Recent Items), collected or uncollected (toys, mounts, pets and this item's appearance source), junk (in a category rule it matches only while the Junk category is hidden: a shown Junk keeps its items).") })
end

Define({ id = "has", kind = "enum", label = EllesmereUI.L("Has"), cases = Rules.Optional,
    group = EllesmereUI.L("Item"), example = "has:itemset and not has:auction",
    help = EllesmereUI.L("The item has any value for the field, such as has:itemset or has:skill.") })
