if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_MailContacts.lua
--  Who the player can mail, for every module that lists recipients (the Alt
--  List beside Blizzard's Send Mail page, in Blizzard Skins+), so none keeps
--  a copy:
--    - the player's other characters: the character roster
--      (EllesmereUI.Chars), minus those removed from the Alt List
--      (mailAltRemoved), and the ones it ignores (mailAltHidden);
--    - guild members (GatherGuild);
--    - Battle.net friends' characters seen in this game (WoW Forever has no
--      character friend list), each kept in EllesmereUIDB.mailAltFriends for
--      90 days after it was last seen (RememberFriend, GatherFriends);
--    - how far mail reaches one of them, and the address it takes (Reach);
--    - the list orders a player can pick: Last Played, Level, Name (Sorter).
--  At load this file defines functions and one PLAYER_LOGIN frame (the login
--  restore below); nothing else runs, registers or builds until a module
--  calls it.
--
--  Reach: any mail reaches this realm or a connected one, either faction;
--  Warbound items reach every character on the account. On WoW Forever (no
--  realms, surnames) a character is addressed by its full name, "Name
--  Surname", and mail stays inside one ruleset and one faction.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local FOREVER = EUI.IS_FOREVER

local MC = {}
EUI.MailContacts = MC

MC.FRIEND_KEEP = 90 * 86400  -- a friend's character unseen this long is forgotten

-- Bumped by every write to the marks below (ignore, remove, forget, the login
-- restore): a module that lists recipients repaints when it moved.
MC._marks = 0
local function MarksChanged() MC._marks = MC._marks + 1 end

-------------------------------------------------------------------------------
--  The player's own characters
-------------------------------------------------------------------------------
-- Every recorded character not removed: { [guid] = roster entry } (a new
-- table each call).
function MC.Roster()
    local out = {}
    for guid, c in pairs(EUI.Chars() or {}) do
        if type(c) == "table" and type(c.name) == "string" and c.realmKey and not c.mailAltRemoved then
            out[guid] = c
        end
    end
    return out
end

-- The characters the Alt List ignores: { [guid] = true }, or nil.
function MC.Hidden()
    local h
    for guid, c in pairs(EUI.Chars() or {}) do
        if type(c) == "table" and c.mailAltHidden then
            h = h or {}
            h[guid] = true
        end
    end
    return h
end

-- Whether the player ignores this character in the recipient lists.
function MC.IsHidden(guid)
    local c = guid and (EUI.Chars() or {})[guid]
    return type(c) == "table" and c.mailAltHidden == true
end

-- Ignores a character (on = true) or shows it again. Returns whether there
-- was one.
function MC.SetHidden(guid, on)
    local c = guid and (EUI.Chars() or {})[guid]
    if type(c) ~= "table" then return false end
    if on then
        c.mailAltHidden = true
    else
        EUI.ForgetCharField(guid, "mailAltHidden")
    end
    MarksChanged()
    return true
end

-- A deleted or moved character (the game never tells): left out of every
-- recipient list until it next logs in. Returns whether there was one.
function MC.RemoveChar(guid)
    local c = guid and (EUI.Chars() or {})[guid]
    if type(c) ~= "table" then return false end
    c.mailAltRemoved = true
    c.mailAltHidden = nil
    MarksChanged()
    return true
end

-- Logging in brings a removed character back, for every module that lists
-- recipients (the Alt List and plugins alike).
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local mine = EUI.CharEntry()
    if mine and mine.mailAltRemoved then
        mine.mailAltRemoved = nil
        MarksChanged()
    end
end)

-- "Level 80 Mage, Horde": a character's hover line, in Blizzard's own strings.
function MC.Describe(e)
    local class = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.class]) or e.class or ""
    local text = e.level and UNIT_TYPE_LEVEL_TEMPLATE:format(e.level, class) or class
    local faction = e.faction and _G["FACTION_" .. e.faction:upper()]
    if faction then text = text .. ", " .. faction end
    return text
end

-------------------------------------------------------------------------------
--  Order: "recent" (last played or online first, the default), "level"
--  (highest first) or "name"; ties go by name, then realm.
-------------------------------------------------------------------------------
local function Less(kind, ea, eb)
    if kind == "level" then
        local la, lb = ea.level or 0, eb.level or 0
        if la ~= lb then return la > lb end
    elseif kind ~= "name" then
        local sa, sb = ea.seen or 0, eb.seen or 0
        if sa ~= sb then return sa > sb end
    end
    if ea.name ~= eb.name then return strcmputf8i(ea.name, eb.name) < 0 end
    if ea.realmKey ~= eb.realmKey then return (ea.realmKey or "") < (eb.realmKey or "") end
    return nil
