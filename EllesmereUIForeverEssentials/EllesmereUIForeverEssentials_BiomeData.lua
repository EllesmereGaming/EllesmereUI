if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_BiomeData.lua  (WoW Forever only)
--  The areas behind the biome item effects: AreaGroupMember, by the area
--  group each effect requires (wago.tools, 1.60.1.71542). A function, so
--  nothing is built until Show Current Biome is on.
-------------------------------------------------------------------------------
local _, module = ...

function module.BiomeData()
    return {
        { name = EllesmereUI.L("Forest"), group = 9161,
          zones = {
              1, -- Dun Morogh
              8, -- Swamp of Sorrows
              10, -- Duskwood
              11, -- Wetlands
              12, -- Elwynn Forest
              15, -- Dustwallow Marsh
              16, -- Azshara
              28, -- Western Plaguelands
              33, -- Stranglethorn Vale
              38, -- Loch Modan
              40, -- Westfall
              44, -- Redridge Mountains
              45, -- Arathi Highlands
              47, -- The Hinterlands
              85, -- Tirisfal Glades
              130, -- Silverpine Forest
              139, -- Eastern Plaguelands
              141, -- Teldrassil
              148, -- Darkshore
              209, -- Shadowfang Keep
              215, -- Mulgore
              267, -- Hillsbrad Foothills
              331, -- Ashenvale
              357, -- Feralas
              361, -- Felwood
              406, -- Stonetalon Mountains
              490, -- Un'Goro Crater
              493, -- Moonglade
              616, -- Mount Hyjal
              618, -- Winterspring
              1519, -- Stormwind City
              1657, -- Darnassus
              1977, -- Zul'Gurub
              2557, -- Dire Maul
              2597, -- Alterac Valley
              3277, -- Warsong Gulch
              3358, -- Arathi Basin
              16554, -- Blackmaw Hold
              16591, -- Riverglades
              16593, -- Zephras Isle
              16597, -- Hyjal Summit
              16603, -- Warsong Gulch
              16606, -- Darkspear Islands
              16651, -- Shen'dralas
              16667, -- The Shaper's Terrace
              16732, -- Excavation Site: Wetlands
              16756, -- Ruins of Gilneas
              16842, -- Krol'dok Stronghold
              16870, -- Archimonde's Fall
              17065, -- Gilneas
          },
          -- { subzone, its zone }
          subzones = {
              { 35, 33 }, -- Booty Bay
              { 489, 357 }, -- Thalanaar
              { 16638, 16593 }, -- Valanaar
              { 17183, 16871 }, -- Blackmaw Den
              { 17185, 16871 }, -- Fungi Forest
              { 17188, 16871 }, -- Lair of the Seer
          } },
        { name = EllesmereUI.L("Marsh"), group = 9162,
          zones = {
              8, -- Swamp of Sorrows
              11, -- Wetlands
              15, -- Dustwallow Marsh
              148, -- Darkshore
              357, -- Feralas
              490, -- Un'Goro Crater
              718, -- Wailing Caverns
              1477, -- The Temple of Atal'Hakkar
              2100, -- Maraudon
              16550, -- The Drowned City
              16591, -- Riverglades
              16667, -- The Shaper's Terrace
              16732, -- Excavation Site: Wetlands
          },
          -- { subzone, its zone }
          subzones = {
              { 16805, 16597 }, -- The Undergrove
              { 17183, 16871 }, -- Blackmaw Den
              { 17185, 16871 }, -- Fungi Forest
              { 17187, 16871 }, -- Silken Hollow
              { 17188, 16871 }, -- Lair of the Seer
          } },
        { name = EllesmereUI.L("Wasteland"), group = 9163,
          zones = {
              3, -- Badlands
              4, -- Blasted Lands
              14, -- Durotar
              17, -- The Barrens
              28, -- Western Plaguelands
              40, -- Westfall
              41, -- Deadwind Pass
              46, -- Burning Steppes
              51, -- Searing Gorge
              85, -- Tirisfal Glades
              130, -- Silverpine Forest
              139, -- Eastern Plaguelands
              361, -- Felwood
              405, -- Desolace
              440, -- Tanaris
              491, -- Razorfen Kraul
              722, -- Razorfen Downs
              1176, -- Zul'Farrak
              1377, -- Silithus
              1497, -- Undercity
              1637, -- Orgrimmar
              2017, -- Stratholme
              16611, -- Ruins of Lordaeron
              16651, -- Shen'dralas
          },
          -- { subzone, its zone }
          subzones = {
              { 17181, 16871 }, -- Vor'danar Prison
              { 17182, 16871 }, -- Vault of Chains
          } },
        { name = EllesmereUI.L("Desert"), group = 9097,
          zones = {
              3, -- Badlands
              4, -- Blasted Lands
              14, -- Durotar
              17, -- The Barrens
              400, -- Thousand Needles
              405, -- Desolace
              440, -- Tanaris
              1176, -- Zul'Farrak
              1337, -- Uldaman
              1377, -- Silithus
              1637, -- Orgrimmar
              3428, -- Ahn'Qiraj
              3429, -- Ruins of Ahn'Qiraj
              3478, -- Gates of Ahn'Qiraj
              16017, -- Desolace
              16076, -- Temple of Ahn'Qiraj
              16115, -- Blasted Lands
          },
          -- { subzone, its zone }
          subzones = {
          } },
        { name = EllesmereUI.L("Snowy"), group = 9164,
          zones = {
              1, -- Dun Morogh
              36, -- Alterac Mountains
              618, -- Winterspring
              2597, -- Alterac Valley
          },
          -- { subzone, its zone }
          subzones = {
              { 16587, 16597 }, -- Southern Peaks
              { 17179, 16871 }, -- Shimmering Cavern
              { 17184, 16871 }, -- Seat of the Raven
              { 17186, 16871 }, -- Lucent Grotto
          } },
        { name = EllesmereUI.L("Mountain"), group = 9165,
          zones = {
              1, -- Dun Morogh
              3, -- Badlands
              16, -- Azshara
              17, -- The Barrens
              25, -- Blackrock Mountain
              33, -- Stranglethorn Vale
              36, -- Alterac Mountains
              38, -- Loch Modan
              41, -- Deadwind Pass
              44, -- Redridge Mountains
              45, -- Arathi Highlands
              46, -- Burning Steppes
              47, -- The Hinterlands
              51, -- Searing Gorge
              215, -- Mulgore
              267, -- Hillsbrad Foothills
              400, -- Thousand Needles
              406, -- Stonetalon Mountains
              616, -- Mount Hyjal
              618, -- Winterspring
              1638, -- Thunder Bluff
              2597, -- Alterac Valley
              3358, -- Arathi Basin
              16554, -- Blackmaw Hold
              16593, -- Zephras Isle
              16597, -- Hyjal Summit
              16842, -- Krol'dok Stronghold
              16870, -- Archimonde's Fall
          },
          -- { subzone, its zone }
          subzones = {
          } },
        { name = EllesmereUI.L("Haunted"), group = 9202,
          zones = {
              8, -- Swamp of Sorrows
              10, -- Duskwood
              28, -- Western Plaguelands
              41, -- Deadwind Pass
              85, -- Tirisfal Glades
              130, -- Silverpine Forest
              139, -- Eastern Plaguelands
              209, -- Shadowfang Keep
              361, -- Felwood
              722, -- Razorfen Downs
              796, -- Scarlet Monastery
              1176, -- Zul'Farrak
              1477, -- The Temple of Atal'Hakkar
              1497, -- Undercity
              1977, -- Zul'Gurub
              2017, -- Stratholme
              2057, -- Scholomance
              2100, -- Maraudon
              2557, -- Dire Maul
              3456, -- Naxxramas
              16394, -- Naxxramas
              16550, -- The Drowned City
              16611, -- Ruins of Lordaeron
              16651, -- Shen'dralas
              16756, -- Ruins of Gilneas
              16919, -- The Hall of Thanes
              17065, -- Gilneas
              17191, -- Manor Mistmantle
          },
          -- { subzone, its zone }
          subzones = {
              { 16590, 16597 }, -- Verdant Labyrinth
              { 16805, 16597 }, -- The Undergrove
              { 17180, 16871 }, -- The Barrow Deeps
          } },
        { name = EllesmereUI.L("Cavern"), group = 9324,
          zones = {
              717, -- The Stockade
              718, -- Wailing Caverns
              721, -- Gnomeregan
              1337, -- Uldaman
              1497, -- Undercity
              1537, -- Ironforge
              1581, -- The Deadmines
              1583, -- Blackrock Spire
              1584, -- Blackrock Depths
              2100, -- Maraudon
              2159, -- Onyxia's Lair
              2437, -- Ragefire Chasm
              2677, -- Blackwing Lair
              2717, -- Molten Core
              16554, -- Blackmaw Hold
              16620, -- Alcaz Prison
              16871, -- The Barrow Deeps
              16919, -- The Hall of Thanes
          },
          -- { subzone, its zone }
          subzones = {
              { 16805, 16597 }, -- The Undergrove
              { 17179, 16871 }, -- Shimmering Cavern
              { 17180, 16871 }, -- The Barrow Deeps
              { 17181, 16871 }, -- Vor'danar Prison
              { 17182, 16871 }, -- Vault of Chains
              { 17184, 16871 }, -- Seat of the Raven
              { 17186, 16871 }, -- Lucent Grotto
          } },
        { name = EllesmereUI.L("City"), group = 9326,
          zones = {
              25, -- Blackrock Mountain
              209, -- Shadowfang Keep
              491, -- Razorfen Kraul
              717, -- The Stockade
              719, -- Blackfathom Deeps
              721, -- Gnomeregan
              722, -- Razorfen Downs
              796, -- Scarlet Monastery
              1176, -- Zul'Farrak
              1337, -- Uldaman
              1477, -- The Temple of Atal'Hakkar
              1497, -- Undercity
              1519, -- Stormwind City
              1537, -- Ironforge
              1581, -- The Deadmines
              1583, -- Blackrock Spire
              1584, -- Blackrock Depths
              1637, -- Orgrimmar
              1638, -- Thunder Bluff
              1657, -- Darnassus
              1977, -- Zul'Gurub
              2017, -- Stratholme
              2057, -- Scholomance
              2557, -- Dire Maul
              2677, -- Blackwing Lair
              3277, -- Warsong Gulch
              3428, -- Ahn'Qiraj
              3429, -- Ruins of Ahn'Qiraj
              3456, -- Naxxramas
              3478, -- Gates of Ahn'Qiraj
              16076, -- Temple of Ahn'Qiraj
              16394, -- Naxxramas
              16544, -- City of Dalaran
              16550, -- The Drowned City
              16554, -- Blackmaw Hold
              16560, -- City of Dalaran
              16603, -- Warsong Gulch
              16611, -- Ruins of Lordaeron
              16620, -- Alcaz Prison
              16756, -- Ruins of Gilneas
              16842, -- Krol'dok Stronghold
              16919, -- The Hall of Thanes
              17065, -- Gilneas
              17191, -- Manor Mistmantle
          },
          -- { subzone, its zone }
          subzones = {
              { 35, 33 }, -- Booty Bay
              { 976, 440 }, -- Gadgetzan
              { 2255, 618 }, -- Everlook
              { 16558, 16544 }, -- Dalaran
              { 16638, 16593 }, -- Valanaar
              { 17181, 16871 }, -- Vor'danar Prison
              { 17182, 16871 }, -- Vault of Chains
              { 17184, 16871 }, -- Seat of the Raven
          } },
    }
end
