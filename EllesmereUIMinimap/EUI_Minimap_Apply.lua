if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Minimap_Apply.lua
--
--  ApplyMinimap, the full apply pass.
--  Reads the earlier Minimap files through ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIMinimap.lua or an earlier EUI_Minimap_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local EBS, flyoutOwnedFrames = I.EBS, I.flyoutOwnedFrames
local GetBorderStyleColor, GetFFD = I.GetBorderStyleColor, I.GetFFD
local minimapDecorations, PP, QueueApplyAll = I.minimapDecorations, I.PP, I.QueueApplyAll
local TEMP_DISABLED, BuildFlyoutContents = I.TEMP_DISABLED, I.BuildFlyoutContents
local CollectFlyoutButtons, CreateFlyoutToggle = I.CollectFlyoutButtons, I.CreateFlyoutToggle
local HideFlyoutPanel, InvalidateFlyout = I.HideFlyoutPanel, I.InvalidateFlyout
local ApplyMinimapFont, GetCoordsModePos = I.ApplyMinimapFont, I.GetCoordsModePos
local GetDescColor, GetElementModes = I.GetDescColor, I.GetElementModes
local MAP_POS_ANCHORS, RefreshClockCVars = I.MAP_POS_ANCHORS, I.RefreshClockCVars
local ResolveElementAnchor, UpdateClock = I.ResolveElementAnchor, I.UpdateClock
local UpdateCoords, UpdateLocation = I.UpdateCoords, I.UpdateLocation
local HideAllMinimapButtons = I.HideAllMinimapButtons
local RestartZoomResetTimer, SaveZoomLevel = I.RestartZoomResetTimer, I.SaveZoomLevel
local HideVaultTooltip, ShowVaultTooltip = I.HideVaultTooltip, I.ShowVaultTooltip
local GetCalendarLockoutEntries = I.GetCalendarLockoutEntries
local HideCalendarTooltip, ShowCalendarTooltip = I.HideCalendarTooltip, I.ShowCalendarTooltip
local ApplyOmniumFolio, CaptureBlizzardMinimap = I.ApplyOmniumFolio, I.CaptureBlizzardMinimap
local LayoutIndicatorFrames = I.LayoutIndicatorFrames
local SyncIndicatorVisibility, DesiredMapParent = I.SyncIndicatorVisibility, I.DesiredMapParent

