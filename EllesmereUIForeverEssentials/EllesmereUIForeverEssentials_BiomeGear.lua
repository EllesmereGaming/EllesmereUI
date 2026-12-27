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
-- One refill per frame for a burst of events (a gear set swap sends one per slot).
local refill = CreateFrame("Frame")
refill:Hide()
local button, pinned
local listOpen               -- between Open and Close (the panel may still be fading out)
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

-- The list: a panel of ours in the house tooltip look (MakeTooltipLook), its
-- lines pooled by index; a fill re-sets the ones it uses and hides the rest.
local PAD, GAP, SPACE = 10, 2, 6         -- padding, line gap, a section's top space
local MIN_W, MAX_W, PAIR_GAP = 180, 300, 16
local panel
local rows, lines, lineN = {}, {}, 0     -- font string pairs; this fill's lines (kept)

-- One line of this fill: no text = a section's space; wrap = an effect line;
-- right = the right-hand text of a pair.
local function Put(left, r, g, b, size, wrap, right, rr, rg, rb)
    lineN = lineN + 1
    local l = lines[lineN] or {}
    lines[lineN] = l
    l.left, l.r, l.g, l.b, l.size, l.wrap = left, r, g, b, size, wrap
    l.right, l.rr, l.rg, l.rb = right, rr, rg, rb
end

local function Row(i)
    local row = rows[i]
    if not row then
        row = { left = panel:CreateFontString(nil, "OVERLAY"), right = panel:CreateFontString(nil, "OVERLAY") }
        row.left:SetJustifyH("LEFT")
        row.right:SetJustifyH("RIGHT")
        rows[i] = row
    end
    return row
end

-- The widest line that does not wrap sets the width (MIN_W to MAX_W); effect
-- lines wrap to it and a pair's left text is cut short beside its right text.
local function Layout()
    local font = EllesmereUI.GetFontPath("essentials")
    local inner = MIN_W
    for i = 1, lineN do
        local l, row = lines[i], Row(i)
        if l.left then
            EllesmereUI.ApplyModuleFont(row.left, font, l.size, "essentials")
            row.left:SetWordWrap(l.wrap and true or false)
            row.left:SetWidth(0)
            row.left:SetText(l.left)
            row.left:SetTextColor(l.r, l.g, l.b)
            local w = row.left:GetStringWidth()
            if l.right then
                EllesmereUI.ApplyModuleFont(row.right, font, l.size, "essentials")
                row.right:SetText(l.right)
                row.right:SetTextColor(l.rr, l.rg, l.rb)
                w = w + PAIR_GAP + row.right:GetStringWidth()
            end
            if not l.wrap and w > inner then inner = w end
        end
    end
    inner = math.min(math.ceil(inner), MAX_W)
    local y = -PAD
    for i = 1, lineN do
        local l, row = lines[i], rows[i]
        if l.left then
            local w = inner
            if l.right then
                w = inner - PAIR_GAP - row.right:GetStringWidth()
                row.right:ClearAllPoints()
                row.right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
                row.right:Show()
            else
                row.right:Hide()
            end
            row.left:SetWidth(w)
            row.left:ClearAllPoints()
            row.left:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, y)
            row.left:Show()
            y = y - row.left:GetStringHeight() - GAP
        else
            row.left:Hide()
            row.right:Hide()
            y = y - SPACE
        end
    end
    for i = lineN + 1, #rows do
        rows[i].left:Hide()
        rows[i].right:Hide()
    end
    panel:SetSize(inner + PAD * 2, -y - GAP + PAD)
end

