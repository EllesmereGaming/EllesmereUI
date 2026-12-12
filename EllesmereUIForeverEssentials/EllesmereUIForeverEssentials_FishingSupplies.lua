if EUI_CLIENT_BLOCKED then return end
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, ns = ...
local supplies = {
    lures = {
        { 6533, 0 }, { 6532, 0 }, { 7307, 0 }, { 291005, 0 },
        { 6530, 0 }, { 6811, 0 }, { 6529, 0 },
    },
    foods = {
        { 13930, 35 }, { 8957, 45 }, { 4594, 25 },
        { 4593, 15 }, { 5476, 5 }, { 6316, 5 },
    },
}
function supplies.Resolve(choice, items, level)
    if not choice or choice == "none" then return end
    for i = 1, #items do
        local item = items[i]
        if (choice == "best" or choice == item[1]) and (not level or level >= item[2])
           and C_Item.GetItemCount(item[1]) > 0 then
            return item[1]
        end
    end
end
ns.FishingSupplies = supplies
