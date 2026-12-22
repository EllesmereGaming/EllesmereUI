if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_LoadoutRules.lua  --  Loadout Manager decision rules
--  The Loadout Manager's decisions, kept free of the game's API so they can
--  be tested outside it. EUI_AuraBuffReminders_Loadouts.lua reads the game
--  and acts on the answers.
-------------------------------------------------------------------------------
local _, ns = ...
local R = {}

-- Answers "none" when nothing would change, "ask" in Ask Before Swap or
-- after the player picked their own loadout here, else "auto". Their pick is
-- never undone without a Yes.
function R.RecheckMode(o)
    if not o.differs then return "none" end
    if o.playerPickedHere or o.askBeforeSwap then return "ask" end
    return "auto"
end

-- The first sighting only records. Logging in or opening the talent panel
-- re-selects the current loadout, which is no change.
function R.IsRealChange(lastActive, specID, configID)
    local last = lastActive[specID]
    if last == nil then return false end
    return last ~= configID
end

-- Whether a saved talent loadout still exists. An empty or unread list may
-- just not have loaded yet, so false needs every list read and filled. Nil
-- means we can't tell.
function R.ConfigLiveness(configID, lists)
    local complete = #lists > 0
    for i = 1, #lists do
        local list = lists[i]
        local ids = list.ok and type(list.ids) == "table" and list.ids or nil
        if not ids or #ids == 0 then
            complete = false
        else
            for j = 1, #ids do
                if ids[j] == configID then return true end
            end
        end
    end
    if complete then return false end
    return nil
end

-- Nil while either talent selection is unknown.
function R.LoadoutLanded(target, active)
    if target == nil or active == nil then return nil end
    return target == active
end

-- Who made a loadout active. "manager" is the one this module loaded last,
-- "spec" came with a spec change, and anything else is "player".
function R.ChangeSource(o)
    if o.managerConfigID ~= nil and o.managerConfigID == o.configID then return "manager" end
    if o.specChanged then return "spec" end
    return "player"
end

-- Cuts to maxChars UTF-8 characters, never inside one.
function R.TruncateUTF8(s, maxChars)
    local i, chars, len = 1, 0, #s
    while i <= len do
        if chars == maxChars then return s:sub(1, i - 1) end
        local b = s:byte(i)
        local size = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
        i = i + size
        chars = chars + 1
    end
    return s
end

-- Until a level is stored, the old Announce Swaps In Chat toggle decides.
-- Off there still kept warnings.
local CHAT_LEVELS = { all = true, warnings = true, off = true }
function R.ChatLevel(stored, announce)
    if CHAT_LEVELS[stored] then return stored end
    if stored == nil and announce == false then return "warnings" end
    return "all"
end

function R.ChatAllowed(level, kind)
    if level == "off" then return false end
    if level == "warnings" then return kind == "warning" end
    return true
end

-------------------------------------------------------------------------------
--  Raid bosses. Each one is an activity of its own,
--  "rb:<instanceID>:<encounterID>". The encounter ID is the
--  DungeonEncounterID that ENCOUNTER_END reports.
-------------------------------------------------------------------------------
function R.BossAct(instanceID, encounterID)
    return ("rb:%d:%d"):format(instanceID, encounterID)
end

-- Returns nil for any other key.
function R.ParseBossAct(key)
    if type(key) ~= "string" then return nil end
    local i, e = key:match("^rb:(%d+):(%d+)$")
    if not i then return nil end
    return tonumber(i), tonumber(e)
end

