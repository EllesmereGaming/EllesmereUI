if EUI_CLIENT_BLOCKED then return end
EUI_CLIENT_BLOCKED = false
EllesmereUI = { IS_FOREVER = true }
local sets, count = {}, 0
C_EquipmentSet = {
    GetEquipmentSetID = function(name) return sets[name] end,
    CanUseEquipmentSets = function() return true end,
    CreateEquipmentSet = function(name) count = count + 1; sets[name] = count end,
    GetEquipmentSetInfo = function(id) for name, value in pairs(sets) do if value == id then return name end end end,
    IsSlotIgnoredForSave = function() return false end,
}
local ns = {}
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_FishingGear.lua'))('test', ns)
local G = ns.FishingGear
local state = {}
assert(not G.KeysValid('F', 'F'))
assert(G.KeysValid('F', 'G'))
sets.OldSet = 7
assert(G.SetValid(7, 'OldSet'))
sets.OldSet = nil
sets.NewSet = 7
assert(not G.SetValid(7, 'OldSet'))
sets.EUIFishingRestore = 45
assert(G.Capture(state))
assert(state.name ~= 'EUIFishingRestore')
local id = state.id
assert(G.Capture(state) and state.id == id and count == 1)
sets[state.name] = nil
assert(not G.Valid(state))
assert(state.id == id)
assert(G.Capture(state), 'deleted restore set is recreated')
assert(G.Valid(state) and state.id ~= id and state.worn == nil)
local pending = { pendingName = 'Delayed' }
local before = count
assert(G.Capture(pending), 'failed creation can be retried')
assert(count == before + 1 and pending.id ~= nil)
pending = { pendingName = 'DelayedExisting' }
sets.DelayedExisting = 99
assert(G.Capture(pending) and pending.id == 99 and pending.pendingName == nil)
print('fishing equipment snapshot OK')
