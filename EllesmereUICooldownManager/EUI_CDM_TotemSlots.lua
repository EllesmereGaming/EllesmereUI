if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_TotemSlots.lua
--
--  Which totem slot a spell of the player's filled (12.2 only).
--
--  While the game hides values, GetTotemInfo names nothing and Blizzard's own
--  Cooldown Manager item can hide which slot its totem stands in, so an
--  own-drawn icon (EUI_CDM_OwnDrawn.lua) can ask neither for the slot whose
--  timer it should draw. What stays readable there (measured in game with the
--  totem probe, 2026-12-09): the player's own cast (UNIT_SPELLCAST_SUCCEEDED
--  names its spell), PLAYER_TOTEM_UPDATE and its slot, and whether a slot is
--  filled (the game hands out a timer for it that is not zero). So a slot
--  that fills is the slot of the cast made just before it: the same frame, or
--  up to PAIR_WINDOW earlier; a cast that arrives right after the fill pairs
--  it late.
--
--  Rules the probe runs gave:
--    * a slot keeps its pairing until it empties (a second update for a slot
--      already paired, some 0.2 s after its fill, is no new totem);
--    * one cast can fill several slots (a pack of guardians): the cast's own
--      entry takes the lowest of them;
--    * the same spell cast again: the newest cast's slot (Blizzard's item
--      holds the totem with the most time left).
--
--  What a cast summons (learned once per character). One cast can fill
--  slots that belong to different entries (Call Dreadstalkers: the
--  dreadstalkers, and a Vilefiend that is its own entry with no cast of its
--  own). Blizzard pairs a totem with an entry by the totem's own spell, which
--  only GetTotemInfo names. So wherever the game still names totems (the open
--  world, an instance out of restricted combat) a cast's slots are read,
--  lowest first, and the list is kept for the character
--  (EllesmereUI.CharData("cdmTotemSummons")[cast spell] = { totem spell per
--  slot }). While names are hidden, the same cast's slots take the kept list
--  in the same order (the order was the same in every measured cast). A slot
--  whose totem is named answers only for an entry that lists that spell; a
--  slot with no name answers by its cast.
--
--  ns.TotemSlotForEntry(cooldownID): the slot for a Cooldown Manager entry
--  (its spell, override and linked ids, from Blizzard's copy of the entry),
--  or nil. ns.TotemSlotsWatch(on): the own-drawn file asks for the listening
--  where times can hide (an instance, /euidev). It also runs in the open
--  world for a spec whose Tracked Buffs / Tracked Bars catalogue holds an
--  entry that tracks no aura (a totem's or a guardian's timer): that is where
--  the learning happens, and a totem cast before a key stays paired inside.
--  ns.TotemSlotsSpellsChanged(): the entries' ids are read again.
--  ns.OdTotemPaired() (EUI_CDM_OwnDrawn.lua) is called when a slot gains a
--  pairing, for an icon that asked before the pairing was known.
--  ns._totemGen: one step per totem update (and per change of the listening),
--  for a reader that keeps a slot's timer (a Tracking Bar's fill, TotemBarFill
--  in EUI_CDM_BuffBarTick.lua) and must take it again when the totems change.
--
--  Not covered: a totem or guardian no cast of the player's own summoned (a
--  proc), an entry another spell's cast summons before the character has
--  cast it once where totems are named, and totems that were out before the
--  listening began or before a /reload (until they are cast again).
--
--  Cost: nothing until watched (no event). Watched: two events; a cast is
--  three writes, a totem update one pass over the slots, a newly paired slot
--  one read of its cast's slots.
-------------------------------------------------------------------------------
local _, ns = ...

-- 12.2 ACCESS [CooldownViewer items]: the whole file. Live 12.1 and WoW
-- Forever stop here: nothing below is defined, registered or hooked there.
if EllesmereUI.IS_122 ~= true then return end

local IsSecret = EllesmereUI.IsSecret
local GetTime = GetTime
local wipe = table.wipe

-- Seconds between a cast and the slot it fills (the probe saw 0 to 0.1).
local PAIR_WINDOW = 1