end

-- A table.sort comparator for one order. With `map`, the list holds keys
-- into it (entries map[key], equal ones by key); without, the entries.
function MC.Sorter(kind, map)
    if map then
        return function(a, b)
            local r = Less(kind, map[a], map[b])
            if r == nil then return a < b end
            return r
        end
    end
    return function(a, b) return Less(kind, a, b) or false end
end

-------------------------------------------------------------------------------
--  Realms
-------------------------------------------------------------------------------
-- This character's realm key, as the roster stores it.
function MC.OwnRealmKey()
    if FOREVER then return EUI.PlainString(EUI.RealmGroupName()) end
    return EUI.PlainString(GetNormalizedRealmName())
end

-- WoW Forever: the ruleset this character's realm name ends in ("PvE"), the
-- form a friend's is read in. Kept once read: it never changes in a session.
local ownRules
function MC.OwnRules()
    if not ownRules then ownRules = EUI.RealmRulesetSuffix(GetNormalizedRealmName()) end
    return ownRules
end

-- This realm and its connected ones: { [realmKey] = true }.
local connected
function MC.ConnectedRealms()
    if connected then return connected end
    local own = MC.OwnRealmKey()
    local set = {}
    if own then set[own] = true end
    local list = not FOREVER and C_AutoComplete.GetAutoCompleteRealms()
    if type(list) == "table" then
        for i = 1, #list do
            local r = EUI.PlainString(list[i])
            if r then set[r] = true end
        end
    end
    -- Kept once this realm is known: the set never changes in a session.
    if own then connected = set end
    return set
end

-------------------------------------------------------------------------------
--  Guild members and Battle.net friends: entries { name, target (the mail
--  address), class, level, seen } and for friends faction, far, rules.
-------------------------------------------------------------------------------
-- Chat messaging lockdown (a Mythic+ run, a raid encounter): the guild roster
-- and Battle.net friends may come back secret, so nothing is read from them:
-- no guild members until it lifts; the stored friends stay listed.
function MC.Locked()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() or false
end

-- A table an API handed back that can be indexed (not secret, accessible).
local function Readable(t)
    return type(t) == "table" and not EUI.IsSecret(t) and not (canaccesstable and not canaccesstable(t))
end

local function PlainLevel(level)
    if type(level) == "number" and not EUI.IsSecret(level) and level > 0 then return level end
end

local function ClassFile(classID, localized)
    local info = classID and not EUI.IsSecret(classID) and C_CreatureInfo.GetClassInfo(classID)
    if info and info.classFile then return info.classFile end
    return EUI.ClassTokenFromLocalized(localized)
end

-- Guild: every member but `me` (a GUID) into `into`, by mail address, online
-- ones seen now and the others at their last time online (the game counts it
-- in hours). `pool` is the caller's own list of entry tables, reused from call
-- to call.
function MC.GatherGuild(into, pool, me, now)
    if not IsInGuild() or MC.Locked() then return end
    local used = 0
    for i = 1, GetNumGuildMembers() do
        local name, _, _, level, _, _, _, _, online, _, class, _, _, _, _, _, guid = GetGuildRosterInfo(i)
        name, class = EUI.PlainString(name), EUI.PlainString(class)
        if name and class and EUI.PlainString(guid) ~= me then
            local seen = now
            if not online or EUI.IsSecret(online) then online = false end
            if not online and GetGuildRosterLastOnline then
                local y, m, d, h = GetGuildRosterLastOnline(i)
                if EUI.IsSecret(y) or EUI.IsSecret(m) or EUI.IsSecret(d) or EUI.IsSecret(h) then y, m, d, h = 0, 0, 0, 0 end
                seen = now - ((((y or 0) * 12 + (m or 0)) * 30 + (d or 0)) * 24 + (h or 0)) * 3600
            end
            local target = Ambiguate(name, "mail")
            used = used + 1
            local e = pool[used]
            if not e then
                e = {}
                pool[used] = e
            end
            e.name, e.target, e.class, e.level, e.seen = Ambiguate(name, "guild"), target, class, PlainLevel(level), seen
            into[target] = e
        end
    end
