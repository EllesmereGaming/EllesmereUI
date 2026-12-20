if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_AutoSell.lua: Auto Sell Category, at a merchant the bags sell what the ticked categories hold.
local ns = select(2, ...)
if not (ns and ns.SellSlots and ns.SlotCategoryKey) then return end
local EUI_Bags = _G.EUI_Bags

local EUI = EllesmereUI
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

local GetItemInfo, GetItemInfoInstant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
local IsCached, RequestData = C_Item.IsItemDataCachedByID, C_Item.RequestLoadItemDataByID
local POOR = Enum.ItemQuality.Poor
local QUEST_CLASS = 12
local BUYBACK = 12
local LIST_MAX = 15
local WAIT_STEP, WAIT_TRIES, DATA_TRIES = 0.3, 40, 10

local AutoSell = {}
ns.AutoSell = AutoSell
AutoSell.BUYBACK = BUYBACK

function AutoSell.Selected()
    local m = BP().bagAutoSellCategories
    return type(m) == "table" and next(m) ~= nil and m or nil
end

function AutoSell.Confirm() return BP().bagAutoSellConfirm ~= false end

function AutoSell.CanSell(cat)
    if not cat then return false end
    local CM = _G.EUI_CategoryManager
    return not (cat._defaultName == CM.JUNK_KEY or cat.isPinned or cat.isRecent or cat.isVirtual or cat.isEquipSet
        or cat.isSetGear or cat.isKeyring or cat.isSpecialBag)
end

