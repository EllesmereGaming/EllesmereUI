if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Nameplates_CastState.lua
--
--  Non-target opacity, the hover effect, the kick watcher, cast notifications
--  and the aura CVars.
--  Reads the earlier nameplate files through ns and ns._npInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._npInternals
-- EllesmereUINameplates.lua or an earlier nameplate file failed to load.
if not I or I.broken then return end
I.broken = true

local pairs, type = pairs, type
local UnitIsUnit, UnitCanAttack = UnitIsUnit, UnitCanAttack
local UnitAffectingCombat = UnitAffectingCombat
local C_NamePlate = C_NamePlate
local NamePlateConstants, Enum = NamePlateConstants, Enum

local defaults, GetHealthBarWidth = I.defaults, I.GetHealthBarWidth
local ApplyOverlayGeometry, OverlayBgAlpha = I.ApplyOverlayGeometry, I.OverlayBgAlpha
local GetActiveKickSpell = I.GetActiveKickSpell

local p
I.profileSetters[#I.profileSetters + 1] = function(v) p = v end

-------------------------------------------------------------------------------
--  Non-Target Opacity: while the player has a target, every skinned plate that is not the
--  target, focus or player fades to nonTargetAlpha (0-100). 100 = OFF: every hook below
--  reduces to one numeric compare. Out-of-range alpha composes into the same root multiplier.
--  Alpha rides the plate ROOT (our own frame, parented to the Blizzard nameplate), so
--  Blizzard's own occlusion fade still multiplies in.
-------------------------------------------------------------------------------
ns._ntAlpha = 1   -- cached 0..1 from the profile; 1 = inert
ns._ntKeepFocus = true   -- cached "Keep Focus Full Opacity" (default on)
ns._oorAlpha = 1  -- cached out-of-range alpha; 1 = inert
-- Out of Combat Opacity: plates of mobs not in combat fade to outOfCombatAlpha (0-100).
-- 100 = OFF. Target and kept focus are exempt.
ns._oocAlpha = 1
-- Full Opacity While Casting: a casting plate skips the Non-Target fade (Out of Combat and
-- out-of-range still apply). Important-only gates it on the cast's possibly SECRET important flag.
ns._ntCastFull = false
ns._ntCastImportantOnly = false

-- Applies the correct root alpha to ONE plate. Value-guarded via _ntCurAlpha so redundant
-- SetAlpha calls are skipped and pooled frames reset cheaply (nil = never faded).
function ns.NT_Apply(plate)
    local unit = plate.unit
    if not unit then return end
    local a = 1
    local nt = ns._ntAlpha
    if nt < 1 and UnitExists("target")
       and not UnitIsUnit(unit, "target")
       and not (ns._ntKeepFocus and UnitIsUnit(unit, "focus"))
       and not UnitIsUnit(unit, "player") then
        a = nt
    end
    -- Out of Combat and out-of-range fades, which casting never lifts.
    local rest = plate._oorCurAlpha or 1
    local ooc = ns._oocAlpha
    if ooc < 1 and not UnitAffectingCombat(unit) and not UnitIsUnit(unit, "target")
       and not (ns._ntKeepFocus and UnitIsUnit(unit, "focus")) then
        rest = rest * ooc
    end
    if a < 1 and ns._ntCastFull and ns._castingPlates[plate] then
        if ns._ntCastImportantOnly then
            -- The flag may be SECRET, so the write is change-checked on its numeric
            -- inputs; NotifyCastStarted drops them when a new cast brings a new flag.
            local lo = a * rest
            if plate._ntCurAlpha ~= -1 or plate._ntBoolHi ~= rest or plate._ntBoolLo ~= lo then
                local imp = plate._castImportant
                if type(imp) == "nil" then imp = false end
                -- Never a plain number: the next numeric apply always writes.
                plate._ntCurAlpha = -1
                plate._ntBoolHi, plate._ntBoolLo = rest, lo
                -- A SECRET flag makes the plate root's alpha secret for the session: never
                -- compare its GetAlpha() or a child's GetEffectiveAlpha().
                plate:SetAlphaFromBoolean(imp, rest, lo)
            end
            return
        end
        a = 1
    end
    a = a * rest
    if (plate._ntCurAlpha or 1) ~= a then
        plate._ntCurAlpha = a
        plate:SetAlpha(a)
    end
end

function ns.NT_ApplyAll()
    for _, plate in pairs(ns.plates) do
        ns.NT_Apply(plate)
    end
end

-- Re-derives the cached opacity from the profile and reapplies every plate (un-fades at
-- slider=100). Called from the options slider, OnInitialize, OnEnable and RefreshAllSettings.
function ns.NT_RefreshSetting()
    local v = tonumber(p and p.nonTargetAlpha) or 100
    if v < 0 then v = 0 elseif v > 100 then v = 100 end
    ns._ntAlpha = v / 100
    ns._ntKeepFocus = not (p and p.nonTargetKeepFocus == false)
    ns._ntCastFull = (p and p.nonTargetCastFull) == true
    ns._ntCastImportantOnly = (p and p.nonTargetCastImportantOnly) == true
    v = tonumber(p and p.outOfCombatAlpha) or 100
    if v < 0 then v = 0 elseif v > 100 then v = 100 end
    ns._oocAlpha = v / 100
    ns.NT_ApplyAll()
end

function ns.HideHoverEffect(plate)
    if not plate then return end
    if plate.highlight then plate.highlight:Hide() end
    if plate.hoverClipFill then plate.hoverClipFill:Hide() end
    if plate.hoverClipBg then plate.hoverClipBg:Hide() end
    plate._ovHoverShown = nil
end

function ns.ShowHoverEffect(plate)
    if not plate or not plate.health then return end
    -- Highlight channel gate (the Hover Effect dropdown's Highlight box): off
    -- = both the flat wash and the Hover Texture overlay stay hidden; the
    -- extra channels render independently via ns.ApplyHoverExtras.
    if not ns.GetHoverGlowHighlight() then
        ns.HideHoverEffect(plate)
        return
    end
    local db2 = p or defaults
    local hoverTex = db2.hoverOverlayTexture or defaults.hoverOverlayTexture
    local hc = db2.hoverColor or defaults.hoverColor
    local ha = db2.hoverAlpha or defaults.hoverAlpha
    if hoverTex ~= "none" then
        if ns._hoverOverlayTexName ~= hoverTex then
            ns._hoverOverlayTexName = hoverTex
            ns._hoverOverlayTexPath = ns.ResolveOverlayTexPath(hoverTex)
        end
        local texPath = ns._hoverOverlayTexPath
        local bgAlpha = OverlayBgAlpha(db2.hoverOverlayFullBgAlpha, ha)
        ns.EnsureHoverOverlay(plate)
        if not plate._ovHoverShown or plate._ovHoverTex ~= texPath
            or plate._ovHoverAlpha ~= ha or plate._ovHoverBgAlpha ~= bgAlpha
            or plate._ovHoverR ~= hc.r or plate._ovHoverG ~= hc.g or plate._ovHoverB ~= hc.b then
            plate._ovHoverShown = true
            plate._ovHoverTex, plate._ovHoverAlpha = texPath, ha
            plate._ovHoverBgAlpha = bgAlpha
            plate._ovHoverR, plate._ovHoverG, plate._ovHoverB = hc.r, hc.g, hc.b
            ApplyOverlayGeometry(plate.hoverOverlayFill, plate.hoverOverlayBg, plate.health, ns.OVERLAY_STRIPE_KEYS[hoverTex] == true)
            plate.hoverOverlayFill:SetTexture(texPath)
            plate.hoverOverlayFill:SetAlpha(ha)
            plate.hoverOverlayFill:SetVertexColor(hc.r, hc.g, hc.b)
            plate.hoverOverlayBg:SetTexture(texPath)
            ns.NP_OverlayArtChanged(plate.hoverOverlayFill, plate.hoverOverlayBg)
            plate.hoverOverlayBg:SetAlpha(bgAlpha)
            plate.hoverOverlayBg:SetVertexColor(hc.r, hc.g, hc.b)
        end
        if plate.highlight then plate.highlight:Hide() end
        plate.hoverClipFill:Show()
        plate.hoverClipBg:Show()
        return
    end
    if plate.hoverClipFill then plate.hoverClipFill:Hide() end
    if plate.hoverClipBg then plate.hoverClipBg:Hide() end
    plate._ovHoverShown = nil
    if plate.highlight then
        plate.highlight:SetColorTexture(hc.r, hc.g, hc.b, ha)
        plate.highlight:Show()
    end
end

-- Recolor the mouseover highlight on every live plate (enemy + friendly).
function ns.RefreshHoverEffect()
    local c = (p and p.hoverColor) or defaults.hoverColor
    local a = (p and p.hoverAlpha) or defaults.hoverAlpha
    for _, plate in pairs(ns.plates) do
        if plate.highlight then
            plate.highlight:SetColorTexture(c.r, c.g, c.b, a)
        end
        if plate == ns._currentMouseoverPlate then
            ns.ShowHoverEffect(plate)
            ns.ApplyHoverExtras(plate)
        else
            ns.HideHoverEffect(plate)
            ns.ClearHoverExtras(plate)
        end
    end
    for _, plate in pairs(ns.friendlyPlates or {}) do
        if plate.highlight then
            plate.highlight:SetColorTexture(c.r, c.g, c.b, a)
        end
        if plate == ns._currentMouseoverPlate then
            ns.ShowHoverEffect(plate)
            ns.ApplyHoverExtras(plate)
        else
            ns.HideHoverEffect(plate)
            ns.ClearHoverExtras(plate)
        end
    end
end

local kickWatcher = CreateFrame("Frame")
kickWatcher:Hide()
local activeCastCount = 0
-- PERF: set of plates currently casting, so kick/color updates iterate only the
-- 1-3 casting plates instead of all 20+ in the scene. On ns (200-local pressure).
ns._castingPlates = {}
-- SPELL_UPDATE_COOLDOWN and SPELL_UPDATE_USABLE (the only events this frame
-- holds) usually arrive together, and again for every spell the GCD touches:
-- each only shows the frame, and its next OnUpdate makes ONE pass for them all.
kickWatcher:SetScript("OnEvent", function(self) self:Show() end)
kickWatcher:SetScript("OnUpdate", function(self)
    self:Hide()
    -- No per-event cast-info re-reads or geometry: cast identity (protection/channel
    -- flags) is cached by UpdateKickTick at setup and by INTERRUPTIBLE handlers on
    -- mid-cast flips, so cooldown events only refresh marker value + alpha. A hidden tick
    -- means re-setup from cache (kick learned mid-cast, late CD info, toggle on).
    for plate in pairs(ns._castingPlates) do
        if plate.isCasting and plate.unit and type(plate._kickProtected) ~= "nil" then
            plate:ApplyCastColor(plate._kickProtected)
            if not plate.kickPositioner:IsShown() then
                plate:UpdateKickTick(plate._kickProtected, plate._kickIsChannel, plate._kickIsEmpowered)
            else
                plate:RefreshKickTick()
            end
        end
    end
end)
local _castColorTicker
local function NotifyCastStarted(plate)
    if plate then
        ns._castingPlates[plate] = true
        if ns._ntCastFull and ns._ntAlpha < 1 then
            plate._ntBoolHi = nil
            ns.NT_Apply(plate)
        end
        -- Arm the 10Hz cast-timer ticker (engine-slept between fires; self-stops at cast end)
        -- and paint ONCE synchronously, or the ticker's first fire alone leaves text blank 0.1s.
        if plate.cast and plate.cast._timerTicker then
            if plate.cast._timerTick then plate.cast._timerTick(true) end
            plate.cast._timerTicker.Start()
        end
    end
    activeCastCount = activeCastCount + 1
    if activeCastCount == 1 then
        kickWatcher:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        kickWatcher:RegisterEvent("SPELL_UPDATE_USABLE")
        if GetActiveKickSpell() and not _castColorTicker then
            _castColorTicker = C_Timer.NewTicker(0.2, function()
                for pl in pairs(ns._castingPlates) do
                    -- type() is the safe existence check: _kickProtected holds a possibly-SECRET
                    -- boolean, and == nil would evaluate it
                    if pl.isCasting and pl.unit and type(pl._kickProtected) ~= "nil" then
                        pl:ApplyCastColor(pl._kickProtected)
                    end
                end
            end)
        end
    end
end
local function NotifyCastEnded(plate)
    if plate then
        ns._castingPlates[plate] = nil
        if ns._ntCastFull and ns._ntAlpha < 1 then ns.NT_Apply(plate) end
    end
    activeCastCount = activeCastCount - 1
    if activeCastCount <= 0 then
        activeCastCount = 0
        wipe(ns._castingPlates)
        kickWatcher:UnregisterEvent("SPELL_UPDATE_COOLDOWN")
        kickWatcher:UnregisterEvent("SPELL_UPDATE_USABLE")
        kickWatcher:Hide()
        if _castColorTicker then
            _castColorTicker:Cancel()
            _castColorTicker = nil
        end
    end
end

-- PERF: cached target/focus plate refs, so a target/focus change updates only
-- the old + new plate instead of iterating all. On ns (200-local pressure).
ns._cachedTargetPlate = nil
ns._cachedFocusPlate  = nil

-- Name Color: whether friendly players' names take the class color in a style
-- (nameOnly: Name Only, else the health bar plates). friendlyNameColorMode is
-- "class" or "custom"; while it is unset each style reads a key of its own, Name
-- Only the Class Colored Health Bar key (classColorFriendly) and the health bar
-- plates Class Colored Names (friendlyNameClassColor).
function ns.FriendlyNameClass(db, nameOnly)
    local mode = db and db.friendlyNameColorMode
    if mode == "class" then return true end
    if mode == "custom" then return false end
    if nameOnly then return not db or db.classColorFriendly ~= false end
    return db ~= nil and db.friendlyNameClassColor == true
end

-- Whether the player stands inside a dungeon, raid, scenario, arena or
-- battleground. GetInstanceInfo reports the zone, not the group: a group in
-- the open world reads "none".
function ns.InFriendlyInstance()
    local _, iType = GetInstanceInfo()
    return iType == "party" or iType == "raid" or iType == "scenario" or iType == "arena" or iType == "pvp"
end

-- Whether friendly players show as Name Only right now: the Name Only style, or
-- the Nameplate style with Name Only in Instances while inside an instance.
function ns.FriendlyNameOnlyNow(db)
    if db.friendlyNameOnly ~= false then return true end
    return db.friendlyNameOnlyInInstances == true and ns.InFriendlyInstance()
end

-- Whether friendly player plates are limited to your party and raid right now:
-- the option is on, and you are out of instances (Blizzard draws the friendly
-- plates there, and those players are nearly all your group already).
function ns.FriendlyPartyOnlyNow(db)
    return db.showFriendlyPlayers ~= false and db.friendlyPlatePartyOnly == true
        and not ns.InFriendlyInstance()
end

-- Whether players outside your group are hidden entirely under that limit: always
-- in Name Only, and in the Nameplate style when Everyone Else is set to Hidden.
-- Otherwise they keep Blizzard's own name-only plate.
function ns.FriendlyOthersHiddenNow(db)
    return ns.FriendlyPartyOnlyNow(db)
        and (db.friendlyNameOnly ~= false or db.friendlyOthers == "hidden")
end

-- Friendly NPC Style's pick, "nameonly" or "plate", or nil while friendly NPCs and
-- pets follow the friendly players. Under None (showFriendlyNPCs off) a saved
-- pick is kept but does nothing.
function ns.FriendlyNPCStyle(db)
    if not db or db.showFriendlyNPCs ~= true then return nil end
    local style = db.friendlyNPCStyle
    return (style == "nameonly" or style == "plate") and style or nil
end

-- Value (1/0) of nameplateShowOnlyNameForFriendlyPlayerUnits outside instances:
-- Name Only, or the Nameplate style limited to the group (the plates the client
-- draws itself are then the name-only ones).
function ns.FriendlyNameOnlyCVarNow(db)
    return (ns.FriendlyNameOnlyNow(db) or ns.FriendlyPartyOnlyNow(db)) and 1 or 0
end

-- Value (1/0) of the class-color CVar for the friendly player names Blizzard draws
-- (Name Only's names, and the protected instance plates of the health bar style):
-- the Name Color pick. While that is unset: on with Class Colored Health Bar, and in
-- the health bar style with Class Colored Names as well, so those names match ours.
function ns.FriendlyNameClassCVar(db)
    local mode = db.friendlyNameColorMode
    local on
    if mode == "class" or mode == "custom" then
        on = mode == "class"
    else
        -- The saved style, not ns.FriendlyNameOnlyNow: under Name Only in
        -- Instances the Nameplate style's names keep their own color rule.
        -- Party & Raid Only's Name Only fallback is the one Blizzard-drawn name of
        -- the Nameplate style: it takes Name Only's rule.
        local plateNames = db.friendlyNameOnly == false and db.friendlyNameClassColor == true
            and not (ns.FriendlyPartyOnlyNow(db) and db.friendlyOthers ~= "hidden")
        on = db.classColorFriendly ~= false or plateNames
    end
    return on and 1 or 0
end

-- Value (1/0) of nameplateShowFriendlyRealmName for the friendly player names
-- Blizzard draws: Show Realm Names (off). Retail only (nil on WoW Forever, whose
-- names carry no realm): off reads "Name (*)" there, and the names our code
-- writes carry the bare form outside instances.
function ns.FriendlyRealmCVar(db)
    if EllesmereUI.IS_FOREVER then return nil end
    return db.friendlyShowRealmName == true and 1 or 0
end

-- Show Enemy Pet Nameplates as last written to nameplateShowEnemyPets (nil until
-- the login pass): ns.NP_SyncEnemyPets compares a profile or override flip
-- against it.
local appliedEnemyPets

local function SetupAuraCVars()
    if NamePlateConstants and Enum then
        local npcCVar = NamePlateConstants.ENEMY_NPC_AURA_DISPLAY_CVAR
        local npcEnum = Enum.NamePlateEnemyNpcAuraDisplay
        if npcCVar and npcEnum then
            if npcEnum.Debuffs then EllesmereUI.SetCVarBitfield(npcCVar, npcEnum.Debuffs, true, "EllesmereUINameplates") end
            if npcEnum.CrowdControl then EllesmereUI.SetCVarBitfield(npcCVar, npcEnum.CrowdControl, true, "EllesmereUINameplates") end
        end
        local plyCVar = NamePlateConstants.ENEMY_PLAYER_AURA_DISPLAY_CVAR
        local plyEnum = Enum.NamePlateEnemyPlayerAuraDisplay
        if plyCVar and plyEnum then
            if plyEnum.Debuffs then EllesmereUI.SetCVarBitfield(plyCVar, plyEnum.Debuffs, true, "EllesmereUINameplates") end
            if plyEnum.LossOfControl then EllesmereUI.SetCVarBitfield(plyCVar, plyEnum.LossOfControl, true, "EllesmereUINameplates") end
        end
    end
    do
        local db = p or defaults
        local nameOnly = ns.FriendlyNameOnlyNow(db)
        local showPlayers = (db.showFriendlyPlayers ~= false)
        local showNPCs = (db.showFriendlyNPCs == true)
        -- Friendly player CVars are written ONLY while EUI manages friendly player nameplates;
        -- under the Blizzard Default Friendly Nameplate Style we relinquish them entirely to
        -- Blizzard's own settings. Friendly NPC and enemy pet CVars are always managed.
        if showPlayers then
            EllesmereUI.SetCVar("nameplateShowOnlyNameForFriendlyPlayerUnits", ns.FriendlyNameOnlyCVarNow(db), "EllesmereUINameplates")
            -- Blizzard-drawn friendly names (Name Only, and the Nameplate style's
            -- plates inside instances) need this only while names are not
            -- force-shown; otherwise it is Blizzard's world-name checkbox and
            -- stays the user's.
            if not GetCVarBool("nameplateForceShowUnitName") then
                EllesmereUI.SetCVar("UnitNameFriendlyPlayerName", 1, "EllesmereUINameplates")
            end
            -- Visibility is NOT re-asserted: nameplateShowFriends/nameplateShowFriendlyPlayers
            -- persist across sessions, so forcing them each login would re-show plates the user
            -- deliberately hid. The one-time seed below covers a first install only.
            if EllesmereUIDB and not EllesmereUIDB.friendlyPlateVisSeeded then
                EllesmereUIDB.friendlyPlateVisSeeded = true
                -- Fresh install only: an existing install is stamped WITHOUT forcing, so a
                -- user who already hid friendly plates keeps that. A standalone has no
                -- setup wizard: there it is a new account's first session.
                if (EllesmereUI._firstInstallPending
                        or (EllesmereUI._IS_STANDALONE and EllesmereUI.IsFreshStandalone()))
                    and ns.ForceFriendlyPlayerCVarsOn then
                    ns.ForceFriendlyPlayerCVarsOn()
                end
            end
        end
        EllesmereUI.SetCVar("nameplateShowFriendlyNPCs", showNPCs and 1 or 0, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateShowFriendlyNpcs", showNPCs and 1 or 0, "EllesmereUINameplates")
        appliedEnemyPets = (db.showEnemyPets == true)
        EllesmereUI.SetCVar("nameplateShowEnemyPets", appliedEnemyPets and 1 or 0, "EllesmereUINameplates")
        if showPlayers then
            EllesmereUI.SetCVar("ShowClassColorInFriendlyNameplate", (db.classColorFriendly ~= false) and 1 or 0, "EllesmereUINameplates")
        end
        EllesmereUI.SetCVar("ShowClassColorInNameplate", 1, "EllesmereUINameplates")
        -- Blizzard Nameplate Size (the Friendly Nameplate Settings cog): Blizzard reads it at load, so a change applies on reload.
        local npSize = tonumber(db.nameplateSize) or 3
        if npSize < 1 or npSize > 5 then npSize = 3 end
        EllesmereUI.SetCVar("nameplateSize", math.floor(npSize + 0.5), "EllesmereUINameplates")
        -- Always Show Nameplates is a box in the game's own options: set on once, and
        -- from then on what the player makes of it stays.
        if EllesmereUI.CVarLastSet("nameplateShowAll", "EllesmereUINameplates") == nil then
            EllesmereUI.SetCVar("nameplateShowAll", 1, "EllesmereUINameplates")
        end
        EllesmereUI.SetCVar("nameplateMinScale", 1, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateOverlapH", 1, "EllesmereUINameplates")
        -- nameplateOverlapV is deliberately left alone: it's the user's own vertical-spacing
        -- cvar (Blizzard default 1.10). Our "Stacked Nameplate Spacing" slider layers extra
        -- spacing on top via the stacking-bounds frame.
        EllesmereUI.SetCVar("nameplateMaxAlpha", 1, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateMaxAlphaDistance", 40, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateMinAlpha", 0.6, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateMinAlphaDistance", -100000, "EllesmereUINameplates")
        -- Forever caps this cvar at 45; a higher value shortens its plate range
        EllesmereUI.SetCVar("nameplateMaxDistance", EllesmereUI.IS_FOREVER and 45 or 60, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateMaxScale", 1, "EllesmereUINameplates")
        -- Neutralize Blizzard's selected-target scaling: the EUI plate is a child of the base
        -- nameplate, so Blizzard's scaling shows through our own SetScale (min/max pinned to 1
        -- for the same reason). Pinned to 1, "Scale Target Nameplate" is the sole authority.
        EllesmereUI.SetCVar("nameplateSelectedScale", 1, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateTargetBehindMaxDistance", 30, "EllesmereUINameplates")
        EllesmereUI.SetCVar("clampTargetNameplateToScreen", 1, "EllesmereUINameplates")
        if showPlayers then
            EllesmereUI.SetCVar("nameplateUseClassColorForFriendlyPlayerUnitNames", ns.FriendlyNameClassCVar(db), "EllesmereUINameplates")
            local realm = ns.FriendlyRealmCVar(db)
            if realm then EllesmereUI.SetCVar("nameplateShowFriendlyRealmName", realm, "EllesmereUINameplates") end
        end
    end
    -- Apply stacking state via the Midnight bitfield CVar.
    ns.RefreshStackingMotion()
    -- One sizing path: the hitbox pass.
    local function ApplyNamePlateClickArea()
        ns.RefreshHitboxSize()
    end
    ApplyNamePlateClickArea()
    -- Prevent Blizzard resetting nameplate sizes on display changes (jitter).
    if NamePlateDriverFrame then
        NamePlateDriverFrame:UnregisterEvent("DISPLAY_SIZE_CHANGED")
        NamePlateDriverFrame:UnregisterEvent("CVAR_UPDATE")
        hooksecurefunc(NamePlateDriverFrame, "UpdateNamePlateOptions", ApplyNamePlateClickArea)
        -- Suppress Blizzard class resource bar setup on our nameplates
        if NamePlateDriverFrame.SetupClassNameplateBars then
            hooksecurefunc(NamePlateDriverFrame, "SetupClassNameplateBars", function(self)
                if self.classNamePlatePowerBar then
                    self.classNamePlatePowerBar:Hide()
                    self.classNamePlatePowerBar:UnregisterAllEvents()
                end
                if self.classNamePlateMechanicFrame then
                    self.classNamePlateMechanicFrame:Hide()
                    self.classNamePlateMechanicFrame:UnregisterAllEvents()
                end
                if self.classNamePlateAlternatePowerBar then
                    self.classNamePlateAlternatePowerBar:Hide()
                    self.classNamePlateAlternatePowerBar:UnregisterAllEvents()
                end
            end)
        end
        -- Suppress the Blizzard UnitFrame before our NAME_PLATE_UNIT_ADDED fires
        -- so its initial layout pass never affects nameplate bounds. Any other
        -- unit gets back what an earlier enemy parked on this pooled UnitFrame.
        hooksecurefunc(NamePlateDriverFrame, "OnNamePlateAdded", function(_, addedUnit)
            if not addedUnit or addedUnit == "preview" then return end
            local np = C_NamePlate.GetNamePlateForUnit(addedUnit)
            if not np then return end
            ns.NP_HideBehindCameraIcon(np.UnitFrame)
            local enemy = UnitCanAttack("player", addedUnit)
            if enemy then
                ns.HideBlizzardFrame(np, addedUnit)
            else
                ns.NP_ReclaimBlizzardFrame(np.UnitFrame)
            end
            if ns._npFrameShift then ns.NP_SeatBlizzardFrame(np, 0) end
            -- After Blizzard's own hit-test points, on the tick the unit is assigned.
            ns.NP_ApplyHitBounds(np, enemy, addedUnit)
        end)
    end
    ns.ApplyNamePlateClickArea = ApplyNamePlateClickArea
end

--- Pet and minion nameplate CVars: the two pet toggles' own, never the login or
--- zone-in pass. Those CVars default ON in the client, and EUI never owned the
--- minion ones, so writing them on every login (or 0 in every instance) hid
--- minion plates for nearly everyone. Only a toggle's click calls it, and an
--- unchosen toggle (nil) is never written. kind: "friendly", "enemy", or nil
--- for both.
function ns.ApplyPetCVars(kind)
    -- Nameplate CVars are protected in combat: run that toggle's write when it
    -- ends (one queued write per side, so flipping both in a fight lands both).
    if InCombatLockdown() then
        local key = kind == "friendly" and "ApplyPetCVarsFriendly"
            or kind == "enemy" and "ApplyPetCVarsEnemy" or "ApplyPetCVars"
        ns.CombatQueue.Defer(key, function() ns.ApplyPetCVars(kind) end)
        return
    end
    local db = p or defaults
    if kind ~= "enemy" and db.showFriendlyPets ~= nil then
        local v = db.showFriendlyPets == true and 1 or 0
        EllesmereUI.SetCVar("nameplateShowFriendlyPlayerMinions", v, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateShowFriendlyMinions", v, "EllesmereUINameplates")
        EllesmereUI.SetCVar("nameplateShowFriendlyPets", v, "EllesmereUINameplates")
        EllesmereUI.SetCVar("UnitNameFriendlyMinionName", v, "EllesmereUINameplates")
    end
    -- Enemy pets only: the enemy minion plates and their name CVar are the
    -- client's own, as they were before this option existed.
    if kind ~= "friendly" and db.showEnemyPets ~= nil then
        appliedEnemyPets = db.showEnemyPets == true
        EllesmereUI.SetCVar("nameplateShowEnemyPets", appliedEnemyPets and 1 or 0, "EllesmereUINameplates")
    end
end

-- A profile, import or Spec / Conditional Override flip of Show Enemy Pet
-- Nameplates reaches its CVar (owner pick 2026-11-30, beside PR #3733's two
-- syncs at the end of ns.RefreshAllSettings; nil reads as off, as at login).
-- One compare while unchanged; waits for the login pass, and in combat for
-- combat to end. The minion CVars stay the client's.
function ns.NP_SyncEnemyPets()
    if appliedEnemyPets == nil then return end
    if ((p or defaults).showEnemyPets == true) == appliedEnemyPets then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("NPEnemyPetsSync", ns.NP_SyncEnemyPets)
        return
    end
    appliedEnemyPets = (p or defaults).showEnemyPets == true
    EllesmereUI.SetCVar("nameplateShowEnemyPets", appliedEnemyPets and 1 or 0, "EllesmereUINameplates")
end

I.NotifyCastEnded, I.NotifyCastStarted = NotifyCastEnded, NotifyCastStarted
I.SetupAuraCVars = SetupAuraCVars
I.broken = false
