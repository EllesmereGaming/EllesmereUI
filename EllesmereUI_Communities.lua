if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Communities.lua
--  Online members of the player's WoW and Battle.net communities, for the
--  minimap Friends Online tooltip and the chat sidebar's Communities button.
--  Both are opt-in: nothing here runs until one of them asks.
--
--  Which communities show is one account-wide list shared by both places:
--  EllesmereUIDB.communityHidden[clubId] = true hides a community. A newly
--  joined community shows until it is unticked. Club ids are unique per
--  account, so the list holds no per-character data.
--
--  Member data is read live on demand (C_Club keeps it for subscribed clubs).
--  Every string and number from C_Club is checked for secret values before it
--  is compared or kept, and every table before it is indexed. The three
--  C_Club calls are SecretInChatMessagingLockdown (M+, raid encounters), so
--  while chat is locked down nothing here calls them: there are no
--  communities and no one online until it lifts.
-------------------------------------------------------------------------------
local C = {}
EllesmereUI.Communities = C

local IsSecret, PlainString = EllesmereUI.IsSecret, EllesmereUI.PlainString

local function Plain(v)
    if IsSecret(v) then return nil end
    return v
end

-- A table that can be indexed: not secret, and not one the client keeps from
-- insecure code.
local function Readable(t)
    if IsSecret(t) then return false end
    return type(t) == "table" and (not canaccesstable or canaccesstable(t))
end

-- Chat messaging lockdown: C_Club answers with secrets, so do not ask.
function C.Locked()
    return C_ChatInfo ~= nil and C_ChatInfo.InChatMessagingLockdown ~= nil
        and C_ChatInfo.InChatMessagingLockdown() == true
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

local _listeners = {}
function C.OnChanged(fn) _listeners[#_listeners + 1] = fn end
local function FireChanged()
    for i = 1, #_listeners do xpcall(_listeners[i], geterrorhandler()) end
end

function C.SetShown(clubId, shown)
    local h = HiddenMap(true)
    if not h then return end
    h[tostring(clubId)] = (not shown) or nil
    if next(h) == nil then EllesmereUIDB.communityHidden = nil end
    FireChanged()
end

-- The player's communities (the guild excluded), sorted by name:
-- { { clubId, name, isBNet }, ... }
function C.List()
    local out = {}
    if not C.Available() or C.Locked() then return out end
    local clubs = C_Club.GetSubscribedClubs()
    if not Readable(clubs) then return out end
    for _, info in ipairs(clubs) do
        local clubType = Readable(info) and Plain(info.clubType)
        local clubId = Readable(info) and Plain(info.clubId)
        if clubId and clubType ~= GUILD_TYPE then
            out[#out + 1] = {
                clubId = clubId,
                -- the full name, not the short tag (only when the name is empty)
                name = PlainString(info.name) or PlainString(info.shortName) or "?",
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
-- (or is the player). memberId is a plain number: a secret one never goes
-- back into GetMemberInfo.
local function MemberEntry(clubId, memberId, isBNet)
    local m = C_Club.GetMemberInfo(clubId, memberId)
    if not Readable(m) then return nil end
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
            if Readable(ids) then
                for _, memberId in ipairs(ids) do
                    memberId = Plain(memberId)
                    local e = memberId and MemberEntry(club.clubId, memberId, club.isBNet)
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

-- The communities the last CountOnline covered, by club id as a string: an
-- event for any other club (the guild, an unticked community) changes
-- nothing that is counted.
local counted = {}
function C.Counted(clubId)
    clubId = Plain(clubId)
    return clubId ~= nil and counted[tostring(clubId)] == true
end

-- How many different people are online across the shown communities, or nil
-- in chat lockdown (no answer: keep the last count). Presence events come
-- about once a second in a busy community, so this reads only what it needs
-- (self, presence, guid) and builds no entries. A member with no guid counts
-- once per community.
function C.CountOnline()
    if C.Locked() then return nil end
    wipe(counted)
    local seen, n = {}, 0
    for _, club in ipairs(C.List()) do
        if C.IsShown(club.clubId) then
            counted[tostring(club.clubId)] = true
            local ids = C_Club.GetClubMembers(club.clubId)
            if Readable(ids) then
                for _, memberId in ipairs(ids) do
                    memberId = Plain(memberId)
                    local m = memberId and C_Club.GetMemberInfo(club.clubId, memberId)
                    if Readable(m) and Plain(m.isSelf) ~= true and ONLINE[Plain(m.presence)] then
                        local k = PlainString(m.guid) or (tostring(club.clubId) .. ":" .. memberId)
                        if not seen[k] then
                            seen[k] = true
                            n = n + 1
                        end
                    end
                end
            end
        end
    end
    return n
end

-- A click of ours that opens a club window (Communities, Guild) is refused in
-- combat and in chat lockdown, with the game's own error line: opened from our
-- code in lockdown, the window's OnShow hands secret club data to
-- C_Club.SetAvatarTexture under our taint. True when refused.
function C.OpenRefused()
    if InCombatLockdown() then
        if UIErrorsFrame then UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1.0, 0.3, 0.3, 1.0) end
        return true
    end
    if C.Locked() then
        if UIErrorsFrame and ERR_CLIENT_LOCKED_OUT then
            UIErrorsFrame:AddMessage(ERR_CLIENT_LOCKED_OUT, 1.0, 0.3, 0.3, 1.0)
        end
        return true
    end
    return false
end

-- The Shown Communities picker (the Chat and Minimap settings pages): puts a
-- checkbox dropdown of the player's communities in place of a row half's
-- placeholder control. Called by options pages only (the widget builders load
-- with them); opts.disabled / opts.disabledTooltip pass through.
function C.BuildPicker(rgn, opts)
    if rgn._control then rgn._control:Hide() end
    local o = { undo = true, countLabel = true }
    if opts then o.disabled, o.disabledTooltip = opts.disabled, opts.disabledTooltip end
    local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 210, rgn:GetFrameLevel() + 2,
        C.PickerItems, C.IsShown, C.SetShown, nil, 10, #C.List() > 12, nil, nil, o)
    EllesmereUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
    rgn._control = dd
    rgn._lastInline = nil
    EllesmereUI.RegisterWidgetRefresh(refresh)
end

function C.ToggleFrame()
    if C.OpenRefused() then return end
    if ToggleCommunitiesFrame then
        ToggleCommunitiesFrame()
    elseif ToggleGuildFrame then
        ToggleGuildFrame()
    end
end
