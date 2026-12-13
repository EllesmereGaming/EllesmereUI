if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Reagents.lua
--  WoW Forever: the Reagents section of the bags panel, all off by default.
--  Restock: per class, a vendor tops each reagent up to its Keep amount, one
--  purchase at a time once the bags show the last. Low Reagent Warning: a
--  header icon with the lowest of your class's reagents, red below a share of
--  its Keep amount. Every class's settings can be changed on any character;
--  only your own class's act. Events are registered only while needed.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local EUI = EllesmereUI
if not EUI.IS_FOREVER then return end


local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end
local MY_CLASS = select(2, UnitClass("player"))
local AMMO_SLOT = INVSLOT_AMMO or 0

-- { itemID or "ammo", default keep }; 0 = not bought until set
local CLASSES = { "MAGE", "PRIEST", "PALADIN", "DRUID", "SHAMAN", "ROGUE", "WARLOCK", "HUNTER" }
local REAGENTS = {
    MAGE    = { { 17020, 20 }, { 17031, 10 }, { 17032, 5 }, { 17056, 10 } },
    PRIEST  = { { 17029, 20 }, { 17028, 0 }, { 17056, 10 } },
    PALADIN = { { 21177, 100 }, { 17033, 5 } },
    DRUID   = { { 17026, 20 }, { 17021, 0 }, { 17034, 0 }, { 17035, 0 }, { 17036, 0 }, { 17037, 0 }, { 17038, 5 } },
    SHAMAN  = { { 17030, 5 }, { 17057, 0 }, { 17058, 0 } },
    ROGUE   = { { 5140, 20 }, { 5530, 20 } },
    WARLOCK = { { 5565, 5 }, { 16583, 5 } },
    HUNTER  = { { "ammo", 1000 } },
}
local KEEPS = { 0, 5, 10, 20, 40, 60, 100, 200 }
local AMMO_KEEPS = { 0, 200, 400, 600, 1000, 1500, 2000 }
local WARNS = { 25, 50, 75, 100 }

local Reagents = {}
ns.Reagents = Reagents

local function ClassName(c) return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c]) or c end
local function AmmoID() return GetInventoryItemID("player", AMMO_SLOT) end
-- the item a reagent entry stands for now (ammo: the equipped kind)
local function ItemOf(key) if key == "ammo" then return AmmoID() end return key end

local function Keep(key, default)
    local k = BP().bagReagentKeep
    local v = k and k[key]
    if v == nil then return default end
    return v
end
local function SetKeep(key, v)
    local p = BP()
    p.bagReagentKeep = p.bagReagentKeep or {}
    p.bagReagentKeep[key] = v
end

local function RestockOn(c) local t = BP().bagRestock; return t ~= nil and t[c] == true end
local function WarnOn() return BP().bagReagentWarn == true end
local function WarnPct() return tonumber(BP().bagReagentWarnPct) or 50 end

local function Name(key)
    if key == "ammo" then return EllesmereUI.L("Ammo") end
    return C_Item.GetItemNameByID(key) or ("item:" .. key)
end
local function Icon(key)
    local id = ItemOf(key)
    return (id and C_Item.GetItemIconByID(id)) or (key == "ammo" and 132382) or 134400
end
local function Count(key)
    local id = ItemOf(key)
    return id and C_Item.GetItemCount(id) or 0
end

-------------------------------------------------------------------------------
--  restock: one purchase at a time, the next once the bags show the last
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local queue, started

local function FindOnMerchant(itemID)
    for i = 1, GetMerchantNumItems() do
        if GetMerchantItemID(i) == itemID then return i end
    end
end

local function Finish()
    queue = nil
    events:UnregisterEvent("BAG_UPDATE_DELAYED")
    events:UnregisterEvent("UI_ERROR_MESSAGE")
    events:UnregisterEvent("MERCHANT_CLOSED")
    -- what actually arrived, not what was asked for
    for _, q in ipairs(started or {}) do
        local got = q.id and (C_Item.GetItemCount(q.id) - q.base) or 0
        if got > 0 then EUI.Print(EllesmereUI.Lf("Restocked %1$s x %2$s.", got, Name(q.key))) end
    end
    started = nil
end

