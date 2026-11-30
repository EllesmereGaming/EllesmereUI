if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end



SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text
local Ambiguate = addon.Ambiguate

local Announce = {}
addon.Announce = Announce






local function Channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end






local queue = {}
local ticker
local SPACING = 0.7



local lastSent = 0

local function Pump()
    local message = table.remove(queue, 1)
    if not message then
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
        return
    end

    local channel = Channel()

    if channel then
        C_ChatInfo.SendChatMessage(message, channel)
        lastSent = GetTime()
    end
end



local CHAT_MAX = 255


local function LinkAround(text, at)
    local from = 1
    while true do
        local h = text:find("|H", from, true)
        local data = h and text:find("|h", h + 2, true)
        local close = data and text:find("|h", data + 2, true)
        if not close then return nil end
        local colour = text:sub(from, h - 1):match("()|c[^|]*$")
        local first = colour and from + colour - 1 or h
        local last = close + 1
        if text:sub(last + 1, last + 2) == "|r" then last = last + 2 end
        if first > at then return nil end
        if at < last then return first, last, text:sub(data + 2, close - 1) end
        from = last + 1
    end
end


local function Fit(message, shorter)
    if #message <= CHAT_MAX then return message end
    local cut = addon.Locale.TruncateBytes(message, CHAT_MAX)
    local first, last, name = LinkAround(message, #cut)
    if not first then return cut end
    if shorter then return Fit(shorter) end
    return Fit(message:sub(1, first - 1) .. name .. message:sub(last + 1))
end

Announce.Fit = Fit

local function Send(message, shorter)
    if not message or message == "" then return end
    if not Channel() then return end

    queue[#queue + 1] = Fit(message, shorter)


    if not ticker and (GetTime() - lastSent) >= SPACING then
        Pump()
    end


    if #queue > 0 and not ticker then
        ticker = C_Timer.NewTicker(SPACING, Pump)
    end
end

Announce.Send = Send







local function Who(name)
    if not name then return T["someone"] end
    return Ambiguate(name, "short")
end

local function ResponseText(session, winner)
    local item = addon.Session:GetItem(session)
    local candidate = item and item.candidates and item.candidates[winner]
    if not candidate then return nil end

    local index = candidate.realResponse or candidate.response
    local response = index and addon.Config:Responses()[index]
    if response then return response.text end

    local status = candidate.realStatus or candidate.status
    local known = status and addon.Session.STATUS[status]
    return known and known.text or nil
end





function Announce:Init()


    addon.Callbacks:Register("ItemAwarded", function(session, winner, item, previous)
        if item and item.simulated then return end
        if not addon.db.announce or not addon.db.announce.awards then return end
        if not addon.PlayerIsMasterLooter() then return end
        if not item or not item.link then return end


        local why = item.reasonText or ResponseText(session, winner)

        local bare = previous
            and addon.Locale.Format(T["%s award changed to %s"], item.link, Who(winner))
            or addon.Locale.Format(T["%s awarded to %s"], item.link, Who(winner))
        if why then
            Send(addon.Locale.Format(previous and T["%s award changed to %s (%s)"]
                or T["%s awarded to %s (%s)"], item.link, Who(winner), why), bare)
        else
            Send(bare)
        end
    end)


    addon.Callbacks:Register("ItemUnawarded", function(session, previous, item, runId, movedTo)
        if movedTo or not item or item.simulated or not item.link then return end
        if not addon.db.announce or not addon.db.announce.awards then return end
        if not addon.PlayerIsMasterLooter() then return end
        Send(addon.Locale.Format(T["%s award to %s withdrawn"], item.link, Who(previous)))
    end)


    addon.Callbacks:Register("ItemDelivered", function(session, winner, item)
        if not addon.db.announce or not addon.db.announce.trades then
            addon.Log:D("Announce", "trade not announced: disabled in settings")
            return
        end
        if not addon.PlayerIsMasterLooter() then
            addon.Log:D("Announce", "trade not announced: not the loot master")
            return
        end
        if not item or not item.link then
            addon.Log:WLogOnly("Announce", "trade not announced: no item for session",
                tostring(session))
            return
        end
        if item.owner and winner and addon.Player:IsSame(item.owner, winner) then
            addon.Log:D("Announce", "trade not announced: the holder kept it")
            return
        end
        if not Channel() then
            addon.Log:D("Announce", "trade not announced: not in a group")
            return
        end

        addon.Log:I("Announce", "trade", item.link, "to", tostring(winner))
        Send(addon.Locale.Format(T["%s traded to %s"], item.link, Who(winner)))
    end)



    addon.Callbacks:Register("RollRequested", function(sessions, names)
        if not addon.db.announce or not addon.db.announce.rolls then return end
        if not addon.PlayerIsMasterLooter() then return end
        if names ~= nil then return end
        if not sessions or #sessions == 0 then return end


        local NAMED = 3



        local links = {}
        for _, session in ipairs(sessions) do
            local item = addon.Session:GetItem(session)
            if item and item.link and not item.simulated then
                links[#links + 1] = item.link
            end
        end
        if #links == 0 then return end

        if #links <= NAMED then
            for _, link in ipairs(links) do
                Send(addon.Locale.Format(T["%s - please roll (/roll)"], link))
            end
        else
            Send(addon.Locale.Format(addon.Locale.Plural{
                one = "The council has asked everyone to roll on %d item - /roll once per item.",
                other = "The council has asked everyone to roll on %d items - /roll once per item.",
            }, #links, #links))
        end
    end)

    addon.Log:I("Announce", "ready")
end
