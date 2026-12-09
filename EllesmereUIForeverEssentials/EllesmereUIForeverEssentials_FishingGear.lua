if EUI_CLIENT_BLOCKED then return end
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, ns = ...
local G = {}
function G.KeysValid(fishKey, restoreKey)
    return restoreKey ~= nil and restoreKey ~= fishKey
end
function G.SetValid(id, name)
    return id and name and C_EquipmentSet.GetEquipmentSetID(name) == id
        and C_EquipmentSet.GetEquipmentSetInfo(id) == name
end
function G.Valid(state)
    return G.SetValid(state.id, state.name)
end
function G.Capture(state)
    if state.id then
        if G.Valid(state) then return true end
        state.id, state.name, state.worn = nil, nil, nil
    end
    if state.pendingName then
        local id = C_EquipmentSet.GetEquipmentSetID(state.pendingName)
        if id then
            state.id, state.name, state.pendingName = id, state.pendingName, nil
            return true
        end
        state.pendingName = nil
    end
    if not C_EquipmentSet.CanUseEquipmentSets() then return false end
    for slot = 1, 19 do
        if C_EquipmentSet.IsSlotIgnoredForSave(slot) then return false end
    end
    local name = "EUIFishingRestore"
    for i = 0, 99 do
        local candidate = i == 0 and name or name .. i
        if not C_EquipmentSet.GetEquipmentSetID(candidate) then
            state.pendingName = candidate
            C_EquipmentSet.CreateEquipmentSet(candidate)
            local id = C_EquipmentSet.GetEquipmentSetID(candidate)
            if not id then return false end
            state.id, state.name, state.pendingName = id, candidate, nil
            return true
        end
    end
    return false
end
ns.FishingGear = G
