if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Shards.lua
--  WoW Forever warlocks: Delete Extra Soul Shards (off by default). One extra per
--  click on the header icon (or bags open): the game allows one delete per press.
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local EUI = EllesmereUI
-- tooltip and menu greys and the warning red (the standard escapes; the soft grey made once)
local SOFT, DIM, BAD = EUI.HexColor(0.7, 0.7, 0.7), EUI.COLOR_CODES.DIM, EUI.COLOR_CODES.BAD
if not EUI.IS_FOREVER then return end

local SHARD = 6265
local SOUL_FAMILY = 4
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

local Shards = {}
ns.Shards = Shards

-- settable on any class (the panel dims it), acts on warlocks only
Shards.Usable = select(2, UnitClass("player")) == "WARLOCK"
function Shards.On() return BP().bagShardTrim == true end
local function Active() return Shards.Usable and Shards.On() end
-- nil: as many as the soul bags hold
function Shards.Keep() return tonumber(BP().bagShardKeep) end

local function IsSoulBag(bag)
    if bag == 0 then return false end
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    return family and bit.band(family, SOUL_FAMILY) ~= 0 or false
end

-- the shards carried, the limit, and their slots: outside soul bags first, so
-- those go before the ones a soul bag holds
local found, soul, pool = {}, {}, {}  -- pool: the entries, reused every scan
local function Scan()
    wipe(found)
    wipe(soul)
    local count, room, used = 0, 0, 0
    for bag = 0, 5 do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        local isSoul = n > 0 and IsSoulBag(bag)
        if isSoul then room = room + n end
        for slot = n, 1, -1 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == SHARD then
                used = used + 1
                local s = pool[used]
                if not s then s = {}; pool[used] = s end
                s.bag, s.slot, s.n = bag, slot, info.stackCount or 1
                count = count + s.n
                if isSoul then soul[#soul + 1] = s else found[#found + 1] = s end
            end
        end
    end
    for _, s in ipairs(soul) do found[#found + 1] = s end
    -- no soul bag to fill: keep them all rather than delete every shard
    local keep = Shards.Keep() or (room > 0 and room or nil)
    return count, keep
end

function Shards.Count()
    local count, keep = Scan()
    return count, keep
end

-- one shard per click or key press (the bags opening or the icon): the game
-- blocks a second DeleteCursorItem in the same press. never a protected item
-- (Protected Items, by item ID), nor while a spell waits for an item target
function Shards.Trim()
    if not Active() or InCombatLockdown() or GetCursorInfo() or SpellIsTargeting() then return end
    if ns.IsItemProtected(SHARD) then return end
    local count, keep = Scan()
    if not keep then return end
    local extra = count - keep
    for _, s in ipairs(found) do
        -- a stack bigger than what is left over stays whole
        if s.n <= extra then
            C_Container.PickupContainerItem(s.bag, s.slot)
            local kind, id = GetCursorInfo()
            if kind == "item" and id == SHARD then DeleteCursorItem() end
            -- refused: put it back
            if GetCursorInfo() then ClearCursor() end
            return
        end
    end
end

-------------------------------------------------------------------------------
--  header icon: the count, red while over the limit; a click deletes extras
-------------------------------------------------------------------------------
local btn
local events = CreateFrame("Frame")
local function Paint()
    if not (btn and btn:IsVisible()) then return end
    local count, keep = Scan()
    btn.count:SetText(count)
    if keep and count > keep then
        btn.count:SetTextColor(1, 0.25, 0.25)
    else
        btn.count:SetTextColor(1, 1, 1)
    end
end

local function Tip(self)
    local count, keep = Scan()
    local text = EllesmereUI.L("Soul Shards") .. "\n" .. SOFT .. EllesmereUI.L("Carried") .. ": " .. count
        .. "\n" .. EllesmereUI.L("Keep") .. ": " .. (keep or EllesmereUI.L("All")) .. "|r"
    if keep and count > keep then
        text = text .. "\n" .. BAD .. EllesmereUI.Lf("Click to delete one. %1$s extra.", count - keep) .. "|r"
    end
    self._tip = true
    EUI.ShowWidgetTooltip(self, text)
end

events:SetScript("OnEvent", function()
    Paint()
    if btn and btn._tip then Tip(btn) end
end)
-- bag updates only while the icon is on screen
local function Listen()
    if btn and btn:IsVisible() then events:RegisterEvent("BAG_UPDATE_DELAYED") else events:UnregisterAllEvents() end
end

local function Build()
    local b = CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(24, 24)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("CENTER")
    b.icon:SetTexture(C_Item.GetItemIconByID(SHARD) or 134075)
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
    EUI.SetScaledFont(b.count, EUI.GetFontPath("bags"), 10, EUI.GetFontOutlineFlag("bags"))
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
    b:SetScript("OnClick", function(self)
        Shards.Trim()
        if self._tip then Tip(self) end
    end)
    b:SetScript("OnShow", function() Listen(); Paint() end)
    b:SetScript("OnHide", Listen)
    btn = b
end

-- the bags toggled open (EUI_Bags_Start.lua). only the player's own key or
-- click may delete: a window opening the bags gets here too, through Blizzard's
-- OpenAllBags or OpenBackpack, and the game blocks a delete there
function Shards.OnToggleOpen()
    if not (Active() and BP().bagShardOnOpen == true) then return end
    local stack = debugstack(2)
    if stack:find("OpenAllBags", 1, true) or stack:find("OpenBackpack", 1, true) then return end
    Shards.Trim()
end

-- the header's icon, left of prev (SyncHeaderIcons); nil while off
function ns.SyncShardIcon(prev)
    local on = Active()
    if on and not btn then Build() end
    if not btn then return nil end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    btn:SetShown(on)
    Listen()
    if on then Paint() end
    return on and btn or nil
end

local function Sync()
    if EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() end
end

function Shards.Toggle()
    local p = BP()
    p.bagShardTrim = not p.bagShardTrim or nil
    Sync()
end

-- the panel row's cog (EllesmereUIBags_Visibility.lua)
local KEEPS = { 5, 10, 15, 20, 25, 30 }
function Shards.AddMenu(root)
    local function Is(v) return Shards.Keep() == v end
    local function Set(v)
        BP().bagShardKeep = v
        Paint()
    end
    local fill = root:CreateRadio(EllesmereUI.L("Fill Soul Bags"), function() return Shards.Keep() == nil end,
        function() Set(nil) end)
    fill.tip = EllesmereUI.L("Keeps as many shards as your soul bags hold.")
    for _, v in ipairs(KEEPS) do
        root:CreateRadio(EllesmereUI.Lf("Keep %1$s", v), Is, Set, v)
    end
    root:CreateDivider()
    local open = root:CreateCheckbox(EllesmereUI.L("Delete When Bags Open"), function() return BP().bagShardOnOpen == true end,
        function() local p = BP(); p.bagShardOnOpen = not p.bagShardOnOpen or nil end)
    open.tip = EllesmereUI.L("Opening your bags with a key or click deletes one extra shard. Off: only the shard icon deletes them.")
end
