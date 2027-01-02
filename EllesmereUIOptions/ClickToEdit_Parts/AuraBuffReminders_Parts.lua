if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/AuraBuffReminders_Parts.lua
--  Click to Edit Anything: the elements and parts of AuraBuff Reminders
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  The reminder row's mover (EABR_Reminders) is a 1 x 1 anchor outside Unlock
--  Mode, so every reminder icon is an element of its own: the shown buttons
--  EABR_Icon<n>, the raid buff provider button EABR_ProviderCast and the
--  beacon icons (ns.Beacons) while they stand in the reminder row. A click
--  on an icon opens the switch that turns that reminder on (its dismiss key
--  names it, as the options preview's icons do); the icon itself opens Icon
--  Size. The name under an icon hangs below the button, so each shown name is
--  an element of its own too (the text is its item: Show Name). The bag count
--  and the raid buff coverage share the Item Count settings.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIAuraBuffReminders"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end
local ns = EllesmereUI._ModuleNS[FOLDER]

local rawget, type = rawget, type

local PAGE = "Auras, Buffs & Consumables"
local MAX_ICONS = 40   -- buttons read at most (the pool grows in order)

local function Nav(section, highlight)
    return { module = FOLDER, page = PAGE, section = section, highlight = highlight }
end

local NAME_NAV = Nav("DISPLAY", "Show Name")
local COUNT_NAV = Nav("DISPLAY", "Show Item Count")
local ICON_NAV = Nav("DISPLAY", "Icon Size")
local GROUP_NAV = Nav("SELF BUFFS")

-------------------------------------------------------------------------------
--  The buttons shown now (the pool grows EABR_Icon1, 2, ... in order) and the
--  name texts of those that show one.
-------------------------------------------------------------------------------
local iconFrames, nameFrames = {}, {}
local function AddButton(b, ni, nn)
    if b and b:IsShown() then
        ni = ni + 1
        iconFrames[ni] = b
        local t = rawget(b, "_text")
        if t and t:IsShown() then
            nn = nn + 1
            nameFrames[nn] = t
        end
    end
    return ni, nn
end
local ICON_NAMES = {}
for i = 1, MAX_ICONS do ICON_NAMES[i] = "EABR_Icon" .. i end
local function Collect()
    local ni, nn = 0, 0
    for i = 1, MAX_ICONS do
        local b = rawget(_G, ICON_NAMES[i])
        if not b then break end
        ni, nn = AddButton(b, ni, nn)
    end
    ni, nn = AddButton(rawget(_G, "EABR_ProviderCast"), ni, nn)
    -- Beacons attached to the cursor would cover whatever it points at.
    local B = ns.Beacons
    if B and not B.onCursor then
        for i = 1, #B.ALL do
            ni, nn = AddButton(B.icons[B.ALL[i]], ni, nn)
        end
    end
    for i = #iconFrames, ni + 1, -1 do iconFrames[i] = nil end
    for i = #nameFrames, nn + 1, -1 do nameFrames[i] = nil end
end
local function IconFrames()
    Collect()
    return iconFrames
end
local function NameFrames()
    Collect()
    return nameFrames
end

-- A spell group's own section, named after the group whose reminder the button
-- shows (the module keeps each group's dismiss key).
local function SpellGroupNav(ctx)
    local I = ns._abrInternals
    local keys = I and I.EABR._fvGroupKeys
    if keys then
        local dk = rawget(ctx.frame, "_dismissKey")
        for group, key in pairs(keys) do
            if key == dk then
                return FOLDER, PAGE, EllesmereUI.Lf("SPELL GROUP: %1$s", group.name)
            end
        end
    end
    return GROUP_NAV
end

-------------------------------------------------------------------------------
--  The reminder kinds: a dismiss key (exact, or a prefix ending in "_" or
--  ":") and the switch that turns the reminder on.
-------------------------------------------------------------------------------
local KINDS = {
    -- Raid buffs: the RAID BUFFS grid (its cells are named by the game).
    { key = "raidbuff:motw", label = "Mark of the Wild", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:bshout", label = "Battle Shout", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:fort", label = "Power Word: Fortitude", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:ai", label = "Arcane Intellect", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:bronze", label = "Blessing of the Bronze", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:sky", label = "Skyfury", nav = Nav("RAID BUFFS") },
    { key = "raidbuff:spirit", label = "Divine Spirit", nav = Nav("RAID BUFFS") },
    -- Retail consumables and class reminders
    { key = "consumable:flask", label = "Flask", nav = Nav("CONSUMABLES", "Flask") },
    { key = "consumable:food", label = "Food", nav = Nav("CONSUMABLES", "Food") },
    { key = "consumable:rune", label = "Augment Rune", nav = Nav("CONSUMABLES", "Augment Rune") },
    { prefix = "consumable:weapon_enchant_", label = "Weapon Enhancement", nav = Nav("CONSUMABLES", "Weapon Enhancement") },
    { key = "consumable:healthstone", label = "Healthstone", nav = Nav("CONSUMABLES", "Healthstone") },
    { key = "consumable:inky_black", label = "Inky Black Potion", nav = Nav("CONSUMABLES", "Inky Black Potion") },
    { key = "consumable:pet", label = "Missing Pet", nav = Nav("PETS", "Missing Pet") },
    { key = "consumable:pet_passive", label = "Passive Pet", nav = Nav("PETS", "Passive Pet") },
    { key = "consumable:wrong_pet", label = "Wrong Demon", nav = Nav("WARLOCK", "Wrong Demon") },
    { key = "aura:soulstone", label = "Soulstone", nav = Nav("WARLOCK") },
    { key = "consumable:runeforge", label = "Missing Runeforge", nav = Nav("DEATH KNIGHT", "Missing Runeforge") },
    -- WoW Forever: CONSUMABLES and SELF BUFFS
    { key = "forever:camp", label = "Camp Benefits", nav = Nav("CONSUMABLES", "Camp Benefits") },
    { key = "forever:sleepingbag", label = "Sleeping Bag", nav = Nav("CONSUMABLES", "Sleeping Bag") },
    { key = "forever:censer", label = "Arcane Censer", nav = Nav("CONSUMABLES", "Arcane Censer") },
    -- Its row is named by the game: the section.
    { key = "forever:wellfed", label = "Well Fed", nav = Nav("CONSUMABLES") },
    { set = { ["forever:scrollsAndElixirs"] = true, ["forever:intellect"] = true, ["forever:strength"] = true,
              ["forever:agility"] = true, ["forever:stamina"] = true, ["forever:spirit"] = true,
              ["forever:protection"] = true },
      label = "Scrolls and Elixirs", nav = Nav("CONSUMABLES", "Scrolls and Elixirs") },
    { set = { ["forever:elixirs"] = true, ["forever:spellPower"] = true, ["forever:manaRegen"] = true,
              ["forever:healthRegen"] = true, ["forever:healingDone"] = true, ["forever:attackPower"] = true,
              ["forever:shadowPower"] = true, ["forever:firePower"] = true, ["forever:frostPower"] = true,
              ["forever:naturePower"] = true, ["forever:holyPower"] = true, ["forever:criticalStrike"] = true },
      label = "Elixirs", nav = Nav("CONSUMABLES", "Elixirs") },
    { prefix = "forever:item:", label = "Custom Consumables", nav = Nav("CONSUMABLES", "Add Custom Consumable") },
    { set = { ["forever:weapon_mh_temp"] = true, ["forever:weapon_oh_temp"] = true },
      label = "Weapon Stones and Oils", nav = Nav("CONSUMABLES", "Weapon Stones and Oils") },
    { set = { ["forever:weapon_mh_imbue"] = true, ["forever:weapon_oh_imbue"] = true },
      label = "Weapon Imbues", nav = function()
          local _, cls = UnitClass("player")
          if EllesmereUI.IsSecret(cls) then cls = nil end
          return FOLDER, PAGE, "SELF BUFFS", cls == "ROGUE" and "Poisons" or "Weapon Imbues"
      end },
    { key = "forever:magearmor", label = "Mage Armors", nav = Nav("SELF BUFFS", "Mage Armors") },
    { prefix = "forever:class_", label = "Class Buffs", nav = Nav("SELF BUFFS", "Class Buffs") },
    { key = "forever:huntertracking", label = "Target Tracking", nav = Nav("SELF BUFFS", "Class Buffs") },
    { key = "forever:huntersmark", label = "Hunter's Mark", nav = Nav("SELF BUFFS", "Class Buffs") },
    { key = "forever:gather", label = "Gathering Tracking", nav = Nav("SELF BUFFS", "Gathering Tracking") },
    -- Its row is named by the game: the section.
    { key = "forever:treasure", label = "Find Treasure", nav = Nav("SELF BUFFS") },
    { key = "forever:stance", label = "Stance", nav = Nav("SELF BUFFS", "Stance") },
    -- Custom spells: "forever:<spell ID>".
    { pattern = "^forever:%d+$", label = "Custom Spells", nav = Nav("SELF BUFFS", "Add Custom Spell") },
    -- Class reminders: each section is a checkbox grid (its cells are named by the game).
    { set = { ["consumable:rogue_lethal"] = true, ["consumable:rogue_nonlethal"] = true },
      label = "Poisons", nav = Nav("ROGUE POISONS") },
    { prefix = "consumable:rite_", label = "Paladin Rites", nav = Nav("PALADIN RITES") },
    { set = { ["consumable:flametongue"] = true, ["consumable:windfury"] = true, ["consumable:earthliving"] = true,
              ["consumable:tidecaller"] = true, ["consumable:tstrike"] = true },
      label = "Weapon Imbues", nav = Nav("SHAMAN IMBUES & SHIELDS") },
    { set = { ["consumable:es_orbit"] = true, ["consumable:es_ally"] = true, ["consumable:ls_ws_orbit"] = true,
              ["consumable:shield_basic"] = true },
      label = "Shield", nav = Nav("SHAMAN IMBUES & SHIELDS") },
    -- Every aura but Soulstone, whose own kind above matches first.
    { prefix = "aura:", label = "Auras", nav = Nav("AURAS") },
    -- WoW Forever
    { key = "raidbuff:shadowprot", label = "Shadow Protection", nav = Nav("RAID BUFFS") },
    { key = "forever:flask", label = "Flask", nav = Nav("CONSUMABLES", "Flask") },
    -- Its row is named by the game: the section.
    { key = "forever:demonicsacrifice", label = "Demonic Sacrifice", nav = Nav("SELF BUFFS") },
    -- Spell groups: "forever:g<n>", a number of this session.
    { pattern = "^forever:g%d+$", label = "Spell Group", nav = SpellGroupNav },
}

local function Matches(kind, dk)
    if kind.key then return dk == kind.key end
    if kind.set then return kind.set[dk] == true end
    if kind.pattern then return dk:match(kind.pattern) ~= nil end
    local p = kind.prefix
    return dk:sub(1, #p) == p
end
-- The kind of a button's reminder, by its dismiss key (first match).
local function KindOf(b)
    local dk = rawget(b, "_dismissKey")
    if type(dk) ~= "string" then return nil end
    for i = 1, #KINDS do
        if Matches(KINDS[i], dk) then return KINDS[i] end
    end
    return nil
end

local function IsRaidBuff(b)
    local dk = rawget(b, "_dismissKey")
    return type(dk) == "string" and dk:sub(1, 9) == "raidbuff:"
end

local parts = {}
for i = 1, #KINDS do
    local kind = KINDS[i]
    parts[#parts + 1] = {
        id = "abr.kind" .. i, label = kind.label, element = "abr.icon",
        find = function(frame)
            if KindOf(frame) ~= kind then return nil end
            return rawget(frame, "_icon")
        end,
        nav = kind.nav,
    }
end
-- The corner badge: a consumable's bag count, or a raid buff's group coverage.
parts[#parts + 1] = { id = "abr.count", label = "Item Count", element = "abr.icon",
    find = function(frame)
        if IsRaidBuff(frame) then return nil end
        return rawget(frame, "_bagCount")
    end,
    nav = COUNT_NAV }
parts[#parts + 1] = { id = "abr.coverage", label = "Buff Coverage", element = "abr.icon",
    find = function(frame)
        if not IsRaidBuff(frame) then return nil end
        return rawget(frame, "_bagCount")
    end,
    nav = COUNT_NAV }
-- The name: its own element (the text below the button).
parts[#parts + 1] = { id = "abr.name", label = "Name", element = "abr.name",
    find = function(frame) return frame end,
    nav = NAME_NAV }

CTE.Register(FOLDER, {
    links = {
        { key = "EABR_Reminders", holder = true, nav = ICON_NAV },   -- a 1 x 1 anchor: never an item
    },
    elements = {
        { id = "abr.icon", label = "AuraBuff Reminders", frames = IconFrames, nav = ICON_NAV },
        -- The text is the item: the element is a holder.
        { id = "abr.name", label = "AuraBuff Reminders", frames = NameFrames, holder = true,
          nav = NAME_NAV },
    },
    parts = parts,
})
