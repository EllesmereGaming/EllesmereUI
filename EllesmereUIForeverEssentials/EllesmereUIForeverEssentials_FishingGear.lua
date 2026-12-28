if EUI_CLIENT_BLOCKED then return end
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, ns = ...
local G = {}
local FIRST_SLOT, LAST_SLOT = 1, 19
local RETRY_DELAY, MAX_PASSES = 0.5, 10
local LAND_PASSES = 4  -- at most, spent waiting for gear already on its way
local restoring = false
local jobs = 0  -- restores and weapon swaps running
local swap      -- the last weapon swap started

function G.KeysValid(fishKey, restoreKey)
    return restoreKey ~= nil and restoreKey ~= fishKey
end

function G.SetValid(id, name)
    return id and name and C_EquipmentSet.GetEquipmentSetID(name) == id
        and C_EquipmentSet.GetEquipmentSetInfo(id) == name
end

local function LinkID(link)
    return link and tonumber(link:match("item:(%d+)"))
end

function G.SetItems(setID)
    local ids = setID and C_EquipmentSet.GetItemIDs(setID)
    if not ids then return nil end
    local put = {}
    for slot, id in pairs(ids) do
        if type(id) == "number" and id > 1 then put[slot] = id end
    end
    return put
end

-- Keeps the chosen set's saved name (login, the options, a set changed). A renamed set still has its ID
-- and its items, and its new name is saved; a deleted set's ID can go to a new one, with other items.
local setItems  -- the chosen set's, as last seen under the saved name
function G.FollowSet(state)
    local id = state and state.fishingSet
    local items = G.SetItems(id)
    if not items then return end
    if not G.SetValid(id, state.fishingSetName) then
        if not (setItems and tCompare(items, setItems)) then return end
        state.fishingSetName = C_EquipmentSet.GetEquipmentSetInfo(id)
    end
    setItems = items
end