-- The setters are called as I.Set<Name> in this file: ApplyMinimap is close to
-- Lua's limit of 60 upvalues per function, and I costs one where a local per
-- setter costs six.

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._internals, which hands the value to every copy.
local flyoutToggle
I.flyoutToggleSetters[#I.flyoutToggleSetters + 1] = function(v) flyoutToggle = v end
local flyoutPanel
I.flyoutPanelSetters[#I.flyoutPanelSetters + 1] = function(v) flyoutPanel = v end
local coordFrame
I.coordFrameSetters[#I.coordFrameSetters + 1] = function(v) coordFrame = v end
local coordTicker
I.coordTickerSetters[#I.coordTickerSetters + 1] = function(v) coordTicker = v end
-- The clock, zone text and FPS readout sit this far above the map: other addons
-- pin their minimap icons at fixed frame levels around 2000, and icons above the
-- text would cover it. A field, not a local: ApplyMinimap is near the upvalue cap.
EBS._INFO_TEXT_LEVEL = 2100
-- A middle click on the map: the micro menu, under Open Micro Menu on Middle
-- Click (read live). Run by the interceptor over the map and by the clock and
-- the FPS readout, which sit above the interceptor and would take the click.
function EBS._MapMiddleClick()
    if not EBS._ToggleMicroMenu then return end
    local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    if mp and mp.openMicroMenuOnMiddleClick == false then return end
    EBS._ToggleMicroMenu()
end

-- The border's Gradient (borderGradientEnabled / borderGradientDir /
-- borderGradientColor, off by default): from the border color to the
-- Gradient color. Square and Rectangular paint it through the border engine's
-- painter for the style (none for a style without one); the Circle disc is a
-- texture of ours and takes EllesmereUI.Gradient. The Textured Circle ring and
-- the clock and zone edge boxes keep the flat border color. Fields, not
-- locals: ApplyMinimap is near the upvalue cap.
-- The engine painter while the Gradient applies to the square border, else nil.
function EBS._BorderGradientPainter(p)
    if not p.borderGradientEnabled then return nil end
    local style = p.borderTexture
    -- Unset or empty draws Solid (ApplyBorderStyle).
    return EllesmereUI.GetBorderGradientPainter((style ~= nil and style ~= "") and style or "solid")
end
-- The direction and the end color: the picked one, or with an End mode
-- (borderGradientEndMode: "class" / "accent", unset = the picked color) the
-- player's class or accent color, resolved at each paint (an apply, or the
-- accent callback below).
function EBS._BorderGradientEnd(p)
    local c = p.borderGradientColor
    local er, eg, eb = c and c.r or 0.20, c and c.g or 0.20, c and c.b or 0.80
    local endMode = p.borderGradientEndMode
    if endMode then er, eg, eb = EllesmereUI.GradientEndColor(endMode, nil, nil, er, eg, eb) end
    return p.borderGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL", er, eg, eb
end
-- The border's color or its Gradient's end follows the accent (the accent
-- callback repaints it on an accent change).
function EBS._BorderFollowsAccent(p)
    if p.useClassColor and not p.borderUseClassColor then return true end
    return (p.borderGradientEnabled and p.borderGradientEndMode == "accent") and true or false
end
-- The square border host's color after ApplyBorderStyle drew it (flat = nil)
-- or on an accent change (flat = true: the flat color is written here when
-- no Gradient applies).
function EBS._PaintSquareBorder(host, p, r, g, b, a, flat)
    local paint = EBS._BorderGradientPainter(p)
    if paint then
        local dir, er, eg, eb = EBS._BorderGradientEnd(p)
        if paint(host, r, g, b, er, eg, eb, a, dir) then return end
    end
    if flat then EllesmereUI.SetBorderStyleColor(host, r, g, b, a) end
end
-- The Circle disc's tint: its Gradient (memoized: an unchanged apply writes
-- nothing), or the flat color. The disc's only color writers are here.
function EBS._PaintCircleBorder(tex, p, r, g, b)
    local G = EllesmereUI.Gradient
    if p.borderGradientEnabled then
        local dir, er, eg, eb = EBS._BorderGradientEnd(p)
        G.Paint(tex, dir, r, g, b, 1, er, eg, eb, 1)
        return
    end
    tex:SetVertexColor(r, g, b, 1)
    G.Forget(tex)
end
local clockFrame
I.clockFrameSetters[#I.clockFrameSetters + 1] = function(v) clockFrame = v end
local clockBg
I.clockBgSetters[#I.clockBgSetters + 1] = function(v) clockBg = v end
local locationFrame
I.locationFrameSetters[#I.locationFrameSetters + 1] = function(v) locationFrame = v end
local locationBg
I.locationBgSetters[#I.locationBgSetters + 1] = function(v) locationBg = v end

local clockTicker
local fpsBg
local diffTextFrame

-- The group toggle shows while a grouped addon button exists, unless it is
-- hidden in Show Extra Buttons. Run by the apply and the late-button pass. A
-- field, not a local: ApplyMinimap is near the upvalue cap.
function EBS._SyncGroupToggle()
    if not flyoutToggle then return end
    local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    local hide = mp and mp.hideExtraBtns and mp.hideExtraBtns.groupButton
    if #CollectFlyoutButtons() > 0 and not hide then
        flyoutToggle:Show()
    else
        flyoutToggle:Hide()
    end
end

-- Addon buttons that turn up after the apply: another addon loading, a
-- LibDBIcon button made late, a loading screen. The scan runs again, and only
-- when the collected set or the solo button moved are the group toggle, the
-- button row and an open flyout laid out again (the full apply never runs
-- for it). In combat it waits for the fight to end.
local cachedAddonButtons = I.cachedAddonButtons
local lateSeen = {}  -- the collected set before the scan, reused
local lateForce = false  -- lay the row out even with the same set (_EBS_RelayoutAddonButtons)
local LateButtonPass
LateButtonPass = function()
    if TEMP_DISABLED.minimap then return end
    local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    if not (mp and mp.enabled) then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("LateButtons", LateButtonPass)
        return
    end
    wipe(lateSeen)
    local before, solo = #cachedAddonButtons, EBS._soloAddonButton
    for i = 1, before do lateSeen[cachedAddonButtons[i]] = true end
    HideAllMinimapButtons()
    local moved = lateForce or #cachedAddonButtons ~= before or EBS._soloAddonButton ~= solo
    lateForce = false
    if not moved then
        for i = 1, #cachedAddonButtons do
            if not lateSeen[cachedAddonButtons[i]] then moved = true; break end
        end
    end
    wipe(lateSeen)
    if not moved then return end
    InvalidateFlyout()
    EBS._SyncGroupToggle()
    local s = EBS._MapShape(mp)
    LayoutIndicatorFrames(Minimap, mp, s == "circle" or s == "textured_circle")
    if flyoutPanel and flyoutPanel:IsShown() then BuildFlyoutContents() end
end

-- One pass for a burst of requests (an addon can make its button a moment
-- after it loads).
local latePending = false
local function RunLateButtonPass()
    latePending = false
    LateButtonPass()
end
local function RequestLateButtonPass()
    if latePending then return end
    latePending = true
    C_Timer.After(0.1, RunLateButtonPass)
end

-- LibDBIcon tells when it makes a button (its LibDBIcon_IconCreated callback),
-- so a button made after the apply is collected at once. The library can
-- arrive with a load-on-demand addon: every addon load looks again until it
-- is found.
local ldbiOwner, ldbiHooked = {}, false
local function HookLibDBIcon()
    if ldbiHooked then return end
    local lib = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (lib and lib.RegisterCallback) then return end
    ldbiHooked = true
    lib.RegisterCallback(ldbiOwner, "LibDBIcon_IconCreated", RequestLateButtonPass)
end

local lateButtonWatch
function EBS._WatchLateButtons()
    HookLibDBIcon()
    if lateButtonWatch then return end
    lateButtonWatch = CreateFrame("Frame")
    lateButtonWatch:RegisterEvent("ADDON_LOADED")
    lateButtonWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
    lateButtonWatch:SetScript("OnEvent", function(_, event)
        if event == "ADDON_LOADED" then HookLibDBIcon() end
        RequestLateButtonPass()
    end)
end

-- For another suite module's minimap button (Forever Essentials' Biome Gear
-- Button): the late pass after it shows or hides it, laying the row out even
-- with the same set (nothing before the first apply, which collects it anyway),
-- and whether this module places the button now (it then leaves it alone).
_G._EBS_RelayoutAddonButtons = function()
    if not lateButtonWatch then return end
    lateForce = true
    RequestLateButtonPass()
end
_G._EBS_ManagesAddonButton = function(btn)
    if TEMP_DISABLED.minimap or not lateButtonWatch then return false end
    local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    return (mp and mp.enabled and _G._EBS_AddonVisible[btn] ~= nil) and true or false
end

-- Set while Blizzard's Toggle Minimap key has hidden the map (the hook, in EUI_Minimap_Lifecycle.lua, sits below
-- UpdateMinimapVisibility); every visibility pass then keeps the map hidden.
local _mmKeyHidden
I.mmKeyHiddenSetters[#I.mmKeyHiddenSetters + 1] = function(v) _mmKeyHidden = v end

local function ApplyMinimap()
    if TEMP_DISABLED.minimap then return end
    if InCombatLockdown() then QueueApplyAll(); return end

    local p = EBS.db.profile.minimap
    p.enabled = true
    local blizz = EBS._MinimapBlizz()

    -- Rotate Minimap: enforce the CVar to match our setting (out of combat only).
    EllesmereUI.SetCVar("rotateMinimap", p.rotateMinimap and "1" or "0", "EllesmereUIMinimap")
    -- Icon Size: nothing while unset (Edit Mode's value stands).
    EBS._ApplyMinimapIconScale()

    local minimap = Minimap
    if not minimap then return end

    if not p.enabled then
        -- Untouched this session: do nothing (zero interference with other addons).
        if not GetFFD(minimap).active then return end
        -- Was active, now disabled: only a reload hands control back to Blizzard cleanly; the options toggle prompts for it.
        return
    end

    -- Ensure Blizzard_TimeManager is loaded so GameTimeFrame (calendar) exists
    if not _G.GameTimeFrame and C_AddOns and C_AddOns.LoadAddOn then
        C_AddOns.LoadAddOn("Blizzard_TimeManager")
    end

    -- Snapshot Blizzard's native size/position before we modify anything
    CaptureBlizzardMinimap()

    -- Reparent out of MinimapCluster so its layout cannot override our size, and so the
    -- native render is clipped by the frame we own rather than by Blizzard's cluster.
    -- Deferred via C_Timer.After(0) to avoid tainting the secure frame environment when
    -- ApplyMinimap fires during a ShowUIPanel/World Map open -- that taint causes
    -- ADDON_ACTION_BLOCKED when the dungeon pin data provider later calls the protected SetPropagateMouseClicks() on map pins.
    local needsClusterHide = MinimapCluster and MinimapCluster:IsShown()
    -- A cropped canvas's parent is built later in this pass, so the first crop has
    -- to schedule the reparent on the layout frame's absence.
    local needsReparent = minimap:GetParent() ~= DesiredMapParent(minimap)
        or (EBS._MapCrop(p, p.mapSize or 140) > 0 and not GetFFD(minimap).layoutFrame)
    if needsReparent or needsClusterHide then
        C_Timer.After(0, function()
            if InCombatLockdown() then QueueApplyAll(); return end
            local want = DesiredMapParent(minimap)
            if minimap:GetParent() ~= want then
                minimap:SetParent(want)
            end
            if needsClusterHide and MinimapCluster then
                MinimapCluster:SetAlpha(0)
                MinimapCluster:EnableMouse(false)
            end
            -- The cluster's Edit Mode selection box ignores that alpha.
            EBS._SuppressMinimapSelection()
        end)
    end
    -- Blizzard reparents the minimap during housing transitions and other events; hook SetParent to force it back.
    if not GetFFD(minimap).parentGuard then
        GetFFD(minimap).parentGuard = true
        hooksecurefunc(minimap, "SetParent", function()
            local want = DesiredMapParent(minimap)
            if minimap:GetParent() ~= want then
                if InCombatLockdown() then
                    -- Dropping it would leave the map parented to -- and clipped by --
                    -- whatever reparented it (the cluster, on a battleground or housing
                    -- transition) for the rest of the session.
                    QueueApplyAll()
                else
                    minimap:SetParent(want)
                end
            end
        end)
        -- Lock strata/level so Blizzard can't change them during transitions
        if minimap.SetFixedFrameStrata then minimap:SetFixedFrameStrata(true) end
        if minimap.SetFixedFrameLevel then minimap:SetFixedFrameLevel(true) end
    end
    -- Visibility-aware terminal: an unconditional Show() here would force-show the
    -- minimap for a frame on EVERY rebuild (blink at visibility never/mouseover, e.g.
    -- settings-override transitions), before the deferred sweep corrects it. Render the profile's visibility directly instead.
    do
        local vis = EllesmereUI.EvalVisibility and p and EllesmereUI.EvalVisibility(p)
        -- Opacity in every state: a hidden map carries it into its next Show().
        EBS._WriteMapAlpha(minimap, p)
        if _mmKeyHidden then
            minimap:Hide()
        elseif not EllesmereUI.EvalVisibility or vis == true then
            minimap:Show()
        elseif vis == "mouseover" then
            -- Idle state is a real Hide(), not alpha 0 -- see UpdateMinimapVisibility.
            if EBS._MapHovered(minimap) then minimap:Show() else minimap:Hide() end
        elseif vis then
            minimap:Show()
        else
            minimap:Hide()
        end
    end

    -- Middle-click interceptor: transparent frame over the minimap passing left/right
    -- clicks through but routing middle-click to our micro menu instead of the ping
    -- (zero taint risk). Also the SQUARE mouse surface: the Minimap's own hit region
    -- stays circular, so wheel zoom dies in the square skin's corners -- this overlay covers the full rect and handles the wheel there.
    if not GetFFD(minimap).pingBlocker then
        local blocker = CreateFrame("Frame", nil, minimap)
        blocker:SetAllPoints()
        blocker:SetFrameLevel(minimap:GetFrameLevel() + 10)
        blocker:SetPassThroughButtons("LeftButton", "RightButton")
        blocker:SetPropagateMouseMotion(true)
        blocker:SetScript("OnMouseUp", function(_, btn)
            if btn == "MiddleButton" then EBS._MapMiddleClick() end
        end)
        blocker:SetScript("OnMouseWheel", function(_, delta)
            local mp = EBS.db and EBS.db.profile.minimap
            if not mp or not mp.scrollZoom then return end
            local zoom = minimap:GetZoom()
            if delta > 0 then
                zoom = min(zoom + 1, 5)
            else
                zoom = max(zoom - 1, 0)
            end
            minimap:SetZoom(zoom)
            SaveZoomLevel()
            RestartZoomResetTimer()
        end)
        -- Map-region hover reveal, entry-path-proof: the Minimap's motion focus follows
        -- its CIRCULAR hit region, so entering the square skin through a corner (or
        -- directly onto an unhooked child) never fires its OnEnter. This overlay covers
        -- the FULL rect and, with SetPropagateMouseMotion, gets enter/leave while still
        -- passing motion through (_HVRevealMapHover self-guards via region + dedupe).
        blocker:HookScript("OnEnter", function()
            if EBS._HVRevealMapHover then EBS._HVRevealMapHover() end
        end)
        GetFFD(minimap).pingBlocker = blocker
    end

    for _, name in ipairs(minimapDecorations) do
        local frame = _G[name]
        -- Blizzard Style keeps the stock compass ring (placed once the map has
        -- its size); Classic WoW UI draws its own ring and hides it like EUI.
        if frame and not (blizz and not EBS._MinimapClassic() and name == "MinimapCompassTexture") then frame:Hide() end
    end
    -- WoW Forever's Rotate Minimap shows a fixed ring under the compass, and
    -- Blizzard re-shows it on every rotate change without touching its alpha;
    -- the looks that hide the compass keep it invisible the same way.
    if EllesmereUI.IS_FOREVER and EBS._MinimapStyle() ~= "blizzard" then
        local underlay = _G.MinimapCompassTextureUnderlay
        if underlay then underlay:SetAlpha(0) end
    end
    -- The addon compartment is placed (or parked) by EBS._ApplyAddonCompartment
    -- at the end of this pass, once the map has its final size and position.

    -- The stock map is round and Forever Square square; the stored shape waits for the EUI look.
    local shape = EBS._MapShape(p)
    local isCircle = (shape == "circle" or shape == "textured_circle")
    local isRectangular = (shape == "rectangular")

    if GetFFD(minimap).bg then GetFFD(minimap).bg:SetAlpha(0) end

    local r, g, b, borderA = GetBorderStyleColor(p)
    -- Hide the circular quest area ring on square minimaps
    if minimap.SetArchBlobRingScalar then
        minimap:SetArchBlobRingScalar(isCircle and 1 or 0)
    end
    if minimap.SetQuestBlobRingScalar then
        minimap:SetQuestBlobRingScalar(isCircle and 1 or 0)
    end

    minimap:SetScale(1.0)
    local mapSize = p.mapSize or 140
    -- Blizzard's map projection and native player arrow require a square Minimap
    -- canvas. Rectangular mode therefore crops that square canvas with a centered
    -- 4:3 mask; resizing the Blizzard frame itself makes the terrain slide away
    -- from the arrow as zoom changes. A square frame's title bar crops it the same
    -- way, with the crop mask cut for its size (EBS._MapCrop).
    minimap:SetSize(mapSize, mapSize)
    local crop, cropMask = EBS._MapCrop(p, mapSize)
    local maskID = isCircle and 186178 or cropMask or 130937
if not blizz and not EBS._fvSquare and (shape == "square" or isRectangular)
       and EllesmereUI.RoundedStyleOK and EllesmereUI.RoundedStyleOK(p.borderTexture or "solid") then
        local cr = p.borderCornerRadius or 0
        local corners = p.borderCornerSides
        if corners == nil then corners = 15 end
        if cr > 0 and corners > 0 then
            local target = cr * 256 / mapSize
            local steps = { 3, 6, 9, 12, 16, 20, 26, 34 }
            local best, bestDiff = steps[1], math.abs(target - steps[1])
            for i = 2, #steps do
                local d = math.abs(target - steps[i])
                if d < bestDiff then best, bestDiff = steps[i], d end
            end
            local prefix = isRectangular and "minimap-rect-rounded" or "minimap-rounded"
            maskID = ("Interface\\AddOns\\EllesmereUIMinimap\\Media\\rounded\\%s-%d-%d.tga"):format(prefix, best, corners)
        end
    end
    minimap:SetMaskTexture(maskID)
    -- Minimap button libraries and map pins read this global to place their
    -- buttons and pins on the map's edge; the 4:3 crop keeps square corners.
    -- Leave a definition another addon made alone.
    if GetMinimapShape == nil or GetMinimapShape == EBS._shapeFn then
        local mapShapeName = isCircle and "ROUND" or "SQUARE"
        if EBS._shapeName ~= mapShapeName then
            EBS._shapeName = mapShapeName
            EBS._shapeFn = function() return mapShapeName end
            GetMinimapShape = EBS._shapeFn
        end
    end
    minimap:SetHitRectInsets(0, 0, crop, crop)
    EBS._ApplyPinCrop(mapSize, crop)
    if crop > 0 and not GetFFD(minimap).layoutFrame then
        local layout = CreateFrame("Frame", nil, UIParent)
        layout:EnableMouse(false)
        GetFFD(minimap).layoutFrame = layout
    end
    do
        local layout = GetFFD(minimap).layoutFrame
        if layout then
            -- Re-anchored every pass for the reason the border host below is: this
            -- anchor spans the deferred SetParent that hangs the canvas off it.
            layout:ClearAllPoints()
            layout:SetPoint("CENTER", minimap, "CENTER")
            layout:SetSize(mapSize, mapSize - 2 * crop)
            layout:SetFrameLevel(minimap:GetFrameLevel())
        end
    end
    do
        local blocker = GetFFD(minimap).pingBlocker
        if blocker then
            blocker:ClearAllPoints()
            blocker:SetAllPoints(GetFFD(minimap).layoutFrame or minimap)
        end
    end

    if blizz then
        -- Stock styles: the stock chrome (compass ring + top bar, or the vanilla
        -- ring + banner) instead of any EUI border.
        if EBS._MinimapClassic() then
            EBS._ApplyClassicMinimapChrome(minimap, mapSize)
        else
            EBS._ApplyBlizzMinimapChrome(minimap, mapSize)
            if EllesmereUI.IS_FOREVER and EBS._MinimapForever() then EBS._ApplyForeverDiel(minimap, mapSize) end
            -- WoW Forever: a queue eye Action Bars parks on the ring follows a
            -- resize (its anchor on the map already follows a move).
            if EllesmereUI.IS_FOREVER then
                local ab = EllesmereUI._ModuleNS.EllesmereUIActionBars
                if ab then ab.AB_ForeverEyeRelayout() end
            end
        end
        -- Zone Text Style None: no empty top bar. Alpha, not Hide: the bar's
        -- buttons and the map's hover test still use the frame.
        local _, zoneMode = GetElementModes(p)
        GetFFD(minimap).blizzHeader:SetAlpha(zoneMode == "none" and 0 or 1)
        if GetFFD(minimap).borderHost then GetFFD(minimap).borderHost:Hide() end
        if GetFFD(minimap).circBorder then GetFFD(minimap).circBorder:Hide() end
        if GetFFD(minimap).texCircBorder then GetFFD(minimap).texCircBorder:Hide() end
    elseif EBS._fvSquare then
        -- A square frame on the Forever client (the WoW Forever look's heavy
        -- bronze frame, or Blizzard Style's slim line) in place of the
        -- EllesmereUI border (latched for the session, so no EUI border is
        -- ever built beside it).
        EBS._ApplyForeverSquare(minimap)
    elseif not isCircle then
        -- Square / Rectangular: shared border-style engine (solid = PP strips, textured =
        -- BackdropTemplate) on a dedicated host frame -- the engine shows/hides the host
        -- freely, so it must never be the Minimap itself.
        local bs = p.borderSize or 1
        local host = GetFFD(minimap).borderHost
        if not host then
            host = CreateFrame("Frame", nil, minimap)
            host:EnableMouse(false)
            GetFFD(minimap).borderHost = host
        end
        -- Re-anchor on EVERY apply, not just create: this pass queues the Minimap's
        -- reparent to UIParent a frame out (above), and a host anchored across that
        -- reparent keeps its stored points while the engine never resolves them --
        -- GetPoint still reports valid TOPLEFT/BOTTOMRIGHT, but the host comes out 0x0
        -- with IsRectValid false (draws nothing while every other property reads
        -- healthy) -- which is why this presented as a border setting that would not
        -- survive a reload even though the stored value was never lost; anchoring only at
        -- creation made it permanent for the session, tracking how much else was loading
        -- at login rather than the actual setting. Re-setting the points forces a layout recompute; harmless no-op otherwise.
        host:ClearAllPoints()
        host:SetAllPoints(GetFFD(minimap).layoutFrame or minimap)
        -- Same level as the minimap keeps the border under all child buttons; Show Behind drops it under the map surface for the Shadow style.
        host:SetFrameLevel(p.borderBehind and math.max(0, minimap:GetFrameLevel() - 1) or minimap:GetFrameLevel())
        host:SetAlpha(1)
        -- Exact size beside the legacy step (nil = the legacy path unchanged).
        local px = EllesmereUI.BorderPx(p.borderSizePx, bs, p.borderTexture or "solid")
        -- The Gradient, when on, stays through the restyle and is painted over it.
        EllesmereUI.ApplyBorderStyle(host, bs, r, g, b, borderA,
            p.borderTexture or "solid",
            p.borderTextureOffset, p.borderTextureOffsetY,
            p.borderTextureShiftX, p.borderTextureShiftY,
            "minimap", bs, nil, px, EBS._BorderGradientPainter(p) and true or nil)
        EBS._PaintSquareBorder(host, p, r, g, b, borderA)
        if EllesmereUI.RoundCorners then
            local cr = p.borderCornerRadius or 0
            EllesmereUI.RoundCorners(host, cr, {
                style = p.borderTexture or "solid",
                border = host,
                rect = host,
                corners = p.borderCornerSides,
                roots = {},
            })
        end
        if GetFFD(minimap).circBorder then GetFFD(minimap).circBorder:Hide() end
        if GetFFD(minimap).texCircBorder then GetFFD(minimap).texCircBorder:Hide() end
    elseif p.shape == "circle" then
        -- Circle: solid colored disc behind the minimap, slightly larger = border ring
        if GetFFD(minimap).borderHost then GetFFD(minimap).borderHost:Hide() end
        if not GetFFD(minimap).circBorder then
            local disc = CreateFrame("Frame", nil, minimap)
            disc:SetFrameLevel(minimap:GetFrameLevel() - 1)
            local tex = disc:CreateTexture(nil, "BACKGROUND")
            tex:SetAllPoints(disc)
            tex:SetTexture("Interface\\Common\\CommonMaskCircle")
            disc._tex = tex
            GetFFD(minimap).circBorder = disc
        end
        local bs = p.borderSize or 1
        local circBorder = GetFFD(minimap).circBorder
        circBorder:ClearAllPoints()
        circBorder:SetPoint("TOPLEFT", minimap, "TOPLEFT", -bs, bs)
        circBorder:SetPoint("BOTTOMRIGHT", minimap, "BOTTOMRIGHT", bs, -bs)
        EBS._PaintCircleBorder(circBorder._tex, p, r, g, b)
        circBorder:Show()
        if GetFFD(minimap).texCircBorder then GetFFD(minimap).texCircBorder:Hide() end
    elseif p.shape == "textured_circle" then
        -- Textured Circle: void ring border, hide the solid circle border
        if GetFFD(minimap).borderHost then GetFFD(minimap).borderHost:Hide() end
        if GetFFD(minimap).circBorder then GetFFD(minimap).circBorder:Hide() end
        if not GetFFD(minimap).texCircBorder then
            local ring = minimap:CreateTexture(nil, "OVERLAY", nil, 7)
            ring:SetAtlas("wowlabs_minimapvoid-ring-single")
            GetFFD(minimap).texCircBorder = ring
        end
        local inset = 2
        local texCircBorder = GetFFD(minimap).texCircBorder
        texCircBorder:ClearAllPoints()
        texCircBorder:SetPoint("TOPLEFT", minimap, "TOPLEFT", -inset, inset)
        texCircBorder:SetPoint("BOTTOMRIGHT", minimap, "BOTTOMRIGHT", inset, -inset)
        texCircBorder:SetVertexColor(r, g, b, 1)
        texCircBorder:Show()
    end

    -- Live-update border on accent change, only while the border actually resolves to the accent (accent swatch active, no class color override)
    -- or its Gradient's End mode is the accent. Neither square frame on the Forever client draws an EUI border to recolor.
    if EBS._BorderFollowsAccent(p) and not EBS._fvSquare then
        if not GetFFD(minimap).accentBorderCB then
            GetFFD(minimap).accentBorderCB = function(ar, ag, ab)
                -- Registration outlives mode switches: re-check before recoloring.
                local mp = EBS.db and EBS.db.profile.minimap
                if not mp or not EBS._BorderFollowsAccent(mp) then return end
                -- Only the Gradient's end follows the accent: the start keeps the border's
                -- own color (the painters resolve the new end).
                local accentStart = mp.useClassColor and not mp.borderUseClassColor
                local sr, sg, sb, sa = ar, ag, ab, mp.borderA or 1
                if not accentStart then sr, sg, sb, sa = GetBorderStyleColor(mp) end
                local host = GetFFD(minimap).borderHost
                if host and host:IsShown() then
                    EBS._PaintSquareBorder(host, mp, sr, sg, sb, sa, true)
                end
                local cb = GetFFD(minimap).circBorder
                if cb and cb:IsShown() then
                    EBS._PaintCircleBorder(cb._tex, mp, sr, sg, sb)
                end
                local tcb = GetFFD(minimap).texCircBorder
                if accentStart and tcb and tcb:IsShown() then
                    tcb:SetVertexColor(ar, ag, ab, 1)
                end
            end
        end
        EllesmereUI.RegAccent({ type = "callback", fn = GetFFD(minimap).accentBorderCB })
    end

    -- Custom housing overlay: our own texture behind the minimap showing the housing indoor map when Blizzard hides the real content. No Blizzard frame manipulation.
    if not GetFFD(minimap).housingTex then
        local frame = CreateFrame("Frame", nil, minimap)
        frame:SetAllPoints(GetFFD(minimap).layoutFrame or minimap)
        frame:SetFrameLevel(minimap:GetFrameLevel() + 1)
        local tex = frame:CreateTexture(nil, "ARTWORK")
        if isCircle then
            local inset = -mapSize * 0.10
            tex:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
            tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
        elseif crop > 0 then
            tex:SetSize(mapSize, mapSize)
            tex:SetPoint("CENTER", frame, "CENTER")
        else
            tex:SetAllPoints(frame)
        end
        if isCircle or crop > 0 then
            local mask = frame:CreateMaskTexture()
            mask:SetAllPoints(frame)
            -- The housing frame already has the visible size, so it takes a
            -- whole-frame mask: Rectangular's full rectangular one, a square
            -- frame's crop the plain square (the canvas takes the crop masks).
            mask:SetTexture(isRectangular
                and "Interface\\AddOns\\EllesmereUIMinimap\\Media\\minimap_rectangular-mask.blp"
                or (isCircle and maskID) or 130937)
            tex:AddMaskTexture(mask)
            frame._mask = mask
            frame._maskAttached = true
        end
        frame._isCircle = isCircle
        frame._tex = tex
        frame:Hide()
        GetFFD(minimap).housingFrame = frame
        GetFFD(minimap).housingTex = tex
        -- Watch for MinimapBackdrop atlas changes to detect housing
        local backdrop = _G.MinimapBackdrop
        if backdrop then
            local function CheckHousing()
                local housingAtlas
                local regions = { backdrop:GetRegions() }
                for ri = 1, #regions do
                    local rgn = regions[ri]
                    if rgn and rgn.GetAtlas then
                        local atlas = rgn:GetAtlas()
                        if atlas and atlas:find("housing") then
                            housingAtlas = atlas
                            break
                        end
                    end
                end
                if housingAtlas then
                    if frame._isCircle then
                        tex:SetAtlas(housingAtlas)
                    else
                        tex:SetTexture("Interface\\AddOns\\EllesmereUIMinimap\\Media\\housing-minimap.png")
                    end
                    frame:Show()
                else
                    frame:Hide()
                end
            end
            GetFFD(minimap).checkHousing = CheckHousing
            -- Check on zone transitions
            if not GetFFD(minimap).housingZoneHook then
                GetFFD(minimap).housingZoneHook = true
                local zf = CreateFrame("Frame")
                zf:RegisterEvent("PLAYER_ENTERING_WORLD")
                zf:RegisterEvent("ZONE_CHANGED_NEW_AREA")
                zf:RegisterEvent("ZONE_CHANGED_INDOORS")
                zf:SetScript("OnEvent", function()
                    C_Timer.After(0.5, CheckHousing)
                end)
            end
        end
    else
        -- Update existing housing frame on reapply (shape/mask can change live).
        local frame = GetFFD(minimap).housingFrame
        if frame then
            frame:ClearAllPoints()
            frame:SetAllPoints(GetFFD(minimap).layoutFrame or minimap)
            frame:SetFrameLevel(minimap:GetFrameLevel() + 1)
            frame._isCircle = isCircle
            if frame._tex then
                frame._tex:ClearAllPoints()
                if isCircle then
                    local inset = -mapSize * 0.10
                    frame._tex:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
                    frame._tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
                elseif crop > 0 then
                    frame._tex:SetSize(mapSize, mapSize)
                    frame._tex:SetPoint("CENTER", frame, "CENTER")
                else
                    frame._tex:SetAllPoints(frame)
                end
            end
            if isCircle or crop > 0 then
                if not frame._mask then
                    local mask = frame:CreateMaskTexture()
                    mask:SetAllPoints(frame)
                    frame._mask = mask
                end
                if frame._tex and not frame._maskAttached then
                    frame._tex:AddMaskTexture(frame._mask)
                    frame._maskAttached = true
                end
                frame._mask:SetTexture(isRectangular
                    and "Interface\\AddOns\\EllesmereUIMinimap\\Media\\minimap_rectangular-mask.blp"
                    or (isCircle and maskID) or 130937)
                frame._mask:Show()
            elseif frame._mask then
                if frame._tex and frame._maskAttached then
                    pcall(frame._tex.RemoveMaskTexture, frame._tex, frame._mask)
                    frame._maskAttached = false
                end
                frame._mask:Hide()
            end
        end
    end
    -- Shape changes do not fire a zone event. Reuse the existing housing detector
    -- so atlas/texture selection follows the new shape immediately.
    if GetFFD(minimap).checkHousing then GetFFD(minimap).checkHousing() end
    -- Clamp to the screen, a cropped map's whole square canvas included: the engine
    -- keeps the canvas's terrain on screen, so a canvas whose hidden strip passes the
    -- top or bottom edge slides its terrain inside the frame and leaves a strip with
    -- no map at that edge. A cropped map therefore stops that strip short of the top
    -- and bottom edges; the Unlock Mode box follows the canvas there.
    minimap:SetClampedToScreen(true)
    local bInset = isCircle and (p.borderSize or 1) or 0
    minimap:SetClampRectInsets(-bInset, bInset, bInset, -bInset)
    -- Force the engine to re-render at the new size: nudge zoom, restore same frame.
    local curZoom = minimap:GetZoom()
    minimap:SetZoom(curZoom > 0 and 0 or 1)
    minimap:SetZoom(curZoom)

    -- Zoom buttons: parent to the minimap bottom-right, raise above the map surface,
    -- hook SetPoint so Blizzard can't re-anchor them (Midnight uses Minimap.ZoomIn/
    -- ZoomOut, not global MinimapZoomIn). With Zoom +/- Icons unchecked they live under
    -- the hidden frame instead, so Blizzard's hover show/fade never renders them; re-checking reparents them back.
    local zoomIn = minimap.ZoomIn or _G.MinimapZoomIn
    local zoomOut = minimap.ZoomOut or _G.MinimapZoomOut
    local hideZoom = p.hideZoomButtons
    if hideZoom and (zoomIn or zoomOut) and not EBS._hiddenFrame then
        EBS._hiddenFrame = CreateFrame("Frame")
        EBS._hiddenFrame:Hide()
    end
    if zoomIn then
        zoomIn:SetParent(hideZoom and EBS._hiddenFrame or minimap)
        zoomIn:SetFrameLevel(minimap:GetFrameLevel() + 10)
        EBS._ZoomAnchor(zoomIn, true, minimap)
        if EBS._MinimapClassic() then EBS._ClassicZoomButton(zoomIn, true, mapSize / 140) end
        zoomIn:EnableMouse(true)
        zoomIn:SetAlpha(1)
        -- Start in Blizzard's between-hovers state (hidden; hover handlers Show/Hide on map enter/leave) so it is not visible from /reload until hovered.
        zoomIn:SetShown(minimap:IsMouseOver())
        if not GetFFD(zoomIn).hooked then
            hooksecurefunc(zoomIn, "SetPoint", function(self)
                if GetFFD(self).inHook then return end
                GetFFD(self).inHook = true
                EBS._ZoomAnchor(self, true, minimap)
                GetFFD(self).inHook = false
            end)
            GetFFD(zoomIn).hooked = true
        end
    end
    if zoomOut then
        zoomOut:SetParent(hideZoom and EBS._hiddenFrame or minimap)
        zoomOut:SetFrameLevel(minimap:GetFrameLevel() + 10)
        EBS._ZoomAnchor(zoomOut, false, minimap)
        if EBS._MinimapClassic() then EBS._ClassicZoomButton(zoomOut, false, mapSize / 140) end
        zoomOut:EnableMouse(true)
        zoomOut:SetAlpha(1)
        -- Same between-hovers start as ZoomIn above
        zoomOut:SetShown(minimap:IsMouseOver())
        if not GetFFD(zoomOut).hooked then
            hooksecurefunc(zoomOut, "SetPoint", function(self)
                if GetFFD(self).inHook then return end
                GetFFD(self).inHook = true
                EBS._ZoomAnchor(self, false, minimap)
                GetFFD(self).inHook = false
            end)
            GetFFD(zoomOut).hooked = true
        end
    end

    -- Map-region hover reveal (zoom buttons + hover-mode folio). Blizzard's fader hides
    -- the zoom buttons on the Minimap's OnLeave, which also fires when the mouse moves
    -- onto a mouse-enabled child (clock, FPS text, folio, buttons); OnEnter never fires
    -- when the cursor enters the region directly on such a child. Both route through
    -- EBS._HVRevealMapHover (no-ops off-region, self-cancelling exit watcher); hooked children's own OnEnter covers direct entry.
    if not GetFFD(minimap).hoverRevealHooked then
        GetFFD(minimap).hoverRevealHooked = true
        minimap:HookScript("OnEnter", function() EBS._HVRevealMapHover() end)
        -- Real exits hide instantly (matching Blizzard's zoom fade); moving onto a child keeps the reveal alive and the watcher covers the exit from there.
        minimap:HookScript("OnLeave", function(self)
            if EBS._HoverStillOver(self) then
                EBS._HVRevealMapHover()
            else
                EBS._HVHideNow()
            end
        end)
    end

    if zoomIn and not GetFFD(zoomIn).zoomSaveHooked then
        zoomIn:HookScript("OnClick", function() SaveZoomLevel(); RestartZoomResetTimer() end)
        GetFFD(zoomIn).zoomSaveHooked = true
    end
    if zoomOut and not GetFFD(zoomOut).zoomSaveHooked then
        zoomOut:HookScript("OnClick", function() SaveZoomLevel(); RestartZoomResetTimer() end)
        GetFFD(zoomOut).zoomSaveHooked = true
    end

    -- Mark zoom buttons so GatherMinimapButtons skips them
    if zoomIn then flyoutOwnedFrames[zoomIn] = true end
    if zoomOut then flyoutOwnedFrames[zoomOut] = true end

    -- Flyout toggle button (bottom-left corner) -- create before hiding children
    CreateFlyoutToggle()

    HideAllMinimapButtons()

    -- Show/hide flyout toggle based on whether any grouped buttons exist
    EBS._SyncGroupToggle()

    -- Buttons that turn up later are collected as they come.
    EBS._WatchLateButtons()

    -- Rebuild on next open so button-list changes (ungroup, new addon, profile swap) are picked up and buttons HideAllMinimapButtons just hid are re-shown.
    InvalidateFlyout()
    -- Close the flyout if it was open (layout may have changed)
    HideFlyoutPanel()

    -- Hide Blizzard zone text (we use our own location bar)
    local zoneBtn = MinimapZoneTextButton
    if zoneBtn then zoneBtn:Hide() end
    if MinimapCluster and MinimapCluster.ZoneTextButton then
        MinimapCluster.ZoneTextButton:Hide()
        -- Blizzard shows it again on every loading screen; in the hidden cluster
        -- it would be an invisible click target (it opens the world map). This
        -- one button only, never its children.
        MinimapCluster.ZoneTextButton:EnableMouse(false)
    end
    if MinimapZoneText then MinimapZoneText:Hide() end

    RefreshClockCVars()

    -- Clock -- none, inside the map, or boxed on the map edge
    local clockMode, locationMode = GetElementModes(p)
    if clockMode ~= "none" then
        if not clockBg then
            I.SetClockBg(CreateFrame("Button", nil, minimap, "BackdropTemplate"))
            clockBg:SetSize(80, 16)
            clockBg:SetPoint("TOP", minimap, "TOP", 0, 7)
            clockBg:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground" })
            clockBg:SetFrameLevel(minimap:GetFrameLevel() + EBS._INFO_TEXT_LEVEL)
            clockBg:RegisterForClicks("AnyUp")
            clockBg:SetScript("OnClick", function(_, button)
                -- The clock sits above the map's middle-click interceptor, which lets
                -- only the left and right buttons through: the clock acts on those two,
                -- and a middle click does here what it does on the map.
                if button ~= "LeftButton" and button ~= "RightButton" then
                    if button == "MiddleButton" then EBS._MapMiddleClick() end
                    return
                end
                -- With the Great Vault hover tooltip assigned, clicking the clock opens the vault (same as the Great Vault button), not the clock config.
                -- WoW Forever has no Great Vault: a saved "vault" reads as none there.
                local mp = EBS.db and EBS.db.profile.minimap
                if mp and mp.clockHoverTooltip == "vault" and not EllesmereUI.IS_FOREVER then
                    EllesmereUI.ToggleGreatVault()
                    return
                end
                if ToggleTimeManager then ToggleTimeManager() end
            end)
        end
        if not clockFrame then
            I.SetClockFrame(clockBg:CreateFontString(nil, "OVERLAY"))
            ApplyMinimapFont(clockFrame, 10)
            clockFrame:SetPoint("CENTER", clockBg, "CENTER", 0, 0)
            clockFrame:SetTextColor(1, 1, 1, 0.9)
        end
        local cxOff = p.clockOffsetX or 0
        local cyOff = p.clockOffsetY or 0
        if clockMode == "inside" then
            clockBg:SetBackdropColor(0, 0, 0, 0)
        else
            local ar, ag, ab = EBS._EdgeBoxColor(p)
            clockBg:SetBackdropColor(ar, ag, ab, 1)
        end
        local cpt, crel, cbx, cby = ResolveElementAnchor(p.clockPosition or "top", clockMode, isCircle)
        clockBg:ClearAllPoints()
        clockBg:SetPoint(cpt, GetFFD(minimap).layoutFrame or minimap, crel, cbx + cxOff, cby + cyOff)
        -- Align the TEXT edge with the anchor so it lands where the coordinates text
        -- would: inside style pins text to the same wrapper corner the wrapper pins to
        -- the map (wrapper is wider, so centered text would drift toward the middle); edge style keeps it centered in the box.
        clockFrame:ClearAllPoints()
        if clockMode == "inside" then
            clockFrame:SetPoint(cpt, clockBg, cpt, 0, 0)
        else
            clockFrame:SetPoint("CENTER", clockBg, "CENTER", 0, 0)
        end
        local cs = p.clockScale or 1.15
        clockBg:SetScale(cs)
        _G._EBS_ClockBg = clockBg
        clockBg:Show()
        clockFrame:Show()
        if not clockTicker then
            clockTicker = CreateFrame("Frame")  -- kept for CVar event + Show/Hide API
            clockTicker._ticker = nil
            clockTicker.Show = function(self)
                if self._ticker then return end
                self._ticker = C_Timer.NewTicker(10, function()
                    UpdateClock()
                end)
            end
            clockTicker.Hide = function(self)
                if self._ticker then self._ticker:Cancel(); self._ticker = nil end
            end
            clockTicker:RegisterEvent("CVAR_UPDATE")
            clockTicker:SetScript("OnEvent", function(_, _, cvarName)
                if cvarName == "timeMgrUseMilitaryTime" or cvarName == "timeMgrUseLocalTime" then
                    RefreshClockCVars()
                    UpdateClock()
                end
            end)
        end
        clockTicker:Show()
        UpdateClock()
        -- Hover tooltip (Show on Clock Hover): lockouts or Great Vault, reusing the calendar/vault tooltips and their scaling. Mode read live on each hover.
        if not clockBg._euiHoverHooked then
            clockBg._euiHoverHooked = true
            clockBg:SetScript("OnEnter", function(self)
                EBS._HVRevealMapHover()
                local mp = EBS.db and EBS.db.profile.minimap
                local mode = (mp and mp.clockHoverTooltip) or "none"
                if EllesmereUI.IS_FOREVER and mode == "vault" then mode = "none" end
                if mode == "lockouts" then
                    if EllesmereUI.InProtectedInstance() then return end
                    local entries = GetCalendarLockoutEntries()
                    if entries then ShowCalendarTooltip(self, entries) end
                elseif mode == "vault" then
                    ShowVaultTooltip(self)
                end
            end)
            clockBg:SetScript("OnLeave", function()
                HideCalendarTooltip()
                HideVaultTooltip()
            end)
        end
    else
        if clockBg then clockBg:Hide() end
        if clockFrame then clockFrame:Hide() end
        if clockTicker then clockTicker:Hide() end
    end

    LayoutIndicatorFrames(minimap, p, isCircle)

    -- Hook Blizzard mail/crafting Show/Hide to sync our custom indicator visibility
    local indicator = MinimapCluster and MinimapCluster.IndicatorFrame
    local mailFrame = indicator and indicator.MailFrame
    local craftingFrame = indicator and indicator.CraftingOrderFrame
    if mailFrame and not GetFFD(mailFrame).visHooked then
        GetFFD(mailFrame).visHooked = true
        local function onMailChange()
            local mp = EBS.db and EBS.db.profile.minimap
            if not mp or not mp.enabled then return end
            SyncIndicatorVisibility()
            local s = EBS._MapShape(mp)
            LayoutIndicatorFrames(minimap, mp, s == "circle" or s == "textured_circle")
        end
        hooksecurefunc(mailFrame, "Show", onMailChange)
        hooksecurefunc(mailFrame, "Hide", onMailChange)
    end
    if craftingFrame and not GetFFD(craftingFrame).visHooked then
        GetFFD(craftingFrame).visHooked = true
        local function onCraftChange()
            local mp = EBS.db and EBS.db.profile.minimap
            if not mp or not mp.enabled then return end
            SyncIndicatorVisibility()
            local s = EBS._MapShape(mp)
            LayoutIndicatorFrames(minimap, mp, s == "circle" or s == "textured_circle")
        end
        hooksecurefunc(craftingFrame, "Show", onCraftChange)
        hooksecurefunc(craftingFrame, "Hide", onCraftChange)
    end

    -- Location bar -- none, inside the map, or boxed on the map edge
    if locationMode ~= "none" then
        if not locationBg then
            I.SetLocationBg(CreateFrame("Frame", nil, minimap, "BackdropTemplate"))
            locationBg:SetSize(120, 18)
            locationBg:SetPoint("BOTTOM", minimap, "BOTTOM", 0, -7)
            locationBg:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground" })
            locationBg:SetFrameLevel(minimap:GetFrameLevel() + EBS._INFO_TEXT_LEVEL)
            locationBg:RegisterEvent("ZONE_CHANGED")
            locationBg:RegisterEvent("ZONE_CHANGED_INDOORS")
            locationBg:RegisterEvent("ZONE_CHANGED_NEW_AREA")
            locationBg:RegisterEvent("PLAYER_REGEN_ENABLED") -- guardrails-allow: combat-deferral by Ellesmere: moved unchanged by the file split; multi-event zone text listener, kept as is in the combat queue migration
            locationBg:SetScript("OnEvent", function() UpdateLocation() end)
        end
        if not locationFrame then
            I.SetLocationFrame(locationBg:CreateFontString(nil, "OVERLAY"))
            ApplyMinimapFont(locationFrame, 10)
            locationFrame:SetPoint("CENTER", locationBg, "CENTER", 0, 0)
            locationFrame:SetTextColor(1, 1, 1, 0.9)
        end
        local lxOff = p.locationOffsetX or 0
        local lyOff = p.locationOffsetY or 0
        if locationMode == "inside" then
            locationBg:SetBackdropColor(0, 0, 0, 0)
        else
            local ar, ag, ab = EBS._EdgeBoxColor(p)
            locationBg:SetBackdropColor(ar, ag, ab, 1)
        end
        local lpt, lrel, lbx, lby = ResolveElementAnchor(p.locationPosition or "bottom", locationMode, isCircle)
        locationBg:ClearAllPoints()
        locationBg:SetPoint(lpt, GetFFD(minimap).layoutFrame or minimap, lrel, lbx + lxOff, lby + lyOff)
        -- Align the TEXT edge with the anchor (see the clock block above): inside pins it to the wrapper corner matching the map anchor, edge keeps it centered.
        locationFrame:ClearAllPoints()
        if locationMode == "inside" then
            locationFrame:SetPoint(lpt, locationBg, lpt, 0, 0)
        else
            locationFrame:SetPoint("CENTER", locationBg, "CENTER", 0, 0)
        end
        if blizz and GetFFD(minimap).blizzHeader then
            -- Stock styles: the zone text rides the top bar -- the banner's text
            -- slot under Classic WoW UI, held to the slot by both ends on WoW
            -- Forever's bar (a longer name is cut short with an ellipsis), as
            -- that client's own zone text is (offsets still apply).
            local hdr = GetFFD(minimap).blizzHeader
            locationBg:SetBackdropColor(0, 0, 0, 0)
            locationBg:ClearAllPoints()
            locationBg:SetPoint("CENTER", hdr._zoneSlot or hdr, "CENTER", lxOff, lyOff)
            locationFrame:ClearAllPoints()
            if hdr._fvBar then
                locationFrame:SetPoint("LEFT", hdr._zoneSlot, "LEFT", lxOff, lyOff)
                locationFrame:SetPoint("RIGHT", hdr._zoneSlot, "RIGHT", lxOff, lyOff)
                locationFrame:SetWordWrap(false)
            else
                locationFrame:SetPoint("CENTER", locationBg, "CENTER", 0, 0)
            end
        elseif EBS._fvSquare and EBS._fvTitleOn then
            -- Either square: the zone text rides the frame's title bar, held
            -- to the bar's band by both ends (a longer name is cut short with
            -- an ellipsis); the offsets still apply.
            local slot = GetFFD(minimap).fvTitleSlot
            locationBg:SetBackdropColor(0, 0, 0, 0)
            locationBg:ClearAllPoints()
            locationBg:SetPoint("CENTER", slot, "CENTER", lxOff, lyOff)
            locationFrame:ClearAllPoints()
            locationFrame:SetPoint("LEFT", slot, "LEFT", lxOff, lyOff)
            locationFrame:SetPoint("RIGHT", slot, "RIGHT", lxOff, lyOff)
            locationFrame:SetWordWrap(false)
        end
        local ls = p.locationScale or 1.15
        locationBg:SetScale(ls)
        _G._EBS_LocationBg = locationBg
        locationBg:Show()
        locationFrame:Show()
        UpdateLocation()
    else
        if locationBg then locationBg:Hide() end
        if locationFrame then locationFrame:Hide() end
    end

    -- Coordinates -- mode (never/hover/always) + anchor position around the map
    if not coordFrame then
        I.SetCoordFrame(minimap:CreateFontString(nil, "OVERLAY"))
        ApplyMinimapFont(coordFrame, 11)
        coordFrame:SetTextColor(1, 1, 1, 0.9)
    end
    local coordsMode, coordsPos = GetCoordsModePos(p)
    local cpAnchor = MAP_POS_ANCHORS[coordsPos] or MAP_POS_ANCHORS.topLeft
    -- Base offsets (past the heavy band under Forever Square), then the nudges.
    local cpx, cpy = EBS._FvInsideXY(coordsPos, cpAnchor[3], cpAnchor[4])
    cpx = cpx + (p and p.coordsBelowOffsetX or 0)
    cpy = cpy + (p and p.coordsBelowOffsetY or 0)
    coordFrame:ClearAllPoints()
    coordFrame:SetPoint(cpAnchor[1], GetFFD(minimap).layoutFrame or minimap, cpAnchor[2], cpx, cpy)
    coordFrame:SetScale(p and p.coordsScale or 1.0)
    _G._EBS_CoordFrame = coordFrame
    if not coordTicker then
        I.SetCoordTicker(CreateFrame("Frame"))  -- kept for Show/Hide API
        coordTicker._ticker = nil
        coordTicker.Show = function(self)
            if self._ticker then return end
            self._ticker = C_Timer.NewTicker(0.5, function()
                UpdateCoords()
            end)
        end
        coordTicker.Hide = function(self)
            if self._ticker then self._ticker:Cancel(); self._ticker = nil end
        end
    end
    if coordsMode == "always" then
        coordFrame:Show()
        coordTicker:Show()
        UpdateCoords()
    else
        coordFrame:Hide()
        coordTicker:Hide()
    end
    -- Hover mode (coords ticker runs only while the map region is hovered) is driven by EBS._HVRevealMapHover via the shared hover-reveal hooks installed above.

    -- FPS/MS readout (Text section): same format/options as the QoL FPS counter.
    if p.showFPS then
        if not fpsBg then
            fpsBg = CreateFrame("Frame", nil, minimap)
            fpsBg:SetSize(60, 20)
            fpsBg:SetFrameLevel(minimap:GetFrameLevel() + EBS._INFO_TEXT_LEVEL)
            fpsBg:EnableMouse(false)
            local function MakeFS(size)
                local fs = fpsBg:CreateFontString(nil, "OVERLAY")
                ApplyMinimapFont(fs, size)
                fs:SetTextColor(1, 1, 1, 1)
                return fs
            end
            local DIV_W = (PP.Snap and PP.Snap(1)) or 1
            local DIV_H = 10
            local DIV_PAD = 6
            local function MakeDivider()
                local d = fpsBg:CreateTexture(nil, "OVERLAY")
                d:SetColorTexture(1, 1, 1, 1)
                d:SetSize(DIV_W, DIV_H)
                return d
            end
            -- One FontString per SEGMENT ("58 FPS"): number+suffix rasterize in a single
            -- pass, so spacing can never wobble sub-pixel like two separately snapped
            -- strings. Suffix color rides an inline escape (Accented Text); SetFormattedText keeps formatting C-side with no template rebuilds.
            local fsFps, fsWorld, fsLocal = MakeFS(12), MakeFS(12), MakeFS(12)
            fpsBg._fsAll = { fsFps, fsWorld, fsLocal }
            local divWorld = MakeDivider()
            local divLocal = MakeDivider()

            local floor = math.floor
            local function UpdateFPS(self)
                local mp = EBS.db and EBS.db.profile.minimap
                -- Numbers render white; the "FPS"/"MS" suffixes take the description color while FPS/MS is checked in Accented Text (default on).
                local hex = "ffffff"
                if (mp and mp.fpsColorSuffix) ~= false then
                    local _, _, _, h = GetDescColor(mp)
                    hex = h
                end

                local fps = floor(GetFramerate() + 0.5)
                local showWorld = mp and mp.fpsShowWorldMS
                local _localMS = mp and mp.fpsShowLocalMS
                local showLocal = (_localMS == nil) and true or _localMS
                local _, _, latHome, latWorld = GetNetStats()

                fsFps:ClearAllPoints()
                fsFps:SetPoint("LEFT", self, "LEFT", 0, 0)
                fsFps:SetFormattedText("%d |cff%sFPS|r", fps, hex)
                local totalW = fsFps:GetStringWidth() or 0
                local anchor = fsFps

                if showWorld then
                    divWorld:ClearAllPoints()
                    divWorld:SetPoint("LEFT", anchor, "RIGHT", DIV_PAD, 0)
                    divWorld:Show()
                    fsWorld:ClearAllPoints()
                    fsWorld:SetPoint("LEFT", divWorld, "RIGHT", DIV_PAD, 0)
                    fsWorld:SetFormattedText("%d |cff%sMS|r", latWorld, hex)
                    fsWorld:Show()
                    totalW = totalW + DIV_PAD + DIV_W + DIV_PAD + (fsWorld:GetStringWidth() or 0)
                    anchor = fsWorld
                else
                    divWorld:Hide(); fsWorld:Hide()
                end

                if showLocal then
                    divLocal:ClearAllPoints()
                    divLocal:SetPoint("LEFT", anchor, "RIGHT", DIV_PAD, 0)
                    divLocal:Show()
                    fsLocal:ClearAllPoints()
                    fsLocal:SetPoint("LEFT", divLocal, "RIGHT", DIV_PAD, 0)
                    fsLocal:SetFormattedText("%d |cff%sMS|r", latHome, hex)
                    fsLocal:Show()
                    totalW = totalW + DIV_PAD + DIV_W + DIV_PAD + (fsLocal:GetStringWidth() or 0)
                else
                    divLocal:Hide(); fsLocal:Hide()
                end

                self:SetSize(totalW + 4, 20)
            end

            local elapsed = 0
            fpsBg:SetScript("OnUpdate", function(self, dt)
                elapsed = elapsed + dt
                if elapsed < (self._interval or 3) then return end
                elapsed = 0
                UpdateFPS(self)
            end)
            fpsBg._updateNow = function() elapsed = 0; UpdateFPS(fpsBg) end

            -- Hover tooltip (Show on FPS/MS Hover): same dispatch as the clock
            fpsBg:SetScript("OnEnter", function(self)
                EBS._HVRevealMapHover()
                local mp = EBS.db and EBS.db.profile.minimap
                local mode = (mp and mp.fpsHoverTooltip) or "none"
                if EllesmereUI.IS_FOREVER and mode == "vault" then mode = "none" end
                if mode == "lockouts" then
                    if EllesmereUI.InProtectedInstance() then return end
                    local entries = GetCalendarLockoutEntries()
                    if entries then ShowCalendarTooltip(self, entries) end
                elseif mode == "vault" then
                    ShowVaultTooltip(self)
                end
            end)
            fpsBg:SetScript("OnLeave", function()
                HideCalendarTooltip()
                HideVaultTooltip()
            end)
            -- With the Great Vault hover tooltip assigned, clicking the readout opens
            -- the vault. Mouse is enabled only while a hover tooltip is assigned, so this never intercepts clicks otherwise.
            fpsBg:SetScript("OnMouseUp", function(_, button)
                -- Above the map's middle-click interceptor, like the clock.
                if button == "MiddleButton" then EBS._MapMiddleClick(); return end
                if button ~= "LeftButton" then return end
                local mp = EBS.db and EBS.db.profile.minimap
                if mp and mp.fpsHoverTooltip == "vault" and not EllesmereUI.IS_FOREVER then
                    EllesmereUI.ToggleGreatVault()
                end
            end)
        end
        local fsz = p.fpsTextSize or 12
        for _, fs in ipairs(fpsBg._fsAll) do
            ApplyMinimapFont(fs, fsz)
        end
        fpsBg._interval = p.fpsUpdateInterval or 3
        local fAnchor = MAP_POS_ANCHORS[p.fpsPosition or "bottomLeft"] or MAP_POS_ANCHORS.bottomLeft
        -- Past the heavy band under Forever Square.
        local fx, fy = EBS._FvInsideXY(p.fpsPosition, fAnchor[3], fAnchor[4])
        -- One evenly spaced chain at natural widths; the anchored corner is the stable edge the row breathes from.
        fpsBg:ClearAllPoints()
        fpsBg:SetPoint(fAnchor[1], GetFFD(minimap).layoutFrame or minimap, fAnchor[2],
            fx + (p.fpsOffsetX or 0), fy + (p.fpsOffsetY or 0))
        fpsBg:SetScale(p.fpsScale or 1.0)
        _G._EBS_FpsBg = fpsBg
        -- Mouse only while a hover tooltip is assigned, so it never blocks map clicks
        -- (WoW Forever reads a saved "vault" as none).
        fpsBg:EnableMouse((p.fpsHoverTooltip or "none") ~= "none"
            and not (EllesmereUI.IS_FOREVER and p.fpsHoverTooltip == "vault"))
        fpsBg:Show()
        fpsBg._updateNow()
    else
        if fpsBg then fpsBg:Hide() end
    end

    -- Instance Difficulty as Text: compact "20M" readout replacing the Blizzard flag
    -- (suppressed above while enabled); event-driven, zero cost while disabled. Count renders white, letter follows the description color (as FPS/MS suffixes).
    if p.diffTextEnabled then
        if not diffTextFrame then
            diffTextFrame = CreateFrame("Frame", nil, minimap)
            local fs = minimap:CreateFontString(nil, "OVERLAY")
            fs:SetTextColor(1, 1, 1, 1)
            diffTextFrame._text = fs
            EBS._diffTextFS = fs
            -- Difficulty ID -> suffix letter; count prefix rules alongside.
            local SUFFIX = {
                [1] = "N", [2] = "H", [23] = "M",                         -- dungeons
                [14] = "N", [15] = "H", [16] = "M", [233] = "M",          -- raids
                [3] = "N", [4] = "N", [5] = "H", [6] = "H",               -- legacy raids
                [9] = "N", [148] = "N", [173] = "N", [174] = "H",
                [7] = "LFR", [17] = "LFR", [205] = "F",
            }
            local FLEX = { [14] = true, [15] = true, [233] = true }       -- size = current group
            local NOCOUNT = { [205] = true }                              -- letter only
            local TW   = { [24] = true, [33] = true, [151] = true }
            local EVT  = { [18] = true, [19] = true, [30] = true }
            local PVP  = { [25] = true, [29] = true, [32] = true, [34] = true, [45] = true }
            local SCEN = { [12] = "S", [38] = "S", [11] = "HS", [39] = "HS", [40] = "MS" }
            local GARRISON = {
                [1152] = true, [1153] = true, [1154] = true, [1158] = true,
                [1159] = true, [1160] = true, [1330] = true, [1331] = true,
            }
            -- Difficulty (Reactive): letter colors by tier (normal/scenarios bronze like delves, heroic blue, mythic purple, keystones legendary orange).
            local REACTIVE_HEX = {
                N = "c69b6d", H = "0070dd", M = "a335ee",
                S = "c69b6d", HS = "0070dd", MS = "a335ee",
                LFR = "9d9d9d", F = "9d9d9d",
                TW = "00ccff", EVT = "ffffff", PvP = "ffffff",
            }
            diffTextFrame._update = function(self)
                local out = self._text
                local mp2 = EBS.db and EBS.db.profile.minimap
                if not (mp2 and mp2.diffTextEnabled) then out:SetText("") return end
                local _, instanceType, diffID, _, maxPlayers, _, _, instanceID, groupSize = GetInstanceInfo()
                if not diffID or diffID == 0 or instanceType == "none" or GARRISON[instanceID] then
                    out:SetText("")
                    return
                end
                -- Letter color follows Accented Text: Reactive = tier color, plain Difficulty = flat accent/custom, neither = white; Reactive wins.
                local reactive = mp2.diffTextReactive
                local hex = "ffffff"
                if not reactive and mp2.diffTextAccent then
                    local _, _, _, h = GetDescColor(mp2)
                    hex = h
                end
                if diffID == 8 then
                    -- Active keystone: key level after the colored M+
                    if reactive then hex = "ff8000" end
                    local lvl = C_ChallengeMode and C_ChallengeMode.GetActiveKeystoneInfo
                        and C_ChallengeMode.GetActiveKeystoneInfo()
                    out:SetFormattedText("|cff%sM+|r%s", hex, (lvl and lvl > 0) and lvl or "")
                    return
                end
                if diffID == 208 then
                    -- Delve: tier number from the scenario header widget
                    if reactive then hex = "c69b6d" end
                    local tier
                    local ok, info = pcall(C_UIWidgetManager.GetScenarioHeaderDelvesWidgetVisualizationInfo, 6183)
                    if ok and info and info.tierText then
                        tier = tostring(info.tierText):match("%d+")
                    end
                    out:SetFormattedText("|cff%sT|r%s", hex, tier or "")
                    return
                end
                local letter
                if TW[diffID] then letter = "TW"
                elseif EVT[diffID] then letter = "EVT"
                elseif PVP[diffID] then letter = "PvP"
                elseif SCEN[diffID] then letter = SCEN[diffID]
                else letter = SUFFIX[diffID] end
                if not letter then out:SetText("") return end
                if reactive then hex = REACTIVE_HEX[letter] or "ffffff" end
                local count
                if SUFFIX[diffID] and not NOCOUNT[diffID] then
                    count = FLEX[diffID] and groupSize or maxPlayers
                end
                out:SetFormattedText("%s|cff%s%s|r", (count and count > 0) and count or "", hex, letter)
            end
            diffTextFrame:SetScript("OnEvent", function(self) self._update(self) end)
        end
        local fs = diffTextFrame._text
        ApplyMinimapFont(fs, p.diffTextSize or 12)
        local a = MAP_POS_ANCHORS[p.diffTextPosition or "topLeft"] or MAP_POS_ANCHORS.topLeft
        -- Past the heavy band under Forever Square.
        local dx, dy = EBS._FvInsideXY(p.diffTextPosition, a[3], a[4])
        fs:ClearAllPoints()
        fs:SetPoint(a[1], GetFFD(minimap).layoutFrame or minimap, a[2], dx + (p.diffTextOffsetX or 0), dy + (p.diffTextOffsetY or 0))
        fs:Show()
        diffTextFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        diffTextFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        diffTextFrame:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
        diffTextFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        diffTextFrame:RegisterEvent("CHALLENGE_MODE_START")
        diffTextFrame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
        diffTextFrame:RegisterEvent("CHALLENGE_MODE_RESET")
        diffTextFrame._update(diffTextFrame)
    elseif diffTextFrame then
        diffTextFrame:UnregisterAllEvents()
        diffTextFrame._text:Hide()
    end

    -- Mousewheel zoom lives on the square overlay (the Minimap's own hit region is
    -- circular, leaving the square skin's corners wheel-dead); Scroll to Zoom off leaves both wheel-disabled so the wheel falls through to camera zoom.
    do
        local blocker = GetFFD(minimap).pingBlocker
        if blocker then blocker:EnableMouseWheel(p.scrollZoom and true or false) end
        minimap:EnableMouseWheel(false)
    end

    if not GetFFD(minimap).active then
        local saved = p.savedZoom or 0
        if saved >= 0 and saved <= minimap:GetZoomLevels() then
            minimap:SetZoom(saved)
        end
    end

    -- Re-arm (or disarm) the Auto Zoom Reset timer on every apply, so
    -- enabling it or changing the seconds slider in the options takes
    -- effect immediately.
    RestartZoomResetTimer()

    -- Position: only set on first activation; after that, unlock mode owns positioning.
    if not GetFFD(minimap).active then
        minimap:ClearAllPoints()
        if p.position then
            local px, py = p.position.x, p.position.y
            local PPa = EllesmereUI and EllesmereUI.PP
            if PPa and px and py then
                local es = minimap:GetEffectiveScale()
                local isCenterAnchor = (p.position.point == "CENTER")
                    and (p.position.relPoint == "CENTER" or p.position.relPoint == nil)
                if isCenterAnchor and PPa.SnapCenterForDim then
                    px = PPa.SnapCenterForDim(px, minimap:GetWidth() or 0, es)
                    py = PPa.SnapCenterForDim(py, minimap:GetHeight() or 0, es)
                elseif PPa.SnapForES then
                    px = PPa.SnapForES(px, es)
                    py = PPa.SnapForES(py, es)
                end
            end
            minimap:SetPoint(p.position.point, UIParent, p.position.relPoint, px, py)
        else
            minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -10, -10)
        end
    end

    -- Mark module as active so persistent hooks know they can fire
    GetFFD(minimap).active = true

    ApplyOmniumFolio()
    EBS._ApplyAddonCompartment()
    EBS._ApplyExternalEventButton()
    EBS._ApplyQueueButtonSkin()
    -- Elements linked to the minimap follow a change of its insets.
    EBS._NotifyMinimapExtent()
end

-- Blizzard's external event button (a link to an event outside the game,
-- shown and hidden by Blizzard while one runs; a child of MinimapBackdrop,
-- WoW Forever only) stays on the map with the backdrop. Blizzard Style and
-- the WoW Forever look give it the stock spot on the ring (its centre 101.5
-- left of and 0.5 above the map centre at the stock 198px map, scaled with
-- the map); the other looks the map's top-left corner at the folio's scale.
-- Above the ping blocker so it takes the mouse. Method calls on Blizzard's
-- plain button only, every apply pass (Blizzard anchors it once, at load).
function EBS._ApplyExternalEventButton()
    local backdrop = _G.MinimapBackdrop
    local btn = backdrop and backdrop.ExternalEventURLButton
    if not (btn and Minimap) then return end
    btn:ClearAllPoints()
    if EBS._MinimapBlizz() and not EBS._MinimapClassic() then
        btn:SetScale(1)
        local s = (Minimap:GetWidth() or 198) / 198
        btn:SetPoint("CENTER", Minimap, "CENTER", -101.5 * s, 0.5 * s)
    else
        -- Forever Square steps it in past the heavy band, as the texts inside the map.
        local x, y = EBS._FvInsideXY("top", 2, -2)
        btn:SetScale(0.75)
        btn:SetPoint("TOPLEFT", GetFFD(Minimap).layoutFrame or Minimap, "TOPLEFT", x, y)
    end
    btn:SetFrameLevel(Minimap:GetFrameLevel() + 11)
end
-- Queue Status Button skin (opt-in, default off). Zero frames or hooks built
-- while disabled; all state lives in GetFFD(btn) (never written onto the
-- Blizzard frame).
function EBS._ApplyQueueButtonSkin()
    local btn = _G.QueueStatusButton
    if not btn then return end
    local p = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    local on = p and p.skinQueueButton == true
    local ffd = GetFFD(btn)

    if not on then
        if not ffd.qSkinned then return end
        ffd.qSkinned = false
        if ffd.qPulse and ffd.qPulse:IsPlaying() then ffd.qPulse:Stop() end
        if ffd.qWrap then
            if EllesmereUI.RoundCorners then EllesmereUI.RoundCorners(ffd.qWrap, 0) end
            ffd.qWrap:Hide()
        end
        if btn.Eye then btn.Eye:SetAlpha(1) end
        if _G.QueueStatusButtonIcon then _G.QueueStatusButtonIcon:SetAlpha(1) end
        for _, region in ipairs({ btn:GetRegions() }) do
            if region and region.GetObjectType and region:GetObjectType() == "Texture" then
                region:SetAlpha(1)
            end
        end
        if ffd.qOrigW and ffd.qOrigH and not InCombatLockdown() then
            btn:SetSize(ffd.qOrigW, ffd.qOrigH)
        end
        return
    end

    if not ffd.qOrigW then
        local w, h = btn:GetSize()
        if w and w > 1 and h and h > 1 then
            ffd.qOrigW, ffd.qOrigH = w, h
        end
    end

    local btnSize = p.queueBtnSize or 30
    local iconSize = p.queueIconSize or 30
    local bs = p.queueBorderSize or 1
    local radius = p.queueCornerRadius or 0

    if not InCombatLockdown() then
        btn:SetSize(btnSize, btnSize)
    end

    if btn.Eye then btn.Eye:SetAlpha(0) end
    if _G.QueueStatusButtonIcon then _G.QueueStatusButtonIcon:SetAlpha(0) end
    for _, region in ipairs({ btn:GetRegions() }) do
        if region and region.GetObjectType and region:GetObjectType() == "Texture" then
            region:SetAlpha(0)
        end
    end

    local wrap = ffd.qWrap
    if not wrap then
        wrap = CreateFrame("Frame", nil, btn)
        wrap:SetAllPoints(btn)
        wrap:EnableMouse(false)

        local bg = wrap:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(wrap)

        local border = CreateFrame("Frame", nil, wrap)
        border:SetAllPoints(wrap)
        border:EnableMouse(false)

        local icon = wrap:CreateTexture(nil, "OVERLAY")
        icon:SetPoint("CENTER", wrap, "CENTER", 0, 0)
        icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-invisible.png")
        icon:SetVertexColor(1, 1, 1, 1)

        local pulse = icon:CreateAnimationGroup()
        pulse:SetLooping("REPEAT")
        local fadeOut = pulse:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1)
        fadeOut:SetToAlpha(0.35)
        fadeOut:SetDuration(5.0)
        fadeOut:SetSmoothing("IN_OUT")
        fadeOut:SetOrder(1)
        local fadeIn = pulse:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0.35)
        fadeIn:SetToAlpha(1)
        fadeIn:SetDuration(5.0)
        fadeIn:SetSmoothing("IN_OUT")
        fadeIn:SetOrder(2)

        ffd.qWrap = wrap
        ffd.qBg = bg
        ffd.qBorder = border
        ffd.qIcon = icon
        ffd.qPulse = pulse
    end

    wrap:SetFrameLevel(btn:GetFrameLevel() + 1)
    ffd.qBorder:SetFrameLevel(wrap:GetFrameLevel() + 1)

    local bgc = p.queueBgColor
    if bgc then
         ffd.qBg:SetColorTexture(bgc.r, bgc.g, bgc.b, bgc.a or 0.8)
    else
        ffd.qBg:SetColorTexture(0.06, 0.06, 0.06, 0.8)
    end

    ffd.qIcon:SetSize(iconSize, iconSize)
    wrap:Show()

    if p.queuePulse ~= false then
        if not ffd.qPulse:IsPlaying() then ffd.qPulse:Play() end
    else
        if ffd.qPulse:IsPlaying() then ffd.qPulse:Stop() end
        ffd.qIcon:SetAlpha(1)
    end

    local r, g, b, borderA
    local bc = p.queueBorderColor
    if bc then
        r, g, b, borderA = bc.r, bc.g, bc.b, bc.a or 1
    else
        r, g, b, borderA = GetBorderStyleColor(p)
    end
    EllesmereUI.ApplyBorderStyle(ffd.qBorder, bs, r, g, b, borderA, "solid", nil, nil, nil, nil, "minimap", bs)
    if EllesmereUI.RoundCorners then
        EllesmereUI.RoundCorners(wrap, radius, {
            style = "solid",
            border = ffd.qBorder,
            rect = wrap,
            textures = { ffd.qBg },
            roots = {},
        })
    end

    ffd.qSkinned = true

    if not ffd.qHooked then
        ffd.qHooked = true
        btn:HookScript("OnShow", function()
            local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
            if mp and mp.skinQueueButton then EBS._ApplyQueueButtonSkin() end
        end)
    end
end

I.SetApplyMinimap(ApplyMinimap)
I.ApplyMinimap = ApplyMinimap
I.broken = false
