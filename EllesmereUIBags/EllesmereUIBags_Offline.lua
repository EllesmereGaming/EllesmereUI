if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_Offline.lua
--  syndicator compatibility: other characters' bags and banks, the warband
--  bank and their gold and currencies, read from the Syndicator addon through its
--  public api (Syndicator.API). nothing is saved here: without Syndicator
--  installed the option does nothing.
--
--  the viewer reads Syndicator's data in this shape:
--    char      = { key, name, realm, class, money, currency = { [id] = qty },
--                  bags = { container... }, bank = { container... } }
--    warband   = { tabs = { container... } }
--    container = { size, name?, icon?, bag?, items = { [slot] = item string },
--                  counts = { [slot] = count } } (counts only above 1)
--  bags[i] is bag i - 1 (false when that bag slot's empty), bank[i] and
--  tabs[i] are the i-th bank tab. bag: the bag item's name, for bags 1-4.
--  bankBags[i] (forever): { link, icon, quality, id } of bank bag slot i's bag, or false.
--  key = Syndicator's "Name-Realm". a character's lists are built when first
--  shown; after Syndicator says its bags or bank changed only that part is
--  built again, on the next read.
--
--  the switch is account-wide (EllesmereUIDB.bagOfflineBank), set on the
--  Bags page (SYNDICATOR) through Offline.Set.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local ns = select(2, ...)

local _emptyP = {}
local function Acct() return _G.EllesmereUIDB or _emptyP end

local Offline = {}
ns.Offline = Offline

local function API()
    local s = _G.Syndicator
    return type(s) == "table" and type(s.API) == "table" and s.API or nil
end

-- Syndicator is loaded (the option is greyed out without it)
function Offline.Available() return API() ~= nil end
function Offline.Enabled() return Acct().bagOfflineBank == true and API() ~= nil end
local function Ready()
    local api = API()
    return api and api.IsReady and api.IsReady() or false
end

-------------------------------------------------------------------------------
--  item strings
-------------------------------------------------------------------------------
-- "item:..." for items, the whole link for anything else
local function ItemString(link)
    local s = link:match("|H(item:[^|]+)|h")
    return s or link
end
Offline.ItemString = ItemString

-- item id from a string or link (pet cages count as the cage item)
local function ItemID(s)
    local kind, id = s:match("^(%a+):(%d+)")
    if not kind then kind, id = s:match("|H(%a+):(%d+)") end
    if kind == "battlepet" then return 82800 end
    return tonumber(id)
end
Offline.ItemID = ItemID

local listeners = {}

-- key: the character that changed, "warband", or nil for everyone
local function Changed(what, key)
    for _, fn in ipairs(listeners) do fn(what, key) end
end
function Offline.OnChange(fn) listeners[#listeners + 1] = fn end

function Offline.CurrentKey()
    local api = API()
    return api and api.GetCurrentCharacter and api.GetCurrentCharacter() or nil
end

-- a class's color code, custom class colors included
local function ClassHex(class)
    local c = class and EUI.GetClassColor(class)
    return c and EUI.HexColor(c.r, c.g, c.b) or "|cffffffff"
end
Offline.ClassHex = ClassHex

-- forever has no warband bank
function Offline.HasWarband() return not EUI.IS_FOREVER end

-------------------------------------------------------------------------------
--  Syndicator containers -> ours
-------------------------------------------------------------------------------
local function LinkName(link)
    return type(link) == "string" and link:match("|h%[(.-)%]|h") or nil
end

-- one Syndicator slot list as a container, false when it has no slots
local function Convert(slots, name, icon, bag)
    if type(slots) ~= "table" or #slots == 0 then return false end
    local items, counts = {}, {}
    for slot, it in ipairs(slots) do
        local link = it.itemLink
        if type(link) == "string" then
            items[slot] = ItemString(link)
            if (it.itemCount or 1) > 1 then counts[slot] = it.itemCount end
        end
    end
    return { size = #slots, items = items, counts = counts, name = name, icon = icon, bag = bag }
end

-- true when two containers hold the same items
local function SameMap(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function Same(x, y)
    if type(x) ~= type(y) then return false end
    if type(x) ~= "table" then return x == y end
    return x.size == y.size and x.name == y.name and x.icon == y.icon and x.bag == y.bag
        and SameMap(x.items, y.items) and SameMap(x.counts, y.counts)
end

-- fill list from new containers in place, keeping the ones that did not change
local function Fill(list, new, n)
    for i = 1, math.max(n, #list) do
        local v = new[i]
        if i > n then v = nil end
        if not Same(list[i], v) then list[i] = v end
    end
end

local BAG_COUNT = 6  -- backpack, bags 1-4, reagent bag

local function BuildBags(src, list)
    local info = type(src.containerInfo) == "table" and type(src.containerInfo.bags) == "table"
        and src.containerInfo.bags or _emptyP
    local new = {}
    local bags = type(src.bags) == "table" and src.bags or _emptyP
    for i = 1, BAG_COUNT do
        -- containerInfo.bags[1-4] are the bags in slots 1-4
        local bag = (i >= 2 and i <= 5) and info[i - 1] and LinkName(info[i - 1].itemLink) or nil
        new[i] = Convert(bags[i], nil, nil, bag)
    end
    Fill(list, new, BAG_COUNT)
end

-- retail keeps bank tabs (name, icon, slots); forever a plain list of bank bags
local function BuildTabs(tabs, list)
    local new, n = {}, 0
    if type(tabs) == "table" then
        for i, t in ipairs(tabs) do
            n = i
            if type(t.slots) == "table" then
                new[i] = Convert(t.slots, t.name, t.iconTexture)
            else
                new[i] = Convert(t)
            end
        end
    end
    Fill(list, new, n)
end

local function BuildBank(src, list)
    local tabs = src.bankTabs
    if EUI.IS_FOREVER or type(tabs) ~= "table" or #tabs == 0 then
        if type(src.bank) == "table" and #src.bank > 0 then tabs = src.bank end
    end
    BuildTabs(tabs, list)
end

-- forever: the bag item in each bought bank bag slot (false when empty); a save without them has every slot empty
local function BuildBankBags(src, list, tabs)
    local info = type(src.containerInfo) == "table" and src.containerInfo.characterBank
    if type(info) ~= "table" then info = _emptyP end
    wipe(list)
    for i = 1, math.max(#info, tabs) do
        local it = info[i]
        local link = type(it) == "table" and it.itemLink
        list[i] = type(link) == "string"
            and { link = link, icon = it.iconTexture, quality = it.quality, id = it.itemID or ItemID(link) } or false
    end
end

-------------------------------------------------------------------------------
--  characters
-------------------------------------------------------------------------------
local chars = {}        -- key -> our view of that character
local stale = {}        -- key -> { bags, bank }: parts to rebuild on the next read
local warband = { tabs = {} }
local warbandStale = true

local function SyndicatorChar(key)
    local api = API()
    if not (api and key and Ready()) then return nil end
    local ok, src = pcall(api.GetByCharacterFullName, key)
    return ok and type(src) == "table" and src or nil
end

function Offline.Char(key)
    local src = SyndicatorChar(key)
    if not src then return nil end
    local c, s = chars[key], stale[key]
    if c and c.src == src and not s then return c end
    -- a new character or a new table from Syndicator: everything
    if not c or c.src ~= src then s = nil end
    local d = type(src.details) == "table" and src.details or _emptyP
    if not c then c = { key = key, bags = {}, bank = {}, bankBags = {} }; chars[key] = c end
    c.src = src
    c.name = d.character or key:match("^(.-)%-") or key
    c.realm = d.realm or d.realmNormalized or ""
    c.class = d.className
    c.money = src.money
    c.currency = type(src.currencies) == "table" and src.currencies or _emptyP
    if not s or s.bags then BuildBags(src, c.bags) end
    if not s or s.bank then
        BuildBank(src, c.bank)
        BuildBankBags(src, c.bankBags, #c.bank)
    end
    stale[key] = nil
    return c
end

function Offline.Warband()
    local api = API()
    if warbandStale and api and api.GetWarband and Ready() then
        local ok, w = pcall(api.GetWarband, 1)
        if ok and type(w) == "table" then
            BuildTabs(w.bank, warband.tabs)
            warband.money = w.money
            warbandStale = false
        end
    end
    return warband
end

function Offline.CanForget(key)
    return key ~= nil and key ~= Offline.CurrentKey()
end

-- removes the character from Syndicator (asked first, in the view)
function Offline.Forget(key)
    local api = API()
    if not (api and api.DeleteCharacter and Offline.CanForget(key)) then return end
    pcall(api.DeleteCharacter, key)
end

-- characters for the picker, by realm then name, current one flagged.
-- characters hidden in Syndicator stay out
function Offline.Characters()
    local list, api, me = {}, API(), Offline.CurrentKey()
    if not (api and api.GetAllCharacters and Ready()) then return list end
    for _, key in ipairs(api.GetAllCharacters() or _emptyP) do
        local src = SyndicatorChar(key)
        local d = src and type(src.details) == "table" and src.details
        local hidden = d and type(d.show) == "table" and d.show.inventory == false
        if d and (key == me or not hidden) then
            list[#list + 1] = { key = key, name = d.character or key, realm = d.realm or "", class = d.className, current = key == me }
        end
    end
    table.sort(list, function(a, b)
        if a.realm ~= b.realm then return a.realm < b.realm end
        return a.name < b.name
    end)
    return list
end

-------------------------------------------------------------------------------
--  Syndicator's callbacks (registered while Syndicator's there and the option's on)
-------------------------------------------------------------------------------
-- which parts a BagCacheUpdate touched: anything that isn't the bags counts
-- as the bank, and no payload means both
local function Parts(updates)
    if type(updates) ~= "table" then return true, true end
    local bags, bank = false, false
    for k, v in pairs(updates) do
        if type(v) ~= "table" or next(v) ~= nil then
            if k == "bags" then bags = true else bank = true end
        end
    end
    return bags, bank
end

local handlers = {
    BagCacheUpdate = function(_, key, updates)
        if type(key) ~= "string" then key = Offline.CurrentKey() end
        if not key then return end
        local bags, bank = Parts(updates)
        if not (bags or bank) then return end
        -- only a character that's been read has lists to rebuild
        if chars[key] then
            local s = stale[key] or {}
            s.bags, s.bank = s.bags or bags, s.bank or bank
            stale[key] = s
        end
        -- this character's own bags are live, never drawn from here
        if bank or key ~= Offline.CurrentKey() then Changed("items", key) end
    end,
    WarbandBankCacheUpdate = function()
        warbandStale = true
        Changed("items", "warband")
    end,
    CharacterDeleted = function(_, key)
        if key then chars[key], stale[key] = nil, nil else wipe(chars); wipe(stale) end
        Changed("forget")
    end,
    Ready = function()
        wipe(chars); wipe(stale); warbandStale = true
        Changed("forget")
        if Offline.SyncButton then Offline.SyncButton() end
    end,
}

local hooked = false
function Offline.Sync()
    local reg = _G.Syndicator and _G.Syndicator.CallbackRegistry
    if not (reg and reg.RegisterCallback) then return end
    local on = Offline.Enabled()
    if on == hooked then return end
    -- a registry that can't take them back keeps them; they bail while off
    if not on and not reg.UnregisterCallback then return end
    hooked = on
    for event, fn in pairs(handlers) do
        if on then
            reg:RegisterCallback(event, function(...)
                if Offline.Enabled() then fn(...) end
            end, Offline)
        else
            reg:UnregisterCallback(event, Offline)
        end
    end
    -- nothing tracked it while off, so read it all fresh next time
    if not on then wipe(chars); wipe(stale); warbandStale = true end
end

-- an options toggle (bagOfflineBank)
function Offline.Set(key, on)
    if not _G.EllesmereUIDB then return end
    _G.EllesmereUIDB[key] = on and true or nil
    Offline.Sync()
    Offline.SyncButton()
end

-- The saved bank's view: "onebag" (All Items) or "all" (All Bank Tabs); unset, the bags' default
function Offline.BankLayout()
    local p = EUI._bagsDB and EUI._bagsDB.profile
    local v = p and p.bagOfflineBankType
    if v ~= "all" and v ~= "onebag" and v ~= "multibag" then
        local bags = ns.Windows.bags
        v = bags:State("defaultView")
        if v ~= "onebag" then v = EUI._GetBagDefaultType and EUI._GetBagDefaultType(bags) end
    end
    return v == "onebag" and "onebag" or "all"
end

-- An alt's roster GUID for a "Name-Realm" key; an unmatched or ambiguous name returns the key, which no entry matches.
function Offline.RosterKey(key)
    if not key or key == Offline.CurrentKey() then return nil end
    local name, realm = key:match("^([^-]+)%-(.+)$")
    local roster = name and EUI.Chars()
    if not roster then return key end
    local forever, found = EUI.IS_FOREVER == true, nil
    for guid, e in pairs(roster) do
        if type(e) == "table" and type(e.name) == "string"
           and (e.name == name or (forever and e.name:match("^(%S+)") == name))
           and (forever or e.realmKey == realm) then
            if found then return key end
            found = guid
        end
    end
    return found or key
end

local GetItemInfo = C_Item.GetItemInfo
local pending, failed = {}, {}
local itemWatch = CreateFrame("Frame")
itemWatch:SetScript("OnEvent", function(self, _, id, ok)
    if not pending[id] then return end
    pending[id] = nil
    if not ok then failed[id] = true end
    if not next(pending) then self:UnregisterEvent("GET_ITEM_INFO_RECEIVED") end
    Changed("iteminfo")
end)

-- name, quality, icon for a saved string (pets and keystones are full links)
local function ItemData(s, id)
    local name, _, q, _, _, _, _, _, _, icon
    if s:sub(1, 5) == "item:" then
        name, _, q, _, _, _, _, _, _, icon = GetItemInfo(s)
    else
        name = s:match("%[(.-)%]")
        _, _, q, _, _, _, _, _, _, icon = GetItemInfo(id)
        local species, _, breed = s:match("|Hbattlepet:(%d+):(%d+):(%d+)")
        if species and C_PetJournal then
            local _, petIcon = C_PetJournal.GetPetInfoBySpeciesID(tonumber(species))
            icon, q = petIcon or icon, tonumber(breed) or q
        end
    end
    if q == nil and id and not failed[id] and not pending[id] then
        pending[id] = true
        itemWatch:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        C_Item.RequestLoadItemDataByID(id)
    end
    if not icon and id then icon = select(5, C_Item.GetItemInfoInstant(id)) end
    if not name and id and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
    return name, q, icon
end

-- bank tabs get ids no live container has, so nothing reads a real slot through them
local TAB_BASE = { bank = 100, warband = 200 }

-- What saved data does differently; the rest comes from the live bags or bank source
local Source = {}

function Source:List()
    if self.kind == "warband" then
        return Offline.HasWarband() and Offline.Warband().tabs or nil
    end
    local c = Offline.Char(self.charKey)
    return c and (self.kind == "bags" and c.bags or c.bank) or nil
end
function Source:Container(bag)
    local list = self:List()
    local base = TAB_BASE[self.kind]
    local t = list and list[base and (bag - base) or (bag + 1)]
    return type(t) == "table" and t or nil
end
function Source:Discover()
    local tabs, ids = {}, {}
    local base, warband = TAB_BASE[self.kind], self.kind == "warband"
    local list = base and self:List() or _emptyP
    for i = 1, #list do
        local t = list[i]
        if type(t) == "table" then
            local bagID = base + i
            local name = (t.name and t.name ~= "") and t.name
                or (warband and EllesmereUI.Lf("Tab %1$d", i) or EllesmereUI.Lf("Bank Tab %1$d", i))
            tabs[#tabs + 1] = {
                bagID = bagID, numSlots = t.size, icon = ns.BankTabIcon(bagID, t.icon),
                name = warband and (EllesmereUI.L("Warband Bank") .. " " .. name) or name,
                shortName = warband and name or nil, depositFlags = 0, isWarband = warband,
            }
            ids[#ids + 1] = bagID
        end
    end
    self.tabs, self.ids = tabs, ids
    return tabs
end
function Source:Tabs() return self.tabs or self:Discover() end
function Source:Tab(bagID)
    for _, t in ipairs(self:Tabs()) do if t.bagID == bagID then return t end end
end
function Source:NumSlots(bag)
    local c = self:Container(bag)
    return c and c.size or 0
end
function Source:SetQuery(text) self.query = (text or ""):lower() end
local searchCtx = {}
function Source:Info(bag, slot)
    local c = self:Container(bag)
    local s = c and c.items[slot]
    if not s then return nil end
    local id = ItemID(s)
    local name, q, icon = ItemData(s, id)
    local query = self.query
    local info = {
        itemName = name, iconFileID = icon, stackCount = (c.counts and c.counts[slot]) or 1, quality = q, itemID = id,
        hyperlink = s, isLocked = false, isBound = true, hasNoValue = false,
        isFiltered = query ~= nil and query ~= "" and not (name or ""):lower():find(query, 1, true) or false,
    }
    local rule = info.isFiltered and ns.SearchRule and ns.SearchRule()
    if rule then
        ns.Rules.Context(searchCtx, s, id, nil, nil, q, self:Owner(), info)
        info.isFiltered = ns.Rules.SearchFiltered(rule, searchCtx, true)
    end
    return info
end
function Source:Link(bag, slot)
    local c = self:Container(bag)
    local s = c and c.items[slot]
    if not s then return nil end
    if s:find("|H", 1, true) then return s end
    return select(2, GetItemInfo(s)) or s
end
function Source:WarbandMoney() return Offline.Warband().money end
function Source:Live() return false end
function Source:Sort() return nil end
function Source:BankType() return nil end
function Source:Owner()
    if self.kind == "warband" then return nil end
    return Offline.RosterKey(self.charKey)
end
function Source:Has()
    local list = self:List()
    return list ~= nil and #list > 0
end
local OfflineBags, OfflineBank = {}, {}
function OfflineBags:SectionName(bag)
    if bag == 0 then return EllesmereUI.L("Backpack") end
    if bag == 5 then return EllesmereUI.L("Reagent Bag") end
    local c = self:Container(bag)
    return (c and c.bag) or EllesmereUI.Lf("Bag %d", bag)
end
function OfflineBags:SectionLabel(bag, filled, total)
    return self:SectionName(bag) .. " (" .. filled .. " / " .. total .. ")"
end
OfflineBags.ScanContainers = ns.BagsSourceProto.Containers
function OfflineBank:BankBags()
    local c = self.kind == "bank" and Offline.Char(self.charKey)
    return c and c.bankBags or nil
end
-- the saved bag in bank tab bagID's bag slot, if any
function OfflineBank:TabBag(bagID)
    local list = self:BankBags()
    return list and list[bagID - TAB_BASE.bank] or nil
end
-- the free slots of bank tab i, nil when it has none saved
function OfflineBank:TabFree(i)
    local c = self:Container(TAB_BASE.bank + i)
    if not c then return nil end
    local used = 0
    for _ in pairs(c.items) do used = used + 1 end
    return c.size - used
end
function OfflineBank:SectionName(bag)
    local t = self:Tab(bag)
    return t and t.name or EllesmereUI.Lf("Bank Tab %1$d", bag - TAB_BASE[self.kind])
end
for _, pair in ipairs({ { OfflineBags, ns.BagsSourceProto }, { OfflineBank, ns.BankSourceProto } }) do
    local own, live = pair[1], pair[2]
    for k, v in pairs(Source) do if own[k] == nil then own[k] = v end end
    for k, v in pairs(live) do if own[k] == nil and type(v) == "function" then own[k] = v end end
    own.__index = own
end

-- what: "bags" | "bank" | "warband"
function ns.OfflineSource(charKey, what)
    return setmetatable({
        charKey = charKey, kind = what, bankKind = what == "warband" and "warband" or "char",
    }, what == "bags" and OfflineBags or OfflineBank)
end

-------------------------------------------------------------------------------
--  login
-------------------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    Offline.Sync()
end)
