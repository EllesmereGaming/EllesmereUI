if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end



SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text
local Ambiguate = addon.Ambiguate

local ConfigShare = {}
addon.ConfigShare = ConfigShare

local OPCODE = "config_offer"
local MAX_COUNCIL = 40


local pending


local function IsAssistant(who)
    if not IsInRaid() then return false end
    local name = addon.Player:Get(who).fullName
    if not name then return false end
    local unit = addon.Player:IsSelf(name) and "player" or addon.Roster:UnitForName(name)
    if not unit then return false end
    local result = UnitIsGroupAssistant(unit)
    return not addon.IsSecret(result) and result == true
end



function ConfigShare.MayOffer(who)
    if addon.IsMasterLooter(who) or IsAssistant(who) then return true end
    local name = addon.Player:Get(who).fullName
    return name ~= nil and addon.Council:GetActive()[name] == true
end

function ConfigShare:MaySend()
    if addon.PlayerIsMasterLooter() then return true end
    return ConfigShare.MayOffer(addon.Player:GetFullName("player"))
end



function ConfigShare:MayBroadcast()
    if addon.PlayerIsMasterLooter() then return true end
    return addon.IsMasterLooter(addon.Player:GetFullName("player"))
end


function ConfigShare:CouncilRecipients()
    local out = {}
    local me = addon.Player:GetFullName("player")
    for name in pairs(addon.Council:GetActive()) do
        if not addon.Player:IsSame(name, me) then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end





