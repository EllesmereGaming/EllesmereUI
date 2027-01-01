if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ResourceBars_Frames.lua
--
--  Shared state and the bar helpers: orientation, gradient and flat fills,
--  fill opacity, empower stage colors, pip geometry, pixel borders,
--  CreateStatusBar, CreatePip, the main frame, the spec and power-bar checks.
--  Reads the earlier Resource Bars files through ns and ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIResourceBars.lua or an earlier Resource Bars file failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PP

local CLASS_COLORS, DARK_BG_A, ERB = I.CLASS_COLORS, I.DARK_BG_A, I.ERB
local GetPrimaryPowerType, GetRBFont = I.GetPrimaryPowerType, I.GetRBFont
local GetSecondaryResource, SetRBFont, SnapXY = I.GetSecondaryResource, I.SetRBFont, I.SnapXY
local DEFAULTS, SetMainFrame = I.DEFAULTS, I.SetMainFrame

-------------------------------------------------------------------------------
--  State
-------------------------------------------------------------------------------
local mainFrame
I.mainFrameSetters[#I.mainFrameSetters + 1] = function(v) mainFrame = v end
local secondaryBarTicks = {}  -- tick mark texture cache for bar-type secondary
local secondaryPipTicks = {}  -- tick mark texture cache for pip-type secondary hash lines
local _totemBorderOverlays = setmetatable({}, { __mode = "k" })
-- Engine-entry frames are created at FILE SCOPE on purpose: CPU bills a handler's
-- whole call tree to the addon whose execution context CREATED the entry frame
-- (inherited taint-style from the entry point, not the file the code lives in).
-- OnEnable/build code run under the parent's lifecycle dispatch, so a frame born
-- there bills the parent forever; born in this main chunk it stamps to
-- ResourceBars. Handlers/event registrations can attach later anywhere.
local _erbEventFrame = CreateFrame("Frame")   -- event entry; events registered in OnEnable

-- Shell pool for runtime handler hosts (the combat queue below, and up to three
-- mouse-follow anchors): born HERE so their work bills ResourceBars (attribution
-- rule above). One spare.
do
    local pool = { CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame") }
    local n = 5
    ns.TakeShell = function()
        if n > 0 then
            local f = pool[n]
            pool[n] = nil
            n = n - 1
            return f
        end
        return CreateFrame("Frame")
    end
end
ns.CombatQueue = EllesmereUI.NewCombatQueue(ns.TakeShell())
local isInCombat = false
I.isInCombatSetters[#I.isInCombatSetters + 1] = function(v) isInCombat = v end
local currentAlpha = 1
local targetAlpha = 1

-- GCD bar shell at file scope, same attribution reason as _erbEventFrame:
-- BuildGCDBar adopts this shell rather than creating its own, so its OnEvent work
-- bills ResourceBars. Child textures/sub-frames stay lazy (no handlers, birth
-- context doesn't matter).
ns.GCDShell = CreateFrame("Frame", "ERB_GCDBarFrame", UIParent)

-- Effective bar alpha: oocAlpha when "Fade Out of Combat" is on and out of combat, else
-- normal opacity (off by default). EVERY SetAlpha site routes through this -- some
-- events (UNIT_MAXHEALTH/UNIT_MAXPOWER) rebuild with no following UpdateVisibility, so
-- folding the fade in here keeps a rebuild from clobbering it. The Health and Power
-- bars go through ns.ERB_MissingBarAlpha, which keeps a bar Show When Missing reveals
-- at its normal opacity (its wrapper carries the fade). On ns.
function ns.ResolveBarAlpha(cfg)
    if cfg and cfg.oocFadeEnabled and not isInCombat then
        return cfg.oocAlpha or 0.5
    end
    return (cfg and cfg.barAlpha) or 1
end

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local function GetAccent()
    local eg = EllesmereUI and EllesmereUI.ELLESMERE_GREEN
    if eg then return eg.r, eg.g, eg.b end
    return 12/255, 210/255, 157/255
end

local function IsVerticalOrientation(ori)
    return ori == "VERTICAL_UP" or ori == "VERTICAL_DOWN"
end
-- Shared with the options file, which needs a bar's drawn axes to grey the right
-- size slider when a dimension is matched. Exported, not duplicated, to avoid drift.
ns.IsVerticalOrientation = IsVerticalOrientation

-- Orientation-aware MatchGuard. Size sliders are labelled/stored in HORIZONTAL terms,
-- but a match locks the axis the bar is DRAWN on (swapped on a vertical bar); guarding
-- by the slider's own label would grey the wrong field and leave the written one
-- editable, silently dropping the player's change. Both guards are built and picked
-- when the widget asks (not at page build), so flipping orientation with the panel open
-- is honoured. getOri returns the bar's effective orientation.
ns.OrientedMatchGuard = function(barKey, propKey, getOri, existingDisabled, existingTooltip)
    local hD, hT, hR = EllesmereUI.MatchGuard(barKey, "Height", existingDisabled, existingTooltip)
    local wD, wT, wR = EllesmereUI.MatchGuard(barKey, "Width",  existingDisabled, existingTooltip)
    local function pick(sameAxis, swappedAxis)
        return function(...)
            if IsVerticalOrientation(getOri and getOri()) then return swappedAxis(...) end
            return sameAxis(...)
        end
    end
    if propKey == "Height" then
        return pick(hD, wD), pick(hT, wT), pick(hR, wR)
    end
    return pick(wD, hD), pick(wT, hT), pick(wR, hR)
end

-- Cached empower stage thresholds (set once at empower start, avoids per-frame API call)
local cachedStageThresholds
I.stageThresholdsSetters[#I.stageThresholdsSetters + 1] = function(v) cachedStageThresholds = v end

-- Bar gradients and flat fills paint through EllesmereUI.Gradient (the parent's
-- one painter: it skips an unchanged call and keeps a secret color flat).
local Gradient = EllesmereUI.Gradient

local function ApplyBarGradient(ft, dir, br, bg, bb, ba, er, eg, eb, ea)
    -- Bar color only changes on a config edit or threshold/band crossing, but this
    -- runs on every power/health event: the painter skips an unchanged call (the
    -- fill-opacity multiplier is in the alphas it compares). Opacity rides the
    -- endpoint alphas, and the white under them is written past the Fill Opacity
    -- SetVertexColor wrapper (if installed), whose re-assert would fight them.
    local _fop = ft._erbFillOp
    if _fop then ba = (ba or 1) * _fop; ea = (ea or 1) * _fop end
    Gradient.Paint(ft, dir, br, bg, bb, ba, er, eg, eb, ea, ft._erbSetVC)
end

-- Flat-color a bar fill (no gradient).
local function ApplyBarFlat(ft, r, g, b, a)
    -- As ApplyBarGradient: re-asserting an unchanged color every event is waste.
    -- Written through the texture's own SetVertexColor (the Fill Opacity wrapper).
    Gradient.Flat(ft, r, g, b, a)
end
-- Shared with EUI_ResourceBars_SwingTimer.lua, which paints its rows the way the
-- GCD bar paints its fill. Exported, not duplicated, so the change-gates stay one.
ns.ApplyBarGradient = ApplyBarGradient
ns.ApplyBarFlat = ApplyBarFlat
ns.SnapXY = SnapXY
ns.CLASS_COLORS = CLASS_COLORS

-- Fill Opacity (continuous bars). Below 100 the fill turns translucent via texture
-- REGION alpha (survives every runtime SetVertexColor/SetGradient writer) and the
-- bg re-anchors to cover ONLY the empty portion, so the world shows through the
-- fill instead of the background. Fully inert at 100 (untouched unless previously
-- applied, _fillOpApplied). Value-blind by design (region alpha + relational
-- anchors only), so it renders identically when values are secret. On ns.
-- AnchorBgToFillEdge: empty side depends on fill direction --
-- VERTICAL_UP bottom-up (empty top), VERTICAL_DOWN top-down (empty bottom),
-- horizontal left-to-right (empty right); anchor is relational to the fill
-- texture's moving edge, so it tracks value changes with no per-frame work.
ns.AnchorBgToFillEdge = function(bg, tex, container, orientation)
    bg:ClearAllPoints()
    if orientation == "VERTICAL_UP" then
        bg:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", tex, "TOPRIGHT", 0, 0)
    elseif orientation == "VERTICAL_DOWN" or orientation == "VERTICAL" then
        bg:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 0)
    else
        bg:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
        bg:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 0)
    end
end

ns.ApplyFillOpacity = function(bar, orientation, fillOpacity)
    local op = fillOpacity or 100
    local sb, bg = bar._sb, bar._bg
    if not sb or not bg then return end
    if op >= 100 then
        if bar._fillOpApplied then
            bar._fillOpApplied = nil
            local tex = sb:GetStatusBarTexture()
            if tex then
                tex._erbFillOp = nil
                -- Uninstall the wrapper: clearing the shadow key restores the metatable method.
                if tex._erbVCWrapped then
                    tex.SetVertexColor = nil
                    tex._erbVCWrapped = nil
                    tex._erbSetVC = nil
                end
                tex:SetAlpha(1)
            end
            bg:ClearAllPoints()
            bg:SetAllPoints(sb)
        end
        return
    end
    local tex = sb:GetStatusBarTexture()
    if not tex then return end
    bar._fillOpApplied = true
    -- Alpha is UNIFIED on this client: SetAlpha and SetVertexColor's 4th arg write
    -- the same slot, so any runtime color writer (threshold curves, band colors,
    -- power-type recolors) would wipe a build-time alpha. Shadow SetVertexColor on
    -- this one fill texture with a wrapper that passes args through UNTOUCHED (no
    -- arithmetic, so secret color components flow safely) then re-asserts opacity.
    -- Installed only while below 100; gradient writers bypass it, carrying opacity
    -- in their endpoint alphas.
    tex._erbFillOp = op / 100
    if not tex._erbVCWrapped then
        tex._erbVCWrapped = true
        tex._erbSetVC = tex.SetVertexColor
        tex.SetVertexColor = function(t, ...)
            t._erbSetVC(t, ...)
            local o = t._erbFillOp
            if o then t:SetAlpha(o) end
        end
    end
    tex:SetAlpha(op / 100)
    ns.AnchorBgToFillEdge(bg, tex, sb, orientation)
end

-- Restore a pip/rune to full opacity after Fill Opacity was on. Only called on the
-- 100-or-above build pass while _fillOp is still set, so untouched profiles skip it.
ns.ClearPipFillOpacity = function(pip)
    pip._fillOp = nil
    pip._fill:SetAlpha(1)
    pip._bg:SetAlpha(1)
    local function reset(sb)
        if sb then
            local t = sb:GetStatusBarTexture()
            if t then t:SetAlpha(1) end
        end
    end
    reset(pip._secretBar); reset(pip._secretThreshBar); reset(pip._bandResetBar)
    if pip._bandBars then
        for k = 1, #pip._bandBars do reset(pip._bandBars[k]) end
    end
    if pip._sbgAnchored then
        pip._sbgAnchored = nil
        pip._bg:ClearAllPoints()
        pip._bg:SetAllPoints(pip)
    end
end

-- Returns the current empowered stage (0-based) based on progress and cached thresholds
local function GetCurrentEmpowerStage(progress, numStages)
    if not numStages or numStages <= 0 then return 0 end
    local thresholds = cachedStageThresholds
    if not thresholds then return 0 end

    for i = 1, #thresholds do
        if progress < thresholds[i] then
            return i - 1
        end
    end
    return #thresholds
end

-- Returns RGB color for the current empower stage (red -> yellow -> green gradient)
local function GetEmpowerStageColor(stage, maxStages)
    if maxStages <= 1 then
        return 0, 1, 0
    end

    local t = stage / maxStages

    if t < 0.5 then
        return 1, t * 2, 0
    else
        return 1 - (t - 0.5) * 2, 1, 0
    end
end

local function OrientedSize(w, h, orientation)
    if IsVerticalOrientation(orientation) then
        return h, w  -- swap width and height for vertical bars
    end
    return w, h
end

local function ApplyBarOrientation(bar, orientation)
    if not bar then return end
    if orientation == "VERTICAL_UP" then
        bar:SetOrientation("VERTICAL")
        bar:SetRotatesTexture(true)
        bar:SetReverseFill(false)
    elseif orientation == "VERTICAL_DOWN" then
        bar:SetOrientation("VERTICAL")
        bar:SetRotatesTexture(true)
        bar:SetReverseFill(true)
    else
        bar:SetOrientation("HORIZONTAL")
        bar:SetRotatesTexture(false)
        bar:SetReverseFill(false)
    end
end

-- Bar texture helper
local function ApplyBarTexture(bar, texKey)
    if not bar then return end
    local path = EllesmereUI.ResolveTexturePath(_G._ERB_BarTextures, texKey, "Interface\\Buttons\\WHITE8x8")
    bar:SetStatusBarTexture(path)
    -- Blizzard Style: a path swap can mint a new fill object; re-seat the
    -- bar-shape mask on it (memoized per object, so a no-op otherwise).
    if bar._blizzBarMask then ns.ERB_SeatBlizzMask(bar) end
end

-- Textured Background: the bar's own texture on a background, tinted by the
-- background color. Callers repaint the flat color around it; nil path clears
-- the tint a texture left behind (SetColorTexture keeps it).
function ns.ERB_BgTexture(bg, path, r, g, b, a)
    if path then
        bg:SetTexture(path)
        bg:SetVertexColor(r, g, b, a)
        bg._erbBgTex = true
    elseif bg._erbBgTex then
        bg._erbBgTex = nil
        bg:SetVertexColor(1, 1, 1, 1)
    end
end

-- A Gradient's end color ({ r, g, b }; unset: the suite's default end).
local function GradEnd(gc)
    if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80 end
    return 0.20, 0.20, 0.80
end

-- End modes (<x>GradientEndMode: unset = the picked end color, "class" /
-- "power" / "accent" = that color of the player, the picked alpha kept), resolved
-- through EllesmereUI.GradientEndColor. Every caller reads the mode from the
-- settings it already holds and calls in only while one is set, so an unset mode
-- paints call for call as before.
-- The power token ("MANA", "EBON_MIGHT", ...) of a power type as the bars keep
-- it (an Enum.PowerType number or a string key); false: none.
function ns.ERB_PowerToken(pt)
    if type(pt) == "number" then return I.POWER_ENUM_TO_KEY[pt] or false end
    return pt or false
end
-- The class resource fill Gradient's end as one reused { r, g, b } (sp: the class
-- resource settings, sp.gradientEndMode set), for ns.ERB_PipRamp and the bar fill.
local pipGradEnd = {}
function ns.ERB_FillGradEnd(sp)
    local er, eg, eb = GradEnd(sp.gradientColor)
    pipGradEnd.r, pipGradEnd.g, pipGradEnd.b = EllesmereUI.GradientEndColor(sp.gradientEndMode, nil, false, er, eg, eb)
    return pipGradEnd
end

-- A bar background (health, power, the class resource's full-bar backdrop, the
-- WoW Forever druid mana bar): its color flat, or from it to the Gradient color
-- gc at the same opacity while on (dir "HORIZONTAL" / "VERTICAL"), through the
-- parent's painter. texPath: Textured Background, the bar's texture under that
-- color; nil puts a solid color back. Every writer of these backgrounds' color
-- goes through here (a Gradient tint must never stay under a flat color).
function ns.ERB_PaintBarBg(bg, on, dir, gc, r, g, b, a, texPath)
    if on then
        local er, eg, eb = GradEnd(gc)
        dir = dir or "HORIZONTAL"
        Gradient.Solid(bg, dir, r, g, b, a, er, eg, eb, a)
        if texPath then
            -- The texture replaces the white Solid wrote; the Gradient is put on again over it.
            bg:SetTexture(texPath)
            bg._erbBgTex = true
            Gradient.Repaint(bg, dir, r, g, b, a, er, eg, eb, a)
        else
            bg._erbBgTex = nil
        end
        return
    end
    Gradient.Solid(bg, nil, r, g, b, a)
    if texPath or bg._erbBgTex then ns.ERB_BgTexture(bg, texPath, r, g, b, a) end
end

-- The class resource fill Gradient across a row of pips (secondary.gradientEnabled
-- / gradientColor, off by default): the color of piece i of the n shown, from the
-- fill color to the Gradient color (t = (i - 1) / (n - 1); one piece = the fill
-- color). Each pip is then painted flat in it. gc: the setting's color table, or
-- true for the default end.
function ns.ERB_PipRamp(gc, i, n, r, g, b, a)
    if n <= 1 then return r, g, b, a end
    local er, eg, eb = GradEnd(type(gc) == "table" and gc or nil)
    return Gradient.Ramp((i - 1) / (n - 1), r, g, b, a, er, eg, eb, a)
end

-- The fill Gradient on a row of pips or runes runs ALONG the row when its
-- direction is the row's axis (Class Resource Orientation): a ramp, each pip flat
-- (ns.ERB_PipRamp). Across the row, every pip carries the whole Gradient: this
-- returns that direction and the end color then, else nil.
function ns.ERB_PipGradEach(sp)
    local dir = sp.gradientDir or "HORIZONTAL"
    local rowVertical = (sp.pipOrientation or "HORIZONTAL") ~= "HORIZONTAL"
    if (dir == "VERTICAL") == rowVertical then return nil end
    local er, eg, eb = GradEnd(sp.gradientColor)
    if sp.gradientEndMode then er, eg, eb = EllesmereUI.GradientEndColor(sp.gradientEndMode, nil, false, er, eg, eb) end
    return dir, er, eg, eb
end

-- A pip's status bar overlay (the secret count's fill, the band reset fill) in
-- its base color, or the whole Gradient (gdir: ns.ERB_PipGradEach).
local function PipBarSetVC(tex, r, g, b, a) tex:GetParent():SetStatusBarColor(r, g, b, a) end
function ns.ERB_PaintPipBar(sb, r, g, b, a, gdir, er, eg, eb)
    if gdir then
        Gradient.Repaint(sb:GetStatusBarTexture(), gdir, r, g, b, a, er, eg, eb, a, PipBarSetVC)
    else
        sb:SetStatusBarColor(r, g, b, a)
    end
