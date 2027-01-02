if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_Update.lua
--
--  The ping marker, the role, leader and combat icons, UpdateButton, dispel
--  detection, the ready check, the unit map and UpdateAllButtons.
--  Reads the earlier Raid Frames files through ns and ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIRaidFrames.lua or an earlier Raid Frames file failed to load.
if not I or I.broken then return end
I.broken = true

local pairs        = pairs
local ipairs       = ipairs
local wipe         = wipe
local type         = type
local tostring     = tostring
local select       = select
local UnitHealth            = UnitHealth
local UnitPowerMax          = UnitPowerMax
local UnitPowerType         = UnitPowerType
local UnitClass             = UnitClass
local UnitExists            = UnitExists
local UnitIsConnected       = UnitIsConnected
local UnitIsDeadOrGhost     = UnitIsDeadOrGhost
local UnitHasIncomingResurrection = UnitHasIncomingResurrection
local UnitIsUnit            = UnitIsUnit
local UnitInOtherParty      = UnitInOtherParty
local UnitPhaseReason       = UnitPhaseReason
local UnitDistanceSquared   = UnitDistanceSquared
local GetReadyCheckStatus   = GetReadyCheckStatus
local C_IncomingSummon      = C_IncomingSummon
local GetRaidTargetIndex    = GetRaidTargetIndex
local C_Timer               = C_Timer
local issecretvalue         = issecretvalue
local CreateFrame           = CreateFrame

local AbbreviateNumbers, allButtons = I.AbbreviateNumbers, I.allButtons
local ApplyRoleIcon, ERF, GetFFD, PixelSnap = I.ApplyRoleIcon, I.ERF, I.GetFFD, I.PixelSnap
local RAID_MARKER_TEXCOORDS = I.RAID_MARKER_TEXCOORDS
local SUMMON_STATUS_ACCEPTED = I.SUMMON_STATUS_ACCEPTED
local SUMMON_STATUS_DECLINED = I.SUMMON_STATUS_DECLINED
local SUMMON_STATUS_PENDING, unitToButton = I.SUMMON_STATUS_PENDING, I.unitToButton
local unitTrackers, GetHealthColor = I.unitTrackers, I.GetHealthColor
local GetPowerColor, GetSafeHealthPercent = I.GetPowerColor, I.GetSafeHealthPercent
local GetTopNameBarColor, ResolveDisplayName = I.GetTopNameBarColor, I.ResolveDisplayName
local UpdateAbsorb = I.UpdateAbsorb

local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end
local inCombat = false
I.inCombatSetters[#I.inCombatSetters + 1] = function(v) inCombat = v end

-------------------------------------------------------------------------------
--  Unit ping marker (parity with the default raid frames): when a group member
--  is pinged, the marker Blizzard draws on its compact frame appears on that
--  member's button here.
--
--  There is no direct channel: the pin events (UNIT_PING_PIN_ADDED / _REMOVED)
--  are restricted (addon RegisterEvent = forbidden, like the combat log) and
--  their only consumer template is forbidden to instantiate from addon code.
--  What IS reachable: the ping icon frame Blizzard already built on each of
--  its own compact frames is an ordinary object, and the raid module keeps
--  those frames alive -- the container is parked off-screen but the manager
--  still runs every roster layout through it (SetUpFrame fires per compact
--  frame per roster event). Blizzard's handler resolves the pinned GUID to a
--  frame and applies the showPingsOnRaidFrames CVar gate before it calls
--  ShowPing / ClearPing on that icon, so a secure post-hook on those two
--  methods hands us the texture kit and the owning compact frame's unit
--  token; the token maps to our button(s) and the same atlases go on our own
--  overlay. Hooks are installed per icon from a CompactUnitFrame_SetUpFrame
--  post-hook (once per icon object; nameplate compact frames are skipped for
--  good). Parity is total: same trigger, same CVar, same art (an ability
--  ping's kit has no frame art and lights nothing, see ns._PingKitArt). Zero
--  work between pings; overlays are built on first use.
--
--  Blizzard's own icon never clears when the pinged person moves to another
--  compact frame before the pin expires (the removed edge no longer matches
--  that frame), so a mirror needs two belts: our unit hook hides the overlay
--  on an occupant change, and a shown overlay expires on its own after the
--  longest a pin can live.
-------------------------------------------------------------------------------
ns._pingHooked  = setmetatable({}, { __mode = "k" })  -- Blizzard icon -> true (hooked) / false (never)
ns._pingLitBtn  = setmetatable({}, { __mode = "k" })  -- Blizzard icon -> our button it lit
ns._pingLitXf   = setmetatable({}, { __mode = "k" })  -- Blizzard icon -> Extra Frames duplicate it lit
ns.PING_EXPIRE  = 20

-- Position + size from the (party/extra-aware) settings: the same 9-point
-- anchor set as the raid marker, and the size as a factor of Blizzard's native
-- 30 so both atlases keep their proportions. Re-run by every reload path that
-- re-anchors the other indicators.
ns._RFAnchorPing = function(d)
    local pf = d.pingFrame
    if not pf then return end
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    local size = PixelSnap(s.pingMarkerSize or 30)
    pf:SetSize(size, size)
    pf._factor = size / 30
    local host = ns.RF_AnchorHost(d.health, s)
    local pos = s.pingMarkerPosition or "center"
    local ox = s.pingMarkerOffsetX or 0
    local oy = s.pingMarkerOffsetY or 0
    pf:ClearAllPoints()
    if pos == "topleft" then
        pf:SetPoint("TOPLEFT", host, "TOPLEFT", 2 + ox, -2 + oy)
    elseif pos == "top" then
        pf:SetPoint("TOP", host, "TOP", ox, -2 + oy)
    elseif pos == "topright" then
        pf:SetPoint("TOPRIGHT", host, "TOPRIGHT", -2 + ox, -2 + oy)
    elseif pos == "left" then
        pf:SetPoint("LEFT", host, "LEFT", 2 + ox, oy)
    elseif pos == "right" then
        pf:SetPoint("RIGHT", host, "RIGHT", -2 + ox, oy)
    elseif pos == "bottomleft" then
        pf:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 2 + ox, 2 + oy)
    elseif pos == "bottom" then
        pf:SetPoint("BOTTOM", host, "BOTTOM", ox, 2 + oy)
    elseif pos == "bottomright" then
        pf:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -2 + ox, 2 + oy)
    else
        pf:SetPoint("CENTER", host, "CENTER", ox, oy)
    end
end

ns._RFPingOverlay = function(button, d)
    local pf = d.pingFrame
    if pf then return pf end
    pf = CreateFrame("Frame", nil, button)
    pf:SetFrameLevel(button:GetFrameLevel() + ns.LVL_MARKER + 1)
    pf:EnableMouse(false)
    pf.bg = pf:CreateTexture(nil, "BACKGROUND")
    pf.bg:SetPoint("CENTER")
    pf.icon = pf:CreateTexture(nil, "ARTWORK")
    pf.icon:SetPoint("CENTER")
    pf:Hide()
    d.pingFrame = pf
    ns._RFAnchorPing(d)
    return pf
end

ns._RFPingHide = function(button)
    if not button then return end
    local d = GetFFD(button)
    if d.pingFrame then d.pingFrame:Hide() end
end

-- Frame art per texture kit, read once: both atlases with their native sizes.
-- WoW Forever ships no frame art, so there the five standard kits fall back
-- to their world marker icon alone, fit to 30, with no background. Any other
-- kit without frame art is false. Ability pings carry such kits ("Available" /
-- "Unavailable"): Blizzard's SetAtlas fails on them and its icon keeps the art
-- it last had, so they light nothing here. Sizes always come from the atlas
-- info, never from a texture's current size (a failed SetAtlas leaves that
-- size as it was).
ns._pingKitArt = {}
ns._pingMarkerKits = { Attack = true, Warning = true, Assist = true, OnMyWay = true, NonThreat = true }
ns._PingKitArt = function(kit)
    local art = ns._pingKitArt[kit]
    if art == nil then
        local bg, icon = "Ping_Frame_BG_" .. kit, "Ping_Frame_" .. kit
        local bgInfo, iconInfo = C_Texture.GetAtlasInfo(bg), C_Texture.GetAtlasInfo(icon)
        art = bgInfo and iconInfo and {
            bg = bg, bgW = bgInfo.width, bgH = bgInfo.height,
            icon = icon, iconW = iconInfo.width, iconH = iconInfo.height,
        } or false
        -- Forever lacks the frame art: use the world marker icon, fit to 30.
        if not art and ns._pingMarkerKits[kit] then
            local mk = "Ping_Marker_Icon_" .. kit
            local mkInfo = C_Texture.GetAtlasInfo(mk)
            if mkInfo and mkInfo.width > 0 and mkInfo.height > 0 then
                local k = 30 / math.max(mkInfo.width, mkInfo.height)
                art = { icon = mk, iconW = mkInfo.width * k, iconH = mkInfo.height * k }
            end
        end
        ns._pingKitArt[kit] = art
    end
    return art
