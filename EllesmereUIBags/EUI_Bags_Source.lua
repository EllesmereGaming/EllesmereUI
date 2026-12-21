if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Source.lua: the item source a window lays out (containers, items, sort), and the bags window.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local BAG_CONTAINERS = { 0, 1, 2, 3, 4, 5 }
local BAG_MULTI_CONTAINERS = { 0, 1, 2, 3, 4 }
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring
local BAG_KEYRING_CONTAINERS = KEYRING and { 0, 1, 2, 3, 4, 5, KEYRING }

local BagsSource = { kind = "bags" }
BagsSource.__index = BagsSource

function BagsSource:Containers() return BAG_CONTAINERS end
function BagsSource:ScanContainers()
    if BAG_KEYRING_CONTAINERS and I.BP().bagShowKeyring == true then return BAG_KEYRING_CONTAINERS end
    return BAG_CONTAINERS
end
function BagsSource:MultiContainers() return BAG_MULTI_CONTAINERS end
function BagsSource:NumSlots(bag) return C_Container.GetContainerNumSlots(bag) end
function BagsSource:Info(bag, slot) return C_Container.GetContainerItemInfo(bag, slot) end
function BagsSource:Link(bag, slot) return C_Container.GetContainerItemLink(bag, slot) end
function BagsSource:Live() return true end
function BagsSource:SectionLabel(bag, filled, total)
    return ns.BagDisplayName(bag) .. " (" .. filled .. " / " .. total .. ")"
end
function BagsSource:SectionName(bag) return ns.BagDisplayName(bag) end
function BagsSource:OneName() return EllesmereUI.L("Main Bags") end
function BagsSource:OneLabel(filled, total)
    return EllesmereUI.Lf("Main Bags (%d / %d)", filled, total)
end
function BagsSource:Sort(win)
    return ns.InWindow(win, I.BagsSort)
end

function ns.BagsSource()
    return setmetatable({}, BagsSource)
end
ns.BagsSourceProto = BagsSource

I.SetWindow(ns.NewWindow({
    key = "bags", frameName = "EUI_Bags", source = ns.BagsSource(),
    stateKeys = {
        position = "bagsPosition", columns = "bagColumns", height = "bagHeight",
        listWidth = "bagListWidth", sidebarCollapsed = "bagSidebarCollapsed",
        locked = "bagWindowLocked", defaultView = "bagDefaultBagType",
    },
    sidebarTitle = function() return EllesmereUI.L("Categories") end,
    defaultPoint = { "BOTTOMRIGHT", "BOTTOMRIGHT", -50, 50 },
    onSlotMetrics = function()
        if EUI_BagsReagent:IsShown() and EUI_BagsReagent.RefreshInventory then EUI_BagsReagent:RefreshInventory() end
        if EUI_BagsWindow:IsShown() and EUI_BagsWindow.RefreshBags then EUI_BagsWindow:RefreshBags() end
    end,
}))

I.broken = false
