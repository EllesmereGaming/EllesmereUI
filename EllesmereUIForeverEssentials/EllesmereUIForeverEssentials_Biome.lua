if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_Biome.lua  (WoW Forever only)
--  Show Current Biome: one line under the minimap naming the biomes you are
--  in, hidden where there are none. An area has the biomes of its zone and of
--  its subzone, matched by the client's own area names
--  (EllesmereUIForeverEssentials_BiomeData.lua). Updates on zone changes only.
-------------------------------------------------------------------------------
local _, module = ...

-- Settings live in EllesmereUIDB.biomeLine; unset keys read these.
--   colored           each name in its biome's color
--   size              text size
--   offsetX, offsetY  from the minimap's bottom center
local F = module.Feature("biomeLine", {
    enabled = false,
    colored = true,
    size = 11,
    offsetX = 0,
    offsetY = -16,
})

local CreateFrame = EllesmereUI._Pool.CreateFrame

-- Each biome's text color, by its area group: light tones that stay apart.
local COLORS = {
    [9161] = "7ee04f", -- Forest and Grassland: leaf green
    [9162] = "2fd9b0", -- Marsh and Swamp: teal
    [9163] = "ff8a3d", -- Wasteland: burnt orange
    [9097] = "ffd93d", -- Desert: sun yellow
    [9164] = "8fdcff", -- Snowy: ice blue
    [9165] = "d9d4c7", -- Mountainous: pale stone
    [9202] = "bd8cff", -- Haunted: violet
    [9324] = "d2a679", -- Cavernous or Underground: clay brown
    [9326] = "ff7f9f", -- Stronghold or City: rose
}

local ZONE_EVENTS = {
    "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "ZONE_CHANGED_NEW_AREA",
}

-- Inert until the feature turns on.
local eventFrame = CreateFrame("Frame")
local line, text
local biomes                 -- module.BiomeData()
local byZone, bySubzone      -- area name (zone, subzone) to { [biome index] = true }
local found, parts = {}, {}  -- reused by Update

local function Add(map, key, index)
    local set = map[key]
    if not set then
        set = {}
        map[key] = set
    end
    set[index] = true
end

local function BuildLookup()
    if biomes then return end
    biomes, byZone, bySubzone = module.BiomeData(), {}, {}
    for i, biome in ipairs(biomes) do
        for _, areaID in ipairs(biome.zones) do
            local name = C_Map.GetAreaInfo(areaID)
            if name then Add(byZone, name, i) end
        end
        for _, pair in ipairs(biome.subzones) do
            local name, zone = C_Map.GetAreaInfo(pair[1]), C_Map.GetAreaInfo(pair[2])
            if name and zone then Add(bySubzone, zone .. "\n" .. name, i) end
        end
    end
end

-- { [biome index] = true } for where you are; reused, read it at once.
local function Current()
    BuildLookup()
    local zone = GetRealZoneText() or ""
    local inZone = byZone[zone]
    local inSubzone = bySubzone[zone .. "\n" .. (GetSubZoneText() or "")]
    wipe(found)
    if inZone then
        for i in pairs(inZone) do found[i] = true end
    end
    if inSubzone then
        for i in pairs(inSubzone) do found[i] = true end
    end
    return found
end

local function Update()
    Current()
    wipe(parts)
    local colored = F.Get("colored")
    for i = 1, #biomes do
        if found[i] then
            local name = biomes[i].name
            parts[#parts + 1] = colored and "|cff" .. COLORS[biomes[i].group] .. name .. "|r" or name
        end
    end
    text:SetText(table.concat(parts, " / "))
    line:SetShown(#parts > 0)
end

local function Style()
    EllesmereUI.ApplyModuleFont(text, EllesmereUI.GetFontPath("essentials"), F.Get("size"), "essentials", "OUTLINE")
    line:SetSize(1, F.Get("size"))
    line:ClearAllPoints()
    line:SetPoint("TOP", Minimap, "BOTTOM", F.Get("offsetX"), F.Get("offsetY"))
end

local function Apply()
    if not F.Enabled() then
        eventFrame:UnregisterAllEvents()
        if line then line:Hide() end
        return
    end
    if not line then
        line = CreateFrame("Frame", nil, Minimap)
        text = line:CreateFontString(nil, "OVERLAY")
        text:SetPoint("TOP", line, "TOP")
    end
    for _, event in ipairs(ZONE_EVENTS) do eventFrame:RegisterEvent(event) end
    Style()
    Update()
end

eventFrame:SetScript("OnEvent", Update)

-- For the gear button (EllesmereUIForeverEssentials_BiomeGear.lua).
function module.CurrentBiomes()
    local current = Current()
    return current, biomes, COLORS
end

EllesmereUI._Biome = {
    Cfg = F.Cfg,
    Get = F.Get,
    Apply = Apply,
    Update = function() if line and F.Enabled() then Update() end end,
}

F.Start(Apply)
