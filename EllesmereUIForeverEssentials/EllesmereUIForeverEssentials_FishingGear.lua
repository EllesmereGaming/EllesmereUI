if EUI_CLIENT_BLOCKED then return end
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, ns = ...
local G = {}
local FIRST_SLOT, LAST_SLOT = 1, 19
local RETRY_DELAY, DEAD_DELAY, MAX_PASSES = 0.5, 2, 10
local restoring = false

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

-- worn[slot]: the link worn before (false: empty); put[slot]: the item ID the mode equips.
function G.Capture(state, put)
    if state.worn then return end
    local worn = {}
    for slot = FIRST_SLOT, LAST_SLOT do
        worn[slot] = GetInventoryItemLink("player", slot) or false
    end
    state.worn, state.put = worn, put or {}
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
local function Step(worn, put, slot, isFishingItem, used, report)
    local want = worn[slot]
    local wantID = want and LinkID(want) or nil
    local cur = GetInventoryItemID("player", slot)
    if cur == wantID then
        worn[slot] = nil
        return false
    end
    if IsInventoryItemLocked(slot) then return true end
    if cur and put[slot] ~= cur and not isFishingItem(cur) and not WantedElsewhere(worn, cur, slot) then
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

-- One move per slot per pass: an off-hand can't go on until the pole has left both hands.
local function Pass(job, pass)
    local worn, report = job.worn, job.report
    if InCombatLockdown() and not job.weaponsOnly then
        EllesmereUI.CombatQueue.Defer("FishingRestore", function() Pass(job, pass) end)
        return
    end
    if UnitIsDeadOrGhost("player") then
        C_Timer.After(DEAD_DELAY, function() Pass(job, pass) end)
        return
    end
    local used, waiting = {}, false
    ClearCursor()
    for slot = FIRST_SLOT, LAST_SLOT do
        if worn[slot] ~= nil and Step(worn, job.put, slot, job.isFishingItem, used, report) then waiting = true end
        ClearCursor()
    end
    if waiting and pass < MAX_PASSES then
        C_Timer.After(RETRY_DELAY, function() Pass(job, pass + 1) end)
        return
    end
    for slot = FIRST_SLOT, LAST_SLOT do
        if worn[slot] then
            report.missing[#report.missing + 1] = worn[slot]
        elseif worn[slot] == false then
            report.noSpace[#report.noSpace + 1] = GetInventoryItemLink("player", slot)
        end
    end
    job.done(report)
end

local function NewReport() return { missing = {}, noSpace = {}, kept = {} } end

-- Weapons are the only gear the game lets you swap in combat.
local COMBAT_SLOTS = { INVSLOT_MAINHAND, INVSLOT_OFFHAND, INVSLOT_RANGED }

-- A secure macro that puts the saved weapons back; set it before combat locks the button.
function G.CombatMacro(state)
    local worn = state and state.worn
    if not worn then return nil end
    local lines, used = {}, {}
    for _, slot in ipairs(COMBAT_SLOTS) do
        local want = worn[slot]
        local wantID = want and LinkID(want) or nil
        if wantID and GetInventoryItemID("player", slot) ~= wantID then
            local bag, bagSlot = FindInBags(want, wantID, used)
            if bag then
                used[bag * 1000 + bagSlot] = true
                lines[#lines + 1] = ("/equipslot %d %d %d"):format(slot, bag, bagSlot)
            end
        end
    end
    if #lines == 0 then return nil end
    return table.concat(lines, "\n")
end

-- done(report): links in report.missing, report.noSpace and report.kept (changed while fishing).
function G.Restore(state, isFishingItem, done)
    if restoring or not state.worn then return false end
    restoring = true
    Pass({ worn = state.worn, put = state.put or {}, isFishingItem = isFishingItem, report = NewReport(),
        done = function(report)
            state.worn, state.put = nil, nil
            restoring = false
            done(report)
        end }, 1)
    return true
end

local function Always() return true end

-- The current weapons, link or false per combat slot.
function G.Weapons()
    local weapons = {}
    for _, slot in ipairs(COMBAT_SLOTS) do
        weapons[slot] = GetInventoryItemLink("player", slot) or false
    end
    return weapons
end

-- Puts target's weapons on (link or false per combat slot); runs in combat too.
function G.SwapWeapons(target, done)
    local worn = {}
    for _, slot in ipairs(COMBAT_SLOTS) do worn[slot] = target[slot] end
    Pass({ worn = worn, put = {}, isFishingItem = Always, weaponsOnly = true, report = NewReport(), done = done }, 1)
end

ns.FishingGear = G
