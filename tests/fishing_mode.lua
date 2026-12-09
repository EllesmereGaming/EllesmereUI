if EUI_CLIENT_BLOCKED then return end
EllesmereUI = { IS_FOREVER = true }
local combat = false
local settings = { modeConfigured = true, key = 'T', fishingKey = 'F', lure = true, indicator = false, sound = true, soundMaster = true }
local volumes = { Sound_MasterVolume = '0.25', Sound_EnableAllSound = '1', Sound_EnableSFX = '1', Sound_MusicVolume = '0.5', Sound_AmbienceVolume = '0.4', Sound_SFXVolume = '0.3', Sound_EnableSoundWhenGameIsInBG = '0' }
C_CVar = { GetCVar = function(name) return volumes[name] end }
EllesmereUI.HoldCVar = function(name, value) volumes[name] = value; return true end
EllesmereUI.ReleaseCVar = function(name, value) volumes[name] = value; return true end
local frames, bindings, events = {}, {}, {}
local worn = 'weapon'
local sets, nextSet = {}, 0
local gearState = {}
local function frame(name)
    local f = { attrs = {}, scripts = {}, name = name }
    function f:SetScript(k,v) self.scripts[k] = v end
    function f:SetAttribute(k,v) assert(not combat, "protected attribute in combat"); self.attrs[k] = v end
    function f:GetAttribute(k) return self.attrs[k] end
    function f:RegisterForClicks() end
    function f:Hide() end
    function f:UnregisterAllEvents() end
    function f:RegisterEvent(e) events[e] = true end
    function f:UnregisterEvent(e) events[e] = nil end
    function f:RegisterUnitEvent(e) events[e] = true end
    if name then frames[name] = f end
    return f
