if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Reagents.lua
--  WoW Forever: the Low Reagent Warning header icon (off by default), your
--  class's reagents against their Keep amounts. Also lists the panel's Reagents rows.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local EUI = EllesmereUI
if not EUI.IS_FOREVER then return end

local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end
local MY_CLASS = select(2, UnitClass("player"))
local AMMO_SLOT = INVSLOT_AMMO or 0

-- { itemID or "ammo", default keep }; 0 = not watched until set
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

local function WarnOn() return BP().bagReagentWarn == true end
local function WarnPct() return tonumber(BP().bagReagentWarnPct) or 50 end

local function Name(key)
    if key == "ammo" then return EllesmereUI.L("Ammo") end
    local name = C_Item.GetItemNameByID(key)
    if not name then C_Item.RequestLoadItemDataByID(key) end
    return name or ("item:" .. key)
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
--  low reagent warning: a header icon with the lowest reagent
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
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
    if not (btn and btn:IsVisible()) then return end
    local key, low = Lowest()
    if not key then return end
    btn.icon:SetTexture(Icon(key))
    btn.count:SetText(Count(key))
    if low then btn.count:SetTextColor(1, 0.25, 0.25) else btn.count:SetTextColor(1, 1, 1) end
end

local function Tip(self)
    local text = EllesmereUI.L("Reagents")
    for _, r in ipairs(REAGENTS[MY_CLASS] or {}) do
        local keep = Keep(r[1], r[2])
        if keep > 0 and ItemOf(r[1]) then
            local n = Count(r[1])
            local low = n * 100 / keep < WarnPct()
            text = text .. "\n" .. (low and "|cffff4040" or "|cffb3b3b3") .. Name(r[1]) .. ": " .. n .. " / " .. keep .. "|r"
        end
    end
    self._tip = true
    EUI.ShowWidgetTooltip(self, text)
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
        self._tip = nil
        EUI.HideWidgetTooltip()
    end)
    b:SetScript("OnShow", function() Reagents.SyncEvents(); PaintIcon() end)
    b:SetScript("OnHide", function() Reagents.SyncEvents() end)
    btn = b
end

events:SetScript("OnEvent", function()
    PaintIcon()
    if btn and btn._tip then Tip(btn) end
end)

local function IconShown() return WarnOn() and (Lowest()) ~= nil end

-- bag updates only while the icon is on screen
function Reagents.SyncEvents()
    if btn and btn:IsVisible() then events:RegisterEvent("BAG_UPDATE_DELAYED") else events:UnregisterAllEvents() end
end

-- the header's icon, left of prev (SyncHeaderIcons, at login and on every
-- change); nil while off or with nothing to watch
function ns.SyncReagentIcon(prev)
    local on = IconShown()
    if on and not btn then Build() end
    if btn then btn:SetShown(on) end
    Reagents.SyncEvents()
    if not btn then return nil end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    if on then PaintIcon() end
    return on and btn or nil
end

local function Sync()
    if EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() else Reagents.SyncEvents() end
end

-------------------------------------------------------------------------------
--  the panel's Reagents rows (EllesmereUIBags_Visibility.lua)
-------------------------------------------------------------------------------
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
    return rows
end

-- the warning's cog: the warn share, then your class's keep amounts
function Reagents.AddMenu(root)
    local function IsPct(v) return WarnPct() == v end
    local function SetPct(v) BP().bagReagentWarnPct = v ~= 50 and v or nil; Sync() end
    for _, v in ipairs(WARNS) do
        local e = root:CreateRadio(EllesmereUI.Lf("Warn Below %1$s", v .. "%"), IsPct, SetPct, v)
        e.tip = EllesmereUI.L("Turns the icon red when a reagent drops below this share of its Keep amount.")
    end
    local list = REAGENTS[MY_CLASS]
    if not list then return end
    root:CreateDivider()
    for _, r in ipairs(list) do
        local rk, default = r[1], r[2]
        local cur = Keep(rk, default)
        local sub = root:CreateButton(Name(rk) .. "  |cff808080" .. (cur > 0 and cur or EllesmereUI.L("Off")) .. "|r")
        local function Is(v) return Keep(rk, default) == v end
        local function Set(v) SetKeep(rk, v ~= default and v or nil); Sync() end
        for _, v in ipairs(rk == "ammo" and AMMO_KEEPS or KEEPS) do
            sub:CreateRadio(v == 0 and EllesmereUI.L("Don't Watch") or EllesmereUI.Lf("Keep %1$s", v), Is, Set, v)
        end
    end
end