end

-- The class resource background Gradient (secondary.barBgGradientEnabled /
-- barBgGradientColor) at t across the row, for the pieces that carry the
-- background while the full-bar backdrop is hidden (each pip's own backdrop, the
-- gaps). Never in Dark Mode (its backdrop color is fixed). These pieces always
-- ramp along the row, whatever the direction: each stays a flat color because
-- the fill toggles its alpha (a vertex Gradient's own alpha would not survive it).
local function BarBgAt(sp, t, r, g, b, a)
    local er, eg, eb = GradEnd(sp.barBgGradientColor)
    return Gradient.Ramp(t, r, g, b, a, er, eg, eb, a)
end


-- Compute pixel-snapped pip geometry for a given frame's effective scale.
-- Returns a table of {x0, x1} pairs (in logical units, snapped to physical
-- pixels) for each pip index 1..numPips. Spacing between every adjacent pair
-- is guaranteed to be exactly pipSp physical pixels at any UI scale.
local function CalcPipGeometry(totalW, numPips, pipSp, frame, esOverride)
    -- esOverride: the same effective scale the caller used to snap the frame's
    -- outer dimensions (falls back to the live es). Removes a 1-px mismatch when
    -- the effective scale changes between the outer SetSize and this layout pass
    -- (reparent, scale chain update); the caller owns the source of truth.
    local es = esOverride or frame:GetEffectiveScale()
    if es <= 0 then es = 1 end
    -- 1 physical pixel in this frame's coordinate space
    local onePixel = PP.perfect / es

    -- Zero pips happens transiently while zoning (max class-resource count reads 0
    -- mid-load) and the pip division would hard-error: return empty geometry.
    if not numPips or numPips < 1 then
        return {}, 0, onePixel, 0
    end

    -- Snap spacing to nearest whole physical pixel (minimum 1px)
    local spPx = math.max(1, math.floor(pipSp / onePixel + 0.5))

    -- Total physical pixels for the whole bar
    local totalPx = math.floor(totalW / onePixel + 0.5)
    local gapPx   = spPx * (numPips - 1)
    local pipPx   = totalPx - gapPx
    local basePx  = math.floor(pipPx / numPips)
    local extraPx = pipPx - basePx * numPips -- first extraPx pips get +1px

    -- Build per-pip positions in physical pixels, convert to logical units once.
    local slots = {}
    local cursor = 0
    for i = 1, numPips do
        local w = basePx + (i <= extraPx and 1 or 0)
        local x1 = (cursor + w) * onePixel
        -- Clamp last pip's right edge to totalW so it never exceeds the container
        if i == numPips and x1 > totalW then x1 = totalW end
        slots[i] = { x0 = cursor * onePixel, x1 = x1 }
        cursor = cursor + w + spPx
    end

    return slots, spPx * onePixel, onePixel, totalPx * onePixel
end

-- Border extensions (power, class resource, cast and GCD bars), in UI units
-- along screen axes, including vertical bars.
-- Read only while the bar's style is textured, the only state that shows the
-- rows, so the stored values stay inert after a switch to Solid. Kept out of
-- ns.ERB_EuiBorderPad: size matching ignores it (the extension is meant to
-- overlap a neighbour). Callers pass nil under a stock style.
function ns.ERB_BorderExtents(c)
    if not c then return 0, 0, 0, 0 end
    local tex = c.borderTexture
    if not tex or tex == "" or tex == "solid" then return 0, 0, 0, 0 end
    return c.borderExtendTop or 0, c.borderExtendBottom or 0, c.borderExtendLeft or 0, c.borderExtendRight or 0
end

-- Seats a border host frame we created (bf) on its bar (parent). An extent
-- above 0 moves the corresponding edge outwards, each on
-- whole physical pixels at the host's scale (the textured backdrop snaps its
-- own anchors to the same grid); the stamp on bf makes a repeat pass with a
-- live rect a no-op. All 0 (callers that pass none: pips, health, the stock
-- styles): an extended host goes back to SetAllPoints once, and any host whose
-- rect stopped resolving is re-seated the same way -- a bar repositioned by the
-- unlock anchor system loses this frame's SetAllPoints edge (GetLeft() nil,
-- GetWidth() 0) and the border vanishes until re-issued. Build paths only.
function ns.ERB_AnchorBorderHost(bf, parent, top, bottom, left, right)
    top, bottom, left, right = top or 0, bottom or 0, left or 0, right or 0
    if top > 0 or bottom > 0 or left > 0 or right > 0 then
        local es = bf:GetEffectiveScale()
        top, bottom = PP.SnapForES(top, es), PP.SnapForES(bottom, es)
        left, right = PP.SnapForES(left, es), PP.SnapForES(right, es)
        if bf._erbExtT == top and bf._erbExtB == bottom and bf._erbExtL == left and bf._erbExtR == right and bf:GetLeft() then return end
        bf:ClearAllPoints()
        bf:SetPoint("TOPLEFT", parent, "TOPLEFT", -left, top)
        bf:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", right, -bottom)
        bf._erbExtT, bf._erbExtB, bf._erbExtL, bf._erbExtR = top, bottom, left, right
    elseif bf._erbExtT or not bf:GetLeft() then
        bf._erbExtT, bf._erbExtB, bf._erbExtL, bf._erbExtR = nil, nil, nil, nil
        bf:SetAllPoints(parent)
    end
