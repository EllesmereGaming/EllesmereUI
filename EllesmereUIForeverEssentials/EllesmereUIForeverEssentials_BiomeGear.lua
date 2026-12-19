if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_BiomeGear.lua  (WoW Forever only)
--  Biome Gear Button: a minimap button listing, for each biome you are in, the
--  gear you have (equipped or in your bags) whose tooltip names it, and that
--  line. No item list: the effect lines are read and matched on the biome's
--  wording (English below, other client languages in their GameNames files).
--  Hover shows the list, a click keeps it open. Events run only while it is up.
-------------------------------------------------------------------------------
local _, module = ...

-- Settings live in EllesmereUIDB.biomeButton; unset keys read these.
--   angle   where on the minimap's edge, in degrees
local F = module.Feature("biomeButton", {
    enabled = false,
    angle = 200,
})

local CreateFrame = EllesmereUI._Pool.CreateFrame

local LIVE_EVENTS = {
    "BAG_UPDATE_DELAYED",
    "PLAYER_EQUIPMENT_CHANGED",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "ZONE_CHANGED_NEW_AREA",
    "TOOLTIP_DATA_UPDATE",
}

-- What an effect line says for each biome, by area group: { key, English }.
local WORDS = {
    [9161] = { "BiomeText:Forest", "forest|grassland" },
    [9162] = { "BiomeText:Marsh", "marsh|swamp" },
    [9163] = { "BiomeText:Wasteland", "wasteland" },
    [9097] = { "BiomeText:Desert", "desert" },
    [9164] = { "BiomeText:Snowy", "snowy" },
    [9165] = { "BiomeText:Mountain", "mountainous" },
    [9202] = { "BiomeText:Haunted", "haunted" },
    [9324] = { "BiomeText:Cavern", "cavern|underground" },
    [9326] = { "BiomeText:City", "stronghold" },
}

-- Inert until the list is up.
local eventFrame = CreateFrame("Frame")
local button, tip, pinned
local prefixes               -- how an effect line starts (Equip:, Use:, ...)
local seen = {}              -- tooltip data ids read by the last Fill
local filling                -- an update may arrive inside Fill

