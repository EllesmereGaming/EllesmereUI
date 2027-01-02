if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Defaults.lua
--
--  Glow types, the profile defaults, the middle-click dismiss table and
--  the appear sounds.
--  Reads the earlier AuraBuff Reminders files through ns._abrInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._abrInternals
-- EllesmereUIAuraBuffReminders.lua or an earlier AuraBuff Reminders file
-- failed to load.
if not I or I.broken then return end
I.broken = true

local EABR = I.EABR

local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end

-------------------------------------------------------------------------------
--  Glow Types (shared with options)
-------------------------------------------------------------------------------
-- Saved glowType numbering (Action Button Glow first) as a view over the
-- shared style table; no Shape Glow (reminder icons have no shape mask).
local GLOW_VIEW = EllesmereUI.Glows.MakeView({ 2, 1, 3, 5, 6, 7 })

local StopAllGlows = EllesmereUI.Glows.StopAllGlows


-------------------------------------------------------------------------------
--  Defaults
-------------------------------------------------------------------------------
-- Reminder icons use the same border vocabulary and tuning as Player Aura
-- Bars, but keep their own registry key so the result does not depend on the
-- Unit Frames module being enabled.
do
    local function AllBorderSizes(ox, oy, sx, sy)
        local t = {}
        for size = 0, 4 do
            t[size] = { offsetX = ox, offsetY = oy, shiftX = sx, shiftY = sy }
        end
        return t
    end
    EllesmereUI.RegisterBorderDefaults("aurabuffreminders", {
        glow = { defaultSize = 1, sizes = AllBorderSizes(0, 0, 0, 0) },
        blizz = {
            defaultSize = 4,
            sizes = {
                [0] = { offsetX = 0, offsetY = 0, shiftX = 0, shiftY = 0 },
                [1] = { offsetX = 2, offsetY = 1, shiftX = 0, shiftY = 0 },
                [2] = { offsetX = 3, offsetY = 1, shiftX = 1, shiftY = 0 },
                [3] = { offsetX = 4, offsetY = 2, shiftX = 2, shiftY = 0 },
                [4] = { offsetX = 5, offsetY = 3, shiftX = 2, shiftY = 0 },
            },
        },
        dialog = {
            defaultSize = 2,
            sizes = {
                [0] = { offsetX = 0, offsetY = 0, shiftX = 0, shiftY = 0 },
                [1] = { offsetX = 2, offsetY = 2, shiftX = 0, shiftY = 0 },
                [2] = { offsetX = 2, offsetY = 2, shiftX = 0, shiftY = 0 },
                [3] = { offsetX = 4, offsetY = 4, shiftX = 0, shiftY = 0 },
                [4] = { offsetX = 8, offsetY = 8, shiftX = 0, shiftY = 0 },
            },
        },
        ["sm:Blizzard Achievement Wood"] = {
            defaultSize = 1,
            sizes = AllBorderSizes(1, 1, 0, 0),
        },
    })
end

