if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local GetSpecialization = C_SpecializationInfo.GetSpecialization
local addonName, ns = ...
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewInternals and EllesmereUI.NewCombatQueue and EllesmereUI.HideFrame and EllesmereUI._Pool and EllesmereUI.AbsorbGlow and EllesmereUI.SetCraftBatch and EllesmereUI.FitCastName and EllesmereUI.CleanCastName and EllesmereUI.AbbreviateValue and EllesmereUI.IsZeroValue and EllesmereUI.FormatFullValue and EllesmereUI.FormatFullAmount and EllesmereUI.UnitNameFormat and EllesmereUI.OwnSurnameHidden and EllesmereUI.PadGamepadUI and EllesmereUI.SetEditModeChildInert and EllesmereUI.ApplyModuleFontFamily and EllesmereUI.PadModeOn and EllesmereUI.UIScaledAlpha and EllesmereUI.OnUIAlphaChanged and EllesmereUI.CastChromeGeom and EllesmereUI.SetLeftClickTarget and EllesmereUI.ForeverDruidLacksCat and EllesmereUI.FitFactionArt and EllesmereUI.FactionBoxCenter and EllesmereUI.RoundAuraOverlay and EllesmereUI.AuraKit and EllesmereUI.AuraKit.DurationFmtStamp and EllesmereUI.TextTags and EllesmereUI.TextTags.UNIT.keys["classification:abbr"] and EllesmereUI.TextTags.ClassificationAbbr and EllesmereUI.TextTags.UNIT.keys["hp:missing:abr"] and EllesmereUI.GetBorderGradientPainter and EllesmereUI.Motion and EllesmereUI.Gradient and EllesmereUI.GradientEndColor and EllesmereUI.CropFactor and EllesmereUI.CropPercent and EllesmereUI.CropHeight and EllesmereUI.RoundedAttach and EllesmereUI.RoundedIcon and EllesmereUI.PortraitVeilSplit and EllesmereUI.UnitShownLevel and EllesmereUI.ShapeshiftFormID and EllesmereUI.WaitForPopups and EllesmereUI.UnlockAnchorPlaces and EllesmereUI.GetCustomColorsDB and EllesmereUI.GetClassResourceColor) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard: a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (the Blizzard frame suppression hides through the parent's HideFrame, the player absorb glow line is the parent's AbsorbGlow, the player cast bar's Full Craft Time is the parent's SetCraftBatch, Show Full Spell Name is the parent's FitCastName, the cast name drops the quest-object " - No Text" through its CleanCastName, and the health texts format through the parent's AbbreviateValue, the [absorb:abr] tags blank at zero through its IsZeroValue, the full-number tags format through its FormatFullValue and FormatFullAmount, and the Name Format asks its UnitNameFormat, the [name:last] and [target:last] tags its OwnSurnameHidden, and the WoW Forever gamepad target menu keeps Blizzard's TargetFrame live through its PadGamepadUI and SetEditModeChildInert, and the frame texts take their font family through its ApplyModuleFontFamily, and the gamepad cast bar hide follows its PadModeOn, and the 3D portraits follow a faded UI through its UIScaledAlpha and OnUIAlphaChanged, and the stock cast bar art seats from its CastChromeGeom, and the unit buttons' left-click target comes from its SetLeftClickTarget, and a WoW Forever druid without Cat Form gets no combo point row through its ForeverDruidLacksCat, and the Faction/PvP Indicator sizes and centres its art through its FitFactionArt and FactionBoxCenter, and Player Aura Bars round a rounded icon's filter border through its RoundAuraOverlay, and the [classification] and [hp:missing] tags bind its TextTags schema keys, and a gradient frame border takes its painter from its GetBorderGradientPainter, and the bars, cast bars and class resource pips register for Relaxed Animations with its Motion; the bar, background, absorb, class resource, cast bar and shape border gradients paint through its Gradient, a gradient's End mode resolves through its GradientEndColor, and the aura Adjust Crop sizes its icons through its CropFactor and CropHeight, and the dispel overlay joins a rounded frame through its RoundedAttach, and a rounded cast icon is marked as game icon art through its RoundedIcon, and a Health Bar Overlay portrait splits the Fill Opacity through its PortraitVeilSplit, and the [level] tag reads the shown level through its UnitShownLevel, and a WoW Forever druid's Cat Form after a powershift macro reads through its ShapeshiftFormID, and the boss frames reload prompt waits for an open popup through its WaitForPopups, and a linked cast bar asks UnlockAnchorPlaces whether its link gives it its place, and a Dynamic Colored class resource takes a picked Class Resource Color through its GetCustomColorsDB and GetClassResourceColor)
EllesmereUI._ModuleNS[addonName] = ns  -- LOD options files read this module ns via the registry

local math_floor, math_ceil, math_max, math_min, math_abs =
    math.floor, math.ceil, math.max, math.min, math.abs
local string_format = string.format
local issecretvalue = issecretvalue
-- WoW Forever: no number under 10,000 abbreviates (EllesmereUI_NumberFormat.lua).
-- Also on ns for the options preview, whose builder is near its upvalue cap.
local AbbreviateNumbers = (EllesmereUI.IS_FOREVER and EllesmereUI.ForeverAbbreviateNumbers) or AbbreviateNumbers
ns.AbbreviateNumbers = AbbreviateNumbers

local PP = EllesmereUI.PP

-- "Run once after combat" for the combat-gated deferrals of this addon (all files).
-- The frame is created in the main chunk, so drained work bills UnitFrames. Keys are
-- per purpose; PlayerAuraBars prefixes its own with "PAB:".
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))