-- normal[slot]: the last item worn there that isn't fishing gear (false: empty); false return: items moving, retry.
-- An item of the fishing set (inSet) can be everyday gear too: it is fishing gear only where it was
-- first seen worn while fishing (fishing: the mode on, or a pole in hand). cameOn[slot] keeps that
-- until another item or none is worn there: the item's ID, negative for one that is everyday gear.
-- A record saved without cameOn can't say how a worn item of the set came on. Where it names another
-- item or none for the slot, a trip may have ended with this one still on: it stays fishing gear.
function G.Track(state, inSet, fishing)
    if jobs > 0 then return false end
    -- Before anything is noted: with an item still on its way the whole pass is judged later.
    for slot = FIRST_SLOT, LAST_SLOT do
        if IsInventoryItemLocked(slot) then return false end
    end
    local older = not state.cameOn and state.normal or nil
    local cameOn = state.cameOn or {}
    state.cameOn = cameOn
    local function isFishingItem(slot, id)
        if cameOn[slot] ~= id and cameOn[slot] ~= -id then
            local leftOn = older and older[slot] ~= nil and LinkID(older[slot]) ~= id and inSet(slot, id)
            cameOn[slot] = (fishing or leftOn) and id or -id
        end
        return cameOn[slot] == id and inSet(slot, id)
    end
    local fishingOn = false
    for slot = FIRST_SLOT, LAST_SLOT do
        local id = GetInventoryItemID("player", slot)
        if not id then cameOn[slot] = nil elseif isFishingItem(slot, id) then fishingOn = true end
    end
    local normal = state.normal or {}
    for slot = FIRST_SLOT, LAST_SLOT do
        local id = GetInventoryItemID("player", slot)
        if id then
            if not isFishingItem(slot, id) then normal[slot] = GetInventoryItemLink("player", slot) end
        elseif not fishingOn then
            -- Fishing gear can empty a slot (a two-hand pole takes the off-hand's); that isn't the normal gear.
            normal[slot] = false
        end
    end
    state.normal = normal
    return true
end

function G.Restoring() return restoring end

-- The bag slot holding link (an exact copy first), skipping slots this pass used.
local function FindInBags(link, id, used)
    local match, locked
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = not used[bag * 1000 + slot] and C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id then
                if info.isLocked then
                    locked = true
                elseif info.hyperlink == link then
                    return bag, slot
                else
                    match = match or { bag, slot }
                end
            end
        end
    end
    if match then return match[1], match[2] end
    return nil, nil, locked
end

-- The mode's item for the slot is on its way: until it lands the slot reads as before, its old
-- item locked, or empty with the new one locked in the bags.
local function Coming(slot, id)
    local cur = GetInventoryItemID("player", slot)
    if cur then return cur ~= id and IsInventoryItemLocked(slot) end
    return select(3, FindInBags(nil, id, {})) == true
end

-- Gear is moving in a slot the job is about, asked for by the mode's start or an earlier swap.
local function Landing(job)
    for slot = FIRST_SLOT, LAST_SLOT do
        if job.worn[slot] ~= nil then
            local id = job.modeItems and job.modeItems[slot]
            if IsInventoryItemLocked(slot) or (id and Coming(slot, id)) then return true end
        end
    end
    return false
end

local function WantedElsewhere(worn, id, target)
    for slot = FIRST_SLOT, LAST_SLOT do
        local want = worn[slot]
        if slot ~= target and want and LinkID(want) == id then return true end
    end
end

-- Another equipped slot that holds the item and is waiting for its own; locked: it's moving.
local function FindEquipped(worn, id, target)
    for slot = FIRST_SLOT, LAST_SLOT do
        local want = worn[slot]
        if slot ~= target and want ~= nil and GetInventoryItemID("player", slot) == id
           and (want and LinkID(want)) ~= id then
            if IsInventoryItemLocked(slot) then return nil, true end
            return slot
        end
    end
end

local function FreeBagSlot(used)
    for bag = 0, NUM_BAG_SLOTS do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if family == 0 then
            for _, slot in ipairs(C_Container.GetContainerFreeSlots(bag) or {}) do
                if not used[bag * 1000 + slot] then return bag, slot end
            end
        end
    end
end

-- One slot's move; true while it waits for an item to land.
local function Step(worn, slot, isFishingItem, used, report)
    local want = worn[slot]
    local wantID = want and LinkID(want) or nil
    local cur = GetInventoryItemID("player", slot)
    if cur == wantID then
        worn[slot] = nil
        return false
    end
    if IsInventoryItemLocked(slot) then return true end
    if cur and not isFishingItem(slot, cur) and not WantedElsewhere(worn, cur, slot) then
        report.kept[#report.kept + 1] = GetInventoryItemLink("player", slot)
        worn[slot] = nil
        return false
    end
    if not want then
        local bag, bagSlot = FreeBagSlot(used)
        if not bag then
            report.noSpace[#report.noSpace + 1] = GetInventoryItemLink("player", slot)
            worn[slot] = nil
            return false
        end
        used[bag * 1000 + bagSlot] = true
        PickupInventoryItem(slot)
        C_Container.PickupContainerItem(bag, bagSlot)
        return true
    end
    local bag, bagSlot, inFlight = FindInBags(want, wantID, used)
    if bag then
        used[bag * 1000 + bagSlot] = true
        C_Container.PickupContainerItem(bag, bagSlot)
        EquipCursorItem(slot)
        return true
    end
    if inFlight then return true end
    local from, moving = FindEquipped(worn, wantID, slot)
    if moving then return true end
    if from then
        PickupInventoryItem(from)
        PickupInventoryItem(slot)
        return true
    end
    report.missing[#report.missing + 1] = want
    -- Fishing gear still comes off, so a two-hand pole can't block the off-hand.
    if cur then
        worn[slot] = false
        return true
    end
    worn[slot] = nil
    return false
end

-- Passes held while the player is dead or a ghost, run again once alive; the
-- frame listens only while one is held.
local aliveWait, held
local Pass
local function WhenAlive(job, pass)
    if not aliveWait then
        held = {}
        aliveWait = CreateFrame("Frame")
        aliveWait:SetScript("OnEvent", function(self)
            if UnitIsDeadOrGhost("player") then return end
            self:UnregisterAllEvents()
            local waiting = held
            held = {}
            for i = 1, #waiting do Pass(waiting[i][1], waiting[i][2]) end
        end)
    end
    held[#held + 1] = { job, pass }
    aliveWait:RegisterEvent("PLAYER_ALIVE")
    aliveWait:RegisterEvent("PLAYER_UNGHOST")
end

-- The game refuses gear swaps during a cast or channel, the fishing line included.
function G.Casting()
    return type((UnitCastingInfo("player"))) ~= "nil" or type((UnitChannelInfo("player"))) ~= "nil"
end

-- Passes held during a cast, run again as it ends; the frame listens only while one is held.
local castWait, castHeld
local function RunCastHeld()
    local waiting = castHeld
    castHeld = {}
    for i = 1, #waiting do Pass(waiting[i][1], waiting[i][2]) end
end
local function WhenCastEnds(job, pass)
    if not castWait then
        castHeld = {}
        castWait = CreateFrame("Frame")
        castWait:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            -- A frame later: the ending cast can still read as running.
            C_Timer.After(0, RunCastHeld)
        end)
    end
    castHeld[#castHeld + 1] = { job, pass }
    castWait:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
    castWait:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
end

-- One move per slot per pass: an off-hand can't go on until the pole has left both hands.
Pass = function(job, pass)
    local worn, report = job.worn, job.report
    if InCombatLockdown() and not job.weaponsOnly then
        EllesmereUI.CombatQueue.Defer("FishingRestore", function() Pass(job, pass) end)
        return
    end
    if UnitIsDeadOrGhost("player") then
        WhenAlive(job, pass)
        return
    end
    if next(job.worn) and G.Casting() then
        WhenCastEnds(job, pass)
        return
    end
    ClearCursor()
    -- All of it waits: what lands can push a worn item off (a two-hand pole the off-hand's).
    if pass <= LAND_PASSES and Landing(job) then
        C_Timer.After(RETRY_DELAY, function() Pass(job, pass + 1) end)
        return
    end
    local used, waiting = {}, false
    for slot = FIRST_SLOT, LAST_SLOT do
        if worn[slot] ~= nil and Step(worn, slot, job.isFishingItem, used, report) then waiting = true end
        ClearCursor()
    end
    if waiting and pass < MAX_PASSES then
        C_Timer.After(RETRY_DELAY, function() Pass(job, pass + 1) end)
        return
    end
    for slot = FIRST_SLOT, LAST_SLOT do
        local want = worn[slot]
        if want then
            local bag, _, locked = FindInBags(want, LinkID(want), {})
            local list = (bag or locked) and report.refused or report.missing
            list[#list + 1] = want
        elseif worn[slot] == false then
            report.noSpace[#report.noSpace + 1] = GetInventoryItemLink("player", slot)
        end
    end
    jobs = jobs - 1
    job.done(report)
end

local function Run(job)
    -- A weapon swap still running has nothing left to do: the newer job says what is worn. In combat
    -- it goes on, since a restore's own moves wait for the fight's end.
    if swap and not InCombatLockdown() then swap.worn = {} end
    swap = job.weaponsOnly and job or nil
    jobs = jobs + 1
    Pass(job, 1)
end

local function NewReport() return { missing = {}, refused = {}, noSpace = {}, kept = {} } end

-- Weapons are the only gear the game lets you swap in combat.
local COMBAT_SLOTS = { INVSLOT_MAINHAND, INVSLOT_OFFHAND, INVSLOT_RANGED }

-- A secure macro that puts the saved weapons back; set it before combat locks the button.
-- It names each item, not its bag slot: that holds the pole after a swap, and a repeated press must not equip it.
function G.CombatMacro(state)
    local worn = state and state.normal
    if not worn then return nil end
    local lines, used = {}, {}
    for _, slot in ipairs(COMBAT_SLOTS) do
        local want = worn[slot]
        local wantID = want and LinkID(want) or nil
        if wantID and GetInventoryItemID("player", slot) ~= wantID then
            local bag, bagSlot = FindInBags(want, wantID, used)
            if bag then
                used[bag * 1000 + bagSlot] = true
                local link = C_Container.GetContainerItemInfo(bag, bagSlot).hyperlink
                lines[#lines + 1] = ("/equipslot %d %s"):format(slot, link:match("item:[^|]+"))
            end
        end
    end
    if #lines == 0 then return nil end
    -- The fishing line would block the swap.
    return "/stopcasting\n" .. table.concat(lines, "\n")
end

-- done(report): links in report.missing, report.refused, report.noSpace and report.kept; restorePending outlives a reload.
function G.Restore(state, isFishingItem, done)
    if restoring or not state.normal then return false end
    restoring, state.restorePending = true, true
    Run({ worn = CopyTable(state.normal, true), modeItems = state.modeItems, isFishingItem = isFishingItem, report = NewReport(),
        done = function(report)
            restoring, state.restorePending, state.modeItems = false, nil, nil
            done(report)
        end })
    return true
end

local function Always() return true end

-- The current weapons, link or false per combat slot. One of modeItems still on its way counts as
-- worn; an off-hand it may push off is left out (nil).
function G.Weapons(modeItems)
    local weapons, coming = {}, false
    for _, slot in ipairs(COMBAT_SLOTS) do
        local id = modeItems and modeItems[slot]
        if id and Coming(slot, id) then
            weapons[slot], coming = "item:" .. id, true
        elseif id or not coming then
            weapons[slot] = GetInventoryItemLink("player", slot) or false
        end
    end
    return weapons
end

-- Puts target's weapons on (link, false for none, nil left as it is, per combat slot); runs in combat too.
function G.SwapWeapons(target, modeItems, done)
    local worn = {}
    for _, slot in ipairs(COMBAT_SLOTS) do worn[slot] = target[slot] end
    Run({ worn = worn, modeItems = modeItems, isFishingItem = Always, weaponsOnly = true, report = NewReport(), done = done })
end

ns.FishingGear = G