-- the next purchase, or the end; called on start and after each bag update
local function Step()
    if not queue then return end
    while queue[1] do
        local q = queue[1]
        local id = q.id
        -- a purchase still on its way: wait for the bags to show it
        if q.wait and C_Item.GetItemCount(id) <= q.wait then return end
        q.wait = nil
        local need = id and (q.keep - C_Item.GetItemCount(id)) or 0
        local index = id and FindOnMerchant(id)
        local info = index and C_MerchantFrame.GetItemInfo(index)
        if need > 0 and info and not info.hasExtendedCost and not info.currencyID and (info.price or 0) > 0 then
            local step = max(info.stackCount or 1, 1)
            local cap = max(floor((GetMerchantItemMaxStack(index) or step) / step) * step, step)
            -- whole purchases only, as many as the money covers
            local afford = floor(GetMoney() / info.price) * step
            local n = min(ceil(need / step) * step, cap, afford)
            if info.numAvailable and info.numAvailable >= 0 then n = min(n, info.numAvailable * step) end
            if n <= 0 then
                table.remove(queue, 1)
            else
                q.wait = C_Item.GetItemCount(id)
                BuyMerchantItem(index, n)
                return
            end
        else
            table.remove(queue, 1)
        end
    end
    Finish()
end

local function Start()
    if queue or not RestockOn(MY_CLASS) then return end
    queue, started = {}, {}
    for _, r in ipairs(REAGENTS[MY_CLASS] or {}) do
        local keep, id = Keep(r[1], r[2]), ItemOf(r[1])
        if keep > 0 and id then
            local q = { key = r[1], id = id, keep = keep, base = C_Item.GetItemCount(id) }
            queue[#queue + 1], started[#started + 1] = q, q
        end
    end
    events:RegisterEvent("BAG_UPDATE_DELAYED")
    events:RegisterEvent("UI_ERROR_MESSAGE")
    events:RegisterEvent("MERCHANT_CLOSED")
    Step()
end

-------------------------------------------------------------------------------
--  low reagent warning: a header icon with the lowest reagent
-------------------------------------------------------------------------------
local btn

-- the reagent furthest below its keep amount (ratio), and whether it is low
local function Lowest()
    local best, bestRatio
    for _, r in ipairs(REAGENTS[MY_CLASS] or {}) do
        local keep = Keep(r[1], r[2])
        if keep > 0 and ItemOf(r[1]) then
            local ratio = Count(r[1]) / keep
            if not bestRatio or ratio < bestRatio then best, bestRatio = r[1], ratio end
        end
    end
    return best, bestRatio and bestRatio * 100 < WarnPct()
end

local function PaintIcon()
    if not (btn and btn:IsShown()) then return end
    local key, low = Lowest()
    if not key then return end
    btn.icon:SetTexture(Icon(key))
    btn.count:SetText(Count(key))
    if low then btn.count:SetTextColor(1, 0.25, 0.25) else btn.count:SetTextColor(1, 1, 1) end
end

local function Tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(EllesmereUI.L("Reagents"), 1, 1, 1)
    for _, r in ipairs(REAGENTS[MY_CLASS] or {}) do
        local keep = Keep(r[1], r[2])
        if keep > 0 and ItemOf(r[1]) then
            local n = Count(r[1])
            local low = n * 100 / keep < WarnPct()
            local gb = low and 0.25 or 1
            GameTooltip:AddDoubleLine(Name(r[1]), n .. " / " .. keep, 0.8, 0.8, 0.8, 1, gb, gb)
        end
    end
    GameTooltip:Show()
end

local function Build()
    local b = CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(24, 24)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("CENTER")
    -- a square item icon: round it to sit inside the rim
    local mask = b:CreateMaskTexture()
    mask:SetAllPoints(b.icon)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    b.icon:AddMaskTexture(mask)
    b.icon:SetAlpha(0.9)
    if C_Texture.GetAtlasInfo("bag-border") then
        b.rim = b:CreateTexture(nil, "OVERLAY")
        b.rim:SetAllPoints()
        b.rim:SetAtlas("bag-border")
        b.rim:SetAlpha(0.9)
    end
    b.count = b:CreateFontString(nil, "OVERLAY")
    b.count:SetFont(EUI.GetFontPath("bags"), 10, EUI.GetFontOutlineFlag("bags"))
    b.count:SetPoint("BOTTOMRIGHT", 1, 0)
    b:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        if self.rim then self.rim:SetAlpha(1) end
        Tip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        if self.rim then self.rim:SetAlpha(0.9) end
        GameTooltip:Hide()
    end)
    b:SetScript("OnShow", PaintIcon)
    btn = b
end

events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        Start()
    elseif event == "MERCHANT_CLOSED" or event == "UI_ERROR_MESSAGE" then
        if queue then Finish() end
    elseif event == "BAG_UPDATE_DELAYED" then
        if queue then Step() end
        PaintIcon()
        if btn and GameTooltip:IsOwned(btn) then Tip(btn) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        events:UnregisterEvent("PLAYER_ENTERING_WORLD")
        -- item names for the menus and messages
        for _, list in pairs(REAGENTS) do
            for _, r in ipairs(list) do
                if r[1] ~= "ammo" then C_Item.RequestLoadItemDataByID(r[1]) end
            end
        end
        Reagents.SyncEvents()
    end
