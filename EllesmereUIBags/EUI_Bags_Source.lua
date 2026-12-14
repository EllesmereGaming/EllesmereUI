if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Source.lua: the item source a window lays out (containers, items, sort), and the bags window.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local BAG_CONTAINERS = { 0, 1, 2, 3, 4, 5 }
local BAG_MULTI_CONTAINERS = { 0, 1, 2, 3, 4 }

local BagsSource = { kind = "bags" }
BagsSource.__index = BagsSource

-- A bag row's view (only) gathers that bag's items alone (EUI_Bags_Refresh.lua); these stay every bag
function BagsSource:Containers() return BAG_CONTAINERS end
function BagsSource:MultiContainers() return BAG_MULTI_CONTAINERS end
function BagsSource:AllContainers() return BAG_CONTAINERS end
-- The equipped bags as tabs, for the sidebar's bag rows
function BagsSource:Tabs()
    local tabs = {}
    for _, bag in ipairs(BAG_CONTAINERS) do
        local numSlots = self:NumSlots(bag)
        if numSlots and numSlots > 0 then
            local name, icon
            if bag == 0 then
                name, icon = BACKPACK_TOOLTIP or EllesmereUI.L("Backpack"), 133633
            else
                local itemID = GetInventoryItemID("player", C_Container.ContainerIDToInventoryID(bag))
                name = itemID and C_Item.GetItemNameByID(itemID)
                    or (bag == 5 and EllesmereUI.IS_FOREVER and EllesmereUI.L("5th Bag")) or ns.BagDisplayName(bag)
                icon = itemID and C_Item.GetItemIconByID(itemID)
            end
            tabs[#tabs + 1] = { bagID = bag, numSlots = numSlots, name = name, icon = icon }
        end
    end
    return tabs
end
function BagsSource:NumSlots(bag) return C_Container.GetContainerNumSlots(bag) end
function BagsSource:Info(bag, slot) return C_Container.GetContainerItemInfo(bag, slot) end
function BagsSource:Link(bag, slot) return C_Container.GetContainerItemLink(bag, slot) end
function BagsSource:Live() return true end
function BagsSource:SectionLabel(bag, filled, total)
    return ns.BagDisplayName(bag) .. " (" .. filled .. " / " .. total .. ")"
end
function BagsSource:SectionName(bag) return ns.BagDisplayName(bag) end
function BagsSource:Sort(win)
    return ns.InWindow(win, I.BagsSort)
end

function ns.BagsSource()
    return setmetatable({}, BagsSource)
end

local BAG_VIEW_LABELS = { all = "All Items", multibag = "All Bags" }
local views = {}
for i, id in ipairs(I.BAG_VIEWS) do views[i] = { id = id, label = BAG_VIEW_LABELS[id] } end

I.SetWindow(ns.NewWindow({
    key = "bags", frameName = "EUI_Bags", source = ns.BagsSource(), views = views,
    stateKeys = {
        position = "bagsPosition", columns = "bagColumns", height = "bagHeight",
        listWidth = "bagListWidth", sidebarCollapsed = "bagSidebarCollapsed",
        locked = "bagWindowLocked", defaultView = "bagDefaultBagType",
    },
    sidebarTitle = function() return EllesmereUI.L("Categories") end,
    sidebarExtras = function(w, list)
        if w:Cfg("bagHideBagsInSidebar") == true or not w.source:Live() then return end
        ns.SourceTabRows(w.source, "", ns.BAG_ICON, list)
    end,
    hideRows = { key = "bagHideBagsInSidebar", label = function() return EllesmereUI.L("Single Bags") end },
    selectView = function(w, view)
        w.source.only = ns.BankViewTab(view)
        w.view, w.sel, w.group = view, -2, nil
    end,
    viewGone = function(w)
        local bag = w.source.only
        return bag ~= nil and (w:Cfg("bagHideBagsInSidebar") == true or (w.source:NumSlots(bag) or 0) == 0)
    end,
    leaveView = function(w)
        w.source.only, w.view = nil, nil
    end,
    openView = function(w)
        w.source.only, w.view = nil, nil
        w.sel = ns.OpenBagViewIndex()
    end,
    setSource = function(w, source)
        w.source.only, w.view = nil, nil
        w.source = source
    end,
    defaultPoint = { "BOTTOMRIGHT", "BOTTOMRIGHT", -50, 50 },
    onSlotMetrics = function()
        if EUI_BagsWindow:IsShown() and EUI_BagsWindow.RefreshBags then EUI_BagsWindow:RefreshBags() end
    end,
}))

I.broken = false
