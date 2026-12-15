if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Chat_LootFilter.lua
--
--  Opt-in: in dungeons and raids, keeps only the results of loot rolls in chat,
--  optionally with the line naming each dropped item. The message filter is
--  only registered while the option is on.
-------------------------------------------------------------------------------
local _, ns = ...
local ECHAT = ns.ECHAT
if not ECHAT then return end
local IsSecret = EllesmereUI.IsSecret

-- Lines are matched against the client's own format strings, so this works in
-- every client language. Results are tested first, since the pattern of a line
-- to hide can match them too ("Everyone passed on" reads as a player's pass).
local KEYS = {
    result = {
        "LOOT_ROLL_WON", "LOOT_ROLL_YOU_WON", "LOOT_ROLL_ALL_PASSED",
        "LOOT_ROLL_WON_NO_SPAM_NEED", "LOOT_ROLL_WON_NO_SPAM_NEED_OFF_SPEC",
        "LOOT_ROLL_WON_NO_SPAM_GREED", "LOOT_ROLL_WON_NO_SPAM_DE",
        "LOOT_ROLL_WON_NO_SPAM_TRANSMOGRIFICATION",
        "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "LOOT_ROLL_YOU_WON_NO_SPAM_NEED_OFF_SPEC",
        "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "LOOT_ROLL_YOU_WON_NO_SPAM_DE",
        "LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG",
    },
    step = {
        "LOOT_ROLL_NEED", "LOOT_ROLL_NEED_SELF", "LOOT_ROLL_NEED_SELF_OFF_SPEC",
        "LOOT_ROLL_GREED", "LOOT_ROLL_GREED_SELF",
        "LOOT_ROLL_DISENCHANT", "LOOT_ROLL_DISENCHANT_SELF",
        "LOOT_ROLL_PASSED", "LOOT_ROLL_PASSED_SELF", "LOOT_ROLL_PASSED_SELF_AUTO",
        "LOOT_ROLL_PASSED_AUTO", "LOOT_ROLL_PASSED_AUTO_FEMALE",
        "LOOT_ROLL_ROLLED_NEED", "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS",
        "LOOT_ROLL_ROLLED_GREED", "LOOT_ROLL_ROLLED_DE", "LOOT_ROLL_ROLLED_TRANSMOG",
        "LOOT_ROLL_LOST_ROLL",
    },
}

local patterns -- KEYS compiled, built the first time the filter is turned on

-- A format string as an anchored Lua pattern, any text standing in for each %s / %d.
local function Compile(fmt)
    local pat = fmt:gsub("%%%d?%$?[sd]", "\1")
        :gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
        :gsub("\1", ".-")
    return "^" .. pat .. "$"
end

local function BuildPatterns()
    patterns = {}
    for name, keys in pairs(KEYS) do
        local list = {}
        for _, key in ipairs(keys) do
            local fmt = _G[key]
            if type(fmt) == "string" and fmt ~= "" then list[#list + 1] = Compile(fmt) end
        end
        patterns[name] = list
    end
    patterns.start = {}
    -- The line that opens a roll is the item link alone behind the [Loot] tag;
    -- with any text allowed there it would match the results as well.
    local start = _G.LOOT_ROLL_STARTED
    if type(start) == "string" then
        -- %d is the history id inside the tag, %s the item.
        local tag, rest = start:match("^(.*)(%%%d?%$?s.*)$")
        if tag then
            local pat = Compile(tag):sub(1, -2) .. "|c[^|]*|Hitem:[^|]*|h%[.-%]|h|r"
            patterns.start[1] = pat .. Compile((rest:gsub("^%%%d?%$?s", ""))):sub(2)
        end
    end
end

local function MatchesAny(msg, list)
    for i = 1, #list do
        if msg:find(list[i]) then return true end
    end
    return false
end

local function LootFilter(_, _, msg)
    local cfg = ECHAT.DB()
    if cfg.lootRollResultsOnly ~= true then return false end
    local _, instanceType = IsInInstance()
    if instanceType ~= "party" and instanceType ~= "raid" then return false end
    if not msg or IsSecret(msg) then return false end
    if MatchesAny(msg, patterns.result) then return false end
    return MatchesAny(msg, patterns.step)
        or (cfg.lootRollShowDrops ~= true and MatchesAny(msg, patterns.start))
end

local registered = false

function ECHAT.ApplyLootFilter()
    local on = ECHAT.DB().lootRollResultsOnly == true
    if on == registered then return end
    registered = on
    if on then
        if not patterns then BuildPatterns() end
        ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_LOOT", LootFilter)
    else
        ChatFrameUtil.RemoveMessageEventFilter("CHAT_MSG_LOOT", LootFilter)
    end
end
