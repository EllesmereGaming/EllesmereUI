if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bank_Source.lua: the bank as an item source (tab discovery, Forever bank bags) and the bank's views.
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local ipairs, setmetatable, tonumber = ipairs, setmetatable, tonumber
local GetNumSlots = C_Container.GetContainerNumSlots

function ns.BankDefaultsToOne()
    local one = ns.BankDefaultViewOne()
    if one ~= nil then return one end
    if not EUI._GetBagDefaultType then return false end
    return EUI._GetBagDefaultType(ns.Windows.bags) ~= "all"
end

local FALLBACK_ICONS = {
    5524917, 133668, 4641307, 133659, 133656, 348524, 348520,
    133660, 4549238, 5931149, 4549226, 1379173, 348523, 2023244,
}
local usedFallback, tabIconCache = 0, {}
local function FallbackIcon(bagID)
    local icon = tabIconCache[bagID]
    if icon then return icon end
    usedFallback = usedFallback + 1
    icon = FALLBACK_ICONS[((usedFallback - 1) % #FALLBACK_ICONS) + 1]
    tabIconCache[bagID] = icon
    return icon
end

function ns.BankTabIcon(bagID, icon)
    if icon and icon ~= 134400 then return icon end
    return bagID and FallbackIcon(bagID) or 134400
end

local function EnumBags(prefix)
    local out = {}
    if Enum and Enum.BagIndex then
        for i = 1, 9 do
            local id = Enum.BagIndex[prefix .. i]
            if id then out[#out + 1] = id end
        end
    end
    return out
end
local BAGS_OF = { char = EnumBags("CharacterBankTab_"), warband = EnumBags("AccountBankTab_") }
local function BankType(kind)
    return Enum.BankType and (kind == "warband" and Enum.BankType.Account or Enum.BankType.Character)
end
ns.BankTypeOf = BankType

local function Discover(kind)
    local tabs, warband = {}, kind == "warband"
    if warband and (EUI.IS_FOREVER or (C_Bank and C_Bank.FetchBankLockedReason and Enum.BankType
        and C_Bank.FetchBankLockedReason(Enum.BankType.Account) ~= nil)) then
        return tabs
    end
    local data = C_Bank and C_Bank.FetchPurchasedBankTabData and Enum.BankType
        and C_Bank.FetchPurchasedBankTabData(BankType(kind))
    local bags = BAGS_OF[kind]
    for i = 1, data and #data or #bags do
        local bagID, td = bags[i], data and data[i]
        local numSlots = bagID and GetNumSlots(bagID) or 0
        if numSlots > 0 then
            local name
            if warband then name = (td and td.name) or EllesmereUI.Lf("Tab %1$d", data and i or #tabs + 1)
            else name = (td and td.name) or EllesmereUI.Lf("Bank Tab %1$d", data and i or #tabs + 1) end
            tabs[#tabs + 1] = {
                bagID = bagID, numSlots = numSlots, icon = ns.BankTabIcon(bagID, td and td.icon),
                name = warband and (EllesmereUI.L("Warbank") .. " " .. name) or name, shortName = warband and name or nil,
                depositFlags = (td and td.depositFlags) or 0, isWarband = warband,
            }
        end
    end
    return tabs
end

local BankSource = { kind = "bank" }
BankSource.__index = BankSource

function BankSource:Discover()
    local tabs = Discover(self.bankKind)
    self.tabs = tabs
    local ids = {}
    for i, t in ipairs(tabs) do ids[i] = t.bagID end
    self.ids = ids
    return tabs
end
function BankSource:Tabs() return self.tabs or self:Discover() end
function BankSource:Tab(bagID)
    for _, t in ipairs(self:Tabs()) do if t.bagID == bagID then return t end end
end
function BankSource:Containers()
    if self.only then return { self.only } end
    if not self.ids then self:Discover() end
    return self.ids
end
BankSource.MultiContainers = BankSource.Containers
function BankSource:NumSlots(bag) return GetNumSlots(bag) end
function BankSource:Info(bag, slot) return C_Container.GetContainerItemInfo(bag, slot) end
function BankSource:Link(bag, slot) return C_Container.GetContainerItemLink(bag, slot) end
function BankSource:Live() return true end
function BankSource:BankType() return BankType(self.bankKind) end
function BankSource:SectionName(bag)
    local t = self:Tab(bag)
    return t and t.name or EllesmereUI.Lf("Bank Tab %1$d", bag)
end
function BankSource:SectionLabel(bag, filled)
    return self:SectionName(bag) .. " (" .. filled .. ")"
end
function BankSource:OneName()
    return self.bankKind == "warband" and EllesmereUI.L("Warband Bank") or EllesmereUI.L("Bank")
end
function BankSource:OneLabel(filled, total)
    if self.bankKind == "warband" then return EllesmereUI.Lf("Warband Bank (%1$d / %2$d)", filled, total) end
    return EllesmereUI.Lf("Bank (%1$d / %2$d)", filled, total)
end

local sortLocked = false
function BankSource:Sort(win)
    if sortLocked then return end
    sortLocked = true
    PlaySound(SOUNDKIT.UI_BAG_SORTING_01)
    if ns.Hold and ns.Hold.BeginSort("bank") and win.frame.RefreshBank then win.frame:RefreshBank() end
    -- Blizzard's bank cleanup reads the fill direction the MultiBag sort uses; written only while Sort to Bottom is on.
    if I.BP().bagSortToBottom and C_Container.SetSortBagsRightToLeft then
        C_Container.SetSortBagsRightToLeft(false)
    end
    C_Container.SortBank(self:BankType())
    C_Timer.After(3, function()
        sortLocked = false
        if ns.Hold and ns.Hold.EndSort then ns.Hold.EndSort("bank") end
    end)
end

function ns.BankSource(kind)
    return setmetatable({ bankKind = kind or "char" }, BankSource)
end

local LAYOUTS = { one = "onebag", tabs = "multibag", all = "all" }
function ns.BankViewLayout(view)
    view = view:gsub("^w:", "")
    if view:find("^tab:") then return "tab" end
    return LAYOUTS[view]
end
function ns.BankViewKind(view)
    return view:find("^w:") and "warband" or "char"
end
function ns.BankViewTab(view)
    return tonumber(view:match("tab:(%d+)$"))
end

local VIEW_LABELS = {
    tabs = function() return EllesmereUI.L("All Bank Tabs") end,
    one = function() return EllesmereUI.L("OneBank") end,
    ["w:tabs"] = function() return EllesmereUI.L("All Warbank Tabs") end,
    ["w:one"] = function() return EllesmereUI.L("OneWarbank") end,
}
local VIEW_ICONS = { tabs = 413587, one = 1542860, ["w:tabs"] = 1542854, ["w:one"] = 1542854 }
function ns.BankViews()
    local oneFirst = ns.BankDefaultsToOne()
    local out = {}
    local function Add(id) out[#out + 1] = { id = id, label = VIEW_LABELS[id](), icon = VIEW_ICONS[id] } end
    for _, prefix in ipairs(EUI.IS_FOREVER and { "" } or { "", "w:" }) do
        if oneFirst then Add(prefix .. "one"); Add(prefix .. "tabs")
        else Add(prefix .. "tabs"); Add(prefix .. "one") end
    end
    return out
end

I.broken = false