local function AddSection(title, color, entries)
    local r = tonumber(color:sub(1, 2), 16) / 255
    local g = tonumber(color:sub(3, 4), 16) / 255
    local b = tonumber(color:sub(5, 6), 16) / 255
    Put(nil)
    Put(title, r, g, b, 12)
    for _, entry in ipairs(entries) do
        -- "equipped" in green; the rest grey
        local sr, sg, sb = 0.6, 0.6, 0.6
        if entry.worn then sr, sg, sb = 0.25, 0.9, 0.35 end
        local state = entry.state ~= "" and entry.state or nil
        Put(entry.name, 1, 1, 1, 11, false, state, sr, sg, sb)
        for _, text in ipairs(entry.lines) do
            Put(text, 0.8, 0.8, 0.8, 11, true)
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
    lineN = 0
    Put(EllesmereUI.L("Biome Gear"), 1, 0.82, 0, 13)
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
        Put(here and EllesmereUI.L("No gear for this biome equipped or in your bags.")
            or EllesmereUI.L("No biome here."), 0.8, 0.8, 0.8, 11, true)
    end
    Layout()
    panel:SetScale(EllesmereUI.TooltipFontScale())
    panel:ClearAllPoints()
    panel:SetPoint("TOPRIGHT", button, "BOTTOMLEFT", 0, 0)
    EllesmereUI.ShowTooltipFrame(panel)
    filling = false
end

local function Open()
    if not panel then
        panel = CreateFrame("Frame", nil, UIParent)
        panel:SetFrameStrata("TOOLTIP")
        panel:SetClampedToScreen(true)
        panel:Hide()
        EllesmereUI.MakeTooltipLook(panel)
        -- The set prefix stays last (Read).
        prefixes = { ITEM_SPELL_TRIGGER_ONEQUIP, ITEM_SPELL_TRIGGER_ONUSE, ITEM_SPELL_TRIGGER_ONPROC,
            (ITEM_SET_BONUS:gsub("%%s.*", "")) }
    end
    listOpen = true
    for _, event in ipairs(LIVE_EVENTS) do eventFrame:RegisterEvent(event) end
    Fill()
end

local function Close()
    pinned = false
    listOpen = false
    eventFrame:UnregisterAllEvents()
    refill:Hide()
    if panel then EllesmereUI.HideTooltipFrame(panel) end
end

refill:SetScript("OnUpdate", function(self)
    self:Hide()
    Fill()
end)

eventFrame:SetScript("OnEvent", function(_, event, id)
    -- Tooltip updates fire for everything: only what was read redraws.
    if event == "TOOLTIP_DATA_UPDATE" and (filling or not seen[id]) then return end
    refill:Show()
end)

-- The Minimap module, while on, places the button (its row or its Addon Buttons
-- group), and so does an addon that took it into a frame of its own: the angle
-- and the drag are ours only otherwise.
local function Managed()
    if button:GetParent() ~= Minimap then return true end
    local fn = _G._EBS_ManagesAddonButton
    return fn and fn(button) or false
end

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
    button.icon = icon  -- read by the Minimap module's button styling
    button:SetScript("OnEnter", function()
        -- No tooltip while Click to Edit Anything is on.
        if EllesmereUI._clickToEditActive then return end
        Open()
    end)
    button:SetScript("OnLeave", function()
        if not pinned then Close() end
    end)
    button:SetScript("OnClick", function()
        if pinned then return Close() end
        pinned = true
        -- Already up from the hover: kept as it is.
        if not listOpen then Open() end
    end)
    button:SetScript("OnDragStart", function(self)
        if Managed() then return end
        Close()
        self:SetScript("OnUpdate", DragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnHide", Close)
end

-- Asks the Minimap module (when loaded) to collect the button or lay its row out again.
local function Relayout()
    local fn = _G._EBS_RelayoutAddonButtons
    if fn then fn() end
end

local function Apply()
    if not F.Enabled() then
        if button then
            Close()
            button:Hide()
            Relayout()
        end
        return
    end
    if not button then Build() end
    if not Managed() then UpdatePosition() end
    button:Show()
    Relayout()
end

EllesmereUI._BiomeGear = { Cfg = F.Cfg, Get = F.Get, Apply = Apply }

F.Start(Apply)