-- The bosses still to kill in this run, in journal order. Raid Finder plays
-- one wing at a time, and inRun is nil when every boss is in the run.
function R.AliveBosses(bosses, killed, inRun)
    local alive = {}
    for i = 1, #bosses do
        local b = bosses[i]
        if not killed[b.encounterID] and (inRun == nil or inRun[b.encounterID]) then
            alive[#alive + 1] = b
        end
    end
    return alive
end

-- One choice per loadout the bosses need, in first-seen order, with the
-- names of those bosses. needOf(boss) returns nil for a boss that needs
-- none.
function R.GroupChoices(bosses, needOf)
    local choices, byLo = {}, {}
    for i = 1, #bosses do
        local b = bosses[i]
        local lo = needOf(b)
        if lo then
            local c = byLo[lo]
            if not c then
                c = { lo = lo, names = {} }
                byLo[lo] = c
                choices[#choices + 1] = c
            end
            c.names[#c.names + 1] = b.name
        end
    end
    return choices
end

function R.BossPath(choices)
    if #choices == 0 then return "none" end
    if #choices == 1 then return "single" end
    return "picker"
end

-- The selections that put saved runes back, sorted by node ID. A node no
-- longer bought, or no longer offering the saved entry, is left alone. saved
-- maps node IDs to entry IDs, and nodes comes from Folio.ReadNodes.
function R.RuneChanges(saved, nodes)
    local changes = {}
    if type(saved) ~= "table" or type(nodes) ~= "table" then return changes end
    for nodeID, entryID in pairs(saved) do
        local node = nodes[nodeID]
        if node and node.purchased and node.entries and node.entries[entryID] and node.active ~= entryID then
            changes[#changes + 1] = { nodeID = nodeID, entryID = entryID }
        end
    end
    table.sort(changes, function(a, b) return a.nodeID < b.nodeID end)
    return changes
end

function R.SameRunes(a, b)
    for nodeID, entryID in pairs(a) do if b[nodeID] ~= entryID then return false end end
    for nodeID in pairs(b) do if a[nodeID] == nil then return false end end
    return true
end

-- The loadout a rune change goes to. ids are the ones on the active talents,
-- and with several only the one last switched to can be meant.
function R.RuneSaveID(ids, loadedID)
    if #ids == 1 then return ids[1] end
    for _, id in ipairs(ids) do if id == loadedID then return id end end
    return nil
end

-- Numbers the Folio's nodes top to bottom, then left to right.
function R.RuneRows(nodes)
    local list = {}
    for nodeID, node in pairs(nodes or {}) do
        list[#list + 1] = { id = nodeID, y = node.posY or 0, x = node.posX or 0 }
    end
    table.sort(list, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        if a.x ~= b.x then return a.x < b.x end
        return a.id < b.id
    end)
    local rows = {}
    for i = 1, #list do rows[list[i].id] = i end
    return rows
end

-- "combat" and "active" do nothing. "spec" changes spec first, and "load"
-- loads the loadout. With another load on its way, the loadout you have on
-- has to be loaded again.
function R.SwitchStep(o)
    if o.inCombat then return "combat" end
    if o.currentSpecID ~= o.targetSpecID then return "spec" end
    if not o.loading and o.activeConfigID ~= nil and o.activeConfigID == o.targetConfigID then return "active" end
    return "load"
end

-- Follows the player's casts while Switch waits on its spec change. specCast
-- is nil where the game can't tell whether a spell is a spec change, and
-- then we take the first cast to start for it.
function R.SwitchCastStep(o)
    if o.specCast == false then return "none" end
    if o.event == "UNIT_SPELLCAST_START" then
        return o.pendingGUID == nil and "track" or "none"
    end
    if o.event == "UNIT_SPELLCAST_FAILED" or o.event == "UNIT_SPELLCAST_INTERRUPTED" then
        if o.pendingGUID == nil or o.castGUID == o.pendingGUID then return "drop" end
    end
    return "none"
end

-- Nothing runs with the Loadout Manager off. A Switch pick always does,
-- being the player's own. Gear Follows Talents has its own switch, and the
-- rest need their Auto-Swap channel.
function R.RequestChannelOn(o)
    if not o.enabled then return false end
    if o.manual then return true end
    if o.follow and o.followOn then return true end
    return o.channelOn and true or false
end

-- "done" means the loadout was already on and no event will follow. A "sent"
-- load ends with its own events.
function R.LoadOutcome(o)
    if not o.ok or o.commitFailed or o.result == o.error then return "failed" end
    if o.result ~= nil and o.result == o.noChange then return "done" end
    return "sent"
end

-- After a spec change the game can accept a talent load and never cast it.
-- Each later talent event sends it again, up to max times.
function R.LoadResend(o)
    if o.cast or o.busy or o.matches then return "wait" end
    return o.sends < o.max and "send" or "fail"
end

-- "done" also covers a swap the game says worked while its last items are
-- still landing. "report" means the game says it failed.
function R.SwapVerdict(o)
    if o.equipped then return "done" end
    if not o.finished then return "wait" end
    return o.result and "done" or "report"
end

-- Switch's load once the spec has changed. We also load when the new spec's
-- list is in without the loadout, so the load itself can say what is wrong.
function R.SwitchLoadStep(o)
    if o.specChanged then return "drop" end
    if o.settled and (o.listed or o.listLoaded) then return "load" end
    return "wait"
end

-- A spec change can land on another loadout than the one Switch wants. That
-- one is only passing, and its rune commit would block the pick's load, so
-- runes and gear wait for the pick.
function R.SpecLandFollows(o)
    return not (o.by == "spec" and o.switching)
end

-- The new spec can land with the picked loadout already selected. No load
-- comes then, so only its gear and runes follow.
function R.PickAlreadySelected(o)
    return o.targetConfigID ~= nil and o.selectedConfigID == o.targetConfigID
end

-- Old data converts once the specs are known and so is every talent
-- loadout's. After the game says its lists are loaded, whatever is still
-- unknown stays so.
function R.MigrateReady(o)
    if (o.specs or 0) == 0 or o.current == nil then return false end
    return not o.unknown or o.loaded == true
end

-- The difficulty can be missing when you zone in, so a delve the game
-- reports in progress counts too.
function R.IsDelve(kind, delveDifficulty, inProgress)
    if inProgress then return true end
    return kind == "scenario" and delveDifficulty and true or false
end

-- The places /elm preview shows, in the order preview all steps through them.
local RETAIL_PREVIEWS = { "dungeon", "raid", "delve", "arena", "battleground", "timewalking", "world", "spec" }
local FOREVER_PREVIEWS = { "dungeon", "raid", "pvp", "world", "riding" }
local PREVIEW_ALIASES = { bg = "battleground", tw = "timewalking" }
local PREVIEW_NAMES = { all = true, swap = true }
for _, list in ipairs({ RETAIL_PREVIEWS, FOREVER_PREVIEWS }) do
    for _, kind in ipairs(list) do PREVIEW_NAMES[kind] = true end
end
function R.PreviewKinds(forever) return forever and FOREVER_PREVIEWS or RETAIL_PREVIEWS end

-- An unknown preview target answers "preview help". Anything else unknown
-- opens the tab.
function R.SlashCommand(msg)
    local words = {}
    for w in tostring(msg or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local first = words[1]
    if first == "trace" and words[2] == "copy" then return "trace copy" end
    if first == "trace" or first == "save" or first == "tour" then return first end
    if first == "preview" then
        local kind = PREVIEW_ALIASES[words[2]] or words[2]
        if PREVIEW_NAMES[kind] then return "preview " .. kind end
        return "preview help"
    end
    return "open"
end

-- Adds a line to the trace kept for /elm trace copy. A repeated line only
-- counts up, and past max lines the oldest goes.
function R.TraceAdd(log, now, line, max)
    line = tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local last = log[#log]
    if last and last.line == line then
        last.count, last.upTo = last.count + 1, now
        return
    end
    if #log >= max then table.remove(log, 1) end
    log[#log + 1] = { at = now, line = line, count = 1 }
end
-- Nil when the trace is empty.
function R.TraceText(log)
    if #log == 0 then return nil end
    local start, out = log[1].at, {}
    for i, e in ipairs(log) do
        out[i] = ("+%.3f  %s"):format(e.at - start, e.line)
            .. (e.count > 1 and ("  (x%d, last +%.3f)"):format(e.count, e.upTo - start) or "")
    end
    return table.concat(out, "\n")
end

-------------------------------------------------------------------------------
--  Saved loadouts. Each is an object of its own, and a place maps to one by
--  id.
-------------------------------------------------------------------------------
-- Converts the old per-spec data into one loadout per distinct pair of
-- talents and gear, however many buckets hold it.
--
-- A place has one pick for every spec now. The current spec's wins, then the
-- first in spec order. Every other pick stays its own spec's through
-- R.SpecKey, so no spec gains or loses one. Gear-only picks always stay per
-- spec, and so do open world ones, because nothing asks there before the
-- gear goes on.
--
-- The Mythic raid loadout becomes the raid's pick, and the Non-Mythic one
-- stays a saved loadout.
function R.MigrateToSaved(o)
    local list, places, byKey, taken = {}, {}, {}, {}
    local nextID = 1
    local buckets = o.buckets or {}
    local talentGear = o.talentGear or {}
    local talentRunes = o.talentRunes or {}

    local function uniqueName(base)
        local name, i = base, 1
        while taken[name] do
            i = i + 1
            name = base .. " " .. i
        end
        taken[name] = true
        return name
    end

    local function add(gear, configID, talentName, specID)
        local lo = { id = nextID, specID = specID, configID = configID, talentName = talentName, gear = gear }
        lo.name = uniqueName(talentName or gear or "Loadout")
        local runes = configID and talentRunes[configID]
        if type(runes) == "table" then
            lo.runes = {}
            for k, v in pairs(runes) do lo.runes[k] = v end
        end
        list[nextID] = lo
        nextID = nextID + 1
        return lo
    end

    -- Spec order first, then any other bucket, ascending.
    local keys, seen = {}, {}
    for _, key in ipairs(o.specOrder or {}) do
        if buckets[key] ~= nil and not seen[key] then seen[key] = true; keys[#keys + 1] = key end
    end
    local rest = {}
    for key in pairs(buckets) do
        if not seen[key] then rest[#rest + 1] = key end
    end
    table.sort(rest, function(a, b)
        local na, nb = tonumber(a), tonumber(b)
        if na and nb then return na < nb end
        if na or nb then return na ~= nil end
        return tostring(a) < tostring(b)
    end)
    for i = 1, #rest do keys[#keys + 1] = rest[i] end

    local picks = {} -- one { key, spec, acts } per bucket, in order
    local onConfig = {}
    for _, key in ipairs(keys) do
        local bucket = buckets[key]
        if type(bucket) == "table" then
            local held = {}
            picks[#picks + 1] = { key = key, spec = tonumber(key), acts = held }
            for i = 1, #bucket do
                local item = bucket[i]
                local talent = type(item) == "table" and type(item.talent) == "table" and item.talent or nil
                local configID = talent and tonumber(talent.configID) or nil
                -- A talents-only pick used to wear its
                -- talents' linked set, so that set becomes
                -- its gear.
                local gear = item and item.gear
                if gear == nil and configID then gear = talentGear[configID] end
                if item and (gear or configID) then
                    local pairKey = tostring(configID or "-") .. "|" .. tostring(gear or "")
                    local lo = byKey[pairKey]
                    if not lo then
                        local talentName, specID
                        if configID then
                            talentName = (o.nameOf and o.nameOf(configID)) or talent.name
                            specID = (o.specOf and o.specOf(configID)) or tonumber(talent.specID) or tonumber(key)
                            onConfig[configID] = true
                        end
                        lo = add(gear, configID, talentName, specID)
                        byKey[pairKey] = lo
                    end
                    if type(item.acts) == "table" then
                        for act in pairs(item.acts) do held[act] = lo end
                    end
                end
            end
            held.raid = held.raid or held.raidm or held.raidn
            held.raidm, held.raidn = nil, nil
        end
    end

    -- Whether the pick can hold for every spec.
    local function ForAll(p, act, lo) return not p.spec or (act ~= "world" and lo.specID == p.spec) end
    local winner = {}
    for _, p in ipairs(picks) do
        for act, lo in pairs(p.acts) do
            if ForAll(p, act, lo) and (winner[act] == nil or p.key == o.current) then winner[act] = p end
        end
    end
    for _, p in ipairs(picks) do
        for act, lo in pairs(p.acts) do
            if winner[act] == p and ForAll(p, act, lo) then
                places[act] = lo.id
            elseif p.spec then
                places[R.SpecKey(act, p.spec)] = lo.id
            end
        end
    end

    -- A link no loadout uses becomes a loadout of its own.
    local links = {}
    for configID in pairs(talentGear) do
        local id = tonumber(configID)
        if id and not onConfig[id] then links[#links + 1] = id end
    end
    table.sort(links)
    for _, configID in ipairs(links) do
        add(talentGear[configID], configID, o.nameOf and o.nameOf(configID) or nil,
            o.specOf and o.specOf(configID) or nil)
    end

    return { list = list, places = places, nextID = nextID }
end

-- A free name for a new gear set. A clash gets " 2" or " 3", and the base is
-- cut so the result fits max characters.
function R.NewSetName(base, taken, max)
    local name = R.TruncateUTF8(base, max)
    if not taken[name] then return name end
    local i = 1
    while true do
        i = i + 1
        local suffix = " " .. i
        local cut = R.TruncateUTF8(base, max - #suffix):gsub("%s+$", "")
        name = cut .. suffix
        if not taken[name] then return name end
    end
end

function R.GearUpdateMode(gear, otherUsers)
    if gear == nil then return "new" end
    if (otherUsers or 0) == 0 then return "silent" end
    return "ask"
end

function R.LoadoutsOnConfig(list, configID)
    local ids = {}
    for id, lo in pairs(list) do
        if lo.configID == configID then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

-- Only talents loaded outside the manager bring gear and runes along, and
-- only when exactly one loadout uses them. With several we can't tell which
-- one was meant.
function R.FollowLoadoutID(by, ids)
    if by ~= "player" and by ~= "spec" then return nil end
    if type(ids) ~= "table" or #ids ~= 1 then return nil end
    return ids[1]
end

-- A spec's own pick for a place, carried over from the old per-spec
-- loadouts. SpecPlace reads the key back, and returns nil for a plain place.
function R.SpecKey(act, specID) return act .. "@" .. specID end
function R.SpecPlace(key)
    local act, specID = tostring(key):match("^(.+)@(%d+)$")
    return act, tonumber(specID)
end

-- The keys that can hold a place's pick, in the order they win.
function R.PlaceKeys(act, specID, defaultKey)
    local keys = { specID and R.SpecKey(act, specID) or act }
    if specID then keys[2] = act end
    keys[#keys + 1] = defaultKey
    return keys
end

-- "spec" is the prompt for another spec's loadout. The other answers are
-- R.RecheckMode's.
function R.EnterAction(o)
    if not o.hasPick then return "none" end
    if o.pickSpec ~= nil and o.pickSpec ~= o.currentSpec and not o.specFree then return "spec" end
    return R.RecheckMode({ differs = o.differs, playerPickedHere = o.pickedHere, askBeforeSwap = o.ask })
end

-------------------------------------------------------------------------------
--  Page rules for the raid order, the setup checklist and the tour. The
--  texts stay English here, and the options addon localizes them.
-------------------------------------------------------------------------------
-- Ties keep the input order.
function R.MainRaidFirst(raids, bossCount)
    local out = {}
    for i, raid in ipairs(raids or {}) do out[i] = { raid = raid, idx = i, n = (bossCount and bossCount[raid.id]) or 0 } end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.idx < b.idx
    end)
    for i, e in ipairs(out) do out[i] = e.raid end
    return out
end

function R.SetupSteps(forever, s)
    s = s or {}
    if forever then
        return {
            { key = "enable", done = s.enabled and true or false, tourStep = 1 },
            { key = "gearSet", done = s.hasSets and true or false, tourStep = 2 },
            { key = "addLoadout", done = s.hasLoadouts and true or false, tourStep = 2 },
        }
    end
    return {
        { key = "enable", done = s.enabled and true or false, tourStep = 1 },
        { key = "saveLoadout", done = s.saved and true or false, tourStep = 4 },
        { key = "places", done = s.placed and true or false, tourStep = 9 },
    }
end

function R.PageTourSteps(forever)
    if forever then
        return {
            { section = "general", anchor = "enable",
              text = "Turn Loadout Manager on here. Auto-Swap decides whether it swaps on its own or asks you first." },
            { section = "loadouts", anchor = "addRow",
              text = "Pick a gear set and a spec, tick the content it is for, then press Add Loadout." },
            { section = "loadouts", anchor = "cards",
              text = "Edit and delete your loadouts on these cards.\nThat is it. It swaps, or asks, as you enter content.\n/elm opens this page again." },
        }
    end
    return {
        { section = "general", anchor = "enable",
          text = "Turn Loadout Manager on here. Auto-Swap decides whether it swaps on its own or asks you first." },
        { section = "general", anchor = "gearFollows",
          text = "With Gear Follows Talents on, changing talents or spec yourself also equips the gear set saved with those talents. Turn it off here to keep your gear as it is." },
        { section = "general", anchor = "runesFollow",
          text = "Runes Follow Talents does the same for the Omnium Folio runes saved with those talents, and saves rune changes you make.\nSwitch always brings a loadout's gear and runes, even with both off." },
        { section = "loadouts", anchor = "add",
          text = "Add a loadout here. A loadout is a name, talents, runes and a gear set. The talent screen has a button for this too." },
        { section = "loadouts", anchor = "gearColumn",
          text = "Gear sets are made in Blizzard's Equipment Manager (character screen). This column shows the gear set each loadout uses." },
        { section = "loadouts", anchor = "switch",
          text = "Switch changes to this loadout: its spec, talents, runes and gear." },
        { section = "loadouts", anchor = "menu",
          text = "The ... menu has Edit, Update from what I have on, Rename and Delete." },
        { section = "activities", anchor = "filter",
          text = "Show limits the list to one spec's loadouts, or all of them." },
        { section = "activities", anchor = "table",
          text = "Pick which loadout each place uses. A place left empty uses its category default.\nThat is it. It swaps, or asks, as you enter content.\n/elm opens this page again." },
    }
end

-- "load" means the pick's spec landed, and "drop" means another one did.
function R.SwitchOnSpec(o)
    local cur = o.currentSpecID
    if cur == nil or cur == o.fromSpecID then return "wait" end
    if cur == o.targetSpecID then return "load" end
    return "drop"
end

-------------------------------------------------------------------------------
--  Category pages. A category's default covers each of its places that has
--  no loadout of its own.
-------------------------------------------------------------------------------
-- Raid bosses fall back to "raid" through the raid check, not here.
function R.DefaultKeyOf(act)
    local kind = type(act) == "string" and act:match("^([dab]):%d+$")
    return kind and ("def:" .. kind) or nil
end

-- A spec you are not in keeps its last-selected loadout, but that one isn't
-- loaded.
function R.LoadoutActive(rowSpecID, currentSpecID, activeConfigID, configID)
    return rowSpecID ~= nil and rowSpecID == currentSpecID and activeConfigID ~= nil
        and activeConfigID == configID
end

-- The Mythic+ default only covers this season's dungeons. Any other Mythic
-- dungeon swaps nothing.
function R.FallbackKey(act, isSeasonDungeon)
    local def = R.DefaultKeyOf(act)
    if def == "def:d" then
        local id = tonumber(act:match("^d:(%d+)$"))
        if not (id and isSeasonDungeon and isSeasonDungeon(id)) then return nil end
    end
    return def
end

-- Also drops loadouts left holding nothing. Returns true when one held act.
function R.ClearPlace(list, act)
    local held = false
    for i = #list, 1, -1 do
        local acts = list[i].acts
        if type(acts) == "table" and acts[act] then
            acts[act] = nil
            held = true
        end
        if type(acts) ~= "table" or not next(acts) then table.remove(list, i) end
    end
    return held
end

-- Moves act to the loadout with the same gear and talents, or to a new one.
function R.AssignPlace(list, act, gear, talent, sameTalent)
    R.ClearPlace(list, act)
    for i = 1, #list do
        local lo = list[i]
        if lo.gear == gear and sameTalent(lo.talent, talent) then
            lo.acts[act] = true
            return list
        end
    end
    list[#list + 1] = { gear = gear, talent = talent, acts = { [act] = true } }
    return list
end

if ns then ns.LoadoutRules = R end
return R