end

local function MakePixelBorder(parent, r, g, b, a, size, textureKey, texOffset, texOffsetY, shiftX, shiftY)
    local alpha = a or 1
    local sz = size or 1
    local bf = CreateFrame("Frame", nil, parent)
    bf:SetAllPoints(parent)
    bf:SetFrameLevel(parent:GetFrameLevel() + 1)

    EllesmereUI.ApplyBorderStyle(bf, sz, r, g, b, alpha, textureKey or "solid", texOffset, texOffsetY, shiftX, shiftY)

    return {
        _frame = bf,
        edges = PP.GetBorders(bf),
        SetColor = function(self, cr, cg, cb, ca)
            EllesmereUI.SetBorderStyleColor(bf, cr, cg, cb, ca or 1)
        end,
        SetSize = function(self, newSz)
            PP.SetBorderSize(bf, newSz)
        end,
        SetShown = function(self, shown)
            if shown then PP.ShowBorder(bf) else PP.HideBorder(bf) end
        end,
        -- edgePx: the bar's exact border size (EllesmereUI.BorderPx), nil for the legacy path.
        -- Extensions from ns.ERB_BorderExtents: full-bar borders only, never pips.
        ApplyStyle = function(self, newSz, cr, cg, cb, ca, texKey, texOff, texOffY, sX, sY, addonKey, sizeKey, edgePx, extTop, extBottom, extLeft, extRight)
            -- A bar repositioned by the unlock anchor system loses this frame's
            -- SetAllPoints edge: GetPoint still reports TOPLEFT/BOTTOMRIGHT to the bar,
            -- but the rect stops resolving (GetLeft() nil, GetWidth() 0). The strips are
            -- anchored here, so each one falls back to WHITE8X8's natural 8px on the
            -- dimension it takes from anchors and the border disappears until the border
            -- SIZE changes. Re-seating the host restores it (with the extents, if any).
            ns.ERB_AnchorBorderHost(bf, parent, extTop, extBottom, extLeft, extRight)
            EllesmereUI.ApplyBorderStyle(bf, newSz, cr, cg, cb, ca or 1, texKey or "solid", texOff, texOffY, sX, sY, addonKey, sizeKey, nil, edgePx)
        end,
    }