end

-- The Battle.net friends' characters seen in this game, by mail address.
function MC.FriendStore()
    local db = EllesmereUIDB
    if type(db) ~= "table" then return nil end
    if type(db.mailAltFriends) ~= "table" then db.mailAltFriends = {} end
    return db.mailAltFriends
end

-- A Battle.net friend playing this game: its character kept.
function MC.RememberFriend(acc, now)
    if MC.Locked() or not Readable(acc) then return end
    local ga = acc.gameAccountInfo
    if not Readable(ga) then return end
    if not (ga.isOnline == true and ga.clientProgram == BNET_CLIENT_WOW) then return end
    if ga.wowProjectID and ga.wowProjectID ~= WOW_PROJECT_ID then return end
    local name = EUI.PlainString(ga.characterName)
    local class = ClassFile(ga.classID, ga.className)
    local store = MC.FriendStore()
    if not (name and class and store) then return end
    local e = store[name]
    if type(e) ~= "table" then
        e = {}
        store[name] = e
    end
    e.name, e.target, e.class = name, name, class
    e.level = PlainLevel(ga.characterLevel) or e.level
    e.faction = EUI.PlainString(ga.factionName) or e.faction
    -- Another region: listed, but mail cannot reach it.
    e.far = (ga.isInCurrentRegion == false) or nil
    -- Its ruleset, as its realm name ends: mail stays inside one (Reach).
    e.rules = EUI.RealmRulesetSuffix(ga.realmName) or e.rules
    e.seen = now
end

-- A Battle.net friend's character (by mail address) forgotten until it is
-- seen online again: a moved or deleted one.
function MC.ForgetFriend(key)
    local store = MC.FriendStore()
    if not (store and key and store[key]) then return false end
    store[key] = nil
    MarksChanged()
    return true
end

-- The Battle.net friends' characters into `into`, by mail address: those
-- online now recorded first, those unseen for FRIEND_KEEP forgotten.
function MC.GatherFriends(into, now)
    if not MC.Locked() then
        local n = BNGetNumFriends()
        if type(n) == "number" and not EUI.IsSecret(n) then
            for i = 1, n do MC.RememberFriend(C_BattleNet.GetFriendAccountInfo(i), now) end
        end
    end
    local store = MC.FriendStore()
    if not store then return end
    local cutoff = now - MC.FRIEND_KEEP
    for key, e in pairs(store) do
        if type(e) ~= "table" or (tonumber(e.seen) or 0) < cutoff then
            store[key] = nil
        elseif type(e.name) == "string" and e.class then
            into[key] = e
        end
    end
end

-------------------------------------------------------------------------------
--  Reach
-------------------------------------------------------------------------------
-- What Reach compares with, read once for a whole list.
function MC.ReachContext()
    return {
        own = MC.OwnRealmKey(),
        realms = MC.ConnectedRealms(),
        faction = FOREVER and EUI.PlainString((UnitFactionGroup("player"))) or nil,
        rules = FOREVER and MC.OwnRules() or nil,
    }
end

-- For a roster entry, guild member or friend (e.target):
--   target   the mail address: a guild member's or friend's as the game gave
--            it; "Name-Realm" for a character of another realm; on WoW
--            Forever the full name, "Name Surname" (the roster's name);
--   foreign  a roster character of another realm;
--   limited  why mail reaches it only in part, or not at all: "region",
--            "ruleset", true (WoW Forever: the other faction; retail: another
--            realm, which takes Warbound items only), or false.
function MC.Reach(e, ctx)
    local foreign = not e.target and e.realmKey ~= ctx.own
    local limited
    if e.target then
        limited = FOREVER and (e.far and "region"
            or (ctx.rules ~= nil and e.rules ~= nil and e.rules ~= ctx.rules) and "ruleset"
            or (ctx.faction ~= nil and e.faction ~= nil and e.faction ~= ctx.faction))
    elseif FOREVER then
        limited = ctx.faction ~= nil and e.faction ~= nil and e.faction ~= ctx.faction
    else
        limited = not ctx.realms[e.realmKey]
    end
    local target
    if e.target then
        target = e.target
    elseif FOREVER then
        target = e.name
    else
        target = foreign and (e.name .. "-" .. e.realmKey) or e.name
    end
    return target, foreign, limited
end
