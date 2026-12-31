if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIChat_SessionHistory.lua
--
--  Persists recent player chat across /reload and relog. Lines are captured
--  from the display engine's bridge tail: the FINAL formatted string
--  (player links, class colors, channel prefix included), after Blizzard's
--  secure pipeline produced it. Capture happens in the open world only and
--  never stores secret values; restore replays into both message surfaces
--  through the engine, so replayed lines keep working links and stay inside
--  the range the wheel scrolls. Saved format is compatible with the
--  previous sessionLog schema (message body without timestamp prefix;
--  the prefix is re-applied on restore from serverTime with the current
--  timestamp format).
-------------------------------------------------------------------------------
local _, ns = ...
local ECHAT = ns.ECHAT
if not ECHAT then return end

local strsub = string.sub
local wipe = wipe
local GetTime = GetTime
local GetServerTime = GetServerTime
local pcall = pcall
local date = date

local SV_NAME = "EllesmereUIChatScrollDB"
local MAX_TEXT_LEN = 4096
local RESTORE_DELAY_SEC = 2.0
local RESTORE_RETRY_SEC = 2.0
local RESTORE_MAX_ATTEMPTS = 3
-- Capture starts RESTORE_DELAY + this many seconds after login/reload (avoids login spam).
local SESSION_EPOCH_DELAY_SEC = 3.0

local observerInstalled = false
local restoreToken = 0
local restoredFrames = {}
local sessionEpochTime = nil
local captureSeq = 0
local ownSince = nil -- server time of the first line saved in this session

local eventFrame = CreateFrame("Frame")
local deferFrame = CreateFrame("Frame")
local UnarmDeferredRestore

-- Player-chat events worth persisting; system/loot/combat spam is not.
local CAPTURE_EVENTS = {
    CHAT_MSG_SAY = true, CHAT_MSG_YELL = true,
    CHAT_MSG_EMOTE = true, CHAT_MSG_TEXT_EMOTE = true,
    CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true,
    CHAT_MSG_GUILD = true, CHAT_MSG_OFFICER = true,
    CHAT_MSG_CHANNEL = true,
    CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true,
    CHAT_MSG_WHISPER = true, CHAT_MSG_WHISPER_INFORM = true,
    CHAT_MSG_BN_WHISPER = true, CHAT_MSG_BN_WHISPER_INFORM = true,
}

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local function PersistEnabled()
    if not ECHAT.DB then return false end
    local db = ECHAT.DB()
    if not db then return false end
    return db.persistChatHistory == true
end

local function SessionHistorySafe()
    if not PersistEnabled() then return false end
    if EllesmereUI.InProtectedInstance() then return false end
    if GetCVarBool and GetCVarBool("addonChatRestrictionsForced") then return false end
    return true
end

local function InOpenWorld()
    -- Housing plots register as "scenario" but chat is unrestricted there
    if C_Housing and C_Housing.IsInsideHouseOrPlot and C_Housing.IsInsideHouseOrPlot() then
        return true
    end
    local inInstance, instanceType = IsInInstance()
    if not inInstance then return true end
    return instanceType == "none" or instanceType == ""
end

local function CaptureAllowed()
    if not PersistEnabled() then return false end
    if GetCVarBool and GetCVarBool("addonChatRestrictionsForced") then return false end
    if not InOpenWorld() then return false end
    return true
end

local function MaxLines()
    local maxN = 100
    if ECHAT.DB then
        local db = ECHAT.DB()
        if db and db.persistChatHistoryMaxLines then
            maxN = db.persistChatHistoryMaxLines
        end
    end
    if maxN < 10 then maxN = 10 end
    if maxN > 500 then maxN = 500 end
    return maxN
end

local function IsCombatLogChatFrame(cf)
    if not cf then return false end
    local combat = _G.COMBATLOG
    if combat and cf == combat then return true end
    local fn = _G.IsCombatLog
    if type(fn) == "function" then
        local ok, r = pcall(fn, cf)
        if ok and r then return true end
    end
    return false