end

-------------------------------------------------------------------------------
--  Border color modes and the border Gradient: the health, power, class
--  resource, cast and GCD bars (the Other Bars draw the cast bar's border and
--  the WoW Forever druid mana bar the power bar's). New keys, unset by
--  default, so a bar that sets none draws exactly as before:
--    borderColorMode        nil (or "custom") = the Border color, "class" =
--                           the player's class color, "accent" = the accent
--                           color; the alpha is always the Border color's
--    borderGradientEnabled  the border runs from that color to
--    borderGradientColor    { r, g, b } (0.20, 0.20, 0.80 while unset), along
--    borderGradientDir      "HORIZONTAL" (unset) or "VERTICAL", through the
--                           border style's own painter
--                           (EllesmereUI.GetBorderGradientPainter; a style
--                           with none stays flat)
--    borderGradientEndMode  nil = the Gradient color as picked, "class" /
--                           "accent" = that color (EllesmereUI.GradientEndColor)
--  Read where the bars draw their borders (their build and style passes). An
--  accent change applies the bars again only while a border, or a border
--  Gradient's end, takes the accent (the callback is registered the first time
--  one does).
-------------------------------------------------------------------------------
do
    local BORDER_KEYS = { "health", "primary", "secondary", "castBar", "gcdBar" }
    local GRAD_R, GRAD_G, GRAD_B = 0.20, 0.20, 0.80
    local accentHooked = false
    local drawnR, drawnG, drawnB
    -- The accent a border Gradient's end was last drawn in (End mode "accent").
    local endR, endG, endB

    -- The accent changed: the bars are applied again while one of their
    -- borders (or a border Gradient's end) takes the accent and it differs
    -- from the one last drawn there.
    local function OnAccent(r, g, b)
        local startOld = not (r == drawnR and g == drawnG and b == drawnB)
        -- No End accent drawn yet: nothing of the end is stale (its first draw
        -- reads the accent as it is).
        local endOld = endR ~= nil and not (r == endR and g == endG and b == endB)
        if not startOld and not endOld then return end
        local p = ERB.db and ERB.db.profile
        if not p then return end
        for i = 1, #BORDER_KEYS do
            local c = p[BORDER_KEYS[i]]
            if c and ((startOld and c.borderColorMode == "accent")
                    or (endOld and c.borderGradientEnabled and c.borderGradientEndMode == "accent")) then
                if _G._ERB_Apply then _G._ERB_Apply() end
                return
            end
        end
    end
    local function HookAccent()
        if accentHooked then return end
        accentHooked = true
        EllesmereUI.RegAccent({ type = "callback", fn = OnAccent })
    end

    -- The color a bar's border is drawn in (c = the bar's settings): r, g, b, a.
    function ns.ERB_BorderRGBA(c)
        local a = c.borderA or 1
        local mode = c.borderColorMode
        if mode == "class" then
            local _, cf = UnitClass("player")
            local cc = cf and EllesmereUI.GetClassColor(cf)
            if cc then return cc.r, cc.g, cc.b, a end
        elseif mode == "accent" then
            HookAccent()
            -- The active profile's accent as the parent resolves it (the one its
            -- login apply then hands the callback, so a login draws it once).
            local r, g, b = EllesmereUI.ResolveActiveAccent()
            drawnR, drawnG, drawnB = r, g, b
            return r, g, b, a
        end
        return c.borderR or 0, c.borderG or 0, c.borderB or 0, a
    end

    -- The border Gradient on a border this pass just drew (bf: the frame
    -- ApplyBorderStyle drew on; r, g, b, a: ns.ERB_BorderRGBA's), right after
    -- the draw, which takes off a gradient it finds. Nothing while it is off.
    function ns.ERB_BorderGradient(bf, c, r, g, b, a)
        if not (bf and c.borderGradientEnabled) then return end
        local tex = c.borderTexture
        local paint = EllesmereUI.GetBorderGradientPainter((tex and tex ~= "") and tex or "solid")
        if not paint then return end
        local gc = c.borderGradientColor
        local er, eg, eb = gc and gc.r or GRAD_R, gc and gc.g or GRAD_G, gc and gc.b or GRAD_B
        local em = c.borderGradientEndMode
        if em then
            er, eg, eb = EllesmereUI.GradientEndColor(em, nil, false, er, eg, eb)
            if em == "accent" then
                HookAccent()
                endR, endG, endB = er, eg, eb
            end
        end
        paint(bf, r, g, b, er, eg, eb, a,
            c.borderGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
    end
    -- Border on individual pips: one pip's, rune's or engine cell's own border
    -- (a MakePixelBorder), with the color mode and the whole Gradient.
    function ns.ERB_StylePipBorder(border, sp)
        local r, g, b, a = ns.ERB_BorderRGBA(sp)
        border:ApplyStyle(sp.borderSize, r, g, b, a,
            sp.borderTexture, sp.borderTextureOffset, sp.borderTextureOffsetY,
            sp.borderTextureShiftX, sp.borderTextureShiftY, "resourcebars", sp.borderSize,
            EllesmereUI.BorderPx(sp.borderSizePx, sp.borderSize, sp.borderTexture))
        ns.ERB_BorderGradient(border._frame, sp, r, g, b, a)
    end
end

-- Bar creation helpers
local function CreateStatusBar(parent, name, w, h, borderSize, borderR, borderG, borderB, borderA)
    -- Outer container: holds the border and text (never clipped).
    local bar = CreateFrame("Frame", name, parent)
    bar:SetSize(w, h)
    bar:EnableMouse(false)

    -- Inner StatusBar: clips its fill. Inset by a quarter of a physical pixel so
    -- the fill can never bleed past the border at any resolution. A quarter, not
    -- a half: an edge on a pixel centre hits the rasteriser's tie rule and the
    -- fill covers one more pixel on one side than the other.
    local sb = CreateFrame("StatusBar", nil, bar)
    local clipInset = PP.mult * 0.25
    sb:SetPoint("TOPLEFT", bar, "TOPLEFT", clipInset, -clipInset)
    sb:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -clipInset, clipInset)
    sb:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    sb:SetMinMaxValues(0, 1)
    sb:SetValue(0)
    sb:SetClipsChildren(true)
    bar._sb = sb

    -- Forward StatusBar methods to the inner bar so callers don't change
    bar.SetMinMaxValues = function(_, ...) sb:SetMinMaxValues(...) end
    bar.SetValue = function(_, v)
        -- Native interpolation (opt-in "Smooth Bars"): _smoothing is set only on
        -- bars whose toggle is on; nil elsewhere, so every write lands at once.
        -- The toggle alone decides: callers pass the value only.
        if bar._smoothing then
            -- Relaxed Animations (ns._motion): the first write after a rebuild
            -- or a new power type lands at once (_mSnap, set only while it is on).
            if ns._motion and bar._mSnap then
                bar._mSnap = nil
                sb:SetValue(v)
            else
                sb:SetValue(v, bar._smoothing)
            end
        else
            sb:SetValue(v)
        end
    end
    bar.GetValue = function(_) return sb:GetValue() end
    bar.SetStatusBarTexture = function(_, ...) sb:SetStatusBarTexture(...) end
    bar.GetStatusBarTexture = function(_) return sb:GetStatusBarTexture() end
    bar.SetStatusBarColor = function(_, ...) sb:SetStatusBarColor(...) end
    bar.GetStatusBarColor = function(_) return sb:GetStatusBarColor() end
    bar.SetFillStyle = function(_, ...) sb:SetFillStyle(...) end
    bar.SetOrientation = function(_, ...) sb:SetOrientation(...) end
    bar.SetRotatesTexture = function(_, ...) sb:SetRotatesTexture(...) end
    bar.SetReverseFill = function(_, ...) sb:SetReverseFill(...) end

    -- Background (inside the clipped area)
    local bg = sb:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0x11/255, 0x11/255, 0x11/255, 0.75)
    bar._bg = bg

    -- Pixel-perfect border (on outer container, not clipped)
    local bSz = borderSize or 1
    bar._border = MakePixelBorder(bar, borderR or 0, borderG or 0, borderB or 0, borderA or 1, bSz)

    -- Border extensions: power bar only; nil elsewhere.
    function bar:ApplyBorder(sz, r, g, b, a, textureKey, texOffset, texOffsetY, shiftX, shiftY, addonKey, sizeKey, behind, edgePx, extTop, extBottom, extLeft, extRight)
        -- "Show Behind": set the border frame level before styling so the textured
        -- backdrop inherits it. +1 draws in front of the fill, level-1 behind it.
        if self._border._frame then
            local pl = self:GetFrameLevel()
            self._border._frame:SetFrameLevel(behind and math.max(0, pl - 1) or (pl + 1))
        end
        self._border:ApplyStyle(sz, r, g, b, a, textureKey, texOffset, texOffsetY, shiftX, shiftY, addonKey, sizeKey, edgePx, extTop, extBottom, extLeft, extRight)
    end

    -- Lift the border above an overlay that draws inside the bar's rect. The
    -- default level (+1 over the bar, strips +1 over that) only clears the
    -- legacy fill; the 12.1 Ebon Might engine slot renders its own StatusBar
    -- deeper in the tree, so it paints over the strips and Border Size/Color
    -- look like they do nothing. "Show Behind" is honored -- that border is
    -- meant to sit under the fill. Idempotent: safe to re-assert every update.
    function bar:RaiseBorderAbove(coverLevel, behind)
        local bf = self._border and self._border._frame
        if not bf then return end
        local lvl = behind and math.max(0, self:GetFrameLevel() - 1) or (coverLevel + 1)
        bf:SetFrameLevel(lvl)
        -- Re-assert on the PP strip container too: it was levelled off the
        -- border frame at creation, and the textured-border backdrop tracks
        -- the border frame's level directly.
        local edges = PP and PP.GetBorders and PP.GetBorders(bf)
        if edges then edges:SetFrameLevel(lvl + 1) end
        -- A Bottom Separator on this bar (ns.ERB_Separators) stays above it.
        local sep = self._erbSep
        if sep and sep:IsShown() and sep:GetFrameLevel() < lvl + 2 then sep:SetFrameLevel(lvl + 2) end
    end

    -- Text overlay (above all bar borders)
    local textFrame = CreateFrame("Frame", nil, bar)
    textFrame:SetAllPoints(bar)
    textFrame:SetFrameLevel(25)
    textFrame:EnableMouse(false)
    local text = textFrame:CreateFontString(nil, "OVERLAY")
    SetRBFont(text, GetRBFont(), 11)
    text:SetTextColor(1, 1, 1, 0.9)
    text:SetPoint("CENTER", textFrame, "CENTER")
    bar._text = text

    return bar
