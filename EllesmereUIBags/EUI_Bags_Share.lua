if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Share.lua
--  One category of the player's own as a string: its name, icon, color, rules
--  and Group By choices. Never its items, its Blacklist, a character, a Junk mark
--  or Priority (it could take a gray item from the category that keeps it unsold),
--  so a string from someone else can only add a category. Reading trusts
--  nothing: the known fields alone, each of its type and within its limits, go into
--  new tables, and a text loses its escape codes. Callers: Share... and Import
--  Category in the customization panel (EllesmereUIBags_Visibility.lua).
-------------------------------------------------------------------------------
local ns = select(2, ...)
local CM = _G.EUI_CategoryManager
if not (ns and CM) then return end

local EUI = EllesmereUI
local function BP() return EUI._bagsDB.profile end

local TAG, VERSION = "BagCat", 1
local STRING_MAX = 16000              -- a long set of rules takes about a tenth
local NAME_MAX, WORD_MAX = 30, 40     -- letters, as in the panel's own boxes
local RULES_MAX, WORDS_MAX = 40, 200  -- rules, and names, in a category's whole set
local GAME = EUI.IS_FOREVER and "forever" or "retail"

-- left: something in the rules was not known or out of its limits, and stayed out.
-- rulesFree, wordsFree: what the set may still hold (CleanRules; below 0: too big)
local left, rulesFree, wordsFree

-- s without escape codes and control characters, at most max letters of whole
-- UTF-8; nil when nothing is left
local function CleanText(s, max)
    if type(s) ~= "string" then return nil end
    s = s:sub(1, 1000):gsub("|[TAK].-|[tak]", ""):gsub("|H.-|h(.-)|h", "%1")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|n", " ")
    local out, n = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b = ch:byte()
        local len = b < 128 and 1 or b < 224 and 2 or b < 240 and 3 or 4
        if #ch >= len and b >= 32 and b ~= 127 and b ~= 124 then
            if n == max then break end
            n = n + 1
            out[n] = ch:sub(1, len)
        end
    end
    s = strtrim(table.concat(out))
    return s ~= "" and s or nil
end

local function Whole(v, least, most)
    return type(v) == "number" and v >= least and v <= most and v % 1 == 0 and v or nil
end
local function Flag(v) return v == true or nil end
local function Either(v) if type(v) == "boolean" then return v end end

-- A file ID, a texture path of the game, or an atlas this client has
local function CleanIcon(v)
    if type(v) ~= "string" then return Whole(v, 1, 2147483647) end
    if #v > 200 or v:find("[%c|]") then return nil end
    if v:find("[\\/]") then return v:lower():find("^interface[\\/]") and v or nil end
    return C_Texture.GetAtlasInfo(v) and v or nil
end

-- the marks of v that Known names, as a set (nil: none)
local function Marks(v, Known)
    if type(v) ~= "table" then return nil end
    local set = {}
    for k, on in pairs(v) do
        local key = on == true and Known(k)
        if key then set[key] = true else left = true end
    end
    return next(set) ~= nil and set or nil
end
local function KnownQuality(k) return Whole(k, 0, 8) end
local function KnownSlot(k)
    if k == "Cosmetic" then return k end  -- WoW Forever's list leaves it out
    for _, c in ipairs(ns.RuleSlotChoices()) do if c.key == k then return k end end
end
local function KnownTrack(k)
    if type(k) ~= "string" then return nil end
    for _, name in pairs(EUI.UPGRADE_TRACK_KEYS) do
        if name:lower() == k:lower() then return k end
    end
end