end

-- Both atlases at their native size times the configured factor (each keeps
-- its own proportions); the background hides when the art has none.
ns._RFPingLight = function(button, kit)
    local art = ns._PingKitArt(kit)
    if not art then return end
    local d = GetFFD(button)
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    if s.showPingMarker == false then return end
    local pf = ns._RFPingOverlay(button, d)
    local factor = pf._factor or 1
    if art.bg then
        pf.bg:SetAtlas(art.bg)
        pf.bg:SetSize(art.bgW * factor, art.bgH * factor)
        pf.bg:Show()
    else
        pf.bg:Hide()
    end
    pf.icon:SetAtlas(art.icon)
    pf.icon:SetSize(art.iconW * factor, art.iconH * factor)
    pf:Show()
    -- Expiry belt: a pin has a finite engine lifetime; if its removed edge can
    -- no longer reach this button (see header), the overlay still goes away.
    local stamp = (d._pingStamp or 0) + 1
    d._pingStamp = stamp
    C_Timer.After(ns.PING_EXPIRE, function()
        if d._pingStamp == stamp and d.pingFrame then d.pingFrame:Hide() end
    end)
end

ns._OnCufShowPing = function(icon, kit)
    if issecretvalue(kit) or type(kit) ~= "string" then return end
    local owner = icon:GetParent()
    local unit = owner and owner.unit
    if type(unit) ~= "string" then return end
    local btn = unitToButton[unit] or ns._partyUnitToButton[unit]
    local xf = ns._xfUnitToButton[unit]
    -- The icon re-lit for a different occupant: release what it lit before.
    local prevB, prevX = ns._pingLitBtn[icon], ns._pingLitXf[icon]
    if prevB and prevB ~= btn then ns._RFPingHide(prevB) end
    if prevX and prevX ~= xf then ns._RFPingHide(prevX) end
    if btn then ns._RFPingLight(btn, kit) end
    if xf then ns._RFPingLight(xf, kit) end
    ns._pingLitBtn[icon], ns._pingLitXf[icon] = btn, xf
end

ns._OnCufClearPing = function(icon)
    local b, x = ns._pingLitBtn[icon], ns._pingLitXf[icon]
    if not b and not x then return end
    ns._pingLitBtn[icon], ns._pingLitXf[icon] = nil, nil
    ns._RFPingHide(b)
    ns._RFPingHide(x)
end

ns._HookCufPingIcon = function(cuf)
    local icon = cuf and cuf.pingIconFrame
    if not icon then return end
    local state = ns._pingHooked[icon]
    if state ~= nil then return end
    -- Nameplate compact frames carry the same child; never ours to mirror.
    local okN, name = pcall(cuf.GetName, cuf)
    if okN and type(name) == "string" and name:find("^NamePlate") then
        ns._pingHooked[icon] = false
        return
    end
    local okF, forbidden = pcall(icon.IsForbidden, icon)
    if not okF or forbidden then
        ns._pingHooked[icon] = false
        return
    end
    ns._pingHooked[icon] = true
    hooksecurefunc(icon, "ShowPing", ns._OnCufShowPing)
    hooksecurefunc(icon, "ClearPing", ns._OnCufClearPing)
end

if type(CompactUnitFrame_SetUpFrame) == "function" then
    hooksecurefunc("CompactUnitFrame_SetUpFrame", ns._HookCufPingIcon)
end

-------------------------------------------------------------------------------
--  Role icon show/hide decision. Shared by UpdateButton and the lightweight
--  ns._UpdateRoleIcons combat-transition updater (lockstep). Honors the "Hide In
--  Combat" cog (hidden in combat, restored on PLAYER_REGEN_ENABLED).
-------------------------------------------------------------------------------
-- A SECRET role (a unit whose identity the client hides) cannot be read here,
-- so Blizzard's secret-safe painter (UnitFrameUtil, 12.1.5+) sets a texture of
-- ours from a map in the frame's own icon style. Roles the settings hide, and
-- the vehicle state, map to no texture, so it shows what the plain path would.
-- Before 12.1.5 (and with Role Text on) a secret role stays hidden, as before.
local secretRoleMaps = {} -- style -> toggle bits -> texture map
local function SecretRoleMap(style, s)
    local styleMap = ns.ROLE_ICON_STYLES[style]
    if not styleMap then return nil end
    local bits = (s.showRoleForTank and 1 or 0) + (s.showRoleForHealer and 2 or 0) + (s.showRoleForDPS and 4 or 0)
    local byStyle = secretRoleMaps[style]
    if not byStyle then byStyle = {}; secretRoleMaps[style] = byStyle end
    local map = byStyle[bits]
    if not map then
        map = {
            TANK    = s.showRoleForTank and styleMap.TANK or "",
            HEALER  = s.showRoleForHealer and styleMap.HEALER or "",
            DAMAGER = s.showRoleForDPS and styleMap.DAMAGER or "",
            VEHICLE = "",
        }
        byStyle[bits] = map
    end
    return map
end

local function PaintSecretRole(d, unit, style, s)
    local paint = UnitFrameUtil and UnitFrameUtil.UpdateUnitFrameRoleIcon
    local map = paint and not s.roleText and SecretRoleMap(style, s)
    local tex = d.roleIconSecret
    if not map then
        if tex then tex:Hide() end
        return
    end
    if not tex then
        local icon = d.roleIcon
        local layer, sub = icon:GetDrawLayer()
        tex = icon:GetParent():CreateTexture(nil, layer, nil, sub)
        tex:SetAllPoints(icon)
        d.roleIconSecret = tex
        d.roleSecretProxy = { roleIcon = tex, optionTable = { displayRoleIcon = true, displayRaidRoleIcon = false } }
    end
    local proxy = d.roleSecretProxy
    proxy.unit = unit
    proxy.optionTable.textureMap = map
    pcall(paint, proxy)
end

local function UpdateRoleIconShown(d, s, unit)
    local roleIcon = d.roleIcon
    if not roleIcon then return end
    if roleIcon._roleText then roleIcon._roleText:Hide() end
    local secretTex = d.roleIconSecret
    local style = s.roleIconStyle or "modern"
    if style == "none" and not s.roleText then
        roleIcon:Hide(); if secretTex then secretTex:Hide() end; return
    end
    if s.roleIconHideInCombat and inCombat then
        roleIcon:Hide(); if secretTex then secretTex:Hide() end; return
    end
    local role, roleSecret = EllesmereUI.UnitEffectiveRole(unit)
    if roleSecret then
        roleIcon:Hide()
        PaintSecretRole(d, unit, style, s)
    elseif role then
        if secretTex then secretTex:Hide() end
        local showForRole = (role == "TANK" and s.showRoleForTank)
            or (role == "HEALER" and s.showRoleForHealer)
            or (role == "DAMAGER" and s.showRoleForDPS)
        if showForRole and (s.roleText or ApplyRoleIcon(roleIcon, role, style)) then
            roleIcon:Show()
            if s.roleText then ns.ApplyRoleText(roleIcon, role, s) end
        else
            roleIcon:Hide()
        end
    else
        roleIcon:Hide()
        if secretTex then secretTex:Hide() end
    end
end

-- A secret role's Blizzard-painted icon counts as shown.
local function RoleIconShown(d)
    if d.roleIcon:IsShown() then return true end
    local sec = d.roleIconSecret
    local secShown = sec and sec:IsShown()
    return issecretvalue(secShown) or secShown or false
end

-- Leader icon anchor, shared by the reload passes. "Use Role Icon Spot": while the
-- frame shows no role icon the crown sits on it (a hidden role icon keeps its anchor).
ns.RF_AnchorLeaderIcon = function(d, s)
    local li = d.leaderIcon
    if not li then return end
    local onRole = (s.leaderIconRoleSpot and d.roleIcon and not RoleIconShown(d)) or false
    d._leaderOnRole = onRole
    if onRole then
        li:ClearAllPoints()
        li:SetPoint("CENTER", d.roleIcon, "CENTER", 0, 0)
    elseif d.kitG then
        ns.RF_KitLeader(d, s)
    else
        li:ClearAllPoints()
        local pos = (s.leaderIconPosition or "top"):upper()
        li:SetPoint(pos, ns.RF_AnchorHost(d.health, s), pos, s.leaderIconOffsetX or 0, s.leaderIconOffsetY or 0)
    end