local defaults = {
    profile = {
        display = {
            iconShape = "none",
            remindersEnabled = true,
            glowType = 0,
            scale = 1.0,
            xOffset = 0,
            yOffset = 200,
            showText = true,
            showTooltips = true,
            textColor = {r=1, g=1, b=1},
            textSize = 12,
            textXOffset = 0,
            textYOffset = -5,
            textAnchor = "BOTTOM",
            showCount = true,
            countSize = 16,
            countXOffset = 0,
            countYOffset = 0,
            iconSpacing = 14,
            growDirection = "CENTER",
            opacity = 1.0,
            frameStrata = "MEDIUM",
            cursorAttach = false,
            -- Attach Important Buffs to Cursor's cog: on the cursor only in combat.
            cursorAttachCombatOnly = false,
            -- Preserve the historical reminder look exactly: black, solid,
            -- pixel-perfect 1 px. Extra texture controls remain nil until the
            -- user customizes them.
            borderTexture = "solid",
            borderSize = 1,
            borderR = 0,
            borderG = 0,
            borderB = 0,
            borderA = 1,
            borderBehind = false,
            -- Global timing pair (minutes). showUnderMPlus is the pre-key
            -- (Mythic 0 / keystone lobby) threshold; active keys and combat
            -- ignore thresholds entirely (only fully-missing reminds there).
            showUnder = 5,
            showUnderMPlus = 40,
        },
        raidBuffs = {
            enabled = {
                motw=true, bshout=true, fort=true, ai=true, bronze=true, sky=true, hmark=true,
                -- WoW Forever's Divine Spirit (no key on retail).
                spirit = EABR.FOREVER or nil,
                -- Forever's Shadow Protection (shadowprot) is opt-in: absent = off.
            },
            -- Per-section "Where to Show". Stores only unchecked buckets
            -- (value false); an absent bucket = shown. Open world defaults
            -- off for raid buffs. Buckets: open_world, raid_mythic,
            -- raid_heroic, raid_normal_lfr, dungeon_mythic,
            -- dungeon_nonmythic, timewalking, delve, lair, scenario, in_combat.
            whereToShow = { open_world = false },
            -- Show When: othersMissing = remind when a groupmate lacks a
            -- buff I provide; iAmMissing = remind when I lack a buff a
            -- groupmate could give me (receiver view, off by default).
            showWhen = { othersMissing = true, iAmMissing = false },
            -- Left-click a receiver reminder (or Healthstone) to ask the
            -- group for it; requestCustom sends requestText (it holds the
            -- "[spell]" token) instead of the default line.
            requestOnClick = true,
            requestCustom = false,
            -- One reminder sound for the whole section (nil = silent),
            -- played once when a reminder newly appears.
        },
        raidOverview = {
            enabled = false,
            iconSize = 32,
            showIn = "group",
            countPos = "below",
            hideInCombat = false,
            hideComplete = false,
            showUnavailable = false,
            -- Count text and tooltip colors: everyone / some / no one has the buff.
            colorFull = { r = 0.3, g = 1, b = 0.4 },
            colorPart = { r = 1, g = 0.82, b = 0.2 },
            colorNone = { r = 1, g = 0.3, b = 0.3 },
        },
        auras = {
            enabled = {
                moonkin_form=false,
                symbiotic=true, battle_stance=true, def_stance=true, berserk_stance=true, shadowform=true,
                devo_aura=true, bol=true, bof=true, som=true, blistering_scales=true,
                bestow_weyrnstone=true, timelessness=true,
                -- Opt-in: enabling it also turns on group aura tracking for
                -- the class.
                soulstone=false,
            },
            -- All buckets (including open world) on by default.
            whereToShow = {},
        },
        consumables = {
            -- When false, bag/equip-derived consumables (rune/flask/food/weapon)
            -- are hidden entirely when the item isn't in bags, instead of
            -- showing a desaturated restock prompt.
            showWithoutItem = true,
            enabled = {
                deadly=true, instant=true, wound=true, amplifying=true,
                crippling=true, numbing=true, atrophic=true,
                rite_adj=true, rite_sanc=true,
                flametongue=true, windfury=true, earthliving=true, tidecaller=true, tstrike=true,
                ls=true, ws=true, es=true,
                -- Opt-in: Earth Shield on a group member (Elemental Orbit).
                es_ally=false,
                augment_rune=true,
                weapon_enchant=true,
                inky_black=true,
                flask=true,
                food=true,
            },
            -- Bag/equip consumables (open world off) and the old shared
            -- class-specials set (open world on). The per-section copies have
            -- no default on purpose, see EABR.SPECIALS.
            whereToShow = { open_world = false },
            specialsWhereToShow = {},
            -- Warlock-section reminders (Soulstone and Wrong Demon) have
            -- their own visibility settings.
            warlockWhereToShow = {},
            -- The Death Knight section's (Missing Runeforge).
            deathKnightWhereToShow = {},
            -- Pets allowed by the wrong-demon reminder. Absent/false = not allowed.
            wrongPetAllowed = { felguard = true },
            preferredFlask = "last_used",
            preferredFood = "last_used",
            preferredWeaponEnchant = "last_used",
            inkyBlackZones = "",
        },
        unlockPos = nil,
        talentReminders = {},  -- array of {acts={[activity]=true}, notNeededActs={[activity]=true}, spellID=number, spellName=string, class, specID}; one saved before activities holds zoneNames={} (zoneName = an older version's single zone) and notNeededMode="never"|"season"|"all" (showNotNeeded = the older checkbox), read through ns.TRActs until edited
        talentReminderYOffset = -50,
    },
}

-- WoW Forever section settings; only that client's profiles carry the table.
if EABR.FOREVER then
    defaults.profile.forever = {
        camp = false,       -- Camp Benefits reminder; opt-in, it shows whenever the buff is missing
        sleepingBag = false, -- Sleeping Bag reminder; opt-in, below max level with a Cozy Sleeping Bag in the bags
        sleepingBagShowBelow = 0, -- minutes before Well-Rested runs out at which it also shows; 0 = off
        sleepingBagShowProgress = true, -- Show Sleep Timer: the countdown to three stacks while asleep in the bag; read ~= false
        arcaneCenser = false, -- Arcane Censer reminder; opt-in, in dungeons while a censer is in the bags
        intellectConsumableByClass = {},
        strengthConsumableByClass = {},
        agilityConsumableByClass = {},
        staminaConsumableByClass = {},
        spiritConsumableByClass = {},
        protectionConsumableByClass = {},
        spellPowerConsumableByClass = {},
        manaRegenConsumableByClass = {},
        healthRegenConsumableByClass = {},
        healingDoneConsumableByClass = {},
        attackPowerConsumableByClass = {},
        criticalStrikeConsumableByClass = {},
        shadowPowerConsumableByClass = {},
        firePowerConsumableByClass = {},
        frostPowerConsumableByClass = {},
        naturePowerConsumableByClass = {},
        holyPowerConsumableByClass = {},
        statConsumableLowRank = false,
        statConsumableShowBelow = 0,
        statConsumableSeparateReminders = false,
        statConsumableShowUpgrades = false,
        statConsumableShowWithoutItem = false,
        elixirConsumableLowRank = false,
        elixirConsumableShowBelow = 0,
        elixirConsumableSeparateReminders = false,
        elixirConsumableShowUpgrades = false,
        elixirConsumableShowWithoutItem = false,
        gather = false,     -- gathering tracking reminder; opt-in, it shows while no tracker is up
        gatherClassTrack = true,  -- an active class tracking also hides it
        hunterTracking = false, -- Hunter: match creature tracking to the current hostile target in combat
        huntersMark = false, -- Hunter: mark the current hostile target before combat
        treasure = false,   -- Find Treasure reminder (Dwarf); opt-in, it shows while it is off
        stance = false,     -- Stance reminder (Warrior); opt-in, in and out of combat, the stance of the leading talent tree
        stanceSound = false, -- Stance plays Self Buffs' Reminder Sound
        wellFed = false,    -- Well Fed reminder; opt-in, matched by aura name (every food has its own spell ID)
        wellFedShowBelow = 0, -- minutes before the food buff runs out at which it also shows; 0 = off
        wellFedHideNoItem = false, -- Hide Well Fed when you carry no usable food
        mageArmor = false,  -- Mage armor reminder (Mage); opt-in, it shows while no Frost/Ice/Mage Armor rank is up
        demonicSacrifice = false,  -- Demonic Sacrifice reminder (Warlock talent); opt-in, demon in sacrificeDemon (nil = Auto)
        weapon = false,
        weaponLowRank = false,
        weaponHideNoItem = true,
        weaponShowBelow = 1,
        weaponHands = {},
        flask = false,
        flaskHideNoItem = true,
        flaskShowBelow = 0,
        flaskByClass = {},  -- class -> flask key or "off" (unset: Auto)
        -- Action Picker: right-clicking a spell group or class buff reminder
        -- with more than one spell picks the spell its click casts, and the
        -- wheel over a spell picks its rank; opt-in.
        pickerEnabled = false,
        pickerSpellRanks = true,
        classBuffActions = {},  -- class buff key -> { castSpellID, castRanks = { spell ID -> pinned rank } }
        classBuffPicks = {},  -- class buff key -> ticked (unset: the buff's own default)
        classBuffTrees = {},  -- class buff key -> { [tree index] = false }: trees it does not remind (unset: every tree)
        whereToShow = {},   -- Consumables' "Where to Show" (an absent bucket = shown)
        -- Self Buffs keep selfWhereToShow, selfSound and weaponImbue unset here (everywhere / no sound /
        -- off); abr_forever_self_buffs_split_v1 seeded them once from the shared values.
        customIDs = {},     -- spell IDs the user tracks, in the order added
        customClasses = {}, -- spell ID -> { CLASS = false }: the classes a custom ID does not remind (unset: every class)
        customGroups = {},  -- { name = string, ids = { spell IDs } }: one reminder while none of ids is active
        customConditions = {}, -- spell ID -> { solo/party/raid = false?, instance = "instance"|"dungeon"|"raid"? }
        -- wellFedCondition, statConsumableCondition, elixirConsumableCondition,
        -- weaponCondition and flaskCondition stay unset (nil) until configured, sharing the same
        -- { solo/party/raid = false?, instance = ... } shape.
        customConsumables = {}, -- array of { itemID, buffSpellID?, showWithoutItem?, showBelow?, solo/party/raid?, instance? }
        customConsumableClasses = {}, -- item ID -> { CLASS = false }: the classes a custom consumable does not remind (unset: every class)
    }
end

-------------------------------------------------------------------------------
--  Middle-click dismiss hide a reminder until the next loading screen
-------------------------------------------------------------------------------
local _dismissedUntilLoad = {}  -- [dismissKey] = true

-------------------------------------------------------------------------------
--  Per-section appear-sounds: one sound key per section (raid buffs / auras /
--  consumables / class specials), played once as a reminder NEWLY appears.
--  Two swapped sets avoid per-refresh allocation; the first primed pass is
--  skipped so login never replays a burst. Hung on EABR.
-------------------------------------------------------------------------------
-- Class-special keys (poisons/rites/imbues/shields) -> their section's sound
-- field, or nil; built once. Rogue reminders carry per-category keys.
function EABR.SpecialSoundField(key)
    local set = EABR._specialKeySet
    if not set then
        local S = EABR.SPECIALS
        set = { rogue_lethal = S.ROGUE.sound, rogue_nonlethal = S.ROGUE.sound }
        local groups = {
            { I.ROGUE_POISONS, S.ROGUE.sound }, { I.PALADIN_RITES, S.PALADIN.sound },
            { I.SHAMAN_IMBUES, S.SHAMAN.sound }, { I.SHAMAN_SHIELDS, S.SHAMAN.sound },
        }
        for _, g in ipairs(groups) do
            if type(g[1]) == "table" then
                for _, it in ipairs(g[1]) do if it.key then set[it.key] = g[2] end end
            end
        end
        EABR._specialKeySet = set
    end
    return set[key]
end

-- Resolves the configured sound key for a reminder from its dismissKey.
function EABR.ResolveReminderSound(dk, fvSelf)
    local prefix, key = dk:match("^(%a+):(.+)$")
    if not prefix then return nil end
    local p = db.profile
    if prefix == "raidbuff" then
        return p.raidBuffs.sectionSound
    elseif prefix == "aura" then
        return p.auras.sectionSound
    elseif prefix == "consumable" then
        local co = p.consumables
        local field = EABR.SpecialSoundField(key)
        if field then return EABR.SpecialsSound(co, field) end
        return co.sectionSound
    elseif prefix == "forever" then
        local fo = p.forever
        if not fo then return nil end
        if fvSelf then return fo.selfSound end
        return fo.sectionSound
    end
    return nil
end

function EABR.HandleAppearSounds(missing)
    local prev = EABR._soundPrev or {}
    local cur = EABR._soundCur or {}
    wipe(cur)
    local primed = EABR._soundPrimed
    for i = 1, #missing do
        local dk = missing[i].dismissKey
        if dk and not missing[i].hunterTrackingStatus and not _dismissedUntilLoad[dk] then
            cur[dk] = true
            -- The Hunter's Mark reminder comes with every unmarked target: silent.
            -- So is Stance, which comes with every switch, unless its cog asks for
            -- the section's sound.
            if primed and not prev[dk] and dk ~= "forever:huntersmark"
               and (dk ~= "forever:stance" or db.profile.forever.stanceSound == true) then
                local skey = EABR.ResolveReminderSound(dk, missing[i].fvSelf)
                if skey and skey ~= "none" then
                    local paths = EllesmereUI._groupDeathSoundPaths
                    local path = paths and paths[skey]
                    if path then PlaySoundFile(path, "Master") end
                end
            end
        end
    end
    EABR._soundPrev, EABR._soundCur, EABR._soundPrimed = cur, prev, true
end

I._dismissedUntilLoad, I.defaults, I.GLOW_VIEW = _dismissedUntilLoad, defaults, GLOW_VIEW
I.StopAllGlows = StopAllGlows
I.broken = false