local nSlots = MAX_TOTEMS or 4
local filled = {}       -- slot -> true while a totem stands in it
local paired = {}       -- slot -> the spell whose cast filled it
local pairSeq = {}      -- slot -> the number of that cast (the newest wins)
local unpairedAt = {}   -- slot -> when it filled with no cast to pair
local summoned = {}     -- slot -> its totem's own spell (read, or kept for its cast)
local group, named = {}, {}   -- scratch: one cast's slots and their totems' spells
local entryIds = {}     -- cooldownID -> { [spellID] = true } (false: none)
local castSpell, castAt, castSeq = nil, nil, 0
local scanAt            -- GetTime() of the last pass over the slots
local castSinceScan     -- a cast arrived after that pass
local watching = false
local learnWanted          -- this spec has a totem's or a guardian's timer (nil: not judged)
local frame = ns.TakeShell()
ns._totemGen = 0

local function TimerIsZero(timer) return timer:IsZero() end

-- A slot is filled while the game hands out a timer for it that is not zero.
-- A timer the game will not describe counts as filled: an empty slot has
-- none, or one that says it is zero.
local function SlotFilled(slot)
    local ok, timer = pcall(GetTotemDuration, slot)
    if not ok then return false end
    if IsSecret(timer) then return true end
    if timer == nil then return false end
    local okZero, zero = pcall(TimerIsZero, timer)
    if okZero and IsSecret(zero) then return true end
    if okZero and zero == true then return false end
    return true
end

local function CastFresh(now)
    return castSpell ~= nil and (now - castAt) <= PAIR_WINDOW
end

-- One pass over the slots. eventSlot: the slot a totem update named, if it
-- read plain. True when a slot gained a pairing.
local function Scan(eventSlot)
    local now = GetTime()
    scanAt, castSinceScan = now, false
    local fresh = CastFresh(now)
    local gained = false
    for slot = 1, nSlots do
        if SlotFilled(slot) then
            if not filled[slot] then
                filled[slot] = true
                if fresh then
                    paired[slot], pairSeq[slot], unpairedAt[slot] = castSpell, castSeq, nil
                    gained = true
                else
                    paired[slot], pairSeq[slot], unpairedAt[slot] = nil, nil, now
                end
            elseif slot == eventSlot and fresh then
                if paired[slot] == nil then
                    -- A totem cast again over one whose own cast was never seen.
                    paired[slot], pairSeq[slot], unpairedAt[slot] = castSpell, castSeq, nil
                    gained = true
                elseif paired[slot] == castSpell then
                    -- The same spell cast again over itself: it is the newest.
                    pairSeq[slot] = castSeq
                end
            end
        elseif filled[slot] then
            filled[slot], paired[slot], pairSeq[slot], unpairedAt[slot] = nil, nil, nil, nil
            summoned[slot] = nil
        end
    end
    return gained
end

-- A cast that arrives after its slot filled.
local function PairLate(now)
    local gained = false
    for slot = 1, nSlots do
        local at = unpairedAt[slot]
        if at and filled[slot] and now - at <= PAIR_WINDOW then
            paired[slot], pairSeq[slot], unpairedAt[slot] = castSpell, castSeq, nil
            gained = true
        end
    end
    return gained
end