-- Taint-safe DisableBlizzard override. Stock lib reparents inline via a SetParent
-- hooksecurefunc; Edit Mode's layout pass calls SetParent on managed containers
-- (BossTargetFrameContainer->UIParent) every enter/exit, so that inline reparent runs
-- in Blizzard's secure execution and taints secret-value reads (CompactUnitFrame
-- compares, encounter warnings, SecureUtil arithmetic), poisoning party frames for the
-- session. Fix: defer reparent to a timer and postpone while Edit Mode is open (SetParent
-- runs synchronous layout handlers in the caller's context). Unlisted units use stock.
do
    local hiddenParent = CreateFrame("Frame", nil, UIParent)
    hiddenParent:Hide()
    local pendingParent, looseFrames, hookedFrames = {}, {}, {}
    local homeParent = {}   -- frame -> the parent it is kept in, when not hiddenParent
    local bossHandled = false

    -- Combat fallback: protected frames can't reparent in lockdown; park here, sweep at regen (mirrors stock lib).
    local SweepLooseFrames
    SweepLooseFrames = function()
        if InCombatLockdown() then
            ns.CombatQueue.Defer("HiddenParentSweep", SweepLooseFrames)
            return
        end
        for f in pairs(looseFrames) do f:SetParent(homeParent[f] or hiddenParent) end
        wipe(looseFrames)
    end

    local function ApplyHiddenParent(frame)
        pendingParent[frame] = nil
        local home = homeParent[frame] or hiddenParent
        if frame:GetParent() == home then return end
        if EditModeManagerFrame and EditModeManagerFrame:IsShown() then
            pendingParent[frame] = true
            C_Timer.After(0.25, function() ApplyHiddenParent(frame) end)
        elseif InCombatLockdown() and frame:IsProtected() then
            looseFrames[frame] = true
            ns.CombatQueue.Defer("HiddenParentSweep", SweepLooseFrames)
        else
            frame:SetParent(home)
        end
    end

    local function Unreg(child)
        if child then child:UnregisterAllEvents() end
    end

    -- keepShown: the frame stays shown in its home parent (homeParent[frame]).
    local function HandleFrame(frame, doNotReparent, keepShown)
        if type(frame) == "string" then frame = _G[frame] end
        if not frame then return end
        frame:UnregisterAllEvents()
        if not keepShown then EllesmereUI.HideFrame(frame) end
        if not doNotReparent then
            frame:SetParent(homeParent[frame] or hiddenParent)
            if not hookedFrames[frame] then
                hookedFrames[frame] = true
                hooksecurefunc(frame, "SetParent", function(self, parent)
                    if parent ~= (homeParent[self] or hiddenParent) and not pendingParent[self] then
                        pendingParent[self] = true
                        C_Timer.After(0, function() ApplyHiddenParent(self) end)
                    end
                end)
            end
        end
        if keepShown then frame:Show() end
        Unreg(frame.healthBar or frame.healthbar or frame.HealthBar
            or (frame.HealthBarsContainer and frame.HealthBarsContainer.healthBar))
        Unreg(frame.manabar or frame.ManaBar)
        Unreg(frame.castBar or frame.spellbar or frame.CastingBarFrame)
        Unreg(frame.powerBarAlt or frame.PowerBarAlt)
        Unreg(frame.BuffFrame or frame.AurasFrame)
        Unreg(frame.petFrame or frame.PetFrame)
        Unreg(frame.totFrame)
        Unreg(frame.CcRemoverFrame)
        Unreg(frame.DebuffFrame)
    end

    -- Standalone Midnight player alt-power bars live under PlayerFrameAlternatePowerBarArea
    -- (a PlayerFrame child), so reparenting PlayerFrame makes them descendants of an
    -- insecure frame. 12.1 build 68824 made aura access a hard-error API (RequiresUnitAuraAccess): these bars
    -- self-register power/spec/PEW events (independent of PlayerFrame's now-dead ones) and
    -- drive AttachBarToUnitUI -> PlayerFrame_OnAlternatePowerBarEnabled -> PlayerFrame_ToPlayerArt
    -- -> BuffFrame:Update() -> GetAuraSlots, throwing "Auras cannot be accessed when secret
    -- while tainted". Fix: unregister events only (taint-clean, combat-legal) -- do NOT
    -- reparent (Edit-Mode-managed; risks the same taint the timers avoid). Globals may be
    -- absent on some clients; Unreg nil-guards each.
    local ALT_POWER_BARS = {
        "AlternatePowerBar", "MonkStaggerBar",
        "EvokerEbonMightBar", "DemonHunterSoulFragmentsBar",
    }
    local function DisableAltPowerBars()
        for i = 1, #ALT_POWER_BARS do
            Unreg(_G[ALT_POWER_BARS[i]])
        end
    end

    -- One Blizzard frame on its own, the same treatment (Forever's classic
    -- ComboFrame, see InitializeFrames).
    ns.UF_HideBlizzardFrame = HandleFrame

    -- WoW Forever's Gamepad interface style: the gamepad bar's inspect button
    -- (Y / Triangle) opens the target menu with Blizzard's TargetFrame as its
    -- owner, and a menu closes the first frame its owner is not visible. Under
    -- that style (decided as the target frame is hidden, at login) TargetFrame
    -- is kept shown in an alpha 0 holder instead of the hidden parent, its
    -- events still off and nothing of it taking the mouse; the menu opens at
    -- Blizzard's TargetFrame spot. Owner sign-off 2026-11-05 for the children
    -- (off only, never turned back on): the health and mana bars' hover, and
    -- the aura container, which re-parses while shown. InitializeFrames also
    -- suppresses its target-of-target child (ns.UF_TargetMenuOwner).
    local function KeepTargetMenuOwner(tf)
        local holder = CreateFrame("Frame", nil, UIParent)
        holder:SetAlpha(0)
        homeParent[tf] = holder
        HandleFrame(tf, false, true)
        tf:EnableMouse(false)
        local main = tf.TargetFrameContent and tf.TargetFrameContent.TargetFrameContentMain
        local bars = main and main.HealthBarsContainer
        if bars and bars.HealthBar then bars.HealthBar:EnableMouseMotion(false) end
        if main and main.ManaBar then main.ManaBar:EnableMouseMotion(false) end
        local auras = tf.GetAuraContainer and tf:GetAuraContainer()
        if auras then auras:Hide() end
        EllesmereUI.SetEditModeChildInert(tf.Selection, true)
        ns.UF_TargetMenuOwner = true
    end

    function ns.UF_HideBlizzard(unit)
        if not unit then return end
        if unit == "player" then
            HandleFrame(PlayerFrame)
            DisableAltPowerBars()
        elseif unit == "pet" then
            HandleFrame(PetFrame)
        elseif unit == "target" then
            -- Once kept for the gamepad menu, a repeat call has nothing to do.
            if not ns.UF_TargetMenuOwner then
                if EllesmereUI.PadGamepadUI() and TargetFrame then
                    KeepTargetMenuOwner(TargetFrame)
                else
                    HandleFrame(TargetFrame)
                end
            end
        elseif unit == "focus" then
            HandleFrame(FocusFrame)
        elseif unit:match("boss%d?$") then
            if not bossHandled then
                bossHandled = true
                -- Container is reparented (Edit Mode can revive it); individual boss frames are
                -- container-managed and must NOT be reparented or layout code breaks their sizes.
                HandleFrame(BossTargetFrameContainer)
                for i = 1, (_G.MAX_BOSS_FRAMES or 5) do
                    HandleFrame("Boss" .. i .. "TargetFrame", true)
                end
                -- 12.2 CHANGE [BossFrameContainer]: the compact-frame boss container (an Edit Mode system of its
                -- own, shown instead of the frames above unless the
                -- useLegacyBossFrames CVar is set).
                if EllesmereUI.IS_122 == true then
                    HandleFrame("BossFrameContainer")
                end
            end
        end
        -- Unmapped units (tot/fot ride their parents' children) are no-ops.
    end
end

-- Per-addon border texture defaults (size key = borderSize 0-4)
EllesmereUI.RegisterBorderDefaults("unitframes", EllesmereUI.BORDER_DEFAULTS_FRAMES)


-- Portrait UNIT_MODEL_CHANGED on eventless frames (TargetTarget) triggers UnitIsUnit,
-- which returns secret booleans in protected instances; we unregister that event after
-- oUF sets up eventless frames instead of patching the global. See PostCreateTargetTarget.

-- External lookup for portrait side per frame (writing custom props onto oUF frames would taint their secure execution chain).
EllesmereUI._ufPortraitSide = EllesmereUI._ufPortraitSide or setmetatable({}, { __mode = "k" })

ns.UF_ClassificationBorderDefaults = {
    borderRareColor = { r = 0.75, g = 0.78, b = 0.82 },
    borderEliteColor = { r = 1, g = 0.82, b = 0.25 },
}
ns.UF_BorderGradientDefault = { r = 0.20, g = 0.20, b = 0.80 }

local db
local defaults = {
    profile = {
        playerAuraBars = {
            -- Stock styles (Global Settings > Style): the stock aura borders
            -- on every bar. Reload-gated; read once per session (ns.PAB_Style).
            useBlizzardStyle = false,
            useClassicStyle = false,
            iconSize = 32,
            showText = true,
            durationPosition = "CENTER",
            durationTextSize = 11,
            durationOffsetX = 0,
            durationOffsetY = 0,
            stackPosition = "BOTTOMRIGHT",
            stackTextSize = 11,
            stackOffsetX = 0,
            stackOffsetY = 0,
            buffIconZoom = 0.055,
            debuffIconZoom = 0.055,
            buffBorderSize = 1,
            debuffBorderSize = 1,
            buffBorderR = 0, buffBorderG = 0, buffBorderB = 0, buffBorderA = 1,
            debuffBorderR = 0, debuffBorderG = 0, debuffBorderB = 0, debuffBorderA = 1,
            dispelColorMagic = { r = 0.349, g = 0.475, b = 1.0 },
            dispelColorCurse = { r = 0.636, g = 0.0, b = 0.64 },
            dispelColorDisease = { r = 0.671, g = 0.384, b = 0.098 },
            dispelColorPoison = { r = 0.0, g = 0.706, b = 0.286 },
            dispelColorBleed = { r = 0.75, g = 0.15, b = 0.15 },
            paddingBuffs = 5,
            paddingDebuffs = 5,
            iconsPerRowBuffs = 11,
            iconsPerRowDebuffs = 8,
            maxRowsBuffs = 3,
            maxRowsDebuffs = 2,
            maxBuffs = 32,
            maxDebuffs = 16,
        },
        -- No playerAuras/externalDefensives defaults: those keys are one-time migration
        -- SOURCES read from a saved profile (EUI_PlayerAuraBars_Config.lua: MigratePlayerAuraStyle
        -- and the External Defensives seed), independent of this table --
        -- a new profile has nothing to migrate and starts at PAB's fallbacks.
        castbarOpacity = 1.0,
        castbarColor = { r = 0.114, g = 0.655, b = 0.514 },
        portraitMode = "2d",
        portraitStyle = "attached",
        healthBarTexture = "none",
        -- Cast bars follow the health bar texture ("inherit") unless this
        -- names one of their own ("blizzard" = the vanilla cast fill).
        castBarTexture = "inherit",
        darkTheme = false,
        -- One decimal on abbreviated values (240.5k) and percents (77.3%); global, read by text tags via _G flags.
        showDecimalOnText = false,
        -- With decimals on, boss frames use two (240.55k / 77.30%); inline cog on "Show Decimal on Health Text".
        showDecimalBoss2 = true,
        -- With decimals on, "Only Show for % Health" keeps the decimal on PERCENT (77.3%) but leaves VALUES whole (240k); same inline cog.
        showDecimalPercentOnly = false,
        -- With decimals on, "Hide Trailing Zeros" drops a zero decimal from the PERCENT (100.0% -> 100%, 99.5% unchanged); same inline cog.
        showDecimalTrimZeros = false,
        -- Player Threat (Non-Tank): additive "Shadow" border on the PLAYER frame while
        -- pulling/holding aggro, instanced content only; global, default off (zero cost
        -- until enabled). Colors mirror the nameplate non-tank threat defaults (has/near aggro).
        playerThreatBorderEnabled  = false,
        playerThreatHasAggroColor  = { r = 1.00, g = 0.50, b = 0.00 },
        playerThreatNearAggroColor = { r = 0.81, g = 0.72, b = 0.19 },
        -- Threat % text on the target and focus frames (WoW Forever only).
        threatPctEnabled  = false,
        threatPctFocus    = false,
        threatPctPosition = "CENTER",
        threatPctColorByThreat = true,
        threatPctSize     = 12,
        threatPctXOffset  = 0,
        threatPctYOffset  = 0,
        -- Custom enemy reaction colors (empty = use Blizzard FACTION_BAR_COLORS).
        -- Keys: hostile (reactions 1-3), neutral (4), friendly (5-8), tapped.
        enemyColors = {},
        -- Targeting Sound Effects: Blizzard's target / lost-target sounds,
        -- which its parked TargetFrame no longer plays (Lifecycle). On by
        -- default on WoW Forever only.
        targetSounds = (EllesmereUI.IS_FOREVER == true) and true or false,
        player = {
            frameWidth = 181,
            healthHeight = 46,
            powerHeight = 6,
            powerPosition = "below",
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerClassColored = false,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            manaRegenSpark = false,  -- WoW Forever: mana regen spark while the bar shows mana; manaRegenSparkMode "ticks" = Regen Ticks, nil = 5-Second Rule
            healthClassColored = true,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            healthDisplay = "both",
            showBuffs = false,
            maxBuffs = 4,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            auraBorderTexture = "solid",
            auraBorderSize = 1,
            auraBorderR = 0, auraBorderG = 0, auraBorderB = 0, auraBorderA = 1,
            auraBorderBehind = false,
            auraBorderBehindUnitFrame = false,
            -- Textured Dispel Ring: the dispel ring drawn in the aura border's art.
            auraBorderDispelTextured = false,
            buffShowCooldownText = false,
            buffCooldownTextSize = 10,
            debuffAnchor = "none",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            -- Use Dispel Colors: Dispel Type Borders tinted from the Dispel Colors palette.
            debuffDispelUsePalette = false,
            debuffShowCooldownText = false,
            debuffCooldownTextSize = 10,
            namePosition = "left",
            healthTextPosition = "right",
            leftTextContent = "name",
            rightTextContent = (EllesmereUI.IS_FOREVER == true) and "perhp" or "both",  -- WoW Forever: Health % (retail: Health # | %)
            leftTextSize = 12,
            leftTextX = 0,
            leftTextY = 0,
            rightTextSize = 12,
            rightTextX = 0,
            rightTextY = 0,
            leftTextClassColor = false,
            rightTextClassColor = false,
            centerTextContent = "none",
            centerTextSize = 12,
            centerTextX = 0,
            centerTextY = 0,
            centerTextClassColor = false,
            extraTextContent = "none",
            extraTextSize = 12,
            extraTextX = 0,
            extraTextY = 0,
            extraTextClassColor = false,
            extraTextAlign = "left",
            bottomTextBar = false,
            bottomTextBarHeight = 16,
            btbPosition = "bottom",
            btbWidth = 0,
            btbX = 0,
            btbY = 0,
            btbBgColor = { r = 0.2, g = 0.2, b = 0.2 },
            btbBgOpacity = 1.0,
            btbLeftContent = "none",
            btbLeftSize = 11,
            btbLeftX = 0,
            btbLeftY = 0,
            btbLeftClassColor = false,
            btbLeftPowerColor = false,
            btbRightContent = "none",
            btbRightSize = 11,
            btbRightX = 0,
            btbRightY = 0,
            btbRightClassColor = false,
            btbRightPowerColor = false,
            btbCenterContent = "none",
            btbCenterSize = 11,
            btbCenterX = 0,
            btbCenterY = 0,
            btbCenterClassColor = false,
            btbCenterPowerColor = false,
            btbClassIcon = "none",
            btbClassIconSize = 14,
            btbClassIconLocation = "left",
            btbClassIconX = 0,
            btbClassIconY = 0,
            pingSelfOnly = false,
            showPortrait = true,
            portraitStyle = "attached",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            portraitOverlayOpacity = 25,
            portraitOverlayOffsetZ = 0,
            classThemeStyle = "modern",
            portraitSide = "left",
            portraitSize = 0,
            portraitX = 0,
            portraitY = 0,
            portraitMirror = false,
            detachedPortraitShape = "portrait",
            detachedPortraitBorderColor = { r = 0, g = 0, b = 0 },
            detachedPortraitClassColor = true,
            detachedPortraitBorder = true,
            detachedPortraitBorderOpacity = 100,
            detachedPortraitBorderSize = 7,
            detachedPortraitUnitColorDark = false,
            detachedPortraitOuterRing = "none",
            detachedPortraitInnerShadow = false,
            -- Portrait Dragon (Player Frame Dragon): read through ns.UF_DragonSettings.
            detachedPortraitWinglessDragon = false,
            detachedPortraitWinglessDragonClassColor = false,
            detachedPortraitWinglessDragonScale = 100,
            detachedPortraitWinglessDragonX = 0,
            detachedPortraitWinglessDragonY = 0,
            detachedPortraitWinglessDragonFlip = false,
            detachedPortraitWinglessDragonStrata = "inherit",
            detachedPortraitWinglessDragonLevel = 2,
            healthBarOpacity = 90,
            powerBarOpacity = 100,
            showPlayerAbsorb = "none",
            absorbCleanAlpha = 30,
            -- Absorb Bar / Heal Absorb Bar: separate strips (see Raid Frames)
            absorbBarPosition     = "none",
            absorbBarHeight       = 4,
            absorbBarColor        = { r = 1, g = 1, b = 1 },
            healAbsorbBarPosition = "none",
            healAbsorbBarHeight   = 4,
            healAbsorbBarColor    = { r = 200/255, g = 29/255, b = 29/255 },
            -- Blizzard Glow Line (opt-in) and its art: "blizzard" | "pixelsGlow" | "pixelsOvershield".
            absorbGlowLine = false,
            absorbGlowLineTexture = "blizzard",
            showPlayerCastbar = false,
            -- Global Settings > Gamepad: stand this cast bar down while a
            -- controller is connected (ns.UF_ApplyGamepadCastbar).
            castbarGamepadHide = false,
            showPlayerCastIcon = true,
            playerCastbarIconInWidth = true,
            castReverseFill = false,
            castFillOpacity = 100,  -- 0-100; below 100 the world shows through the fill
            castbarHideWhenInactive = true,
            lockCastbarToFrame = true,
            playerCastbarX = 0,
            playerCastbarY = 0,
            playerCastbarWidth = 181,
            playerCastbarHeight = 14,
            castSpellNameSize = 11,
            castSpellNameColor = { r = 1, g = 1, b = 1 },
            castDurationSize = 10,
            castDurationColor = { r = 1, g = 1, b = 1 },
            castFullCraftTime = false,  -- Duration counts down the whole repeat-craft batch
            castSpellNameX = 0,
            castSpellNameY = 0,
            castSpellTargetSize = 11,
            castSpellTargetColor = { r = 1, g = 1, b = 1 },
            castSpellTargetX = 0,
            castSpellTargetY = 0,
            castDurationX = 0,
            castDurationY = 0,
            showCastDuration = true,
            -- Player-only: the spell target never rendered here before the
            -- display fix, so it defaults OFF to keep the frame unchanged;
            -- users opt in via the Spell Target side dropdown. Existing
            -- profiles are pinned to None by uf_player_cast_target_none_v1.
            showCastTarget = false,
            castbarFillColor = { r = 0.863, g = 0.820, b = 0.639 },
            castbarClassColored = false,
            -- Cast Icon cog "Show Icon on Portrait" (opt-in).
            playerCastbarIconOnPortrait = false,
            -- Cast Bar cog "Custom Border Style" (opt-in). The border keys are
            -- read only while it is on; castBorderOffsetX/Y and
            -- castBorderShiftX/Y (nil = the style's default) and the exact
            -- size castBorderSizePx are never seeded.
            castBorderCustom = false,
            castBorderStyle = "solid",
            castBorderSize = 1,
            castBorderColor = { r = 0, g = 0, b = 0 },
            castBorderAlpha = 1,
            castBorderBehind = false,
            -- WoW Forever: the class resource is ON (modern pips above the health
            -- bar, 16) because the client's own combo point art is stood down
            -- there (Forever combo points belong to the target and Blizzard's
            -- classic ComboFrame cannot follow our target frame); the 8 default
            -- lands at a 3px sliver. Per-client defaults, never seeded.
            showClassPowerBar = (EllesmereUI.IS_FOREVER == true) and true or false,
            lockClassPowerToFrame = true,
            classPowerStyle = (EllesmereUI.IS_FOREVER == true) and "modern" or "none",
            classPowerPosition = (EllesmereUI.IS_FOREVER == true) and "above" or "top",
            classPowerBarX = 0,
            classPowerBarY = 0,
            classPowerSize = (EllesmereUI.IS_FOREVER == true) and 16 or 8,
            classPowerSpacing = 2,
            classPowerClassColor = true,
            classPowerCustomColor = { r = 1, g = 0.82, b = 0 },
            classPowerBgColor = { r = 0.082, g = 0.082, b = 0.082, a = 1.0 },
            classPowerEmptyColor = { r = 0.2, g = 0.2, b = 0.2, a = 1.0 },
            -- WoW Forever: where the WoW Forever style's "Blizzard" class
            -- resource (the combo point arc) shows -- "target" (the stock
            -- spot), "player" or "never". Player only; nil on every other
            -- client.
            foreverComboLocation = (EllesmereUI.IS_FOREVER == true) and "target" or nil,
            borderSize = 1,
            borderClassColored = false,
            borderGradientEnabled = false,
            borderGradientDir = "HORIZONTAL",
            borderGradientColor = ns.UF_BorderGradientDefault,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            borderPowerSeam = false,  -- Border Options cog "Power Bar Seam" (opt-in)
            highlightColor = { r = 1, g = 1, b = 1 },
            textSize = 12,
            combatIndicatorStyle = "class",
            combatIndicatorColor = "custom",
            combatIndicatorCustomColor = { r = 1, g = 1, b = 1 },
            combatIndicatorPosition = "healthbar",
            combatIndicatorSize = 22,
            combatIndicatorX = 0,
            combatIndicatorY = 0,
            showInRaid = true,
            showInParty = true,
            showSolo = true,
            barVisibility = "always",
            showWhenHealthMissing = false,
            oocFadeEnabled = false,  -- "Fade Out of Combat" toggle (off by default)
            oocAlpha       = 0.5,    -- whole-frame alpha while out of combat
            visHideHousing = false,
            visOnlyInstances = false,
            visHideMounted = false,
            visHideNoTarget = false,
            visHideNoEnemy = false,
            raidMarkerEnabled = false,
            raidMarkerSize = 28,
            raidMarkerAlign = "right",
            raidMarkerX = 0,
            raidMarkerY = 0,
            leaderIndicatorEnabled = true,
            leaderIndicatorSize = 16,
            leaderIndicatorPosition = "topleft",
            leaderIndicatorX = 0,
            leaderIndicatorY = 0,
            leaderIndicatorStyle = "blizzard",  -- "blizzard" | "pixels"
            factionIndicatorMode = "off",
            factionIndicatorStyle = "crest",
            factionIndicatorPvP = "only",
            factionIndicatorSize = 18,
            factionIndicatorPosition = "topright",
            factionIndicatorX = 0,
            factionIndicatorY = 0,
            factionIndicatorTimer = "none",  -- PvP Flagged Timer: "none" | "left" | "right" | "top" | "bottom"
            factionIndicatorTimerSize = 12,
            factionIndicatorTimerX = 0,
            factionIndicatorTimerY = 0,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
            powerReverseFill = false,
        },
        target = {
            frameWidth = 181,
            -- Combat indicator: same option set as the player frame but opt-in
            -- ("none" until the user picks a style).
            combatIndicatorStyle = "none",
            combatIndicatorColor = "custom",
            combatIndicatorCustomColor = { r = 1, g = 1, b = 1 },
            combatIndicatorPosition = "healthbar",
            combatIndicatorSize = 22,
            combatIndicatorX = 0,
            combatIndicatorY = 0,
            healthHeight = 46,
            powerHeight = 6,
            powerPosition = "below",
            hideEmptyPower = false,  -- Hide Empty Power Bar (WoW Forever, opt-in)
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerClassColored = false,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            healthClassColored = true,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            castbarHeight = 14,
            castbarWidth = 181,
            showCastbar = true,
            showCastIcon = true,
            castbarIconInWidth = true,
            castCombineNameTarget = false,  -- render "Spell Name - Target" as one string in the target slot
            castReverseFill = false,
            castFillOpacity = 100,  -- 0-100; below 100 the world shows through the fill
            castbarHideWhenInactive = true,
            castSpellNameSize = 11,
            castSpellNameColor = { r = 1, g = 1, b = 1 },
            castDurationSize = 10,
            castDurationColor = { r = 1, g = 1, b = 1 },
            castSpellNameX = 0,
            castSpellNameY = 0,
            castSpellTargetSize = 11,
            castSpellTargetColor = { r = 1, g = 1, b = 1 },
            castSpellTargetX = 0,
            castSpellTargetY = 0,
            castDurationX = 0,
            castDurationY = 0,
            showCastDuration = true,
            showCastTarget = true,
            castbarFillColor = { r = 0.863, g = 0.820, b = 0.639 },
            castbarInterruptReadyColor = { r = 0.92, g = 0.35, b = 0.20 },
            castbarKickTickEnabled = true,
            castbarInterruptMidCastEnabled = false,
            castbarInterruptMidCastColor = { r = 0.318, g = 0.820, b = 0.357 },
            castbarUninterruptibleColor = { r = 0.5, g = 0.5, b = 0.5 },
            castbarImportantGlow = false,
            castbarImportantGlowStyle = 1,
            castbarImportantGlowColor = { r = 1, g = 0.2, b = 0.2 },
            castbarImportantGlowLines = 8,
            castbarImportantGlowThickness = 2,
            castbarImportantGlowSpeed = 4,
            castbarClassColored = false,
            -- Cast Icon cog "Show Icon on Portrait" (opt-in).
            castbarIconOnPortrait = false,
            -- Cast Bar cog "Custom Border Style" (opt-in); see the player block.
            castBorderCustom = false,
            castBorderStyle = "solid",
            castBorderSize = 1,
            castBorderColor = { r = 0, g = 0, b = 0 },
            castBorderAlpha = 1,
            castBorderBehind = false,
            healthDisplay = "both",
            showBuffs = true,
            onlyPlayerDebuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            debuffAnchor = "bottomleft",
            debuffGrowth = "auto",
            maxBuffs = 4,
            maxDebuffs = 20,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            auraBorderTexture = "solid",
            auraBorderSize = 1,
            auraBorderR = 0, auraBorderG = 0, auraBorderB = 0, auraBorderA = 1,
            auraBorderBehind = false,
            auraBorderBehindUnitFrame = false,
            -- Textured Dispel Ring: the dispel ring drawn in the aura border's art.
            auraBorderDispelTextured = false,
            buffShowCooldownText = false,
            buffCooldownTextSize = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            debuffShowCooldownText = false,
            debuffCooldownTextSize = 10,
            namePosition = "left",
            healthTextPosition = "right",
            -- WoW Forever shows level and name on the left (retail: name only).
            leftTextContent = (EllesmereUI.IS_FOREVER == true) and "levelname" or "name",
            rightTextContent = (EllesmereUI.IS_FOREVER == true) and "perhp" or "both",  -- WoW Forever: Health % (retail: Health # | %)
            leftTextSize = 12,
            leftTextX = 0,
            leftTextY = 0,
            rightTextSize = 12,
            rightTextX = 0,
            rightTextY = 0,
            leftTextClassColor = false,
            rightTextClassColor = false,
            centerTextContent = "none",
            centerTextSize = 12,
            centerTextX = 0,
            centerTextY = 0,
            centerTextClassColor = false,
            extraTextContent = "none",
            extraTextSize = 12,
            extraTextX = 0,
            extraTextY = 0,
            extraTextClassColor = false,
            extraTextAlign = "left",
            bottomTextBar = false,
            bottomTextBarHeight = 16,
            btbPosition = "bottom",
            btbWidth = 0,
            btbX = 0,
            btbY = 0,
            btbBgColor = { r = 0.2, g = 0.2, b = 0.2 },
            btbBgOpacity = 1.0,
            btbLeftContent = "none",
            btbLeftSize = 11,
            btbLeftX = 0,
            btbLeftY = 0,
            btbLeftClassColor = false,
            btbLeftPowerColor = false,
            btbRightContent = "none",
            btbRightSize = 11,
            btbRightX = 0,
            btbRightY = 0,
            btbRightClassColor = false,
            btbRightPowerColor = false,
            btbCenterContent = "none",
            btbCenterSize = 11,
            btbCenterX = 0,
            btbCenterY = 0,
            btbCenterClassColor = false,
            btbCenterPowerColor = false,
            btbClassIcon = "none",
            btbClassIconSize = 14,
            btbClassIconLocation = "left",
            btbClassIconX = 0,
            btbClassIconY = 0,
            showPortrait = true,
            portraitStyle = "attached",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            portraitOverlayOpacity = 25,
            portraitOverlayOffsetZ = 0,
            classThemeStyle = "modern",
            portraitSide = "right",
            portraitSize = 0,
            portraitX = 0,
            portraitY = 0,
            portraitMirror = false,
            detachedPortraitShape = "portrait",
            detachedPortraitBorderColor = { r = 0, g = 0, b = 0 },
            detachedPortraitClassColor = true,
            detachedPortraitBorder = true,
            detachedPortraitBorderOpacity = 100,
            detachedPortraitBorderSize = 7,
            detachedPortraitUnitColorDark = false,
            detachedPortraitOuterRing = "none",
            detachedPortraitInnerShadow = false,
            -- Portrait Dragon (Elite Enemy Dragon): read through ns.UF_DragonSettings.
            detachedPortraitWinglessDragon = false,
            detachedPortraitWinglessDragonClassColor = false,
            detachedPortraitWinglessDragonScale = 100,
            detachedPortraitWinglessDragonX = 0,
            detachedPortraitWinglessDragonY = 0,
            detachedPortraitWinglessDragonFlip = false,
            detachedPortraitWinglessDragonStrata = "inherit",
            detachedPortraitWinglessDragonLevel = 2,
            detachedPortraitWinglessDragonInstances = false,
            healthBarOpacity = 90,
            powerBarOpacity = 100,
            borderSize = 1,
            borderClassColored = false,
            borderGradientEnabled = false,
            borderGradientDir = "HORIZONTAL",
            borderGradientColor = ns.UF_BorderGradientDefault,
            borderRareColored = false,
            borderEliteColored = false,
            borderExcludeFriendly = false,
            borderRareColor = ns.UF_ClassificationBorderDefaults.borderRareColor,
            borderEliteColor = ns.UF_ClassificationBorderDefaults.borderEliteColor,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            borderPowerSeam = false,  -- Border Options cog "Power Bar Seam" (opt-in)
            highlightColor = { r = 1, g = 1, b = 1 },
            textSize = 12,
            showInRaid = true,
            showInParty = true,
            showSolo = true,
            barVisibility = "always",
            showWhenHealthMissing = false,
            oocFadeEnabled = false,  -- "Fade Out of Combat" toggle (off by default)
            oocAlpha       = 0.5,    -- whole-frame alpha while out of combat
            visHideHousing = false,
            visOnlyInstances = false,
            visHideMounted = false,
            visHideNoTarget = false,
            visHideNoEnemy = false,
            raidMarkerEnabled = false,
            raidMarkerSize = 28,
            raidMarkerAlign = "right",
            raidMarkerX = 0,
            raidMarkerY = 0,
            leaderIndicatorEnabled = true,
            leaderIndicatorSize = 16,
            leaderIndicatorPosition = "topleft",
            leaderIndicatorX = 0,
            leaderIndicatorY = 0,
            leaderIndicatorStyle = "blizzard",  -- "blizzard" | "pixels"
            eliteIndicatorEnabled = false,
            eliteIndicatorSize = 16,
            eliteIndicatorPosition = "topleft",
            eliteIndicatorX = 0,
            eliteIndicatorY = 0,
            eliteIndicatorShowInInstances = (EllesmereUI.IS_FOREVER == true) and true or false,  -- WoW Forever: on
            eliteIndicatorStyle = "badge",  -- "badge" | "pixelsDragon"
            -- A saved "wingless" style and these five keys read as the Portrait
            -- Dragon (ns.UF_DragonSettings) until a setter pins them over.
            eliteIndicatorWinglessClassColor = false,
            eliteIndicatorWinglessScale = 100,
            eliteIndicatorWinglessFlip = false,
            eliteIndicatorWinglessStrata = "inherit",
            eliteIndicatorWinglessLevel = 1,
            factionIndicatorMode = "off",
            factionIndicatorStyle = "crest",
            factionIndicatorPlayersOnly = false,
            factionIndicatorPvP = "dim",
            factionIndicatorSize = 18,
            factionIndicatorPosition = "topright",
            factionIndicatorX = 0,
            factionIndicatorY = 0,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
            powerReverseFill = false,
        },
        playerTarget = {
            frameWidth = 181,
            healthHeight = 46,
            powerHeight = 6,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            healthClassColored = true,
            castbarHeight = 14,
            maxBuffs = 4,
            maxDebuffs = 20,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            buffShowCooldownText = false,
            buffCooldownTextSize = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            debuffShowCooldownText = false,
            debuffCooldownTextSize = 10,
            healthDisplay = "both",
            showBuffs = true,
            onlyPlayerDebuffs = false,
            showPlayerAbsorb = "none",
            absorbCleanAlpha = 30,
            -- Absorb Bar / Heal Absorb Bar: separate strips (see Raid Frames)
            absorbBarPosition     = "none",
            absorbBarHeight       = 4,
            absorbBarColor        = { r = 1, g = 1, b = 1 },
            healAbsorbBarPosition = "none",
            healAbsorbBarHeight   = 4,
            healAbsorbBarColor    = { r = 200/255, g = 29/255, b = 29/255 },
            -- Blizzard Glow Line (opt-in) and its art: "blizzard" | "pixelsGlow" | "pixelsOvershield".
            absorbGlowLine = false,
            absorbGlowLineTexture = "blizzard",
            showPlayerCastbar = false,
            showClassPowerBar = false,
            classPowerBarX = 0,
            classPowerBarY = 0,
            playerCastbarX = 0,
            playerCastbarY = 0,
            playerCastbarWidth = 181,
            playerCastbarHeight = 14,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
            powerReverseFill = false,
        },
        targettarget = {
            frameWidth = 101,
            healthHeight = 25,
            healthClassColored = false,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            showPortrait = false,
            portraitSide = "left",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            healthBarOpacity = 90,
            textSize = 12,
            leftTextContent = "name",
            leftTextClassColor = false,
            leftTextColorR = 1, leftTextColorG = 1, leftTextColorB = 1,
            leftTextX = 0, leftTextY = 0,
            rightTextContent = "none",
            rightTextClassColor = false,
            rightTextColorR = 1, rightTextColorG = 1, rightTextColorB = 1,
            rightTextX = 0, rightTextY = 0,
            centerTextContent = "none",
            centerTextClassColor = false,
            centerTextColorR = 1, centerTextColorG = 1, centerTextColorB = 1,
            centerTextX = 0, centerTextY = 0,
            borderSize = 1,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            highlightColor = { r = 1, g = 1, b = 1 },
            -- Buffs and Debuffs (opt-in, as on the pet frame below).
            showBuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            maxBuffs = 4,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            debuffAnchor = "none",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            powerPosition = "none",
            powerHeight = 6,
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            powerBarOpacity = 100,
            powerReverseFill = false,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
        },
        -- Focus Target: independent clone of Target of Target defaults. MUST stay
        -- byte-identical to the targettarget block above (old shared totPet migrates
        -- into BOTH tables); StripDefaults/DeepMergeDefaults rely on the match.
        focustarget = {
            frameWidth = 101,
            healthHeight = 25,
            healthClassColored = false,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            showPortrait = false,
            portraitSide = "left",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            healthBarOpacity = 90,
            textSize = 12,
            leftTextContent = "name",
            leftTextClassColor = false,
            leftTextColorR = 1, leftTextColorG = 1, leftTextColorB = 1,
            leftTextX = 0, leftTextY = 0,
            rightTextContent = "none",
            rightTextClassColor = false,
            rightTextColorR = 1, rightTextColorG = 1, rightTextColorB = 1,
            rightTextX = 0, rightTextY = 0,
            centerTextContent = "none",
            centerTextClassColor = false,
            centerTextColorR = 1, centerTextColorG = 1, centerTextColorB = 1,
            centerTextX = 0, centerTextY = 0,
            borderSize = 1,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            highlightColor = { r = 1, g = 1, b = 1 },
            -- Buffs and Debuffs (opt-in, as on the pet frame below).
            showBuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            maxBuffs = 4,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            debuffAnchor = "none",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            powerPosition = "none",
            powerHeight = 6,
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            powerBarOpacity = 100,
            powerReverseFill = false,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
        },
        pet = {
            frameWidth = 101,
            healthHeight = 25,
            healthClassColored = false,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            showPortrait = false,
            portraitSide = "left",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            healthBarOpacity = 90,
            textSize = 12,
            leftTextContent = "name",
            leftTextClassColor = false,
            leftTextColorR = 1, leftTextColorG = 1, leftTextColorB = 1,
            leftTextX = 0, leftTextY = 0,
            rightTextContent = "none",
            rightTextClassColor = false,
            rightTextColorR = 1, rightTextColorG = 1, rightTextColorB = 1,
            rightTextX = 0, rightTextY = 0,
            centerTextContent = "none",
            centerTextClassColor = false,
            centerTextColorR = 1, centerTextColorG = 1, centerTextColorB = 1,
            centerTextX = 0, centerTextY = 0,
            borderSize = 1,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            highlightColor = { r = 1, g = 1, b = 1 },
            -- Buffs and Debuffs on the pet frame (opt-in: the containers are only
            -- built once one of the two is on). Placement and size are the pet's
            -- own; the aura look comes from its Copy Auras From frame (auraSource,
            -- no default: unset follows Copy Look From).
            showBuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            maxBuffs = 4,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            debuffAnchor = "none",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            -- Cast bar (opt-in: the bar is built at login only while on, so
            -- turning it on takes a reload). Position is the unlock mover's.
            showCastbar = false,
            castbarWidth = 120,
            castbarHeight = 12,
            castbarHideWhenInactive = true,
            showCastIcon = true,
            castbarIconInWidth = true,
            -- WoW Forever pets have power (hunter pet focus, warlock pet mana), so
            -- the pet frame carries a power bar there (retail: none).
            powerPosition = (EllesmereUI.IS_FOREVER == true) and "below" or "none",
            powerHeight = 6,
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            powerBarOpacity = 100,
            powerReverseFill = false,
            -- Pet happiness icon (WoW Forever hunter pets).
            happinessEnabled = true,
            happinessSize = 20,
            happinessAlign = "right",
            happinessX = 0,
            happinessY = 0,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
        },
        focus = {
            frameWidth = 160,
            healthHeight = 34,
            powerHeight = 6,
            powerPosition = "below",
            hideEmptyPower = false,  -- Hide Empty Power Bar (WoW Forever, opt-in)
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerClassColored = false,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            healthClassColored = true,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            castbarHeight = 14,
            castbarWidth = 160,
            showCastbar = true,
            showCastIcon = true,
            castbarIconInWidth = true,
            castCombineNameTarget = false,  -- render "Spell Name - Target" as one string in the target slot
            castReverseFill = false,
            castFillOpacity = 100,  -- 0-100; below 100 the world shows through the fill
            castbarHideWhenInactive = true,
            castSpellNameSize = 11,
            castSpellNameColor = { r = 1, g = 1, b = 1 },
            castDurationSize = 10,
            castDurationColor = { r = 1, g = 1, b = 1 },
            castSpellNameX = 0,
            castSpellNameY = 0,
            castSpellTargetSize = 11,
            castSpellTargetColor = { r = 1, g = 1, b = 1 },
            castSpellTargetX = 0,
            castSpellTargetY = 0,
            castDurationX = 0,
            castDurationY = 0,
            showCastDuration = true,
            showCastTarget = true,
            castbarFillColor = { r = 0.863, g = 0.820, b = 0.639 },
            castbarInterruptReadyColor = { r = 0.92, g = 0.35, b = 0.20 },
            castbarKickTickEnabled = true,
            castbarInterruptMidCastEnabled = false,
            castbarInterruptMidCastColor = { r = 0.318, g = 0.820, b = 0.357 },
            castbarUninterruptibleColor = { r = 0.5, g = 0.5, b = 0.5 },
            castbarImportantGlow = false,
            castbarImportantGlowStyle = 1,
            castbarImportantGlowColor = { r = 1, g = 0.2, b = 0.2 },
            castbarImportantGlowLines = 8,
            castbarImportantGlowThickness = 2,
            castbarImportantGlowSpeed = 4,
            castbarClassColored = false,
            -- Cast Icon cog "Show Icon on Portrait" (opt-in).
            castbarIconOnPortrait = false,
            -- Cast Bar cog "Custom Border Style" (opt-in); see the player block.
            castBorderCustom = false,
            castBorderStyle = "solid",
            castBorderSize = 1,
            castBorderColor = { r = 0, g = 0, b = 0 },
            castBorderAlpha = 1,
            castBorderBehind = false,
            healthDisplay = "perhp",
            -- WoW Forever shows level and name on the left (retail: name only).
            leftTextContent = (EllesmereUI.IS_FOREVER == true) and "levelname" or "name",
            rightTextContent = "perhp",
            leftTextSize = 12,
            leftTextX = 0,
            leftTextY = 0,
            rightTextSize = 12,
            rightTextX = 0,
            rightTextY = 0,
            leftTextClassColor = false,
            rightTextClassColor = false,
            centerTextContent = "none",
            centerTextSize = 12,
            centerTextX = 0,
            centerTextY = 0,
            centerTextClassColor = false,
            extraTextContent = "none",
            extraTextSize = 12,
            extraTextX = 0,
            extraTextY = 0,
            extraTextClassColor = false,
            extraTextAlign = "left",
            bottomTextBar = false,
            bottomTextBarHeight = 16,
            btbPosition = "bottom",
            btbWidth = 0,
            btbX = 0,
            btbY = 0,
            btbLeftContent = "none",
            btbLeftSize = 11,
            btbLeftX = 0,
            btbLeftY = 0,
            btbLeftClassColor = false,
            btbLeftPowerColor = false,
            btbRightContent = "none",
            btbRightSize = 11,
            btbRightX = 0,
            btbRightY = 0,
            btbRightClassColor = false,
            btbRightPowerColor = false,
            btbCenterContent = "none",
            btbCenterSize = 11,
            btbCenterX = 0,
            btbCenterY = 0,
            btbCenterClassColor = false,
            btbCenterPowerColor = false,
            btbClassIcon = "none",
            btbClassIconSize = 14,
            btbClassIconLocation = "left",
            btbClassIconX = 0,
            btbClassIconY = 0,
            showPortrait = true,
            portraitStyle = "attached",
            portraitMode = "2d",
            portraitNonPlayer = "2d",
            portraitOverlayOpacity = 25,
            portraitOverlayOffsetZ = 0,
            classThemeStyle = "modern",
            portraitSide = "right",
            portraitSize = 0,
            portraitX = 0,
            portraitY = 0,
            portraitMirror = false,
            detachedPortraitShape = "portrait",
            detachedPortraitBorderColor = { r = 0, g = 0, b = 0 },
            detachedPortraitClassColor = true,
            detachedPortraitBorder = true,
            detachedPortraitBorderOpacity = 100,
            detachedPortraitBorderSize = 7,
            detachedPortraitUnitColorDark = false,
            detachedPortraitOuterRing = "none",
            detachedPortraitInnerShadow = false,
            -- Portrait Dragon (Elite Enemy Dragon): read through ns.UF_DragonSettings.
            detachedPortraitWinglessDragon = false,
            detachedPortraitWinglessDragonClassColor = false,
            detachedPortraitWinglessDragonScale = 100,
            detachedPortraitWinglessDragonX = 0,
            detachedPortraitWinglessDragonY = 0,
            detachedPortraitWinglessDragonFlip = false,
            detachedPortraitWinglessDragonStrata = "inherit",
            detachedPortraitWinglessDragonLevel = 2,
            detachedPortraitWinglessDragonInstances = false,
            btbBgColor = { r = 0.2, g = 0.2, b = 0.2 },
            btbBgOpacity = 1.0,
            healthBarOpacity = 90,
            powerBarOpacity = 100,
            showPlayerAbsorb = "none",
            absorbCleanAlpha = 30,
            -- Absorb Bar / Heal Absorb Bar: separate strips (see Raid Frames)
            absorbBarPosition     = "none",
            absorbBarHeight       = 4,
            absorbBarColor        = { r = 1, g = 1, b = 1 },
            healAbsorbBarPosition = "none",
            healAbsorbBarHeight   = 4,
            healAbsorbBarColor    = { r = 200/255, g = 29/255, b = 29/255 },
            -- Blizzard Glow Line (opt-in) and its art: "blizzard" | "pixelsGlow" | "pixelsOvershield".
            absorbGlowLine = false,
            absorbGlowLineTexture = "blizzard",
            onlyPlayerDebuffs = true,
            debuffAnchor = "bottomleft",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            showBuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            maxBuffs = 4,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            auraBorderTexture = "solid",
            auraBorderSize = 1,
            auraBorderR = 0, auraBorderG = 0, auraBorderB = 0, auraBorderA = 1,
            auraBorderBehind = false,
            auraBorderBehindUnitFrame = false,
            auraBorderDispelTextured = false,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            textSize = 12,
            borderSize = 1,
            borderClassColored = false,
            borderGradientEnabled = false,
            borderGradientDir = "HORIZONTAL",
            borderGradientColor = ns.UF_BorderGradientDefault,
            borderRareColored = false,
            borderEliteColored = false,
            borderExcludeFriendly = false,
            borderRareColor = ns.UF_ClassificationBorderDefaults.borderRareColor,
            borderEliteColor = ns.UF_ClassificationBorderDefaults.borderEliteColor,
            borderColor = { r = 0, g = 0, b = 0 },
            borderTexture = "solid",
            borderPowerSeam = false,  -- Border Options cog "Power Bar Seam" (opt-in)
            highlightColor = { r = 1, g = 1, b = 1 },
            showInRaid = true,
            showInParty = true,
            showSolo = true,
            barVisibility = "always",
            showWhenHealthMissing = false,
            oocFadeEnabled = false,  -- "Fade Out of Combat" toggle (off by default)
            oocAlpha       = 0.5,    -- whole-frame alpha while out of combat
            visHideHousing = false,
            visOnlyInstances = false,
            visHideMounted = false,
            visHideNoTarget = false,
            visHideNoEnemy = false,
            raidMarkerEnabled = false,
            raidMarkerSize = 28,
            raidMarkerAlign = "right",
            raidMarkerX = 0,
            raidMarkerY = 0,
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
            powerReverseFill = false,
        },
        boss = {
            frameWidth = 160,
            healthHeight = 34,
            oorAlpha = 0.4,
            powerHeight = 6,
            powerPosition = "below",
            powerWidth = 0,
            powerX = 0,
            powerY = -4,
            powerPercentText = "none",
            powerTextFormat = "perpp",
            powerShowPercent = true,
            powerPercentSize = 9,
            powerPercentX = 0,
            powerPercentY = 0,
            powerPercentPowerColor = true,
            powerBgPowerColored = false,
            powerPercentTextPowerColor = false,
            healthClassColored = true,
            customBgColor = { r = 0.067, g = 0.067, b = 0.067 },
            bgClassColored = false,
            castbarHeight = 14,
            castbarWidth = 0,
            castbarOffsetX = 0,
            castbarOffsetY = 0,
            showCastbar = true,
            showCastIcon = true,
            castbarIconInWidth = true,
            castReverseFill = false,
            castFillOpacity = 100,
            castbarHideWhenInactive = true,
            castSpellNameSize = 11,
            castSpellNameColor = { r = 1, g = 1, b = 1 },
            castDurationSize = 10,
            castDurationColor = { r = 1, g = 1, b = 1 },
            castSpellNameX = 0,
            castSpellNameY = 0,
            castSpellTargetSize = 11,
            castSpellTargetColor = { r = 1, g = 1, b = 1 },
            castSpellTargetX = 0,
            castSpellTargetY = 0,
            castDurationX = 0,
            castDurationY = 0,
            showCastDuration = true,
            showCastTarget = false,
            castbarFillColor = { r = 0.863, g = 0.820, b = 0.639 },
            castbarInterruptReadyColor = { r = 0.92, g = 0.35, b = 0.20 },
            castbarKickTickEnabled = true,
            castbarInterruptMidCastEnabled = false,
            castbarInterruptMidCastColor = { r = 0.318, g = 0.820, b = 0.357 },
            castbarUninterruptibleColor = { r = 0.5, g = 0.5, b = 0.5 },
            castbarClassColored = false,
            -- Cast Bar cog "Custom Border Style" (opt-in; boss1-5 share it);
            -- see the player block.
            castBorderCustom = false,
            castBorderStyle = "solid",
            castBorderSize = 1,
            castBorderColor = { r = 0, g = 0, b = 0 },
            castBorderAlpha = 1,
            castBorderBehind = false,
            healthDisplay = "perhp",
            showPortrait = false,
            portraitStyle = "attached",
            portraitSide = "right",
            portraitMode = "2d",
            portraitOverlayOpacity = 25,
            portraitOverlayOffsetZ = 0,
            healthBarOpacity = 90,
            powerBarOpacity = 100,
            onlyPlayerDebuffs = true,
            debuffAnchor = "bottomleft",
            debuffGrowth = "auto",
            maxDebuffs = 10,
            showBuffs = false,
            buffAnchor = "topleft",
            buffGrowth = "auto",
            maxBuffs = 4,
            buffSize = 22,
            buffOffsetX = 0,
            buffOffsetY = 0,
            debuffSize = 22,
            debuffOffsetX = 0,
            debuffOffsetY = 0,
            buffShowCooldownText = false,
            buffCooldownTextSize = 10,
            buffCooldownTextColor = {r=1, g=1, b=1},
            buffStackTextColor = {r=1, g=1, b=1},
            debuffShowCooldownText = false,
            debuffCooldownTextSize = 10,
            debuffCooldownTextColor = {r=1, g=1, b=1},
            debuffStackTextColor = {r=1, g=1, b=1},
            simpleDebuffShowCooldownText = false,
            simpleDebuffCooldownTextSize = 14,
            simpleDebuffs = "left",  -- "none"/"left"/"right": simple display forces that-side anchor + frame-height-matched debuff size (legacy boolean true=left / false=none honored at read time)
            simpleBuffs = "none",  -- "none"/"left"/"right": simple BUFF display (mirrors simpleDebuffs but defaults off)
            auraBorderTexture = "solid",
            auraBorderSize = 1,
            auraBorderR = 0, auraBorderG = 0, auraBorderB = 0, auraBorderA = 1,
            auraBorderBehind = false,
            auraBorderBehindUnitFrame = false,
            simpleBuffShowCooldownText = false,
            simpleBuffCooldownTextSize = 14,
            buffSpacing = 1,
            debuffSpacing = 1,
            simpleBuffSpacing = 1,
            simpleDebuffSpacing = 1,
            textSize = 12,
            extraTextContent = "none",
            extraTextSize = 12,
            extraTextClassColor = false,
            extraTextColorR = 1, extraTextColorG = 1, extraTextColorB = 1,
            extraTextX = 0, extraTextY = 0,
            extraTextAlign = "left",
            leftTextContent = "name",
            leftTextClassColor = false,
            leftTextColorR = 1, leftTextColorG = 1, leftTextColorB = 1,
            leftTextX = 0, leftTextY = 0,
            rightTextContent = "perhp",
            rightTextClassColor = false,
            rightTextColorR = 1, rightTextColorG = 1, rightTextColorB = 1,
            rightTextX = 0, rightTextY = 0,
            centerTextContent = "none",
            centerTextClassColor = false,
            centerTextColorR = 1, centerTextColorG = 1, centerTextColorB = 1,
            centerTextX = 0, centerTextY = 0,
            -- Boss Frames DISPLAY "Border Style": "Inherit (Main Frames)" (false)
            -- wears the mini frame donor's border, as always; any other pick sets
            -- true and the border keys below paint every boss frame
            -- (ns.UF_BossBorderSettings).
            borderCustom = false,
            borderSize = 1,
            borderColor = { r = 0, g = 0, b = 0 },
            borderGradientEnabled = false,
            borderGradientDir = "HORIZONTAL",
            borderGradientColor = ns.UF_BorderGradientDefault,
            borderTexture = "solid",
            highlightColor = { r = 1, g = 1, b = 1 },
            -- Boss Hover / Target border recolor (mirrors Raid Frames "Hover
            -- Borders"): recolors the existing border; hover beats target.
            bossHoverBorderEnabled = false,
            bossHoverBorderColor = { r = 1, g = 1, b = 1 },
            bossHoverBorderAlpha = 1,
            bossTargetBorderEnabled = false,
            bossTargetBorderColor = { r = 1, g = 1, b = 1 },
            bossTargetBorderAlpha = 1,
            raidMarkerEnabled = true,
            raidMarkerSize = 28,
            raidMarkerAlign = "left",
            raidMarkerX = 0,
            raidMarkerY = 0,
            bossStackDirection = "down",
            healthReverseFill = false,
            healthVerticalFill = false,
            smoothBars = false,
            smoothPowerBars = false,
        },
        enabledFrames = {
            player = true,
            target = true,
            focus = true,
            pet = true,
            targettarget = true,
            focustarget = false,
            boss = true,
        },
        -- Per-unit frame source: "eui" (skinned), "blizzard" (leave Blizzard's frame), or
        -- "hidden". Resolved via ns.GetUnitFrameSource, which also honors legacy enabledFrames=false => "hidden".
        frameSource = {},
        -- Stock styles (Global Settings > Style): Blizzard's current unit
        -- frame art or the classic frames, portrait masks and bar placement on
        -- our own frames with every EUI feature intact. Default OFF;
        -- reload-gated; the Classic flag wins when both are set.
        useBlizzardStyle = false,
        useClassicStyle = false,
        positions = {
            player = { point = "CENTER", relPoint = "CENTER", x = -317, y = -193.5 },
            target = { point = "CENTER", relPoint = "CENTER", x = 317, y = -201 },
            focus = { point = "CENTER", relPoint = "CENTER", x = 0, y = -285 },
            pet = { point = "CENTER", relPoint = "CENTER", x = -300, y = -260 },
            targettarget = { point = "CENTER", relPoint = "CENTER", x = 383, y = -152.5 },
            focustarget = { point = "CENTER", relPoint = "CENTER", x = 50, y = -261 },
            boss = { point = "CENTER", relPoint = "CENTER", x = 661, y = 251 },
            classPower = { point = "CENTER", relPoint = "CENTER", x = 0, y = -220 },
        },
        bossSpacing = 80,

        -- Player dispel overlay (player frame only; keys mirror Raid Frames)
        dispelOverlay        = "none",   -- "none", "fill", "full", "gradient", "gradient_sharp", "gradient_reverse"
        dispelOverlayOpacity = 100,
        dispelOverlayByMe    = false,    -- only debuffs the player can dispel (engine filter token)
        dispelCustomBorder   = false,    -- Color Custom Borders: the frame border copied in the dispel type color
        showDispelIcons      = false,    -- Type Icon Position: the type's icon on a health bar corner
        dispelIconPosition   = "right",
        dispelIconSize       = 16,
        dispelIconGrowth     = "none",   -- "none" stacks the type icons; up/down/left/right flows them
        dispelIconOffsetX    = 0,
        dispelIconOffsetY    = 0,
        dispelColorMagic   = { r = 0.349, g = 0.475, b = 1.0 },
        dispelColorCurse   = { r = 0.636, g = 0.0,   b = 0.64 },
        dispelColorDisease = { r = 0.671, g = 0.384, b = 0.098 },
        dispelColorPoison  = { r = 0.0,   g = 0.706, b = 0.286 },
        dispelColorBleed   = { r = 0.75,  g = 0.15,  b = 0.15 },
    }
}
local frames = {}
local SpecHasClassPower  -- forward declaration; defined after CLASS_POWER_TYPES

local CASTBAR_COLOR = { r = 0.114, g = 0.655, b = 0.514 }
local function GetCastbarColor()
    if db and db.profile and db.profile.castbarColor then
        return db.profile.castbarColor
    end
    return CASTBAR_COLOR
end

-- Bar gradients paint through EllesmereUI.Gradient. The bar's own color pass
-- writes its flat color right before PostUpdateColor calls this (on color
-- events, and on every tick of a color that follows health), so it always paints.
local function ApplyBarGradient(ft, dir, br, bg, bb, ba, er, eg, eb, ea)
    EllesmereUI.Gradient.Repaint(ft, dir, br, bg, bb, ba, er, eg, eb, ea)
end

-- The end color of a gradient whose End mode (<x>GradientEndMode: "class",
-- "power" or "accent") is set: the picked end color r, g, b resolved through
-- EllesmereUI.GradientEndColor with the shown unit's own class and power
-- tokens. unit: the unit token the element shows (nil: the player; false: a
-- unit with neither, as a boss preview). unitKey "pet" takes its owner's class,
-- as the pet's Class Colored modes do. A unit with no class of its own (an NPC)
-- passes false, so "class" keeps the picked color there; a secret token goes to
-- the resolver, which keeps the picked color too (SetGradient refuses secrets).
-- The power token is the string key, recovered from the plain integer type
-- when the string is withheld, the player's Power Type override first. Called
-- only while a mode is set: the unset paint never reaches it.
do
    local function ClassToken(unit)
        if unit == nil or unit == "player" then return nil end
        if unit == false then return false end
        if not (UnitIsPlayer(unit) or (UnitInPartyIsAI and UnitInPartyIsAI(unit))) then return false end
        local _, token = UnitClass(unit)
        if issecretvalue(token) then return token end
        return token or false
    end
    -- stash: the power bar's own token from its paint pass (element._euiPTok),
    -- which saves the UnitPowerType call; the player's override still wins.
    local function PowerToken(unit, stash)
        if unit == false then return false end
        unit = unit or "player"
        local keys = EllesmereUI.POWER_ENUM_TO_KEY
        if unit == "player" and EllesmereUI.GetPlayerPowerOverride then
            local override = EllesmereUI.GetPlayerPowerOverride()
            local key = override ~= nil and keys[override]
            if key then return key end
        end
        if stash and EllesmereUI.GetPowerColor(stash) then return stash end
        local pType, token = UnitPowerType(unit)
        if not issecretvalue(token) and token and EllesmereUI.GetPowerColor(token) then return token end
        if not issecretvalue(pType) then
            local key = pType and keys[pType]
            if key then return key end
        end
        return false
    end
    function ns.UF_GradientEndRGB(mode, unit, unitKey, r, g, b, ptok)
        local classToken, powerToken
        if mode == "class" then
            classToken = ClassToken(unitKey == "pet" and "player" or unit)
        elseif mode == "power" then
            powerToken = PowerToken(unit, ptok)
        end
        local er, eg, eb = EllesmereUI.GradientEndColor(mode, classToken, powerToken, r, g, b)
        return er, eg, eb
    end
end

-- A health bar background (a solid color texture): from its color to the
-- unit's background Gradient color while bgGradientEnabled is on (bgGradientDir
-- / bgGradientColor, off by default), else its color flat. Opacity stays the
-- texture's own (Background opacity, SetAlpha), but a Gradient's ends replace
-- that alpha, so they carry it (bgTex._euiBgA, ns.UF_AlphaHealthBg). Every writer of the
-- background's color goes through here or EllesmereUI.Gradient.Solid. unit /
-- unitKey: the unit the frame shows, read only while bgGradientEndMode is set
-- (the end color follows that unit's class: ns.UF_GradientEndRGB).
-- The plain color is recorded for the Health Bar Overlay cover only on a
-- background its cover linked (bgTex._ufCoverHealth, set by
-- UF_SetHealthPortraitCover): every other background pays one field read.
local function PaintHealthBg(bgTex, s, r, g, b, unit, unitKey)
    local health = bgTex and bgTex._ufCoverHealth
    if s and s.bgGradientEnabled then
        local gc = s.bgGradientColor
        local dir = s.bgGradientDir or "HORIZONTAL"
        local er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
        local endMode = s.bgGradientEndMode
        if endMode then er, eg, eb = ns.UF_GradientEndRGB(endMode, unit, unitKey, er, eg, eb) end
        local a = bgTex._euiBgA or 1
        EllesmereUI.Gradient.Solid(bgTex, dir, r, g, b, a, er, eg, eb, a)
        bgTex._euiBgGrad = true
        -- Textured Background: the swapped paint (PaintHealth) tints the texture
        -- layer over the background, and Solid's white left it white: the layer
        -- takes the Gradient too.
        local layer = rawget(bgTex, "SetColorTexture") and bgTex._euiBgTex
        if layer then EllesmereUI.Gradient.Repaint(layer, dir, r, g, b, a, er, eg, eb, a) end
        if health then
            if not issecretvalue(r) then
                health._bgR, health._bgG, health._bgB, health._bgTexA = r, g, b, 1
                health._bgGradDir, health._bgGradER, health._bgGradEG, health._bgGradEB = dir, er, eg, eb
            end
            if health._portraitCover._active then
                ns.UF_SyncPortraitCoverPaint(health)
            end
        end
    else
        EllesmereUI.Gradient.Solid(bgTex, nil, r, g, b, 1)
        -- The first flat paint after a Gradient: its alpha went with the ends.
        if bgTex._euiBgGrad then
            bgTex._euiBgGrad = nil
            bgTex:SetAlpha(bgTex._euiBgA or 1)
        end
        if health then
            if not issecretvalue(r) then
                health._bgR, health._bgG, health._bgB, health._bgTexA = r, g, b, 1
                health._bgGradDir = nil
            end
            if health._portraitCover._active then
                ns.UF_SyncPortraitCoverPaint(health)
            end
        end
    end
end
ns.UF_PaintHealthBg = PaintHealthBg

local SOLID_BACKDROP = { bgFile = "Interface\\Buttons\\WHITE8X8" }

-- Routes through shared EllesmereUI.GetFontPath("unitFrames"), which already handles
-- glyph-restricted locales (CJK/Cyrillic): keeps a SharedMedia font if it can render the
-- locale's glyphs, else falls back to the system font. Do NOT re-decide locale fallback
-- locally or locale clients could never use a custom font here.
local cachedFontPath = (EllesmereUI.GetFontPath("unitFrames"))
    or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
local cachedFontPaths = {}  -- per-unit font cache
local function ResolveFontPath(unitKey)
    local gPath = EllesmereUI.GetFontPath("unitFrames")
        or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    cachedFontPath = gPath
    for _, uKey in ipairs({"player", "target", "focus", "boss", "pet", "targettarget", "focustarget"}) do
        cachedFontPaths[uKey] = gPath
    end
end

local function GetSelectedFont(unitKey)
    if unitKey and cachedFontPaths[unitKey] then
        return cachedFontPaths[unitKey]
    end
    return cachedFontPath
end

-- The frames' texts can show other players' names, so they take the module
-- font as a font family: the font draws the letters it has and the client's
-- own faces draw Cyrillic, Korean and Chinese. A plain SetFont would pin a
-- string's face for good, so every font write to these strings goes through
-- here (or ApplyModuleFontFamily).
local function SetFSFont(fs, size, flags)
  EllesmereUI.ApplyModuleFontFamily(fs, GetSelectedFont(), size or 12, "unitFrames", flags)
end

-- Shared cast-bar text anchoring (mirrors the nameplate cast text system). Three
-- elements (spell name, spell target, duration), each on a side. The duration
-- reserves a fixed width slot on its side; a non-center element sharing that side
-- shifts inward by it. Center elements anchor to bar center and never shift.
--   side    : "left" | "right" | "center"
--   pushed  : true when the duration occupies this same side and this element moves inward
--   reserve : duration reserved width (only consumed when pushed)
--   isTimer : the duration uses slightly tighter base insets than text
-- Returns: point (anchor), xOff (base, before the user X offset), justify
function ns.GetCastTextAnchor(side, pushed, reserve, isTimer)
    if side == "center" then
        return "CENTER", 0, "CENTER"
    elseif side == "left" then
        local base = isTimer and 3 or 5
        if pushed then base = base + reserve end
        return "LEFT", base, "LEFT"
    else -- "right"
        local base = -3
        if pushed then base = base - reserve end
        return "RIGHT", base, "RIGHT"
    end
end

-- WoW does not re-layout a FontString when only SetJustifyH changes; clearing then
-- re-setting the text forces it (must be a real change -- identical text is deduped).
-- GetText may return a secret (cast name/target); SetText accepts secrets untouched.
function ns.ReflowFontString(fs)
    if not fs then return end
    local t = fs:GetText()
    fs:SetText("")
    fs:SetText(t or "")
end

-- Disable WoW's automatic pixel snapping on a texture (prevents sub-pixel jitter)
local function UnsnapTex(tex)
    local PP = EllesmereUI and EllesmereUI.PP
    if PP then PP.DisablePixelSnap(tex)
    elseif tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0) end
end

-- Health bar texture overlay lookup
local healthBarTextures, healthBarTextureNames, healthBarTextureOrder =
    EllesmereUI.BuildBarTextureTables(true)
ns.healthBarTextures = healthBarTextures
ns.healthBarTextureOrder = healthBarTextureOrder
ns.healthBarTextureNames = healthBarTextureNames

-- Map a unit ID ("player", "boss1", "targettarget", ...) to its db.profile key.
local function UnitToSettingsKey(unit)
    if not unit then return nil end
    if unit:match("^boss%d$") then return "boss" end
    if unit == "pet" then return "pet" end
    if db.profile[unit] then return unit end
    return nil
end

local function ApplyHealthBarTexture(health, unitKey, texKeyOverride)
    if not health then return end
    local texKey = texKeyOverride
    if not texKey then
        local s = unitKey and db.profile[unitKey]
        texKey = (s and s.healthBarTexture) or db.profile.healthBarTexture or "none"
    end
    local path   = EllesmereUI.ResolveTexturePath(healthBarTextures, texKey, "Interface\\Buttons\\WHITE8x8")
    health:SetStatusBarTexture(path)
    health._euiFillTexPath = path
    local hFill = health:GetStatusBarTexture()
    if hFill then UnsnapTex(hFill) end
    -- The swap replaced the fill object; re-derive rotation for the bar's axis.
    ns.ApplyFillRotation(health)
    if health._portraitVeil and health._portraitVeil._active then
        ns.UF_SyncPortraitVeil(health)
    end

    -- Power bar: same texture. Walk up from health to find the oUF frame
    -- (health may be parented to a clip container, not the oUF frame directly).
    local frame = health:GetParent()
    if frame and not frame.Power and frame:GetParent() then
        frame = frame:GetParent()
    end
    local power = frame and frame.Power
    if power then
        if path then
            power:SetStatusBarTexture(path)
        else
            power:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
        end
        local pFill = power:GetStatusBarTexture()
        if pFill then UnsnapTex(pFill) end
    end
    -- Textured Background (does nothing for a frame that never turned it on).
    ns.UF_TexBgApply(health, unitKey, texKey, power)
    -- Blizzard Style: the swaps above replaced the fill objects, so the stock
    -- masks are seated again on the new fills. The textures themselves stay
    -- the user's choice, so every color renders exactly as picked.
    if frame and frame.Health == health and ns.UF_Blizz() then ns.UF_ApplyBlizzBarArt(frame) end
end

-- Resolve a unit's effective health bar texture KEY. Main frames use their own key
-- (falling back to the global default); mini frames (pet, ToT, focus target, boss)
-- inherit their donor frame's texture (ns.GetMiniDonorSettings) unless their own key is
-- non-nil/non-"inherit". Shared by the live frames and the options preview to match.
ns.ResolveHealthBarTextureKey = function(ownSettings, donorSettings)
    local own = ownSettings and ownSettings.healthBarTexture
    if own and own ~= "inherit" then return own end
    if donorSettings then
        local d = donorSettings.healthBarTexture
        if d and d ~= "inherit" then return d end
    end
    return db.profile.healthBarTexture or "none"
end

-------------------------------------------------------------------------------
--  Textured Background (per-frame textureBg, profile castTextureBg; unset = off).
--  While on, our own background textures swap SetColorTexture (and on health
--  SetAlpha) for versions that draw the bar texture tinted by the color each
--  paint passes, so these backgrounds are painted ONLY through those two methods
--  (SetTexture / SetAtlas would go around it). Health's bg hugs the fill edge,
--  where a texture would stretch, so a fixed full-size layer over it carries the
--  texture, shown only while the fill is opaque. Colors are forwarded, never
--  read: the class background can be secret.
-------------------------------------------------------------------------------
do
    local TexM  -- the stock methods, captured from the first background swapped
    local MINI = { targettarget = true, focustarget = true, pet = true, boss = true }

    -- A mini frame follows its donor while its Bar Texture is Inherit.
    function ns.UF_TexBgOn(unitKey)
        local s = unitKey and db.profile[unitKey]
        if not s then return false end
        local own = s.healthBarTexture
        if MINI[unitKey] and (own == nil or own == "inherit") then
            local d = ns.GetMiniDonorSettings(unitKey)
            return (d and d.textureBg) == true
        end
        return s.textureBg == true
    end

    -- Unset per-frame choices keep the profile's existing Dark Mode setting.
    function ns.UF_DarkThemeOn(s)
        if s and s.darkTheme ~= nil then return s.darkTheme end
        return (db and db.profile and db.profile.darkTheme) or false
    end

    -- The health fill is opaque: Dark Mode Fill in Dark Mode, else Fill Opacity.
    function ns.UF_HealthOpaque(s)
        if ns.UF_DarkThemeOn(s) then
            local _, _, _, fa = EllesmereUI.GetDarkModeFill()
            return fa >= 1
        end
        return ((s and s.healthBarOpacity) or 90) >= 100
    end

    -- The health and power backgrounds' texture paths (nil = flat), shared with the
    -- options preview: health while its fill is opaque, power while its fill is 100.
    function ns.UF_TexBgPaths(unitKey, s, texKey)
        local path = s and ns.UF_TexBgOn(unitKey)
            and EllesmereUI.ResolveTexturePath(healthBarTextures, texKey or "none", nil)
        if not path then return nil, nil end
        return ns.UF_HealthOpaque(s) and path or nil, ((s.powerBarOpacity or 100) >= 100) and path or nil
    end

    -- The cast bar background's path (nil = flat): never over Blizzard's cast art.
    function ns.UF_TexBgCastPath(s, texKey, blizz)
        local p = db.profile
        if blizz or not (s and p.castTextureBg) then return nil end
        local own = p.castBarTexture
        if own and own ~= "inherit" then texKey = own end
        if texKey == "blizzard" or (s.castFillOpacity or 100) < 100 then return nil end
        return EllesmereUI.ResolveTexturePath(healthBarTextures, texKey or "none", nil)
    end

    local function PaintTinted(self, r, g, b, a) self:SetVertexColor(r, g, b, a) end
    -- A texture has one alpha, so the layer's is the color's (Dark Mode's background
    -- opacity) times the Background opacity, written by both. Below 1 the layer alone
    -- shows the background, the flat color under it clear; a solid one keeps that color
    -- behind it, as some bar textures are partly see-through.
    local function PaintHealth(self, r, g, b, a)
        self._euiBgCA = a or 1
        local layerA = self._euiBgCA * (self._euiBgA or 1)
        TexM.SetColorTexture(self, r, g, b, layerA >= 1 and 1 or 0)
        self._euiBgTex:SetVertexColor(r, g, b, layerA)
    end
    local function AlphaHealth(self, a)
        TexM.SetAlpha(self, a)
        self._euiBgTex:SetAlpha(a * (self._euiBgCA or 1))
    end

    -- Swap a background to the texture at path, tinted by its paints; nil puts the
    -- flat color back at the next paint. Also the Forever form bar's.
    function ns.UF_TexBgTint(bg, path)
        if path then
            TexM = TexM or { SetColorTexture = bg.SetColorTexture, SetAlpha = bg.SetAlpha }
            if bg._euiTexPath ~= path then
                bg:SetTexture(path)
                bg._euiTexPath = path
            end
            bg.SetColorTexture = PaintTinted
        elseif bg._euiTexPath then
            bg._euiTexPath = nil
            bg.SetColorTexture = nil
            bg:SetVertexColor(1, 1, 1, 1)
        end
    end

    -- One paint of a background that is never swapped (the options preview).
    function ns.UF_TexBgPaint(tex, path, r, g, b, a)
        if path then
            tex:SetTexture(path)
            tex:SetVertexColor(r, g, b, a)
            tex._euiTexPath = path
        else
            if tex._euiTexPath then
                tex._euiTexPath = nil
                tex:SetVertexColor(1, 1, 1, 1)
            end
            tex:SetColorTexture(r, g, b, a)
        end
    end

    -- The full-size health layer (built once), turned with a vertical fill as the
    -- fill is (ns.ApplyFillRotation); also the options preview's.
    function ns.UF_TexBgLayer(health, path, vertical)
        local layer = health._euiBgTex
        if not layer then
            layer = health:CreateTexture(nil, "BACKGROUND", nil, 2)
            layer:SetAllPoints(health)
            health._euiBgTex = layer
        end
        if layer._euiPath ~= path then
            layer:SetTexture(path)
            layer._euiPath = path
        end
        if vertical then layer:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1) else layer:SetTexCoord(0, 1, 0, 1) end
        layer:Show()
        return layer
    end

    local function SetHealthLayer(health, s, path)
        local bg = health.bg
        if not bg then return end
        if path then
            TexM = TexM or { SetColorTexture = bg.SetColorTexture, SetAlpha = bg.SetAlpha }
            local fill = health:GetStatusBarTexture()
            local tiled = fill and (fill:GetHorizTile() or fill:GetVertTile())
            local vert = s.healthVerticalFill and not ns.UF_Blizz() and not tiled
            local layer = ns.UF_TexBgLayer(health, path, vert)
            health._euiBgTexPath = path
            health._euiBgTexVert = vert
            bg._euiBgTex = layer
            bg.SetColorTexture, bg.SetAlpha = PaintHealth, AlphaHealth
            layer:SetAlpha(bg:GetAlpha())
            if health._portraitCover and health._portraitCover._active then
                layer:Hide()
                ns.UF_SyncPortraitCoverPaint(health)
            end
        elseif bg.SetAlpha == AlphaHealth then
            bg.SetColorTexture, bg.SetAlpha = nil, nil
            health._euiBgTexPath = nil
            health._euiBgTexVert = nil
            health._euiBgTex:Hide()
            if health._portraitCover and health._portraitCover._active then
                ns.UF_SyncPortraitCoverPaint(health)
            end
        end
    end

    -- From ApplyHealthBarTexture (health and power share the frame's texture) and
    -- the Dark Mode refresher below (Dark Mode Fill decides the health rule there).
    function ns.UF_TexBgApply(health, unitKey, texKey, power)
        if not ns.UF_TexBgOn(unitKey) and not health._euiTexBgSeen then return end
        health._euiTexBgSeen, health._euiTexBgUnit, health._euiTexBgKey = true, unitKey, texKey
        local s = db.profile[unitKey]
        local hPath, pPath = ns.UF_TexBgPaths(unitKey, s, texKey)
        SetHealthLayer(health, s, hPath)
        if power and power.bg then ns.UF_TexBgTint(power.bg, pPath) end
    end

    -- From ns.ApplyCastBarTexture, before it applies the fill.
    function ns.UF_TexBgCast(castbar, texKey)
        local host = castbar:GetParent()
        local bg = host and host._bgTex
        if not bg or (not db.profile.castTextureBg and not bg._euiTexPath) then return end
        local owner = castbar.__owner
        local key = owner and UnitToSettingsKey(owner._euiUnit)
        local s = key and db.profile[key]
        ns.UF_TexBgTint(bg, ns.UF_TexBgCastPath(s, texKey, castbar._blizzCast))
        -- Repaint now: the reload paints this bg before the textures are applied.
        if s and not castbar._blizzCast then
            local c = s.castBgColor
            bg:SetColorTexture(c and c.r or 0, c and c.g or 0, c and c.b or 0, s.castBgAlpha or 0.5)
        end
    end
end

-- Cast bars reuse the unit's health bar texture: the base fill and the cast tint over
-- it (the whole bar, masked to the fill) take it; the shielded tint keeps WHITE8X8
-- (below). On ns to avoid the Lua 200-local cap.
ns.ApplyCastBarTexture = function(castbar, texKey)
    if not castbar then return end
    ns.UF_TexBgCast(castbar, texKey)
    -- Blizzard Style: the stock cast fill art stays (set by the post-pass).
    if castbar._blizzCast then
        ns.UF_SetBlizzCastFill(castbar, castbar.channeling and "channel" or "cast")
        return
    end
    -- A cast bar texture of its own (the Textures page row) overrides the
    -- health bar's; "inherit" follows the health bar as before.
    local own = db.profile.castBarTexture
    if own and own ~= "inherit" then texKey = own end
    if texKey == "blizzard" then
        -- The "Blizzard" fill: the vanilla cast bar's own texture (the same
        -- entry the Resource Bars cast bar offers), tinted by the bar's
        -- colors like any file; the cast tint rides the same art.
        castbar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        local fill = castbar:GetStatusBarTexture()
        if fill then
            fill:SetAtlas("UI-CastingBar-Fill", true)
            fill:SetHorizTile(false)
            UnsnapTex(fill)
        end
        if castbar.castTintLayer then castbar.castTintLayer:SetAtlas("UI-CastingBar-Fill", true) end
        return
    end
    local path = EllesmereUI.ResolveTexturePath(healthBarTextures, texKey or "none", "Interface\\Buttons\\WHITE8X8")
    castbar:SetStatusBarTexture(path)
    local fill = castbar:GetStatusBarTexture()
    if fill then
        fill:SetHorizTile(false)
        UnsnapTex(fill)
    end
    if castbar.castTintLayer then castbar.castTintLayer:SetTexture(path) end
    -- The shield tint keeps its creation WHITE8X8: 12.1 renders the loose
    -- statusbar art BLANK on plain overlay textures (negative synthetic
    -- fileID, healthy alpha/rect/shown readbacks -- measured in-game
    -- 2026-08-12, the invisible-interrupt-shield report), so re-pointing it
    -- at the art killed the shield entirely. Only Blizzard Style still shows
    -- that wash; elsewhere ApplyUnitFrameCastColor folds the uninterruptible
    -- color into the textured tint layer and base fill instead.
end

-- Cast bar Fill Opacity (player/target/focus). Below 100 the active-cast tint layer
-- turns translucent via castbar._fillOp (consumed by PostCastStart and the shielded-tint
-- toggle), and the bg texture re-anchors to cover ONLY the empty portion (reverse-fill
-- aware) so the world shows through the fill instead of the bg. The base StatusBar fill
-- under the tint goes to alpha 0 at the SetStatusBarColor call sites so it can't bleed
-- through. Inert at 100 unless previously applied (_fillOpApplied). Value-blind
-- (relational anchors + plain alphas only), so secret cast states render identically.
-- castbar._castTintOn mirrors "the last alpha we wrote to castTintLayer was
-- above zero". It exists because castTintLayer:GetAlpha() cannot be trusted to
-- return a plain number: this castbar's tint layer and base fill take colors
-- folded from the SECRET notInterruptible flag (and Blizzard Style drives the
-- shield's alpha from it), and once secrecy is in a castbar's render state an
-- alpha read comes back secret. Comparing that
-- inside our own (tainted) execution throws "attempt to compare a secret number
-- value", which aborts the whole styling pass mid-way and leaves the cast bar
-- unanchored at screen centre. We write every one of these alphas ourselves, so
-- owning the state costs one boolean and removes the comparison entirely.
ns.ApplyCastFillOpacity = function(castbar, settings)
    local op = (settings and settings.castFillOpacity) or 100
    local bgHost = castbar:GetParent()
    local bgTex = bgHost and bgHost._bgTex
    if op >= 100 then
        if castbar._fillOpApplied then
            castbar._fillOpApplied = nil
            castbar._fillOp = nil
            if bgTex then
                bgTex:ClearAllPoints()
                if castbar._blizzCast then
                    -- Stock styles: the background spans the bar, not the icon slot.
                    bgTex:SetPoint("TOPLEFT", castbar, "TOPLEFT", -1, 1)
                    bgTex:SetPoint("BOTTOMRIGHT", castbar, "BOTTOMRIGHT", 1, -1)
                else
                    bgTex:SetAllPoints(bgHost)
                end
            end
            -- Mid-cast restore: the tint's active/idle state comes from our own
            -- flag, never from reading the widget back (see _castTintOn).
            if castbar.castTintLayer and castbar._castTintOn then
                castbar.castTintLayer:SetAlpha(1)
            end
        end
        return
    end
    castbar._fillOpApplied = true
    castbar._fillOp = op / 100
    local tex = castbar:GetStatusBarTexture()
    if bgTex and tex then
        local edge = castbar._blizzCast and castbar or bgHost
        bgTex:ClearAllPoints()
        if castbar.GetReverseFill and castbar:GetReverseFill() then
            bgTex:SetPoint("TOPLEFT", edge, "TOPLEFT", 0, 0)
            bgTex:SetPoint("BOTTOMRIGHT", tex, "BOTTOMLEFT", 0, 0)
        else
            bgTex:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
            bgTex:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", 0, 0)
        end
    end
    -- Mid-cast application: retune the tint if it is currently active.
    if castbar.castTintLayer and castbar._castTintOn then
        castbar.castTintLayer:SetAlpha(op / 100)
    end
end

-------------------------------------------------------------------------------
--  Health Bar Portrait Cover & Veil (3D Health Bar Overlay)
--
--  PlayerModel ignores MaskTexture, SetClipsChildren, and fractional SetAlpha
--  on character meshes. Lazily created veil (frame + 5, anchored to fillTex)
--  and missing-health cover (frame + 6, anchored to the empty side of fillTex)
--  blend and clip the 3D portrait as health moves, without reading health values.
-------------------------------------------------------------------------------
do
    local COVER_DEF_R, COVER_DEF_G, COVER_DEF_B = 0x11/255, 0x11/255, 0x11/255

    function ns.UF_AnchorPortraitCover(health)
        local cover = health and health._portraitCover
        if not (cover and cover._active) then return end
        local tex = health.GetStatusBarTexture and health:GetStatusBarTexture()
        if not tex then return end
        local reversed = health.GetReverseFill and health:GetReverseFill()
        local vert = health.GetOrientation and health:GetOrientation() == "VERTICAL"
        local aKey = (vert and "V" or "H") .. (reversed and "R" or "N")
        if cover._anchorTex == tex and cover._anchorKey == aKey then
            local veil = health._portraitVeil
            if veil and veil._active and veil._anchorTex ~= tex then
                veil._anchorTex = tex
                veil:ClearAllPoints()
                veil:SetAllPoints(tex)
            end
            return
        end
        cover._anchorTex = tex
        cover._anchorKey = aKey
        cover:ClearAllPoints()
        if vert then
            if reversed then
                cover:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, 0)
                cover:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
            else
                cover:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
                cover:SetPoint("BOTTOMRIGHT", tex, "TOPRIGHT", 0, 0)
            end
        elseif reversed then
            cover:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
            cover:SetPoint("BOTTOMRIGHT", tex, "BOTTOMLEFT", 0, 0)
        else
            cover:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
            cover:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
        end
        local veil = health._portraitVeil
        if veil and veil._active then
            veil._anchorTex = tex
            veil:ClearAllPoints()
            veil:SetAllPoints(tex)
            ns.UF_SyncPortraitVeil(health)
        end
    end

    -- Fill Opacity split between the veil and the fill under it (the parent's,
    -- shared with Raid & Party Frames); baked = a Gradient carries the alpha in
    -- its endpoints. Read by the live veil and the options preview.
    ns.UF_PortraitVeilSplit = EllesmereUI.PortraitVeilSplit

    -- 2D health-bar veil drawn above the 3D model over the filled portion
    -- (alpha from UF_PortraitVeilSplit) so the face blends into the bar fill.
    function ns.UF_SyncPortraitVeil(health, r, g, b)
        local veil = health and health._portraitVeil
        if not (veil and veil._active) then return end
        local fill = health.GetStatusBarTexture and health:GetStatusBarTexture()
        local vtex = veil._tex
        if not (fill and vtex) then return end
        if veil._anchorTex ~= fill then
            veil._anchorTex = fill
            veil:ClearAllPoints()
            veil:SetAllPoints(fill)
        end
        local path = health._euiFillTexPath or (fill.GetTexture and fill:GetTexture()) or "Interface\\Buttons\\WHITE8X8"
        if vtex._euiPath ~= path then
            vtex:SetTexture(path)
            vtex._euiPath = path
            UnsnapTex(vtex)
        end
        local vert = health.GetOrientation and health:GetOrientation() == "VERTICAL"
        local tiled = (fill.GetHorizTile and fill:GetHorizTile()) or (fill.GetVertTile and fill:GetVertTile())
        vtex:SetHorizTile(fill.GetHorizTile and fill:GetHorizTile() or false)
        vtex:SetVertTile(fill.GetVertTile and fill:GetVertTile() or false)
        if vert and not tiled then
            vtex:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
        else
            vtex:SetTexCoord(0, 1, 0, 1)
        end
        if r == nil then
            r, g, b = health:GetStatusBarColor()
            -- 12.2 CHANGE [a color read back from a bar carries no capability]: a
            -- secret one is the color the hook below last handed the veil, or
            -- before its first, the Health Color mode's own (asked for again).
            if EllesmereUI.IS_122 == true and issecretvalue(r) then
                r, g, b = veil._r, veil._g, veil._b
                if type(r) == "nil" then
                    local owner, uKey = health:GetParent(), health._euiUnitKey
                    local ok, dr, dg, db3 = ns.UF_DynamicHealthColor(owner and owner._euiUnit, uKey and db.profile[uKey])
                    if ok then r, g, b = dr, dg, db3 end
                end
            end
        end
        if type(r) ~= "nil" then
            vtex:SetVertexColor(r, g, b, 1)
        end
        -- The fill's Gradient as last painted (UF_SyncPortraitVeilGradient):
        -- the settings pass seats the overlay after the color repaint, so the
        -- flat write above must not stand in for it.
        if veil._gOn then
            ApplyBarGradient(vtex, veil._gDir, veil._g1r, veil._g1g, veil._g1b, 1,
                veil._g2r, veil._g2g, veil._g2b, 1)
        end
        -- Fill Opacity splits between veil and fill so bar areas outside the
        -- face keep exactly the Fill Opacity at any Overlay Opacity.
        local v, f = ns.UF_PortraitVeilSplit(health._euiFillA or 1, veil._opacity or 0.25, health._euiFillBaked)
        veil:SetAlpha(v)
        fill:SetAlpha(f)
    end

    -- Every health Fill Opacity write; baked = the Gradient carries the alpha
    -- in its endpoints (region alpha 1). The overlay veil reapplies the split.
    function ns.UF_SetHealthFillAlpha(health, a, baked)
        health._euiFillA, health._euiFillBaked = a, baked
        local veil = health._portraitVeil
        if veil and veil._active then return ns.UF_SyncPortraitVeil(health) end
        local fill = health:GetStatusBarTexture()
        if fill then fill:SetAlpha(baked and 1 or a) end
    end

    function ns.UF_SyncPortraitVeilGradient(health, dir, r1, g1, b1, r2, g2, b2)
        local veil = health and health._portraitVeil
        if not (veil and veil._active and veil._tex) then return end
        veil._gOn, veil._gDir = true, dir
        veil._g1r, veil._g1g, veil._g1b = r1, g1, b1
        veil._g2r, veil._g2g, veil._g2b = r2, g2, b2
        ApplyBarGradient(veil._tex, dir, r1, g1, b1, 1, r2, g2, b2, 1)
    end

    -- Repaints only when an input moved (the cover's own memo): with Dynamic
    -- Health Color PaintHealthBg reaches here on every health tick.
    function ns.UF_SyncPortraitCoverPaint(health)
        local cover = health and health._portraitCover
        if not (cover and cover._active) then return end
        local r = health._bgR or COVER_DEF_R
        local g = health._bgG or COVER_DEF_G
        local b = health._bgB or COVER_DEF_B
        local ta = health._bgTexA or 1
        local regA = health._bgRegA or 1
        local path = health._euiBgTexPath
        local vert = health._euiBgTexVert and true or false
        local dir = health._bgGradDir
        local er, eg, eb
        if dir then er, eg, eb = health._bgGradER, health._bgGradEG, health._bgGradEB end
        if cover._mOk and cover._mR == r and cover._mG == g and cover._mB == b
            and cover._mTA == ta and cover._mRA == regA and cover._mPath == path
            and cover._mVert == vert and cover._mDir == dir
            and cover._mER == er and cover._mEG == eg and cover._mEB == eb then
            return
        end
        cover._mOk = true
        cover._mR, cover._mG, cover._mB, cover._mTA, cover._mRA = r, g, b, ta, regA
        cover._mPath, cover._mVert, cover._mDir = path, vert, dir
        cover._mER, cover._mEG, cover._mEB = er, eg, eb
        if path then
            if not cover._texFrame then
                local tf = CreateFrame("Frame", nil, cover)
                tf:SetAllPoints(health)
                tf:EnableMouse(false)
                local tl = tf:CreateTexture(nil, "OVERLAY", nil, 1)
                tl:SetAllPoints(tf)
                cover._texFrame = tf
                cover._texLayer = tl
                EllesmereUI.RoundedAttach(cover:GetParent(), tl)
            end
            cover:SetClipsChildren(true)
            cover._tex:Hide()
            local tl = cover._texLayer
            if tl._euiPath ~= path then
                tl:SetTexture(path)
                tl._euiPath = path
            end
            if health._euiBgTexVert then
                tl:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
            else
                tl:SetTexCoord(0, 1, 0, 1)
            end
            if health._bgGradDir then
                EllesmereUI.Gradient.Repaint(tl, health._bgGradDir, r, g, b, ta,
                    health._bgGradER, health._bgGradEG, health._bgGradEB, ta)
            else
                EllesmereUI.Gradient.Flat(tl, r, g, b, ta)
            end
            tl:SetAlpha(ta * regA)
            cover._texFrame:Show()
        else
            if cover._texFrame then cover._texFrame:Hide() end
            cover:SetClipsChildren(false)
            if health._bgGradDir then
                EllesmereUI.Gradient.Solid(cover._tex, health._bgGradDir, r, g, b, ta,
                    health._bgGradER, health._bgGradEG, health._bgGradEB, ta)
            else
                EllesmereUI.Gradient.Solid(cover._tex, nil, r, g, b, ta)
            end
            cover._tex:SetAlpha(regA)
            cover._tex:Show()
        end
    end

    function ns.UF_TrackHealthBg(health, r, g, b, a)
        if not health then return end
        if not issecretvalue(r) then
            health._bgR, health._bgG, health._bgB, health._bgTexA = r, g, b, a
            health._bgGradDir = nil
        end
        if health._portraitCover and health._portraitCover._active then
            ns.UF_SyncPortraitCoverPaint(health)
        end
    end

    function ns.UF_AlphaHealthBg(health, a)
        if not health or not health.bg then return end
        health.bg._euiBgA = a
        health.bg:SetAlpha(a)
        if not issecretvalue(a) then
            health._bgRegA = a
        end
        if health._portraitCover and health._portraitCover._active then
            ns.UF_SyncPortraitCoverPaint(health)
        end
    end

    function ns.UF_SetHealthPortraitCover(health, active, level, hostFrame, overlayOpacity)
        if not health then return end
        local cover = health._portraitCover
        local veil = health._portraitVeil
        if not active then
            if cover and cover._active then
                cover._active = false
                cover._mOk = nil
                cover:Hide()
                if health.bg then health.bg:Show() end
                if health._euiBgTex and health._euiBgTexPath then health._euiBgTex:Show() end
            end
            if veil and veil._active then
                veil._active = false
                veil:Hide()
                if health._euiFillA then
                    ns.UF_SetHealthFillAlpha(health, health._euiFillA, health._euiFillBaked)
                end
            end
            return
        end
        -- Must be parented OUTSIDE frame._barClip (SetClipsChildren draws its entire
        -- subtree as one group below sibling frames, so a cover inside _barClip would
        -- render behind Portrait.backdrop / PlayerModel regardless of frame level).
        local parent = hostFrame or health
        if not cover then
            cover = CreateFrame("Frame", nil, parent)
            cover:EnableMouse(false)
            local tex = cover:CreateTexture(nil, "OVERLAY", nil, 0)
            tex:SetAllPoints(cover)
            cover._tex = tex
            health._portraitCover = cover
            -- Outside the bar clip the frame's Corner Radius pass never walks
            -- them: veil and cover join its rounded body as they are made.
            EllesmereUI.RoundedAttach(parent, tex)
        elseif cover:GetParent() ~= parent then
            cover:SetParent(parent)
        end
        if not veil then
            veil = CreateFrame("Frame", nil, parent)
            veil:EnableMouse(false)
            local vtex = veil:CreateTexture(nil, "OVERLAY", nil, 0)
            vtex:SetAllPoints(veil)
            veil._tex = vtex
            health._portraitVeil = veil
            EllesmereUI.RoundedAttach(parent, vtex)
            if not health._portraitVeilHooked then
                health._portraitVeilHooked = true
                hooksecurefunc(health, "SetStatusBarColor", function(self, r, g, b)
                    local v = self._portraitVeil
                    -- 12.2 CHANGE [a color read back from a bar carries no capability]
                    if v and EllesmereUI.IS_122 == true then v._r, v._g, v._b = r, g, b end
                    if v and v._active then
                        -- A flat fill write; PostUpdateColor's Gradient branch
                        -- sets the veil's Gradient again right after.
                        v._gOn = nil
                        v._tex:SetVertexColor(r, g, b, 1)
                    end
                end)
            end
        elseif veil:GetParent() ~= parent then
            veil:SetParent(parent)
        end
        local coverLvl = level or (parent:GetFrameLevel() + 6)
        cover._active = true
        cover:SetFrameStrata(parent:GetFrameStrata())
        cover:SetFrameLevel(coverLvl)
        veil._active = true
        veil._opacity = overlayOpacity or 0.25
        veil:SetFrameStrata(parent:GetFrameStrata())
        veil:SetFrameLevel(coverLvl - 1)
        -- Link the background so PaintHealthBg records its color for the cover
        -- from now on; the first link repaints it once (the settings pass and
        -- the builders paint it before the overlay is seated).
        local bg = health.bg
        if bg and bg._ufCoverHealth ~= health then
            bg._ufCoverHealth = health
            ns.ApplyDarkTheme(health, parent._euiUnit)
        end
        if health.bg then health.bg:Hide() end
        if health._euiBgTex then health._euiBgTex:Hide() end
        ns.UF_AnchorPortraitCover(health)
        ns.UF_SyncPortraitCoverPaint(health)
        ns.UF_SyncPortraitVeil(health)
        veil:Show()
        cover:Show()
    end
end

-------------------------------------------------------------------------------
--  Health Bar Opacity -- controls the overall alpha of the health bar fill
-------------------------------------------------------------------------------
local function ApplyHealthBarAlpha(health, unitKey)
    if not health then return end
    local s = unitKey and db.profile[unitKey]
    local opacity = s and (s.healthBarOpacity or 90) or 90
    -- Old profiles stored opacity as a 0-1 float instead of a 0-100 int.
    if opacity <= 1.0 then opacity = opacity * 100 end
    local fillA = opacity / 100
    -- With a gradient active the opacity is baked into the gradient endpoints,
    -- so region alpha stays 1 to avoid double-dimming (under the Health Bar
    -- Overlay the veil split sets it instead).
    ns.UF_SetHealthFillAlpha(health, fillA, (s and s.gradientEnabled) and true or false)
    if health.bg then ns.UF_AlphaHealthBg(health, (s and (s.customBgAlpha or 100) or 100) / 100) end
end

-------------------------------------------------------------------------------
--  Power Bar Opacity -- controls the overall alpha of the power bar
-------------------------------------------------------------------------------
-- Power bar analog of AnchorHealthBg, gated on Fill Opacity: below 100 the bg covers
-- ONLY the empty portion (reverse-fill aware) so the translucent fill shows the world.
-- At 100 it returns to full-size only if previously re-anchored (_bgOpAnchored), so
-- untouched profiles never see an anchor write.
ns.AnchorPowerBg = function(power, opacity)
    local bg = power and power.bg
    local tex = power and power.GetStatusBarTexture and power:GetStatusBarTexture()
    if not bg or not tex then return end
    if (opacity or 100) >= 100 then
        if power._bgOpAnchored then
            power._bgOpAnchored = nil
            bg:ClearAllPoints()
            PP.Point(bg, "TOPLEFT", power, "TOPLEFT", 0, 0)
            PP.Point(bg, "BOTTOMRIGHT", power, "BOTTOMRIGHT", 0, 0)
        end
        return
    end
    power._bgOpAnchored = true
    bg:ClearAllPoints()
    if power.GetReverseFill and power:GetReverseFill() then
        bg:SetPoint("TOPLEFT", power, "TOPLEFT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", tex, "BOTTOMLEFT", 0, 0)
    else
        bg:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", power, "BOTTOMRIGHT", 0, 0)
    end
end

local function ApplyPowerBarAlpha(power, unitKey)
    if not power then return end
    local s = unitKey and db.profile[unitKey]
    local opacity = s and (s.powerBarOpacity or 100) or 100
    -- Old profiles stored opacity as a 0-1 float instead of a 0-100 int.
    if opacity <= 1.0 then opacity = opacity * 100 end
    local fillA = opacity / 100
    local fillTex = power:GetStatusBarTexture()
    -- Gradient bakes opacity into its endpoints, so keep region alpha at 1 then.
    if fillTex then fillTex:SetAlpha((s and s.powerGradientEnabled) and 1 or fillA) end
    if power.bg then power.bg:SetAlpha((s and (s.customPowerBgAlpha or 100) or 100) / 100) end
    -- Below 100 the bg retreats to the empty portion so the translucent fill
    -- shows the world (matches the health/cast bar Fill Opacity model).
    ns.AnchorPowerBg(power, opacity)
end

-------------------------------------------------------------------------------
--  Dark Mode -- flat dark health bar with gray background
-------------------------------------------------------------------------------
-- Fallback bg color (#111) when no class/custom color source exists. Dark Mode
-- fill/bg come from the global per-profile palette via GetDarkModeFill()/GetDarkModeBg().
local DARK_HEALTH_R, DARK_HEALTH_G, DARK_HEALTH_B = 0x11/255, 0x11/255, 0x11/255  -- #111111

-- Anchor the health bg to cover ONLY the empty (missing-health) portion so reduced
-- fill opacity never reveals the bg behind the filled section. The empty side flips
-- with reverse fill (normal empties RIGHT, reverse empties LEFT) -- anchoring the
-- wrong side collapses the bg to zero width whenever the bar isn't full. Relational
-- anchor, so the edge tracks the fill as health changes.
local function AnchorHealthBg(health)
    local bg = health and health.bg
    local tex = health and health.GetStatusBarTexture and health:GetStatusBarTexture()
    if not bg or not tex then return end
    local reversed = health.GetReverseFill and health:GetReverseFill()
    -- Vertical fill empties at the TOP (BOTTOM when reversed); read the axis off
    -- the bar itself so this needs no settings lookup.
    local vert = health.GetOrientation and health:GetOrientation() == "VERTICAL"
    -- The anchors bind to the fill texture's EDGE, which the engine moves with
    -- every SetValue -- they are live and never need re-pushing per paint
    -- (this ran per health event). Re-anchor only when an actual input moved:
    -- the texture OBJECT (retexture replaces it) or the axis/direction.
    local aKey = (vert and "V" or "H") .. (reversed and "R" or "N")
    if health._bgAnchorTex == tex and health._bgAnchorKey == aKey then
        if health._portraitCover and health._portraitCover._active then
            ns.UF_AnchorPortraitCover(health)
        end
        return
    end
    health._bgAnchorTex = tex
    health._bgAnchorKey = aKey
    bg:ClearAllPoints()
    if vert then
        if reversed then
            bg:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, 0)
            bg:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
        else
            bg:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
            bg:SetPoint("BOTTOMRIGHT", tex, "TOPRIGHT", 0, 0)
        end
    elseif reversed then
        bg:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", tex, "BOTTOMLEFT", 0, 0)
    else
        bg:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
    end
    if health._portraitCover and health._portraitCover._active then
        ns.UF_AnchorPortraitCover(health)
    end
end

local function ClassColorSourceUnit(unitKey, unit)
    if unitKey == "pet" then return "player" end
    return unit or unitKey
end

-------------------------------------------------------------------------------
--  Health-percent fill colors ("Dynamic Health Color")
--
--  The fill color follows how wounded the unit is: full health reads as one
--  color and bleeds toward another as health drops. Deliberately a PORT of the
--  Raid Frames implementation (GetClassicHealthCurve / GetCustomDynamicCurve /
--  GetClassReactiveCurve there) rather than a fresh model, so a unit frame and
--  a party frame set to the same mode paint the same color at the same health.
--  Keep the two in step if either side's stops or curve shape ever change.
--
--  Secret-value safe by construction: the curve is handed to UnitHealthPercent
--  and evaluated ENGINE-side, so a restricted unit's health never reaches Lua.
--  The returned ColorMixin's channels may themselves be secret -- they are only
--  ever passed to a setter, never inspected or arithmetic'd.
--
--  Per-unit settings (all nil-defaulted, so an untouched profile keeps the
--  existing flat class/custom fill):
--    healthColorMode  "none" | "classic" | "customDynamic" | "classReactive"
--    dynamicColor100 / dynamicColor50 / dynamicColor0   gradient stops
--
--  Wrapped in do/end: the caches are state these functions own, and the block
--  releases its registers at the close so the main chunk pays nothing.
-------------------------------------------------------------------------------
do
    -- Stop defaults, shared with the options page's swatch fallbacks. Same
    -- values the Raid Frames module uses.
    local DEF100 = { r = 0, g = 1, b = 0 }
    local DEF50  = { r = 0xEC/255, g = 0xEC/255, b = 0x32/255 }
    local DEF0   = { r = 0xE3/255, g = 0x30/255, b = 0x30/255 }
    ns.UF_DYN_DEF100, ns.UF_DYN_DEF50, ns.UF_DYN_DEF0 = DEF100, DEF50, DEF0

    -- Classic: red (dead) -> yellow (mid) -> green (full). One curve, forever.
    local classicCurve
    local function GetClassicCurve()
        if classicCurve then return classicCurve end
        local curve = C_CurveUtil.CreateColorCurve()
        curve:SetType(Enum.LuaCurveType.Linear)
        curve:AddPoint(0, CreateColor(1, 0, 0, 1))
        curve:AddPoint(0.5, CreateColor(1, 1, 0, 1))
        curve:AddPoint(1, CreateColor(0, 1, 0, 1))
        classicCurve = curve
        return curve
    end

    -- Custom Dynamic: the Classic path with the unit's three chosen stops.
    -- ONE cached curve keyed by the stop colors, not by unit: unit frames are
    -- repainted one at a time, and a rebuild is only the cost of three AddPoint
    -- calls. Frames configured differently therefore rebuild as they alternate;
    -- that is bounded by the number of DISTINCT palettes in use (nearly always
    -- one), not by the paint rate.
    local dynCurve
    local d0r, d0g, d0b, d50r, d50g, d50b, d100r, d100g, d100b
    local function GetDynamicCurve(s)
        local c0   = s.dynamicColor0   or DEF0
        local c50  = s.dynamicColor50  or DEF50
        local c100 = s.dynamicColor100 or DEF100
        if not (dynCurve
            and d0r   == c0.r   and d0g   == c0.g   and d0b   == c0.b
            and d50r  == c50.r  and d50g  == c50.g  and d50b  == c50.b
            and d100r == c100.r and d100g == c100.g and d100b == c100.b) then
            dynCurve = C_CurveUtil.CreateColorCurve()
            dynCurve:SetType(Enum.LuaCurveType.Linear)
            dynCurve:AddPoint(0,   CreateColor(c0.r,   c0.g,   c0.b,   1))
            dynCurve:AddPoint(0.5, CreateColor(c50.r,  c50.g,  c50.b,  1))
            dynCurve:AddPoint(1,   CreateColor(c100.r, c100.g, c100.b, 1))
            d0r, d0g, d0b       = c0.r, c0.g, c0.b
            d50r, d50g, d50b    = c50.r, c50.g, c50.b
            d100r, d100g, d100b = c100.r, c100.g, c100.b
        end
        return dynCurve
    end

    -- Class Color Reactive: the same gradient whose 100% stop is the unit's
    -- CLASS color, so full health reads as class identity and wounds bleed into
    -- the reactive palette (fully reactive by 40%). Cached per class token; the
    -- fingerprint names every input, so a Custom Class Colors edit rebuilds too.
    local GRAY = { r = 0.5, g = 0.5, b = 0.5 }
    local reactiveCurves = {}   -- classToken -> { curve, r, g, b } (class color used)
    local r0r, r0g, r0b, r50r, r50g, r50b
    local function GetClassReactiveCurve(s, classToken)
        local c0  = s.dynamicColor0  or DEF0
        local c50 = s.dynamicColor50 or DEF50
        if not (r0r == c0.r and r0g == c0.g and r0b == c0.b
            and r50r == c50.r and r50g == c50.g and r50b == c50.b) then
            wipe(reactiveCurves)
            r0r, r0g, r0b    = c0.r, c0.g, c0.b
            r50r, r50g, r50b = c50.r, c50.g, c50.b
        end
        local cc = EllesmereUI.GetClassColor(classToken) or GRAY
        local e = reactiveCurves[classToken]
        if not (e and e.r == cc.r and e.g == cc.g and e.b == cc.b) then
            local curve = C_CurveUtil.CreateColorCurve()
            curve:SetType(Enum.LuaCurveType.Linear)
            -- Front-loaded class return: fully reactive at 40% health, and the
            -- 0.75 stop already carries 75% class weight so identity snaps back
            -- quickly (40->75% climbs 0->75% class, 75->100% eases in the rest).
            curve:AddPoint(0,    CreateColor(c0.r,  c0.g,  c0.b,  1))
            curve:AddPoint(0.4,  CreateColor(c50.r, c50.g, c50.b, 1))
            curve:AddPoint(0.75, CreateColor(
                c50.r + (cc.r - c50.r) * 0.75,
                c50.g + (cc.g - c50.g) * 0.75,
                c50.b + (cc.b - c50.b) * 0.75, 1))
            curve:AddPoint(1,    CreateColor(cc.r,  cc.g,  cc.b,  1))
            e = { curve = curve, r = cc.r, g = cc.g, b = cc.b }
            reactiveCurves[classToken] = e
        end
        return e.curve
    end

    -- Resolved fill color for a unit under the settings table `s`.
    -- Returns  ok, r, g, b, secret  -- ok false means "not on a dynamic mode"
    -- (or the mode could not resolve) and the caller keeps whatever it had.
    --
    -- `ok` and `secret` are PLAIN booleans on purpose: on an identity-restricted
    -- unit r/g/b are SECRET numbers, and both truthiness-testing and comparing
    -- one throw. They may only ever be handed to a setter -- and `secret` marks
    -- exactly that case, because SetGradient refuses secrets where
    -- SetStatusBarColor accepts them.
    --
    -- classReactive needs a readable class token; a restricted unit has none, so
    -- it declines and the flat class/reaction fill already on the bar stands.
    -- (The Raid Frames twin greys out instead; keeping the real color is
    -- strictly better here, and only differs on focus/ToT-style units.)
    function ns.UF_DynamicHealthColor(unit, s)
        local mode = s and s.healthColorMode
        if not mode or mode == "none" or not unit then return false end
        if not (C_CurveUtil and UnitHealthPercent) then return false end
        local curve
        if mode == "classic" then
            curve = GetClassicCurve()
        elseif mode == "customDynamic" then
            curve = GetDynamicCurve(s)
        elseif mode == "classReactive" then
            local _, classToken = UnitClass(unit)
            if not classToken or issecretvalue(classToken) then return false end
            curve = GetClassReactiveCurve(s, classToken)
        else
            return false
        end
        -- 12.2 CHANGE [UnitHealthPercent grants no Color]: the curve is read
        -- with the plain percent, the same input the call gives it on live.
        local color
        if EllesmereUI.IS_122 == true then
            color = curve:Evaluate(UnitHealthPercent(unit, true))
        else
            color = UnitHealthPercent(unit, true, curve)
        end
        if not (color and color.GetRGB) then return false end
        local r, g, b = color:GetRGB()
        return true, r, g, b, issecretvalue(r)
    end

    -- Clean-number twins for the options previews, where the health percent is a
    -- known fake (0-1) rather than a secret. These MUST match the curves above
    -- or the designer teaches a color the live bar never shows.
    function ns.UF_ResolveDynamicColor(s, pct01)
        local c0   = s.dynamicColor0   or DEF0
        local c50  = s.dynamicColor50  or DEF50
        local c100 = s.dynamicColor100 or DEF100
        if pct01 >= 0.5 then
            local t = (pct01 - 0.5) * 2
            return c50.r + (c100.r - c50.r) * t,
                   c50.g + (c100.g - c50.g) * t,
                   c50.b + (c100.b - c50.b) * t
        end
        local t = pct01 * 2
        return c0.r + (c50.r - c0.r) * t,
               c0.g + (c50.g - c0.g) * t,
               c0.b + (c50.b - c0.b) * t
    end

    function ns.UF_ResolveClassicColor(pct01)
        if pct01 >= 0.5 then
            local t = (pct01 - 0.5) * 2
            return 1 - t, 1, 0
        end
        return 1, pct01 * 2, 0
    end

    function ns.UF_ResolveClassReactiveColor(s, classToken, pct01)
        local cc = (classToken and EllesmereUI.GetClassColor(classToken)) or GRAY
        local c0  = s.dynamicColor0  or DEF0
        local c50 = s.dynamicColor50 or DEF50
        if pct01 >= 0.4 then
            local w
            if pct01 >= 0.75 then
                w = 0.75 + (pct01 - 0.75)
            else
                w = (pct01 - 0.4) / 0.35 * 0.75
            end
            return c50.r + (cc.r - c50.r) * w,
                   c50.g + (cc.g - c50.g) * w,
                   c50.b + (cc.b - c50.b) * w
        end
        local t = pct01 / 0.4
        return c0.r + (c50.r - c0.r) * t,
               c0.g + (c50.g - c0.g) * t,
               c0.b + (c50.b - c0.b) * t
    end

    -- One entry point for every preview surface: resolves whichever dynamic mode
    -- `s` is on at a FAKE percent, or nil when the unit is on a flat fill.
    function ns.UF_PreviewDynamicColor(s, pct01)
        local mode = s and s.healthColorMode
        if not mode or mode == "none" then return nil end
        if mode == "classic" then
            return ns.UF_ResolveClassicColor(pct01)
        elseif mode == "customDynamic" then
            return ns.UF_ResolveDynamicColor(s, pct01)
        elseif mode == "classReactive" then
            local _, ct = UnitClass("player")
            return ns.UF_ResolveClassReactiveColor(s, ct, pct01)
        end
        return nil
    end
end

-- Carrier for a resolved-but-secret class color. Reused: it is written and consumed inside one
-- UpdateColor pass (SetStatusBarColor, then PostUpdateColor), and nothing stores it.
local SECRET_CLASS_COLOR = CreateColor(1, 1, 1, 1)

-- TEMPORARY oUF SHIM -- remove when upstream oUF ships secret-safe class coloring
-- (check during the standing per-bump lib re-diff). 12.1 build 68914 made UnitClass return a SECRET token
-- for identity-restricted units; the vendored health element's UpdateColor indexes
-- colors.class with it and secret table keys error (storms on ToT frames). Vendored-lib
-- edits aren't an option (packager re-pulls oUF tag:latest at release), so this rides
-- the documented Health.UpdateColor override hook: a faithful copy of the lib function
-- with ONLY the class tier guarded (unreadable class degrades to reaction/health tiers).
-- Installed via ApplyDarkTheme, the one chokepoint every health element passes at
-- creation. colorSelection is not carried over (needs oUF-private unitSelectionType;
-- no EUI health element enables it).
local function UF_SecretSafeHealthColor(self, event, unit)
    if not unit or self._euiUnit ~= unit then return end
    local element = self.Health

    local color
    if element.colorDisconnected and not UnitIsConnected(unit) then
        color = self.colors.disconnected
    elseif element.colorTapped and not UnitPlayerControlled(unit) and UnitIsTapDenied(unit) then
        color = self.colors.tapped
    elseif element.colorThreat and not UnitPlayerControlled(unit) and UnitThreatSituation("player", unit) then
        color = self.colors.threat[UnitThreatSituation("player", unit)]
    elseif (element.colorClass and (UnitIsPlayer(unit) or UnitInPartyIsAI(unit)))
        or (element.colorClassNPC and not (UnitIsPlayer(unit) or UnitInPartyIsAI(unit)))
        or (element.colorClassPet and UnitPlayerControlled(unit) and not UnitIsPlayer(unit)) then
        local _, class = UnitClass(unit)
        if issecretvalue(class) then
            -- 12.1 (68914): UnitClass is SecretWhenUnitIdentityRestricted (focus/focus-target/ToT):
            -- token can't be read or used as a table key. C_ClassColor.GetClassColor and
            -- SetStatusBarColor are both SecretArguments="AllowedWhenTainted", so the real
            -- color still reaches the bar without Lua inspecting it -- but only ever in
            -- Blizzard's shade. GetClassColorForRestrictedUnit recovers the user's custom
            -- class color for group members with the compare done in C; its r/g/b are secret,
            -- so they go into a scratch ColorMixin (plain field writes) and are never read.
            local ok, r, g, b = EllesmereUI.GetClassColorForRestrictedUnit(unit, class)
            if ok then
                SECRET_CLASS_COLOR:SetRGB(r, g, b)
                color = SECRET_CLASS_COLOR
            elseif C_ClassColor and C_ClassColor.GetClassColor then
                color = C_ClassColor.GetClassColor(class)
            end
        else
            color = class and self.colors.class[class]
        end
        if not color then
            -- Unreadable class: fall to the tiers the lib chain would have hit
            -- had the class branch not matched.
            if element.colorReaction and UnitReaction(unit, "player") then
                color = self.colors.reaction[UnitReaction(unit, "player")]
            elseif element.colorHealth then
                color = self.colors.health
            end
        end
    elseif element.colorReaction and UnitReaction(unit, "player") then
        color = self.colors.reaction[UnitReaction(unit, "player")]
    elseif element.colorSmooth and element.values and self.colors.health:GetCurve() then
        color = element.values:EvaluateCurrentHealthPercent(self.colors.health:GetCurve())
    elseif element.colorHealth then
        color = self.colors.health
    end

    if color then
        element:SetStatusBarColor(color:GetRGB())
    end

    if element.PostUpdateColor then
        element:PostUpdateColor(unit, color)
    end
end

-- `unit` is optional and used only to converge the setup paint with the repaint
-- paint (see the PostUpdateColor call at the tail of the non-dark branch). It is
-- passed by every caller that has it; Health elements never get `__owner`
-- (only aura elements do), so there is no fallback to recover it from.
local function ApplyDarkTheme(health, unit)
    if not health then return end
    -- TEMPORARY (see UF_SecretSafeHealthColor). Idempotent: this function
    -- re-runs on settings changes and re-assigning is harmless.
        health.UpdateColor = UF_SecretSafeHealthColor
    local isDark = ns.UF_DarkThemeOn(health._euiUnitKey and db.profile[health._euiUnitKey])
    if isDark then
        health.colorClass = false
        health.colorClassPet = false
        health.colorReaction = false
        health.colorTapped = false
        health.colorDisconnected = false
        -- Fill/background from the global per-profile Dark Mode palette.
        local dfr, dfg, dfb, dfa = EllesmereUI.GetDarkModeFill()
        local dbr, dbg, dbb, dba = EllesmereUI.GetDarkModeBg()
        health:SetStatusBarColor(dfr, dfg, dfb)
        ns.UF_SetHealthFillAlpha(health, dfa, false)
        if health.bg then
            AnchorHealthBg(health)
            -- Background opacity rides the texture alpha; region alpha stays 1 so
            -- the two never multiply into a double-darkened background. Set before
            -- the paint, which reads it under Textured Background (PaintHealth).
            ns.UF_AlphaHealthBg(health, 1)
            EllesmereUI.Gradient.Solid(health.bg, nil, dbr, dbg, dbb, dba)
            ns.UF_TrackHealthBg(health, dbr, dbg, dbb, dba)
        end
        -- Re-apply dark color after oUF's class-color attempt and re-anchor bg to the
        -- fill edge. Alpha is NOT re-applied: SetStatusBarColor(r,g,b) with 3 args
        -- preserves texture alpha, so ApplyHealthBarAlpha's value survives oUF recolors.
        health.PostUpdateColor = function(self)
            local fr, fg, fb = EllesmereUI.GetDarkModeFill()
            self:SetStatusBarColor(fr, fg, fb)
            if self.bg then
                AnchorHealthBg(self)
            end
        end
    else
        health.colorClass = true
        health.colorReaction = true
        health.colorTapped = true
        health.colorDisconnected = true
        local unitKey = health._euiUnitKey
        local unitSettings = unitKey and db.profile[unitKey]
        health.colorClassPet = false
        if unitKey == "pet" then
            health.colorClass = false
            if unitSettings and unitSettings.healthClassColored then
                health.colorReaction = false
                health.colorTapped = false
                health.colorDisconnected = false
                local _, ct = UnitClass("player")
                local cc = ct and not issecretvalue(ct) and EllesmereUI.GetClassColor(ct)
                if cc then health:SetStatusBarColor(cc.r, cc.g, cc.b) end
            end
        end
        local customFill = unitSettings and unitSettings.customFillColor
        local customBg   = unitSettings and unitSettings.customBgColor
        if customFill then
            -- Custom fill overrides class coloring; skipped when class color is on.
            if not (unitSettings and unitSettings.healthClassColored) then
                health.colorClass = false
                health.colorReaction = false
                health.colorTapped = false
                health.colorDisconnected = false
                health:SetStatusBarColor(customFill.r, customFill.g, customFill.b)
            end
        end
        -- Tint bg to 20% of the class/reaction color, or use the custom bg color.
        -- Alpha is NOT re-applied: SetStatusBarColor(r,g,b) preserves texture
        -- alpha through oUF recolors.
        health.PostUpdateColor = function(self, unit, color)
            local uKey = self._euiUnitKey
            local uSettings = uKey and db.profile[uKey]
            local cFill = uSettings and uSettings.customFillColor
            local cBg   = uSettings and uSettings.customBgColor
            local classColored = uSettings and uSettings.healthClassColored
            local bgClassColored = uSettings and uSettings.bgClassColored
            -- Base fill color (custom, or oUF's class/reaction color); gradient
            -- applies additively when enabled, otherwise flat.
            -- haveBase/baseSecret are PLAIN booleans standing in for bR: on an
            -- identity-restricted unit bR is a secret number, and truthiness-testing one
            -- errors, so it may only ever be handed to a setter.
            local bR, bG, bB
            local haveBase, baseSecret = false, false
            -- Dynamic Health Color outranks every FLAT source (custom fill, class,
            -- reaction): the whole point is that the fill tracks damage taken. It
            -- does not displace the spatial Gradient below -- it becomes that
            -- gradient's start color, so the two compose.
            local haveDyn, dR, dG, dB, dSecret = ns.UF_DynamicHealthColor(unit, uSettings)
            if haveDyn then
                bR, bG, bB = dR, dG, dB
                haveBase, baseSecret = true, dSecret
            elseif cFill and not classColored then
                bR, bG, bB = cFill.r, cFill.g, cFill.b
                haveBase = true
            elseif classColored and uKey == "pet" then
                local _, ct = UnitClass("player")
                local cc = ct and not issecretvalue(ct) and EllesmereUI.GetClassColor(ct)
                if cc then bR, bG, bB = cc.r, cc.g, cc.b; haveBase = true end
            elseif color and color.GetRGB then
                bR, bG, bB = color:GetRGB()
                haveBase = true
                baseSecret = issecretvalue(bR)
            end
            -- Texture:SetGradient is SecretArguments="AllowedWhenUntainted", so a secret
            -- color cannot go through it from here at all. The flat color the health
            -- element already applied is correct, so a restricted unit keeps a flat bar.
            if uSettings and uSettings.gradientEnabled and haveBase and not baseSecret then
                local gc = uSettings.gradientColor
                -- A gradient overrides region alpha, so Bar Opacity is baked into
                -- the gradient endpoint alphas instead of SetAlpha.
                local ga = uSettings.healthBarOpacity or 90
                if ga > 1.0 then ga = ga / 100 end
                local er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
                -- End mode (gradientEndMode; unset = the picked end color).
                local endMode = uSettings.gradientEndMode
                if endMode then er, eg, eb = ns.UF_GradientEndRGB(endMode, unit or self._euiUnit, uKey, er, eg, eb) end
                ApplyBarGradient(self:GetStatusBarTexture(), uSettings.gradientDir or "HORIZONTAL",
                    bR, bG, bB, ga, er, eg, eb, ga)
                if self._portraitVeil and self._portraitVeil._active then
                    ns.UF_SyncPortraitVeilGradient(self, uSettings.gradientDir or "HORIZONTAL",
                        bR, bG, bB, er, eg, eb)
                end
            elseif haveDyn then
                -- Must be written explicitly: the health element painted the flat
                -- class/reaction color a moment ago, and unlike the pet/custom
                -- branches below there is no earlier setup pass that pre-applied
                -- this one. SetStatusBarColor takes secrets, so a restricted unit
                -- still gets its real curve color here.
                self:SetStatusBarColor(bR, bG, bB)
            elseif classColored and uKey == "pet" and haveBase then
                self:SetStatusBarColor(bR, bG, bB)
            elseif cFill and not classColored then
                self:SetStatusBarColor(cFill.r, cFill.g, cFill.b)
            end
            if self.bg then
                AnchorHealthBg(self)
                -- The unit a Gradient End mode follows (PaintHealthBg reads it only then).
                local bgUnit = unit or self._euiUnit or uKey
                local bgClassOk, bgClassR, bgClassG, bgClassB
                if bgClassColored then
                    local classUnit = ClassColorSourceUnit(uKey, bgUnit)
                    bgClassOk, bgClassR, bgClassG, bgClassB = ns.ResolveBgClassColor(classUnit)
                end
                if bgClassOk then
                    -- Full class color; opacity comes from customBgAlpha (SetAlpha).
                    PaintHealthBg(self.bg, uSettings, bgClassR, bgClassG, bgClassB, bgUnit, uKey)
                elseif cBg then
                    PaintHealthBg(self.bg, uSettings, cBg.r, cBg.g, cBg.b, bgUnit, uKey)
                elseif cFill and not classColored then
                    PaintHealthBg(self.bg, uSettings, cFill.r * 0.2, cFill.g * 0.2, cFill.b * 0.2, bgUnit, uKey)
                elseif color and color.GetRGB then
                    local r, g, b = color:GetRGB()
                    -- SetColorTexture takes secrets; the multiply does not, and there is no
                    -- C-side blend to darken one with. So a restricted unit's background
                    -- degrades to the default dark rather than throwing on the tint.
                    if issecretvalue(r) then
                        PaintHealthBg(self.bg, uSettings, DARK_HEALTH_R, DARK_HEALTH_G, DARK_HEALTH_B, bgUnit, uKey)
                    else
                        PaintHealthBg(self.bg, uSettings, r * 0.2, g * 0.2, b * 0.2, bgUnit, uKey)
                    end
                else
                    -- No color source (e.g. no target): default bg.
                    PaintHealthBg(self.bg, uSettings, DARK_HEALTH_R, DARK_HEALTH_G, DARK_HEALTH_B, bgUnit, uKey)
                end
            end
        end
        if health.bg then
            -- PostUpdateColor re-applies this so it survives texture swaps.
            AnchorHealthBg(health)
            local bgClassColored = unitSettings and unitSettings.bgClassColored
            local bgClassOk, bgClassR, bgClassG, bgClassB
            if bgClassColored then
                local classUnit = ClassColorSourceUnit(unitKey, unitKey or (health.__owner and health.__owner._euiUnit))
                bgClassOk, bgClassR, bgClassG, bgClassB = ns.ResolveBgClassColor(classUnit)
            end
            if bgClassOk then
                -- Full class color; PostUpdateColor keeps it correct on updates.
                PaintHealthBg(health.bg, unitSettings, bgClassR, bgClassG, bgClassB, unitKey, unitKey)
            elseif customBg then
                PaintHealthBg(health.bg, unitSettings, customBg.r, customBg.g, customBg.b, unitKey, unitKey)
            elseif customFill then
                PaintHealthBg(health.bg, unitSettings, customFill.r * 0.2, customFill.g * 0.2, customFill.b * 0.2, unitKey, unitKey)
            else
                -- No custom colors: default dark bg (#111).
                PaintHealthBg(health.bg, unitSettings, DARK_HEALTH_R, DARK_HEALTH_G, DARK_HEALTH_B, unitKey, unitKey)
            end
        end
        -- Converge the SETUP paint with the REPAINT paint. Everything above only
        -- writes the flat class/custom color and then INSTALLS PostUpdateColor
        -- without ever running it, so any color that PostUpdateColor owns was
        -- lost until the next health event. That is invisible for a flat fill
        -- (setup already painted it) but not for Dynamic Health Color, which is
        -- resolved from the health percent and lives only in PostUpdateColor:
        -- the bar sat on the class/custom color until the unit was damaged.
        -- ReloadFrames makes this reachable on every settings change too -- it
        -- repaints via Engine.ForceAll FIRST and re-runs ApplyDarkTheme after,
        -- so the setup pass clobbered the correct color a moment after it landed.
        -- Idempotent by construction: PostUpdateColor is built to run on every
        -- health event, so one extra call here is free. A nil `color` just means
        -- the class/reaction tier contributes nothing, which is right at setup --
        -- the element has not resolved one yet.
        if health.PostUpdateColor then health:PostUpdateColor(unit, nil) end
    end
    -- Hide Empty Power Bar's second health bar takes the same paint (WoW
    -- Forever; EUI_UnitFrames_ForeverEmptyPower.lua). Off: one field read.
    if health._epMirror then ns.UF_EmptyPowerPaint(health, unit) end
    -- The Forever druid combo row's health strip takes the same paint (EUI_UnitFrames_Init.lua).
    if health._euiStrip then ns.UF_PaintHealthMirror(health, unit, "_euiStrip", "_euiStripChain") end
end
ns.ApplyDarkTheme = ApplyDarkTheme

-- A second health bar of ours over part of the frame (Hide Empty Power Bar's,
-- the WoW Forever druid combo row's strip), held in health[mirrorKey]: painted
-- as the health bar is painted, its PostUpdateColor chained behind the health
-- bar's (health[chainKey] marks the chain). Returns the bar, nil without one.
function ns.UF_PaintHealthMirror(health, unit, mirrorKey, chainKey)
    local m = health[mirrorKey]
    if not m then return nil end
    local key = health._euiUnitKey
    m._euiUnitKey = key
    ApplyHealthBarTexture(m, key)
    m:SetStatusBarColor(health:GetStatusBarColor())
    ApplyHealthBarAlpha(m, key)
    m:SetReverseFill(health:GetReverseFill() and true or false)
    ApplyDarkTheme(m, unit)
    local puc = health.PostUpdateColor
    if puc and puc ~= health[chainKey] then
        local function chain(self, u, color)
            puc(self, u, color)
            local mm = self[mirrorKey]
            if mm and mm.PostUpdateColor then mm:PostUpdateColor(u, color) end
        end
        health[chainKey] = chain
        health.PostUpdateColor = chain
    end
    return m
end

-- Re-apply dark theme to every frame when the global Dark Mode palette changes
-- (fill/bg color + opacity). Class/power darken propagates via ApplyColorsToOUF,
-- which RefreshDarkMode() calls right after these refreshers.
if EllesmereUI.RegisterDarkModeRefresh then
    EllesmereUI.RegisterDarkModeRefresh(function()
        for _, obj in pairs(frames) do
            local h = type(obj) == "table" and obj.Health
            if h then
                -- Textured Background: Dark Mode Fill decides the health layer; the
                -- dark repaint after it tints the layer.
                if h._euiTexBgSeen then ns.UF_TexBgApply(h, h._euiTexBgUnit, h._euiTexBgKey, obj.Power) end
                ApplyDarkTheme(h, obj._euiUnit)
            end
        end
        -- Boss "Activate Preview" fake frames need their red class-color
        -- substitute re-applied after the dark repaint above.
        if ns._bossPreviewActive and ns._ReapplyBossPreviewColor then
            ns._ReapplyBossPreviewColor()
        end
    end)
end

local optionsFrame
local optionsCategoryID

-- Unit token -> its settings key in the profile. The settings table itself is
-- read live on every call: a profile switch, import or reset (or a layer
-- paint) can replace db.profile or its unit tables between frame reloads.
local unitSettingsKey = {
    player = "player", target = "target", targettarget = "targettarget",
    pet = "pet", focus = "focus", focustarget = "focustarget",
    boss1 = "boss", boss2 = "boss", boss3 = "boss", boss4 = "boss", boss5 = "boss",
}
local function GetSettingsForUnit(unit)
    local p = db.profile
    local k = unitSettingsKey[unit]
    return (k and p[k]) or p.player
end

-- Per-unit frame source resolver. Returns "eui" (spawn skinned frame, default),
-- "blizzard" (don't spawn, leave Blizzard's default in place), or "hidden" (don't
-- spawn, actively disable Blizzard's too). "hidden" has highest precedence so a
-- disabled frame (enabledFrames[unit]==false, the "Enable X Frame" toggles) keeps
-- meaning "no frame at all". Visibility "never" is NOT one of these: it hides our
-- frame at runtime and the frame stays built, so a Spec Override can lift it again
-- without a /reload.

--- The Visibility mode actually in force for a settings table. An applied override
--- REPLACES the whole shared setting, "never" included, so every reader that acts on
--- "never" alone resolves it here instead of off the stored scalar. On ns for the
--- 200-locals cap.
function ns.VisEffective(s)
    if not s then return nil end
    return (EllesmereUI.VisOverrideValue(s)) or s.barVisibility
end

--- True when the unit has no EllesmereUI frame at all -- the enabledFrames flag, which
--- only the "Enable X Frame" toggles write now that Visibility no longer touches it.
--- On ns for the 200-locals cap.
function ns.VisUnitDisabled(profile, unitKey)
    local ef = profile and profile.enabledFrames
    return (ef and ef[unitKey] == false) or false
end

-- p: the profile to read, the active one when not given.
function ns.GetUnitFrameSource(unit, p)
    p = p or (db and db.profile)
    if not p then return "eui" end
    if ns.VisUnitDisabled(p, unit) then return "hidden" end
    local fs = p.frameSource and p.frameSource[unit]
    if fs == "blizzard" then
        -- Visibility "never" over Blizzard's frame: we spawn nothing of our own to
        -- hide, so suppressing Blizzard's is the only way to honor it.
        if ns.VisEffective(p[unit]) == "never" then return "hidden" end
        -- ToT/focus-target have no standalone Blizzard frame (native one is a child
        -- of TargetFrame/FocusFrame, lives only while that parent does), so
        -- "blizzard" is honored for them ONLY when the parent is itself on
        -- Blizzard's frame; else fall back to the EllesmereUI frame.
        -- The pet likewise: Blizzard's PetFrame is a child of PlayerFrame (its XML
        -- parent), so it is hidden with the player frame we take over.
        if unit == "targettarget" then
            return ns.GetUnitFrameSource("target", p) == "blizzard" and "blizzard" or "eui"
        elseif unit == "focustarget" then
            return ns.GetUnitFrameSource("focus", p) == "blizzard" and "blizzard" or "eui"
        elseif unit == "pet" then
            return ns.GetUnitFrameSource("player", p) == "blizzard" and "blizzard" or "eui"
        end
        return "blizzard"
    end
    return "eui"
end

--- True when this profile has Unit Frames re-host Blizzard's class resource frame
--- (the "Blizzard" class resource style on the EllesmereUI player frame). Resource
--- Bars' Blizzard Class Resource Art reads it through the module registry and never
--- claims that frame while it holds: one owner, and Unit Frames wins a tie from an
--- import or spec override. Config plus the runtime mirror (ns._ufBlizzCPHeld), so
--- it answers before InitializeFrames and while a change waits to apply.
--- On ns for the 200-locals cap.
function ns.UF_OwnsBlizzClassPower()
    if EllesmereUI.IS_FOREVER == true then return false end
    -- Held right now (runtime), even while the config says otherwise: a style or
    -- source change not applied yet (combat, a pending reload) keeps it ours.
    if ns._ufBlizzCPHeld then return true end
    local p = db and db.profile
    if not (p and p.player and p.player.classPowerStyle == "blizzard") then return false end
    return ns.GetUnitFrameSource("player") == "eui"
end

-- Write a unit's frame source, keeping the legacy enabledFrames flag in sync so
-- existing readers stay correct (and so the cog is the way back for a frame an old
-- profile left disabled). Only takes full effect after a UI reload -- the spawn
-- permanently disables the Blizzard frame, and secure frames can't be created or
-- torn down in combat -- so callers should also prompt a reload.
function ns.SetUnitFrameSource(unit, source)
    if not db or not db.profile then return end
    db.profile.frameSource = db.profile.frameSource or {}
    db.profile.frameSource[unit] = source
    db.profile.enabledFrames[unit] = (source ~= "hidden")
    if unit == "boss" then ns.UF_AskBossFramesReload(true) end
end

-------------------------------------------------------------------------------
--  Custom Class Power Display (Bars / Circles styles)
-------------------------------------------------------------------------------
local CLASS_POWER_TYPES = {
    ROGUE       = Enum.PowerType.ComboPoints,
    DRUID       = { [103] = Enum.PowerType.ComboPoints,     -- Feral
                    [104] = Enum.PowerType.ComboPoints,     -- Guardian (cat form)
                    [105] = Enum.PowerType.ComboPoints },   -- Restoration (cat form)
    MAGE        = {
        [62] = { Enum.PowerType.ArcaneCharges, 4 }, -- Arcane
        [64] = { "ICICLES", 5 },                    -- Frost: aura-based pip stacks
    },
    WARLOCK     = Enum.PowerType.SoulShards,
    PALADIN     = Enum.PowerType.HolyPower,
    MONK        = {
        [269] = { Enum.PowerType.Chi, 5 },        -- Windwalker
        [268] = { "BREWMASTER_STAGGER", 1, "bar" },  -- Brewmaster: single bar
    },
    EVOKER      = Enum.PowerType.Essence,
    DEATHKNIGHT = Enum.PowerType.Runes,
    -- Spec-specific custom resources (resolved at creation time)
    DEMONHUNTER = { [581] = { "SOUL_FRAGMENTS_VENGEANCE", 6 },
                    [1480] = { "SOUL_FRAGMENTS_DEVOURER", 50, "bar" } },
    SHAMAN      = { [263] = { "MAELSTROM_WEAPON", 10 } },
    HUNTER      = { [255] = { "TIP_OF_THE_SPEAR", 3 } },
    WARRIOR     = { [72]  = { "WHIRLWIND_STACKS", 4 },
                    [71]  = { "SWEEPING_STRIKES", 18 } },  -- 12.1 cap: 12 + 6 Broad Strokes
}

-- Vanilla content has no specializations, so every spec-keyed entry above fails to
-- resolve on Forever, and the flat ones name resources that client does not have --
-- a paladin there would draw five Holy Power pips that can never fill. This is the
-- whole set that exists on Forever; a class missing from it has no class resource.
local FOREVER_CLASS_POWER = {
    ROGUE = Enum.PowerType.ComboPoints,
    DRUID = Enum.PowerType.ComboPoints,
}

local function ClassPowerEntry(playerClass)
    if EllesmereUI.IS_FOREVER == true then
        -- Druid: no combo points until Cat Form is learned, so no empty row.
        if EllesmereUI.ForeverDruidLacksCat() then return nil end
        return FOREVER_CLASS_POWER[playerClass]
    end
    return CLASS_POWER_TYPES[playerClass]
end

-- Combo points exist only in cat form for Guardian and Resto on retail, and for
-- every druid on Forever, where there are no specs to tell them apart.
local function DruidNeedsCatForm(playerClass, powerType)
    if playerClass ~= "DRUID" or powerType ~= Enum.PowerType.ComboPoints then
        return false
    end
    if EllesmereUI.IS_FOREVER == true then return true end
    local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
    local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
    return specID == 104 or specID == 105
end

-- Blizzard defines DRUID_CAT_FORM on every flavour; the literal is the fallback.
local function InCatForm()
    -- (WoW Forever: Cat Form also after a /cancelform + Cat Form macro)
    local form = EllesmereUI.ShapeshiftFormID() or 0
    return form == (DRUID_CAT_FORM or 1)
end

-- Returns true if the player's current spec has a class resource in CLASS_POWER_TYPES
SpecHasClassPower = function()
    local _, playerClass = UnitClass("player")
    local entry = ClassPowerEntry(playerClass)
    if not entry then return false end
    if type(entry) ~= "table" then return true end
    if entry[1] ~= nil then return true end
    local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
    local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
    return specID and entry[specID] ~= nil
end

-- The player's class resource in the current spec: power type (nil = none), count, mode.
local function OwnClassPower()
    local _, playerClass = UnitClass("player")
    local entry = ClassPowerEntry(playerClass)
    if type(entry) == "table" then
        local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
        local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
        entry = specID and entry[specID]
    end
    if type(entry) == "table" then return entry[1], entry[2], entry[3] end
    return entry
end

do
    -- Power type -> its key under Colors > Class Resource Colors.
    local PT = Enum.PowerType
    local PALETTE_KEY = {
        [PT.ComboPoints] = "ComboPoints", [PT.Runes] = "Runes", [PT.HolyPower] = "HolyPower",
        [PT.Chi] = "Chi", [PT.SoulShards] = "SoulShards", [PT.ArcaneCharges] = "ArcaneCharges",
        [PT.Essence] = "Essence", ICICLES = "Icicles",
        SOUL_FRAGMENTS_VENGEANCE = "SoulFragments", SOUL_FRAGMENTS_DEVOURER = "SoulFragments",
        MAELSTROM_WEAPON = "MaelstromWeapon", TIP_OF_THE_SPEAR = "TipOfTheSpear",
        WHIRLWIND_STACKS = "WhirlwindStacks", SWEEPING_STRIKES = "SweepingStrikes",
    }
    -- A stored color at its default is no pick: the color picker and Undo can put one there.
    local function Picked(key)
        local own, def = EllesmereUI.GetCustomColorsDB().classResource[key], EllesmereUI.DEFAULT_CLASS_RESOURCE_COLORS[key]
        return own and (math.abs(own.r - def.r) > 0.002 or math.abs(own.g - def.g) > 0.002
            or math.abs(own.b - def.b) > 0.002)
    end
    -- The Dynamic Colored class resource color: the resource's own color once the player has
    -- picked one there, else the class's fixed one. Returns r, g, b, picked.
    function ns.UF_ClassResourceColor()
        local key = PALETTE_KEY[OwnClassPower() or ""]
        if key and Picked(key) then
            local c = EllesmereUI.GetClassResourceColor(key)
            return c.r, c.g, c.b, true
        end
        local _, class = UnitClass("player")
        local c = EllesmereUI.GetResourceColor(class) or EllesmereUI.GetClassColor(class)
        return c.r, c.g, c.b, false
    end
end

-- How many pips CreateCustomClassPower (EUI_UnitFrames_ClassPower.lua) builds
-- for the player's class and spec, whatever the style, for the options preview:
-- 0 = no class resource; 1, true = one continuous bar instead of pips.
function ns.UF_ClassPowerCount()
    local powerType, count, mode = OwnClassPower()
    if not powerType then return 0 end
    if mode == "bar" then return 1, true end
    local live
    if type(powerType) ~= "string" then
        live, count = UnitPowerMax("player", powerType), 5
    elseif powerType == "MAELSTROM_WEAPON" then
        live = select(2, EllesmereUI.GetMaelstromWeapon())
    elseif powerType == "WHIRLWIND_STACKS" or powerType == "SWEEPING_STRIKES" then
        live = _G._EWC and _G._EWC.MaxApps(powerType)
    end
    return (live and live > 0) and live or count
end

-- Main-chunk locals the other EUI_UnitFrames_*.lua files re-import by name.
-- dbSetters: a file that reads db keeps its own local and adds a setter here,
-- this file first; EllesmereUF:OnInitialize (EUI_UnitFrames_Lifecycle.lua)
-- assigns its own db, then calls SetDB.
EllesmereUI.NewInternals(ns, "_internals", {
    frames = frames, GetSettingsForUnit = GetSettingsForUnit, UnsnapTex = UnsnapTex,
    unitSettingsKey = unitSettingsKey, UnitToSettingsKey = UnitToSettingsKey,
    ResolveFontPath = ResolveFontPath, ApplyDarkTheme = ApplyDarkTheme,
    defaults = defaults, healthBarTextures = healthBarTextures,
    healthBarTextureNames = healthBarTextureNames, healthBarTextureOrder = healthBarTextureOrder,
    GetSelectedFont = GetSelectedFont, SetFSFont = SetFSFont,
    AbbreviateNumbers = AbbreviateNumbers, GetCastbarColor = GetCastbarColor,
    ClassPowerEntry = ClassPowerEntry, DruidNeedsCatForm = DruidNeedsCatForm, InCatForm = InCatForm,
    ApplyBarGradient = ApplyBarGradient, ApplyHealthBarTexture = ApplyHealthBarTexture,
    ApplyHealthBarAlpha = ApplyHealthBarAlpha, ApplyPowerBarAlpha = ApplyPowerBarAlpha,
    SpecHasClassPower = SpecHasClassPower, UF_SecretSafeHealthColor = UF_SecretSafeHealthColor,
    ClassColorSourceUnit = ClassColorSourceUnit,
    dbSetters = { function(v) db = v end },
}, { SetDB = "dbSetters" })
