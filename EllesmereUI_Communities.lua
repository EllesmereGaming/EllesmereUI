if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Communities.lua
--  Online members of the player's WoW and Battle.net communities, for the
--  minimap Friends Online tooltip (opt-in): nothing here runs until it asks.
--
--  Which communities show is one account-wide list:
--  EllesmereUIDB.communityHidden[clubId] = true hides a community. A newly
--  joined community shows until it is unticked. Club ids are unique per
--  account, so the list holds no per-character data.
--
--  Member data is read live on demand (C_Club keeps it for subscribed clubs).
--  Every string and number from C_Club is checked for secret values before it
--  is compared or kept.
-------------------------------------------------------------------------------
local C = {}
EllesmereUI.Communities = C

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function PlainString(v)
    v = Plain(v)
    if type(v) ~= "string" or v == "" then return nil end
    return v
end

function C.Available()
    return C_Club ~= nil and C_Club.GetSubscribedClubs ~= nil and C_Club.GetClubMembers ~= nil
        and C_Club.GetMemberInfo ~= nil
end

local GUILD_TYPE = Enum and Enum.ClubType and Enum.ClubType.Guild or 2
local BNET_TYPE = Enum and Enum.ClubType and Enum.ClubType.BattleNet or 0

-- In the game, reachable: Online, Away and Busy. OnlineMobile is the mobile
-- app, not the game, so it does not count.
local P = Enum and Enum.ClubMemberPresence
local ONLINE = {
    [P and P.Online or 1] = true,
    [P and P.Away or 4] = true,
    [P and P.Busy or 5] = true,
}

-------------------------------------------------------------------------------
--  The include/exclude list
-------------------------------------------------------------------------------
local function HiddenMap(create)
    local db = EllesmereUIDB
    if not db then return nil end
    if create and type(db.communityHidden) ~= "table" then db.communityHidden = {} end
    return db.communityHidden
end

function C.IsShown(clubId)
    local h = HiddenMap(false)
    return not (h and h[tostring(clubId)])
end

function C.SetShown(clubId, shown)
    local h = HiddenMap(true)
    if not h then return end
    h[tostring(clubId)] = (not shown) or nil
    if next(h) == nil then EllesmereUIDB.communityHidden = nil end
end

-- The player's communities (the guild excluded), sorted by name:
-- { { clubId, name, isBNet }, ... }
function C.List()
    local out = {}
    if not C.Available() then return out end
    local clubs = C_Club.GetSubscribedClubs()
    if type(clubs) ~= "table" then return out end
    for _, info in ipairs(clubs) do
        local clubType = Plain(info.clubType)
        local clubId = Plain(info.clubId)
        if clubId and clubType ~= GUILD_TYPE then
            out[#out + 1] = {
                clubId = clubId,
                name = PlainString(info.shortName) or PlainString(info.name) or "?",
                isBNet = clubType == BNET_TYPE,
            }
        end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

-- Rows for a checkbox dropdown (BuildVisOptsCBDropdown): one per community,
-- keyed by the club id as a string.
function C.PickerItems()
    local items = {}
    for _, club in ipairs(C.List()) do
        items[#items + 1] = { key = tostring(club.clubId), label = club.name }
    end
    if #items == 0 then
        items[1] = { key = "__none", label = "No communities", isHeader = true }
    end
    return items
end

-------------------------------------------------------------------------------
--  Online members
-------------------------------------------------------------------------------
local function ClassFile(classID)
    classID = Plain(classID)
    if type(classID) ~= "number" or not (C_CreatureInfo and C_CreatureInfo.GetClassInfo) then return nil end
    local ci = C_CreatureInfo.GetClassInfo(classID)
    return ci and ci.classFile or nil
end

-- One member as a tooltip entry, or nil when the member is not in the game
-- (or is the player).
local function MemberEntry(clubId, memberId, isBNet)
    local m = C_Club.GetMemberInfo(clubId, memberId)
    if not m then return nil end
    if Plain(m.isSelf) == true then return nil end
    local presence = Plain(m.presence)
    if not ONLINE[presence] then return nil end
    local name = PlainString(m.name)
    if not name then return nil end
    local short = name:match("^([^%-]+)") or name
    local level = Plain(m.level)
    local entry = {
        name = short,
        class = ClassFile(m.classID),
        zone = PlainString(m.zone) or "",
        level = type(level) == "number" and level or nil,
        note = PlainString(m.memberNote),
        guid = PlainString(m.guid),
        kind = "community",
    }
    -- Battle.net community names are account names: no character to whisper
    -- or invite, so those rows take no clicks.
    if not isBNet then entry.full = EllesmereUI.BuildFullName(name) or name end
    return entry
end

local function SortMembers(list)
    table.sort(list, function(a, b)
        local az, bz = a.zone or "", b.zone or ""
        if (az == "") ~= (bz == "") then return az ~= "" end
        if az ~= bz then return az < bz end
        return (a.name or "") < (b.name or "")
    end)
end

-- Online members of every shown community, one section per community with
-- someone online: { { clubId, title, list = { entry, ... } }, ... }
function C.GatherOnline()
    local sections = {}
    for _, club in ipairs(C.List()) do
        if C.IsShown(club.clubId) then
            local ids = C_Club.GetClubMembers(club.clubId)
            local list = {}
            if type(ids) == "table" then
                for _, memberId in ipairs(ids) do
                    local e = MemberEntry(club.clubId, memberId, club.isBNet)
                    if e then list[#list + 1] = e end
                end
            end
            if #list > 0 then
                SortMembers(list)
                sections[#sections + 1] = { clubId = club.clubId, title = club.name, list = list }
            end
        end
    end
    return sections
end