-- The categories the bags show, in the sidebar's order; a ticked one the bags hide stays listed to untick
function AutoSell.Choices()
    local CM, out = _G.EUI_CategoryManager, {}
    for _, c in ipairs(CM:GetCategories()) do
        local key = c._defaultName
        if key and AutoSell.CanSell(c) then
            if not CM:IsCategoryOff(c, "bags") then
                out[#out + 1] = { key = key, label = c.name }
            elseif AutoSell.IsOn(key) then
                out[#out + 1] = { key = key, label = EllesmereUI.Lf("%1$s (hidden in the bags)", c.name) }
            end
        end
    end
    return out
end

function AutoSell.IsOn(key)
    local m = BP().bagAutoSellCategories
    return type(m) == "table" and m[key] == true
end

function AutoSell.Set(key, on)
    local p = BP()
    local m = type(p.bagAutoSellCategories) == "table" and p.bagAutoSellCategories or {}
    m[key] = on and true or nil
    p.bagAutoSellCategories = next(m) and m or nil
end

-- What Auto Sell Junk sells at this merchant: left to it
local function JunkSells(info)
    if not (C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUIQoL")) then return false end
    if not (EllesmereUIDB and EllesmereUIDB.autoSellJunk ~= false) then return false end
    local CM = _G.EUI_CategoryManager
    if CM:IsJunkMarkerEnabled() then return CM:IsJunk(info.itemID, info.quality) end
    return info.quality == POOR
end

local function QuestItem(bag, slot, itemID)
    local q = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    if q and (q.isQuestItem or q.questID) then return true end
    return select(6, GetItemInfoInstant(itemID)) == QUEST_CLASS
end

-- Bag items whose data the client has not loaded yet; each is asked for
function AutoSell.Uncached()
    if not IsCached then return 0 end
    local n = 0
    for _, bag in ipairs(ns.Windows.bags.source:Containers()) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and not IsCached(id) then
                n = n + 1
                if RequestData then RequestData(id) end
            end
        end
    end
    return n
end

-- The bag slots a ticked category holds, sellable; classified now when the bags are closed
function AutoSell.Gather(slots, ids)
    local chosen = AutoSell.Selected()
    if not chosen then return end
    local CM = _G.EUI_CategoryManager
    local function Pick(info, bag, slot)
        local id = info.itemID
        if info.isLocked or JunkSells(info) then return false end
        -- Without its data a rule cannot see the item, so its category and protection could be wrong
        if IsCached and not IsCached(id) then
            if RequestData then RequestData(id) end
            return false
        end
        if ns.IsItemProtected(id, bag, slot) or QuestItem(bag, slot, id) then return false end
        local key = ns.SlotCategoryKey(bag, slot, id)
        local _, cat = CM:IndexOf(key)
        return key ~= nil and chosen[key] == true and AutoSell.CanSell(cat)
    end
    ns.ClassifySweep(function() ns.GatherSellSlots(Pick, slots, ids) end)
end

local function Tag() return EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " end

local function Report(sold, earned, left)
    if sold > 0 then
        local msg = EllesmereUI.Lf("Sold %1$d stack(s) from Auto Sell Category", sold)
        if earned > 0 then msg = msg .. "  " .. C_CurrencyInfo.GetCoinTextureString(earned) end
        EllesmereUI.Print(Tag() .. msg)
    end
    if left > 0 then
        EllesmereUI.Print(Tag() .. EllesmereUI.Lf("%1$d stack(s) from Auto Sell Category could not be sold.", left))
    end
end

-- The popup's text: one line per item (icon, name, count), then the totals; and the buyback warning
function AutoSell.Summary(slots)
    local order, byID, stacks, total = {}, {}, 0, 0
    for _, key in ipairs(slots) do
        local info = C_Container.GetContainerItemInfo(math.floor(key / 1000), key % 1000)
        if info and info.itemID then
            local e = byID[info.itemID]
            if not e then
                e = { icon = info.iconFileID or 134400, name = info.hyperlink or info.itemName or tostring(info.itemID), count = 0 }
                byID[info.itemID] = e
                order[#order + 1] = e
            end
            local n = info.stackCount or 1
            e.count = e.count + n
            stacks = stacks + 1
            total = total + ((info.hyperlink and select(11, GetItemInfo(info.hyperlink))) or 0) * n
        end
    end
    local lines = {}
    for i, e in ipairs(order) do
        if i > LIST_MAX then
            lines[#lines + 1] = EllesmereUI.Lf("...and %1$d more", #order - LIST_MAX)
            break
        end
        lines[#lines + 1] = ("|T%s:16:16|t %s x%d"):format(tostring(e.icon), e.name, e.count)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = EllesmereUI.Lf("%1$d stack(s) for %2$s", stacks, C_CurrencyInfo.GetCoinTextureString(total))
    local warn = stacks > BUYBACK
        and EllesmereUI.Lf("The vendor's buyback keeps only the last %1$d items you sell.", BUYBACK) or nil
    return table.concat(lines, "\n"), warn, stacks
end

local function Sell(force, slots, ids)
    local ok = ns.InWindow(ns.Windows.bags, ns.SellSlots, force, slots, ids, 0, Report)
    if ok == false then EllesmereUI.Print(Tag() .. EllesmereUI.L("Auto Sell Category could not sell now.")) end
end

local popup
function AutoSell.ClosePopup()
    if popup then EUI:CloseConfirmPopup(popup); popup = nil end
end

-- The confirmed list, gathered again: only slots that still hold the same item and still qualify
local function StillSellable(slots, ids)
    local fresh, freshIDs = {}, {}
    ns.InWindow(ns.Windows.bags, AutoSell.Gather, fresh, freshIDs)
    local now = {}
    for k, key in ipairs(fresh) do now[key] = freshIDs[k] end
    local outS, outI = {}, {}
    for k, key in ipairs(slots) do
        if now[key] == ids[k] then outS[#outS + 1], outI[#outI + 1] = key, ids[k] end
    end
    return outS, outI
end

local function Run(force)
    local slots, ids = {}, {}
    ns.InWindow(ns.Windows.bags, AutoSell.Gather, slots, ids)
    if #slots == 0 then return end
    if not AutoSell.Confirm() then return Sell(force, slots, ids) end
    local msg, warn = AutoSell.Summary(slots)
    AutoSell.ClosePopup()
    popup = EUI:ShowConfirmPopup({
        title       = "Auto Sell Category",
        message     = msg,
        disclaimer  = warn,
        rawText     = true,
        confirmText = "Sell",
        cancelText  = "Cancel",
        onConfirm   = function()
            popup = nil
            if not ns.MerchantOpen() then return end
            local s2, i2 = StillSellable(slots, ids)
            if #s2 > 0 then Sell(nil, s2, i2) end
        end,
        onCancel    = function() popup = nil end,
    })
end

-- At a merchant, after a running junk sale and once the bag items' data loaded; force: MERCHANT_SHOW was seen
function AutoSell.Start(force, tries, dataTries)
    if not AutoSell.Selected() or InCombatLockdown() or not (force or ns.MerchantOpen()) then return end
    if EUI_Bags and EUI_Bags._junkSelling then
        tries = (tries or 0) + 1
        if tries <= WAIT_TRIES then
            C_Timer.After(WAIT_STEP, function() AutoSell.Start(nil, tries, dataTries) end)
        else
            EllesmereUI.Print(Tag() .. EllesmereUI.L("Auto Sell Category did not run: a junk sale was still going. Visit the merchant again to sell."))
        end
        return
    end
    dataTries = (dataTries or 0) + 1
    if dataTries <= DATA_TRIES and AutoSell.Uncached() > 0 then
        C_Timer.After(WAIT_STEP, function() AutoSell.Start(nil, tries, dataTries) end)
        return
    end
    Run(force)
end

-- Without EllesmereUIQoL nothing calls Start from Auto Sell Junk's sweep: the bags' own merchant trigger does
local merchant = CreateFrame("Frame")
merchant:RegisterEvent("MERCHANT_SHOW")
merchant:RegisterEvent("MERCHANT_CLOSED")
merchant:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_CLOSED" then return AutoSell.ClosePopup() end
    if not (C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUIQoL")) then AutoSell.Start(true) end
end)

if EUI_Bags then
    function EUI_Bags:AutoSellCategories(force) AutoSell.Start(force) end
end