end

-- Shared through I so the update chunk needs only one local for this feature.
local PipTextureHelpers = {}

function PipTextureHelpers.SetRange(pip, x0, x1, span, orientation)
    if span <= 0 or x1 <= x0 then return end
    pip._continuousStart, pip._continuousEnd = x0 / span, x1 / span
    pip._continuousOrientation = orientation
    PipTextureHelpers.SetCoordinates(pip, pip._fill)
end

-- tex shows the row's bar texture from first to last (fractions of the row).
function PipTextureHelpers.Coordinates(tex, first, last, orientation)
    if orientation == "VERTICAL_UP" then
        tex:SetTexCoord(last, 0, first, 0, last, 1, first, 1)
    elseif orientation == "VERTICAL_DOWN" or orientation == "VERTICAL" then
        tex:SetTexCoord(first, 1, last, 1, first, 0, last, 0)
    else
        tex:SetTexCoord(first, last, 0, 1)
    end
end

function PipTextureHelpers.SetCoordinates(pip, tex)
    PipTextureHelpers.Coordinates(tex, pip._continuousStart, pip._continuousEnd, pip._continuousOrientation)
end

function PipTextureHelpers.Configure(pip, x0, x1, span, orientation)
    if span <= 0 or x1 <= x0 then
        if pip._continuousStart then PipTextureHelpers.Reset(pip) end
        return
    end
    pip._continuousPath = EllesmereUI.ResolveTexturePath(
        _G._ERB_BarTextures, pip._texKey, "Interface\\Buttons\\WHITE8x8")
    PipTextureHelpers.SetRange(pip, x0, x1, span, orientation)