end

local function ShouldTrackFrame(cf)
    if not cf or not cf.GetName then return false end
    if cf.isTemporary then return false end
    local name = cf:GetName()
    if not name or not name:match("^ChatFrame%d+$") then return false end
    return not IsCombatLogChatFrame(cf)
end

-- How many lines our own view of a window holds: Max Lines to Keep where this
-- history restores into, never below the 128 of Blizzard's frame.
function ECHAT.HistoryWindowLines(cf)
    if PersistEnabled() and ShouldTrackFrame(cf) then return math.max(128, MaxLines()) end
    return 128
end

local function GetSV()
    local sv = _G[SV_NAME]
    if type(sv) ~= "table" then
        sv = { sessionLog = {} }
        _G[SV_NAME] = sv
    end
    if type(sv.sessionLog) ~= "table" then
        sv.sessionLog = {}
    end
    if sv.byFrame then
        sv.byFrame = nil
    end
    return sv
end

local function IsValidMessage(msg)
    if msg == nil then return false end
    if issecretvalue and issecretvalue(msg) then return false end
    local ok, valid = pcall(function()
        return type(msg) == "string" and msg ~= ""
    end)
    return ok and valid
end

local function MessageForStorage(msg)
    if not IsValidMessage(msg) then return nil end
    local ok, stored = pcall(function()
        if #msg > MAX_TEXT_LEN then
            return strsub(msg, 1, MAX_TEXT_LEN)
        end
        return msg
    end)
    if ok then return stored end
    return nil
end

-- Strip the timestamp Blizzard's formatter baked into the line (our
-- timestampFormat rides the showTimestamps CVar, so captured lines carry it).
-- Also cleans legacy saves that stored the prefix. The prefix is re-applied
-- on restore from serverTime with whatever format is current.
-- Matches: "12:34 ...", "12:34:56 ...", "1:23 AM ...", "12:34:56 PM ..."
local function StripTimestampPrefix(msg)
    if type(msg) ~= "string" then return msg end
    local rest = msg:match("^%d%d?:%d%d:%d%d%s*[AP]M%s+(.+)$")
        or msg:match("^%d%d?:%d%d:%d%d%s+(.+)$")
        or msg:match("^%d%d?:%d%d%s*[AP]M%s+(.+)$")
        or msg:match("^%d%d?:%d%d%s+(.+)$")
    if rest and rest ~= "" then return rest end
    return msg
end

local function TimestampFormatFromDB()
    if not ECHAT.DB then return nil end
    local db = ECHAT.DB()
    local fmt = db and db.timestampFormat
    if fmt == "none" or fmt == "__blizzard" then return nil end
    if type(fmt) == "string" and fmt ~= "" then return fmt end
    return nil
end

local function EffectiveTimestampFormat()
    local fmt = TimestampFormatFromDB()
    if fmt then return fmt end
    if ChatFrameUtil and ChatFrameUtil.GetTimestampFormat then
        local ok, f = pcall(ChatFrameUtil.GetTimestampFormat)
        if ok and f then return f end
    end
    if GetCVar then
        local cvar = GetCVar("showTimestamps")
        if cvar and cvar ~= "" and cvar ~= "none" then return cvar end
    end
    return nil
end

local function FormatTimestampPrefix(serverTime)
    local fmt = EffectiveTimestampFormat()
    if not fmt or not serverTime or not date then return "" end
    local ok, ts = pcall(date, fmt, serverTime)
    if ok and type(ts) == "string" and ts ~= "" then return ts end
    return ""
end

local function RestoreDisplayMessage(entry)
    local body = MessageForStorage(entry and entry.message)
    if not body then return nil end
    body = StripTimestampPrefix(body)
    local prefix = FormatTimestampPrefix(entry.serverTime)
    if prefix ~= "" then return prefix .. body end
    return body