-- The slots one cast filled, lowest first, each given its totem's own spell:
-- read where the game names totems, and kept for the character when it
-- differs from what is kept; else what is kept for that cast, used only when
-- the cast filled as many slots as were kept (another count is another set
-- of talents, or a slot that was not the cast's). Run when a slot gains a
-- pairing, while every slot of the cast still stands.
local function Assign(spell, seq)
    local n = 0
    for slot = 1, nSlots do
        if filled[slot] and pairSeq[slot] == seq then
            n = n + 1
            group[n] = slot
        end
    end
    if n == 0 then return end
    local plain = true
    for k = 1, n do
        local okInfo, _, _, _, _, _, _, id = pcall(GetTotemInfo, group[k])
        if okInfo and not IsSecret(id) and type(id) == "number" and id > 0 then
            named[k] = id
        else
            plain = false
            break
        end
    end
    local store = EllesmereUI.CharData("cdmTotemSummons", plain)
    local kept = store and store[spell]
    if plain and store then
        local same = type(kept) == "table" and #kept == n
        if same then
            for k = 1, n do
                if kept[k] ~= named[k] then same = false; break end
            end
        end
        if not same then
            kept = {}
            for k = 1, n do kept[k] = named[k] end
            store[spell] = kept
        end
    end
    local use = not plain and type(kept) == "table" and #kept == n
    for k = 1, n do
        summoned[group[k]] = (plain and named[k]) or (use and kept[k]) or nil
    end
end

frame:SetScript("OnEvent", function(_, event, arg1, _, arg3)
    local gained
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- A cast the game will not name pairs nothing.
        if IsSecret(arg3) or type(arg3) ~= "number" then
            castSpell = nil
            return
        end
        castSeq = castSeq + 1
        castSpell, castAt, castSinceScan = arg3, GetTime(), true
        gained = PairLate(castAt)
    else
        local slot = arg1
        if IsSecret(slot) then slot = nil end
        ns._totemGen = ns._totemGen + 1
        gained = Scan(slot)
    end
    if gained then
        Assign(castSpell, castSeq)
        if ns.OdTotemPaired then ns.OdTotemPaired() end
    end
end)

-- The ids a cast for this entry can carry: the entry's spell, its override
-- and linked spells, each with its override and base forms. Blizzard's copy
-- of the entry is never secret. Kept until spells change.
local function EntryIds(cdID)
    local set = entryIds[cdID]
    if set ~= nil then return set or nil end
    set = false
    local gci = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
    local info = gci and gci(cdID)
    local add = ns.CdmAddAuraID
    if type(info) == "table" and add then
        local inc = {}
        add(inc, info.spellID)
        add(inc, info.overrideSpellID)
        add(inc, info.overrideTooltipSpellID)
        local linked = info.linkedSpellIDs
        if type(linked) == "table" then
            for k = 1, #linked do add(inc, linked[k]) end
        end
        if next(inc) then set = inc end
    end
    entryIds[cdID] = set
    return set or nil
end

-- The filled slot the player's own cast for this entry filled: the newest
-- cast's, and the lowest slot of that cast. nil when none is known.
function ns.TotemSlotForEntry(cdID)
    if not watching or IsSecret(cdID) or type(cdID) ~= "number" then return nil end
    -- Blizzard's item can ask in the frame of a totem update before this
    -- file's own handler ran: a pass here right after a cast, once per frame
    -- and once per cast.
    local now = GetTime()
    if CastFresh(now) and (scanAt ~= now or castSinceScan) and Scan(nil) then
        Assign(castSpell, castSeq)
    end
    local inc = EntryIds(cdID)
    if not inc then return nil end
    -- A slot whose totem is named answers for the entries that list that
    -- spell (Blizzard's own rule), whichever cast summoned it; a slot with no
    -- name answers by its cast.
    local best, bestSeq
    for slot = 1, nSlots do
        if filled[slot] and paired[slot] then
            local name = summoned[slot]
            if inc[name or paired[slot]] then
                local seq = pairSeq[slot]
                if not best or seq > bestSeq then best, bestSeq = slot, seq end
            end
        end
    end
    return best
end

function ns.TotemSlotsSpellsChanged()
    wipe(entryIds)
    learnWanted = nil
end

-- Whether this spec's catalogue holds a totem's or a guardian's timer: a
-- Tracked Buff or Tracked Bar entry that tracks no aura. Judged once the
-- Cooldown Manager's data has loaded, again after a spell change.
local function LearnWanted()
    if learnWanted ~= nil then return learnWanted end
    if not ns._cdmDataLoaded then return false end
    learnWanted = false
    local cats = Enum.CooldownViewerCategory
    local getSet = C_CooldownViewer.GetCooldownViewerCategorySet
    local getInfo = C_CooldownViewer.GetCooldownViewerCooldownInfo
    for c = 1, 2 do
        local set = getSet(c == 1 and cats.TrackedBuff or cats.TrackedBar, true)
        if type(set) == "table" then
            for k = 1, #set do
                local info = getInfo(set[k])
                if type(info) == "table" and info.hasAura == false then
                    learnWanted = true
                    return true
                end
            end
        end
    end
    return false
end

function ns.TotemSlotsWatch(on)
    on = ((on or LearnWanted()) and GetTotemDuration) and true or false
    if on == watching then return end
    watching = on
    ns._totemGen = ns._totemGen + 1
    wipe(filled)
    wipe(paired)
    wipe(pairSeq)
    wipe(unpairedAt)
    wipe(summoned)
    castSpell, castAt, castSinceScan = nil, nil, false
    if on then
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        frame:RegisterEvent("PLAYER_TOTEM_UPDATE")
        -- Totems already out are filled and unpaired: none of them counts as
        -- a new fill later, and only its own cast again pairs one.
        for slot = 1, nSlots do
            if SlotFilled(slot) then filled[slot] = true end
        end
        scanAt = GetTime()
    else
        frame:UnregisterAllEvents()
    end
end