local function IsEffect(text)
    for _, prefix in ipairs(prefixes) do
        if text:sub(1, #prefix) == prefix then return true end
    end
    return false
end

local function Names(lower, group)
    local key, words = WORDS[group][1], WORDS[group][2]
    local own = EllesmereUI.GameName(key)
    if own ~= key then words = own end
    for word in words:gmatch("[^|]+") do
        if lower:find(word, 1, true) then return true end
    end
    return false
end

-- Adds one item's effect lines that name a biome you are in to byGroup.
-- A set bonus shows on every piece: listed once, under its own heading.
local function Read(data, worn, groups, byGroup, sets)
    if not (data and data.lines and data.lines[1]) then return end
    if data.dataInstanceID then seen[data.dataInstanceID] = true end
    local state = worn and EllesmereUI.L("equipped") or EllesmereUI.L("in bags")
    local name, entries = data.lines[1].leftText, {}
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if text and IsEffect(text) then
            local lower = text:lower()
            local isSet = text:sub(1, #prefixes[#prefixes]) == prefixes[#prefixes]
            for _, group in ipairs(groups) do
                if Names(lower, group) then
                    byGroup[group] = byGroup[group] or {}
                    if isSet then
                        if not sets[group .. text] then
                            sets[group .. text] = true
                            table.insert(byGroup[group], { name = EllesmereUI.L("Set Bonus"), state = "", lines = { text } })
                        end
                    elseif entries[group] then
                        table.insert(entries[group].lines, text)
                    else
                        entries[group] = { name = name, state = state, worn = worn, lines = { text } }
                        table.insert(byGroup[group], entries[group])
                    end
                end
            end
        end
    end
end

local function Gather(groups)
    local byGroup, sets = {}, {}
    wipe(seen)
    for slot = 1, 19 do
        Read(C_TooltipInfo.GetInventoryItem("player", slot), true, groups, byGroup, sets)
    end
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local itemID = C_Container.GetContainerItemID(bag, slot)
            if itemID and C_Item.IsEquippableItem(itemID) then
                Read(C_TooltipInfo.GetBagItem(bag, slot), false, groups, byGroup, sets)
            end
        end
    end
    return byGroup
end

local function AddSection(title, color, entries)
    local r = tonumber(color:sub(1, 2), 16) / 255
    local g = tonumber(color:sub(3, 4), 16) / 255
    local b = tonumber(color:sub(5, 6), 16) / 255
    tip:AddLine(" ")
    tip:AddLine(title, r, g, b)
    for _, entry in ipairs(entries) do
        -- "equipped" in green; the rest grey
        local r, g, b = 0.6, 0.6, 0.6
        if entry.worn then r, g, b = 0.25, 0.9, 0.35 end
        tip:AddDoubleLine(entry.name, entry.state, 1, 1, 1, r, g, b)
        for _, text in ipairs(entry.lines) do
            tip:AddLine(text, 0.8, 0.8, 0.8, true)
        end
    end
end

local function Fill()
    filling = true
    local current, biomes, colors = module.CurrentBiomes()
    local groups = {}
    for i, biome in ipairs(biomes) do
        if current[i] then groups[#groups + 1] = biome.group end
    end
    local byGroup = Gather(groups)
    tip:SetOwner(button, "ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPRIGHT", button, "BOTTOMLEFT", 0, 0)
    tip:AddLine(EllesmereUI.L("Biome Gear"), 1, 0.82, 0)
    local here, any = false, false
    for i, biome in ipairs(biomes) do
        if current[i] then
            here = true
            local entries = byGroup[biome.group]
            if entries then
                any = true
                AddSection(biome.name, colors[biome.group], entries)
            end
        end
    end
    if not any then
        tip:AddLine(here and EllesmereUI.L("No gear for this biome equipped or in your bags.")
            or EllesmereUI.L("No biome here."), 0.8, 0.8, 0.8, true)
    end
    tip:Show()
    filling = false
end

local function Open()
    if not tip then
        tip = CreateFrame("GameTooltip", "EllesmereUIBiomeGearTooltip", UIParent, "GameTooltipTemplate")
        tip:SetClampedToScreen(true)
        -- The set prefix stays last (Read).
        prefixes = { ITEM_SPELL_TRIGGER_ONEQUIP, ITEM_SPELL_TRIGGER_ONUSE, ITEM_SPELL_TRIGGER_ONPROC,
            (ITEM_SET_BONUS:gsub("%%s.*", "")) }
    end
    for _, event in ipairs(LIVE_EVENTS) do eventFrame:RegisterEvent(event) end
    Fill()
end

local function Close()
    pinned = false
    eventFrame:UnregisterAllEvents()
    if tip then tip:Hide() end
end

eventFrame:SetScript("OnEvent", function(_, event, id)
    -- Tooltip updates fire for everything: only what was read redraws.
    if event == "TOOLTIP_DATA_UPDATE" and (filling or not seen[id]) then return end
    Fill()
end)

local function UpdatePosition()
    local angle = math.rad(F.Get("angle"))
    local radius = math.max(Minimap:GetWidth(), Minimap:GetHeight()) / 2 + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function DragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    F.Cfg().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    UpdatePosition()
end

-- Named, so the minimap module groups it with the other minimap buttons.
local function Build()
    button = CreateFrame("Button", "EllesmereUIBiomeGearButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(25, 25)
    bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\Achievement_Zone_UnGoroCrater_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetSize(53, 53)
    ring:SetPoint("TOPLEFT")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    button:SetScript("OnEnter", Open)
    button:SetScript("OnLeave", function()
        if not pinned then Close() end
    end)
    button:SetScript("OnClick", function()
        if pinned then return Close() end
        pinned = true
        Open()
    end)
    button:SetScript("OnDragStart", function(self)
        Close()
        self:SetScript("OnUpdate", DragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnHide", Close)
end

local function Apply()
    if not F.Enabled() then
        if button then
            Close()
            button:Hide()
        end
        return
    end
    if not button then Build() end
    UpdatePosition()
    button:Show()
end

EllesmereUI._BiomeGear = { Cfg = F.Cfg, Get = F.Get, Apply = Apply }

F.Start(Apply)