local HOW = { starts = true, ends = true, exact = true }
local function CleanNames(v)
    if type(v) ~= "table" then return nil end
    local list = {}
    for _, n in ipairs(v) do
        wordsFree = wordsFree - 1
        if wordsFree < 0 then break end
        local text = type(n) == "table" and CleanText(n.text, WORD_MAX)
        if not text or n.how ~= nil and not HOW[n.how] then
            left = true
        else
            list[#list + 1] = { text = text, how = n.how }
        end
    end
    return list[1] and list or nil
end

local function Level(v) return Whole(v, 0, 9999) end
local function Price(v) return Whole(v, 0, 1e12) end
local function Class(v) return Whole(v, 0, 255) end
-- a rule's conditions (RuleMatch, EllesmereUIBags_Categories.lua): each value as
-- it is taken over, nil for one that is none
local CONDITIONS = {
    ilvlMin = Level, ilvlMax = Level, sellMin = Price, sellMax = Price, classID = Class, subClassID = Class,
    inSet = Flag, uncollected = Flag, namesAll = Flag, names = CleanNames,
    name = function(v) return CleanText(v, WORD_MAX) end,
    bind = function(v) return (v == "boe" or v == "warbound") and v or nil end,
    expansion = function(v) return v == "current" and v or Whole(v, 0, 99) end,
    quality = function(v) return Marks(v, KnownQuality) end,
    slots = function(v) return Marks(v, KnownSlot) end,
    tracks = function(v) return Marks(v, KnownTrack) end,
}
local function CleanRule(r)
    local out = {}
    for field, v in pairs(type(r) == "table" and r or {}) do
        local clean = CONDITIONS[field]
        v = clean and clean(v)
        if v ~= nil then out[field] = v else left = true end
    end
    if ns.RuleHasConditions(out) then return out end
    left = true
end
-- a category's rules, and whether they are more than a text may hold (what comes
-- first is then cut short: nobody may use it)
local function CleanRules(set)
    if type(set) ~= "table" then return nil end
    rulesFree, wordsFree = RULES_MAX, WORDS_MAX
    local out = {}
    for part, v in pairs(set) do
        if part == "all" then
            -- (an emptied Must Match All is no loss)
            if type(v) ~= "table" or next(v) ~= nil then
                rulesFree = rulesFree - 1
                out.all = CleanRule(v)
            end
        elseif (part == "any" or part == "none") and type(v) == "table" then
            local list = {}
            for _, r in ipairs(v) do
                rulesFree = rulesFree - 1
                if rulesFree < 0 then break end
                list[#list + 1] = CleanRule(r)
            end
            out[part] = list[1] and list or nil
        else
            left = true
        end
    end
    return next(out) ~= nil and out or nil, rulesFree < 0 or wordsFree < 0
end

-- Item levels, prices, expansions, Warbound, upgrade tracks and Cosmetic mean one of the
-- two games
local function OfOneGame(r)
    return r ~= nil and (r.ilvlMin or r.ilvlMax or r.sellMin or r.sellMax or r.tracks
        or r.expansion or r.bind == "warbound" or r.slots and r.slots.Cosmetic) and true or false
end
local function NeedsGame(set)
    if OfOneGame(set.all) then return true end
    for _, r in ipairs(set.any or {}) do if OfOneGame(r) then return true end end
    for _, r in ipairs(set.none or {}) do if OfOneGame(r) then return true end end
    return false
end

-- The string of a category of the player's own; nil for any other. Or nil and a
-- sentence for the player when its rules are too many for one: never a part of them
function CM:ShareCategory(key)
    local cat = self:GetCategories()[self:IndexOf(key) or 0]
    if not (cat and cat.isUserCreated) then return nil end
    local p = BP()
    local function Own(field)
        local m = p[field]
        if type(m) == "table" then return m[key] end
    end
    local rules, big = CleanRules(self:RuleSet(key))
    local c = Own("bagCategoryColor")
    local str = not big and EUI.EncodeShareString(TAG, {
        v = VERSION, name = CleanText(cat.name, NAME_MAX), icon = CleanIcon(cat.icon),
        color = c and ("%02x%02x%02x"):format(c.r * 255 + 0.5, c.g * 255 + 0.5, c.b * 255 + 0.5) or nil,
        rules = rules, game = rules and NeedsGame(rules) and GAME or nil,
        byExpansion = Either(Own("bagNestByExpansionOverride")), bySlot = Either(Own("bagGearSlotOverride")),
        byProperty = ns.ItemPropertyMode(Own("bagItemPropertyOverride")),
    })
    if str and #str <= STRING_MAX then return str end
    return nil, EllesmereUI.L("This category has too many rules to share.")
end

-- What a pasted string holds: a table of its own, nothing saved yet, and a sentence
-- for the player when it may not work as made (nil: it does). Or nil and why not.
function CM:ReadSharedCategory(text)
    text = type(text) == "string" and text:gsub("%s+", "") or ""  -- (a chat can break a long line)
    local ok, data
    if #text <= STRING_MAX then ok, data = pcall(EUI.DecodeShareString, TAG, text) end
    data = ok and type(data) == "table" and data or nil
    if data and type(data.v) == "number" and data.v > VERSION then
        return nil, EllesmereUI.L("This category needs a newer version of EllesmereUI.")
    end
    local name = data and CleanText(data.name, NAME_MAX)
    if not name then return nil, EllesmereUI.L("This is not a category, or a part of it is missing.") end
    left = false
    local rules, big = CleanRules(data.rules)
    if big then return nil, EllesmereUI.L("This category has too many rules to import.") end
    local note = (left or data.rules ~= nil and not rules) and EllesmereUI.L("Some of its rules are not known here and were left out.") or nil
    local entry = {
        name = name, icon = CleanIcon(data.icon), rules = rules,
        byExpansion = Either(data.byExpansion), bySlot = Either(data.bySlot),
        byProperty = ns.ItemPropertyMode(data.byProperty),
    }
    if type(data.color) == "string" then
        local r, g, b = data.color:match("^(%x%x)(%x%x)(%x%x)$")
        if r then entry.color = { r = tonumber(r, 16) / 255, g = tonumber(g, 16) / 255, b = tonumber(b, 16) / 255 } end
    end
    if rules and (data.game == "retail" or data.game == "forever") and data.game ~= GAME then
        local other = data.game == "forever" and EllesmereUI.L("It was made on WoW Forever, so some of its rules may find nothing here.")
            or EllesmereUI.L("It was made on retail, so some of its rules may find nothing here.")
        note = note and note .. " " .. other or other
    end
    return entry, note
end

-- name, or the first free "name (2)", "name (3)" of the names shown
local function FreeName(self, name)
    local taken = {}
    for _, cat in ipairs(self:GetCategories()) do
        if cat.name then taken[cat.name], taken[EUI.L(cat.name)] = true, true end
    end
    local try, i = name, 1
    while taken[try] do
        i = i + 1
        local suffix = " (" .. i .. ")"
        try = CleanText(name, NAME_MAX - #suffix) .. suffix
    end
    return try
end

-- Saves what ReadSharedCategory returned as a new category of the player's own.
-- Returns its index and key; the caller repaints
function CM:AddSharedCategory(entry)
    if type(entry) ~= "table" or not entry.name then return nil end
    local idx = self:AddCustomCategory(FreeName(self, entry.name))
    local key = self:GetCategories()[idx]._defaultName
    if entry.icon then self:SetCategoryIcon(idx, entry.icon) end
    ns.SetKeyed("bagCategoryColor", key, entry.color and CopyTable(entry.color))
    ns.SetKeyed("bagNestByExpansionOverride", key, entry.byExpansion)
    ns.SetKeyed("bagGearSlotOverride", key, entry.bySlot)
    ns.SetKeyed("bagItemPropertyOverride", key, entry.byProperty)
    self:SetRuleSet(key, entry.rules and CopyTable(entry.rules))
    self:FilingChanged()
    return idx, key
end