end

function PipTextureHelpers.Reset(pip)
    local function Restore(bar)
        if not (bar and bar._continuousClip) then return end
        bar._continuousClip:Hide()
        local fill = bar:GetStatusBarTexture()
        if fill then
            fill:SetVertexColor(bar:GetStatusBarColor())
            if pip._fillOp and pip._fillOp < 1 then fill:SetAlpha(pip._fillOp) end
        end
    end
    Restore(pip._rechargeBar)
    Restore(pip._secretBar)
    Restore(pip._secretThreshBar)
    Restore(pip._bandResetBar)
    if pip._bandBars then
        for k = 1, #pip._bandBars do Restore(pip._bandBars[k]) end
    end
    pip._fill:SetTexCoord(0, 1, 0, 1)
    pip._continuousStart, pip._continuousEnd = nil, nil
    pip._continuousOrientation, pip._continuousPath = nil, nil
end

-- A native StatusBar rewrites its UVs on value changes. Clip a full pip slice
-- to its moving fill instead; anchors accept secret geometry without reading it.
function PipTextureHelpers.DrawFill(pip, bar)
    if not (pip._continuousStart and bar and bar:IsShown()) then return end
    local fill = bar:GetStatusBarTexture()
    if not fill then return end
    local clip = bar._continuousClip
    if not clip then
        clip = CreateFrame("Frame", nil, bar)
        clip:SetClipsChildren(true)
        local canvas = CreateFrame("Frame", nil, clip)
        canvas:SetAllPoints(pip._fill)
        local tex = canvas:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        clip._canvas, clip._fill = canvas, tex
        bar._continuousClip = clip
    end
    if clip._nativeFill ~= fill then
        clip:ClearAllPoints()
        clip:SetAllPoints(fill)
        clip._nativeFill = fill
    end
    local level = bar:GetFrameLevel()
    if clip._level ~= level then
        clip:SetFrameLevel(level)
        clip._canvas:SetFrameLevel(level)
        clip._level = level
    end
    local tex = clip._fill
    if clip._path ~= pip._continuousPath then
        tex:SetTexture(pip._continuousPath)
        clip._path, clip._first = pip._continuousPath, nil
    end
    if clip._first ~= pip._continuousStart or clip._last ~= pip._continuousEnd
        or clip._orientation ~= pip._continuousOrientation then
        PipTextureHelpers.SetCoordinates(pip, tex)
        clip._first, clip._last, clip._orientation = pip._continuousStart,
            pip._continuousEnd, pip._continuousOrientation
    end
    tex:SetVertexColor(bar:GetStatusBarColor())
    if pip._fillOp and pip._fillOp < 1 then tex:SetAlpha(pip._fillOp) end
    if pip._blizzMask then ns.ERB_MaskTex(tex, pip._blizzMask) end
    fill:SetAlpha(0)
    clip:Show()