end

-- Re-anchors only when the role icon's shown state flipped the answer.
local function SyncLeaderSpot(d, s)
    if not (s.leaderIconRoleSpot or d._leaderOnRole) or not d.leaderIcon then return end
    local onRole = (s.leaderIconRoleSpot and not RoleIconShown(d)) or false
    if d._leaderOnRole ~= onRole then ns.RF_AnchorLeaderIcon(d, s) end
end

-- Attach Role Icons: the name only makes room on frames whose icon shows.
ns._UpdateRoleIcon = function(d, s, unit)
    if not d.roleIcon then return end
    UpdateRoleIconShown(d, s, unit)
    SyncLeaderSpot(d, s)
    local tnb = d.topNameBar
    if not (s.roleIconOnNameBar and tnb and d.topNameBarText) then return end
    local has = RoleIconShown(d)
    if tnb._euiRoleIcon ~= has then
        tnb._euiRoleIcon = has
        ns.RF_PlaceTopNameText(d.topNameBarText, tnb, s)
    end
end

-------------------------------------------------------------------------------
--  Leader/assistant icon show/hide decision. Shared by UpdateButton and the
--  lightweight ns._UpdateLeaderIcons combat-transition updater (lockstep). Honors
--  the "Show In Combat" cog (default on; off = hidden in combat).
-------------------------------------------------------------------------------
ns._UpdateLeaderIcon = function(d, s, unit)
    local leaderIcon = d.leaderIcon
    if not leaderIcon then return end
    if not s.showLeaderIcon then leaderIcon:Hide(); return end
    if s.showLeaderIconInCombat == false and inCombat then leaderIcon:Hide(); return end
    local isLeader = UnitIsGroupLeader(unit)
    local isAssist = UnitIsGroupAssistant(unit)
    if not issecretvalue(isLeader) and isLeader then
        leaderIcon:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
        leaderIcon:SetTexCoord(0, 1, 0, 1)
        leaderIcon:Show()
    elseif not issecretvalue(isAssist) and isAssist then
        leaderIcon:SetTexture("Interface\\GroupFrame\\UI-Group-AssistantIcon")
        leaderIcon:SetTexCoord(0, 1, 0, 1)
        leaderIcon:Show()
    else
        leaderIcon:Hide()
    end
end

-------------------------------------------------------------------------------
--  Combat icon show/hide decision: members currently affecting combat (M+ skip
--  awareness). Driven by UpdateButton and the lightweight ns._UpdateCombatIcons
--  updater (UNIT_FLAGS / regen). Texture Show/Hide is combat-legal. On ns (cap).
-------------------------------------------------------------------------------
ns._UpdateCombatIcon = function(d, s, unit)
    local icon = d.combatIcon
    if not icon then return end
    if not s.showCombatIndicator then icon:Hide(); return end
    local c = UnitAffectingCombat(unit)
    if issecretvalue(c) or not c then icon:Hide(); return end

    local EllesmereUI = ns.EllesmereUI
    local style = s.combatIndicatorStyle or "standard"
    local MEDIA = ns._COMBAT_MEDIA
    if style:find("^combat%d") then
        icon:SetTexture(MEDIA .. style .. ".tga")
        icon:SetTexCoord(0, 1, 0, 1)
        if icon.SetDesaturated then icon:SetDesaturated(false) end
        icon:SetVertexColor(1, 1, 1, 1)
    else
        local classToken = d.classToken
        if not classToken then local _, ct = UnitClass(unit); classToken = ct end
        if classToken and issecretvalue(classToken) then classToken = nil end
        if style == "class" then
            icon:SetTexture(MEDIA .. "combat-indicator-class-custom.png")
            local coords = classToken and ns._COMBAT_CLASS_COORDS[classToken]
            if coords then
                icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
            else
                icon:SetTexCoord(0, 1, 0, 1)
            end
        else
            icon:SetTexture(MEDIA .. "combat-indicator-custom.png")
            icon:SetTexCoord(0, 1, 0, 1)
        end
        local colorMode = s.combatIndicatorColor or "custom"
        if colorMode == "classcolor" then
            local cc = (classToken and EllesmereUI.GetClassColor(classToken)) or { r = 1, g = 1, b = 1 }
            icon:SetVertexColor(cc.r, cc.g, cc.b, 1)
        else
            local cc = s.combatIndicatorCustomColor or { r = 1, g = 1, b = 1 }
            icon:SetVertexColor(cc.r, cc.g, cc.b, 1)
        end
    end
    icon:Show()
end

