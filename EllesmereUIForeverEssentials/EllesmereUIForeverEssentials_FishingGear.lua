if EUI_CLIENT_BLOCKED then return end
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, ns = ...
local G = {}
local FIRST_SLOT, LAST_SLOT = 1, 19
local RETRY_DELAY, MAX_PASSES = 0.5, 8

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

-- state.worn[slot]: the item link worn before fishing, or false for an empty slot.
function G.Capture(state)
    if state.worn then return true end
    local worn = {}
    for slot = FIRST_SLOT, LAST_SLOT do
        worn[slot] = GetInventoryItemLink("player", slot) or false
    end
    state.worn = worn
    return true
end

local function Pending(worn)
    local slots = {}
    for slot = FIRST_SLOT, LAST_SLOT do
        local want = worn[slot]
        if want ~= nil and GetInventoryItemID("player", slot) ~= (want and LinkID(want) or nil) then
            slots[#slots + 1] = slot
        end
    end
    return slots
end

local function FreeBag()
    for bag = 0, NUM_BAG_SLOTS do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if free and free > 0 and family == 0 then return bag end
    end
end

local function Unequip(slot)
    local bag = FreeBag()
    if not bag then return end
    PickupInventoryItem(slot)
    if bag == 0 then
        PutItemInBackpack()
    else
        PutItemInBag(C_Container.ContainerIDToInventoryID(bag))
    end
    ClearCursor()
end

-- Each pass waits for the last one's swaps: an off-hand can't go on while the pole is still in both hands.
local function Pass(state, pass, done)
    if not state.worn then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("FishingRestore", function() Pass(state, pass, done) end)
        return
    end
    local slots = Pending(state.worn)
    if #slots == 0 or pass > MAX_PASSES then
        state.worn = nil
        done(#slots == 0)
        return
    end
    local unequipped = false
    for i = 1, #slots do
        local slot, want = slots[i], state.worn[slots[i]]
        if want then
            C_Item.EquipItemByName(want, slot)
        elseif not unequipped then
            unequipped = true
            Unequip(slot)
        end
    end
    C_Timer.After(RETRY_DELAY, function() Pass(state, pass + 1, done) end)
end

function G.Restore(state, done)
    Pass(state, 1, done)
end

ns.FishingGear = G