end

-- Create a single pip (for combo points, holy power, etc.)
local function CreatePip(parent, w, h, idx, borderSize, borderR, borderG, borderB, borderA)
    local pip = CreateFrame("Frame", nil, parent)
    pip:SetSize(w, h)

    local bg = pip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.1, 0.1, 0.1, 0.5)
    pip._bg = bg

    local fill = pip:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    fill:SetColorTexture(1, 1, 1, 1)
    pip._fill = fill
    pip._texKey = nil  -- current bar texture key

    -- Pixel-perfect border with variable size
    local bSz = borderSize or 1
    pip._border = MakePixelBorder(pip, borderR or 0, borderG or 0, borderB or 0, borderA or 1, bSz)

    function pip:ApplyBorder(sz, r, g, b, a, textureKey, texOffset, texOffsetY, shiftX, shiftY, addonKey, sizeKey, edgePx)
        self._border:ApplyStyle(sz, r, g, b, a, textureKey, texOffset, texOffsetY, shiftX, shiftY, addonKey, sizeKey, edgePx)
    end

    function pip:ApplyTexture(texKey)
        self._texKey = texKey
        local path = EllesmereUI.ResolveTexturePath(_G._ERB_BarTextures, texKey, "Interface\\Buttons\\WHITE8x8")
        self._fill:SetTexture(path)
        if self._rechargeBar then
            self._rechargeBar:SetStatusBarTexture(path)
        end
        -- Blizzard Style: a path swap mints a new recharge fill; re-seat the mask.
        if self._blizzMask then ns.ERB_MaskPip(self, self._blizzMask) end
    end

    pip._active = false
    pip._idx = idx

    -- gdir, er, eg, eb: the fill Gradient across this pip (ns.ERB_PipGradEach).
    function pip:SetActive(active, r, g, b, a, gdir, er, eg, eb)
        -- Relaxed Animations (ns._motion): a soft flash when the pip really fills or
        -- empties; none under the stock styles or rounded corners (shaped pips).
        if ns._motion and (not self._active) ~= (not active) and not ns.ERB_BarsBlizz()
            and (_G._ERB_ResolveSecondaryCfg().cornerRadius or 0) <= 0 then ns._motion.Flash(self, active and "gain" or "spend") end
        self._active = active
        if active then
            if gdir then
                -- The Gradient's ends take the fill alpha the flat write below ends on.
                local ga = (self._fillOp and self._fillOp < 1) and self._fillOp or (a or 1)
                Gradient.Repaint(self._fill, gdir, r, g, b, ga, er, eg, eb, ga)
                if self._fillOp then self._bg:SetAlpha(0) end
            else
                self._fill:SetVertexColor(r, g, b, a or 1)
                -- Fill Opacity on: re-assert fill alpha (unified channel, wiped by the
                -- SetVertexColor above) and hide bg so the translucent fill shows the
                -- world. _fillOp is nil unless below 100 (inert default). At
                -- factor 1 (Background on individual pips) the color alpha
                -- written above already is the fill alpha, so it is kept.
                if self._fillOp then
                    if self._fillOp < 1 then self._fill:SetAlpha(self._fillOp) end
                    self._bg:SetAlpha(0)
                end
            end
            self._fill:Show()
        else
            self._fill:Hide()
            if self._fillOp then self._bg:SetAlpha(1) end
        end
    end

    return pip
end

-- Optional gap-fill layer ("Bar Spacing" color). Opt-in: disabled draws nothing,
-- gaps keep showing the full-bar background; enabled places one texture per
-- inter-pip gap so spacing colors independently of the bar background. Only
-- READS the already-computed pip slot positions, never changes pip sizing or
-- spacing geometry. On ERB.

-- Per-pip empty-slot backdrop color. At Fill Opacity 100 it's just the Empty Bar
-- Overlay tint (bgR/G/B/A, dark theme override). Below 100 the full-bar backdrop
-- is hidden (can't hole itself behind active pips, would tint translucent fills),
-- so the overlay texture -- already covering exactly the empty regions via
-- SetActive/the secret fill-edge anchor -- takes over: composite the bar
-- background UNDER the overlay tint so empty slots keep the same stacked look.
-- force: Background on individual pips (ns.ERB_PipBgOn), which hides the
-- full-bar backdrop at every Fill Opacity, so the composite applies at 100 too.
-- t: the piece's place in the row (0..1), for the background Gradient.
function ERB.PipBgColor(sp, force, t)
    local ovR, ovG, ovB, ovA = sp.bgR, sp.bgG, sp.bgB, sp.bgA
    if sp.darkTheme then
        local dr, dg, db = EllesmereUI.GetDarkModeBg()
        ovR, ovG, ovB, ovA = dr, dg, db, DARK_BG_A
    end
    ovR, ovG, ovB, ovA = ovR or 0, ovG or 0, ovB or 0, ovA or 0
    if not force and (sp.fillOpacity or 100) >= 100 then
        return ovR, ovG, ovB, ovA
    end
    local bbR, bbG, bbB, bbA
    if sp.darkTheme then
        bbR, bbG, bbB, bbA = 0, 0, 0, 1
    else
        bbR, bbG, bbB, bbA = sp.barBgR or 0, sp.barBgG or 0, sp.barBgB or 0, sp.barBgA or 0.5
        if t and sp.barBgGradientEnabled then bbR, bbG, bbB, bbA = BarBgAt(sp, t, bbR, bbG, bbB, bbA) end
    end
    -- Standard alpha compositing: overlay OVER bar background
    local a = ovA + bbA * (1 - ovA)
    if a <= 0 then return bbR, bbG, bbB, 0 end
    local r = (ovR * ovA + bbR * bbA * (1 - ovA)) / a
    local g = (ovG * ovA + bbG * bbA * (1 - ovA)) / a
    local b = (ovB * ovA + bbB * bbA * (1 - ovA)) / a
    return r, g, b, a
end

function ERB.ApplyGapFills(frame, slots, count, isVertical, isReversed, sp, pipBg)
    local fills = frame._gapFills
    -- Pip/rune Fill Opacity hides the full-bar backdrop (would tint translucent
    -- fills from behind), so the gap strips take over in bar-bg color even with
    -- "Bar Spacing" color disabled. Background on individual pips (pipBg) keeps
    -- the gaps clear instead: only the "Bar Spacing" color paints them then.
    local fillOpActive = not pipBg and (sp.fillOpacity or 100) < 100
    if not ((sp.gapColorEnabled or fillOpActive) and slots and count and count > 1) then
        if fills then for i = 1, #fills do fills[i]:Hide() end end
        return
    end
    if not fills then fills = {}; frame._gapFills = fills end
    local r, g, b, a
    -- The gaps carry the bar background: its Gradient, if on, at each gap's place.
    local ramp = false
    if sp.gapColorEnabled then
        r, g, b, a = sp.gapR or 0, sp.gapG or 0, sp.gapB or 0, sp.gapA or 1
    elseif sp.darkTheme then
        r, g, b, a = 0, 0, 0, 1
    else
        r, g, b, a = sp.barBgR or 0, sp.barBgG or 0, sp.barBgB or 0, sp.barBgA or 0.5
        ramp = sp.barBgGradientEnabled and true or false
    end
    local n = 0
    for i = 1, count - 1 do
        local x1 = slots[i].x1          -- trailing edge of pip i
        local x0 = slots[i + 1].x0      -- leading edge of pip i+1
        local gapLen = x0 - x1
        if gapLen and gapLen > 0 then
            n = n + 1
            local tex = fills[n]
            if not tex then
                tex = frame:CreateTexture(nil, "BACKGROUND", nil, 0)  -- above _barBg (sublevel -1)
                fills[n] = tex
            end
            if ramp then
                tex:SetColorTexture(BarBgAt(sp, (i - 0.5) / (count - 1), r, g, b, a))
            else
                tex:SetColorTexture(r, g, b, a)
            end
            tex:ClearAllPoints()
            if isVertical then
                if isReversed then
                    tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, x1)
                    tex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, x1)
                else
                    tex:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -x1)
                    tex:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -x1)
                end
                tex:SetHeight(gapLen)
            else
                tex:SetPoint("TOPLEFT", frame, "TOPLEFT", x1, 0)
                tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", x1, 0)
                tex:SetWidth(gapLen)
            end
            tex:Show()
        end
    end
    for i = n + 1, #fills do fills[i]:Hide() end