end

local function NormalizeForDedup(msg)
    local text = StripTimestampPrefix(msg)
    if not text then return nil end
    -- A channel counts by its link, never its label: a line can be saved with
    -- one label ([Guild], [2]) and shown with another ([G], [T]).
    text = text:gsub("|H(channel:.-)|h.-|h", "%1 ")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
    text = text:gsub("|r", "")
    return text
end

local TrimLinesToMax = function(lines, maxN)
    local n = #lines
    if n <= maxN then return lines end
    local out = {}
    local start = n - maxN + 1
    for i = start, n do
        out[#out + 1] = lines[i]
    end
    return out
end

local function SortLinesChronological(lines)
    table.sort(lines, function(a, b)
        local ta = a.serverTime or a.timestamp or 0
        local tb = b.serverTime or b.timestamp or 0
        if ta ~= tb then return ta < tb end
        return (a.captureSeq or 0) < (b.captureSeq or 0)
    end)
    return lines
end

local function SanitizeLineList(lines)
    if type(lines) ~= "table" then return nil end
    local out = {}
    for _, L in ipairs(lines) do
        if type(L) == "table" then
            local msg = MessageForStorage(L.message)
            if msg then msg = StripTimestampPrefix(msg) end
            -- Legacy stored lines can carry |K protected-name tokens from a
            -- DEAD session's mapping (captured before the capture-side
            -- substitution existed): unrecoverable and wrongly attributed on
            -- replay, so they are dropped -- this heals poisoned stores on
            -- the first sanitize after update.
            if msg and msg:find("|K", 1, true) then msg = nil end
            if msg then
                out[#out + 1] = {
                    message = msg,
                    event = L.event,
                    guid = L.guid,
                    r = (type(L.r) == "number" and L.r) or 1,
                    g = (type(L.g) == "number" and L.g) or 1,
                    b = (type(L.b) == "number" and L.b) or 1,
                    id = (type(L.id) == "number" and L.id) or 1,
                    timestamp = (type(L.timestamp) == "number" and L.timestamp) or GetTime(),
                    serverTime = (type(L.serverTime) == "number" and L.serverTime) or GetServerTime(),
                    captureSeq = (type(L.captureSeq) == "number" and L.captureSeq) or nil,
                    windows = (type(L.windows) == "number" and L.windows) or nil,
                }
            end
        end
    end
    return TrimLinesToMax(out, MaxLines())
end

local function SanitizeSV()
    local sv = GetSV()
    local cleaned = SanitizeLineList(sv.sessionLog)
    if cleaned and #cleaned > 0 then
        sv.sessionLog = cleaned
    else
        sv.sessionLog = {}
    end
end

-- A saved line notes its windows by number, and a new window takes the number
-- of a closed one. Blizzard gives a window a new channel list when it closes,
-- opens or resets it (ChatFrameMixin:RemoveAllChannels) and at no other time:
-- another list = no longer the window that showed the saved lines.
local windowLists = {} -- [window number] = its channel list, this session
local function NoteWindow(cf)
    local id, list = cf:GetID(), cf.channelList
    local was = windowLists[id]
    if was == list then return end
    windowLists[id] = list
    if not was then return end
    local gone = 2 ^ (id - 1)
    for _, L in ipairs(GetSV().sessionLog) do
        if L.windows and bit.band(L.windows, gone) ~= 0 then L.windows = L.windows - gone end
    end
end
local function NoteWindows()
    for i = 1, 10 do
        local cf = _G["ChatFrame" .. i]
        if cf then NoteWindow(cf) end
    end
end