-------------------------------------------------------------------------------
--  Update all visual elements for a single button
-------------------------------------------------------------------------------
local function UpdateButton(button)
    local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)
    local unit = button:GetAttribute("unit")
    if not unit or not UnitExists(unit) then
        button:SetAlpha(0)
        local pd = GetFFD(button)
        if pd.pt and pd.pt._3dOn then ns.RF_PtModelAlpha(pd, 0) end
        return
    end

    local d = GetFFD(button)
    -- Login gap guard: events registered in the loading-screen window can
    -- dispatch before the deferred styling pass builds this button's visual
    -- body; the pass ends with a full repaint, so skipping here loses nothing.
    if not d.styled then return end
    if not d.styled then return end

    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    -- Restore alpha respecting BM frame alpha + range alpha. nil rangeAlpha = managed by the
    -- secret-safe SetAlphaFromBoolean path; overriding it flashes full alpha until the next
    -- range ticker run (0.2s).
    if d.rangeAlpha then
        local baseA = button._bmSavedAlpha or 1
        button:SetAlpha(baseA * d.rangeAlpha)
        if d.pt and d.pt._3dOn then ns.RF_PtModelAlpha(d, baseA * d.rangeAlpha) end
    end

    -- Health: percent-based, secret-value safe; smooth interpolation optional.
    local smooth = s.smoothBars and Enum and Enum.StatusBarInterpolation
        and Enum.StatusBarInterpolation.ExponentialEaseOut

    local health = d.health
    -- Offline/dead units keep the gray tint _ApplyHealthBg owns. That tint is
    -- state-stamped there (applied on the transition, not on every call), so a
    -- full paint must never lay a class color over it -- the same split as
    -- Blizzard's UpdateHealthColor, which grays those units itself.
    local connected = UnitIsConnected(unit)
    local deadOrGhost = UnitIsDeadOrGhost(unit)
    if health then
        -- Inverted Fill (the bar's _euiInv stamp) paints missing health for every
        -- unit, so the current-health area the Health Bar Color tints and the dispel
        -- wash cover (ns.RF_AnchorCurHealth) is the unit's own, last-known while
        -- offline. A corpse paints a full missing bar, the empty current-health area
        -- of a normal bar at 0%; _ApplyHealthBg hides that fill over the Dead color.
        local pct
        if health._euiInv then
            pct = deadOrGhost and 100 or GetSafeHealthPercent(unit, true)
        else
            pct = GetSafeHealthPercent(unit)
        end
        health:SetMinMaxValues(0, 100)
        if smooth then
            health:SetValue(pct, smooth)
        else
            health:SetValue(pct)
        end

        if connected and not deadOrGhost then
            -- Drop _UpdateButtonHealth's fill-color stamp, or a later change back to the
            -- stamped color would be skipped there. The class token goes with it: an Extra
            -- Frames unit can name another member in combat with no reassignment, and the
            -- next health paint would lay the previous member's class color over this one.
            d._hcR, d._clsTok = nil, nil
            local r, g, b = GetHealthColor(unit, s)
            if s.healthColorMode == "dark" then
                health:SetStatusBarColor(r, g, b, 1)
                -- 4th return of GetDarkModeFill() is the Dark Mode Fill Opacity.
                ns.RF_SetHealthFillAlpha(health, select(4, EllesmereUI.GetDarkModeFill()), false)
            else
                local a = ns.RF_SetHealthFillAlpha(health, (s.healthBarOpacity or 100) / 100, true)
                ns.RF_PaintHealthFill(health, s, s.healthColorMode or "class", r, g, b, a, d, unit)
            end
        end
    end

    -- Background (+ dead/offline status tint). Centralized in ns._ApplyHealthBg so the lightweight UNIT_HEALTH path stays in lockstep.
    ns._ApplyHealthBg(d, health, s, unit, connected, deadOrGhost)

    -- Power (filtered by role + hide if unit has no power)
    ns._PaintPower(button, d, s, unit)

    -- Absorb (full paint: re-read the reduced-max percent too)
    d._rmhPct = nil
    UpdateAbsorb(button, unit)

    ns._PaintButtonTail(button, d, s, unit)
end

-- Power bar layout + value: role-gated show/hide, health-height reflow, then the
-- value/color push. Split out of UpdateButton so the roster-state refresh
-- (ns._RefreshRosterState) can re-evaluate the role gate without a full paint.
ns._PaintPower = function(button, d, s, unit)
    local power = d.power
    if power then
        local role = ns._ResolvePowerRole(unit)
        local showForRole = (role == "HEALER" and s.powerShowForHealer)
            or (role == "TANK" and s.powerShowForTank)
            or (role == "DAMAGER" and s.powerShowForDPS)
            or (role == "NONE" and s.powerShowForDPS)
        local pType = UnitPowerType(unit) or 0
        -- maxPower can be a secret number in group context; NEVER compare it in Lua. Treat the unit as powerless only on a CLEAN zero max.
        local pmx = UnitPowerMax(unit, pType)
        local cleanNoPower = (not issecretvalue(pmx)) and (not pmx or pmx == 0)
        local hidePower = not showForRole or cleanNoPower

        -- The Top Name Bar always reserves height from the top (anchor set by LayoutTopNameBar);
        -- subtract it so this per-unit power show/hide never expands health back over the bar.
        local tnbH = (s.topNameBarEnabled and PixelSnap(s.topNameBarHeight or 20)) or 0
        -- Extra Frames duplicates carry a per-group size offset (Extra Height), so the BUTTON is
        -- authoritative -- the shared setting would shrink health and leave a gap every update.
        local frameH = d._isExtra and button:GetHeight() or (s.frameHeight or 46)

        -- Party Frames kit: the mana bar is part of the stock frame and always
        -- shows (an empty track reads as no mana); the kit owns the bar rects.
        if d.kit then d._appliedHidePower = false; hidePower = false end

        -- power:Show()/Hide() and the two SetHeight branches below reflow every decoration
        -- anchored to health (RF_AnchorHost anchors to the live health frame, not a stable
        -- ref). Applying that transition on every call lets an in-combat identity/roster event
        -- (role resync race, a GROUP_ROSTER_UPDATE storm at pull start) pop the whole button's
        -- content stack mid-fight. Only run the transition when hidePower actually changes, and
        -- defer it to combat end if combat is up; flushed from PLAYER_REGEN_ENABLED alongside
        -- the existing _rosterDirtyInCombat/_sizeTierDirtyInCombat deferrals. nil (fresh occupant,
        -- see the OnAttributeChanged reset) applies immediately so a first paint never inherits
        -- a stale layout -- EXCEPT when the health bar is already protected in combat: aura
        -- containers born in the secure environment anchor to it, and a mid-pull header
        -- reassignment (new occupant on a built button) would then write SetHeight under lockdown
        -- and be blocked. A first paint after a mid-combat reload has nothing anchored yet, so
        -- IsProtected is false there and it still applies.
        if d._appliedHidePower ~= hidePower then
            if inCombat and (d._appliedHidePower ~= nil or (d.health and d.health:IsProtected())) then
                d._powerDirtyInCombat = true
                ns._powerDirtyInCombat = true
            else
                d._appliedHidePower = hidePower
                if hidePower then
                    power:Hide()
                    if d.powerBorderFrame and d.powerBorderFrame._powerArtKey then ns.RF_ClearPowerBorderArt(d.powerBorderFrame) end
                    if d.powerBorderFrame then d.powerBorderFrame:Hide() end
                    ns.RF_TextPowerHide(d)
                    -- Expand health bar to full frame height (minus the Top Name Bar)
                    if d.health then
                        d.health:SetHeight(PixelSnap(frameH - tnbH))
                    end
                else
                    -- Restore health bar height with power bar space (and Top Name Bar)
                    local powerH = PixelSnap(s.powerHeight or 4)
                    if d.health then
                        d.health:SetHeight(PixelSnap(frameH - ns.RF_HealthPowerInset(s, powerH) - tnbH))
                    end
                end
            end
        end

        -- Value/color refresh for the power bar in its last APPLIED shown state (not the
        -- freshly computed one), so a deferred transition keeps rendering the old state
        -- instead of updating a bar whose show/hide hasn't actually changed yet.
        if d._appliedHidePower == false then
            -- Smooth interpolation only animates correctly on a bar already shown last frame; on a
            -- fresh hidden->shown transition (profile swap replacing the fill texture) it leaves
            -- the fill at 0. Snap plainly on first show, smooth only after that.
            local wasShown = power:IsShown()
            power:Show()
            if d.UpdatePowerBorder then d.UpdatePowerBorder() end
            -- Power Texts: shown ahead of the edge below, which colors them.
            ns.RF_TextPowerShow(d, s)
            local smoothPower = wasShown and s.smoothPowerBars and Enum
                and Enum.StatusBarInterpolation
                and Enum.StatusBarInterpolation.ExponentialEaseOut
            -- Percent-based, secret-safe (mirrors health). UnitPower/UnitPowerMax can be secret in
            -- group context and cannot feed SetMinMaxValues; UnitPowerPercent evaluates the secret
            -- C-side against ScaleTo100 and returns a clean 0-100.
            -- Type + color + bounds (+ power-colored bg) through the shared edge,
            -- which stamps d._pwType for the per-tick value path; forced so a
            -- settings-driven full paint always re-tints.
            ns._RFPowerTypeEdge(d, unit, true)
            local ppct = UnitPowerPercent(unit, pType, true, CurveConstants.ScaleTo100)
            if smoothPower then
                power:SetValue(ppct, smoothPower)
            else
                power:SetValue(ppct)
            end
            -- Power Text rides the same value (RF_TextPowerShow cleared the dead/offline
            -- stamp, so the next health tick re-checks a possibly new occupant).
            if d._pwtOn then ns.RF_TextPower(d, unit, ppct, pType, true) end
        end
    end
end

-- Roster-derived state only, for a button whose OCCUPANT did not change across a
-- roster event: leader/assist flag, assigned role (icon + role-gated power layout).
-- Everything else on the button is driven by its own unit events and was current
-- before the roster event, so the full paint (name resolution, absorb, texts,
-- marker, threat) is skipped.
ns._RefreshRosterState = function(button, d, s, unit)
    if not d.styled then return end
    ns._UpdateRoleIcon(d, s, unit)
    ns._UpdateLeaderIcon(d, s, unit)
    ns._PaintPower(button, d, s, unit)
    -- Custom texts showing [group]: the raid group can change with the occupant staying.
    local tp = d._txP
    if tp and tp.reads then ns.RF_TextRepaintCustom(d, unit, "roster") end
end

-- One button's share of the coalesced roster pass (both roster timers). A paint
-- stamped at or after the cycle's arm time came from the assignment hook (the
-- occupant changed) or a full pass inside the cycle: nothing left to do. A stable
-- occupant (same guid as the hook's last full paint) gets the roster-state refresh.
-- Anything else -- no painted occupant on record, secret guid -- takes the full
-- paint, exactly the old pass.
ns._RosterPassPaint = function(button, unit)
    local d = GetFFD(button)
    local armAt = ns._rosterArmAt
    if armAt and d._fpAt and d._fpAt >= armAt and d._fpUnit == unit then return end
    local guid = d._lastGuid and UnitGUID(unit)
    if guid and not issecretvalue(guid) and d._lastGuid == guid and d._lastUnit == unit then
        local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
        ns._RefreshRosterState(button, d, s, unit)
    else
        UpdateButton(button)
    end
end

-- Second half of the full paint (after power + absorb).
ns._PaintButtonTail = function(button, d, s, unit)
    local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)

    -- The texts (name, level, Health, Heal Absorb and Custom Text; Power Text is the
    -- power paint's). Health, Power and Heal Absorb Text blank while dead or offline (the
    -- status text shows DEAD/OFFLINE); Custom stays, its tags name the status.
    ns.RF_TextFull(d, s, unit)

    -- Top Name Bar text (unit name + class/custom color); size/anchor/visibility are LayoutTopNameBar's.
    -- It keeps the level in front of the name as the name does.
    if d.topNameBarText and s.topNameBarEnabled then
        local lvlAttach = ns.RF_TextNameAttach(s)
        if lvlAttach then
            ns._RFNameWithLevel(d.topNameBarText, ResolveDisplayName(unit, false, s), unit, lvlAttach)
        else
            d.topNameBarText:SetText(ResolveDisplayName(unit, false, s))
        end
        local tr, tg, tb = GetTopNameBarColor(unit, s)
        d.topNameBarText:SetTextColor(tr, tg, tb)
    end

    -- Status text (DEAD / OFFLINE / AFK). The SAME stamped painter as the
    -- UNIT_HEALTH path: the stamp records what is on screen, so a full paint
    -- that shows DEAD on a freshly assigned corpse leaves a stamp the later
    -- resurrect tick can see as a transition.
    ns._PaintStatusText(d, s, unit, UnitIsConnected(unit), UnitIsDeadOrGhost(unit))

    -- Role icon
    ns._UpdateRoleIcon(d, s, unit)

    -- Leader/assistant icon (honors the "Show In Combat" cog)
    ns._UpdateLeaderIcon(d, s, unit)

    -- Combat icon (members currently in combat)
    ns._UpdateCombatIcon(d, s, unit)

    -- Raid marker
    if d.raidMarker then
        if s.showRaidMarker then
            local idx = GetRaidTargetIndex(unit)
            if idx then
                if issecretvalue(idx) then
                    -- Secret-safe path: use SetSpriteSheetCell for secret marker index
                    d.raidMarker:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
                    if d.raidMarker.SetSpriteSheetCell then
                        pcall(d.raidMarker.SetSpriteSheetCell, d.raidMarker, idx, 4, 4, 64, 64)
                    end
                    d.raidMarker:Show()
                elseif RAID_MARKER_TEXCOORDS[idx] then
                    local tc = RAID_MARKER_TEXCOORDS[idx]
                    d.raidMarker:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
                    d.raidMarker:Show()
                else
                    d.raidMarker:Hide()
                end
            else
                d.raidMarker:Hide()
            end
        else
            d.raidMarker:Hide()
        end
    end

    -- Target state: recolor the single border ONLY on a real target transition (hover takes
    -- priority in ApplyBorderColor), keeping recolor + level work off the per-update hot path.
    -- Both operands are clean booleans, so the compare never touches a secret value.
    do
        local isTarget = UnitIsUnit(unit, "target")
        local newTarget = (not issecretvalue(isTarget) and isTarget) and true or false
        if newTarget ~= d._isTarget then
            d._isTarget = newTarget
            if d.ApplyBorderColor then d.ApplyBorderColor() end
        end
    end

    -- Threat highlight (aggro): the inner border (size 0 = off) or the Color Custom Borders recolor
    ns.RF_PaintThreat(d, s, unit)
    -- The border Gradient's End "class" mode follows the occupant as Class Colored
    -- does (borderGradientEndMode reads false while unset).
    if (s.borderClassColored or (s.borderGradientEndMode and s.borderGradientEnabled))
        and d.ApplyBorderColor and not (d.kit or d.stockEdge or d._compactBorder) then
        d.ApplyBorderColor()
    end