end


-------------------------------------------------------------------------------
--  Main frame construction
-------------------------------------------------------------------------------
local pips = {}
local runeFrames = {}

-------------------------------------------------------------------------------
--  Smooth animation helper for actual bar scale / offset changes
-------------------------------------------------------------------------------
local _barAnimTimers = {}
local BAR_ANIM_DURATION = 0.18

local function SmoothBarAnimate(frame, key, targetVal, applyFn)
    if not frame then return end
    if not _barAnimTimers[frame] then _barAnimTimers[frame] = {} end
    if _barAnimTimers[frame][key] then
        _barAnimTimers[frame][key]:Cancel()
        _barAnimTimers[frame][key] = nil
    end
    local startVal = frame["_barAnim_" .. key] or targetVal
    if math.abs(startVal - targetVal) < 0.001 then
        frame["_barAnim_" .. key] = targetVal
        applyFn(targetVal)
        return
    end
    local elapsed = 0
    local ticker
    ticker = C_Timer.NewTicker(0.016, function()
        elapsed = elapsed + 0.016
        local t = math.min(elapsed / BAR_ANIM_DURATION, 1)
        t = 1 - (1 - t) * (1 - t)  -- ease-out quad
        local v = startVal + (targetVal - startVal) * t
        frame["_barAnim_" .. key] = v
        applyFn(v)
        if t >= 1 then
            frame["_barAnim_" .. key] = targetVal
            ticker:Cancel()
            if _barAnimTimers[frame] then _barAnimTimers[frame][key] = nil end
        end
    end)
    _barAnimTimers[frame][key] = ticker
end

local function BuildMainFrame()
    if mainFrame then return mainFrame end

    local g = ERB.db.profile.general or DEFAULTS.profile.general

    SetMainFrame(CreateFrame("Frame", "EllesmereUIResourceBarsFrame", UIParent))
    mainFrame:SetPoint("CENTER", UIParent, "CENTER", g.anchorX or 0, g.anchorY or -100)
    mainFrame:SetSize(1, 1)  -- invisible anchor point
    mainFrame:SetFrameStrata(g.frameStrata or "MEDIUM")
    mainFrame:SetFrameLevel(5)

    return mainFrame
end


-- Per-spec bar enable check. Per-spec enables live in Spec Overrides (they flip
-- cfg.enabled per spec), so the disabledSpecs filter is permanently inert. Kept
-- as a function so call sites stand.
local function IsSpecDisabled()
    return false
end

-- Is the power bar effectively hidden right now? True when it leaves no visible slot:
-- globally disabled, filtered for the spec, spec has no primary power, hidden per druid
-- form, or hidden by "Hide Power Bar if Resource". Mirrors what ResolveShiftDirPower
-- reacts to plus the dynamic hidePowerIfResource/per-form toggles. Gates features shown
-- only in the power bar's absence (e.g. class resource "Resource Text").
local function IsPowerBarHidden()
    local p = ERB and ERB.db and ERB.db.profile
    if not p then return false end
    local pp = p.primary
    if not pp then return true end
    if pp.enabled == false then return true end
    if IsSpecDisabled(pp) then return true end
    if _G._ERB_BarHiddenByForm(pp) then return true end  -- druid per-form bar disable
    if not GetPrimaryPowerType() then return true end
    if p.secondary and p.secondary.hidePowerIfResource and p.secondary.enabled ~= false
       and not _G._ERB_BarHiddenByForm(p.secondary) and GetSecondaryResource() then return true end
    return false
end

I._erbEventFrame, I._totemBorderOverlays = _erbEventFrame, _totemBorderOverlays
I.ApplyBarFlat, I.ApplyBarGradient = ApplyBarFlat, ApplyBarGradient
I.ApplyBarOrientation, I.ApplyBarTexture = ApplyBarOrientation, ApplyBarTexture
I.BuildMainFrame, I.CalcPipGeometry, I.CreatePip = BuildMainFrame, CalcPipGeometry, CreatePip
I.CreateStatusBar = CreateStatusBar
I.GetCurrentEmpowerStage = GetCurrentEmpowerStage
I.GetEmpowerStageColor, I.IsPowerBarHidden = GetEmpowerStageColor, IsPowerBarHidden
I.IsSpecDisabled, I.IsVerticalOrientation = IsSpecDisabled, IsVerticalOrientation
I.MakePixelBorder, I.OrientedSize, I.pips = MakePixelBorder, OrientedSize, pips
I.runeFrames, I.secondaryBarTicks = runeFrames, secondaryBarTicks
I.secondaryPipTicks, I.SmoothBarAnimate = secondaryPipTicks, SmoothBarAnimate
I.PipTextureHelpers = PipTextureHelpers
I.broken = false
