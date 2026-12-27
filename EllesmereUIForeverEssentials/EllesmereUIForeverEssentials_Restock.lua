if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_Restock.lua  (WoW Forever only)
--  Restock at Vendors: opening a merchant buys your class reagents, water and
--  ammo back up to the amount set for your class. Water and ammo count every
--  item of their kind and buy the best one your level can use among those the
--  merchant sells (ammo: arrows or bullets, by the equipped weapon); Best
--  Rank Only buys and counts nothing below your level's best rank. Only
--  goods sold for gold, within Gold per Visit and your money. Holding Shift
--  while the merchant opens skips it.
--  One purchase at a time, the next once the bags show the last; the merchant
--  closing, a red error (full bags) or a drop in the count ends the run.
-------------------------------------------------------------------------------
local _, module = ...
local floor, min, max, ceil = math.floor, math.min, math.max, math.ceil

-- Settings live in EllesmereUIDB.restock:
--   enabled, maxSpend (gold per merchant visit)
--   classes  { [classFile] = { [key] = { on = true, keep = n, best = true } } }:
--            key is an entry's itemID or group key; unset reads off at the
--            entry's keep; best (Best Rank Only) is for water and ammo
local DEFAULTS = { enabled = false, maxSpend = 20 }
local F = module.Feature("restock", DEFAULTS)
local Get, Enabled = F.Get, F.Enabled

-------------------------------------------------------------------------------
--  Goods
-------------------------------------------------------------------------------
-- A group lists { itemID, required level } from worst to best; extra items
-- count toward it but are never bought (conjured, crafted or rarely sold).
local WATER = { key = "water", label = "Water", keep = 40, max = 200, step = 5,
    items = { {159, 1}, {1179, 5}, {1205, 15}, {1708, 25}, {1645, 35}, {8766, 45} },
    extra = { {5350, 1}, {2288, 5}, {2136, 15}, {3772, 25}, {8077, 35}, {8078, 45}, {8079, 55}, {231778, 55},
        {17404, 5}, {252027, 5}, {19299, 15}, {17405, 25}, {19300, 35}, {13724, 45}, {13813, 45},
        {287964, 45}, {19301, 51}, {18300, 55}, {19318, 55} } }  -- 287964: Morning Glory Dew that asks no level
local AMMO = { key = "ammo", label = "Ammo", keep = 1000, max = 3000, step = 100 }
local ARROWS = { items = { {2512, 1}, {2515, 10}, {3030, 25}, {11285, 40} },
    extra = { {19316, 51}, {18042, 52}, {12654, 54}, {274387, 60} } }
local BULLETS = { items = { {2516, 1}, {2519, 10}, {3033, 25}, {11284, 40} },
    extra = { {8067, 5}, {8068, 15}, {8069, 30}, {10512, 37}, {10513, 44}, {11630, 47}, {19317, 51}, {15997, 52}, {13377, 56}, {274388, 60} } }

local function Item(id, label, keep)
    return { key = id, id = id, label = label, keep = keep, max = 200, step = 1 }
end

-- Vendor-sold class goods. Vanilla poisons are crafted, so rogues restock
-- their vials and poison ingredients.
local GOODS = {
    MAGE = { WATER, Item(17020, "Arcane Powder", 20), Item(17031, "Rune of Teleportation", 5),
        Item(17032, "Rune of Portals", 5), Item(17056, "Light Feather", 10) },
    PRIEST = { WATER, Item(17028, "Holy Candle", 20), Item(17029, "Sacred Candle", 20),
        Item(17056, "Light Feather", 10) },
    PALADIN = { WATER, Item(21177, "Symbol of Kings", 100), Item(17033, "Symbol of Divinity", 5) },
    DRUID = { WATER, Item(17021, "Wild Berries", 20), Item(17026, "Wild Thornroot", 20),
        Item(17034, "Maple Seed", 5), Item(17035, "Stranglethorn Seed", 5), Item(17036, "Ashwood Seed", 5),
        Item(17037, "Hornbeam Seed", 5), Item(17038, "Ironwood Seed", 5) },
    SHAMAN = { WATER, Item(17030, "Ankh", 5), Item(17057, "Shiny Fish Scales", 10),
        Item(17058, "Fish Oil", 10) },
    WARLOCK = { WATER, Item(5565, "Infernal Stone", 5), Item(16583, "Demonic Figurine", 5) },
    HUNTER = { WATER, AMMO },
    ROGUE = { AMMO, Item(5140, "Flash Powder", 20), Item(3371, "Empty Vial", 20),
        Item(3372, "Leaded Vial", 20), Item(8925, "Crystal Vial", 20), Item(2928, "Dust of Decay", 20),
        Item(2930, "Essence of Pain", 20), Item(5173, "Deathweed", 20), Item(8923, "Essence of Agony", 20),
        Item(8924, "Dust of Deterioration", 20) },
    WARRIOR = { AMMO },
}
local NONE = {}

