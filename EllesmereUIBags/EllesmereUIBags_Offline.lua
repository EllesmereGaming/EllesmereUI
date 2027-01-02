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
-- whether the bags sidebar's Bank opens the bank window (bagOfflineBankWindow)
function Offline.BankInWindow() return Offline.Enabled() and Acct().bagOfflineBankWindow == true end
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

-------------------------------------------------------------------------------
--  revisions: a view repaints only when its list changed
-------------------------------------------------------------------------------
local listeners = {}
local listRev = setmetatable({}, { __mode = "k" })
local listGen = 0
local function Bump(list)
    listGen = listGen + 1
    listRev[list] = listGen
end
function Offline.ListRev(list) return list and listRev[list] or 0 end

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

-- fill list from new containers in place, so its revision only moves when
-- something in it did
local function Fill(list, new, n)
    local changed = false
    for i = 1, math.max(n, #list) do
        local v = new[i]
        if i > n then v = nil end
        if not Same(list[i], v) then list[i] = v; changed = true end
    end
    if changed then Bump(list) end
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

-------------------------------------------------------------------------------
--  characters
-------------------------------------------------------------------------------
local chars = {}        -- key -> our view of that character
local stale = {}        -- key -> { bags, bank }: parts to rebuild on the next read
local warband = { tabs = {} }
local warbandStale = true

local function Source(key)
    local api = API()
    if not (api and key and Ready()) then return nil end
    local ok, src = pcall(api.GetByCharacterFullName, key)
    return ok and type(src) == "table" and src or nil
end

function Offline.Char(key)
    local src = Source(key)
    if not src then return nil end
    local c, s = chars[key], stale[key]
    if c and c.src == src and not s then return c end
    -- a new character or a new table from Syndicator: everything
    if not c or c.src ~= src then s = nil end
    local d = type(src.details) == "table" and src.details or _emptyP
    if not c then c = { key = key, bags = {}, bank = {} }; chars[key] = c end
    c.src = src
    c.name = d.character or key:match("^(.-)%-") or key
    c.realm = d.realm or d.realmNormalized or ""
    c.class = d.className
    c.money = src.money
    c.currency = type(src.currencies) == "table" and src.currencies or _emptyP
    if not s or s.bags then BuildBags(src, c.bags) end
    if not s or s.bank then BuildBank(src, c.bank) end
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
        local src = Source(key)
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

-- an options toggle (bagOfflineBank, bagOfflineBankWindow)
function Offline.Set(key, on)
    if not _G.EllesmereUIDB then return end
    _G.EllesmereUIDB[key] = on and true or nil
    Offline.Sync()
    Offline.SyncButton()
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