end

-- UNIT_LEVEL: only the name and level texts repaint (and the Top Name Bar while it
-- shows the level); a button whose view shows no level is left alone.
ns._RFRepaintLevel = function(button)
    local unit = button:GetAttribute("unit")
    if not unit or not UnitExists(unit) then return end
    local d = GetFFD(button)
    local p = d._txP
    if not (d.styled and p and p.wantLevel) then return end
    ns.RF_TextNames(d, unit)
    local s = d._txS
    if p.nameAttach and d.topNameBarText and s.topNameBarEnabled then
        ns._RFNameWithLevel(d.topNameBarText, ResolveDisplayName(unit, false, s), unit, p.nameAttach)
    end
end

-------------------------------------------------------------------------------
--  Dispel detection (secret-value safe). Handles border, overlay
--  (fill/full/gradient), and type icon.
-------------------------------------------------------------------------------

-- "By Me" dispel selection: UpdateDispelBorder queries auras with the
-- "HARMFUL|RAID_PLAYER_DISPELLABLE" filter directly, so the engine returns only
-- player-dispellable auras. Never branch on a (possibly secret) auraInstanceID:
-- negating IsAuraFilteredOutByInstanceID on it is nondeterministic for secret
-- boss debuffs (intermittent highlight).

-- Scratch color reused for dispel overlays (avoids a per-call table alloc).
ns._dispelScratch = ns._dispelScratch or {}
ns._dispelScratchDark = ns._dispelScratchDark or {}

-- Build the dispel-type -> color curves from the user's custom colors.
-- GetAuraDispelTypeColor evaluates the curve against an aura's (secret) dispel type internally, so
-- we never read the secret dispelName/dispelType. Indices are the engine dispel-type enum: 1 Magic,
-- 2 Curse, 3 Disease, 4 Poison, 9 Enrage, 11 Bleed (0 = none). Rebuilt every ReloadFrames.
function ns._RebuildDispelCurves()
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then return end
    local function build(profile, mult, alphaMult)
        local c = C_CurveUtil.CreateColorCurve()
        c:SetType(Enum.LuaCurveType.Step)
        local function add(idx, key, dr, dg, db)
            local col = profile and profile[key]
            -- Per-type alpha rides the curve too (0 = type opted out of the dispel border/overlay). Never darkened by mult.
            c:AddPoint(idx, CreateColor((col and col.r or dr) * mult, (col and col.g or dg) * mult,
                (col and col.b or db) * mult, ((col and col.a) or 1) * (alphaMult or 1)))
        end
        add(0,  "dispelColorMagic",   0.349, 0.475, 1.0)   -- none: harmless default
        add(1,  "dispelColorMagic",   0.349, 0.475, 1.0)
        add(2,  "dispelColorCurse",   0.636, 0.0,   0.64)
        add(3,  "dispelColorDisease", 0.671, 0.384, 0.098)
        add(4,  "dispelColorPoison",  0.0,   0.706, 0.286)
        add(9,  "dispelColorBleed",   0.75,  0.15,  0.15)
        add(11, "dispelColorBleed",   0.75,  0.15,  0.15)
        return c
    end
    -- Bright (full) curves + parallel 50%-darkened curves for the clock border's already-elapsed
    -- arc. Darkening applies to the user's CLEAN colors at build time, never a secret per-frame one.
    ns._dispelCurve          = build(ns._scaledProfile,    1)
    ns._dispelCurveParty     = build(ns._scaledPartyProxy, 1)
    ns._dispelCurveDark      = build(ns._scaledProfile,    0.5)
    ns._dispelCurveDarkParty = build(ns._scaledPartyProxy, 0.5)
    -- Overlay curves: per-type alpha premultiplied by the overlay opacity HERE, on plain saved
    -- numbers. The evaluated per-frame alpha is SECRET and arithmetic on it is a hard error --
    -- it may only ever flow straight into setters.
    local rOp = ((ns._scaledProfile    and ns._scaledProfile.dispelOverlayOpacity)    or 100) / 100
    local pOp = ((ns._scaledPartyProxy and ns._scaledPartyProxy.dispelOverlayOpacity) or 100) / 100
    ns._dispelCurveOL      = build(ns._scaledProfile,    1, rOp)
    ns._dispelCurveOLParty = build(ns._scaledPartyProxy, 1, pOp)
end