-- The player's class goods and class file.
local function ClassGoods()
    local _, class = UnitClass("player")
    return GOODS[class] or NONE, class
end

local function Setting(class, entry)
    local classes = F.Read().classes
    local c = classes and classes[class]
    return c and c[entry.key]
end

local function Wanted(class, entry)
    local s = Setting(class, entry)
    return s ~= nil and s.on == true
end

local function Keep(class, entry)
    local s = Setting(class, entry)
    return s and s.keep or entry.keep
end

local function BestOnly(class, entry)
    local s = Setting(class, entry)
    return s ~= nil and s.best == true
end

local function SetEntry(class, entry, field, v)
    local cfg = F.Cfg()
    cfg.classes = cfg.classes or {}
    local c = cfg.classes[class]
    if not c then
        c = {}
        cfg.classes[class] = c
    end
    local s = c[entry.key]
    if not s then
        s = {}
        c[entry.key] = s
    end
    s[field] = v
end

-- The item's name in the client's language once cached; until then the
-- English one, with the data requested.
local function Name(entry)
    if entry == WATER then return EllesmereUI.L("Water") end
    if entry == AMMO then return EllesmereUI.L("Ammo") end
    local name = C_Item.GetItemNameByID(entry.id)
    if name then return name end
    C_Item.RequestLoadItemDataByID(entry.id)
    return entry.label
end