end
local frameCount = 0
CreateFrame = function(_, name) frameCount = frameCount + 1; return frame(name or (frameCount == 1 and 'event' or nil)) end
UIParent = {}
InCombatLockdown = function() return combat end
SetOverrideBindingClick = function(owner, _, key, name) bindings[key] = { owner = owner, name = name } end
SetOverrideBinding = function(owner, _, key, action) bindings[key] = { owner = owner, action = action } end
ClearOverrideBindings = function(owner) for key, binding in pairs(bindings) do if binding.owner == owner then bindings[key] = nil end end end
C_EquipmentSet = {
 GetEquipmentSetID = function(name) return sets[name] end,
 GetEquipmentSetInfo = function(id) for name, value in pairs(sets) do if value == id then return name, nil, nil, false end end end,
 CanUseEquipmentSets = function() return true end,
 IsSlotIgnoredForSave = function() return false end,
 CreateEquipmentSet = function(name) nextSet = nextSet + 1; sets[name] = nextSet end,
}
GetInventoryItemLink = function(_, slot) if slot == 16 then return worn end end
GetInventoryItemID = function(_, slot) if slot == 16 and worn == 'pole' then return 123 end end
Enum = { ItemClass = { Weapon = 2 }, ItemWeaponSubclass = { Fishingpole = 20 } }
C_Item = { GetItemInfoInstant = function() return nil,nil,nil,nil,nil,2,20 end, GetItemInfo = function() return nil,nil,nil,10 end }
C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end, GetContainerItemID = function() return 123 end }
NUM_BAG_SLOTS = 4; INVSLOT_MAINHAND = 16
IsPlayerSpell = function(id) return id == 7620 end
C_Spell = { GetSpellName = function() return 'Fishing' end }
GetWeaponEnchantInfo = function() return false end
UnitLevel = function() return 60 end
GetTime = function() return 10 end
C_Timer = { After = function(_, f) f() end }
local writes = 0
EllesmereUI.CharData = function(_, create) if create then writes = writes + 1 end; return gearState end
EllesmereUI.L = function(s) return s end
EllesmereUI.Lf = function(s,...) return s:format(...) end
EllesmereUI.PadGamepadUI = function() return false end
EllesmereUI.CombatQueue = { Defer = function() end }
local feature = { Get = function(k) return settings[k] end, Cfg = function() return settings end, Read = function() return settings end, Start = function(apply) apply() end }
local ns = { Feature = function() return feature end, FishingSupplies = { Resolve = function(choice) if choice == 'none' then return nil end return 456 end, lures = {}, foods = {} } }
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_FishingGear.lua'))('test', ns)
local initialSettings = settings
settings = {}
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
assert(writes == 0, 'disabled fishing does not create character gear state')
settings = initialSettings
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
local toggle = assert(bindings.T, 'toggle key must be bound')
assert(not bindings.F, 'fishing key must retain normal action outside mode')
local button = frames[toggle.name]
button.scripts.PreClick(button, 'LeftButton', true)
assert(button.attrs.type == 'item' and button.attrs.item == 'item:123', 'toggle equips fishing pole')
worn = 'pole'
button.scripts.PostClick(button, 'LeftButton', false)
assert(bindings.F, 'fishing key overridden in mode')
settings.key = nil
settings.sound = true
EllesmereUI._Fishing.Apply()
assert(not bindings.F, 'unbinding toggle releases fishing key')
settings.key = 'T'
EllesmereUI._Fishing.Apply()
settings.fishingKey = 'T'
EllesmereUI._Fishing.Apply()
assert(bindings.T.name == 'EllesmereUIFishingRestoreButton', 'conflicting key keeps toggle binding')
settings.fishingKey = 'F'
EllesmereUI._Fishing.Apply()
combat = true
frames.event.scripts.OnEvent(frames.event, 'PLAYER_REGEN_DISABLED')
combat = false
assert(button.attrs.type == nil, 'toggle action is cleared before combat')
local cast = frames[bindings.F.name]
cast.scripts.PreClick(cast, 'LeftButton', true)
assert(cast.attrs.type == 'macro', 'fishing key applies missing lure')
GetWeaponEnchantInfo = function() return true end
cast.scripts.PreClick(cast, 'LeftButton', true)
assert(cast.attrs.type == 'spell', 'fishing key casts with lure')
cast.scripts.PreClick(cast, 'LeftButton', false)
assert(volumes.Sound_MusicVolume == '0.15', 'fishing reduces music')
assert(volumes.Sound_MasterVolume == '1', 'fishing raises master volume to 100 percent')
worn = 'weapon'
cast.scripts.PreClick(cast, 'LeftButton', true)
assert(cast.attrs.type == 'spell', 'fishing key must never equip gear')
worn = 'pole'
button.scripts.PreClick(button, 'LeftButton', true)
assert(button.attrs.type == 'equipmentset', 'toggle restores previous gear')
button.scripts.PostClick(button, 'LeftButton', false)
assert(not bindings.F, 'fishing key restored after leaving mode')
assert(volumes.Sound_MusicVolume == '0.5' and volumes.Sound_SFXVolume == '0.3' and volumes.Sound_MasterVolume == '0.25', 'leaving mode restores sound volumes')
settings.soundMaster = false
settings.held = nil
cast.scripts.PreClick(cast, 'LeftButton', true)
cast.scripts.PreClick(cast, 'LeftButton', false)
assert(volumes.Sound_MasterVolume == '0.25', 'master volume remains unchanged when option is off')
EllesmereUI._Fishing.Apply()
gearState.active = true
gearState.worn = { [16] = 'different' }
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
local mismatch = frames[bindings.T.name]
mismatch.scripts.PreClick(mismatch, 'LeftButton', true)
assert(mismatch.attrs.type == 'equipmentset', 'restore previous set even if worn gear differs')
mismatch.scripts.PostClick(mismatch, 'LeftButton', false)
assert(not bindings.F, 'manual gear change must not trap mode override')
gearState.active = true
gearState.worn = nil
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
local recovered = frames[bindings.T.name]
recovered.scripts.PreClick(recovered, 'LeftButton', true)
assert(recovered.attrs.type == 'equipmentset', 'toggle restores saved gear after reload')
gearState.active = false
sets[gearState.name] = nil
worn = 'weapon'
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
local recreated = frames[bindings.T.name]
recreated.scripts.PreClick(recreated, 'LeftButton', true)
assert(recreated.attrs.type == 'item', 'deleted set while inactive is recreated before equipping pole')
assert(ns.FishingGear.Valid(gearState), 'new restore set is valid')
settings.modeConfigured = nil
settings.key = 'L'
settings.fishingKey = nil
settings.reel = false
settings.equip = true
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_Fishing.lua'))('test', ns)
assert(bindings.L and bindings.L.name == 'EllesmereUIFishingCastButton', 'legacy fishing key remains a cast binding')
worn = 'weapon'
local legacy = frames[bindings.L.name]
legacy.scripts.PreClick(legacy, 'LeftButton', true)
assert(legacy.attrs.type == 'item' and legacy.attrs.item == 'item:123', 'legacy fishing key still equips a pole')
settings.equip = false
legacy.scripts.PreClick(legacy, 'LeftButton', true)
assert(legacy.attrs.type == 'spell', 'legacy fishing key only casts with Equip Pole off')
print('fishing mode OK')