-- Whether a window's channel list has a channel by the name a line shows:
-- "Trade" stands for "Trade - City" (a colon in some languages), "Services" for
-- "Trade (Services) - City", which is no line of Trade's. A community's
-- ("Community:<club>:<stream>") never matches: its lines are not saved.
local function ListsChannel(list, name)
    name = strlower(name)
    for _, value in pairs(list) do
        value = strlower(value)
        local rest = strsub(name, #value + 1)
        if strsub(name, 1, #value) == value and (rest == "" or rest:find("^[ :]") and not rest:find("^ %("))
           or name:find("(" .. value .. ")", 1, true) then
            return true
        end
    end
    return false
end

-- For a line saved before lines carried their windows: by what the window
-- listens to. Blizzard shows a channel line by the window's own channels; the
-- CHANNEL group, which every new window has, is the channel notices only. It
-- decides for a line whose shortened label no longer says which channel it was.
local function FrameShowsLine(cf, entry)
    local event, channels = entry.event, cf.channelList
    if event == "CHAT_MSG_CHANNEL" then
        if type(channels) ~= "table" then return true end
        if next(channels) == nil then return false end
        local name = entry.message:match("|Hchannel:channel:%d+|h%[%d+%.%s*(.-)%]|h")
        if name then return ListsChannel(channels, name) end
    end
    local chatType = gsub(strsub(event, 10), "_INFORM", "")
    if chatType == "TEXT_EMOTE" then chatType = "EMOTE" end
    local list = cf.messageTypeList
    if type(list) ~= "table" then return true end
    for i = 1, #list do
        if list[i] == chatType then
            return true
        end
    end
    return false
end

local function AppendLogEntry(entry)
    local sv = GetSV()
    local log = sv.sessionLog
    local norm = NormalizeForDedup(entry.message)
    if norm then
        -- The bridge tail fires once per window that displays the line, so
        -- the same message can arrive more than once back to back: the saved
        -- line notes each of its windows.
        local checkN = math.min(#log, 10)
        for i = #log, #log - checkN + 1, -1 do
            if NormalizeForDedup(log[i].message) == norm then
                log[i].windows = bit.bor(log[i].windows or 0, entry.windows)
                return
            end
        end
    end
    log[#log + 1] = entry
    sv.sessionLog = TrimLinesToMax(log, MaxLines())
end

-------------------------------------------------------------------------------
--  Capture: the engine's bridge tail hands us the final formatted line for
--  every message our windows display. Everything here runs in our own
--  execution (the tail is the last step after Blizzard's pipeline finished);
--  secret lines never pass IsValidMessage.
-------------------------------------------------------------------------------

-- Battle.net display names arrive as |K..|k protected-name tokens, resolved by
-- the CLIENT from a SESSION-SCOPED table at render time. Persisting a token
-- and replaying it next session resolves it against the new session's table --
-- the line renders under whichever friend now holds that id (field report
-- 2026-08-16: a whole BN whisper conversation attributed to the wrong friend
-- after an update's relaunch). Capture therefore substitutes each token with
-- the friend's literal BattleTag (stable across sessions): a friend's
-- accountName IS their token string this session, so plain string equality
-- maps token -> tag, and tokens are escaped for literal gsub so the exact
-- token format never matters. Returns nil when any token is left unresolved
-- (friend removed mid-session, non-friend token) -- wrong attribution is
-- worse than a missing line, so such lines are never stored.
-- savedTokens keeps what each token was saved as: the windows go on showing
-- the token, and a restore must know the two for the same line, also once the
-- friend is gone from the list.
local savedTokens = {} -- escaped token -> BattleTag, this session

-- Every friend's token (escaped for gsub) and BattleTag as they are now; nil
-- when none can be read. Copy Chat names its lines by it too.
function ECHAT.BNetTokenTags()
    local map
    local numFriends = BNGetNumFriends and BNGetNumFriends()
    if numFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo then
        for i = 1, numFriends do
            local acc = C_BattleNet.GetFriendAccountInfo(i)
            local tokenName = acc and acc.accountName
            local tag = acc and acc.battleTag
            if tokenName ~= nil and not (issecretvalue and issecretvalue(tokenName))
               and type(tokenName) == "string" and tokenName:find("|K", 1, true)
               and tag ~= nil and not (issecretvalue and issecretvalue(tag))
               and type(tag) == "string" and tag ~= "" then
                map = map or {}
                map[(tokenName:gsub("(%W)", "%%%1"))] = tag
            end
        end
    end
    return map
end

local function ResolveBNetTokens(text)
    if not text:find("|K", 1, true) then return text end
    local map = ECHAT.BNetTokenTags()
    if map then
        for pattern, tag in pairs(map) do
            local n
            text, n = text:gsub(pattern, tag)
            if n > 0 then savedTokens[pattern] = tag end
        end
    end
    if text:find("|K", 1, true) then return nil end
    return text
end

local function OnBridgeLine(cf, msg, r, g, b, chatTypeID, event, eventArgs)
    if not event or not CAPTURE_EVENTS[event] then return end
    if not sessionEpochTime or GetTime() < sessionEpochTime then return end
    if not CaptureAllowed() then return end
    if not ShouldTrackFrame(cf) then return end
    NoteWindow(cf)

    local body = MessageForStorage(msg)
    if not body then return end
    body = StripTimestampPrefix(body)
    if body == "" then return end
    body = ResolveBNetTokens(body)
    if not body then return end

    captureSeq = captureSeq + 1
    local serverTime = GetServerTime()
    ownSince = ownSince or serverTime
    AppendLogEntry({
        event = event,
        -- The sender's GUID (nil when secret): a report names the player by it.
        guid = MessageForStorage(type(eventArgs) == "table" and eventArgs[12]),
        message = body,
        r = (type(r) == "number" and r) or 1,
        g = (type(g) == "number" and g) or 1,
        b = (type(b) == "number" and b) or 1,
        id = (type(chatTypeID) == "number" and chatTypeID) or 1,
        timestamp = GetTime(),
        serverTime = serverTime,
        captureSeq = captureSeq,
        windows = 2 ^ (cf:GetID() - 1), -- the windows that showed it, a bit each
    })
end

-- Our own view let lines of this session go (a lower Max Lines to Keep, the
-- rebuild after a report): from here on a missing one was not taken out on
-- purpose (WindowTakesLine), and the next loading screen brings it back.
function ECHAT.HistoryLinesShed() ownSince = nil end

-- Blizzard removes a reported player's lines from its windows by GUID; the
-- saved log drops the same lines, or the next restore would bring them back.
local function DropReportedSender(guid)
    ECHAT.HistoryLinesShed()
    local log = GetSV().sessionLog
    for i = #log, 1, -1 do
        if log[i].guid == guid then table.remove(log, i) end
    end
end

local function InstallCapture()
    if observerInstalled then return end
    if not ECHAT.EngineSetTailObserver then return end
    observerInstalled = true
    ECHAT.EngineSetTailObserver(OnBridgeLine)
    eventFrame:RegisterEvent("PLAYER_REPORT_SUBMITTED")
end

local function UninstallCapture()
    if not observerInstalled then return end
    observerInstalled = false
    if ECHAT.EngineSetTailObserver then
        ECHAT.EngineSetTailObserver(nil)
    end
end

local function ClearSavedSessionHistory()
    restoreToken = restoreToken + 1
    wipe(restoredFrames)
    captureSeq = 0
    UnarmDeferredRestore()
    eventFrame:UnregisterEvent("PLAYER_REPORT_SUBMITTED")
    GetSV().sessionLog = {}
end

function ECHAT.SnapshotChatSessionHistory()
    if not PersistEnabled() then return end
    NoteWindows()
    SanitizeSV()
end

-------------------------------------------------------------------------------
--  Restore: replay saved lines through the engine's backfill (oldest lines
--  end up above everything already displayed).
-------------------------------------------------------------------------------
UnarmDeferredRestore = function()
    deferFrame:UnregisterAllEvents()
    deferFrame:SetScript("OnEvent", nil)
end

-- Normalized hashes of what a window already shows, so relog restores do not
-- duplicate lines that survived in the engine (O(n) once per window).
local function BuildWindowMessageSet(cf)
    local set = {}
    if not ECHAT.EngineGetMessageLines then return set end
    local raw = {}
    ECHAT.EngineGetMessageLines(cf, raw)
    for i = 1, #raw do
        local stored = MessageForStorage(raw[i])
        if stored then
            -- As the saved copy has it: BattleTags for the |K tokens.
            if stored:find("|K", 1, true) then
                for pattern, tag in pairs(savedTokens) do stored = stored:gsub(pattern, tag) end
            end
            local ok, norm = pcall(NormalizeForDedup, stored)
            if ok and norm then set[norm] = true end
        end
    end
    return set
end

-- The windows a restore can fill, a bit each: open, remembered and ours.
local function OpenWindows()
    local open = 0
    for i = 1, 10 do
        local cf = _G["ChatFrame" .. i]
        if cf and ShouldTrackFrame(cf) and ns._chatWins and ns._chatWins[cf]
            and FCF_IsChatWindowIndexActive(i) then
            open = bit.bor(open, 2 ^ (i - 1))
        end
    end
    return open
end

-- The windows that listen to a line saved without its windows, nil for none. A
-- channel no window carries goes to the first window, if that has channels.
local function ListeningWindows(entry, open)
    local windows = 0
    for i = 1, 10 do
        local own = 2 ^ (i - 1)
        if bit.band(open, own) ~= 0 and FrameShowsLine(_G["ChatFrame" .. i], entry) then
            windows = windows + own
        end
    end
    if windows > 0 then return windows end
    local first = _G.ChatFrame1.channelList
    if entry.event == "CHAT_MSG_CHANNEL" and type(first) == "table" and next(first) ~= nil then return 1 end
    return nil
end

-- A saved line goes back to the windows that showed it, to the first window
-- when none of them is open any more. A line of this session stood in its
-- windows: where it is missing now it was taken out (its conversation moved to
-- a whisper window, the chat cleared), and a loading screen leaves it out.
local function WindowTakesLine(cf, entry, open)
    if not entry.windows then return false end
    local own = 2 ^ (cf:GetID() - 1)
    if ownSince and entry.serverTime >= ownSince and bit.band(entry.windows, own) ~= 0 then return false end
    local mine = bit.band(entry.windows, open)
    if mine == 0 then mine = 1 end
    return bit.band(mine, own) ~= 0
end

local function RestoreWindow(cf, frameName, lines, open)
    if restoredFrames[frameName] then return false end

    local existingSet = BuildWindowMessageSet(cf)

    local pushed = 0
    -- Newest first: each BackFill lands above the previous push, so the final
    -- on-screen order is chronological, above whatever login produced.
    for i = #lines, 1, -1 do
        local entry = lines[i]
        if entry and entry.event and entry.message and WindowTakesLine(cf, entry, open) then
            local norm = NormalizeForDedup(entry.message)
            if not (norm and existingSet[norm]) then
                local text = RestoreDisplayMessage(entry)
                if text and ECHAT.EngineBackfillLine(cf, text, entry.r, entry.g, entry.b, entry.id) then
                    pushed = pushed + 1
                end
            end
        end
    end

    if pushed == 0 then
        return false
    end

    restoredFrames[frameName] = true
    return true
end

local function RunRestore(token)
    if token ~= restoreToken then return end
    if not SessionHistorySafe() then return false end

    local log = GetSV().sessionLog
    if not log or #log == 0 then return false end

    -- Copies of the saved lines: the windows found here are not saved.
    local lines = SanitizeLineList(log)
    if not lines or #lines == 0 then return false end
    lines = SortLinesChronological(lines)
    local open = OpenWindows()
    for i = 1, #lines do
        local entry = lines[i]
        if entry.event and not entry.windows then entry.windows = ListeningWindows(entry, open) end
    end

    local any = false
    for i = 1, 10 do
        local name = "ChatFrame" .. i
        if bit.band(open, 2 ^ (i - 1)) ~= 0 and RestoreWindow(_G[name], name, lines, open) then
            any = true
        end
    end
    return any
end

local TryRestore  -- forward declaration (mutually recursive with ArmDeferredRestore)

local function ArmDeferredRestore(token)
    UnarmDeferredRestore()
    local function onDefer(_, deferEvent, ...)
        if token ~= restoreToken then
            UnarmDeferredRestore()
            return
        end
        if deferEvent == "PLAYER_ENTERING_WORLD" then
            local _, isReloadingUi = ...
            if isReloadingUi then return end
        end
        if not SessionHistorySafe() then return end
        UnarmDeferredRestore()
        TryRestore(token, 1)
    end
    deferFrame:SetScript("OnEvent", onDefer)
    deferFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    deferFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    if C_ChallengeMode then
        deferFrame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
    end
end

TryRestore = function(token, attempt)
    if token ~= restoreToken then return end
    if not PersistEnabled() then return end
    NoteWindows()
    if not SessionHistorySafe() then
        ArmDeferredRestore(token)
        return
    end

    attempt = attempt or 1
    local log = GetSV().sessionLog
    local hasLog = log and #log > 0
    local restored = RunRestore(token)

    if hasLog and not restored and attempt < RESTORE_MAX_ATTEMPTS then
        wipe(restoredFrames)
        C_Timer.After(RESTORE_RETRY_SEC, function()
            TryRestore(token, attempt + 1)
        end)
    end
end

function ECHAT.RestoreChatSessionHistory()
    UnarmDeferredRestore()
    restoreToken = restoreToken + 1
    wipe(restoredFrames)
    local token = restoreToken
    if not PersistEnabled() then return end
    C_Timer.After(RESTORE_DELAY_SEC, function()
        TryRestore(token, 1)
    end)
end

function ECHAT.OnSessionHistoryToggled(enabled)
    ECHAT.EngineApplyMaxLines()
    if enabled then
        ECHAT.InitChatSessionHistory()
        ECHAT.RestoreChatSessionHistory()
    else
        UninstallCapture()
        ClearSavedSessionHistory()
    end
end

-- A profile switch, a spec or a conditional override: records from now on, or
-- no more. The saved lines stay here for the profile that keeps them (a report
-- still drops its sender's); a loading screen or logout with the option off
-- clears them.
function ECHAT.SyncSessionHistory()
    if PersistEnabled() then InstallCapture() else UninstallCapture() end
end

function ECHAT.InitChatSessionHistory()
    if not PersistEnabled() then
        UninstallCapture()
        ClearSavedSessionHistory()
        return
    end
    SanitizeSV()
    InstallCapture()
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LOGOUT")
eventFrame:RegisterEvent("PLAYER_LEAVING_WORLD")

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_REPORT_SUBMITTED" then
        DropReportedSender((...))
        return
    end

    if event == "PLAYER_LOGOUT" or event == "PLAYER_LEAVING_WORLD" then
        if PersistEnabled() then
            ECHAT.SnapshotChatSessionHistory()
        else
            ClearSavedSessionHistory()
        end
        return
    end

    if event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin, isReloadingUi = ...
        if not isInitialLogin and not isReloadingUi then
            if SessionHistorySafe() then
                ECHAT.RestoreChatSessionHistory()
            end
            return
        end
        -- Noted with the option off too: it can be turned on later.
        sessionEpochTime = GetTime() + RESTORE_DELAY_SEC + SESSION_EPOCH_DELAY_SEC
        captureSeq = 0
        ECHAT.InitChatSessionHistory()
        if PersistEnabled() then ECHAT.RestoreChatSessionHistory() end
    end
end)