-------------------------------------------------------------------------------
--  Ready check handling
-------------------------------------------------------------------------------
local readyCheckActive = false
I.readyCheckActiveSetters[#I.readyCheckActiveSetters + 1] = function(v) readyCheckActive = v end

-- Incoming-rez indicator state. UnitHasIncomingResurrection covers only the CAST
-- window: it drops to false the moment the cast lands, while the target still has
-- the accept dialog up. ns._rezPend carries the unit across that edge: true while
-- a cast has been seen, then a GetTime() expiry latched when the flag falls on a
-- still-dead unit (the offer window). Cleared on accept (alive read), a fresh
-- cast, roster shifts (unit tokens move), or the 60s offer expiry. A cancelled
-- cast latches too -- the completion and cancel edges are indistinguishable
-- without a combat log; the alive-clear and expiry bound the miss.
ns._rezPend = {}

-- Shared predicate for the rez icon and the DEAD-text suppression at all paint
-- sites. Writes the casting mark itself so a cast already in flight at paint
-- time (login, roster reassignment) still latches when its completion edge fires.
-- PURE otherwise: it must NEVER clear the latch -- many painters call it (status
-- text, Extra Frames duplicates, full passes) and whichever read first would
-- consume the entry before the icon's own repaint, stranding the icon shown.
-- Clearing belongs to the owners: the INCOMING edges, the UNIT_HEALTH alive
-- edge, the expiry timer, and the roster wipe -- each repaints what it clears.
ns._RFRezShown = function(unit)
    if UnitHasIncomingResurrection(unit) then
        ns._rezPend[unit] = true
        return true
    end
    local exp = ns._rezPend[unit]
    if type(exp) ~= "number" then return false end
    if GetTime() >= exp or not UnitIsDeadOrGhost(unit) then
        return false
    end
    return true
end

-- d.readyCheck is shared by the ready-check, incoming-summon, incoming-rez, other phase and other party indicators (rez only
-- on dead units). Priority: active ready check > pending summon > incoming rez > other phase > other party.
local function UpdateReadyCheck(button, unit)
    local d = GetFFD(button)
    local tex = d.readyCheck
    if not tex then return end

    -- Party/extra-aware settings source, same as every other indicator updater.
    -- AnchorReadyCheck already resolves LIVE this way, so a raw db.profile read
    -- here re-sized the shared texture back to the RAID value on every paint.
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile

    local sz = PixelSnap(s.readyCheckSize or 20)
    tex:SetSize(sz, sz)

    -- Reset tooltip
    tex.tooltip = nil

    -- Ready check (priority)
    if s.showReadyCheck and readyCheckActive then
        local status = GetReadyCheckStatus(unit)
        if status == "ready" then
            tex:SetAtlas("UI-LFG-ReadyMark-Raid")
            tex:Show()
            return
        elseif status == "notready" then
            tex:SetAtlas("UI-LFG-DeclineMark-Raid")
            tex:Show()
            return
        elseif status == "waiting" then
            tex:SetAtlas("UI-LFG-PendingMark-Raid")
            tex:Show()
            return
        end
    end

    -- Incoming summon
    if s.showSummonPending and unit and C_IncomingSummon.HasIncomingSummon(unit) then
        local sStatus = C_IncomingSummon.IncomingSummonStatus(unit)
        if sStatus == SUMMON_STATUS_PENDING then
            tex:SetAtlas("RaidFrame-Icon-SummonPending")
            tex:Show()
            return
        elseif sStatus == SUMMON_STATUS_ACCEPTED then
            tex:SetAtlas("RaidFrame-Icon-SummonAccepted")
            tex:Show()
            return
        elseif sStatus == SUMMON_STATUS_DECLINED then
            tex:SetAtlas("RaidFrame-Icon-SummonDeclined")
            tex:Show()
            return
        end
    end

    -- Incoming resurrection (cast in flight, or the latched unaccepted-offer window
    -- -- see ns._RFRezShown). Shows a body is already being picked up.
    if s.showIncomingRez and unit and ns._RFRezShown(unit) then
        tex:SetAtlas("RaidFrame-Icon-Rez")
        tex:Show()
        return
    end

    -- In another phase: the reason reads reliably only within 250 yards, so it is
    -- asked only while the cached distance flag (UpdateDistance) says so.
    if s.showInOtherPhase and unit and d._isWithinDistance then
        local phaseReason = UnitPhaseReason(unit)
        if not issecretvalue(phaseReason) and phaseReason then
            tex.tooltip = PartyUtil.GetPhasedReasonString(phaseReason, unit)
            tex:SetAtlas("RaidFrame-Icon-Phasing")
            tex:Show()
            return
        end
    end

    -- In an instance group of their own.
    if s.showInOtherParty and unit and UnitInOtherParty(unit) then
        tex.tooltip = PARTY_IN_PUBLIC_GROUP_MESSAGE
        tex:SetAtlas("RaidFrame-Icon-LFR")
        tex:Show()
        return
    end

    tex:Hide()
end

local DISTANCE_THRESHOLD_SQUARED = 250 * 250

-- The 250-yard flag the In Other Phase icon reads (d._isWithinDistance). True when it
-- flipped; an unchecked reading keeps the last value. Nothing runs while the option is off.
local function UpdateDistance(button, unit)
    local d = GetFFD(button)
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    if not s.showInOtherPhase then return false end
    local distance, checkedDistance = UnitDistanceSquared(unit)
    if checkedDistance then
        local inDistance = distance < DISTANCE_THRESHOLD_SQUARED
        if inDistance ~= d._isWithinDistance then
            d._isWithinDistance = inDistance
            return true
        end
    end
    return false
end

-- An opt-in unit event the raid and party views switch apart: registered on the raid
-- tokens while the raid key is on, on party1-4 while the party view's is, on the player
-- while either is. In an arena or a Small Raid the party buttons stand on raid tokens,
-- which then follow the party view's too (re-synced with the power events). Off = no
-- tracker listens. The stamp (the wants) keeps the 45-tracker walk to real flips;
-- nothing else registers these events on the trackers, which are built once. Event
-- (un)registration is combat-legal. Extra Frames trackers gate separately in XF_Apply.
local splitEventWant = {}
local function SyncSplitEvent(event, key)
    if not (db and db.profile) or not next(unitTrackers) then return end
    local raidWant  = db.profile[key] and true or false
    local partyWant = ns._partyProxy[key] and true or false
    local raidTokens = raidWant or (partyWant and ns._PartyInRaid()) or false
    local stamp = (raidWant and 1 or 0) + (partyWant and 2 or 0) + (raidTokens and 4 or 0)
    if splitEventWant[event] == stamp then return end
    splitEventWant[event] = stamp
    for unit, tracker in pairs(unitTrackers) do
        local want
        if unit == "player" then
            want = raidWant or partyWant
        elseif unit:find("^party%d") then
            want = partyWant
        else
            want = raidTokens
        end
        if want then
            tracker:RegisterUnitEvent(event, unit)
        else
            tracker:UnregisterEvent(event)
        end
    end
end

-- The In Other Phase and In Other Party events. Called with UNIT_FLAGS's sync
-- (ReloadFrames, ReloadPartyFrames, and once after the trackers are built).
function ns.UpdatePhasePartyEventRegistration()
    SyncSplitEvent("UNIT_DISTANCE_CHECK_UPDATE", "showInOtherPhase")
    SyncSplitEvent("UNIT_OTHER_PARTY_CHANGED", "showInOtherParty")
end

-------------------------------------------------------------------------------
--  Unit-to-button mapping
-------------------------------------------------------------------------------
local function RebuildUnitMap()
    wipe(unitToButton)
    for _, btn in ipairs(allButtons) do
        if btn:IsVisible() then
            local u = btn:GetAttribute("unit")
            if u then
                local d = GetFFD(btn)
                -- Extra Frames duplicates stay out of the routing map (one button per unit; the
                -- real frame owns the slot). Everything else here applies to them.
                if not d._isExtra then unitToButton[u] = btn end
                -- Cache class token for power border (avoids UnitClass in hot path)
                local _, classToken = UnitClass(u)
                d.classToken = classToken
                -- Repair a container binding the OnAttributeChanged hook dropped because
                -- UnitExists(u) was false at the moment the header assigned it (roster still
                -- streaming in on a zone/group transition). Nothing else re-drives this once
                -- the header stops re-asserting the same token, so aura containers can stay
                -- bound to a stale unit indefinitely.
                if d.rfcUnit ~= u and UnitExists(u) and ns.RFC_OnUnitAssigned then
                    ns.RFC_OnUnitAssigned(btn, d, u)
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Full update for all visible buttons
-------------------------------------------------------------------------------
-- Full-pass paint stamp. The login/zone window runs several IDENTICAL full passes in one frame
-- (assignment paints, the OnEnable reload pass, the visibility rebuild + follow-up). Each full-pass
-- paint stamps the button with (frame time, unit, paint gen); a later identical-body pass in the
-- same frame skips stamped buttons -- same frame + unit + gen reads the same state, so the skipped
-- repaint is provably the same pixels. Targeted event repaints (health, aura singles) neither check
-- nor set the stamp. The gen breaks the window whenever paint INPUTS change mid-frame: settings
-- writes (_BumpAbsorbGen), profile swaps (_ERF_RefreshAll) and cross-module pushes (UpdateAllFrames).
-- The frame reload (ReloadFrames) hides power bars itself, so it drops each button's stamp.
ns._paintGen = 0
local function UpdateAllButtons()
    local now, gen = GetTime(), ns._paintGen
    for _, btn in ipairs(allButtons) do
        local u = btn:GetAttribute("unit")
        if u and btn:IsVisible() then
            local d = GetFFD(btn)
            if not (d._fpAt == now and d._fpUnit == u and d._fpGen == gen) then
                d._fpAt = now; d._fpUnit = u; d._fpGen = gen
                UpdateButton(btn)
                UpdateDistance(btn, u)
                UpdateReadyCheck(btn, u)
            end
        end
    end
end

-- Full per-button refresh for a freshly (re)assigned unit; mirrors the per-button work in
-- UpdateAllButtons. On ns so the OnAttributeChanged("unit") watch in StyleButton (created before
-- these locals exist) can repaint the instant the secure header assigns a unit.
ns._RefreshAssignedButton = function(button, unit)
    local d = GetFFD(button)
    if not d.styled then return end  -- not built yet; init paint handles it
    -- Same stamp as UpdateAllButtons (identical body): the assignment paint and a same-frame full pass collapse to one paint.
    local now = GetTime()
    if d._fpAt == now and d._fpUnit == unit and d._fpGen == ns._paintGen then return end
    d._fpAt = now; d._fpUnit = unit; d._fpGen = ns._paintGen
    UpdateButton(button)
    UpdateDistance(button, unit)
    UpdateReadyCheck(button, unit)
end

function ERF:UpdateAllFrames()
    -- Cross-module pushes (Dark Mode master, accent) change paint inputs outside the RF options
    -- funnel: break the same-frame paint-stamp window.
    ns._paintGen = (ns._paintGen or 0) + 1
    -- Textured Background layers first (a Dark Mode Fill edit can cross 100 with no
    -- reload): the repaints below paint them.
    ns.RF_TexBgRecheck()
    UpdateAllButtons()
    -- Party and Boss frames are NOT in `allButtons` (Extra frames ARE, see XF.EnsureBuilt), so
    -- repaint their health too, or Dark Mode / color pushes (ApplyColorsToOUF) miss those frame
    -- types. _UpdateButtonHealth is lightweight, combat-safe and self-guarding.
    if ns._UpdateButtonHealth then
        if ns._partyUnitToButton then
            local pp = ns._scaledPartyProxy
            -- The border and fill Gradients' End "class" mode take a palette push
            -- as the Start's class color does (their End modes read false while
            -- unset): the border repaints with Class Colored's, and the fill's
            -- color memo is dropped (a custom fill's start color never moves).
            local partyClassBorder = pp.borderClassColored or (pp.borderGradientEndMode and pp.borderGradientEnabled)
            local partyEndFill = pp.healthGradientEndMode and pp.healthGradientEnabled
            for u, btn in pairs(ns._partyUnitToButton) do
                if partyEndFill then GetFFD(btn)._hcR = nil end
                ns._UpdateButtonHealth(btn)
                -- Power Text's accent/power color moves with these pushes too (raid and extra
                -- buttons take it from the full paint above): one field read while it is off.
                local pd = GetFFD(btn)
                if pd._pwtOn then ns.RF_TextPowerColor(pd, u, ns._scaledPartyProxy, GetPowerColor(u)) end
                -- So do the names' colors.
                if UnitExists(u) then
                    ns.RF_TextNameColors(pd, u)
                    if pd.topNameBarText and pp.topNameBarEnabled then
                        pd.topNameBarText:SetTextColor(GetTopNameBarColor(u, pp))
                    end
                end
                if partyClassBorder and pd.ApplyBorderColor and not (pd.kit or pd.stockEdge or pd._compactBorder) then
                    pd.ApplyBorderColor()
                end
            end
        end
        if ns._xfUnitToButton then
            for _, btn in pairs(ns._xfUnitToButton) do ns._UpdateButtonHealth(btn) end
        end
    end
    -- Boss and pet frames paint through their own painter (names and their colors included).
    local FB = ns._FB
    for _, btn in ipairs(FB.buttons) do
        if btn:IsVisible() then FB.Update(btn) end
    end
    ns._PF_RefreshVisible()
    -- Party target frames: their fill and background read the Dark Mode and class palettes too.
    ns._PT_RepaintVisible()