end)
events:RegisterEvent("PLAYER_ENTERING_WORLD")

local function IconShown() return WarnOn() and (Lowest()) ~= nil end

function Reagents.SyncEvents()
    if RestockOn(MY_CLASS) then events:RegisterEvent("MERCHANT_SHOW") else events:UnregisterEvent("MERCHANT_SHOW") end
    if IconShown() or queue then
        events:RegisterEvent("BAG_UPDATE_DELAYED")
    else
        events:UnregisterEvent("BAG_UPDATE_DELAYED")
    end
end

-- the header's icon, left of prev (SyncHeaderIcons); nil while off or with
-- nothing to watch
function ns.SyncReagentIcon(prev)
    local on = IconShown()
    Reagents.SyncEvents()
    if on and not btn then Build() end
    if not btn then return nil end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    btn:SetShown(on)
    if on then PaintIcon() end
    return on and btn or nil
end

local function Sync()
    if EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() else Reagents.SyncEvents() end
end

-------------------------------------------------------------------------------
--  the panel's Reagents rows (EllesmereUIBags_Visibility.lua)
-------------------------------------------------------------------------------
local function ClassIcon(c) return "Interface\\Icons\\ClassIcon_" .. c:sub(1, 1) .. c:sub(2):lower() end

-- each row: label, icon, on, toggle, menu key, dim (no use on this class)
function Reagents.Rows()
    local rows = {}
    local mine = REAGENTS[MY_CLASS] ~= nil
    rows[1] = { label = EllesmereUI.L("Low Reagent Warning"), icon = C_Item.GetItemIconByID(17020) or 134400, on = WarnOn(), key = "reagent:warn", dim = not mine, line = true,
        tip = EllesmereUI.L("Shows a header icon with your lowest class reagent. It turns red when one runs low."),
        toggle = function()
            local p = BP()
            p.bagReagentWarn = not p.bagReagentWarn or nil
            Sync()
        end }
    local S = ns.Shards
    if S then
        rows[2] = { label = EllesmereUI.L("Delete Extra Shards"), icon = C_Item.GetItemIconByID(6265) or 134075, on = S.On(),
            key = "shards", dim = not S.Usable, toggle = S.Toggle,
            tip = EllesmereUI.L("Warlocks: a header icon deletes soul shards over the amount you keep, one per click.") }
    end
    for _, c in ipairs(CLASSES) do
        rows[#rows + 1] = { label = EllesmereUI.Lf("%1$s Restock", ClassName(c)), icon = ClassIcon(c), on = RestockOn(c),
            key = "reagent:" .. c, dim = c ~= MY_CLASS,
            tip = EllesmereUI.Lf("%1$s: buys your reagents up to their Keep amounts when you open a vendor.", ClassName(c)),
            toggle = function()
                local p = BP()
                p.bagRestock = p.bagRestock or {}
                p.bagRestock[c] = not p.bagRestock[c] or nil
                Sync()
            end }
    end
    return rows
end

-- a row's cog: the warn share, or each reagent's keep amount
function Reagents.AddMenu(root, key)
    if key == "reagent:warn" then
        local function Is(v) return WarnPct() == v end
        local function Set(v) BP().bagReagentWarnPct = v ~= 50 and v or nil; Sync() end
        for _, v in ipairs(WARNS) do
            local e = root:CreateRadio(EllesmereUI.Lf("Warn Below %1$s", v .. "%"), Is, Set, v)
            e.tip = EllesmereUI.L("Turns the icon red when a reagent drops below this share of its Keep amount.")
        end
        return
    end
    local c = key:match("^reagent:(%u+)$")
    local list = c and REAGENTS[c]
    if not list then return end
    for _, r in ipairs(list) do
        local rk, default = r[1], r[2]
        local cur = Keep(rk, default)
        local sub = root:CreateButton(Name(rk) .. "  |cff808080" .. (cur > 0 and cur or EllesmereUI.L("Off")) .. "|r")
        local function Is(v) return Keep(rk, default) == v end
        local function Set(v) SetKeep(rk, v ~= default and v or nil); Sync() end
        for _, v in ipairs(rk == "ammo" and AMMO_KEEPS or KEEPS) do
            sub:CreateRadio(v == 0 and EllesmereUI.L("Don't Buy") or EllesmereUI.Lf("Keep %1$s", v), Is, Set, v)
        end
    end
end
