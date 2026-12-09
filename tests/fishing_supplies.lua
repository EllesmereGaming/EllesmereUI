if EUI_CLIENT_BLOCKED then return end
EUI_CLIENT_BLOCKED = false
EllesmereUI = { IS_FOREVER = true }
local count = {}
C_Item = { GetItemCount = function(id) return count[id] or 0 end }
local ns = {}
assert(loadfile('EllesmereUIForeverEssentials/EllesmereUIForeverEssentials_FishingSupplies.lua'))('test', ns)
local S = ns.FishingSupplies
assert(S.Resolve('none', S.lures) == nil)
count[6529] = 2
count[291005] = 1
assert(S.Resolve('best', S.lures) == 291005)
assert(S.Resolve(6529, S.lures) == 6529)
assert(S.Resolve(6533, S.lures) == nil)
assert(S.Resolve(123456, S.lures) == nil)
count[13930] = 1
count[4594] = 1
assert(S.Resolve('best', S.foods, 30) == 4594)
assert(S.Resolve('best', S.foods, 35) == 13930)
assert(S.Resolve(13930, S.foods, 30) == nil)
print('fishing supply selection OK')