-------------------------------------------------------------------------------
--  Planning
-------------------------------------------------------------------------------
-- Whether the game uses ammo at all (Blizzard's character sheet asks the same).
local function AmmoUsed()
    return C_PaperDollInfo.AmmoNeeded() ~= false
end

-- Ammo follows the equipped bow, crossbow or gun; nothing without one, or
-- while the game uses no ammo.
local function Group(entry)
    if entry ~= AMMO then return entry end
    if not AmmoUsed() then return nil end
    local id = GetInventoryItemID("player", INVSLOT_RANGED)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    if classID ~= Enum.ItemClass.Weapon then return nil end
    local WS = Enum.ItemWeaponSubclass
    if subclassID == WS.Guns then return BULLETS end
    if subclassID == WS.Bows or subclassID == WS.Crossbow then return ARROWS end
end

-- How many the bags hold, and the item to buy when the merchant sells one.
-- best: only your level's best rank is bought, and only it or better counts.
local function Holding(entry, sold, level, best)
    if entry.id then
        return C_Item.GetItemCount(entry.id), sold[entry.id] and entry.id
    end
    local group = Group(entry)
    if not group then return 0, nil end
    local have, pick, rank = 0, nil, 0
    for _, it in ipairs(group.items) do
        if level >= it[2] and (best or sold[it[1]]) then pick, rank = it[1], it[2] end
    end
    local function Count(list)
        for _, it in ipairs(list) do
            if not best or (it[2] >= rank and it[2] <= level) then
                have = have + C_Item.GetItemCount(it[1])
            end
        end
    end
    Count(group.items)
    Count(group.extra)
    return have, sold[pick] and pick
end

local queue, head = {}, 0   -- purchases: { index, id, n, unit } (unit: copper per item)
local job                   -- the purchase on its way (a queue record, plus base and last counts)
local bought, order = {}, {} -- items landed this visit by itemID, in the order bought
local spent = 0

-- Fills the queue for this merchant. Returns why gold cut it short:
-- "money", "cap" or nil.
local function Plan()
    wipe(queue)
    head = 0
    local goods, class = ClassGoods()
    local sold = {}
    for i = 1, GetMerchantNumItems() do
        local id = GetMerchantItemID(i)
        if id and not sold[id] then sold[id] = i end
    end
    local level = UnitLevel("player")
    local cap = Get("maxSpend") * 10000
    local money = GetMoney()
    local budget = min(money, cap)
    local short
    for _, entry in ipairs(goods) do
        if Wanted(class, entry) then
            local have, id = Holding(entry, sold, level, BestOnly(class, entry))
            local need = Keep(class, entry) - have
            local index = id and need > 0 and sold[id]
            local info = index and C_MerchantFrame.GetItemInfo(index)
            if info and not info.hasExtendedCost and info.price > 0 then
                local step = max(info.stackCount or 1, 1)
                local bundles = ceil(need / step)
                if info.numAvailable >= 0 then bundles = min(bundles, info.numAvailable) end
                local afford = floor(budget / info.price)
                if afford < bundles then
                    bundles = afford
                    short = money < cap and "money" or "cap"
                end
                if bundles > 0 then
                    budget = budget - bundles * info.price
                    local chunk = max(floor((GetMerchantItemMaxStack(index) or step) / step) * step, step)
                    local items = bundles * step
                    while items > 0 do
                        local n = min(items, chunk)
                        queue[#queue + 1] = { index = index, id = id, n = n, unit = info.price / step }
                        items = items - n
                    end
                end
            end
        end
    end
    return short
end

-------------------------------------------------------------------------------
--  Buying
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")  -- no events while the feature is off

local function Print(text)
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " .. text)
end

local function SyncEvents()
    if job then
        events:RegisterEvent("BAG_UPDATE_DELAYED")
        events:RegisterEvent("UI_ERROR_MESSAGE")
    else
        events:UnregisterEvent("BAG_UPDATE_DELAYED")
        events:UnregisterEvent("UI_ERROR_MESSAGE")
    end
end

-- Counts what of the purchase reached the bags.
local function Land(j, count)
    local got = min(max(count - j.base, 0), j.n)
    if got <= 0 then return end
    if not bought[j.id] then
        bought[j.id] = 0
        order[#order + 1] = j.id
    end
    bought[j.id] = bought[j.id] + got
    spent = spent + got * j.unit
end

local function Report()
    if #order == 0 then return end
    local parts = {}
    for i, id in ipairs(order) do
        local _, link = C_Item.GetItemInfo(id)
        parts[i] = bought[id] .. " x " .. (link or C_Item.GetItemNameByID(id) or tostring(id))
    end
    Print(EllesmereUI.Lf("Restocked %1$s for %2$s.", table.concat(parts, ", "),
        C_CurrencyInfo.GetCoinTextureString(floor(spent + 0.5))))
end

-- Ends the run and says what was bought.
local function Finish()
    local j = job
    job = nil
    if j then Land(j, C_Item.GetItemCount(j.id)) end
    wipe(queue)
    head = 0
    SyncEvents()
    Report()
    wipe(bought)
    wipe(order)
    spent = 0
end

-- Sends the next purchase while the merchant still sells the item there.
local function Next()
    head = head + 1
    local q = queue[head]
    if not q or GetMerchantItemID(q.index) ~= q.id then return Finish() end
    q.base = C_Item.GetItemCount(q.id)
    q.last = q.base
    job = q
    SyncEvents()
    BuyMerchantItem(q.index, q.n)
end

local function Step()
    local j = job
    if not j then return end
    local count = C_Item.GetItemCount(j.id)
    if count < j.last then return Finish() end
    j.last = count
    if count - j.base < j.n then return end
    Land(j, count)
    job = nil
    Next()
end

local function Start()
    local short = Plan()
    if short == "money" then
        Print(EllesmereUI.L("Not enough gold to restock everything."))
    elseif short == "cap" then
        Print(EllesmereUI.L("Gold per Visit reached: some items were not restocked."))
    end
    if #queue > 0 then Next() end
end

events:SetScript("OnEvent", function(self, event)
    if event == "MERCHANT_SHOW" then
        if job then Finish() end
        if IsShiftKeyDown() then return end
        -- The goods may arrive after the window: try once more when they do.
        if GetMerchantNumItems() == 0 then
            self:RegisterEvent("MERCHANT_UPDATE")
            return
        end
        Start()
    elseif event == "MERCHANT_UPDATE" then
        self:UnregisterEvent("MERCHANT_UPDATE")
        Start()
    elseif event == "BAG_UPDATE_DELAYED" then
        Step()
    elseif event == "MERCHANT_CLOSED" then
        self:UnregisterEvent("MERCHANT_UPDATE")
        if job then Finish() end
    else
        -- UI_ERROR_MESSAGE: a refused purchase (full bags) never stalls the run.
        Finish()
    end
end)

local function Apply()
    if Enabled() then
        events:RegisterEvent("MERCHANT_SHOW")
        events:RegisterEvent("MERCHANT_CLOSED")
        -- Names for the options page, in the client's language.
        for _, entry in ipairs((ClassGoods())) do
            if entry.id then C_Item.RequestLoadItemDataByID(entry.id) end
        end
    else
        events:UnregisterAllEvents()
        if job then Finish() end
    end
end

EllesmereUI._Restock = {
    Get = F.Get,
    Cfg = F.Cfg,
    Read = F.Read,
    Apply = Apply,
    ClassGoods = ClassGoods,
    Wanted = Wanted,
    Keep = Keep,
    BestOnly = BestOnly,
    SetEntry = SetEntry,
    Name = Name,
    AmmoUsed = AmmoUsed,
}

F.Start(Apply)