end

-- A Number Format change repaints every text. Party buttons take only a health
-- paint above, so they get the full one here for their absorb texts.
ns.EllesmereUI.RegisterNumberFormatCallback(function()
    ERF:UpdateAllFrames()
    if ns._partyPvActive then return end
    for _, b in ipairs(ns._partyAllButtons) do
        if b:GetAttribute("unit") and b:IsVisible() then UpdateButton(b) end
    end
end)

-- Lightweight: only toggle raid markers on each button (for RAID_TARGET_UPDATE)
ns._UpdateRaidMarkers = function()
    local function updateMarker(unit, btn)
        local d = GetFFD(btn)
        local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
        if not s.showRaidMarker then
            if d.raidMarker then d.raidMarker:Hide() end
            return
        end
        if d.raidMarker then
            local idx = GetRaidTargetIndex(unit)
            if idx then
                if issecretvalue(idx) then
                    d.raidMarker:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
                    if d.raidMarker.SetSpriteSheetCell then
                        pcall(d.raidMarker.SetSpriteSheetCell, d.raidMarker, idx, 4, 4, 64, 64)
                    end
                    d.raidMarker:Show()
                elseif RAID_MARKER_TEXCOORDS[idx] then
                    local tc = RAID_MARKER_TEXCOORDS[idx]
                    d.raidMarker:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
                    d.raidMarker:Show()
                else
                    d.raidMarker:Hide()
                end
            else
                d.raidMarker:Hide()
            end
        end
    end
    for unit, btn in pairs(unitToButton) do updateMarker(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do updateMarker(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do updateMarker(unit, btn) end
end

-- Lightweight: repaints the border of the buttons whose target state flipped (for PLAYER_TARGET_CHANGED)
ns._UpdateTargetBorders = function()
    local function updateTarget(unit, btn)
        local d = GetFFD(btn)
        local isTarget = UnitIsUnit(unit, "target")
        local newTarget = (not issecretvalue(isTarget) and isTarget) and true or false
        if newTarget ~= d._isTarget then
            d._isTarget = newTarget
            if d.ApplyBorderColor then d.ApplyBorderColor() end
        end
    end
    for unit, btn in pairs(unitToButton) do updateTarget(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do updateTarget(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do updateTarget(unit, btn) end
end

-- Lightweight: role icons only. Driven by combat transitions so the "Hide In Combat" cog
-- suppresses/restores without a full repaint. Texture Show/Hide is combat-legal.
ns._UpdateRoleIcons = function()
    local function updateRole(unit, btn)
        local d = GetFFD(btn)
        if not d.roleIcon then return end
        local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
        ns._UpdateRoleIcon(d, s, unit)
    end
    for unit, btn in pairs(unitToButton) do updateRole(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do updateRole(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do updateRole(unit, btn) end
end

-- Your own spec changed, and your role with it (ns._ResolvePowerRole): the
-- role-gated state of your own buttons on screen, nobody else's.
ns._RefreshOwnRole = function()
    for _, map in ipairs({ unitToButton, ns._partyUnitToButton, ns._xfUnitToButton }) do
        for unit, btn in pairs(map) do
            local own = UnitIsUnit(unit, "player")
            if not issecretvalue(own) and own and btn:IsVisible() then
                local d = GetFFD(btn)
                local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
                ns._RefreshRosterState(btn, d, s, unit)
            end
        end
    end
end

-- Lightweight: refresh leader/assistant icons only (combat transitions; "Show
-- In Combat" cog) without a full repaint. Texture Show/Hide is combat-legal.
ns._UpdateLeaderIcons = function()
    local function updateLeader(unit, btn)
        local d = GetFFD(btn)
        if not d.leaderIcon then return end
        local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
        ns._UpdateLeaderIcon(d, s, unit)
    end
    for unit, btn in pairs(unitToButton) do updateLeader(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do updateLeader(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do updateLeader(unit, btn) end
end

-- Lightweight: refresh combat icons only (UNIT_FLAGS flips + combat
-- transitions). Texture Show/Hide is combat-legal, safe from PLAYER_REGEN_DISABLED.
ns._UpdateCombatIcons = function()
    local function updateCombat(unit, btn)
        local d = GetFFD(btn)
        if not d.combatIcon then return end
        local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
        ns._UpdateCombatIcon(d, s, unit)
    end
    for unit, btn in pairs(unitToButton) do updateCombat(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do updateCombat(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do updateCombat(unit, btn) end
end

-- Single-unit combat icon refresh for UNIT_FLAGS routing (raid + party).
ns._UpdateCombatIconFor = function(unit, btn)
    local d = GetFFD(btn)
    if not d.combatIcon then return end
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    ns._UpdateCombatIcon(d, s, unit)
end

-- True when the combat icon is enabled anywhere (raid or effective party); skips all combat-icon work while off.
ns._CombatIconEnabled = function()
    if not (db and db.profile) then return false end
    if db.profile.showCombatIndicator then return true end
    if ns._partyProxy.showCombatIndicator then return true end
    return false
end

-- UNIT_FLAGS on the per-unit trackers ONLY while the combat icon is enabled (raid key; party
-- effective key): off = no tracker listens, zero event code for a disabled feature (SyncSplitEvent
-- above). Called from ReloadFrames, ReloadPartyFrames and once after the trackers are built.
ns.UpdateCombatEventRegistration = function()
    SyncSplitEvent("UNIT_FLAGS", "showCombatIndicator")
end

-- Lightweight health-only update for UNIT_HEALTH / UNIT_MAXHEALTH. Skips power/name/role/leader/marker/target/threat -- each has its own event path.
-- Status text (DEAD / OFFLINE / AFK), the ONE painter for both the full paint and
-- the UNIT_HEALTH path. State + color stamped: text/color/visibility re-apply
-- only on a real transition (0 hidden, 1 offline, 2 dead, 3 AFK); the stamp is
-- the on-screen state, so it stays valid across occupants and across the two
-- paths. The rez check runs only for dead units: a live unit can never carry an
-- incoming resurrection (the offer latch also requires dead), so the C probe is
-- skipped for the alive majority -- the same shape as Blizzard's
-- CompactUnitFrame, which never probes rez from its UNIT_HEALTH path.
ns._PaintStatusText = function(d, s, unit, connected, deadOrGhost)
    local statusText = d.statusText
    if not statusText then return end
    local stc = s.statusTextColor or { r = 1, g = 1, b = 1 }
    local st
    if s.statusTextPosition == "none" then
        st = 0
    elseif deadOrGhost and s.showIncomingRez and ns._RFRezShown(unit) then
        -- Being resurrected: hide the status text so the incoming-rez icon isn't covered.
        st = 0
    elseif not connected then
        st = 1
    elseif deadOrGhost then
        st = 2
    else
        local afk
        if s.statusShowAFK and UnitIsAFK then
            afk = UnitIsAFK(unit)
            if issecretvalue(afk) then afk = nil end
        end
        st = afk and 3 or 0
    end
    if d._stSt ~= st or d._stR ~= stc.r or d._stG ~= stc.g or d._stB ~= stc.b then
        d._stSt, d._stR, d._stG, d._stB = st, stc.r, stc.g, stc.b
        if st == 0 then
            statusText:Hide()
        else
            local L = ns.EllesmereUI.L
            statusText:SetText(st == 1 and L("OFFLINE") or st == 2 and L("DEAD") or L("AFK"))
            statusText:SetTextColor(stc.r, stc.g, stc.b)
            statusText:Show()
        end
    end
end

ns._UpdateButtonHealth = function(button, unit)
    -- Dispatchers pass the event's unit token (a unit that just fired an event
    -- exists -- no probe); rare callers omit it and pay the existence check.
    if not unit then
        unit = button:GetAttribute("unit")
        if not unit or not UnitExists(unit) then return end
    end
    local d = GetFFD(button)
    if not d.styled then return end
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile

    local health = d.health
    local pct = GetSafeHealthPercent(unit)
    local connected = UnitIsConnected(unit)
    local deadOrGhost = UnitIsDeadOrGhost(unit)

    -- Health bar
    if health then
        -- The bar is always a percent bar; its range never changes after the
        -- first application.
        if not d._hb100 then d._hb100 = true; health:SetMinMaxValues(0, 100) end
        local smooth = s.smoothBars and Enum and Enum.StatusBarInterpolation
            and Enum.StatusBarInterpolation.ExponentialEaseOut
        -- Missing health under Inverted Fill, every unit (see UpdateButton).
        local barPct = pct
        if health._euiInv then
            barPct = deadOrGhost and 100 or GetSafeHealthPercent(unit, true)
        end
        if smooth then
            health:SetValue(barPct, smooth)
        else
            health:SetValue(barPct)
        end
        -- Fill color: dead/offline ticks skip this entirely (_ApplyHealthBg
        -- owns the gray tint and clears the stamp on the transition). The
        -- curve modes recolor with health, so they apply every tick; static
        -- modes stamp the applied color and re-run only on a real change
        -- (every static-mode component is a plain value by construction).
        if connected and not deadOrGhost then
            local mode = s.healthColorMode
            local r, g, b
            if mode == nil or mode == "class" then
                -- Class color is identity, not health: resolve the class token
                -- once per occupant and reuse it per tick. Cleared on unit
                -- assignment, UNIT_NAME_UPDATE and UNIT_CONNECTION -- the edges
                -- Blizzard's CompactUnitFrame recolors on -- so it can never
                -- outlive the person behind the token. A secret token (identity
                -- restricted) is never cached: fail open to the per-tick read
                -- and the neutral gray, exactly as before.
                local tok = d._clsTok
                if not tok then
                    local _, ct = UnitClass(unit)
                    if ct and not issecretvalue(ct) then
                        tok = ct
                        d._clsTok = ct
                    end
                end
                local cc = tok and ns.EllesmereUI.GetClassColor(tok)
                if cc then r, g, b = cc.r, cc.g, cc.b else r, g, b = 0.5, 0.5, 0.5 end
            else
                r, g, b = GetHealthColor(unit, s)
            end
            if mode == "classic" or mode == "customDynamic" or mode == "classReactive" then
                local a = ns.RF_SetHealthFillAlpha(health, (s.healthBarOpacity or 100) / 100, true)
                health:SetStatusBarColor(r, g, b, a)
            else
                -- 4th return of GetDarkModeFill() is the Dark Mode Fill Opacity.
                local a = (mode == "dark") and select(4, ns.EllesmereUI.GetDarkModeFill()) or (s.healthBarOpacity or 100) / 100
                if d._hcR ~= r or d._hcG ~= g or d._hcB ~= b or d._hcA ~= a or d._hcM ~= mode then
                    d._hcR, d._hcG, d._hcB, d._hcA, d._hcM = r, g, b, a, mode
                    if mode == "dark" then
                        health:SetStatusBarColor(r, g, b, 1)
                        ns.RF_SetHealthFillAlpha(health, a, false)
                    else
                        a = ns.RF_SetHealthFillAlpha(health, a, true)
                        ns.RF_PaintHealthFill(health, s, mode, r, g, b, a, d, unit)
                    end
                end
            end
        end
    end

    -- The texts: Health and Heal Absorb Text, Power Text's dead/offline edge (death
    -- and resurrection need not move a power value) and the Custom texts reading health.
    -- One field read while the button's texts have none of them.
    local tp = d._txP
    if tp and tp.tick then ns.RF_TextHealth(d, unit, pct, deadOrGhost or not connected) end

    -- Status text (dead/ghost state changes with health)
    ns._PaintStatusText(d, s, unit, connected, deadOrGhost)

    -- Background + dead/offline tint. This path owns death/resurrect transitions
    -- arriving via UNIT_HEALTH, so it runs per tick (state-stamped inside).
    ns._ApplyHealthBg(d, health, s, unit, connected, deadOrGhost)

    -- Debuff Manager dead-corpse swap rides the same ownership: one field read
    -- for every button without a qualifying config.
    if d.dmDeadSwap then ns.DM_DeadEdge(d, unit) end
end

-- Two-step max-health landing (max first, value after): one next-frame re-read
-- settles torn numbers; the flag collapses a raid-wide change to one pass per
-- button (canonical story: UF engine RESETTLE_EVENTS). Flag lives in FFD --
-- header children never carry insecure keys.
ns._ResettleButtonHealth = function(button)
    local d = GetFFD(button)
    if d.hpResettle then return end
    d.hpResettle = true
    C_Timer.After(0, function()
        d.hpResettle = nil
        if button:IsVisible() then ns._UpdateButtonHealth(button) end
    end)
end

I.RebuildUnitMap, I.UpdateAllButtons = RebuildUnitMap, UpdateAllButtons
I.UpdateButton, I.UpdateReadyCheck, I.UpdateDistance = UpdateButton, UpdateReadyCheck, UpdateDistance
I.broken = false