local function CouncilPart()
    local members = {}
    for _, identity in ipairs(addon.db.council or {}) do
        local record = addon.Player:Get(identity)
        local name = record.fullName
            or (not addon.Player:IsGUID(identity) and identity) or nil
        if name then
            members[#members + 1] = {
                n = name,
                g = record.guid and addon.Player:ForTransmit(record.guid) or nil,
            }
        end
    end
    local ranks = {}
    for _, rank in ipairs(addon.Council:GetConfiguredRanks()) do
        ranks[#ranks + 1] = rank.name
    end
    local guild = addon.RaidTeam and addon.RaidTeam:GetGuildName() or nil
    return { m = members, rk = ranks, gd = guild }
end

local function ResponsesPart()
    local out = {}
    for index, entry in ipairs(addon.db.responses or {}) do
        out[index] = {
            id = entry.id, t = entry.text,
            r = entry.r, g = entry.g, b = entry.b,
            a = entry.autoroll and true or nil,
            n = entry.requireNote and true or nil,
        }
    end
    return out
end

function ConfigShare:Build(includeCouncil, includeResponses)
    return {
        c = includeCouncil and CouncilPart() or nil,
        rs = includeResponses and ResponsesPart() or nil,
    }
end








function ConfigShare:Send(audience, includeCouncil, includeResponses, name)
    if not ConfigShare:MaySend() then return nil, "authority" end
    if not includeCouncil and not includeResponses then return nil, "empty" end
    local offer = ConfigShare:Build(includeCouncil, includeResponses)

    local target, count
    if audience == "player" then
        target = addon.Player:Qualify(name and name:trim() or "")
        if not target then return nil, "nobody" end
        if addon.Player:IsSelf(target) then return nil, "self" end
        local record = addon.Player:Get(target)
        target, count = record.fullName or target, 1
    elseif not IsInGroup() then
        return nil, "group"
    elseif audience == "council" then
        local to = {}
        for _, member in ipairs(ConfigShare:CouncilRecipients()) do
            local short = addon.Player:ForTransmit(member)
            if short then to[#to + 1] = short end
        end
        if #to == 0 then return nil, "nobody" end
        offer.to, count = to, #to
    else
        count = 0
        for member in pairs(addon.GetCandidates()) do
            if not addon.Player:IsSelf(member) then count = count + 1 end
        end
        if count == 0 then return nil, "nobody" end
    end


    addon.Comms:Send(OPCODE, offer, target, true)
    addon.Log:I("ConfigShare", "offered", audience, tostring(target or ""), count,
        "recipient(s), council", tostring(includeCouncil), "responses",
        tostring(includeResponses))
    return count, nil, target
end






local function Text(value) return addon.Config.CleanText(value) end
local function Channel(value) return addon.Config.CleanChannel(value) end

local function ParseCouncil(part)
    if type(part) ~= "table" or type(part.m) ~= "table" then return nil end
    local members = {}
    for _, entry in ipairs(part.m) do
        if #members >= MAX_COUNCIL then break end
        local name = type(entry) == "table" and addon.Player:Qualify(Text(entry.n) or "")
        if name then
            members[#members + 1] = {
                name = name,
                guid = type(entry.g) == "string" and ("Player-" .. entry.g) or nil,
            }
        end
    end
    local ranks = {}
    if type(part.rk) == "table" then
        for _, rank in ipairs(part.rk) do
            local text = Text(rank)
            if text then ranks[#ranks + 1] = text end
        end
    end
    return { members = members, ranks = ranks, guild = Text(part.gd) }
end

local function ParseResponses(part)
    if type(part) ~= "table" then return nil end
    local out = {}
    for _, entry in ipairs(part) do
        if #out >= addon.Config.MAX_RESPONSES then break end
        local text = type(entry) == "table" and Text(entry.t)
        local r, g, b = text and Channel(entry.r), text and Channel(entry.g), text and Channel(entry.b)
        if text and r and g and b then
            out[#out + 1] = {
                id = Text(entry.id), text = text,
                r = r, g = g, b = b, autoroll = entry.a == true or nil,
                requireNote = entry.n == true or nil,
            }
        end
    end

    if #out == 0 then return nil end
    return out
end


function ConfigShare.Parse(args, sender)
    if type(args) ~= "table" then return nil, "malformed" end
    if addon.Player:IsSelf(sender) then return nil, "own_echo" end
    if type(args.to) == "table" then
        local me = addon.Player:ForTransmit(UnitGUID("player"))
        local named = false
        for _, short in ipairs(args.to) do
            if short == me then named = true break end
        end
        if not named then return nil, "not_addressed" end
    end


    local record = addon.Player:Get(sender)
    if IsInGroup() then
        local member = record.fullName and addon.GetCandidates()[record.fullName]
            or addon.Roster and addon.Roster.IsMember and addon.Roster:IsMember(sender)
        if not member then return nil, "outside_group" end
        if not ConfigShare.MayOffer(sender) then return nil, "sender_not_allowed" end
    end

    local council = args.c ~= nil and ParseCouncil(args.c) or nil
    local responses = args.rs ~= nil and ParseResponses(args.rs) or nil
    if not council and not responses then return nil, "nothing_usable" end
    return {
        from = record.fullName or sender,
        council = council,
        responses = responses,
    }
end

function ConfigShare:GetPending()
    return pending
end

local function SetPending(offer)
    pending = offer
    addon.Callbacks:Fire("ConfigOfferChanged")
end

local function OnOffer(args, sender)
    local offer, why = ConfigShare.Parse(args, sender)
    if not offer then
        addon.Log:D("ConfigShare", "offer from", tostring(sender), "ignored -", why)
        return
    end
    local current = pending
    if current and not addon.Player:IsSame(current.from, offer.from) then
        addon.Log:I("ConfigShare", "offer from", offer.from, "refused - the offer from",
            current.from, "is still open")
        current.refused = current.refused or {}
        if not current.refused[offer.from] then
            current.refused[offer.from] = true
            addon.Chat.Print(addon.Locale.Format(
                T["%s also sent you their config. Accept or decline the open offer from %s first, then ask them to send it again."],
                Ambiguate(offer.from, "none"), Ambiguate(current.from, "none")))
        end
        return
    end
    addon.Log:I("ConfigShare", "offer from", offer.from, "council",
        tostring(offer.council ~= nil), "responses", tostring(offer.responses ~= nil),
        "run", tostring(addon.Session:IsRunning()), "settled", tostring(addon.Session:Settled()))
    SetPending(offer)
end



function ConfigShare:AcceptBlocker(offer)
    offer = offer or pending
    if offer and offer.responses and addon.Session:IsRunning() then

        return addon.Session:Settled() and "settled" or "run"
    end
    return nil
end

local function ApplyCouncil(part)
    local old = addon.db.council or {}
    for _, identity in ipairs(old) do
        if addon.Player:IsGUID(identity) then addon.Player:SetCouncil(identity, false) end
    end
    local list, seen = {}, {}
    for _, member in ipairs(part.members) do

        local record = member.guid and addon.Player:Get(member.guid)
        if not (record and record.guid and addon.Player:IsSame(record.fullName, member.name)) then
            record = addon.Player:Get(member.name)
        end
        local identity = record.guid or member.name
        local key = addon.Player:NameKey(record.fullName or member.name) or identity
        if not seen[key] then
            seen[key] = true
            list[#list + 1] = identity
            if record.guid then addon.Player:SetCouncil(record.guid, true) end
        end
    end
    addon.db.council = list


    local guild = addon.RaidTeam and addon.RaidTeam:GetGuildName()
    local ranksApplied = false
    if guild and part.guild == guild then
        local set = {}
        for _, rank in ipairs(part.ranks) do set[rank] = true end
        addon.db.councilRanks = addon.db.councilRanks or {}
        addon.db.councilRanks[guild] = set
        ranksApplied = true
    end
    return #list, ranksApplied
end

local function ApplyResponses(list)
    local out = {}
    for index, entry in ipairs(list) do
        out[index] = {
            id = entry.id or ("CUSTOM" .. index), text = entry.text,
            r = entry.r, g = entry.g, b = entry.b,
            sort = index, autoroll = entry.autoroll, requireNote = entry.requireNote,
        }
    end
    addon.db.responses = out
    return #out
end


function ConfigShare:Accept()
    local offer = pending
    if not offer then return nil end
    local blocked = ConfigShare:AcceptBlocker(offer)
    if blocked then return nil, blocked end

    local members, ranksApplied, buttons
    if offer.council then members, ranksApplied = ApplyCouncil(offer.council) end
    if offer.responses then buttons = ApplyResponses(offer.responses) end
    addon.Log:I("ConfigShare", "accepted from", offer.from, "council",
        tostring(members), "ranks", tostring(ranksApplied), "responses", tostring(buttons))

    SetPending(nil)
    addon.Callbacks:Fire("CouncilChanged")

    if ConfigShare:MayBroadcast() then addon.Council:RequestBroadcast() end
    if addon.UI and addon.UI.Options and addon.UI.Options.Refresh then
        addon.UI.Options:Refresh()
    end
    return true, members, ranksApplied, buttons, offer
end

function ConfigShare:Decline()
    if not pending then return end
    addon.Log:I("ConfigShare", "declined offer from", pending.from)
    SetPending(nil)
end

function ConfigShare:Init()
    addon.Comms:Register(OPCODE, "any", OnOffer)

    for _, event in ipairs({ "RunStarted", "RunEnded" }) do
        addon.Callbacks:Register(event, function()
            if pending then addon.Callbacks:Fire("ConfigOfferChanged") end
        end)
    end
end
